package group.zn.zero.net;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityContextBridge;
import java.util.List;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.Executor;
import java.util.function.Function;
import java.util.function.Supplier;

/**
 * 跨连接/传输共享的异步业务在途预算；不创建线程或队列。
 * 在提交受管执行器前取得名额，委托须线程安全；生产装配须提供不内联执行器。
 * 名额保持至委托结果实际完成，返回信号被取消不会取消业务或提前释放预算。
 * @author zn
 */
public final class BoundedFrameHandler implements ServerFrameHandler, AutoCloseable {
    /** 借用业务处理器，不管理其生命周期。 */
    private final ServerFrameHandler delegate;
    /** 借用受管执行器，不负责关闭。 */
    private final Executor executor;
    /** 并发上限。 */
    private final int capacity;
    /** 关闭后全部已准入业务完成的内部信号。 */
    private final CompletableFuture<Void> drained = new CompletableFuture<>();
    /** 在途数与关闭状态仅在自身锁中访问。 */
    private int inFlight;
    /** 永久停止准入。 */
    private boolean closed;

    /**
     * 构造无资源预算门；不会启动线程。
     * @param delegate 线程安全的异步业务处理器，不可为空
     * @param executor 不内联的受管业务执行器，不转移所有权
     * @param capacity 正在途上限，包含待提交、执行和异步等待
     * @throws IllegalArgumentException 非正容量
     */
    public BoundedFrameHandler(final ServerFrameHandler delegate, final Executor executor, final int capacity) {
        this.delegate = Objects.requireNonNull(delegate, "delegate");
        this.executor = Objects.requireNonNull(executor, "executor");
        if (capacity < 1) throw new IllegalArgumentException("positive capacity required");
        this.capacity = capacity;
    }

    /**
     * 原子准入后提交业务执行域，线程安全，无内部队列或重试。
     * @param connection 连接，不可为空；不转移所有权
     * @param frame 不可变请求，不可为空
     * @return 独立完成信号及有序不可变响应列表；取消信号不取消业务
     * @throws ZeroException 已关闭/超预算；提交失败释放名额后传播，委托失败通过结果传播
     */
    @Override public CompletionStage<List<ProtocolFrame>> handle(final IConnection connection, final ProtocolFrame frame) {
        return submitFrame(connection, frame, null);
    }

    /**
     * 准入前及执行器真正开始前复查同一请求期限，不把排队耗时重新分配给业务。
     * @param connection 连接，不可为空。
     * @param frame 不可变请求，不可为空。
     * @param deadline 原始准入期限，不可为空。
     * @return 实际委托完成后的独立观察信号；过期/取消不提前归还已开始业务的许可。
     * @throws ZeroException 已关闭、过载或准入前已过期；排队过期通过结果报告。
     */
    @Override public CompletionStage<List<ProtocolFrame>> handle(
            final IConnection connection, final ProtocolFrame frame, final RequestDeadline deadline) {
        return submitFrame(connection, frame, Objects.requireNonNull(deadline, "deadline"));
    }

    /**
     * 让非帧入口借用同一业务预算。线程安全，取消返回的观察阶段不取消实际业务。
     * @param deadline 请求原期限，不能为空
     * @param work 在受管执行器调用的实际异步业务，不能为空
     * @param <T> 实际业务结果类型
     * @return 独立完成信号，不转移业务资源或线程所有权
     * @throws ZeroException 已关闭、过载或请求已过期
     */
    public <T> CompletionStage<T> submit(final RequestDeadline deadline, final Supplier<CompletionStage<T>> work) {
        return submitTask(Objects.requireNonNull(deadline, "deadline"), Objects.requireNonNull(work, "work"),
                Function.identity());
    }

    /** deadline为空仅用于既有两参入口；该入口没有可证明的传输准入时间。 */
    private CompletionStage<List<ProtocolFrame>> submitFrame(
            final IConnection connection, final ProtocolFrame frame, final RequestDeadline deadline) {
        Objects.requireNonNull(connection, "connection");
        Objects.requireNonNull(frame, "frame");
        return submitTask(deadline,
                () -> deadline == null ? delegate.handle(connection, frame) : delegate.handle(connection, frame, deadline),
                List::copyOf);
    }

    private <T> CompletionStage<T> submitTask(final RequestDeadline deadline, final Supplier<CompletionStage<T>> work,
            final Function<T, T> snapshot) {
        if (deadline != null) deadline.requireRemaining();
        synchronized (this) {
            if (closed) throw ZeroException.of(NetErrorCode.HANDLER_CLOSED);
            if (inFlight >= capacity) throw ZeroException.of(NetErrorCode.INBOUND_OVERFLOW);
            inFlight++;
        }
        var result = new CompletableFuture<T>();
        var finished = new AtomicBoolean();
        SecurityContext identity = SecurityContextBridge.current().orElse(null);
        try { executor.execute(() -> invoke(deadline, identity, work, snapshot, result, finished)); }
        catch (RuntimeException | Error failure) { release(finished); throw failure; }
        // result仅供调用者观察；准入释放由委托完成驱动，取消它不会影响实际业务。
        return result;
    }

    /** @return 当前异步在途数量；线程安全、无状态变更。 */
    public synchronized int inFlight() { return inFlight; }

    /**
     * @return 关闭且全部业务实际完成后的独立信号；线程安全，取消不影响内部排空
     */
    public CompletionStage<Void> drained() { return drained.copy(); }

    /** 停止准入；不取消已准入业务、不等待、不关闭连接/执行器，线程安全且幂等。 */
    @Override public void close() {
        boolean done;
        synchronized (this) { closed = true; done = inFlight == 0; }
        if (done) drained.complete(null);
    }

    private <T> void invoke(final RequestDeadline deadline, final SecurityContext identity, final Supplier<CompletionStage<T>> work,
            final Function<T, T> snapshot, final CompletableFuture<T> result, final AtomicBoolean finished) {
        try {
            if (deadline != null) deadline.requireRemaining();
            if (identity != null && identity.expired(java.time.Instant.now())) throw ZeroException.of(NetErrorCode.UNAUTHENTICATED);
            var stage = identity == null ? SecurityContextBridge.without(work) : SecurityContextBridge.with(identity, work);
            Objects.requireNonNull(stage, "handlerStage").whenComplete((responses, failure) -> {
                release(finished);
                if (failure != null) result.completeExceptionally(failure);
                else {
                    try { result.complete(snapshot.apply(responses)); }
                    catch (RuntimeException | Error invalid) {
                        result.completeExceptionally(ZeroException.of(NetErrorCode.HANDLER_FAILED, "invalid handler response", invalid));
                    }
                }
            });
        } catch (RuntimeException | Error failure) {
            release(finished);
            result.completeExceptionally(failure);
        }
    }

    private void release(final AtomicBoolean finished) {
        if (!finished.compareAndSet(false, true)) return;
        boolean done;
        synchronized (this) { inFlight--; done = closed && inFlight == 0; }
        if (done) drained.complete(null);
    }
}
