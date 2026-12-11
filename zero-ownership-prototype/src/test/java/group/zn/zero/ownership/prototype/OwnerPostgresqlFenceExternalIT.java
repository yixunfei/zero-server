package group.zn.zero.ownership.prototype;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import group.zn.zero.ownership.CommitResult;
import group.zn.zero.ownership.FencedStateStore;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.OwnershipException;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.ProcessIncarnation;
import group.zn.zero.ownership.StateCommitRequest;
import group.zn.zero.ownership.StateSnapshot;
import group.zn.zero.ownership.StateVersion;
import group.zn.zero.ownership.rpc.OwnedStateCommand;
import group.zn.zero.ownership.rpc.OwnerRpcCodec;
import group.zn.zero.ownership.rpc.OwnerRpcEnvelope;
import group.zn.zero.ownership.rpc.OwnerRpcReceiver;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import java.nio.file.Path;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;

/** 真实 PostgreSQL 的接收后切主竞争；无 sleeps，不用内存状态替代事务。 @author zn */
@EnabledIfEnvironmentVariable(named = "ZERO_OWNER_CONFIG_FILE", matches = ".+")
class OwnerPostgresqlFenceExternalIT {
    /** 两个独立 adapter 模拟不同进程，接收检查后才发生所有权转移。 */
    @Test void databaseFenceRejectsTakeoverAfterReceiveCheck() {
        var config = config();
        var oldDatabase = new OwnerPrototypeDatabase(config);
        var newDatabase = new OwnerPrototypeDatabase(config);
        var resource = resource();
        var oldProcess = new ProcessIncarnation("node-a", "old-boot");
        var newProcess = new ProcessIncarnation("node-b", "new-boot");
        var lease = oldDatabase.owners.acquire(resource, oldProcess, Duration.ofMinutes(1));
        var queue = new ArrayDeque<Runnable>();
        FencedStateStore<String> interleave = new FencedStateStore<>() {
            /** 读取原收据，不触发切主写入。 */
            @Override public Optional<group.zn.zero.ownership.StateCommitReceipt<String>> findReceipt(
                    final group.zn.zero.ownership.StateCommitKey key) { return oldDatabase.states.findReceipt(key); }
            /** 直接读取真实数据库，不维护第二份状态。 */
            @Override public Optional<StateSnapshot<String>> read(final OwnershipResource key) { return oldDatabase.states.read(key); }
            /** 接收检查已完成，此时切换权威 owner 后提交旧 token。 */
            @Override public CommitResult<String> commit(final StateCommitRequest<String> request) {
                assertTrue(newDatabase.owners.release(lease));
                newDatabase.owners.claim(resource, newProcess, Duration.ofMinutes(1));
                return oldDatabase.states.commit(request);
            }
        };
        var receiver = new OwnerRpcReceiver(oldProcess, resource, "test-topic", oldDatabase.owners,
                interleave, request -> true, queue::add, 1);
        var command = new OwnedStateCommand(resource, "late-request", StateVersion.initial(), "stale");
        var request = new RpcRequest("id", "reply", "zero.owned-state", "commit", "trace",
                Instant.now().plusSeconds(30), RpcMode.REQUEST_RESPONSE, "test-topic", "group", "key",
                OwnerRpcCodec.encode(new OwnerRpcEnvelope(lease, command)));
        var response = receiver.handle(request).toCompletableFuture();
        queue.remove().run();
        assertEquals(OwnershipErrorCode.STALE_FENCE, response.join().errorCode());
        assertTrue(newDatabase.states.read(resource).isEmpty());
        var current = newDatabase.owners.current(resource, Instant.now()).orElseThrow();
        assertTrue(newDatabase.states.commit(new StateCommitRequest<>(resource, current,
                StateVersion.initial(), "late-request", "fresh")).committed());
        assertEquals("fresh", oldDatabase.states.read(resource).orElseThrow().value());
        receiver.stop().toCompletableFuture().join();
        newDatabase.owners.release(current);
    }

    /** 收据随进程重启仍存在，旧 fence 不因 requestId 重放而获得权限。 */
    @Test void durableReceiptSurvivesIncarnationAndStillFencesOldOwner() {
        var first = new OwnerPrototypeDatabase(config());
        var resource = resource();
        var lease = first.owners.acquire(resource, new ProcessIncarnation("node-a", "first"), Duration.ofMinutes(1));
        var request = new StateCommitRequest<>(resource, lease, StateVersion.initial(), "request", "durable");
        assertTrue(first.states.commit(request).committed());
        first.owners.release(lease);
        var restarted = new OwnerPrototypeDatabase(config());
        var current = restarted.owners.claim(resource, new ProcessIncarnation("node-a", "second"), Duration.ofMinutes(1));
        assertEquals("durable", restarted.states.read(resource).orElseThrow().value());
        assertTrue(restarted.states.commit(new StateCommitRequest<>(resource, current, StateVersion.initial(), "request", "durable")).replayed());
        assertEquals(OwnershipErrorCode.STALE_FENCE, assertThrows(OwnershipException.class,
                () -> restarted.states.commit(request)).errorCode());
        assertEquals(OwnershipErrorCode.REQUEST_CONFLICT, assertThrows(OwnershipException.class,
                () -> restarted.states.commit(new StateCommitRequest<>(resource, current, StateVersion.initial(), "request", "changed"))).errorCode());
        assertEquals(OwnershipErrorCode.VERSION_CONFLICT, assertThrows(OwnershipException.class,
                () -> restarted.states.commit(new StateCommitRequest<>(resource, current, StateVersion.initial(), "different", "changed"))).errorCode());
        assertEquals(1, restarted.states.read(resource).orElseThrow().version().value());
        restarted.owners.release(current);
    }

    private static OwnerPrototypeSettings config() {
        return OwnerPrototypeSettings.load(Path.of(System.getenv("ZERO_OWNER_CONFIG_FILE")), "static");
    }

    /** 数据库真实锁等待超时返回不可用，事务不能留下状态或收据。 */
    @Test void databaseLockTimeoutDoesNotAcknowledgeOrLeavePartialState() throws Exception {
        var config = config();
        var database = new OwnerPrototypeDatabase(config);
        var resource = resource();
        var owner = new ProcessIncarnation("node-a", "locked");
        var lease = database.owners.acquire(resource, owner, Duration.ofMinutes(1));
        var source = new org.postgresql.ds.PGSimpleDataSource();
        source.setURL(config.value("databaseUrl")); source.setUser(config.value("databaseUser"));
        source.setPassword(java.nio.file.Files.readString(Path.of(config.value("databasePasswordFile"))).strip());
        try (var connection = source.getConnection(); var statement = connection.createStatement()) {
            connection.setAutoCommit(false);
            statement.execute("lock table " + config.value("tablePrefix") + "_ownership_lease in access exclusive mode");
            var request = new StateCommitRequest<>(resource, lease, StateVersion.initial(), "blocked", "value");
            assertEquals(OwnershipErrorCode.STORAGE_UNAVAILABLE,
                    assertThrows(OwnershipException.class, () -> database.states.commit(request)).errorCode());
            connection.rollback();
        }
        assertTrue(database.states.read(resource).isEmpty());
        assertTrue(database.states.commit(new StateCommitRequest<>(resource, lease,
                StateVersion.initial(), "blocked", "after-recovery")).committed());
        database.owners.release(lease);
    }

    private static OwnershipResource resource() {
        return new OwnershipResource("integration", UUID.randomUUID().toString(), 1);
    }
}
