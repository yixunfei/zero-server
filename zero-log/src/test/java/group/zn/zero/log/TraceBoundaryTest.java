package group.zn.zero.log;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;

/** 采样传播与作用域失败不能伪造上下文或遗留未结束观察。 @author zn */
class TraceBoundaryTest {
    /** 未采样仍传播父子标识，但不能向下游谎称已采样。 */
    @Test void neverSamplerPropagatesUnsampledFlag() {
        var exporter = new InMemoryTraceExporter(4);
        var runtime = new TraceRuntime(TraceSampler.never(), exporter);
        try (var span = runtime.startSpan("request", TraceSpanKind.CLIENT)) {
            String header = TraceContextPropagator.inject(span.context());
            assertTrue(header.endsWith("-00"));
            assertEquals(header, TraceContextPropagator.inject(TraceContextPropagator.extract(header).orElseThrow()));
        }
        assertTrue(exporter.spans().isEmpty());
        assertNull(TraceRuntime.currentContext());
    }

    /** 禁止截断、补零和非十六进制标识变成一个貌似有效的链路。 */
    @Test void invalidContextIsRejectedBeforeWire() {
        assertThrows(IllegalArgumentException.class, () -> new TraceContext("token", "span", null));
        assertThrows(IllegalArgumentException.class,
                () -> new TraceContext("0".repeat(32), "1".repeat(16), null));
        assertTrue(TraceContextPropagator.extract("00-" + "A".repeat(32) + "-" + "1".repeat(16) + "-01").isEmpty());
    }

    /** 父先关闭必须拒绝且保持子scope，随后仍可按正确顺序结束。 */
    @Test void outOfOrderCloseDoesNotOverwriteChildContext() {
        var exporter = new InMemoryTraceExporter(4);
        var runtime = new TraceRuntime(TraceSampler.always(), exporter);
        var parent = runtime.startSpan("parent", TraceSpanKind.SERVER);
        var child = runtime.startSpan("child", TraceSpanKind.INTERNAL);
        try {
            assertThrows(IllegalStateException.class, parent::close);
            assertSame(child.context(), TraceRuntime.currentContext());
            assertTrue(exporter.spans().isEmpty());
            child.close();
            assertSame(parent.context(), TraceRuntime.currentContext());
            parent.close();
            assertNull(TraceRuntime.currentContext());
            assertEquals(2, exporter.spans().size());
        } finally {
            // 失败复现也清理本测试ThreadLocal，不污染其它测试；无后台资源。
            TraceRuntime.restore(null);
        }
    }

    /** 无效名字在scope取得之前拒绝，不留下未关闭span。 */
    @Test void invalidNameDoesNotAcquireScope() {
        var runtime = new TraceRuntime(TraceSampler.always(), new InMemoryTraceExporter(4));
        try {
            assertThrows(IllegalArgumentException.class, () -> runtime.startSpan(" ", TraceSpanKind.SERVER));
            assertNull(TraceRuntime.currentContext());
        } finally { TraceRuntime.restore(null); }
    }

    /** 即使系统壁钟回拨导致导出模型拒绝，观察仍须确定失败而不是永久pending。 */
    @Test void exportModelFailureTerminatesObservationAndRestoresContext() {
        var runtime = new TraceRuntime(TraceSampler.always(), new InMemoryTraceExporter(4), new ReversedClock());
        var span = runtime.startSpan("clock", TraceSpanKind.INTERNAL);
        assertThrows(IllegalArgumentException.class, span::close);
        assertNull(TraceRuntime.currentContext());
        assertTrue(span.exportResult().toCompletableFuture().isCompletedExceptionally());
    }

    /** 确定性壁钟回拨，无等待或生产计时修改。 */
    private static final class ReversedClock extends Clock {
        /** 两次读取分别为开始和结束。 */
        private final AtomicInteger reads = new AtomicInteger();
        @Override public ZoneId getZone() { return ZoneOffset.UTC; }
        @Override public Clock withZone(final ZoneId zone) { return this; }
        @Override public Instant instant() { return Instant.ofEpochSecond(2 - reads.getAndIncrement()); }
    }
}
