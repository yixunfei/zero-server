package group.zn.zero.net.netty;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.error.NetErrorCode;
import io.netty.channel.Channel;
import io.netty.channel.ChannelHandlerContext;
import io.netty.util.AttributeKey;
import io.netty.util.concurrent.ScheduledFuture;
import java.util.concurrent.TimeUnit;
import java.util.function.LongSupplier;

/** 单连接绝对读期限；短锁协调外部 close，buffer 仍归 decoder，socket 仍归 accepted owner。 @author zn */
final class NettyPartialRead {
    /** 一个连接只有一个应用 decoder owner。 */
    private static final AttributeKey<NettyPartialRead> KEY = AttributeKey.valueOf(NettyPartialRead.class, "read");
    /** 借用的 decoder 上下文；不拥有执行器。 */
    private final ChannelHandlerContext context;
    /** 有界时长，纳秒。 */
    private final long timeout;
    /** 单调时钟；包内可控验收不改变生产计时。 */
    private final LongSupplier clock;
    /** 不含业务数据的阶段。 */
    private final String phase;
    /** 当前未完成帧的绝对时刻。 */
    private long deadline;
    /** 当前是否存在未完成帧。 */
    private boolean pending;
    /** seal 后不再接收/发出数据。 */
    private boolean closed;
    /** 每次边界递增，旧任务不得作用于新消息。 */
    private long generation;
    /** 完整快路径不注册；最多一个活动任务。 */
    private ScheduledFuture<?> timer;

    NettyPartialRead(final ChannelHandlerContext context, final NettyPartialReadOptions options, final String phase) {
        this(context, options, phase, System::nanoTime);
    }

    NettyPartialRead(final ChannelHandlerContext context, final NettyPartialReadOptions options,
            final String phase, final LongSupplier clock) {
        this.context = context;
        this.timeout = options.timeout().toNanos();
        this.phase = phase;
        this.clock = clock;
        if (context.channel().attr(KEY).setIfAbsent(this) != null) {
            throw new IllegalStateException("partial read owner already installed");
        }
    }

    /** 同一 channelRead 中后续帧复用该输入观察时刻，不在解码完成时重新起算。 */
    long now() { return clock.getAsLong(); }

    synchronized void begin(final long observedNanos) {
        if (!closed && !pending) { pending = true; deadline = observedNanos + timeout; generation++; }
    }

    /** decode 和 emit 都检查，事件循环繁忙不能使迟到完整帧穿透。 */
    boolean allowed() {
        boolean expired;
        synchronized (this) {
            expired = !closed && pending && clock.getAsLong() - deadline >= 0;
            if (expired) seal();
            else if (!closed) return true;
        }
        if (expired) fail(ZeroException.of(NetErrorCode.PARTIAL_READ_TIMEOUT, phase + " absolute read deadline expired", null));
        return false;
    }

    synchronized void complete() {
        pending = false;
        generation++;
        cancelTimer();
    }

    /** decode 全批完成后才安排，完整帧无 timer 分配；注册失败不建立补偿线程。 */
    void arm() {
        if (!allowed()) return;
        Throwable failure = null;
        synchronized (this) {
            if (!closed && pending && timer == null) {
                long expected = generation;
                try {
                    timer = context.executor().schedule(() -> elapsed(expected),
                            Math.max(0, deadline - clock.getAsLong()), TimeUnit.NANOSECONDS);
                } catch (RuntimeException | Error rejected) { seal(); failure = rejected; }
            }
        }
        if (failure != null) fail(ZeroException.of(NetErrorCode.HANDLER_FAILED, phase + " read deadline scheduling failed", failure));
    }

    private void elapsed(final long expected) {
        synchronized (this) {
            if (closed || !pending || generation != expected) return;
            timer = null;
        }
        // 调度器允许提前唤醒；仍以绝对时刻判定，并仅补剩余期限。
        arm();
    }

    private void fail(final Throwable failure) {
        NettyAcceptedChannel.closing(context.channel());
        try { context.fireExceptionCaught(failure); }
        finally {
            context.close().addListener(done -> {
                if (!done.isSuccess()) context.fireExceptionCaught(ZeroException.of(NetErrorCode.CONNECTION_CLOSE_FAILED,
                        phase + " deadline cleanup failed", done.cause()));
            });
        }
    }

    synchronized void seal() { closed = true; pending = false; generation++; cancelTimer(); }
    synchronized boolean timerPending() { return timer != null && !timer.isDone(); }
    synchronized boolean pending() { return pending; }

    static void closing(final Channel channel) {
        NettyPartialRead owner = channel.attr(KEY).get();
        if (owner != null) owner.seal();
    }

    private void cancelTimer() {
        if (timer != null) { timer.cancel(false); timer = null; }
    }
}
