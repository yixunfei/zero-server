package group.zn.zero.game;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.actor.LaneKey;
import group.zn.zero.actor.error.ActorErrorCode;
import group.zn.zero.actor.remote.ActorAddress;
import group.zn.zero.actor.remote.ActorDispatchOptions;
import group.zn.zero.actor.remote.ActorRoute;
import group.zn.zero.actor.remote.ActorRouteResolver;
import group.zn.zero.actor.remote.RemoteActorGateway;
import group.zn.zero.actor.scheduler.LocalActorScheduler;
import group.zn.zero.core.error.ErrorCode;
import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.core.error.ZeroException;
import java.util.ArrayDeque;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;

/** 受管网关的有界准入和失败推进契约，不创建后台资源。 @author zn */
class ManagedGameActorGatewayTest {
    /** 测试目标。 */
    private static final LaneKey LANE = LaneKey.player("one");

    @Test void holdsCapacityUntilRealCompletionDespiteCancelledOrMutatedCopies() {
        var queue = new ArrayDeque<Runnable>();
        var actual = new CompletableFuture<Void>();
        var sent = new AtomicInteger();
        try (var gateway = gateway(queue::add, message -> route(LANE), (message, route, options) -> {
            sent.incrementAndGet();
            return actual;
        })) {
            var result = dispatch(gateway);
            result.toCompletableFuture().cancel(false);
            result.toCompletableFuture().obtrudeValue(null);
            assertCode(ActorErrorCode.CAPACITY_EXCEEDED, dispatch(gateway));
            assertEquals(1, queue.size());
            queue.remove().run();
            assertEquals(1, sent.get());
            assertFalse(result.toCompletableFuture().isDone());
            assertFalse(actual.isCancelled());
            assertCode(ActorErrorCode.CAPACITY_EXCEEDED, dispatch(gateway));
            actual.complete(null);
            result.toCompletableFuture().join();
            var next = dispatch(gateway);
            queue.remove().run();
            next.toCompletableFuture().join();
            assertEquals(2, sent.get());
        }
    }

    @Test void closeRejectsNewCallsAndAllowsPreviouslyAdmittedWork() {
        var queue = new ArrayDeque<Runnable>();
        var actual = new CompletableFuture<Void>();
        var gateway = gateway(queue::add, message -> route(LANE), (message, route, options) -> actual);
        var result = dispatch(gateway);
        gateway.close();
        gateway.close();
        assertCode(ActorErrorCode.SCHEDULER_CLOSED, dispatch(gateway));
        queue.remove().run();
        assertFalse(result.toCompletableFuture().isDone());
        actual.complete(null);
        result.toCompletableFuture().join();
        queue.add(() -> { });
        queue.remove().run();
    }

    @Test void rejectedLateTaskCannotSendAndDoesNotLeakCapacity() {
        var queue = new ArrayDeque<Runnable>();
        var sent = new AtomicInteger();
        var rejected = new RejectedExecutionException("test rejection");
        Executor executor = task -> { queue.add(task); throw rejected; };
        try (var gateway = gateway(executor, message -> route(LANE), (message, route, options) -> {
            sent.incrementAndGet();
            return CompletableFuture.completedStage(null);
        })) {
            var failure = assertCode(ActorErrorCode.EXECUTOR_REJECTED, dispatch(gateway));
            assertSame(rejected, failure.getCause().getCause());
            queue.remove().run();
            assertEquals(0, sent.get());
            assertCode(ActorErrorCode.EXECUTOR_REJECTED, dispatch(gateway));
            queue.remove().run();
            assertEquals(0, sent.get());
        }
    }

    @Test void nullAndWrongLaneRoutesFailBeforeSending() {
        for (ActorRouteResolver resolver : new ActorRouteResolver[]{message -> null,
                message -> route(LaneKey.player("other"))}) {
            var queue = new ArrayDeque<Runnable>();
            var sent = new AtomicInteger();
            try (var gateway = gateway(queue::add, resolver, (message, route, options) -> {
                sent.incrementAndGet();
                return CompletableFuture.completedStage(null);
            })) {
                var result = dispatch(gateway);
                queue.remove().run();
                assertCode(ActorErrorCode.ROUTE_NOT_FOUND, result);
                assertEquals(0, sent.get());
                assertFalse(dispatch(gateway).toCompletableFuture().isDone());
                queue.remove().run();
            }
        }
    }

    @Test void synchronousResolverFailureKeepsCauseAndReturnsCapacity() {
        var queue = new ArrayDeque<Runnable>();
        var expected = new AssertionError("resolver failure");
        try (var gateway = gateway(queue::add, message -> { throw expected; }, RemoteActorGateway.unavailable())) {
            var result = dispatch(gateway);
            queue.remove().run();
            assertSame(expected, assertCode(SystemErrorCode.SYSTEM_ERROR, result).getCause());
            var next = dispatch(gateway);
            queue.remove().run();
            assertSame(expected, assertCode(SystemErrorCode.SYSTEM_ERROR, next).getCause());
        }
    }

    @Test void nullRemoteCompletionFailsWithoutHanging() {
        var queue = new ArrayDeque<Runnable>();
        try (var gateway = gateway(queue::add, message -> route(LANE), (message, route, options) -> null)) {
            var result = dispatch(gateway);
            queue.remove().run();
            assertTrue(assertCode(SystemErrorCode.SYSTEM_ERROR, result).getCause() instanceof NullPointerException);
        }
    }

    @Test void asynchronousRemoteFailureIsPreserved() {
        var queue = new ArrayDeque<Runnable>();
        var actual = new CompletableFuture<Void>();
        var failure = new IllegalStateException("remote failed");
        try (var gateway = gateway(queue::add, message -> route(LANE), (message, route, options) -> actual)) {
            var result = dispatch(gateway);
            queue.remove().run();
            actual.completeExceptionally(failure);
            assertSame(failure, assertCode(SystemErrorCode.SYSTEM_ERROR, result).getCause());
            assertEquals(0, failure.getSuppressed().length);
        }
    }

    @Test void invalidCapacityAndParametersAreRejectedBeforeAdmission() {
        assertThrows(IllegalArgumentException.class, () -> new ManagedGameActorGateway(new LocalActorScheduler(),
                ActorRouteResolver.localOnly(), RemoteActorGateway.unavailable(), ActorDispatchOptions.defaults(),
                task -> { }, 0));
        var queue = new ArrayDeque<Runnable>();
        try (var gateway = gateway(queue::add, ActorRouteResolver.localOnly(), RemoteActorGateway.unavailable())) {
            assertThrows(NullPointerException.class, () -> gateway.dispatch(null, LANE, "command"));
            assertTrue(queue.isEmpty());
        }
    }

    static ManagedGameActorGateway gateway(final Executor executor, final ActorRouteResolver resolver,
            final RemoteActorGateway remote) {
        return new ManagedGameActorGateway(new LocalActorScheduler(), resolver, remote,
                ActorDispatchOptions.defaults(), executor, 1);
    }

    static CompletionStage<Void> dispatch(final ManagedGameActorGateway gateway) {
        return gateway.dispatch(GameRequestContext.client("trace-managed"), LANE, "command");
    }

    static ActorRoute route(final LaneKey lane) {
        return ActorRoute.remote(ActorAddress.remote(lane, "actor", 1, "one", "zone"), "dispatch",
                "memory", "", "", lane.value(), Map.of());
    }

    static ZeroException assertCode(final ErrorCode code, final CompletionStage<Void> result) {
        var failure = assertThrows(CompletionException.class, () -> result.toCompletableFuture().join());
        assertTrue(failure.getCause() instanceof ZeroException);
        var zero = (ZeroException) failure.getCause();
        assertSame(code, zero.errorCode());
        return zero;
    }
}
