package group.zn.zero.net.netty;

import io.netty.channel.Channel;
import io.netty.util.concurrent.EventExecutor;
import io.netty.util.concurrent.ScheduledFuture;
import java.util.concurrent.TimeUnit;

/** 单个 accepted 的初始化时刻与一次 timer；由连接 owner 释放，不拥有线程。 @author zn */
final class NettyInitialization {
    /** 初始化状态，短锁内更新，不在锁内发起关闭。 */
    private enum State { PENDING, COMPLETE, EXPIRED, CLOSED }
    /** 真实 channel；关闭观察不替代 socket 关闭信号。 */
    private final Channel channel;
    /** parent 接收时起算，不在 worker 恢复时重启。 */
    private final long deadline;
    /** 显式初始化终点。 */
    private final NettyInitializationOptions.Completion completion;
    /** 实际关闭由原 accepted owner 发起，仍等待真实 closeFuture。 */
    private final Runnable close;
    /** 同一短锁保护状态与 timer 注册/取消。 */
    private State state = State.PENDING;
    /** 只在 parent executor 上安排一次，取消时清除引用。 */
    private ScheduledFuture<?> timer;

    NettyInitialization(final Channel channel, final long acceptedNanos,
            final NettyInitializationOptions options, final Runnable close) {
        this.channel = channel;
        this.deadline = acceptedNanos + options.timeout().toNanos();
        this.completion = options.completion();
        this.close = close;
    }

    /** parent 在交给标准 Acceptor 之前注册，尚无 child eventLoop 也能计时。 */
    synchronized void arm(final EventExecutor executor) {
        if (state == State.PENDING) {
            timer = executor.schedule(this::allowed, Math.max(0, deadline - System.nanoTime()), TimeUnit.NANOSECONDS);
        }
    }

    /** worker 恢复、协议回调与业务执行前重查同一绝对时刻。 */
    boolean allowed() { return update(false); }

    /** 可信应用确认，不认证、不延长原期限。 */
    boolean complete() { return update(true); }

    /** 传输就绪只完成对应模式；应用模式继续等待可信确认。 */
    boolean transportReady() {
        return completion == NettyInitializationOptions.Completion.TRANSPORT_READY ? complete() : allowed();
    }

    private boolean update(final boolean confirm) {
        boolean expiredNow = false;
        boolean allowed;
        synchronized (this) {
            if (!channel.isOpen()) closed();
            if (state == State.PENDING && System.nanoTime() - deadline >= 0) {
                state = State.EXPIRED;
                expiredNow = true;
                cancelTimer();
            }
            if (state == State.PENDING && confirm) {
                state = State.COMPLETE;
                cancelTimer();
            }
            allowed = state == State.PENDING || state == State.COMPLETE;
        }
        if (expiredNow) close.run();
        return allowed;
    }

    /** 实际关闭/显式关闭请求都取消 timer；到期原因保留给注册收敛判定。 */
    synchronized void closed() {
        if (state != State.EXPIRED) state = State.CLOSED;
        cancelTimer();
    }

    synchronized boolean expired() { return state == State.EXPIRED; }
    /** 包内验收用实际任务状态，不创建额外的统计 owner。 */
    synchronized boolean timerPending() { return timer != null && !timer.isDone(); }

    private void cancelTimer() {
        if (timer != null) { timer.cancel(false); timer = null; }
    }
}
