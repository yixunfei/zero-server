package group.zn.zero.net.netty;

import group.zn.zero.net.ServerOptions;
import io.netty.channel.Channel;
import io.netty.channel.ChannelFuture;
import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicBoolean;

/** 每次 server.start 独占的 accepted 生命周期；借用 IO 绝不由 server 关闭。 @author zn */
final class NettyServerResources implements AutoCloseable {
    /** 自有或借用的 IO。 */
    private final NettyIoResources io;
    /** 本 epoch 是否拥有 IO。 */
    private final boolean owned;
    /** 一次 close 的总等待期限。 */
    private final long closeMillis;
    /** 可选流连接预算；在创建 IO 前附加。 */
    private final NettyConnectionAdmission.Listener admission;
    /** 所有权和真实归零判定使用同一短锁，不在锁中执行 close/业务。 */
    private final Object lock = new Object();
    /** 包含未注册、拒绝和正在关闭的 accepted 记录。 */
    private final Set<NettyAcceptedChannel> children = new LinkedHashSet<>();
    /** listener 在 handlerAdded/bind 时登记，失败也不会丢 owner。 */
    private Channel listener;
    /** 已封闭接入，不表示 listener 已真实停止。 */
    private final AtomicBoolean acceptSealed = new AtomicBoolean();
    /** 已封闭应用帧，初始化中的 child 在发布处理器时也执行同一决定。 */
    private volatile boolean requestsSealed;
    /** 已请求关闭全部 children。 */
    private final AtomicBoolean closed = new AtomicBoolean();
    /** listener close 请求恰好一次。 */
    private final AtomicBoolean listenerCloseRequested = new AtomicBoolean();
    /** closeFuture/close promise 的重复观察最多安排一个 parent 屏障。 */
    private final AtomicBoolean quiescenceRequested = new AtomicBoolean();
    /** parent 已越过当前 accept 事件批次的屏障。 */
    private boolean parentQuiesced;
    /** 只有 stream parent gate 才可能在 listener close 栈之后交付 accepted child。 */
    private boolean parentGateInstalled;
    /** 尚待 listener close 请求的结果。 */
    private boolean listenerClosePending;
    /** listener 附加名额已归还。 */
    private boolean detached;
    /** 终止归零结果只由一个线程发布，包含自有 IO 关闭发起错误。 */
    private boolean drainClaimed;
    /** 最初关闭错误与后续 suppressed 错误，不能伪装成功。 */
    private Throwable failure;
    /** parent 实际停止且越过屏障。 */
    private final CompletableFuture<Void> acceptStopped = new CompletableFuture<>();
    /** parent 静止且所有 accepted 记录真实归零。 */
    private final CompletableFuture<Void> drained = new CompletableFuture<>();
    /** 实际终止，包含自有 IO，外部只能取消副本。 */
    private final CompletableFuture<Void> termination;

    NettyServerResources(final ServerOptions options, final NettyIoResources borrowed) {
        this(options, borrowed, NettyIoResources.DEFAULT_CLOSE_MILLIS);
    }

    NettyServerResources(final ServerOptions options, final NettyIoResources borrowed, final long closeMillis) {
        this(options, borrowed, closeMillis, null);
    }

    NettyServerResources(final ServerOptions options, final NettyIoResources borrowed, final long closeMillis,
            final NettyConnectionAdmission budget) {
        NettyIoResources.validateCloseMillis(closeMillis);
        this.closeMillis = closeMillis;
        owned = borrowed == null;
        admission = budget == null ? null : budget.attach();
        NettyIoResources allocated = null;
        try {
            allocated = owned ? NettyIoResources.open(options, closeMillis) : borrowed;
            allocated.validate(options);
        } catch (RuntimeException | Error cause) {
            if (admission != null) admission.detach();
            if (owned && allocated != null) {
                try { allocated.close(); }
                catch (RuntimeException | Error cleanup) { suppress(cause, cleanup); }
            }
            throw cause;
        }
        io = allocated;
        termination = owned ? allTerminated(acceptStopped, drained, io.termination().toCompletableFuture())
                : allTerminated(acceptStopped, drained);
        // 注册失败时 worker 可能拒绝 future 通知；真 IO 结束后做一次有限核对，不轮询。
        io.termination().whenComplete((ignored, cause) -> snapshot().forEach(NettyAcceptedChannel::settle));
    }

    NettyIoResources io() { return io; }
    CompletableFuture<Void> termination() { return termination.copy(); }
    boolean acceptSealed() { return acceptSealed.get(); }
    boolean requestsSealed() { return requestsSealed; }
    boolean closingChildren() { return closed.get(); }
    NettyAcceptGate acceptGate() {
        return acceptGate(null);
    }
    NettyAcceptGate acceptGate(final NettyInitializationOptions initialization) {
        if (admission == null) throw new IllegalStateException("stream admission budget required");
        synchronized (lock) { parentGateInstalled = true; }
        return new NettyAcceptGate(this, admission, initialization);
    }

    /** 先登记尚未注册的 child，不安装 closeFuture listener。 */
    NettyAcceptedChannel accepted(final Channel channel, final NettyConnectionAdmission.Listener reservation,
            final Runnable released) {
        var record = new NettyAcceptedChannel(this, channel, reservation, released);
        synchronized (lock) {
            if (parentQuiesced) throw new IllegalStateException("accepted channel arrived after parent quiescence");
            children.add(record);
        }
        return record;
    }

    /** 已注册 channel 的受控测试/内部入口；也使用真实归零，不用 group 快照。 */
    void track(final Channel channel) {
        var record = accepted(channel, null, () -> { });
        record.tracked();
        if (closed.get()) record.requestClose();
    }

    void ended(final NettyAcceptedChannel record) {
        synchronized (lock) { children.remove(record); }
        signal();
    }

    void failed(final Throwable cause) {
        if (cause == null) return;
        synchronized (lock) { failure = combine(failure, cause); }
    }

    /** handlerAdded 早于 accept；bind 保存同一个 listener，含失败前取得的 channel。 */
    void listener(final Channel channel) {
        synchronized (lock) {
            if (listener != null && listener != channel) throw new IllegalStateException("listener already assigned");
            listener = channel;
        }
        if (acceptSealed.get()) closeListener(channel);
    }

    Channel bind(final ChannelFuture future) throws InterruptedException {
        listener(future.channel());
        if (Thread.currentThread().isInterrupted()) throw new InterruptedException("server bind interrupted");
        future.sync();
        return future.channel();
    }

    /** 非阻塞封接入；不关闭已接受 child、不关闭 IO。 */
    CompletableFuture<Void> stopAccepting() {
        acceptSealed.set(true);
        if (admission != null) admission.stop();
        Channel current;
        synchronized (lock) { current = listener; }
        if (current == null) quiesced();
        else closeListener(current);
        return acceptStopped.copy();
    }

    CompletableFuture<Void> drainRequests() {
        requestsSealed = true;
        var stopped = stopAccepting();
        var stages = new ArrayList<CompletableFuture<?>>();
        stages.add(stopped);
        for (var child : snapshot()) stages.add(child.drainRequests());
        return allTerminated(stages.toArray(CompletableFuture<?>[]::new));
    }

    private void closeListener(final Channel channel) {
        if (!listenerCloseRequested.compareAndSet(false, true)) return;
        synchronized (lock) { listenerClosePending = true; }
        if (!NettyAcceptedChannel.hasEventLoop(channel)) {
            if (!channel.isOpen()) NettyAcceptedChannel.finishUnregisteredClose(channel, this);
            else failed(new IllegalStateException("listener has no registered event loop"));
            synchronized (lock) { listenerClosePending = false; }
            observeListener(channel);
            return;
        }
        // close 请求的回调可能同步完成并触发自有 IO 退出。必须先观察实际关闭，
        // 否则再向已退出的事件循环登记 closeFuture 回调会被拒绝。
        try {
            channel.closeFuture().addListener(ignored -> observeListener(channel));
        } catch (RuntimeException | Error cause) {
            failed(cause);
        }
        try {
            channel.close().addListener(done -> {
                if (!done.isSuccess()) failed(done.cause());
                synchronized (lock) { listenerClosePending = false; }
                observeListener(channel);
                signal();
            });
        } catch (RuntimeException | Error cause) {
            failed(cause);
            synchronized (lock) { listenerClosePending = false; }
            signal();
        }
        observeListener(channel);
    }

    private void observeListener(final Channel channel) {
        if (!channel.closeFuture().isDone() || channel.isOpen() || !quiescenceRequested.compareAndSet(false, true)) return;
        boolean gate;
        synchronized (lock) { gate = parentGateInstalled; }
        if (!gate) { quiesced(); return; }
        if (!NettyAcceptedChannel.hasEventLoop(channel)) { quiesced(); return; }
        try {
            // closeFuture 可在当前 read 栈中完成；下一任务才能证明无迟到的同步 accept。
            channel.eventLoop().execute(this::quiesced);
        } catch (RuntimeException | Error cause) {
            failed(cause);
            io.termination().whenComplete((ignored, error) -> quiesced());
        }
    }

    private void quiesced() {
        synchronized (lock) { parentQuiesced = true; }
        signal();
    }

    /** 真实 parent 静止和集合归零在同一锁内判定，不受某次 close 快照限制。 */
    private void signal() {
        boolean parentReady;
        boolean drainedReady;
        boolean detach;
        Throwable result;
        synchronized (lock) {
            parentReady = parentQuiesced && !listenerClosePending;
            drainedReady = parentReady && closed.get() && children.isEmpty() && !drainClaimed;
            if (drainedReady) drainClaimed = true;
            detach = parentReady && children.isEmpty() && !detached;
            if (detach) detached = true;
            result = failure;
        }
        if (detach && admission != null) admission.detach();
        if (parentReady) complete(acceptStopped, result);
        if (drainedReady) {
            if (owned) {
                try { io.initiateClose(); }
                catch (RuntimeException | Error cause) { failed(cause); result = combine(result, cause); }
            }
            complete(drained, result);
        }
    }

    /** 单一绝对期限；listener 挂起也立即请求所有 child 关闭。 */
    @Override public void close() {
        long deadline = NettyIoResources.closeDeadline(closeMillis);
        closed.set(true);
        stopAccepting();
        snapshot().forEach(NettyAcceptedChannel::requestClose);
        signal();
        if (!io.inEventLoop()) {
            try { NettyIoResources.awaitUntil(termination, deadline); }
            catch (RuntimeException | Error cause) {
                if (owned) {
                    try { io.initiateClose(); }
                    catch (RuntimeException | Error cleanup) { suppress(cause, cleanup); }
                }
                synchronized (lock) { suppress(cause, failure); }
                throw cause;
            }
        }
    }

    private java.util.List<NettyAcceptedChannel> snapshot() {
        synchronized (lock) { return new ArrayList<>(children); }
    }
    private static void complete(final CompletableFuture<Void> future, final Throwable cause) {
        if (cause == null) future.complete(null); else future.completeExceptionally(cause);
    }
    private static Throwable combine(final Throwable first, final Throwable next) {
        if (first == null) return next;
        suppress(first, next);
        return first;
    }
    /** 等所有资源真结束，并保留不同阶段错误。 */
    private static CompletableFuture<Void> allTerminated(final CompletableFuture<?>... stages) {
        var result = new CompletableFuture<Void>();
        CompletableFuture.allOf(stages).whenComplete((ignored, error) -> {
            Throwable aggregate = null;
            for (var stage : stages) {
                try { stage.join(); }
                catch (java.util.concurrent.CompletionException cause) { aggregate = combine(aggregate, cause.getCause()); }
            }
            complete(result, aggregate);
        });
        return result;
    }
    private static void suppress(final Throwable first, final Throwable next) {
        if (next != null && first != next) first.addSuppressed(next);
    }
}
