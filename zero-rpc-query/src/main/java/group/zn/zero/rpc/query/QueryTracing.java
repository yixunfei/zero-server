package group.zn.zero.rpc.query;

import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.log.BoundedTraceExporter;
import group.zn.zero.log.TraceContext;
import group.zn.zero.log.TraceContextPropagator;
import group.zn.zero.log.TraceExporter;
import group.zn.zero.log.TraceOperationOwner;
import group.zn.zero.log.TraceRuntime;
import group.zn.zero.log.TraceSpanKind;
import group.zn.zero.rpc.RpcCallContext;
import group.zn.zero.rpc.common.RpcResult;
import group.zn.zero.rpc.spi.RpcHandler;
import java.time.Duration;
import java.util.Objects;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Supplier;

/** 查询RPC的观测适配；资源与实际阶段由中立owner管理，不改变业务结果。 @author zn */
public final class QueryTracing implements AutoCloseable {
    /** 固定分类，不保留业务异常正文。 */
    private static final RuntimeException REJECTED = new IllegalStateException("rpc result failed");
    /** RpcResult中的超时保留TIMEOUT分类。 */
    private static final Throwable TIMED_OUT = new java.util.concurrent.TimeoutException("rpc timed out");
    /** 独占拥有活跃与导出责任，不创建线程。 */
    private final TraceOperationOwner operations;
    /** 固定维度计数，不保存非法父字段。 */
    private final AtomicLong invalidParents = new AtomicLong();

    /**
     * 成功后接管delegate；失败仍由调用者释放。所有参数在接管前验证。
     * @param delegate 快速返回真实异步阶段的出口，自身close须有界。
     * @param perMille 本地采样上限0..1000；0关闭导出但保留传播，远端未采样不重新打开。
     * @param maxInFlight 活跃span和真实导出各自的上限1..65536，没有等待队列。
     * @param closeTimeout 每阶段关闭观察预算，大于0且最多5分钟；不是进程总退出期限。
     */
    public QueryTracing(final TraceExporter delegate, final int perMille,
            final int maxInFlight, final Duration closeTimeout) {
        operations = new TraceOperationOwner(delegate, perMille, maxInFlight, closeTimeout);
    }

    /** 调用方薄装配；返回原stage，取消/异常语义不被观测包装替换。 */
    <T> CompletionStage<RpcResult<T>> call(final Supplier<CompletionStage<RpcResult<T>>> action) {
        return operations.observe("rpc.query", TraceSpanKind.CLIENT, TraceRuntime.currentContext(), span -> {
            if (span == null) return RpcCallContext.with(RpcCallContext.current()
                    .withTraceId(java.util.UUID.randomUUID().toString()).withTraceParent(""), action);
            span.attribute("rpc.system", "kafka");
            RpcCallContext context = RpcCallContext.current().withTraceId(span.context().traceId())
                    .withTraceParent(TraceContextPropagator.inject(span.context()));
            return RpcCallContext.with(context, action);
        }, (span, result) -> {
            span.attribute("rpc.attempts", Integer.toString(result.attempts().attempts()));
            span.attribute("rpc.unknown_outcomes", Integer.toString(result.attempts().unknownOutcomes()));
            return result.success() ? null : resultFailure(result.errorCode());
        });
    }

    /** 必须放在现有身份/权限门内部；父上下文不能绕过授权。 */
    RpcHandler protect(final RpcHandler handler) {
        Objects.requireNonNull(handler, "handler");
        return request -> {
            TraceContext parent = TraceContextPropagator.extract(request.traceParent()).orElse(null);
            if (!request.traceParent().isEmpty() && (parent == null || !parent.traceId().equals(request.traceId()))) {
                invalidParents.incrementAndGet(); parent = null;
            }
            return operations.observe("rpc.query", TraceSpanKind.SERVER, parent, span -> {
                if (span != null) span.attribute("rpc.system", "kafka");
                return handler.handle(request);
            }, (span, response) -> SystemErrorCode.OK.code().equals(response.errorCode().code())
                    ? null : resultFailure(response.errorCode()));
        };
    }

    private static Throwable resultFailure(final group.zn.zero.core.error.ErrorCode code) {
        return group.zn.zero.rpc.error.RpcErrorCode.REQUEST_TIMEOUT.code().equals(code.code()) ? TIMED_OUT : REJECTED;
    }

    /** @return 固定维度线程安全快照，不含身份、载荷、异常正文或任意标签。 */
    public Snapshot snapshot() {
        var state = operations.snapshot();
        return new Snapshot(state.export(), invalidParents.get(), state.exportFailures(), state.observationFailures(),
                state.maxActive(), state.active(), state.omitted(), state.closing());
    }

    /**
     * 在借用的QueryRuntime停止并关闭之后调用；保留真实导出责任和首次失败。
     * @throws RuntimeException 排空/出口清理失败，实际完成后可再次尝试清理。
     */
    @Override public void close() { operations.close(); }

    /** 固定维度快照；字段均为有界资源状态或累计计数。 @author zn */
    public record Snapshot(BoundedTraceExporter.Snapshot export, long invalidParents,
            long exportFailures, long observationFailures, int maxActive, int active, long omitted, boolean closing) { }
}
