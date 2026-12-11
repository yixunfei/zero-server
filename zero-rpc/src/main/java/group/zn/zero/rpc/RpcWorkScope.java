package group.zn.zero.rpc;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.core.error.ErrorCode;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.security.SecurityContextBridge;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.Supplier;

/**
 * RPC实际工作的有界排队、完成与身份传播；借用执行器，不创建线程，不提供硬取消。
 * 多个链路应共用其资源owner的一只范围；观察者取消不能取消实际stage或提前释放容量。
 * @author zn
 */
public final class RpcWorkScope {
    /** 非内联受管 IO 执行器，必须执行或明确拒绝任务。 */
    private final Executor executor;
    /** 在途硬上限，包含排队、路由与实际提交。 */
    private final int maximum;
    /** 入口所属契约的稳定拒绝码；不改变既有owner桥接错误分类。 */
    private final ErrorCode closedCode;
    private final ErrorCode overloadedCode;
    /** 准入和排空的短临界区。 */
    private final Object lock = new Object();
    /** 当前计数，仅在 lock 内访问。 */
    private int active;
    /** 关闭状态，仅在 lock 内访问。 */
    private boolean stopped;
    /** 真实调用全部结束的屏障，不暴露可写 future。 */
    private final CompletableFuture<Void> drained = new CompletableFuture<>();

    /** 默认RPC错误语义；构造无资源，executor须执行任务或明确拒绝，不能静默丢弃。 */
    public RpcWorkScope(final Executor executor, final int maximum) {
        this(executor, maximum, RpcErrorCode.CLOSED, RpcErrorCode.OVERLOADED);
    }

    /**
     * 复用实际工作语义并保留已有上层契约的拒绝码；无IO，线程安全。
     * @param executor 非内联受管IO执行器，借用、不关闭。
     * @param maximum 排队与实际工作共享的正数上限；不设额外等待队列。
     * @param closedCode 已停止时的机器码，不可空。
     * @param overloadedCode 容量不足时的机器码，不可空。
     */
    public RpcWorkScope(final Executor executor, final int maximum, final ErrorCode closedCode, final ErrorCode overloadedCode) {
        this.executor = Objects.requireNonNull(executor, "executor");
        if (maximum < 1) throw new IllegalArgumentException("maximum must be positive");
        this.maximum = maximum;
        this.closedCode = Objects.requireNonNull(closedCode); this.overloadedCode = Objects.requireNonNull(overloadedCode);
    }

    /**
     * 先取得预算再排队；action返回真实完成阶段，不能用观察超时替身提前结束实际工作。
     * 捕获本次可信身份并只在action调用期间恢复，执行器原上下文随后恢复；异步续段仍需显式上下文。
     * @param action 同步开始阶段，不能返回空；内部负责检查原请求期限，不会自动重试。
     * @return 独立观察stage；取消/complete仅影响观察副本，不改变真实工作或排空。
     */
    public <T> CompletionStage<T> submit(final Supplier<CompletionStage<T>> action) {
        Objects.requireNonNull(action, "action");
        var context = SecurityContextBridge.current().orElse(null);
        synchronized (lock) {
            if (stopped) return CompletableFuture.failedStage(ZeroException.of(closedCode));
            if (active == maximum) return CompletableFuture.failedStage(ZeroException.of(overloadedCode));
            active++;
        }
        var result = new CompletableFuture<T>();
        var finished = new AtomicBoolean();
        try {
            executor.execute(() -> {
                if (finished.get()) return;
                try {
                    CompletionStage<T> stage = context == null ? SecurityContextBridge.without(action)
                            : SecurityContextBridge.with(context, action);
                    Objects.requireNonNull(stage, "operation stage").whenComplete(
                            (value, failure) -> complete(result, finished, value, failure));
                } catch (RuntimeException | Error failure) { complete(result, finished, null, failure); }
            });
        } catch (RuntimeException | Error failure) { complete(result, finished, null, failure); }
        return result.minimalCompletionStage();
    }

    private <T> void complete(final CompletableFuture<T> result, final AtomicBoolean finished,
            final T value, final Throwable failure) {
        if (!finished.compareAndSet(false, true)) return;
        boolean empty;
        synchronized (lock) { active--; empty = stopped && active == 0; }
        if (failure == null) result.complete(value); else result.completeExceptionally(failure);
        if (empty) drained.complete(null);
    }

    /** 停止新准入，返回真实工作全部结束的观察屏障；非阻塞、幂等，不关闭借用资源。 */
    public CompletionStage<Void> stop() {
        boolean empty;
        synchronized (lock) { stopped = true; empty = active == 0; }
        if (empty) drained.complete(null);
        return drained.minimalCompletionStage();
    }

    /** @return 是否停止新准入；不代表所有实际工作已完成，排空应观察stop的阶段。 */
    public boolean stopped() { synchronized (lock) { return stopped; } }
}
