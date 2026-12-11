package group.zn.zero.ownership.rpc;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.security.RpcRequestGate;
import group.zn.zero.rpc.spi.RpcTransport;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityContextBridge;
import group.zn.zero.security.SecurityMetadataAssertion;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.atomic.AtomicLong;
import org.junit.jupiter.api.Test;

/** 真签名与真实内存CAS，队列/传输为确定性替身，不冒充外部Kafka证据。 @author zn */
class OwnerRpcSignedBoundaryTest {
    /** 客户端异步捕获身份、绑定命令，接收门拒绝篡改；观察取消仍等待实际提交。 */
    @Test void signedOwnerCommitRejectsTamperingAndDrainsActualWork() {
        var f = new OwnerRpcFixture();
        var sender = new OwnerRpcFixture.QueueExecutor();
        var verifierQueue = new OwnerRpcFixture.QueueExecutor();
        var key = SecurityMetadataAssertion.digest(new byte[32]);
        var gate = new RpcRequestGate(1, OwnerRpcCodec.MAX_BYTES, Set.of("trusted"),
                SecurityMetadataAssertion.verifier(key), verifierQueue);
        var route = new RpcRequestGate.Route(OwnerRpcRouteResolver.SERVICE, OwnerRpcRouteResolver.METHOD,
                "topic-a", "group-a", "reply.", "write");
        var handler = gate.protect(route, (request, identity, remaining) -> SecurityContextBridge.with(identity,
                () -> f.receiver.handle(request, remaining)));
        var transport = new CapturingTransport(handler);
        var client = new OwnerRpcClient(f.resolver(List.of(OwnerRpcFixture.instance("node-a", "boot-a", "topic-a"))),
                transport, "reply." + "a".repeat(32), Duration.ofSeconds(3), key, sender, 1);
        Instant now = Instant.now();
        var identity = new SecurityContext("trusted", now, now.plusSeconds(60), "tcp", "peer", "peer",
                "original", "original", Set.of("write"), Map.of());
        var first = SecurityContextBridge.with(identity, () -> client.commit(f.command("id", 0, "value"), "trace"));
        assertTrue(SecurityContextBridge.current().isEmpty());
        sender.run(); verifierQueue.run();
        var signed = transport.last;
        assertTrue(signed.securityMetadata().assertionReference().startsWith("rpc-request-v1:"));
        assertEquals(signed.correlationId(), signed.securityMetadata().correlationId());
        assertEquals("trace", signed.securityMetadata().traceId());
        assertTrue(SecurityContextBridge.current().isEmpty());
        first.toCompletableFuture().cancel(true);
        assertFalse(first.toCompletableFuture().isDone());
        f.queue.run();
        assertTrue(first.toCompletableFuture().join().committed());
        var altered = new RpcRequest(signed.correlationId(), signed.replyTopic(), signed.serviceName(), signed.methodName(),
                signed.traceId(), signed.timeoutAt(), signed.mode(), signed.topic(), signed.group(), signed.partitionKey(),
                signed.securityMetadata(), OwnerRpcCodec.encode(new OwnerRpcEnvelope(f.lease, f.command("other", 1, "tampered"))));
        assertEquals(RpcErrorCode.INVALID_REQUEST, handler.handle(altered).toCompletableFuture().join().errorCode());
        assertTrue(verifierQueue.tasks.isEmpty());
        assertEquals("value", f.states.read(f.resource).orElseThrow().value());

        var replay = handler.handle(signed);
        verifierQueue.run();
        gate.stop();
        assertFalse(gate.drained().toCompletableFuture().isDone());
        f.queue.run();
        assertTrue(OwnerRpcCodec.decodeResult(replay.toCompletableFuture().join().payload()).replayed());
        assertTrue(gate.drained().toCompletableFuture().isDone());
        assertTrue(client.stop().toCompletableFuture().isDone());
    }

    /** 原接收门期限在排队中耗尽，即使绝对时间仍有效，也不得提交。 */
    @Test void receiverUsesOriginalMonotonicBudgetBeforeCommit() {
        var f = new OwnerRpcFixture();
        var remaining = new AtomicLong(100);
        var result = f.receiver.handle(f.request(f.lease, f.command("id", 0, "value")), remaining::get);
        remaining.set(0); f.queue.run();
        assertEquals(RpcErrorCode.REQUEST_TIMEOUT, result.toCompletableFuture().join().errorCode());
        assertTrue(f.states.read(f.resource).isEmpty());
        var checks = new AtomicLong(2);
        var afterFence = f.receiver.handle(f.request(f.lease, f.command("next", 0, "value")), checks::decrementAndGet);
        f.queue.run();
        assertEquals(RpcErrorCode.REQUEST_TIMEOUT, afterFence.toCompletableFuture().join().errorCode());
        assertTrue(f.states.read(f.resource).isEmpty());
        assertTrue(f.receiver.stop().toCompletableFuture().isDone());
    }

    /** 只桥接到受测门；不创建网络、计时器或后台线程。 */
    private static final class CapturingTransport implements RpcTransport {
        private final group.zn.zero.rpc.spi.RpcHandler handler;
        private RpcRequest last;
        CapturingTransport(final group.zn.zero.rpc.spi.RpcHandler handler) { this.handler = handler; }
        @Override public String name() { return "signed-boundary-test"; }
        @Override public CompletionStage<RpcResponse> request(final RpcRequest request) {
            last = request; return handler.handle(request);
        }
        @Override public CompletionStage<Void> oneway(final RpcRequest request) { throw new AssertionError("oneway"); }
    }
}
