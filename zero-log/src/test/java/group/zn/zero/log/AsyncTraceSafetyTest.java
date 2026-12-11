package group.zn.zero.log;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import java.time.Instant;
import java.util.Map;
import java.util.concurrent.CancellationException;
import java.util.concurrent.CompletionException;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import org.junit.jupiter.api.Test;

/** 显式异步传播、结束线程隔离及有界安全内容。 @author zn */
class AsyncTraceSafetyTest {
    /** 同一执行线程复用两条调用上下文，成功/异常之后恢复原scope。 */
    @Test void capturedActionsDoNotCrossContaminateReusedThread() throws Exception {
        var runtime = new TraceRuntime(TraceSampler.always(), new InMemoryTraceExporter(16));
        try (var worker = Executors.newSingleThreadExecutor()) {
            for (boolean fails : new boolean[] {false, true}) {
                Runnable action;
                try (var caller = runtime.startSpan("caller", TraceSpanKind.CLIENT)) {
                    TraceContext expected = caller.context();
                    action = TraceRuntime.capture(() -> {
                        assertSame(expected, TraceRuntime.currentContext());
                        if (fails) throw new IllegalArgumentException("synthetic-failure");
                    });
                }
                worker.submit(() -> {
                    try (var unrelated = runtime.startSpan("worker", TraceSpanKind.INTERNAL)) {
                        if (fails) assertThrows(IllegalArgumentException.class, action::run);
                        else action.run();
                        assertSame(unrelated.context(), TraceRuntime.currentContext());
                    }
                    assertNull(TraceRuntime.currentContext());
                }).get(3, TimeUnit.SECONDS);
                assertNull(TraceRuntime.currentContext());
            }
            Runnable withoutParent = TraceRuntime.capture(() -> assertNull(TraceRuntime.currentContext()));
            worker.submit(() -> {
                try (var unrelated = runtime.startSpan("worker", TraceSpanKind.INTERNAL)) {
                    withoutParent.run();
                    assertSame(unrelated.context(), TraceRuntime.currentContext());
                }
            }).get(3, TimeUnit.SECONDS);
        }
    }

    /** detached结束不修改完成线程的其它scope，且重复结束只导出一次。 */
    @Test void detachedCompletionKeepsParentAndDoesNotChangeWorkerScope() throws Exception {
        var exporter = new InMemoryTraceExporter(8);
        var runtime = new TraceRuntime(TraceSampler.always(), exporter);
        TraceSpan async;
        TraceContext parent;
        try (var caller = runtime.startSpan("caller", TraceSpanKind.CLIENT)) {
            parent = caller.context();
            async = runtime.startDetachedSpan("remote", TraceSpanKind.SERVER, parent);
            assertSame(parent, TraceRuntime.currentContext());
        }
        try (var worker = Executors.newSingleThreadExecutor()) {
            worker.submit(() -> {
                try (var unrelated = runtime.startSpan("worker", TraceSpanKind.INTERNAL)) {
                    async.error(new CompletionException(new CancellationException("Bearer synthetic-secret")));
                    async.close(); async.close();
                    async.error(new IllegalStateException("late failure must not change exported data"));
                    assertSame(unrelated.context(), TraceRuntime.currentContext());
                }
            }).get(3, TimeUnit.SECONDS);
        }
        async.exportResult().toCompletableFuture().get(3, TimeUnit.SECONDS);
        var spans = exporter.spans().stream().filter(value -> value.name().equals("remote")).toList();
        assertEquals(1, spans.size());
        assertEquals(parent.traceId(), spans.getFirst().context().traceId());
        assertEquals(parent.spanId(), spans.getFirst().context().parentSpanId());
        assertEquals(TraceFailure.CANCELLED, spans.getFirst().error());
        assertFalse(spans.toString().contains("synthetic-secret"));
        assertNull(TraceRuntime.currentContext());
    }

    /** scoped不能因提供detached路径而允许跨线程破坏原线程作用域。 */
    @Test void scopedStillRejectsOtherThreadAndExplicitRootIgnoresCurrentScope() throws Exception {
        var runtime = new TraceRuntime(TraceSampler.always(), new InMemoryTraceExporter(4));
        try (var span = runtime.startSpan("scoped", TraceSpanKind.INTERNAL);
                var worker = Executors.newSingleThreadExecutor()) {
            worker.submit(() -> assertThrows(IllegalStateException.class, span::close)).get(3, TimeUnit.SECONDS);
            try (var detached = runtime.startDetachedSpan("root", TraceSpanKind.INTERNAL, null)) {
                assertNull(detached.context().parentSpanId());
                assertFalse(detached.context().traceId().equals(span.context().traceId()));
                assertSame(span.context(), TraceRuntime.currentContext());
            }
        }
        assertNull(TraceRuntime.currentContext());
    }

    /** 内容先校验再保存；直接构造公共导出数据也不能旁路。 */
    @Test void attributesAreBoundedAndSecretsCannotEnterExportData() {
        var exporter = new InMemoryTraceExporter(4);
        var runtime = new TraceRuntime(TraceSampler.always(), exporter);
        try (var span = runtime.startSpan("request", TraceSpanKind.SERVER)) {
            assertThrows(ZeroException.class, () -> span.attribute("authorization", "Bearer synthetic-secret"));
            assertThrows(ZeroException.class, () -> span.attribute("route", "Bearer synthetic-secret"));
            span.attribute("playerId", "synthetic-player");
            span.attribute("phase", "response");
            span.error(new IllegalStateException("Bearer synthetic-secret", new RuntimeException("sensitive payload")));
        }
        SpanData data = exporter.spans().getFirst();
        assertEquals(Map.of("playerId", "[REDACTED]", "phase", "response"), data.attributes());
        assertEquals(TraceFailure.FAILURE, data.error());
        assertFalse(data.toString().contains("synthetic-secret"));
        assertFalse(data.toString().contains("sensitive payload"));
        assertThrows(UnsupportedOperationException.class, () -> data.attributes().put("x", "y"));
        assertThrows(ZeroException.class, () -> new SpanData(data.context(), "request", TraceSpanKind.SERVER,
                Instant.EPOCH, Instant.EPOCH, Map.of("token", "synthetic-secret"), null));
        assertThrows(ZeroException.class, () -> runtime.startSpan("Bearer synthetic-secret", TraceSpanKind.SERVER));
        assertNull(TraceRuntime.currentContext());
    }

    /** 单项、总量和数量预算都在添加之前拒绝，失败不破坏已有内容。 */
    @Test void oversizedAttributesFailBeforeRetention() {
        var exporter = new InMemoryTraceExporter(4);
        var runtime = new TraceRuntime(TraceSampler.always(), exporter);
        try (var span = runtime.startSpan("sizes", TraceSpanKind.INTERNAL)) {
            assertThrows(ZeroException.class, () -> span.attribute("long", "x".repeat(257)));
            for (int index = 0; index < 15; index++) span.attribute("f" + index, "x".repeat(256));
            span.attribute("last", "x".repeat(128));
            assertThrows(ZeroException.class, () -> span.attribute("overflow", "x".repeat(200)));
            span.attribute("f0", "updated");
        }
        assertEquals(16, exporter.spans().getFirst().attributes().size());
        try (var span = runtime.startSpan("count", TraceSpanKind.INTERNAL)) {
            for (int index = 0; index < 32; index++) span.attribute("f" + index, "v");
            assertThrows(ZeroException.class, () -> span.attribute("overflow", "v"));
        }
        assertEquals(32, exporter.spans().getLast().attributes().size());
    }

    /** 标准异步异常包装仅保留有限分类，不向出口提供Throwable。 */
    @Test void failureClassificationDoesNotRetainThrowable() {
        assertEquals(TraceFailure.TIMEOUT, TraceFailure.from(new CompletionException(new TimeoutException("secret"))));
        assertEquals(TraceFailure.CANCELLED, TraceFailure.from(new CancellationException("secret")));
        assertEquals(TraceFailure.FAILURE, TraceFailure.from(new AssertionError("secret")));
        assertTrue(TraceFailure.from(new CompletionException(null)) == TraceFailure.FAILURE);
    }

    /** 名称/属性共享日志显示控制边界，不允许Unicode换行和双向控制伪造诊断。 */
    @Test void traceContentUsesExistingUnicodeLayoutBoundary() {
        var runtime = new TraceRuntime(TraceSampler.always(), new InMemoryTraceExporter(4));
        for (String control : java.util.List.of("\u2028", "\u2029", "\u202E", "\u2066")) {
            assertThrows(IllegalArgumentException.class, () -> runtime.startSpan("name" + control, TraceSpanKind.INTERNAL));
            try (var span = runtime.startSpan("名称", TraceSpanKind.INTERNAL)) {
                assertThrows(ZeroException.class, () -> span.attribute("phase", "text" + control));
                assertThrows(ZeroException.class, () -> span.attribute("phase" + control, "text"));
                span.attribute("phase", "合法中文😀");
            }
        }
        assertNull(TraceRuntime.currentContext());
    }
}
