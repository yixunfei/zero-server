package group.zn.zero.game;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.actor.LaneKey;
import group.zn.zero.actor.handler.ActorHandler;
import group.zn.zero.actor.remote.ActorDispatchOptions;
import group.zn.zero.actor.remote.ActorRoute;
import group.zn.zero.actor.remote.RemoteActorGateway;
import group.zn.zero.actor.scheduler.LocalActorScheduler;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityContextBridge;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;

/** 受管路由线程、真实本地 Actor 分发与安全身份作用域。 @author zn */
class ManagedGameActorGatewayExecutionTest {
    @Test void callerReturnsWhileManagedResolverIsStillBlocked() throws Exception {
        try (var executors = ZeroRuntimeExecutors.localPrototype("managed-gateway", 1)) {
            var entered = new CountDownLatch(1);
            var allowResolve = new CountDownLatch(1);
            var captured = new AtomicReference<SecurityContext>();
            var thread = new AtomicReference<String>();
            var identity = identity("caller");
            try (var gateway = ManagedGameActorGatewayTest.gateway(executors.remoteIoExecutor(), message -> {
                thread.set(Thread.currentThread().getName());
                captured.set(SecurityContextBridge.current().orElse(null));
                entered.countDown();
                await(allowResolve);
                return ManagedGameActorGatewayTest.route(message.laneKey());
            }, (message, route, options) -> {
                assertSame(identity, SecurityContextBridge.current().orElseThrow());
                assertEquals("trace-managed", message.traceId());
                return CompletableFuture.completedStage(null);
            })) {
                try {
                    var result = SecurityContextBridge.with(identity, () -> ManagedGameActorGatewayTest.dispatch(gateway));
                    assertTrue(entered.await(5, TimeUnit.SECONDS));
                    assertFalse(result.toCompletableFuture().isDone());
                    assertSame(identity, captured.get());
                    assertTrue(thread.get().startsWith("managed-gateway-remote-io-"));
                    allowResolve.countDown();
                    result.toCompletableFuture().get(5, TimeUnit.SECONDS);
                    assertTrue(SecurityContextBridge.current().isEmpty());
                } finally {
                    allowResolve.countDown();
                }
            }
            CompletableFuture.runAsync(() -> { }, executors.remoteIoExecutor()).get(5, TimeUnit.SECONDS);
        }
    }

    @Test void capturesIdentityRestoresWorkerScopeAndClearsAbsentCallerIdentity() {
        var queue = new ArrayDeque<Runnable>();
        var caller = identity("caller");
        var worker = identity("worker");
        var observed = new AtomicReference<SecurityContext>();
        try (var gateway = ManagedGameActorGatewayTest.gateway(queue::add, message -> {
            observed.set(SecurityContextBridge.current().orElse(null));
            return ManagedGameActorGatewayTest.route(message.laneKey());
        }, (message, route, options) -> CompletableFuture.completedStage(null))) {
            var result = SecurityContextBridge.with(caller, () -> ManagedGameActorGatewayTest.dispatch(gateway));
            SecurityContextBridge.with(worker, () -> {
                queue.remove().run();
                assertSame(worker, SecurityContextBridge.current().orElseThrow());
            });
            result.toCompletableFuture().join();
            assertSame(caller, observed.get());
            var anonymous = ManagedGameActorGatewayTest.dispatch(gateway);
            SecurityContextBridge.with(worker, () -> {
                queue.remove().run();
                assertSame(worker, SecurityContextBridge.current().orElseThrow());
            });
            anonymous.toCompletableFuture().join();
            assertNull(observed.get());
            assertTrue(SecurityContextBridge.current().isEmpty());
        }
    }

    @Test void localRouteDispatchesThroughActualActorScheduler() throws Exception {
        try (var executors = ZeroRuntimeExecutors.localPrototype("managed-local", 1)) {
            var scheduler = new LocalActorScheduler();
            var observed = new AtomicReference<String>();
            scheduler.register(String.class, ActorHandler.sync((context, message) -> {
                observed.set(context.traceId() + ":" + message.laneKey().value() + ":" + message.payload());
            }));
            try (var gateway = new ManagedGameActorGateway(scheduler,
                    message -> ActorRoute.local(message.laneKey()), RemoteActorGateway.unavailable(),
                    ActorDispatchOptions.defaults(), executors.remoteIoExecutor(), 2)) {
                gateway.dispatch(GameRequestContext.client("local-trace"), LaneKey.player("p"), "touch")
                        .toCompletableFuture().get(5, TimeUnit.SECONDS);
                assertEquals("local-trace:p:touch", observed.get());
            }
        }
    }

    static SecurityContext identity(final String subject) {
        var now = Instant.now();
        return new SecurityContext(subject, now, now.plusSeconds(60), "rpc", "peer", "trusted",
                "identity-trace", "session", Set.of("rpc.invoke"), Map.of());
    }

    private static void await(final CountDownLatch latch) {
        try { assertTrue(latch.await(5, TimeUnit.SECONDS)); }
        catch (InterruptedException failure) {
            Thread.currentThread().interrupt();
            throw new IllegalStateException("test interrupted", failure);
        }
    }
}
