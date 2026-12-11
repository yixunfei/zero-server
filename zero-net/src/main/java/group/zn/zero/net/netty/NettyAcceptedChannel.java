package group.zn.zero.net.netty;

import io.netty.channel.Channel;
import io.netty.channel.DefaultChannelPromise;
import io.netty.util.AttributeKey;
import io.netty.util.concurrent.ImmediateEventExecutor;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicBoolean;

/** 一次 accept 的资源记录；先登记所有权，注册交接后才安装关闭观察。 @author zn */
final class NettyAcceptedChannel {
    /** 只由框架写入的准入决定。 */
    private static final AttributeKey<NettyAcceptedChannel> KEY = AttributeKey.valueOf(NettyAcceptedChannel.class, "accepted");
    /** 真正拥有该 socket 的一次 server epoch。 */
    private final NettyServerResources owner;
    /** 原生 channel。 */
    private final Channel channel;
    /** 可选共享 listener 预算。 */
    private final NettyConnectionAdmission.Listener admission;
    /** 拒绝临时槽归还后通知所属 gate。 */
    private final Runnable released;
    /** 真实结束恰好结算一次。 */
    private final AtomicBoolean completed = new AtomicBoolean();
    /** 关闭观察只安装一次。 */
    private final AtomicBoolean observing = new AtomicBoolean();
    /** 只发送一次受管 close 请求。 */
    private final AtomicBoolean closing = new AtomicBoolean();
    /** 畸形关闭信号只报告一次，避免重复观察放大诊断。 */
    private final AtomicBoolean invalidCloseReported = new AtomicBoolean();
    /** 准入决定在 forward 前写入。 */
    private boolean admitted;
    /** child initializer 已运行。 */
    private volatile boolean initialized;
    /** parent 同步 handoff 已结束。 */
    private volatile boolean handedOff;
    /** 尚待 close 请求的结果；必须先记录错误再结算 closeFuture。 */
    private volatile boolean closePending;
    /** 接受时刻，包含尚未开始 child 注册的等待。 */
    private final long acceptedNanos = System.nanoTime();
    /** 仅 TCP/WS 已准入连接装配；HTTP/UDP 原路径不强制应用认证。 */
    private volatile NettyInitialization initialization;
    /** 应用入口登记停止准入并观察已派发响应的入口。 */
    private volatile java.util.function.Supplier<CompletableFuture<Void>> requests;

    NettyAcceptedChannel(final NettyServerResources owner, final Channel channel,
            final NettyConnectionAdmission.Listener admission, final Runnable released) {
        this.owner = owner;
        this.channel = channel;
        this.admission = admission;
        this.released = released;
        channel.attr(KEY).set(this);
    }

    /** 准入决定只在 child 交接之前调用。 */
    void admitted(final boolean value) { admitted = value; }

    /** 在 parent 中注册一次有界 timer；调度失败仍保留 socket 所有权并关闭接入。 */
    void startInitialization(final NettyInitializationOptions options, final io.netty.util.concurrent.EventExecutor executor) {
        if (!admitted || options == null) return;
        initialization = new NettyInitialization(channel, acceptedNanos, options, this::requestClose);
        try { initialization.arm(executor); }
        catch (RuntimeException | Error failure) {
            initialization.closed();
            owner.failed(failure);
            owner.stopAccepting();
        }
    }

    static boolean initializationAllowed(final Channel channel) {
        NettyAcceptedChannel record = channel.attr(KEY).get();
        return record == null ? true : record.initialization == null
                ? channel.isOpen() : record.initialization.allowed();
    }

    static boolean transportReady(final Channel channel) {
        NettyAcceptedChannel record = channel.attr(KEY).get();
        return record == null || record.initialization == null || record.initialization.transportReady();
    }

    static boolean completeInitialization(final Channel channel) {
        NettyAcceptedChannel record = channel.attr(KEY).get();
        return record != null && record.initialization != null && record.initialization.complete();
    }

    static void registerRequests(final Channel channel, final NettyInboundRequests requests) {
        registerRequests(channel, requests::drain);
    }

    static void registerRequests(final Channel channel,
            final java.util.function.Supplier<CompletableFuture<Void>> drain) {
        NettyAcceptedChannel record = channel.attr(KEY).get();
        if (record == null) return;
        record.requests = drain;
        // 先登记再读开关，覆盖 parent 快照之后才完成初始化的 child。
        if (record.owner.requestsSealed()) drain.get();
    }

    CompletableFuture<Void> drainRequests() {
        var current = requests;
        return current == null ? CompletableFuture.completedFuture(null) : current.get();
    }

    /** 外部关闭调用先停止初始化，不改变真实归零的判据。 */
    static void closing(final Channel channel) {
        NettyPartialRead.closing(channel);
        NettyAcceptedChannel record = channel.attr(KEY).get();
        if (record != null && record.initialization != null) record.initialization.closed();
    }

    /** 实际 timer 的包内生命周期验收入口。 */
    boolean initializationTimerPending() { return initialization != null && initialization.timerPending(); }

    /** child initializer 的第一个动作；未准入不创建 TLS/HTTP/业务资源。 */
    static boolean initialize(final Channel channel) {
        NettyAcceptedChannel record = channel.attr(KEY).get();
        if (record == null) throw new IllegalStateException("accepted channel has no lifecycle owner");
        record.initialized = true;
        record.observe();
        if (!record.admitted || record.owner.acceptSealed() || !initializationAllowed(channel)) {
            record.requestClose();
            return false;
        }
        return true;
    }

    /** 标准 Acceptor 返回后收尾；未注册且已物理关闭的精确分支不提前装监听。 */
    void finishHandoff() {
        if (hasEventLoop(channel)) {
            observe();
        } else if (!channel.isOpen() && !channel.isRegistered()) {
            owner.failed(new IllegalStateException("accepted channel closed before registration"));
            finishUnregisteredClose(channel, owner);
        } else {
            owner.failed(new IllegalStateException("accepted channel registration has no event loop"));
            owner.stopAccepting();
        }
        handedOff = true;
        if (owner.closingChildren()) requestClose();
        settle();
    }

    /** 已注册测试 channel/既有 track 调用也使用相同真实归零逻辑。 */
    void tracked() { admitted = true; initialized = true; handedOff = true; observe(); }

    private void observe() {
        if (observing.compareAndSet(false, true)) channel.closeFuture().addListener(ignored -> settle());
        settle();
    }

    /** 关闭请求不释放预算；尚未赋 loop 时交由 initializer/finishHandoff 收尾。 */
    void requestClose() {
        closing(channel);
        if (!hasEventLoop(channel)) return;
        synchronized (this) {
            if (completed.get() || !closing.compareAndSet(false, true)) return;
            closePending = true;
        }
        try {
            channel.close().addListener(done -> {
                if (!done.isSuccess()) owner.failed(done.cause());
                closePending = false;
                settle();
            });
        } catch (RuntimeException | Error failure) {
            owner.failed(failure);
            closePending = false;
            settle();
        }
    }

    /** 可以由关闭回调、handoff 同步检查、IO 真终止核对调用；不会伪造 future。 */
    void settle() {
        boolean invalid;
        boolean registrationFailed;
        synchronized (this) {
            if (!handedOff || closePending || !channel.closeFuture().isDone()) return;
            invalid = channel.isOpen();
            if (!invalid && !completed.compareAndSet(false, true)) return;
            // 到期只有在本 owner 确实发出 close 后才可解释注册终止；单纯过期不吞注册失败。
            registrationFailed = !initialized && !owner.acceptSealed()
                    && (initialization == null || !initialization.expired() || !closing.get());
        }
        if (invalid) {
            if (invalidCloseReported.compareAndSet(false, true)) {
                owner.failed(new IllegalStateException("channel close signal completed while socket remains open"));
                owner.stopAccepting();
            }
            return;
        }
        if (registrationFailed) {
            // doRegister 可异步失败，不能只在 parent handoff 返回的瞬间检查。
            owner.failed(new IllegalStateException("accepted channel registration failed"));
            owner.stopAccepting();
        }
        closing(channel);
        if (admission != null) admission.released(admitted);
        owner.ended(this);
        if (!admitted) released.run();
    }

    /** 仅用于从未赋 loop、未装 closeFuture 监听、已真实关闭的 channel。 */
    static void finishUnregisteredClose(final Channel channel, final NettyServerResources owner) {
        if (channel.closeFuture().isDone()) return;
        var promise = new DefaultChannelPromise(channel, ImmediateEventExecutor.INSTANCE);
        try {
            channel.unsafe().close(promise);
            if (!promise.isSuccess()) owner.failed(promise.cause() == null
                    ? new IllegalStateException("unregistered close did not finish") : promise.cause());
        } catch (RuntimeException | Error failure) { owner.failed(failure); }
    }

    /** 获取是否已赋 loop；!isRegistered 不等于尚未调用 register。 */
    static boolean hasEventLoop(final Channel channel) {
        try { channel.eventLoop(); return true; }
        catch (IllegalStateException absent) { return false; }
    }
}
