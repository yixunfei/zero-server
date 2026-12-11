package group.zn.zero.ownership.postgresql;

import group.zn.zero.ownership.CommitResult;
import group.zn.zero.ownership.FencedStateStore;
import group.zn.zero.ownership.OwnershipException;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.OwnershipLease;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.StateCommitRequest;
import group.zn.zero.ownership.StateCommitKey;
import group.zn.zero.ownership.StateCommitReceipt;
import group.zn.zero.ownership.StateSnapshot;
import group.zn.zero.ownership.StateVersion;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.Arrays;
import java.util.Objects;
import java.util.Optional;

/** 在同一 PostgreSQL 事务内执行 lease fencing、状态 CAS 和 requestId 去重。 */
public final class PostgresqlFencedStateStore<T> implements FencedStateStore<T> {
    private final PostgresqlOwnershipDatabase database;
    private final OwnershipPayloadCodec<T> codec;

    /** 创建状态适配器；codec 由业务选择并负责版本兼容。 */
    public PostgresqlFencedStateStore(final PostgresqlOwnershipDatabase database,
            final OwnershipPayloadCodec<T> codec) {
        this.database = Objects.requireNonNull(database, "database");
        this.codec = OwnershipPayloadCodec.requireNonNullPayload(codec);
    }

    /** 读取当前状态；不存在时返回空。 */
    @Override
    public Optional<StateSnapshot<T>> read(final OwnershipResource resource) {
        Objects.requireNonNull(resource, "resource");
        String sql = "select version, payload from " + database.stateTable()
                + " where resource_type=? and resource_id=? and generation=?";
        try (Connection connection = database.connection(); PreparedStatement statement = connection.prepareStatement(sql)) {
            PostgresqlOwnershipSupport.bindResource(statement, resource, 1);
            try (ResultSet result = statement.executeQuery()) {
                if (!result.next()) {
                    return Optional.empty();
                }
                return Optional.of(new StateSnapshot<>(new StateVersion(result.getLong("version")),
                        codec.decode(result.getBytes("payload"))));
            }
        } catch (SQLException failure) {
            throw PostgresqlOwnershipSupport.failure("PostgreSQL state read failed", failure);
        }
    }

    /** 单次只读查询唯一收据，不锁租约、不重发写；未观察到和存储故障严格区分。 */
    @Override
    public Optional<StateCommitReceipt<T>> findReceipt(final StateCommitKey key) {
        Objects.requireNonNull(key, "key");
        String sql = "select expected_version, new_version, result_payload from " + database.requestTable()
                + " where resource_type=? and resource_id=? and generation=? and request_id=?";
        try (Connection connection = database.connection(); PreparedStatement statement = connection.prepareStatement(sql)) {
            PostgresqlOwnershipSupport.bindResource(statement, key.resource(), 1);
            statement.setString(4, key.requestId());
            try (ResultSet result = statement.executeQuery()) {
                if (!result.next()) return Optional.empty();
                return Optional.of(new StateCommitReceipt<>(key, new StateVersion(result.getLong("expected_version")),
                        new StateSnapshot<>(new StateVersion(result.getLong("new_version")), codec.decode(result.getBytes("result_payload")))));
            }
        } catch (SQLException failure) {
            throw PostgresqlOwnershipSupport.failure("PostgreSQL receipt lookup failed", failure);
        }
    }

    /** 原子校验 lease、CAS 版本、写状态并保存请求结果。 */
    @Override
    public CommitResult<T> commit(final StateCommitRequest<T> request) {
        Objects.requireNonNull(request, "request");
        byte[] encoded = codec.encode(request.payload());
        try (Connection connection = database.connection()) {
            boolean originalAutoCommit = connection.getAutoCommit();
            connection.setAutoCommit(false);
            try {
                validateLease(connection, request.lease());
                // 等待租约行锁期间，同请求可能已由另一事务提交；必须在 CAS 前重读收据。
                CommitResult<T> replay = replayIfPresent(connection, request, encoded);
                if (replay != null) {
                    connection.commit();
                    return replay;
                }
                StateVersion actual = currentVersion(connection, request.resource());
                if (!actual.equals(request.expectedVersion())) {
                    throw new OwnershipException(OwnershipErrorCode.VERSION_CONFLICT, "state version conflict");
                }
                StateVersion next = actual.next();
                writeStateAndReceipt(connection, request, next, encoded);
                connection.commit();
                return new CommitResult<>(true, false, next, request.payload());
            } catch (SQLException | RuntimeException failure) {
                PostgresqlOwnershipSupport.rollback(connection, failure);
                if (failure instanceof SQLException sqlFailure) {
                    throw PostgresqlOwnershipSupport.failure("PostgreSQL state commit failed", sqlFailure);
                }
                throw failure;
            } finally {
                try {
                    connection.setAutoCommit(originalAutoCommit);
                } catch (SQLException failure) {
                    throw PostgresqlOwnershipSupport.failure("PostgreSQL state commit cleanup failed", failure);
                }
            }
        } catch (SQLException failure) {
            throw PostgresqlOwnershipSupport.failure("PostgreSQL state commit failed", failure);
        }
    }

    private void validateLease(final Connection connection, final OwnershipLease lease) throws SQLException {
        String sql = "select process_id, incarnation_id, epoch, expires_at from " + database.ownershipTable()
                + " where resource_type=? and resource_id=? and generation=? for update";
        try (PreparedStatement statement = connection.prepareStatement(sql)) {
            PostgresqlOwnershipSupport.bindResource(statement, lease.resource(), 1);
            try (ResultSet result = statement.executeQuery()) {
                if (!result.next()) {
                    throw new OwnershipException(OwnershipErrorCode.STALE_FENCE, "resource has no ownership lease");
                }
                OwnershipLease current = PostgresqlOwnershipSupport.lease(result, lease.resource());
                if (!sameLease(current, lease)
                        || !current.validAt(PostgresqlOwnershipSupport.databaseNow(connection))) {
                    throw new OwnershipException(OwnershipErrorCode.STALE_FENCE, "stale or expired ownership lease");
                }
            }
        }
    }

    private CommitResult<T> replayIfPresent(final Connection connection, final StateCommitRequest<T> request,
            final byte[] encoded) throws SQLException {
        String sql = "select expected_version, request_payload, new_version, result_payload from "
                + database.requestTable() + " where resource_type=? and resource_id=? and generation=? and request_id=?";
        try (PreparedStatement statement = connection.prepareStatement(sql)) {
            PostgresqlOwnershipSupport.bindResource(statement, request.resource(), 1);
            statement.setString(4, request.requestId());
            try (ResultSet result = statement.executeQuery()) {
                if (!result.next()) {
                    return null;
                }
                if (result.getLong("expected_version") != request.expectedVersion().value()
                        || !Arrays.equals(result.getBytes("request_payload"), encoded)) {
                    throw new OwnershipException(OwnershipErrorCode.REQUEST_CONFLICT, "request id was reused with a different payload");
                }
                return new CommitResult<>(false, true, new StateVersion(result.getLong("new_version")),
                        codec.decode(result.getBytes("result_payload")));
            }
        }
    }

    private StateVersion currentVersion(final Connection connection, final OwnershipResource resource) throws SQLException {
        String sql = "select version from " + database.stateTable()
                + " where resource_type=? and resource_id=? and generation=? for update";
        try (PreparedStatement statement = connection.prepareStatement(sql)) {
            PostgresqlOwnershipSupport.bindResource(statement, resource, 1);
            try (ResultSet result = statement.executeQuery()) {
                return result.next() ? new StateVersion(result.getLong(1)) : StateVersion.initial();
            }
        }
    }

    private void writeStateAndReceipt(final Connection connection, final StateCommitRequest<T> request,
            final StateVersion next, final byte[] payload) throws SQLException {
        // 租约锁和 CAS 已在本事务内校验；收据直接使用实际写入行，避免再次往返和传输载荷。
        String sql = "with written as (insert into " + database.stateTable()
                + " (resource_type, resource_id, generation, version, payload) values (?, ?, ?, ?, ?)"
                + " on conflict (resource_type, resource_id, generation) do update"
                + " set version=excluded.version, payload=excluded.payload"
                + " returning resource_type, resource_id, generation, version, payload)"
                + " insert into " + database.requestTable()
                + " (resource_type, resource_id, generation, request_id, expected_version,"
                + " request_payload, new_version, result_payload)"
                + " select resource_type, resource_id, generation, ?, ?, payload, version, payload from written";
        try (PreparedStatement statement = connection.prepareStatement(sql)) {
            PostgresqlOwnershipSupport.bindResource(statement, request.resource(), 1);
            statement.setLong(4, next.value());
            statement.setBytes(5, payload);
            statement.setString(6, request.requestId());
            statement.setLong(7, request.expectedVersion().value());
            statement.executeUpdate();
        }
    }

    private static boolean sameLease(final OwnershipLease left, final OwnershipLease right) {
        return left.resource().equals(right.resource()) && left.owner().equals(right.owner())
                && left.epoch() == right.epoch();
    }
}
