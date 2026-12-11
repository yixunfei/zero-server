package group.zn.zero.log;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.List;
import java.util.concurrent.CompletableFuture;
import org.junit.jupiter.api.Test;

/**
 * trace 上下文传播、采样与异步 exporter 契约测试。
 *
 * @author zn
 */
class TraceRuntimeTest {
    /** 有限记录不冒充完整历史，淘汰计数与保留顺序匹配。 */
    @Test void memoryExporterReportsEvictedRecords() {
        var exporter = new InMemoryTraceExporter(2);
        var runtime = new TraceRuntime(TraceSampler.always(), exporter);
        for (int i = 0; i < 4; i++) {
            runtime.startDetachedSpan("operation" + i, TraceSpanKind.INTERNAL, null).close();
        }
        assertEquals(2, exporter.evictedSpans());
        assertEquals(List.of("operation2", "operation3"), exporter.spans().stream().map(SpanData::name).toList());
    }

    /** 导出异步失败必须可观察，不能改写业务线程的上下文。 */
    @Test
    void asynchronousExportFailureRemainsObservable() {
        var failure = new IllegalStateException("export unavailable");
        var runtime = new TraceRuntime(TraceSampler.always(), span -> CompletableFuture.failedFuture(failure));
        var span = runtime.startSpan("failed", TraceSpanKind.INTERNAL);
        span.close();
        var result = org.junit.jupiter.api.Assertions.assertThrows(java.util.concurrent.CompletionException.class,
                () -> span.exportResult().toCompletableFuture().join());
        org.junit.jupiter.api.Assertions.assertSame(failure, result.getCause());
        assertNull(TraceRuntime.currentContext());
    }

    /** 验证 span 关闭后导出且上下文恢复为父上下文。 */
    @Test
    void exportsSpanAndRestoresParentContext() {
        InMemoryTraceExporter exporter = new InMemoryTraceExporter(4);
        TraceRuntime runtime = new TraceRuntime(TraceSampler.always(), exporter);
        assertNull(TraceRuntime.currentContext());
        try (TraceSpan span = runtime.startSpan("request", TraceSpanKind.SERVER)) {
            span.attribute("route", "/health");
            assertEquals(span.context(), TraceRuntime.currentContext());
        }
        assertNull(TraceRuntime.currentContext());
        List<SpanData> spans = exporter.spans();
        assertEquals(1, spans.size());
        assertEquals("/health", spans.getFirst().attributes().get("route"));
    }

    /** 验证 never sampler 不会向出口发送 span。 */
    @Test
    void unsampledSpanDoesNotExport() {
        InMemoryTraceExporter exporter = new InMemoryTraceExporter(4);
        TraceRuntime runtime = new TraceRuntime(TraceSampler.never(), exporter);
        try (TraceSpan ignored = runtime.startSpan("ignored", TraceSpanKind.INTERNAL)) {
            // no-op
        }
        assertEquals(List.of(), exporter.spans());
        TraceRuntime.wrap(() -> CompletableFuture.completedFuture("ok"));
    }

    /** 验证 traceparent 可在 RPC/MQ 等适配器边界往返并拒绝全零标识。 */
    @Test
    void propagatesW3cTraceparent() {
        TraceContext context = new TraceContext("0123456789abcdef0123456789abcdef", "0123456789abcdef", null);
        String header = TraceContextPropagator.inject(context);
        assertEquals(context, TraceContextPropagator.extract(header).orElseThrow());
        assertTrue(TraceContextPropagator.extract(
                "00-00000000000000000000000000000000-0123456789abcdef-01").isEmpty());
    }
}
