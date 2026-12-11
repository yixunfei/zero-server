package group.zn.zero.ownership.rpc;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.ownership.FencedStateStore;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.ProcessIncarnation;
import group.zn.zero.ownership.StateCommitRequest;
import group.zn.zero.ownership.StateSnapshot;
import group.zn.zero.ownership.CommitResult;
import group.zn.zero.ownership.OwnershipResource;
import java.time.Duration;
import java.util.Optional;
import org.junit.jupiter.api.Test;

/** 接收 fence、事务 fence、CAS 与显式重放的行为验收。 @author zn */
class OwnerRpcContractTest {
    /** 回执只能在任务和实际存储提交后完成。 */
    @Test void commitsThenAcknowledgesAndReplays() {
        var f = new OwnerRpcFixture();
        var request = f.request(f.lease, f.command("id", 0, "状态"));
        var response = f.receiver.handle(request).toCompletableFuture();
        assertFalse(response.isDone());
        assertTrue(f.states.read(f.resource).isEmpty());
        f.queue.run();
        assertEquals(SystemErrorCode.OK, response.join().errorCode());
        assertTrue(OwnerRpcCodec.decodeResult(response.join().payload()).committed());
        var replay = f.receiver.handle(request).toCompletableFuture();
        f.queue.run();
        assertTrue(OwnerRpcCodec.decodeResult(replay.join().payload()).replayed());
        assertEquals(1, f.states.read(f.resource).orElseThrow().version().value());
    }

    /** 排队期间失去租约，不能进入提交。 */
    @Test void rejectsLeaseTransferredWhileQueued() {
        var f = new OwnerRpcFixture();
        var result = f.receiver.handle(f.request(f.lease, f.command("late", 0, "old"))).toCompletableFuture();
        f.owners.release(f.lease);
        f.owners.claim(f.resource, new ProcessIncarnation("node-b", "boot-b"), Duration.ofMinutes(1));
        f.queue.run();
        assertEquals(OwnershipErrorCode.STALE_FENCE, result.join().errorCode());
        assertTrue(f.states.read(f.resource).isEmpty());
    }

    /** 接收 fence 后切主，真正存储提交仍必须拒绝。 */
    @Test void storageFenceRejectsTransferAfterReceiveCheck() {
        var f = new OwnerRpcFixture();
        FencedStateStore<String> intercept = new FencedStateStore<>() {
            /** 原样查询，不触发测试的提交拦截。 */
            @Override public Optional<group.zn.zero.ownership.StateCommitReceipt<String>> findReceipt(
                    final group.zn.zero.ownership.StateCommitKey key) { return f.states.findReceipt(key); }
            /** 测试读取委托，无变更。 */
            @Override public Optional<StateSnapshot<String>> read(final OwnershipResource key) { return f.states.read(key); }
            /** 在真正提交前确定性转移租约。 */
            @Override public CommitResult<String> commit(final StateCommitRequest<String> request) {
                f.owners.release(f.lease);
                f.owners.claim(f.resource, new ProcessIncarnation("node-b", "boot-b"), Duration.ofMinutes(1));
                return f.states.commit(request);
            }
        };
        var receiver = new OwnerRpcReceiver(f.process, f.resource, "topic-a", f.owners, intercept,
                request -> true, f.queue, 1);
        var result = receiver.handle(f.request(f.lease, f.command("race", 0, "old"))).toCompletableFuture();
        f.queue.run();
        assertEquals(OwnershipErrorCode.STALE_FENCE, result.join().errorCode());
        assertTrue(f.states.read(f.resource).isEmpty());
    }

    /** 同 processId 重启后的旧 incarnation 不得被本实例执行。 */
    @Test void rejectsWrongIncarnationAndResourceGeneration() {
        var f = new OwnerRpcFixture();
        var wrong = new group.zn.zero.ownership.OwnershipLease(f.resource,
                new ProcessIncarnation("node-a", "old-boot"), f.lease.epoch(), f.lease.expiresAt());
        var result = f.receiver.handle(f.request(wrong, f.command("id", 0, "old"))).toCompletableFuture();
        f.queue.run();
        assertEquals(OwnershipErrorCode.WRONG_OWNER, result.join().errorCode());
        var oldResource = new OwnershipResource("document", "one", 0);
        var oldLease = f.owners.acquire(oldResource, f.process, Duration.ofMinutes(1));
        var old = new OwnedStateCommand(oldResource, "old", group.zn.zero.ownership.StateVersion.initial(), "old");
        var generation = f.receiver.handle(f.request(oldLease, old)).toCompletableFuture();
        f.queue.run();
        assertEquals(OwnershipErrorCode.WRONG_OWNER, generation.join().errorCode());
        assertTrue(f.states.read(f.resource).isEmpty());
    }

    /** 同 ID 不同内容与错误 CAS 均有独立机器码。 */
    @Test void distinguishesRequestAndVersionConflicts() {
        var f = new OwnerRpcFixture();
        var first = f.receiver.handle(f.request(f.lease, f.command("id", 0, "value"))).toCompletableFuture();
        f.queue.run();
        assertEquals(SystemErrorCode.OK, first.join().errorCode());
        var duplicate = f.receiver.handle(f.request(f.lease, f.command("id", 0, "changed"))).toCompletableFuture();
        var version = f.receiver.handle(f.request(f.lease, f.command("new-id", 0, "value"))).toCompletableFuture();
        f.queue.run();
        assertEquals(OwnershipErrorCode.REQUEST_CONFLICT, duplicate.join().errorCode());
        assertEquals(OwnershipErrorCode.VERSION_CONFLICT, version.join().errorCode());
        assertEquals("value", f.states.read(f.resource).orElseThrow().value());
    }

    /** 取消调用方副本不能释放实际容量，关闭屏障等待真正完成。 */
    @Test void cancellationDoesNotReleaseCapacityAndStopDrains() {
        var f = new OwnerRpcFixture();
        var request = f.request(f.lease, f.command("id", 0, "value"));
        var first = f.receiver.handle(request).toCompletableFuture();
        first.cancel(true);
        f.receiver.handle(request);
        assertEquals(OwnershipErrorCode.OVERLOADED, f.receiver.handle(request).toCompletableFuture().join().errorCode());
        var stopped = f.receiver.stop().toCompletableFuture();
        assertFalse(stopped.isDone());
        assertEquals(OwnershipErrorCode.CLOSED, f.receiver.handle(request).toCompletableFuture().join().errorCode());
        f.queue.run();
        assertTrue(stopped.isDone());
        assertEquals("value", f.states.read(f.resource).orElseThrow().value());
    }

    /** 传输认证后的精确权限检查失败不入队、不触碰状态。 */
    @Test void authorizationFailureDoesNotDispatch() {
        var f = new OwnerRpcFixture();
        var receiver = new OwnerRpcReceiver(f.process, f.resource, "topic-a", f.owners, f.states,
                request -> false, f.queue, 1);
        var response = receiver.handle(f.request(f.lease, f.command("id", 0, "value"))).toCompletableFuture().join();
        assertEquals(OwnershipErrorCode.INVALID_REQUEST, response.errorCode());
        assertTrue(f.queue.tasks.isEmpty());
    }

    /** 正常租约会话恢复已有数据，关闭后精确撤销路由与释放。 */
    @Test void genericSessionRestoresStructuredStateAndRejectsInactiveLease() {
        var f = new OwnerRpcFixture();
        var states = new group.zn.zero.ownership.InMemoryFencedStateStore<Integer>(f.owners);
        states.commit(new StateCommitRequest<>(f.resource, f.lease,
                group.zn.zero.ownership.StateVersion.initial(), "numeric", 42));
        f.owners.release(f.lease); f.routes.withdraw(f.lease);
        var session = new OwnerLeaseSession<>(f.owners, f.routes, states, f.resource, f.process,
                "numeric-owner", Duration.ofMinutes(1), () -> { });
        assertThrows(IllegalStateException.class, session::currentLease);
        assertEquals(42, session.start(false).orElseThrow().value());
        assertEquals(f.process, session.currentLease().owner());
        session.renew();
        f.owners.assertCurrent(session.currentLease());
        session.close();
        assertThrows(IllegalStateException.class, session::currentLease);
        assertTrue(f.routes.resolve(f.resource).isEmpty());
    }

    /** 原字符串调用方仍使用同一租约恢复/撤销路径。 */
    @Test void leaseLifecycleRestoresAndReleases() {
        var f = new OwnerRpcFixture();
        f.owners.release(f.lease); f.routes.withdraw(f.lease);
        var session = new OwnerLeaseSession<>(f.owners, f.routes, f.states, f.resource, f.process, "topic-a",
                Duration.ofMinutes(1), () -> f.receiver.stop());
        assertTrue(session.start(true).isEmpty());
        session.renew();
        assertTrue(f.routes.resolve(f.resource).isPresent());
        session.close(); session.close();
        assertTrue(f.routes.resolve(f.resource).isEmpty());
        assertTrue(f.owners.current(f.resource, java.time.Instant.now()).isEmpty());
        assertThrows(IllegalStateException.class, () -> session.start(false));
    }
}
