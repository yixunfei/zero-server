package group.zn.zero.runtime.log;

import group.zn.zero.log.LogAppender;
import group.zn.zero.log.LogPipeline;
import group.zn.zero.log.LogSink;
import group.zn.zero.log.InMemoryTraceExporter;
import group.zn.zero.log.SystemLoggerLogSink;
import group.zn.zero.log.TraceRuntime;
import group.zn.zero.log.TraceSampler;
import group.zn.zero.runtime.api.ComponentKey;
import group.zn.zero.runtime.assembly.RuntimeModule;
import group.zn.zero.runtime.bootstrap.RuntimeBasics;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeConfigKeys;
import group.zn.zero.runtime.capability.StandardRuntimeCapabilityModel;
import group.zn.zero.runtime.spi.ComponentContribution;
import group.zn.zero.runtime.spi.ComponentDescriptor;
import group.zn.zero.runtime.spi.ComponentKind;
import group.zn.zero.runtime.spi.RuntimeComponentProvider;
import group.zn.zero.runtime.spi.RuntimeProviders;
import java.util.function.Supplier;
import java.util.List;
import java.util.Objects;

/**
 * Logging integration; the pipeline consumes the selected configuration and terminal sink.
 *
 * <p>需要自定义输出时向 LogRuntime.module 提供终端 LogSink 的 supplier。
 * 业务写入 LOG_APPENDER，让日志经过同一条校验与输出管线。</p>
 */
public final class LogRuntime {
    public static final ComponentKey<LogSink> TERMINAL_LOG_SINK = ComponentKey.single(
            StandardRuntimeCapabilityModel.TERMINAL_LOG_SINK, LogSink.class);
    public static final ComponentKey<LogAppender> LOG_APPENDER = ComponentKey.single(
            StandardRuntimeCapabilityModel.LOG_APPENDER, LogAppender.class);
    /** Trace 运行时 key；默认 exporter 仅供本地原型与测试使用。 */
    public static final ComponentKey<TraceRuntime> TRACE_RUNTIME = ComponentKey.single(
            StandardRuntimeCapabilityModel.TRACE_RUNTIME, TraceRuntime.class);

    private LogRuntime() {
    }

    public static RuntimeModule module() {
        return module(() -> SystemLoggerLogSink.named("zero.runtime"));
    }

    public static RuntimeModule module(final Supplier<? extends LogSink> sink) {
        return RuntimeModule.of("zero.log", providers(sink), LOG_APPENDER, TRACE_RUNTIME);
    }

    public static List<RuntimeComponentProvider> providers(final Supplier<? extends LogSink> sink) {
        Objects.requireNonNull(sink, "sink");
        return List.of(
                RuntimeProviders.create(ComponentDescriptor.builder(StandardRuntimeCapabilityModel.LOCAL_LOG_SINK)
                        .provide(TERMINAL_LOG_SINK).kind(ComponentKind.LOCAL).build(), context -> {
                            LogSink terminal = Objects.requireNonNull(sink.get(), "terminal sink");
                            if (terminal instanceof AutoCloseable resource) context.resources().register(resource);
                            return ComponentContribution.builder().bind(TERMINAL_LOG_SINK, terminal).build();
                        }),
                RuntimeProviders.create(ComponentDescriptor.builder(StandardRuntimeCapabilityModel.LOCAL_LOG_APPENDER)
                        .provide(LOG_APPENDER).require(RuntimeBasics.CONFIG).require(TERMINAL_LOG_SINK)
                        .kind(ComponentKind.LOCAL).build(), context -> {
                            String mode = context.require(RuntimeBasics.CONFIG).getOrDefault(
                                    ZeroRuntimeConfigKeys.ZERO_MODE, ZeroRuntimeConfigKeys.MODE_LOCAL);
                            return ComponentContribution.builder().bind(LOG_APPENDER, new LogPipeline(
                                    List.of(record -> record.withField("runtimeMode", mode)),
                                    context.require(TERMINAL_LOG_SINK))).build();
                        }),
                RuntimeProviders.create(ComponentDescriptor.builder(StandardRuntimeCapabilityModel.LOCAL_TRACE)
                        .provide(TRACE_RUNTIME).kind(ComponentKind.LOCAL).build(), context ->
                        ComponentContribution.builder().bind(TRACE_RUNTIME,
                                new TraceRuntime(TraceSampler.always(), new InMemoryTraceExporter(4096))).build()));
    }
}
