package group.zn.zero.ownership.rpc;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.rpc.discovery.RpcServiceQuery;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.spi.RpcTransport;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;
import org.junit.jupiter.api.Test;

/** 确定性排队/路由/跨进程期限合同；模拟时钟与传输，不冒充真实Kafka证据。 @author zn */
class OwnerRpcDeadlineTest {
    /** 入队不是发送，过期队列工作不能再读取路由或取得传输资源。 */
    @Test void queueConsumesDeadlineBeforeRouteOrSend() {
        var h = new Harness();
        var client = h.client();
        var result = client.commit(h.fixture.command("id", 0, "value"), "trace").toCompletableFuture();
        h.advance(100);
        h.queue.run();
        timedOut(result);
        assertEquals(0, h.lookups);
        assertEquals(0, h.transport.sends);
        assertTrue(client.stop().toCompletableFuture().isDone());
    }

    /** 路由IO消耗后不能重新获得完整发送预算。 */
    @Test void exhaustedLookupDoesNotSend() {
        var h = new Harness(); h.routeMillis = 75;
        var client = h.client();
        var result = client.commit(h.fixture.command("id", 0, "value"), "trace").toCompletableFuture();
        h.advance(25); h.queue.run();
        timedOut(result);
        assertEquals(1, h.lookups);
        assertEquals(0, h.transport.sends);
        assertTrue(client.stop().toCompletableFuture().isDone());
    }

    /** 接收端看到原上游绝对期限；观察取消不提前完成真实传输或排空。 */
    @Test void shorterParentBudgetTravelsAcrossQueueAndRoute() {
        var h = new Harness(); h.routeMillis = 5;
        var client = h.client();
        var result = client.commit(h.fixture.command("id", 0, "value"), "trace", Duration.ofMillis(40))
                .toCompletableFuture();
        h.advance(10); h.queue.run();
        assertEquals(h.start.plusMillis(40), h.transport.last.timeoutAt());
        assertEquals(Duration.ofMillis(25), Duration.between(h.clock.instant(), h.transport.last.timeoutAt()));
        result.cancel(true);
        var drained = client.stop().toCompletableFuture();
        assertFalse(drained.isDone());
        assertFalse(h.transport.pending.isCancelled());
        h.transport.pending.completeExceptionally(new IllegalStateException("result unknown"));
        assertTrue(drained.isDone());
        assertEquals(1, h.transport.sends);
    }

    /** 上游不能放宽本客户端配置；本地墙钟回退也不续期。 */
    @Test void configuredBudgetCapsParentAndClockRollback() {
        var h = new Harness();
        var client = h.client();
        var result = client.commit(h.fixture.command("id", 0, "value"), "trace", Duration.ofSeconds(1))
                .toCompletableFuture();
        h.advance(30); h.clock.now = h.start.minusSeconds(1); h.queue.run();
        assertEquals(h.clock.instant().plusMillis(70), h.transport.last.timeoutAt());
        assertTrue(h.transport.last.timeoutAt().isBefore(h.start.plusMillis(100)));
        h.transport.pending.completeExceptionally(new IllegalStateException("unknown"));
        assertThrows(CompletionException.class, result::join);
        assertTrue(client.stop().toCompletableFuture().isDone());

        var expired = new Harness();
        var second = expired.client();
        var late = second.commit(expired.fixture.command("id", 0, "value"), "trace").toCompletableFuture();
        expired.advance(100); expired.clock.now = expired.start.minusSeconds(1); expired.queue.run();
        timedOut(late);
        assertEquals(0, expired.lookups);
        assertTrue(second.stop().toCompletableFuture().isDone());
    }

    /** 零明确表示过期；负数非法，墙钟前跳不延后原截止时间。 */
    @Test void zeroAndForwardClockExpiryNeverSend() {
        var h = new Harness();
        var client = h.client();
        var command = h.fixture.command("id", 0, "value");
        assertThrows(IllegalArgumentException.class, () -> client.commit(command, "trace", Duration.ofNanos(-1)));
        var zero = client.commit(command, "trace", Duration.ZERO).toCompletableFuture();
        h.queue.run(); timedOut(zero);
        var forward = client.commit(command, "trace").toCompletableFuture();
        h.clock.now = h.clock.now.plusSeconds(1); h.queue.run(); timedOut(forward);
        assertEquals(0, h.lookups);
        assertEquals(0, h.transport.sends);
        assertTrue(client.stop().toCompletableFuture().isDone());
    }

    private static void timedOut(final CompletableFuture<?> result) {
        var failure = assertThrows(CompletionException.class, result::join);
        assertEquals(RpcErrorCode.REQUEST_TIMEOUT, ((ZeroException) failure.getCause()).errorCode());
    }

    /** 单线程假时钟；无sleep、无后台资源。 */
    private static final class Harness {
        private final OwnerRpcFixture fixture = new OwnerRpcFixture();
        private final OwnerRpcFixture.QueueExecutor queue = new OwnerRpcFixture.QueueExecutor();
        private final PendingTransport transport = new PendingTransport();
        private final Instant start = Instant.now();
        private final MutableClock clock = new MutableClock(start);
        private long nanos;
        private int lookups;
        private int routeMillis;

        void advance(final int millis) { nanos += millis * 1_000_000L; clock.now = clock.now.plusMillis(millis); }

        OwnerRpcClient client() {
            var query = RpcServiceQuery.of(OwnerRpcRouteResolver.SERVICE, 1).withTransport("kafka");
            var resolver = new OwnerRpcRouteResolver(fixture.routes, query, route -> {
                lookups++; advance(routeMillis);
                return List.of(OwnerRpcFixture.instance("node-a", "boot-a", "topic-a"));
            });
            return new OwnerRpcClient(resolver, transport, "reply", Duration.ofMillis(100), null,
                    queue, 1, clock, () -> nanos);
        }
    }

    /** 只记录真正请求阶段，显式由测试完成。 */
    private static final class PendingTransport implements RpcTransport {
        private final CompletableFuture<RpcResponse> pending = new CompletableFuture<>();
        private RpcRequest last;
        private int sends;
        @Override public String name() { return "deadline-test"; }
        @Override public CompletionStage<RpcResponse> request(final RpcRequest request) {
            sends++; last = request; return pending;
        }
        @Override public CompletionStage<Void> oneway(final RpcRequest request) { throw new AssertionError("oneway"); }
    }

    /** 可控UTC墙钟，用于独立于单调计数模拟前跳与回退。 */
    private static final class MutableClock extends Clock {
        private Instant now;
        MutableClock(final Instant now) { this.now = now; }
        @Override public ZoneId getZone() { return ZoneOffset.UTC; }
        @Override public Clock withZone(final ZoneId zone) { return this; }
        @Override public Instant instant() { return now; }
    }
}
