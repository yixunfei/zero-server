import 'dart:convert';

String serviceTracingTestJava(String role) =>
    _traceTests.replaceAll('@ROLE@', jsonEncode(role));

const _traceTests = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.log.TraceContext;
import group.zn.zero.log.TraceContextPropagator;
import group.zn.zero.log.TraceFailure;
import group.zn.zero.log.TraceRuntime;
import group.zn.zero.log.TraceSpanKind;
import java.time.Duration;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

class ServiceTracingTest {
    @Test void boolRequiresExplicitAssemblyAndCompleteBudgets() {
        String key = @ROLE@ + ".runtime.rpc.trace.enabled";
        for (String invalid : new String[]{"1", "TRUE", "false "}) {
            assertThrows(IllegalArgumentException.class, () -> ServiceSettings.checked(Map.of(key, invalid)));
        }
        assertFalse(ServiceSettings.checked(Map.of(key, "false")).enabled(key));
        var incomplete = ServiceSettings.checked(Map.of(key, "true"));
        assertTrue(incomplete.enabled(key));
        assertThrows(IllegalArgumentException.class, () -> ServiceTracing.prepare(@ROLE@, incomplete));
        assertThrows(IllegalArgumentException.class,
                () -> ServiceSettings.checked(Map.of("unassembled.runtime.rpc.trace.enabled", "true")));
    }

    @Test void explicitAsyncScopeAndActualCompletionSurviveObservationCancellation() throws Exception {
        var tracing = owner(1000);
        var original = new ServiceCallContext(() -> Long.MAX_VALUE, null);
        var actual = new CompletableFuture<JsonObject>();
        var entered = new AtomicReference<TraceContext>();
        var seenOnWorker = new AtomicReference<TraceContext>();
        var worker = new AtomicReference<CompletableFuture<Void>>();
        try (var executor = Executors.newVirtualThreadPerTaskExecutor()) {
            var observation = actual.minimalCompletionStage();
            var watched = tracing.observe("service.request", TraceSpanKind.SERVER, original, context -> {
                entered.set(context.trace());
                var scope = context.propagate(() -> seenOnWorker.set(TraceRuntime.currentContext()));
                worker.set(CompletableFuture.runAsync(() -> {
                    scope.run();
                    assertNull(TraceRuntime.currentContext());
                }, executor));
                return observation;
            });
            assertSame(observation, watched);
            assertNull(TraceRuntime.currentContext());
            assertTrue(watched.toCompletableFuture().cancel(false));
            assertFalse(actual.isDone());
            assertEquals(1, tracing.snapshot().operations().active());
            var suppressed = tracing.observe("service.local", TraceSpanKind.INTERNAL, original, context -> {
                assertSame(original, context);
                return CompletableFuture.completedFuture(new JsonObject());
            });
            assertTrue(suppressed.toCompletableFuture().isDone());
            assertEquals(1, tracing.snapshot().operations().omitted());
            worker.get().get(2, TimeUnit.SECONDS);
        }
        assertEquals(entered.get(), seenOnWorker.get());
        actual.cancel(false);
        tracing.close();
        var snapshot = tracing.snapshot();
        assertEquals(0, snapshot.operations().active());
        assertTrue(snapshot.operations().export().delegateClosed());
        assertEquals(TraceFailure.CANCELLED, snapshot.spans().getFirst().error());
        assertTrue(snapshot.spans().getFirst().attributes().isEmpty());
    }

    @Test void zeroSamplingPropagatesAndInvalidParentsDoNotJoin() {
        var tracing = owner(0);
        var incoming = new TraceContext("a".repeat(32), "b".repeat(16), null);
        String header = TraceContextPropagator.inject(incoming);
        assertNull(tracing.parent("c".repeat(32), header));
        assertNull(tracing.parent(incoming.traceId(), "invalid"));
        var trusted = tracing.parent(incoming.traceId(), header);
        var base = new ServiceCallContext(() -> Long.MAX_VALUE, null).withTrace(trusted);
        tracing.observe("service.rpc.receive", TraceSpanKind.SERVER, base, context -> {
            assertEquals(incoming.traceId(), context.traceId());
            assertEquals(incoming.spanId(), context.trace().parentSpanId());
            assertNotEquals(incoming.spanId(), context.trace().spanId());
            assertFalse(context.trace().sampled());
            return CompletableFuture.completedFuture(new JsonObject());
        });
        tracing.close();
        assertTrue(tracing.snapshot().spans().isEmpty());
        assertEquals(2, tracing.snapshot().invalidParents());
    }

    @Test void timeoutKeepsActualOwnershipUntilLateClose() {
        var tracing = owner(1000);
        var actual = new CompletableFuture<JsonObject>();
        tracing.observe("service.request", TraceSpanKind.SERVER,
                new ServiceCallContext(() -> Long.MAX_VALUE, null), ignored -> actual);
        assertThrows(RuntimeException.class, tracing::close);
        assertFalse(tracing.snapshot().operations().export().delegateClosed());
        actual.completeExceptionally(new java.util.concurrent.TimeoutException("private"));
        assertThrows(RuntimeException.class, tracing::close);
        assertTrue(tracing.snapshot().operations().export().delegateClosed());
        assertEquals(TraceFailure.TIMEOUT, tracing.snapshot().spans().getFirst().error());
    }

    private static ServiceTracing owner(final int sample) {
        return new ServiceTracing(new ServiceTracing.Budget(sample, 1, 2, Duration.ofMillis(30)));
    }
}
''';
