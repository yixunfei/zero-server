package group.zn.zero.net.netty;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ProtocolFrameCodec;
import io.netty.channel.Channel;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import io.netty.channel.ChannelFuture;
import io.netty.channel.ChannelFutureListener;
import io.netty.buffer.Unpooled;
import io.netty.handler.codec.http.websocketx.BinaryWebSocketFrame;
import io.netty.handler.codec.http.websocketx.WebSocketServerProtocolHandler;

/**
 * 同连接有界出站与批次刷新。准入在 EventLoop 入队之前完成，写完成/失败后释放。
 * 不取消已准入可靠消息，不创建执行器。线程安全。
 * @author zn
 */
final class NettyOutbound {
    /** 目标连接。 */
    private final Channel channel;
    /** 编码上界来源。 */
    private final ProtocolFrameCodec codec;
    /** 单帧编码上界，不包含传输长度前缀。 */
    private final int maxEncodedLength;
    /** TCP 长度前缀；WebSocket 的 message 边界不需要前缀。 */
    private final int prefixBytes;
    /** 唯一传输变化点；在预算准入和 EventLoop 投递后才编码/写出。 */
    private final FrameWriter writer;
    /** 单连接精确预算。 */
    private final OutboundBudget local;
    /** 服务共享精确预算。 */
    private final OutboundBudget global;
    /** 准入到全部write/flush结束的绝对期限长度。 */
    private final long writeTimeoutNanos;
    NettyOutbound(final Channel channel, final ProtocolFrameCodec codec, final ServerOptions options,
            final OutboundBudget global) {
        this(channel, codec, options.maxFrameLength() - 4, 4,
                options.tuning().maxPendingBytesPerConnection(), global, channel::write, java.time.Duration.ofSeconds(10));
    }

    /** 服务显式共享出站额度；provider在取得IO前已核对配置一致。 */
    NettyOutbound(final Channel channel, final ProtocolFrameCodec codec, final ServerOptions options,
            final NettyOutboundPolicy policy) {
        this(channel, codec, options.maxFrameLength() - 4, 4,
                options.tuning().maxPendingBytesPerConnection(), policy.budget(), channel::write, policy.writeTimeout());
    }

    private NettyOutbound(final Channel channel, final ProtocolFrameCodec codec, final int maxEncodedLength,
            final int prefixBytes, final long maxPendingBytes, final OutboundBudget global, final FrameWriter writer,
            final java.time.Duration timeout) {
        NettyOutboundPolicy.validateTimeout(timeout);
        this.channel = channel;
        this.codec = codec;
        this.maxEncodedLength = maxEncodedLength;
        this.prefixBytes = prefixBytes;
        this.writer = writer;
        this.local = new OutboundBudget(maxPendingBytes);
        this.global = global;
        this.writeTimeoutNanos = timeout.toNanos();
    }

    /** WebSocket 与 TCP 共享准入、取消所有权和全部写/flush 屏障，仅封装格式不同。 */
    static NettyOutbound websocket(final Channel channel, final ProtocolFrameCodec codec, final int maxFrameLength,
            final long maxPendingBytes, final OutboundBudget global) {
        return new NettyOutbound(channel, codec, maxFrameLength, 0, maxPendingBytes, global,
                frame -> writeWebSocket(channel, codec, frame, maxFrameLength), java.time.Duration.ofSeconds(10));
    }

    /** 与TCP相同的明确服务期限/共享额度，帧封装仍复用原写入器。 */
    static NettyOutbound websocket(final Channel channel, final ProtocolFrameCodec codec, final int maxFrameLength,
            final long maxPendingBytes, final NettyOutboundPolicy policy) {
        return new NettyOutbound(channel, codec, maxFrameLength, 0, maxPendingBytes, policy.budget(),
                frame -> writeWebSocket(channel, codec, frame, maxFrameLength), policy.writeTimeout());
    }

    private static ChannelFuture writeWebSocket(final Channel channel, final ProtocolFrameCodec codec,
            final ProtocolFrame frame, final int maximum) {
        int bound = codec.encodedLength(frame);
        byte[] bytes = codec.encode(frame);
        if (bytes.length > maximum || (bound >= 0 && bytes.length > bound)) {
            throw new IllegalArgumentException("WebSocket codec exceeded its admitted encoding bound");
        }
        BinaryWebSocketFrame message = new BinaryWebSocketFrame(Unpooled.wrappedBuffer(bytes));
        try {
            return channel.write(message);
        } catch (RuntimeException failure) {
            // 同步抛错意味着 Channel 未取得消息所有权；已返回 promise 的写由 Netty 释放。
            message.release();
            throw failure;
        }
    }

    /** 列表在准入后冻结；整个批次统一准入，返回实际全部写完成信号。 */
    CompletionStage<Void> send(final List<ProtocolFrame> frames) {
        if (frames.isEmpty()) return CompletableFuture.completedFuture(null);
        if (frames.size() == 1) return send(frames.getFirst());
        return send(null, frames);
    }

    /** 单帧不经过批次包装，资源口径与批次一致。 */
    CompletionStage<Void> send(final ProtocolFrame frame) {
        return send(frame, null);
    }

    private CompletionStage<Void> send(final ProtocolFrame frame, final List<ProtocolFrame> frames) {
        return send(frame, frames, null);
    }

    /** 响应沿原请求期限发送；不允许给写阶段重新分配完整请求时限。 */
    CompletionStage<Void> send(final List<ProtocolFrame> frames, final group.zn.zero.net.RequestDeadline deadline) {
        java.util.Objects.requireNonNull(deadline, "deadline").requireRemaining();
        if (frames.isEmpty()) return CompletableFuture.completedFuture(null);
        return frames.size() == 1 ? send(frames.getFirst(), null, deadline) : send(null, frames, deadline);
    }

    private CompletionStage<Void> send(final ProtocolFrame frame, final List<ProtocolFrame> frames,
            final group.zn.zero.net.RequestDeadline requestDeadline) {
        if (!channel.isActive()) return failed(NetErrorCode.SEND_FAILED, null);
        int count = frames == null ? 1 : frames.size();
        if (count > local.maximum() / 128 || count > global.maximum() / 128) return overflow("static", 128L * count);
        long bytes;
        try {
            bytes = frames == null ? reservation(frame) : reservation(frames);
        } catch (RuntimeException failure) {
            return failed(NetErrorCode.INVALID_MESSAGE, failure);
        }
        if (bytes > local.maximum() || bytes > global.maximum()) return overflow("static", bytes);
        if (!channel.isWritable()) return overflow("unwritable", bytes);
        if (!local.acquire(bytes)) return overflow("local-exhausted", bytes);
        if (!global.acquire(bytes)) {
            local.release(bytes);
            return overflow("global-exhausted", bytes);
        }
        CompletableFuture<Void> result = new CompletableFuture<>();
        long deadline = System.nanoTime() + writeTimeoutNanos;
        NetErrorCode timeoutCode = requestDeadline != null && requestDeadline.remainingNanos() <= deadline - System.nanoTime()
                ? NetErrorCode.REQUEST_TIMEOUT : NetErrorCode.WRITE_TIMEOUT;
        try {
            List<ProtocolFrame> snapshot = frames == null ? null : List.copyOf(frames);
            if (channel.eventLoop().inEventLoop()) write(frame, snapshot, bytes, result, deadline, requestDeadline, timeoutCode);
            else channel.eventLoop().execute(() -> write(frame, snapshot, bytes, result, deadline, requestDeadline, timeoutCode));
        } catch (RuntimeException failure) {
            release(bytes);
            result.completeExceptionally(error(NetErrorCode.SEND_FAILED, failure));
        }
        return result;
    }

    private long reservation(final List<ProtocolFrame> frames) {
        long bytes = 0;
        for (ProtocolFrame frame : frames) {
            bytes = Math.addExact(bytes, reservation(frame));
        }
        return bytes;
    }

    private long reservation(final ProtocolFrame frame) {
        int bound = codec.encodedLength(frame);
        if (bound < 0) bound = maxEncodedLength;
        if (bound < 0 || bound > maxEncodedLength) {
            throw new IllegalArgumentException("outbound frame exceeds maxFrameLength");
        }
        // 输入快照 + 编码上界 + 传输长度/对象开销；不承诺估算 JVM 对象精确布局。
        return 128L + frame.payloadLength() + frame.extensionLength() + bound + prefixBytes;
    }

    private void write(final ProtocolFrame frame, final List<ProtocolFrame> frames,
            final long bytes, final CompletableFuture<Void> result, final long deadline,
            final group.zn.zero.net.RequestDeadline requestDeadline, final NetErrorCode timeoutCode) {
        WriteCompletion completion = new WriteCompletion(frames == null ? 1 : frames.size(), bytes, result, deadline, requestDeadline, timeoutCode);
        if (frames == null) writeFrame(frame, completion);
        else for (ProtocolFrame current : frames) writeFrame(current, completion);
        Throwable failure = null;
        try {
            channel.flush();
        } catch (RuntimeException ex) {
            failure = ex;
            try { channel.close(); }
            catch (RuntimeException closeFailure) { ex.addSuppressed(closeFailure); }
        } finally {
            // 即使所有 promise 同步完成，也必须等 flush 返回，才能报告成功和归还预算。
            completion.finish(failure);
        }
        completion.arm();
    }

    private void writeFrame(final ProtocolFrame frame, final WriteCompletion completion) {
        if (completion.expired()) {
            completion.finish(null);
            return;
        }
        try { writer.write(frame).addListener(completion); }
        catch (RuntimeException failure) { completion.finish(failure); }
    }

    private void release(final long bytes) { local.release(bytes); global.release(bytes); }
    /** 只输出可信数值；used 是诊断快照，准入仍由原子预算决定。 */
    private CompletionStage<Void> overflow(final String reason, final long required) {
        return CompletableFuture.failedFuture(ZeroException.of(NetErrorCode.OUTBOUND_OVERFLOW,
                "outbound " + reason + ": required=" + required + ", local=" + local.used() + "/" + local.maximum()
                        + ", global=" + global.used() + "/" + global.maximum(), null));
    }
    long pendingBytes() { return local.used(); }
    private static CompletionStage<Void> failed(final NetErrorCode code, final Throwable cause) {
        return CompletableFuture.failedFuture(error(code, cause));
    }
    private static ZeroException error(final NetErrorCode code, final Throwable cause) {
        return ZeroException.of(code, code.message(), cause);
    }

    /** 仅在所属 EventLoop 调用的传输封装与写出；不拥有预算。 @author zn */
    @FunctionalInterface
    private interface FrameWriter {
        ChannelFuture write(ProtocolFrame frame);
    }

    /** 每次发送独占的写/flush 屏障；不以调用者 Future 的取消状态决定资源释放。 @author zn */
    private final class WriteCompletion implements ChannelFutureListener {
        /** 所有写 promise 加一个 flush 屏障；仅在本对象锁内修改。 */
        private int remaining;
        /** 首个失败；仅在本对象锁内访问。 */
        private Throwable failure;
        /** 本次资源许可。 */
        private final long bytes;
        /** 调用者独立完成信号。 */
        private final CompletableFuture<Void> result;
        /** 发送准入时固定的单调绝对期限。 */
        private final long deadline;
        /** 原请求期限可能先于写期限；不复制或重置。 */
        private final group.zn.zero.net.RequestDeadline requestDeadline;
        /** 保存先到的期限来源，避免迟到回调改变错误含义。 */
        private final NetErrorCode timeoutCode;
        /** 超时/关闭标记只在本对象锁内访问。 */
        private boolean timedOut;
        /** 避免重复请求关闭；不是实际完成标记。 */
        private boolean closeRequested;
        /** 只为尚未实际完成的写注册，快速路径不创建调度任务。 */
        private java.util.concurrent.ScheduledFuture<?> timer;

        private WriteCompletion(final int writes, final long bytes, final CompletableFuture<Void> result, final long deadline,
                final group.zn.zero.net.RequestDeadline requestDeadline, final NetErrorCode timeoutCode) {
            this.remaining = writes + 1;
            this.bytes = bytes;
            this.result = result;
            this.deadline = deadline;
            this.requestDeadline = requestDeadline;
            this.timeoutCode = timeoutCode;
        }

        /** Netty 保证每个 promise 的本监听器仅通知一次；跨线程完成安全。 */
        @Override public void operationComplete(final ChannelFuture future) {
            finish(future.isSuccess() ? null : future.cause());
        }

        private void finish(final Throwable cause) {
            expired();
            Throwable terminalFailure;
            boolean timeout;
            synchronized (this) {
                if (failure == null) failure = cause;
                if (--remaining != 0) return;
                terminalFailure = failure;
                timeout = timedOut;
                if (timer != null) timer.cancel(false);
            }
            release(bytes);
            if (timeout) result.completeExceptionally(error(timeoutCode, terminalFailure));
            else if (terminalFailure == null) result.complete(null);
            else result.completeExceptionally(error(NetErrorCode.SEND_FAILED, terminalFailure));
        }

        /** timer延后执行和同步迟到完成都检查同一deadline；不因调度延迟延长期限。 */
        private boolean expired() {
            boolean close;
            synchronized (this) {
                if (remaining == 0) return timedOut;
                if (System.nanoTime() - deadline >= 0 || requestDeadline != null && requestDeadline.expired()) timedOut = true;
                close = timedOut && !closeRequested;
                if (close) closeRequested = true;
            }
            if (close) requestClose();
            synchronized (this) { return timedOut; }
        }

        private void arm() {
            if (expired()) return;
            RuntimeException rejected = null;
            synchronized (this) {
                if (remaining == 0) return;
                try {
                    timer = channel.eventLoop().schedule(this::expired,
                            remainingNanos(), java.util.concurrent.TimeUnit.NANOSECONDS);
                } catch (RuntimeException cause) {
                    if (failure == null) failure = cause;
                    closeRequested = true;
                    rejected = cause;
                }
            }
            if (rejected != null) requestClose();
        }

        private long remainingNanos() {
            long remaining = Math.max(0, deadline - System.nanoTime());
            return requestDeadline == null ? remaining : Math.min(remaining, requestDeadline.remainingNanos());
        }

        /** 关闭请求失败也保留在发送失败链；不伪造write promise或提前归还字节。 */
        private void requestClose() {
            try {
                NettyAcceptedChannel.closing(channel);
                // 已超时的连接不能再等待 WebSocket close 帧排到积压数据之后。
                // 从协议处理器前方发起关闭；实际 write promise 仍负责归还预算。
                var websocket = channel.pipeline().context(WebSocketServerProtocolHandler.class);
                ChannelFuture closing = websocket == null ? channel.close() : websocket.close();
                closing.addListener(done -> { if (!done.isSuccess()) closeFailed(done.cause()); });
            } catch (RuntimeException cause) { closeFailed(cause); }
        }

        private synchronized void closeFailed(final Throwable cause) {
            if (cause == null) return;
            if (failure == null) failure = cause;
            else if (failure != cause) failure.addSuppressed(cause);
        }
    }
}
