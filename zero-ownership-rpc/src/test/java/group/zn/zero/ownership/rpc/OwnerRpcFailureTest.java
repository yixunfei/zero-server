package group.zn.zero.ownership.rpc;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import group.zn.zero.ownership.CommitResult;
import group.zn.zero.ownership.FencedStateStore;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.OwnershipException;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.StateCommitRequest;
import group.zn.zero.ownership.StateSnapshot;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.time.Duration;
import java.time.Instant;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicBoolean;
import org.junit.jupiter.api.Test;

/** 失败与关闭必须保持存储和生命周期边界。 @author zn */
class OwnerRpcFailureTest {
    /** 排队后授权丢失必须重新检查，不能依赖入队前结果。 */
    @Test void queuedAuthorizationChangeRejectsWithoutWriting() {
        var f = new OwnerRpcFixture();
        var allowed = new AtomicBoolean(true);
        var receiver = new OwnerRpcReceiver(f.process, f.resource, "topic-a", f.owners, f.states,
                request -> allowed.get(), f.queue, 1);
        var result = receiver.handle(f.request(f.lease, f.command("id", 0, "value"))).toCompletableFuture();
        allowed.set(false);
        f.queue.run();
        assertEquals(OwnershipErrorCode.INVALID_REQUEST, result.join().errorCode());
        assertTrue(f.states.read(f.resource).isEmpty());
    }

    /** 已到期请求不会读取或修改状态。 */
    @Test void expiredRequestDoesNotCommit() {
        var f = new OwnerRpcFixture();
        var original = f.request(f.lease, f.command("id", 0, "value"));
        var expired = new RpcRequest(original.correlationId(), original.replyTopic(), original.serviceName(),
                original.methodName(), original.traceId(), Instant.EPOCH, original.mode(), original.topic(),
                original.group(), original.partitionKey(), original.payload());
        var result = f.receiver.handle(expired).toCompletableFuture();
        f.queue.run();
        assertEquals(RpcErrorCode.REQUEST_TIMEOUT, result.join().errorCode());
        assertTrue(f.states.read(f.resource).isEmpty());
    }

    /** 状态依赖失败必须返回明确错误，不能编码成功回执。 */
    @Test void unavailableStorageNeverAcknowledges() {
        var f = new OwnerRpcFixture();
        var receiver = new OwnerRpcReceiver(f.process, f.resource, "topic-a", f.owners, unavailable(),
                request -> true, f.queue, 1);
        var result = receiver.handle(f.request(f.lease, f.command("id", 0, "value"))).toCompletableFuture();
        f.queue.run();
        assertEquals(OwnershipErrorCode.STORAGE_UNAVAILABLE, result.join().errorCode());
        assertEquals(0, result.join().payload().length);
    }

    /** 恢复失败释放已取得租约，不公布路由。 */
    @Test void failedRestoreRollsBackOwnership() {
        var f = new OwnerRpcFixture();
        f.owners.release(f.lease); f.routes.withdraw(f.lease);
        var stopped = new AtomicBoolean();
        var session = new OwnerLeaseSession<>(f.owners, f.routes, unavailable(), f.resource, f.process,
                "topic-a", Duration.ofMinutes(1), () -> stopped.set(true));
        assertThrows(OwnershipException.class, () -> session.start(false));
        assertTrue(stopped.get());
        assertTrue(f.owners.current(f.resource, Instant.now()).isEmpty());
        assertTrue(f.routes.resolve(f.resource).isEmpty());
    }

    /** 续约丢失停止准入并保持失败状态，不自行抢回所有权。 */
    @Test void renewalLossStopsAdmissionAndCannotRestart() {
        var f = new OwnerRpcFixture();
        f.owners.release(f.lease); f.routes.withdraw(f.lease);
        var stopped = new AtomicBoolean();
        var session = new OwnerLeaseSession<>(f.owners, f.routes, f.states, f.resource, f.process,
                "topic-a", Duration.ofMinutes(1), () -> stopped.set(true));
        session.start(false);
        assertFalse(stopped.get());
        f.owners.release(f.owners.current(f.resource, Instant.now()).orElseThrow());
        assertThrows(OwnershipException.class, session::renew);
        assertTrue(stopped.get());
        assertThrows(IllegalStateException.class, session::renew);
        assertThrows(IllegalStateException.class, session::currentLease);
        assertThrows(IllegalStateException.class, () -> session.start(true));
        session.close();
    }

    private static FencedStateStore<String> unavailable() {
        return new FencedStateStore<>() {
            /** 查询失败同样不得伪装成未观察到。 */
            @Override public Optional<group.zn.zero.ownership.StateCommitReceipt<String>> findReceipt(
                    final group.zn.zero.ownership.StateCommitKey key) {
                throw new OwnershipException(OwnershipErrorCode.STORAGE_UNAVAILABLE, "test unavailable");
            }
            /** 模拟故障，不返回空状态掩盖依赖失败。 */
            @Override public Optional<StateSnapshot<String>> read(final OwnershipResource resource) {
                throw new OwnershipException(OwnershipErrorCode.STORAGE_UNAVAILABLE, "test unavailable");
            }
            /** 模拟故障，无法确认提交成功。 */
            @Override public CommitResult<String> commit(final StateCommitRequest<String> request) {
                throw new OwnershipException(OwnershipErrorCode.STORAGE_UNAVAILABLE, "test unavailable");
            }
        };
    }
}
