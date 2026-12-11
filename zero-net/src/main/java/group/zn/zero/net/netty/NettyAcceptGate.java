package group.zn.zero.net.netty;

import io.netty.channel.Channel;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelInboundHandlerAdapter;
import io.netty.channel.socket.SocketChannel;
import java.util.concurrent.atomic.AtomicBoolean;

/** 父级单次 accept 闸门；同一 listener 的拒绝关闭未完成时不会再次 read。 @author zn */
final class NettyAcceptGate extends ChannelInboundHandlerAdapter {
    /** 所属 epoch。 */
    private final NettyServerResources owner;
    /** 一次 listener 附加。 */
    private final NettyConnectionAdmission.Listener admission;
    /** 可选 TCP/WS 初始化期限；不让无关协议取得 timer。 */
    private final NettyInitializationOptions initialization;
    /** 跨 worker 回调最多排一个恢复任务。 */
    private final AtomicBoolean resumeQueued = new AtomicBoolean();
    /** parent eventLoop 专属状态。 */
    private ChannelHandlerContext context;
    /** 已发出一个 read。 */
    private boolean armed;
    /** 当前 read 已完整交付。 */
    private boolean readComplete = true;
    /** 拒绝记录尚未真实关闭。 */
    private boolean rejecting;

    NettyAcceptGate(final NettyServerResources owner, final NettyConnectionAdmission.Listener admission) {
        this(owner, admission, null);
    }

    NettyAcceptGate(final NettyServerResources owner, final NettyConnectionAdmission.Listener admission,
            final NettyInitializationOptions initialization) {
        this.owner = owner;
        this.admission = admission;
        this.initialization = initialization;
    }

    @Override public void handlerAdded(final ChannelHandlerContext ctx) {
        context = ctx;
        owner.listener(ctx.channel());
    }

    @Override public void channelActive(final ChannelHandlerContext ctx) {
        context = ctx;
        ctx.fireChannelActive();
        arm();
    }

    @Override public void channelRead(final ChannelHandlerContext ctx, final Object message) {
        if (!(message instanceof SocketChannel child) || !armed || rejecting) {
            owner.failed(new IllegalStateException("invalid parent accept sequence"));
            owner.stopAccepting();
            if (message instanceof Channel channel) channel.unsafe().closeForcibly();
            return;
        }
        armed = false;
        readComplete = false;
        admission.received();
        var record = owner.accepted(child, admission, this::released);
        boolean accepted = admission.admit();
        record.admitted(accepted);
        record.startInitialization(initialization, ctx.executor());
        rejecting = !accepted;
        try { ctx.fireChannelRead(child); }
        finally { record.finishHandoff(); }
    }

    @Override public void channelReadComplete(final ChannelHandlerContext ctx) {
        readComplete = true;
        ctx.fireChannelReadComplete();
        arm();
    }

    @Override public void exceptionCaught(final ChannelHandlerContext ctx, final Throwable failure) {
        owner.failed(failure);
        owner.stopAccepting();
    }

    private void arm() {
        if (context != null && context.channel().isActive() && !owner.acceptSealed()
                && !admission.stopped() && !armed && !rejecting && readComplete) {
            armed = true;
            context.read();
        }
    }

    /** 归还拒绝槽只能恢复所属 listener；不建立全局等待/唤醒队列。 */
    private void released() {
        ChannelHandlerContext ctx = context;
        if (ctx == null || owner.acceptSealed() || !resumeQueued.compareAndSet(false, true)) return;
        try {
            ctx.executor().execute(() -> {
                resumeQueued.set(false);
                rejecting = false;
                arm();
            });
        } catch (RuntimeException | Error failure) {
            resumeQueued.set(false);
            if (!owner.acceptSealed()) {
                owner.failed(failure);
                owner.stopAccepting();
            }
        }
    }
}
