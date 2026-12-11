package group.zn.zero.rpc.query;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.log.InMemoryTraceExporter;
import group.zn.zero.log.TraceRuntime;
import group.zn.zero.log.TraceSampler;
import group.zn.zero.log.TraceSpanKind;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.io.PrintStream;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import org.junit.jupiter.api.Test;

/** 有界关闭诊断保留真正span字段，明确输出失败且不泄漏业务内容。 @author zn */
class QueryTraceDiagnosticsTest {
    /** 输出包含时间/父子/分类及不完整计数，绝不使用任意属性或Throwable正文。 */
    @Test void safeFieldsAndEvictionAreVisible() {
        var exporter = new InMemoryTraceExporter(2);
        var traces = new TraceRuntime(TraceSampler.always(), exporter);
        for (int i = 0; i < 3; i++) {
            try (var span = traces.startSpan("private-operation", TraceSpanKind.CLIENT)) {
                span.attribute("route", "private-business-marker");
                span.attribute("rpc.attempts", "2");
                span.attribute("rpc.unknown_outcomes", i == 2 ? "private-business-marker" : "1");
                span.error(new IllegalStateException("private failure payload"));
            }
        }
        try (var owner = new QueryTracing(exporter, 1000, 2, Duration.ofSeconds(1));
                var bytes = new ByteArrayOutputStream(); var stream = new PrintStream(bytes, false, StandardCharsets.UTF_8)) {
            QueryTraceDiagnostics.write(stream, "caller", exporter.spans(), owner.snapshot(), exporter.evictedSpans(), false);
            String text = bytes.toString(StandardCharsets.UTF_8);
            assertEquals(3, text.lines().count());
            assertTrue(text.contains("retained=2 evicted=1 active=0"));
            assertTrue(text.contains("phase=incomplete"));
            assertTrue(text.contains("started=") && text.contains(" ended="));
            assertTrue(text.contains("parent=- kind=CLIENT"));
            assertTrue(text.contains("status=FAILURE"));
            assertTrue(text.contains("attempts=2 unknownOutcomes=1"));
            assertTrue(text.contains("attempts=2 unknownOutcomes=-"));
            assertFalse(text.contains("private-"));
            assertFalse(text.contains("private failure"));
        } catch (IOException failure) {
            throw new AssertionError(failure);
        }
    }

    /** PrintStream吞掉的写异常必须转成可观察的关闭失败，不能声称导出成功。 */
    @Test void failedOutputIsReported() {
        var exporter = new InMemoryTraceExporter(1);
        try (var owner = new QueryTracing(exporter, 1000, 1, Duration.ofSeconds(1));
                var output = new PrintStream(new OutputStream() {
                    @Override public void write(final int value) throws IOException { throw new IOException("fixture"); }
                })) {
            assertThrows(RuntimeException.class, () -> QueryTraceDiagnostics.write(
                    output, "provider", exporter.spans(), owner.snapshot(), 0, true));
        }
    }
}
