package group.zn.zero.runtime.log;

import static org.junit.jupiter.api.Assertions.assertEquals;

import group.zn.zero.core.config.MapZeroConfig;
import group.zn.zero.log.InMemoryLogSink;
import group.zn.zero.log.LogLevel;
import group.zn.zero.log.LogOperation;
import group.zn.zero.log.LogResult;
import group.zn.zero.log.LogSource;
import group.zn.zero.log.LogType;
import group.zn.zero.log.ZeroLogRecord;
import group.zn.zero.log.TraceSpanKind;
import group.zn.zero.runtime.api.GameRuntime;
import group.zn.zero.runtime.bootstrap.RuntimeBasics;
import java.time.Instant;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.Map;
import org.junit.jupiter.api.Test;

class LogRuntimeTest {
    /** provider 创建的有状态终端由 runtime 关闭且只关闭一次。 */
    @Test void runtimeClosesOwnedTerminalSink() {
        var sink = new ClosingSink();
        var runtime = RuntimeBasics.builder().install(LogRuntime.module(() -> sink)).build();
        runtime.start();
        runtime.close();
        runtime.close();
        assertEquals(1, sink.closes);
    }

    /** 可观察关闭次数的测试终端。 */
    private static final class ClosingSink implements group.zn.zero.log.LogSink, AutoCloseable {
        /** 关闭次数。 */
        private int closes;
        @Override public void append(final ZeroLogRecord record) { }
        @Override public void close() { closes++; }
    }
    @Test
    void pipelineUsesSelectedConfigurationAndSinkWithoutCreatingReplacedDefault() {
        AtomicInteger defaults = new AtomicInteger();
        InMemoryLogSink replacement = new InMemoryLogSink();
        var composition = RuntimeBasics.builder()
                .install(LogRuntime.module(() -> {
                    defaults.incrementAndGet();
                    return new InMemoryLogSink();
                }))
                .replace(RuntimeBasics.CONFIG, new MapZeroConfig(Map.of("zero.mode", "custom")))
                .replace(LogRuntime.TERMINAL_LOG_SINK, replacement);
        composition.diagnose();
        assertEquals(0, defaults.get());
        try (GameRuntime runtime = composition.build()) {
            runtime.start();
            runtime.require(LogRuntime.LOG_APPENDER).append(ZeroLogRecord.create(
                    Instant.now(), LogLevel.INFO, LogType.RUNTIME, new LogSource("test", "local", "log"),
                    new LogOperation("write", LogResult.SUCCESS, null), "trace-test", "created", Map.of()));
            assertEquals(1, replacement.records().size());
            assertEquals("custom", replacement.records().getFirst().fields().get("runtimeMode"));
            assertEquals(0, defaults.get());
        }
    }

    /** 本地日志模块同时装配 trace runtime，并通过默认内存 exporter 完成 span 生命周期。 */
    @Test
    void moduleProvidesTraceRuntime() {
        try (GameRuntime runtime = RuntimeBasics.builder().install(LogRuntime.module(() -> new InMemoryLogSink())).build()) {
            runtime.start();
            try (var span = runtime.require(LogRuntime.TRACE_RUNTIME).startSpan("runtime-test", TraceSpanKind.INTERNAL)) {
                span.attribute("component", "runtime-log");
            }
        }
    }
}
