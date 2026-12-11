package group.zn.zero.log;

import group.zn.zero.core.error.ZeroException;
import java.time.Duration;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * 导出实际在途预算和资源owner；不创建线程/等待队列，不重发或替换出口。
 * 下游必须快速返回真实完成阶段，同步抛错表示尚未取得导出工作。
 * @author zn
 */
public final class BoundedTraceExporter implements TraceExporter {
    /** 构造成功后独占拥有的出口。 */
    private final TraceExporter delegate;
    /** 正在等待实际完成的最大数量。 */
    private final int maxInFlight;
    /** 单次关闭观察预算，纳秒；不约束任意用户同步close代码。 */
    private final long closeNanos;
    /** close之间串行，不阻塞完成回调所用的this状态锁。 */
    private final Object closeLock = new Object();
    /** 停止准入后实际在途归零的信号。 */
    private final CompletableFuture<Void> drained = new CompletableFuture<>();
    /** 以下计数/状态由this保护。 */
    private int inFlight;
    private long accepted;
    private long rejected;
    private boolean closing;
    private boolean delegateClosed;
    /** 以下清理状态由closeLock保护；只尝试一次实际delegate.close。 */
    private boolean cleanupAttempted;
    private Throwable firstCloseFailure;

    /**
     * 创建拥有型包装；成功后调用者只关闭本对象，失败时delegate仍归调用者。
     * @param delegate 异步出口；不可为空，close本身须有界。
     * @param maxInFlight 真实在途上限，1..65536；不表示无界或默认。
     * @param closeTimeout 正关闭观察期限，最多5分钟；不代表进程硬退出。
     */
    public BoundedTraceExporter(final TraceExporter delegate, final int maxInFlight, final Duration closeTimeout) {
        Objects.requireNonNull(delegate, "delegate");
        Objects.requireNonNull(closeTimeout, "closeTimeout");
        if (maxInFlight < 1 || maxInFlight > 65_536 || closeTimeout.isNegative() || closeTimeout.isZero()
                || closeTimeout.compareTo(Duration.ofMinutes(5)) > 0) {
            throw new IllegalArgumentException("trace export budgets must be positive and bounded");
        }
        this.delegate = delegate;
        this.maxInFlight = maxInFlight;
        this.closeNanos = closeTimeout.toNanos();
    }

    /**
     * 非阻塞准入；容量满/关闭返回失败阶段。取消返回观察不归还实际名额。
     * null或不可观察的下游stage按未知完成保留责任，不冒充结束。
     * @param span 已验证且有界的不可变数据；不可为空。
     * @return 独立只读观察阶段；失败可观察，不隐式重试。
     */
    @Override public CompletionStage<Void> export(final SpanData span) {
        Objects.requireNonNull(span, "span");
        synchronized (this) {
            if (closing || inFlight == maxInFlight) {
                rejected++;
                return CompletableFuture.failedFuture(ZeroException.of(LogErrorCode.SINK_FAILED,
                        "trace export admission rejected", null));
            }
            inFlight++; accepted++;
        }
        CompletionStage<Void> actual;
        try { actual = delegate.export(span); }
        catch (RuntimeException | Error failure) {
            var slot = new Slot();
            slot.finished(failure);
            return slot.result.minimalCompletionStage();
        }
        // 只读取 JDK 原生已完成成功的阶段。自定义实现继续按观察契约处理。
        if (actual instanceof CompletableFuture<?> completed
                && completed.getClass() == CompletableFuture.class
                && completed.state() == Future.State.SUCCESS) {
            release();
            return CompletableFuture.completedStage(null);
        }
        var slot = new Slot();
        if (actual == null) {
            slot.result.completeExceptionally(ZeroException.of(LogErrorCode.SINK_FAILED,
                    "trace exporter returned no completion; result unknown", null));
        } else {
            try { actual.whenComplete((ignored, failure) -> slot.finished(failure)); }
            catch (RuntimeException | Error failure) {
                slot.result.completeExceptionally(ZeroException.of(LogErrorCode.SINK_FAILED,
                        "trace export completion unavailable; result unknown", failure));
            }
        }
        return slot.result.minimalCompletionStage();
    }

    /** @return 无IO的不可变预算快照；线程安全，不含trace/身份/载荷。 */
    public synchronized Snapshot snapshot() {
        return new Snapshot(maxInFlight, inFlight, closing, delegateClosed, accepted, rejected);
    }

    /**
     * 停止新准入并等实际完成，归零后才关闭下游。只由外部生命周期线程调用。
     * 超时/中断保留owner，后续显式close可补清理但仍报告首次失败。
     * @throws ZeroException 排空/清理失败；不把未完成导出当成功。
     */
    @Override public void close() {
        synchronized (closeLock) {
            synchronized (this) {
                closing = true;
                if (inFlight == 0) drained.complete(null);
            }
            if (!cleanupAttempted) {
                boolean ready = false;
                try { drained.get(closeNanos, TimeUnit.NANOSECONDS); ready = true; }
                catch (InterruptedException failure) { Thread.currentThread().interrupt(); remember(failure, false); }
                catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException failure) {
                    remember(failure, false);
                }
                if (ready) {
                    cleanupAttempted = true;
                    try {
                        delegate.close();
                        synchronized (this) { delegateClosed = true; }
                    } catch (Exception | Error failure) { remember(failure, true); }
                }
            }
            if (firstCloseFailure != null) {
                throw ZeroException.of(LogErrorCode.SINK_FAILED, "trace export close incomplete", firstCloseFailure);
            }
        }
    }

    private void release() {
        boolean drainedNow;
        synchronized (this) {
            inFlight--;
            drainedNow = closing && inFlight == 0;
        }
        if (drainedNow) drained.complete(null);
    }

    private void remember(final Throwable failure, final boolean cleanup) {
        if (firstCloseFailure == null) firstCloseFailure = failure;
        else if (cleanup && firstCloseFailure != failure) firstCloseFailure.addSuppressed(failure);
    }

    /**
     * 出口容量快照；计数只用于诊断，不作为身份标签。
     * @param maxInFlight 配置上限。
     * @param inFlight 仍未观察到真实完成的责任数。
     * @param closing 是否停止准入。
     * @param delegateClosed 是否已成功关闭出口。
     * @param accepted 累计准入数。
     * @param rejected 累计容量/关闭拒绝数。
     */
    public record Snapshot(int maxInFlight, int inFlight, boolean closing, boolean delegateClosed,
            long accepted, long rejected) { }

    /** 一项真实阶段的责任，防止第三方重复完成通知导致过量归还。 */
    private final class Slot {
        /** 调用者观察，不拥有底层stage。 */
        private final CompletableFuture<Void> result = new CompletableFuture<>();
        /** 真实完成至多归还一次。 */
        private final AtomicBoolean ended = new AtomicBoolean();

        void finished(final Throwable failure) {
            if (!ended.compareAndSet(false, true)) return;
            release();
            if (failure == null) result.complete(null);
            else result.completeExceptionally(failure);
        }
    }
}
