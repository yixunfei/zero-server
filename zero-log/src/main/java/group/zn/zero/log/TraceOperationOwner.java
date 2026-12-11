package group.zn.zero.log;

import group.zn.zero.core.error.ZeroException;
import java.time.Duration;
import java.util.Objects;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.ThreadLocalRandom;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.Function;
import java.util.function.BiFunction;
import java.util.function.Supplier;

/** 异步操作的有界观测owner；复用于查询与自定义服务调用，不依赖RPC或具体业务。 @author zn */
public final class TraceOperationOwner implements AutoCloseable {
    /** 固定分类输入，绝不持有业务异常正文。 */
    private static final RuntimeException REJECTED = new IllegalStateException("operation observation failed");
    /** 本对象独占拥有出口；runtime只借用本对象。 */
    private final BoundedTraceExporter exporter;
    /** 复用统一上下文，不复制传播协议。 */
    private final TraceRuntime traces;
    /** 固定维度计数，无原始父上下文或异常标签。 */
    private final AtomicLong exportFailures = new AtomicLong();
    private final AtomicLong observationFailures = new AtomicLong();
    /** 活跃span与导出是两个有界阶段；实际业务结束前不能关闭出口。 */
    private final int maxActive;
    private final long closeNanos;
    private final Object closeLock = new Object();
    private final CompletableFuture<Void> drained = new CompletableFuture<>();
    private int active;
    private boolean closing;
    private long omitted;
    /** closeLock保护；重复close不改写首次失败。 */
    private Throwable firstCloseFailure;
    /** 仅附加一次真实出口清理失败，不无限叠加重复close包装。 */
    private boolean exporterCloseFailureRecorded;

    /**
     * 成功后接管delegate；失败仍由调用者释放。所有参数在接管前验证。
     * @param delegate 快速返回真实异步阶段的出口，自身close须有界。
     * @param perMille 本地采样上限0..1000；0关闭导出但保留传播，远端未采样不重新打开。
     * @param maxInFlight 活跃span和真实导出各自的上限1..65536，没有等待队列。
     * @param closeTimeout 每阶段关闭观察预算，大于0且最多5分钟，不是进程总退出期限。
     */
    public TraceOperationOwner(final TraceExporter delegate, final int perMille,
            final int maxInFlight, final Duration closeTimeout) {
        if (perMille < 0 || perMille > 1000) throw new IllegalArgumentException("trace sample per mille out of range");
        exporter = new BoundedTraceExporter(delegate, maxInFlight, closeTimeout);
        maxActive = maxInFlight;
        closeNanos = closeTimeout.toNanos();
        traces = new TraceRuntime((name, parent) -> (parent == null || parent.sampled())
                && (perMille == 1000 || perMille > 0 && ThreadLocalRandom.current().nextInt(1000) < perMille), exporter);
    }

    /**
     * 围绕一次实际异步操作记录span，原stage与业务异常保持不变，不取得线程或队列。
     * @param operation 固定且有界的操作名，不得包含身份、载荷或请求ID。
     * @param kind 操作类型，不可为空。
     * @param parent 显式不可变父上下文，null开启新链路，不读取当前线程。
     * @param action 同步提交函数；span为null表示容量满或关闭而省略观测，仍须执行原业务。
     *               span仅供读取上下文和有界属性，不得由调用方关闭。
     * @param resultFailure 完成结果的固定错误分类；成功返回null，不保留异常正文。
     *                      分类自身失败只记观测失败，不改写原stage。
     * @param <T> 实际业务结果类型。
     * @return 原stage；取消这个stage是否结束业务由原stage契约决定，owner不会猜测完成。
     */
    public <T> CompletionStage<T> observe(final String operation, final TraceSpanKind kind,
            final TraceContext parent, final Function<TraceSpan, CompletionStage<T>> action,
            final BiFunction<TraceSpan, T, Throwable> resultFailure) {
        Objects.requireNonNull(action, "action"); Objects.requireNonNull(resultFailure, "resultFailure");
        SpanData.requireName(operation); Objects.requireNonNull(kind, "kind");
        TraceSpan span = begin(operation, kind, parent);
        if (span == null) return action.apply(null);
        return invoke(span, () -> action.apply(span), result -> resultFailure.apply(span, result));
    }
    /** scope只包同步提交；实际完成在任意线程，不借用该线程的上下文。 */
    private <T> CompletionStage<T> invoke(final TraceSpan span, final Supplier<CompletionStage<T>> action,
            final Function<T, Throwable> resultFailure) {
        var finished = new AtomicBoolean();
        var submitted = new AtomicReference<CompletionStage<T>>();
        try {
            TraceRuntime.runWithContext(span.context(), () -> submitted.set(Objects.requireNonNull(action.get(), "operation stage")));
        } catch (RuntimeException | Error failure) {
            finish(span, finished, failure);
            throw failure;
        }
        CompletionStage<T> stage = submitted.get();
        try {
            stage.whenComplete((response, failure) -> {
                Throwable outcome = failure;
                if (outcome == null) {
                    try { outcome = response == null ? REJECTED : resultFailure.apply(response); }
                    catch (RuntimeException | Error invalidClassification) {
                        observationFailures.incrementAndGet(); outcome = REJECTED;
                    }
                }
                finish(span, finished, outcome);
            });
        } catch (RuntimeException | Error failure) {
            // 无法观察不代表业务结束；保留活跃责任，关闭明确超时，原stage仍原样交回。
            observationFailures.incrementAndGet();
            span.error(failure);
        }
        return stage;
    }

    private void finish(final TraceSpan span, final AtomicBoolean finished, final Throwable failure) {
        if (!finished.compareAndSet(false, true)) return;
        try {
            if (failure != null) span.error(failure);
            try { span.close(); }
            catch (RuntimeException | Error exportFailure) {
                exportFailures.incrementAndGet();
                return;
            }
            span.exportResult().whenComplete((ignored, exportFailure) -> {
                if (exportFailure != null) exportFailures.incrementAndGet();
            });
        } finally {
            release();
        }
    }

    private TraceSpan begin(final String operation, final TraceSpanKind kind, final TraceContext parent) {
        synchronized (this) {
            if (closing || active == maxActive) { omitted++; return null; }
            active++;
        }
        try { return traces.startDetachedSpan(operation, kind, parent); }
        catch (RuntimeException | Error failure) { release(); throw failure; }
    }

    private void release() {
        boolean done;
        synchronized (this) { active--; done = closing && active == 0; }
        if (done) drained.complete(null);
    }

    /** @return 固定维度线程安全快照，不含身份、载荷、异常正文或任意标签。 */
    public synchronized Snapshot snapshot() {
        return new Snapshot(exporter.snapshot(), exportFailures.get(), observationFailures.get(),
                maxActive, active, omitted, closing);
    }

    /**
     * 应在借用本owner的实际业务停止并关闭之后调用；保留真实导出责任和首次失败。
     * @throws RuntimeException 排空/出口清理失败；允许实际完成后再次尝试清理。
     */
    @Override public void close() {
        synchronized (closeLock) {
            synchronized (this) {
                closing = true;
                if (active == 0) drained.complete(null);
            }
            try {
                drained.get(closeNanos, TimeUnit.NANOSECONDS);
                try { exporter.close(); }
                catch (RuntimeException | Error failure) {
                    if (firstCloseFailure == null) firstCloseFailure = failure;
                    else if (!exporterCloseFailureRecorded && firstCloseFailure != failure) firstCloseFailure.addSuppressed(failure);
                    exporterCloseFailureRecorded = true;
                }
            } catch (InterruptedException failure) {
                Thread.currentThread().interrupt();
                if (firstCloseFailure == null) firstCloseFailure = failure;
            } catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException | RuntimeException failure) {
                if (firstCloseFailure == null) firstCloseFailure = failure;
            }
            if (firstCloseFailure != null) {
                throw ZeroException.of(LogErrorCode.SINK_FAILED, "async trace close failed; inspect lifecycle snapshot", firstCloseFailure);
            }
        }
    }

    /** 固定维度快照；字段均为有界资源状态或累计计数。 @author zn */
    public record Snapshot(BoundedTraceExporter.Snapshot export,
            long exportFailures, long observationFailures, int maxActive, int active, long omitted, boolean closing) { }
}
