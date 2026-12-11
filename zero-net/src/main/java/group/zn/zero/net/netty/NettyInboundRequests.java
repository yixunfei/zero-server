package group.zn.zero.net.netty;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.RequestDeadline;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.protocol.ProtocolFrame;
import io.netty.channel.ChannelHandlerContext;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.TimeUnit;
import java.util.function.Consumer;

/** 每连接有界请求责任；计时/关闭不代替实际执行和写完成，线程安全。 @author zn */
final class NettyInboundRequests {
    /** 不可变服务预算。 */
    private final ServerOptions options;
    /** 尚未结束的请求；大小受frames和bytes双重限制。 */
    private final Set<Request> pending = new HashSet<>();
    /** 实际持有的帧估算字节。 */
    private long bytes;
    /** 关闭永久停止准入，只取消计时，不冒充业务已结束。 */
    private boolean closed;
    /** 开始排空后拒绝新帧，保留已接纳帧的原计时和响应写。 */
    private volatile CompletableFuture<Void> draining;

    NettyInboundRequests(final ServerOptions options) { this.options = options; }

    /** 先取得额度再注册计时；排空时忽略新帧，失败时归还额度。 */
    Request admit(final ChannelHandlerContext context, final ProtocolFrame frame,
            final RequestDeadline deadline, final Consumer<Throwable> onFailure) {
        long required = 128L + frame.payloadLength() + frame.extensionLength();
        Request request;
        synchronized (this) {
            if (draining != null) return null;
            deadline.requireRemaining();
            if (closed) throw ZeroException.of(NetErrorCode.HANDLER_CLOSED);
            if (pending.size() >= options.tuning().maxInboundFrames()
                    || required > options.tuning().maxInboundBytes() - bytes) {
                throw ZeroException.of(NetErrorCode.INBOUND_OVERFLOW);
            }
            request = new Request(context, deadline, required, onFailure);
            pending.add(request);
            bytes += required;
        }
        try { request.arm(); }
        catch (RuntimeException | Error failure) { request.complete(); throw failure; }
        return request;
    }

    boolean draining() { return draining != null; }

    CompletableFuture<Void> drain() {
        CompletableFuture<Void> current;
        boolean empty;
        synchronized (this) {
            if (draining == null) draining = new CompletableFuture<>();
            current = draining;
            empty = pending.isEmpty();
        }
        if (empty) current.complete(null);
        return current.copy();
    }

    /** 仅停止计时和新准入；实际请求结束仍由对应完成回调归还。 */
    void close() {
        List<Request> snapshot;
        synchronized (this) { closed = true; snapshot = List.copyOf(pending); }
        snapshot.forEach(Request::stopTimer);
    }

    /** @return 实际未完成帧数量快照，用于边界验证。 */
    synchronized int pendingCount() { return pending.size(); }

    /** @return 实际未完成帧估算字节；包含扩展字段。 */
    synchronized long pendingBytes() { return bytes; }

    private void release(final Request request) {
        CompletableFuture<Void> done;
        synchronized (this) {
            if (pending.remove(request)) bytes -= request.bytes;
            done = pending.isEmpty() ? draining : null;
        }
        if (done != null) done.complete(null);
    }

    /** 一个请求的期限与实际持有责任，不包含业务载荷副本。 @author zn */
    final class Request {
        /** 借用所属传输上下文。 */
        private final ChannelHandlerContext context;
        /** 完整帧时固定的单调期限。 */
        private final RequestDeadline deadline;
        /** 本次取得的精确额度。 */
        private final long bytes;
        /** 只报告可信阶段，不输出帧或身份。 */
        private final Consumer<Throwable> onFailure;
        /** 可观测执行阶段；在锁内访问。 */
        private String phase = "queued";
        /** 实际完成，与停止观察不同。 */
        private boolean complete;
        /** 每请求最多报告一次期限耗尽。 */
        private boolean expired;
        /** 传输关闭后不再观察；不代表业务完成。 */
        private boolean stopped;
        /** 观察流程结束后仍须等待的真实异步安全阶段数量。 */
        private int actualStages;
        /** 至多一个既有EventLoop定时任务。 */
        private ScheduledFuture<?> timer;

        private Request(final ChannelHandlerContext context, final RequestDeadline deadline,
                final long bytes, final Consumer<Throwable> onFailure) {
            this.context = context; this.deadline = deadline; this.bytes = bytes; this.onFailure = onFailure;
        }

        RequestDeadline deadline() { return deadline; }

        /** 新阶段不重置deadline；已关闭则不再开始业务或写入。 */
        synchronized void enter(final String nextPhase) {
            deadline.requireRemaining();
            if (stopped || complete) throw ZeroException.of(NetErrorCode.SEND_FAILED);
            phase = nextPhase;
        }

        /** 仅由实际处理/响应写结束调用，幂等；调用方取消不能触发此方法。 */
        boolean complete() {
            boolean release;
            synchronized (this) {
                if (complete) return false;
                complete = true;
                if (timer != null) timer.cancel(false);
                release = actualStages == 0;
            }
            if (release) release(this);
            return true;
        }

        /**
         * 借用实际异步阶段，不取消它；观察超时/连接关闭后仍持有额度至真实结束。
         * 仅在取得stage后、向后移交请求之前注册；每次注册对应一次完成回调。
         */
        void trackActual(final java.util.concurrent.CompletionStage<?> stage) {
            java.util.Objects.requireNonNull(stage, "actualStage");
            synchronized (this) {
                if (complete) throw new IllegalStateException("request flow already finished");
                actualStages++;
            }
            stage.whenComplete((ignored, failure) -> {
                boolean release;
                synchronized (this) { actualStages--; release = complete && actualStages == 0; }
                if (release) release(this);
            });
        }

        private synchronized void arm() {
            if (complete || stopped) return;
            timer = context.executor().schedule(this::expire, deadline.remainingNanos(), TimeUnit.NANOSECONDS);
        }

        private void expire() {
            String stage;
            synchronized (this) {
                if (complete || stopped || expired) return;
                if (!deadline.expired()) { arm(); return; }
                expired = true;
                stage = phase;
            }
            onFailure.accept(ZeroException.of(NetErrorCode.REQUEST_TIMEOUT,
                    "request deadline exceeded at " + stage + "; execution outcome may be unknown", null));
        }

        private synchronized void stopTimer() {
            stopped = true;
            if (timer != null) timer.cancel(false);
        }
    }
}
