package group.zn.zero.log;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.time.Duration;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;

/** 两个真实装配方共用的中立owner；只验证异步/生命周期，不冒充远程链路。 @author zn */
class TraceOperationOwnerTest {
    /** 取消调用者的独立观察不归还实际责任，显式续段跨线程仍保持父子并恢复线程上下文。 */
    @Test void explicitContinuationAndActualCompletionRetainParent() throws Exception {
        var output = new InMemoryTraceExporter(4);
        var actual = new CompletableFuture<String>();
        var parent = new TraceContext("0123456789abcdef0123456789abcdef", "0123456789abcdef", null);
        var continuation = new AtomicReference<Runnable>();
        var context = new AtomicReference<TraceContext>();
        try (var owner = owner(output); var worker = Executors.newSingleThreadExecutor()) {
            var stage = actual.minimalCompletionStage();
            assertSame(stage, owner.observe("service.call", TraceSpanKind.CLIENT, parent, span -> {
                assertEquals(span.context(), TraceRuntime.currentContext());
                continuation.set(TraceRuntime.capture(() -> {
                    context.set(TraceRuntime.currentContext()); actual.complete("done");
                }));
                return stage;
            }, (span, result) -> null));
            assertNull(TraceRuntime.currentContext());
            stage.toCompletableFuture().cancel(true);
            assertEquals(1, owner.snapshot().active());
            assertFalse(actual.isDone());
            worker.submit(continuation.get()).get(2, TimeUnit.SECONDS);
            assertNull(worker.submit(TraceRuntime::currentContext).get(2, TimeUnit.SECONDS));
            assertEquals(0, owner.snapshot().active());
            var recorded = output.spans().getFirst();
            assertEquals(parent.traceId(), recorded.context().traceId());
            assertEquals(parent.spanId(), recorded.context().parentSpanId());
            assertEquals(recorded.context(), context.get());
        }
    }

    /** 观测分类失败不会把业务成功改成失败，也不能泄漏活跃名额或异常正文。 */
    @Test void classifierFailureDoesNotPoisonBusinessOrLeakActiveSlot() {
        var output = new InMemoryTraceExporter(4);
        try (var owner = owner(output)) {
            var actual = CompletableFuture.completedFuture("private payload");
            assertSame(actual, owner.observe("service.call", TraceSpanKind.SERVER, null,
                    span -> actual, (span, value) -> { throw new IllegalStateException("private classifier detail"); }));
            assertEquals("private payload", actual.join());
            assertEquals(0, owner.snapshot().active());
            assertEquals(1, owner.snapshot().observationFailures());
            assertEquals(TraceFailure.FAILURE, output.spans().getFirst().error());
            assertFalse(output.spans().toString().contains("private"));
            var failure = new IllegalStateException("private sync detail");
            assertSame(failure, assertThrows(IllegalStateException.class, () -> owner.observe(
                    "service.call", TraceSpanKind.CLIENT, null, span -> { throw failure; }, (span, value) -> null)));
            assertNull(TraceRuntime.currentContext());
            assertEquals(0, owner.snapshot().active());
        }
    }

    /** 容量满仍执行原业务；关闭超时保留owner，晚完成可释放出口但不能擦除原失败。 */
    @Test void omittedAndLateWorkPreserveCloseResponsibility() {
        var closed = new AtomicInteger();
        TraceExporter output = new TraceExporter() {
            @Override public java.util.concurrent.CompletionStage<Void> export(final SpanData span) {
                assertEquals(0, closed.get()); return CompletableFuture.completedFuture(null);
            }
            @Override public void close() { closed.incrementAndGet(); }
        };
        var owner = new TraceOperationOwner(output, 1000, 1, Duration.ofMillis(10));
        var actual = new CompletableFuture<String>();
        owner.observe("service.call", TraceSpanKind.CLIENT, null, span -> actual, (span, value) -> null);
        var omitted = CompletableFuture.completedFuture("still executes");
        assertSame(omitted, owner.observe("service.call", TraceSpanKind.CLIENT, null, span -> {
            assertNull(span); return omitted;
        }, (span, value) -> { throw new AssertionError("omitted classification"); }));
        assertEquals(1, owner.snapshot().omitted());
        var first = assertThrows(RuntimeException.class, owner::close).getCause();
        assertEquals(0, closed.get());
        actual.complete("done");
        assertSame(first, assertThrows(RuntimeException.class, owner::close).getCause());
        assertEquals(1, closed.get());
        assertTrue(owner.snapshot().export().delegateClosed());
    }

    /** 构造/名称失败不取得出口和业务；无采样仍传播有效父上下文但不导出。 */
    @Test void validationAndUnsampledPropagationAreIndependent() {
        var output = new InMemoryTraceExporter(4);
        assertThrows(IllegalArgumentException.class, () -> new TraceOperationOwner(output, -1, 1, Duration.ofSeconds(1)));
        assertThrows(IllegalArgumentException.class, () -> new TraceOperationOwner(output, 1001, 1, Duration.ofSeconds(1)));
        assertThrows(IllegalArgumentException.class, () -> new TraceOperationOwner(output, 1000, 0, Duration.ofSeconds(1)));
        assertThrows(IllegalArgumentException.class, () -> new TraceOperationOwner(output, 1000, 1, Duration.ZERO));
        var parent = new TraceContext("0123456789abcdef0123456789abcdef", "0123456789abcdef", null, false);
        try (var owner = new TraceOperationOwner(output, 1000, 1, Duration.ofSeconds(1))) {
            assertThrows(IllegalArgumentException.class, () -> owner.observe("\n", TraceSpanKind.CLIENT, null,
                    span -> { throw new AssertionError("invalid action executed"); }, (span, value) -> null));
            owner.observe("service.call", TraceSpanKind.SERVER, parent, span -> {
                assertNotNull(span); assertFalse(span.context().sampled());
                assertEquals(parent.traceId(), span.context().traceId());
                return CompletableFuture.completedFuture("done");
            }, (span, value) -> null);
            assertEquals(0, owner.snapshot().active());
            assertEquals(0, owner.snapshot().export().accepted());
            assertTrue(output.spans().isEmpty());
        }
    }

    private static TraceOperationOwner owner(final TraceExporter output) {
        return new TraceOperationOwner(output, 1000, 4, Duration.ofSeconds(1));
    }
}
