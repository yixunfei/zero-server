const serviceLocalActorAssemblyTestJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.actor.ActorMessage;
import group.zn.zero.actor.LaneKey;
import group.zn.zero.actor.error.ActorErrorCode;
import group.zn.zero.actor.scheduler.ActorScheduler;
import group.zn.zero.core.error.ZeroException;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Runs the selected generated Actor domain through the public service resource. @author zn */
class ServiceLocalActorAssemblyTest {
    @Test void selectedActorPreservesLaneOrderAndAppliesActualCapacity() throws Exception {
        var fixture = fixture(3000, 3000);
        var selected = new AtomicReference<ActorScheduler>();
        var actual = new CompletableFuture<Void>();
        var entered = new CountDownLatch(1);
        var order = new java.util.concurrent.ConcurrentLinkedQueue<String>();
        try (var app = open(fixture, selected)) {
            var scheduler = selected.get();
            try (var subscription = scheduler.register(String.class, (context, message) -> {
                var text = (String) message.payload();
                order.add(text);
                if (!text.equals("first")) return CompletableFuture.completedFuture(null);
                entered.countDown();
                return actual;
            })) {
                var first = scheduler.dispatch(message("same", "first"));
                assertTrue(entered.await(2, TimeUnit.SECONDS));
                var second = scheduler.dispatch(message("same", "second"));
                assertFalse(second.toCompletableFuture().isDone());
                expect(scheduler.dispatch(message("same", "saturated")), ActorErrorCode.CAPACITY_EXCEEDED);
                await(scheduler.dispatch(message("other", "independent")));
                actual.complete(null);
                await(first);
                await(second);
                assertEquals(List.of("first", "independent", "second"), List.copyOf(order));
            } finally { actual.complete(null); }
        }
        expect(selected.get().dispatch(message("same", "closed")), ActorErrorCode.SCHEDULER_CLOSED);
    }

    @Test void closeWaitsForActualHandlerAfterObservationTimeout() throws Exception {
        var fixture = fixture(100, 3000);
        var selected = new AtomicReference<ActorScheduler>();
        var actual = new CompletableFuture<Void>();
        try (var app = open(fixture, selected)) {
            var scheduler = selected.get();
            try (var subscription = scheduler.register(String.class, (context, message) -> actual)) {
                var observed = scheduler.dispatch(message("held", "work"));
                expect(observed, ActorErrorCode.EXECUTION_TIMEOUT);
                var closing = CompletableFuture.runAsync(app::close);
                waitForStop(scheduler);
                assertFalse(closing.isDone());
                actual.complete(null);
                await(closing);
                expect(scheduler.dispatch(message("new", "closed")), ActorErrorCode.SCHEDULER_CLOSED);
            } finally { actual.complete(null); }
        }
    }

    private static void waitForStop(final ActorScheduler scheduler) throws Exception {
        var end = System.nanoTime() + TimeUnit.SECONDS.toNanos(2);
        while (System.nanoTime() < end) {
            try (var ignored = scheduler.register(Integer.class, (context, message) -> CompletableFuture.completedFuture(null))) {
                Thread.sleep(10);
            } catch (ZeroException stopped) {
                assertEquals(ActorErrorCode.SCHEDULER_CLOSED, stopped.errorCode());
                return;
            }
        }
        throw new AssertionError("Actor owner did not stop admission");
    }

    private static Fixture fixture(final int timeout, final int drain) throws Exception {
        var original = ServiceSettings.load(null);
        assertTrue(ServiceLocalActorRuntime.prepare(List.of(), original).isEmpty());
        var prepared = ServiceLocalActorRuntime.prepare(ServiceApplication.SERVICES, original).getFirst();
        var values = new LinkedHashMap<>(original.snapshot());
        String prefix = prepared.id() + ".runtime.execution.actor.";
        values.put(prefix + "threads", "2");
        values.put(prefix + "maxPendingPerLane", "2");
        values.put(prefix + "maxPendingTotal", "4");
        values.put(prefix + "executionTimeoutMillis", Integer.toString(timeout));
        values.put(prefix + "drainMillis", Integer.toString(drain));
        var settings = ServiceSettings.checked(values);
        values.put(prefix + "maxPendingTotal", "1");
        var invalid = ServiceSettings.checked(values);
        assertThrows(IllegalArgumentException.class, () -> ServiceLocalActorRuntime.prepare(ServiceApplication.SERVICES, invalid));
        return new Fixture(prepared.id(), prepared.owner(), settings);
    }

    private static ServiceApplication open(final Fixture fixture, final AtomicReference<ActorScheduler> selected) throws Exception {
        return ServiceApplication.forLocal(fixture.settings(), id -> resources -> {
            if (id.equals(fixture.owner())) selected.set(resources.actor(fixture.module()));
            assertThrows(IllegalArgumentException.class, () -> resources.actor("unselected-actor"));
            return (subject, request) -> new JsonObject();
        });
    }

    private static ActorMessage message(final String lane, final String payload) {
        return new ActorMessage(LaneKey.custom(lane), payload);
    }

    private static void await(final CompletionStage<Void> stage) throws Exception {
        stage.toCompletableFuture().get(4, TimeUnit.SECONDS);
    }

    private static void expect(final CompletionStage<Void> stage, final ActorErrorCode expected) {
        var failure = assertThrows(ExecutionException.class, () -> await(stage));
        assertEquals(expected, ((ZeroException) failure.getCause()).errorCode());
    }

    private record Fixture(String module, String owner, ServiceSettings settings) { }
}
''';
