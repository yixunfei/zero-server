String serviceTracingJava({required bool otlp, required bool nonKafka}) => _tracing
    .replaceAll('@OTLP_IMPORTS@', otlp ? _otlpImports : '')
    .replaceAll('@OTLP_FIELDS@', otlp ? _otlpFields : '')
    .replaceAll('@OTLP_BUDGET@', otlp ? ', OtlpTarget target' : '')
    .replaceAll(
        '@OTLP_BUDGET_CONSTRUCTOR@', otlp ? _otlpBudgetConstructor : ' ')
    .replaceAll('@OTLP_PREPARE@', otlp ? _otlpPrepare : '')
    .replaceAll('@TRACE_CLOSE_PREPARE@', nonKafka ? _transportClose : '')
    .replaceAll('@TRACE_CLOSE_KEY@', nonKafka ? 'closeKey' : 'prefix + "closeMillis"')
    .replaceAll('@OTLP_TARGET@', otlp ? ', target' : '')
    .replaceAll(
        '@OTLP_CONSTRUCTOR@', otlp ? _otlpConstructor : _localConstructor)
    .replaceAll('@OTLP_CLOSE@', otlp ? _otlpClose : 'operations.close();');

const _tracing = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.log.InMemoryTraceExporter;
import group.zn.zero.log.SpanData;
import group.zn.zero.log.TraceContext;
import group.zn.zero.log.TraceContextPropagator;
import group.zn.zero.log.TraceOperationOwner;
import group.zn.zero.log.TraceSpanKind;
@OTLP_IMPORTS@import java.time.Duration;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Function;
import java.util.function.Supplier;

/** 单服务调用观测。业务执行域与关闭预算由组合根提供。 @author zn */
public final class ServiceTracing {
    private static final RuntimeException REJECTED = new IllegalStateException("service operation rejected");
    private final InMemoryTraceExporter exporter;
    private final TraceOperationOwner operations;
    private final AtomicLong invalidParents = new AtomicLong();
@OTLP_FIELDS@
    record Budget(int samplePerMille, int maxInflight, int retained, Duration closeTimeout@OTLP_BUDGET@) {@OTLP_BUDGET_CONSTRUCTOR@}

    static Budget prepare(final String id, final ServiceSettings settings) {
        String prefix = id + ".runtime.rpc.";
        String enabled = prefix + "trace.enabled";
        if (!settings.has(enabled) || !settings.enabled(enabled)) return null;
@OTLP_PREPARE@@TRACE_CLOSE_PREPARE@        return new Budget(settings.number(prefix + "trace.samplePerMille"), settings.number(prefix + "trace.maxInflight"),
                settings.number(prefix + "trace.retainedSpans"), Duration.ofMillis(settings.number(@TRACE_CLOSE_KEY@))@OTLP_TARGET@);
    }

@OTLP_CONSTRUCTOR@

    /** 只接收已经通过完整请求验签、身份、操作和路由检查的字段。 */
    TraceContext parent(final String traceId, final String header) {
        if (header.isEmpty()) return null;
        var parent = TraceContextPropagator.extract(header).orElse(null);
        if (parent == null || !parent.traceId().equals(traceId)) {
            invalidParents.incrementAndGet();
            return null;
        }
        return parent;
    }

    CompletionStage<JsonObject> observe(final String operation, final TraceSpanKind kind, final ServiceCallContext parent,
            final Function<ServiceCallContext, CompletionStage<JsonObject>> action) {
        return operations.observe(operation, kind, parent.trace(), span -> {
            if (span == null) return action.apply(parent);
            return action.apply(parent.withTrace(span.context()));
        }, (span, result) -> {
            var ok = result.get("ok");
            return ok != null && ok.isJsonPrimitive() && ok.getAsJsonPrimitive().isBoolean() && !ok.getAsBoolean()
                    ? REJECTED : null;
        });
    }

    /** 同步观察一次原 provider 操作，沿用调用的父上下文和预算。 */
    <T> T measure(final String operation, final ServiceCallContext parent, final Supplier<T> action) {
        var observed = operations.observe(operation, TraceSpanKind.INTERNAL, parent.trace(),
                ignored -> CompletableFuture.completedFuture(action.get()), (span, result) -> null);
        return observed.toCompletableFuture().join();
    }

    Snapshot snapshot() { return new Snapshot(exporter.spans(), exporter.evictedSpans(), invalidParents.get(), operations.snapshot()); }
    void close() { @OTLP_CLOSE@ }

    /** 只读有限快照。保留链路 ID 与框架阶段，没有主体、请求正文或原异常内容。 @author zn */
    public record Snapshot(List<SpanData> spans, long evicted, long invalidParents, TraceOperationOwner.Snapshot operations) {
        public Snapshot { spans = List.copyOf(spans); }
    }
}
''';

const _transportClose = r'''        String closeKey = prefix + "closeMillis";
        if (!settings.has(closeKey)) {
            String localDrain = id + ".runtime.localCall.drainMillis";
            closeKey = settings.has(localDrain) ? localDrain : id + ".runtime.network.drainMillis";
        }
''';

const _localConstructor = r'''    ServiceTracing(final Budget budget) {
        exporter = new InMemoryTraceExporter(budget.retained());
        operations = new TraceOperationOwner(exporter, budget.samplePerMille(), budget.maxInflight(), budget.closeTimeout());
    }
''';

const _otlpImports = r'''import group.zn.zero.log.OtlpTraceExporter;
import group.zn.zero.log.otlp.http.OtlpHttpTransport;
import group.zn.zero.runtime.bootstrap.CloseSequence;
''';

const _otlpFields = r'''    private final CloseSequence closing;
    private record OtlpTarget(int port, Duration timeout) { }
''';

const _otlpBudgetConstructor = '\n'
    r'''
        Budget(final int samplePerMille, final int maxInflight, final int retained, final Duration closeTimeout) {
            this(samplePerMille, maxInflight, retained, closeTimeout, null);
        }
    ''';

const _otlpPrepare = r'''        String otlp = prefix + "trace.otlp.";
        OtlpTarget target = settings.has(otlp + "enabled") && settings.enabled(otlp + "enabled")
                ? new OtlpTarget(settings.number(otlp + "port"), Duration.ofMillis(settings.number(otlp + "exportTimeoutMillis")))
                : null;
''';

const _otlpConstructor =
    r'''    ServiceTracing(final Budget budget) { this("trace-test", budget); }

    ServiceTracing(final String id, final Budget budget) {
        exporter = new InMemoryTraceExporter(budget.retained());
        var target = budget.target();
        var transport = target == null ? null : new OtlpHttpTransport(
                id, target.port(), target.timeout(), budget.closeTimeout(), budget.maxInflight());
        var downstream = transport == null ? exporter : new OtlpTraceExporter(span ->
                exporter.export(span).thenCompose(ignored -> transport.send(span)));
        operations = new TraceOperationOwner(downstream, budget.samplePerMille(), budget.maxInflight(), budget.closeTimeout());
        closing = transport == null ? null : new CloseSequence(CloseSequence.repeatable(operations),
                CloseSequence.repeatable(transport));
    }
''';

const _otlpClose =
    r'''if (closing == null) operations.close(); else closing.close();''';
