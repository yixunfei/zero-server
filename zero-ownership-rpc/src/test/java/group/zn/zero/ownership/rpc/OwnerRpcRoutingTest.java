package group.zn.zero.ownership.rpc;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.OwnershipException;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.rpc.spi.RpcTransport;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;
import org.junit.jupiter.api.Test;

/** 精确路由、发送回执和队列生命周期测试；不代表真实 Kafka 验收。 @author zn */
class OwnerRpcRoutingTest {
    /** 多实例快照仅选择权威 owner，不受轮询游标影响。 */
    @Test void selectsOnlyExactOwnerAcrossRepeatedCalls() {
        var f = new OwnerRpcFixture();
        var resolver = f.resolver(List.of(OwnerRpcFixture.instance("node-b", "boot-b", "topic-b"),
                OwnerRpcFixture.instance("node-a", "boot-a", "topic-a")));
        for (int i = 0; i < 5; i++) assertEquals(f.process, resolver.resolve(f.resource).lease().owner());
    }

    /** 旧进程代际或空快照不能退回其他健康实例。 */
    @Test void rejectsMissingOrStaleProvider() {
        var f = new OwnerRpcFixture();
        for (var instances : List.of(List.of(OwnerRpcFixture.instance("node-a", "old-boot", "topic-a")),
                List.of(OwnerRpcFixture.instance("node-b", "boot-b", "topic-b")))) {
            assertEquals(OwnershipErrorCode.ROUTE_UNAVAILABLE,
                    assertThrows(OwnershipException.class, () -> f.resolver(instances).resolve(f.resource)).errorCode());
        }
    }

    /** 重复实例或同 request topic 的不同实例均拒绝，避免错误竞争消费。 */
    @Test void rejectsAmbiguousOrSharedTopics() {
        var f = new OwnerRpcFixture();
        var owner = OwnerRpcFixture.instance("node-a", "boot-a", "topic-a");
        assertThrows(OwnershipException.class, () -> f.resolver(List.of(owner, owner)).resolve(f.resource));
        var other = OwnerRpcFixture.instance("node-b", "boot-b", "topic-a");
        assertThrows(OwnershipException.class, () -> f.resolver(List.of(owner, other)).resolve(f.resource));
        assertThrows(OwnershipException.class, () -> f.resolver(List.of(
                OwnerRpcFixture.instance("node-a", "boot-a", "wrong-topic"))).resolve(f.resource));
    }

    /** 无权威路由和无发现 provider 的拒绝码不同。 */
    @Test void noOwnerIsDistinctFromDiscoveryFailure() {
        var f = new OwnerRpcFixture();
        f.routes.withdraw(f.lease);
        var failure = assertThrows(OwnershipException.class, () -> f.resolver(List.of()).resolve(f.resource));
        assertEquals(OwnershipErrorCode.NO_OWNER, failure.errorCode());
    }

    /** 客户端完成取决于真实接收与提交，requestId 不复用 transport correlation。 */
    @Test void clientReturnsCommitAndUsesNewCorrelationForReplay() {
        var f = new OwnerRpcFixture();
        var queue = new OwnerRpcFixture.QueueExecutor();
        var transport = new Transport(f);
        var client = client(f, transport, queue);
        var command = f.command("stable-id", 0, "value");
        var first = client.commit(command, "trace").toCompletableFuture();
        queue.run();
        String correlation = transport.last.correlationId();
        assertFalse(first.isDone());
        f.queue.run();
        assertTrue(first.join().committed());
        var replay = client.commit(command, "trace").toCompletableFuture();
        queue.run(); f.queue.run();
        assertTrue(replay.join().replayed());
        assertFalse(correlation.equals(transport.last.correlationId()));
        assertEquals(2, transport.sends);
    }

    /** 传输失败只发送一次，调用方取消副本不提前释放名额。 */
    @Test void clientDoesNotRetryAndDoesNotCancelActualWork() {
        var f = new OwnerRpcFixture();
        var queue = new OwnerRpcFixture.QueueExecutor();
        var transport = new Transport(f);
        transport.pending = new CompletableFuture<>();
        var client = client(f, transport, queue);
        var command = f.command("id", 0, "value");
        var first = client.commit(command, "trace").toCompletableFuture();
        queue.run(); first.cancel(true);
        var overloaded = assertThrows(CompletionException.class,
                () -> client.commit(command, "trace").toCompletableFuture().join());
        assertEquals(OwnershipErrorCode.OVERLOADED, ((ZeroException) overloaded.getCause()).errorCode());
        assertFalse(transport.pending.isCancelled());
        var drained = client.stop().toCompletableFuture();
        assertFalse(drained.isDone());
        transport.pending.completeExceptionally(new IllegalStateException("offline"));
        assertTrue(drained.isDone());
        assertEquals(1, transport.sends);
    }

    /** 执行器明确拒绝时不能发送，名额和关闭屏障不会泄漏。 */
    @Test void executorRejectionReleasesAdmission() {
        var f = new OwnerRpcFixture();
        var transport = new Transport(f);
        var resolver = f.resolver(List.of(OwnerRpcFixture.instance("node-a", "boot-a", "topic-a")));
        var client = new OwnerRpcClient(resolver, transport, "reply", Duration.ofSeconds(3), null,
                task -> { throw new java.util.concurrent.RejectedExecutionException("closed"); }, 1);
        assertThrows(CompletionException.class, () -> client.commit(f.command("id", 0, "v"), "t")
                .toCompletableFuture().join());
        assertTrue(client.stop().toCompletableFuture().isDone());
        assertEquals(0, transport.sends);
    }

    private static OwnerRpcClient client(final OwnerRpcFixture f, final Transport transport,
            final OwnerRpcFixture.QueueExecutor queue) {
        return new OwnerRpcClient(f.resolver(List.of(OwnerRpcFixture.instance("node-a", "boot-a", "topic-a"))),
                transport, "reply", Duration.ofSeconds(3), null, queue, 1);
    }

    /** 传输替身仅用于可控完成信号；真实网络另由 external-tests 覆盖。 */
    private static final class Transport implements RpcTransport {
        /** 接收端 fixture。 */
        private final OwnerRpcFixture fixture;
        /** 最近请求。 */
        private RpcRequest last;
        /** 实际发送次数。 */
        private int sends;
        /** 可控真实完成屏障。 */
        private CompletableFuture<RpcResponse> pending;
        Transport(final OwnerRpcFixture fixture) { this.fixture = fixture; }
        /** @return 测试传输名。 */
        @Override public String name() { return "test"; }
        /** 记录真实发送并返回接收端结果或测试闸门。 */
        @Override public CompletionStage<RpcResponse> request(final RpcRequest request) {
            sends++; last = request;
            return pending == null ? fixture.receiver.handle(request) : pending;
        }
        /** 写入不能退化成 oneway。 */
        @Override public CompletionStage<Void> oneway(final RpcRequest request) { throw new AssertionError("oneway"); }
    }
}
