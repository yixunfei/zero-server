package group.zn.zero.rpc.security;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.local.InMemoryRpcTransport;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityMetadataAssertion;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;

/** 实际HMAC和本地注册契约；可控异步阶段仅验证竞争，不冒充Kafka通信。 */
class RpcRequestGateTest {
    private static final RpcRequestGate.Route ROUTE = new RpcRequestGate.Route(
            "inventory", "lookup", "test.request", "inventory-group", "test.reply.", "inventory#lookup");
    private final group.zn.zero.security.SecurityMetadataAssertion assertion = SecurityMetadataAssertion.digest(new byte[32]);

    private SecurityContext identity(final String subject, final Set<String> permissions) {
        Instant now = Instant.now();
        return new SecurityContext(subject, now.minusSeconds(1), now.plusSeconds(120), "kafka", "caller", "caller",
                "trace", "correlation", permissions, Map.of());
    }
    private RpcRequest request(final SecurityContext identity, final int bytes) {
        return RpcRequestAssertion.sign(new RpcRequest("correlation", "test.reply." + "a".repeat(32),
                "inventory", "lookup", "trace", Instant.now().plusSeconds(30), RpcMode.REQUEST_RESPONSE,
                "test.request", "inventory-group", "", null, new byte[bytes]), identity, assertion);
    }
    private RpcRequest request() { return request(identity("alice", Set.of(ROUTE.permission())), 4); }
    private RpcRequestGate gate(final java.util.concurrent.Executor executor) {
        return new RpcRequestGate(1, 32, Set.of("alice"), SecurityMetadataAssertion.verifier(assertion), executor);
    }
    private RpcResponse ok(final RpcRequest request) {
        return new RpcResponse(request.correlationId(), request.traceId(), SystemErrorCode.OK, request.payload());
    }

    @Test void scopedBindingInvokesBusinessWithVerifiedIdentityAndOriginalBudget() {
        var gate = gate(Runnable::run);
        var transport = new InMemoryRpcTransport();
        var calls = new AtomicInteger();
        var registration = transport.registerScoped(ROUTE.service(), ROUTE.method(), ROUTE.topic(), ROUTE.group(),
                gate.protect(ROUTE, (request, identity, remaining) -> {
                    assertEquals("alice", identity.subject()); assertTrue(remaining.getAsLong() > 0);
                    assertEquals(request.traceId(), identity.traceId()); calls.incrementAndGet();
                    return CompletableFuture.completedFuture(ok(request));
                }));
        assertEquals(SystemErrorCode.OK, transport.request(request()).toCompletableFuture().join().errorCode());
        assertEquals(1, calls.get()); assertEquals(0, gate.inFlight());
        gate.stop(); gate.drained().toCompletableFuture().join(); registration.close(); transport.close();
    }

    @Test void fixedRouteSubjectPermissionAndBodyBudgetRejectBeforeBusiness() {
        var gate = gate(Runnable::run);
        var calls = new AtomicInteger();
        RpcRequestGate.Handler business = (request, identity, remaining) -> {
            calls.incrementAndGet(); return CompletableFuture.completedFuture(ok(request));
        };
        for (var route : java.util.List.of(
                new RpcRequestGate.Route("other", ROUTE.method(), ROUTE.topic(), ROUTE.group(), ROUTE.replyPrefix(), ROUTE.permission()),
                new RpcRequestGate.Route(ROUTE.service(), "other", ROUTE.topic(), ROUTE.group(), ROUTE.replyPrefix(), ROUTE.permission()),
                new RpcRequestGate.Route(ROUTE.service(), ROUTE.method(), "other", ROUTE.group(), ROUTE.replyPrefix(), ROUTE.permission()),
                new RpcRequestGate.Route(ROUTE.service(), ROUTE.method(), ROUTE.topic(), "other", ROUTE.replyPrefix(), ROUTE.permission()),
                new RpcRequestGate.Route(ROUTE.service(), ROUTE.method(), ROUTE.topic(), ROUTE.group(), "other.", ROUTE.permission()),
                new RpcRequestGate.Route(ROUTE.service(), ROUTE.method(), ROUTE.topic(), ROUTE.group(), ROUTE.replyPrefix(), "other"))) {
            assertEquals(RpcErrorCode.INVALID_REQUEST, gate.protect(route, business).handle(request()).toCompletableFuture().join().errorCode());
        }
        var handler = gate.protect(ROUTE, business);
        for (var rejected : java.util.List.of(request(identity("mallory", Set.of(ROUTE.permission())), 4),
                request(identity("alice", Set.of()), 4), request(identity("alice", Set.of(ROUTE.permission())), 33))) {
            assertEquals(RpcErrorCode.INVALID_REQUEST, handler.handle(rejected).toCompletableFuture().join().errorCode());
        }
        assertEquals(0, calls.get()); assertEquals(0, gate.inFlight());
    }

    @Test void asyncVerificationIsBoundedAndObserverCancellationCannotDrainActualWork() {
        var verification = new CompletableFuture<SecurityContext>();
        var context = identity("alice", Set.of(ROUTE.permission()));
        var gate = new RpcRequestGate(1, 32, Set.of("alice"), (snapshot, now) -> verification, Runnable::run);
        var actual = new CompletableFuture<RpcResponse>();
        var handler = gate.protect(ROUTE, (request, identity, remaining) -> actual);
        var request = request(context, 4);
        var result = handler.handle(request);
        assertEquals(1, gate.inFlight());
        assertEquals(RpcErrorCode.TRANSPORT_UNAVAILABLE, handler.handle(request).toCompletableFuture().join().errorCode());
        assertTrue(result.toCompletableFuture().cancel(false)); assertFalse(verification.isDone());
        verification.complete(context);
        assertEquals(1, gate.inFlight()); assertFalse(actual.isDone());
        gate.stop(); assertFalse(gate.drained().toCompletableFuture().isDone());
        assertTrue(gate.drained().toCompletableFuture().cancel(false));
        actual.complete(ok(request));
        assertEquals(SystemErrorCode.OK, result.toCompletableFuture().join().errorCode());
        assertEquals(0, gate.inFlight()); assertTrue(gate.drained().toCompletableFuture().isDone());
    }

    @Test void stoppingDuringVerificationOrQueuedDispatchPreventsBusiness() {
        for (boolean validating : new boolean[]{true, false}) {
            var context = identity("alice", Set.of(ROUTE.permission()));
            var verification = new CompletableFuture<SecurityContext>();
            var queue = new ArrayDeque<Runnable>();
            var gate = new RpcRequestGate(1, 32, Set.of("alice"), (snapshot, now) -> verification, queue::add);
            var calls = new AtomicInteger();
            var result = gate.protect(ROUTE, (request, identity, remaining) -> {
                calls.incrementAndGet(); return CompletableFuture.completedFuture(ok(request));
            }).handle(request(context, 4));
            if (!validating) verification.complete(context);
            gate.stop(); assertEquals(1, gate.inFlight());
            if (validating) verification.complete(context);
            assertEquals(1, queue.size()); queue.remove().run();
            assertEquals(RpcErrorCode.TRANSPORT_UNAVAILABLE, result.toCompletableFuture().join().errorCode());
            assertEquals(0, calls.get()); assertEquals(0, gate.inFlight());
            assertTrue(gate.drained().toCompletableFuture().isDone());
        }
    }

    @Test void queueAndActualWorkKeepMonotonicDeadlineWhenWallClockMovesBackward() {
        for (boolean queued : new boolean[]{true, false}) {
            var wall = new AtomicReference<>(Instant.now()); var tick = new AtomicLong();
            var queue = new ArrayDeque<Runnable>();
            var gate = new RpcRequestGate(1, 32, Set.of("alice"), SecurityMetadataAssertion.verifier(assertion), queue::add,
                    wall::get, tick::get);
            var actual = new CompletableFuture<RpcResponse>(); var calls = new AtomicInteger();
            var request = request(); var remainingRef = new AtomicReference<java.util.function.LongSupplier>();
            var result = gate.protect(ROUTE, (received, identity, remaining) -> {
                remainingRef.set(remaining); calls.incrementAndGet(); return actual;
            }).handle(request);
            if (!queued) queue.remove().run();
            tick.set(java.time.Duration.between(wall.get(), request.timeoutAt()).toNanos());
            wall.set(wall.get().minusSeconds(60));
            if (queued) queue.remove().run();
            else {
                assertEquals(0, remainingRef.get().getAsLong()); assertEquals(1, gate.inFlight());
                actual.complete(ok(request));
            }
            assertEquals(queued ? 0 : 1, calls.get());
            assertEquals(RpcErrorCode.REQUEST_TIMEOUT, result.toCompletableFuture().join().errorCode());
            assertEquals(0, gate.inFlight());
        }
    }

    @Test void failuresAndInvalidResponsesReleaseExactlyOnceWithoutLeakingMessages() {
        var gate = gate(Runnable::run);
        for (RpcRequestGate.Handler business : java.util.List.<RpcRequestGate.Handler>of(
                (request, identity, remaining) -> { throw new IllegalArgumentException("secret"); },
                (request, identity, remaining) -> null,
                (request, identity, remaining) -> CompletableFuture.failedFuture(new IllegalStateException("secret")),
                (request, identity, remaining) -> CompletableFuture.completedFuture(null),
                (request, identity, remaining) -> CompletableFuture.completedFuture(new RpcResponse("other", "trace", SystemErrorCode.OK, new byte[0])),
                (request, identity, remaining) -> CompletableFuture.completedFuture(new RpcResponse("correlation", "other", SystemErrorCode.OK, new byte[0])),
                (request, identity, remaining) -> CompletableFuture.completedFuture(new RpcResponse("correlation", "trace", SystemErrorCode.OK, new byte[33])))) {
            var response = gate.protect(ROUTE, business).handle(request()).toCompletableFuture().join();
            assertEquals(RpcErrorCode.HANDLER_FAILED, response.errorCode());
            assertFalse(response.errorMessage().contains("secret")); assertEquals(0, gate.inFlight());
        }
        var rejected = gate(work -> { throw new java.util.concurrent.RejectedExecutionException("secret"); });
        assertNotNull(rejected);
        var response = rejected.protect(ROUTE, (request, identity, remaining) -> CompletableFuture.completedFuture(ok(request)))
                .handle(request()).toCompletableFuture().join();
        assertEquals(RpcErrorCode.TRANSPORT_UNAVAILABLE, response.errorCode()); assertEquals(0, rejected.inFlight());
    }

    @Test void verificationExpiryIsTimeoutRatherThanAnAuthenticationFailure() {
        var wall = new AtomicReference<>(Instant.now()); var tick = new AtomicLong();
        var identity = identity("alice", Set.of(ROUTE.permission()));
        var verification = new CompletableFuture<SecurityContext>();
        var gate = new RpcRequestGate(1, 32, Set.of("alice"), (snapshot, at) -> verification, Runnable::run, wall::get, tick::get);
        var request = request(identity, 4);
        var calls = new AtomicInteger();
        var result = gate.protect(ROUTE, (received, verified, remaining) -> {
            calls.incrementAndGet(); return CompletableFuture.completedFuture(ok(received));
        }).handle(request);
        tick.set(java.time.Duration.between(wall.get(), request.timeoutAt()).toNanos());
        wall.set(wall.get().minusSeconds(60)); verification.complete(identity);
        assertEquals(RpcErrorCode.REQUEST_TIMEOUT, result.toCompletableFuture().join().errorCode());
        assertEquals(0, calls.get()); assertEquals(0, gate.inFlight());
    }
}
