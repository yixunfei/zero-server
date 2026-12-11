package group.zn.zero.ownership.postgresql;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.OwnershipException;
import group.zn.zero.ownership.OwnershipLease;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.ProcessIncarnation;
import group.zn.zero.ownership.StateCommitKey;
import group.zn.zero.ownership.StateCommitRequest;
import group.zn.zero.ownership.StateVersion;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.sql.SQLException;
import java.util.Properties;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.postgresql.ds.PGSimpleDataSource;

/** 真PG事务预算验收；显式选择此IT必须提供受保护材料，缺失不跳过。 @author zn */
class PostgresqlStateStorageBudgetExternalIT {
    private PGSimpleDataSource source;
    private String prefix;
    private static final OwnershipPayloadCodec<String> CODEC = new OwnershipPayloadCodec<>() {
        @Override public byte[] encode(final String value) { return value.getBytes(StandardCharsets.UTF_8); }
        @Override public String decode(final byte[] value) { return new String(value, StandardCharsets.UTF_8); }
    };

    @BeforeEach void prepare() throws Exception {
        var settings = new Properties();
        try (var input = Files.newInputStream(Path.of(System.getProperty("zero.external.postgres.settingsFile")))) { settings.load(input); }
        source = new PGSimpleDataSource(); source.setURL(settings.getProperty("jdbcUrl"));
        source.setUser(settings.getProperty("username")); source.setPassword(settings.getProperty("password"));
        source.setConnectTimeout(3); source.setSocketTimeout(5);
        prefix = "gquota_" + UUID.randomUUID().toString().replace("-", "");
    }

    @Test void countRejectionPreservesReplayAndSurvivesRestartAndExplicitGrowth() {
        var limits = new PostgresqlStateStorageLimits(2, 2, 15);
        var db = new PostgresqlOwnershipDatabase(source, prefix, limits);
        var leases = new PostgresqlOwnershipStore(db);
        var state = new PostgresqlFencedStateStore<>(db, CODEC);
        var resource = resource("main"); var lease = acquire(leases, resource);
        var first = request(lease, 0, "first", "aa");
        state.commit(first); state.commit(request(lease, 1, "second", "bbb"));
        assertUsage(db, 1, 2, 13);
        rejected(state, request(lease, 2, "third", "c"));
        assertEquals("bbb", state.read(resource).orElseThrow().value());
        assertTrue(state.commit(first).replayed());
        assertEquals("aa", state.findReceipt(new StateCommitKey(resource, "first")).orElseThrow().result().value());
        assertUsage(db, 1, 2, 13);
        leases.release(lease);
        var restarted = new PostgresqlOwnershipDatabase(source, prefix, limits);
        assertUsage(restarted, 1, 2, 13);
        var afterRestart = new PostgresqlOwnershipStore(restarted); var next = acquire(afterRestart, resource);
        rejected(new PostgresqlFencedStateStore<>(restarted, CODEC), request(next, 2, "third", "c"));
        assertThrows(IllegalArgumentException.class, () -> new PostgresqlOwnershipDatabase(source, prefix, new PostgresqlStateStorageLimits(2, 3, 20)));
        assertEquals(limits, restarted.storageUsage().limits());
        afterRestart.release(next);
        assertThrows(IllegalArgumentException.class, () -> new PostgresqlOwnershipDatabase(source, prefix, new PostgresqlStateStorageLimits(2, 1, 20)));
        var grown = new PostgresqlOwnershipDatabase(source, prefix, new PostgresqlStateStorageLimits(2, 3, 20));
        var active = new PostgresqlOwnershipStore(grown); var finalLease = acquire(active, resource);
        new PostgresqlFencedStateStore<>(grown, CODEC).commit(request(finalLease, 2, "third", "c"));
        assertUsage(grown, 1, 3, 13); active.release(finalLease);
    }

    @Test void byteAndStateBudgetsRollbackTheWholeCommit() {
        var db = new PostgresqlOwnershipDatabase(source, prefix, new PostgresqlStateStorageLimits(1, 10, 5));
        var leases = new PostgresqlOwnershipStore(db); var state = new PostgresqlFencedStateStore<>(db, CODEC);
        var lease = acquire(leases, resource("first"));
        rejected(state, request(lease, 0, "too-large", "aa"));
        assertUsage(db, 0, 0, 0); assertTrue(state.read(lease.resource()).isEmpty());
        assertTrue(state.findReceipt(new StateCommitKey(lease.resource(), "too-large")).isEmpty());
        state.commit(request(lease, 0, "fits", "x"));
        rejected(state, request(lease, 1, "larger", "yy"));
        assertUsage(db, 1, 1, 3); assertEquals("x", state.read(lease.resource()).orElseThrow().value());
        var other = acquire(leases, resource("second"));
        rejected(state, request(other, 0, "another-resource", ""));
        assertUsage(db, 1, 1, 3); leases.release(other); leases.release(lease);
    }

    @Test void independentResourcesCompeteForOnePersistentReceiptWithoutOverbooking() throws Exception {
        var db = new PostgresqlOwnershipDatabase(source, prefix, new PostgresqlStateStorageLimits(2, 1, 100));
        var leases = new PostgresqlOwnershipStore(db);
        var first = acquire(leases, resource("left")); var second = acquire(leases, resource("right"));
        var start = new CountDownLatch(1);
        try (var threads = Executors.newFixedThreadPool(2)) {
            var left = threads.submit(() -> race(db, first, start));
            var right = threads.submit(() -> race(db, second, start));
            start.countDown();
            assertEquals(1, left.get(5, TimeUnit.SECONDS) + right.get(5, TimeUnit.SECONDS));
        }
        assertUsage(db, 1, 1, 3); leases.release(first); leases.release(second);
    }

    @Test void existingRowsAreCountedAndFailedMigrationPreservesOriginalData() throws Exception {
        // 精确新表族模拟旧版两表；不删除现有环境或触发器。
        try (var connection = source.getConnection(); var statement = connection.createStatement()) {
            statement.execute("create table " + prefix + "_ownership_state (resource_type varchar(128),resource_id varchar(512),generation bigint,version bigint,payload bytea,primary key(resource_type,resource_id,generation))");
            statement.execute("create table " + prefix + "_ownership_request (resource_type varchar(128),resource_id varchar(512),generation bigint,request_id varchar(512),expected_version bigint,request_payload bytea,new_version bigint,result_payload bytea,primary key(resource_type,resource_id,generation,request_id))");
            statement.execute("insert into " + prefix + "_ownership_state values ('quota','legacy',1,1,decode('61','hex'))");
            statement.execute("insert into " + prefix + "_ownership_request values ('quota','legacy',1,'original',0,decode('61','hex'),1,decode('61','hex'))");
        }
        assertThrows(IllegalArgumentException.class, () -> new PostgresqlOwnershipDatabase(source, prefix, new PostgresqlStateStorageLimits(1, 1, 2)));
        var db = new PostgresqlOwnershipDatabase(source, prefix, new PostgresqlStateStorageLimits(1, 1, 3));
        assertUsage(db, 1, 1, 3);
        var readOnly = PostgresqlOwnershipDatabase.existingSchema(source, prefix);
        assertEquals("a", new PostgresqlFencedStateStore<>(readOnly, CODEC)
                .findReceipt(new StateCommitKey(resource("legacy"), "original")).orElseThrow().result().value());
        assertEquals(db.storageUsage(), readOnly.storageUsage());
    }

    @Test void budgetLocksAreDeferredUntilCommitWithoutAllowingOverbooking() throws Exception {
        var db = new PostgresqlOwnershipDatabase(source, prefix, new PostgresqlStateStorageLimits(1, 2, 100));
        try (var first = source.getConnection(); var second = source.getConnection()) {
            first.setAutoCommit(false); second.setAutoCommit(false);
            try {
                try (var statement = first.createStatement()) {
                    statement.execute("insert into " + prefix + "_ownership_state values ('quota','first',1,1,decode('61','hex'))");
                }
                // 若预算提前持锁，此独立状态写入会阻塞并触发原5秒socket期限。
                try (var statement = second.createStatement()) {
                    statement.execute("insert into " + prefix + "_ownership_state values ('quota','second',1,1,decode('61','hex'))");
                }
                assertUsage(db, 0, 0, 0); // 对外只显示已提交额度，不宣称预留。
                first.commit();
                assertEquals("ZB001", assertThrows(SQLException.class, second::commit).getSQLState());
                second.rollback(); assertUsage(db, 1, 0, 1);
                assertTrue(new PostgresqlFencedStateStore<>(db, CODEC).read(resource("second")).isEmpty());
            } finally { first.rollback(); second.rollback(); }
        }
    }

    private static int race(final PostgresqlOwnershipDatabase db, final OwnershipLease lease, final CountDownLatch start) throws Exception {
        if (!start.await(5, TimeUnit.SECONDS)) throw new AssertionError("race not released");
        try { new PostgresqlFencedStateStore<>(db, CODEC).commit(request(lease, 0, "same-key", "x")); return 1; }
        catch (OwnershipException failure) { assertEquals(OwnershipErrorCode.STORAGE_CAPACITY, failure.errorCode()); return 0; }
    }

    private static void assertUsage(final PostgresqlOwnershipDatabase db, final long states, final long receipts, final long bytes) {
        var usage = db.storageUsage(); assertEquals(states, usage.stateRecords());
        assertEquals(receipts, usage.receiptRecords()); assertEquals(bytes, usage.payloadBytes());
    }

    private static void rejected(final PostgresqlFencedStateStore<String> store, final StateCommitRequest<String> request) {
        assertEquals(OwnershipErrorCode.STORAGE_CAPACITY, assertThrows(OwnershipException.class, () -> store.commit(request)).errorCode());
    }

    private static OwnershipLease acquire(final PostgresqlOwnershipStore store, final OwnershipResource resource) {
        return store.acquire(resource, new ProcessIncarnation("quota", UUID.randomUUID().toString()), Duration.ofSeconds(15));
    }

    private static OwnershipResource resource(final String id) { return new OwnershipResource("quota", id, 1); }

    private static StateCommitRequest<String> request(final OwnershipLease lease, final long version, final String id, final String value) {
        return new StateCommitRequest<>(lease.resource(), lease, new StateVersion(version), id, value);
    }
}
