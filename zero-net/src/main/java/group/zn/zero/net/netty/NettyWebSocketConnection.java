package group.zn.zero.net.netty;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ConnectionAttributes;
import group.zn.zero.net.DefaultConnectionAttributes;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.ServerType;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ProtocolFrameCodec;
import io.netty.channel.Channel;
import io.netty.channel.ChannelFuture;
import java.net.SocketAddress;
import java.util.List;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;

/**
 * WebSocket 协议帧连接。
 *
 * <p>连接只发送二进制 WebSocket message，协议帧边界由 WebSocket message
 * 提供，不额外添加 TCP 长度前缀。实例由所属 channel 线程安全发布。</p>
 *
 * @author zn
 */
public final class NettyWebSocketConnection implements IConnection, group.zn.zero.net.ConnectionInitialization {

    /** 连接标识。 */
    private final String connectionId;
    /** Netty channel。 */
    private final Channel channel;
    /** 共享 TCP/WS 准入与完成屏障的有界出站。 */
    private final NettyOutbound outbound;
    /** 连接属性。 */
    private final ConnectionAttributes attributes = new DefaultConnectionAttributes();

    /**
     * 创建 WebSocket 连接。
     *
     * @param connectionId 连接标识；不可为空。
     * @param channel Netty channel；不可为空。
     * @param frameCodec 协议帧编解码器；不可为空。
     */
    public NettyWebSocketConnection(final String connectionId, final Channel channel,
            final ProtocolFrameCodec frameCodec) {
        this(connectionId, channel, frameCodec, group.zn.zero.net.ServerOptions.DEFAULT_MAX_FRAME_LENGTH,
                group.zn.zero.net.NetworkTuning.defaults().maxPendingBytesPerConnection());
    }

    /** 创建带消息和待写预算的 WebSocket 连接。 */
    NettyWebSocketConnection(final String connectionId, final Channel channel,
            final ProtocolFrameCodec frameCodec, final int maxFrameLength, final long maxPendingBytes) {
        this(connectionId, channel, frameCodec, maxFrameLength, maxPendingBytes,
                new OutboundBudget(maxPendingBytes));
    }

    /** 所属 listener 的所有连接共享 global；跨 listener 共享须由组合根另行显式接线。 */
    NettyWebSocketConnection(final String connectionId, final Channel channel,
            final ProtocolFrameCodec frameCodec, final ServerOptions options, final OutboundBudget global) {
        this(connectionId, channel, frameCodec, options, new NettyOutboundPolicy(java.time.Duration.ofSeconds(10), global));
    }

    /** 借用组合根的服务级策略，与TCP可显式共享。 */
    NettyWebSocketConnection(final String connectionId, final Channel channel,
            final ProtocolFrameCodec frameCodec, final ServerOptions options, final NettyOutboundPolicy policy) {
        this(connectionId, channel, frameCodec, options.maxFrameLength(),
                options.tuning().maxPendingBytesPerConnection(), policy);
    }

    private NettyWebSocketConnection(final String connectionId, final Channel channel,
            final ProtocolFrameCodec frameCodec, final int maxFrameLength, final long maxPendingBytes,
            final OutboundBudget global) {
        this(connectionId, channel, frameCodec, maxFrameLength, maxPendingBytes,
                new NettyOutboundPolicy(java.time.Duration.ofSeconds(10), global));
    }

    private NettyWebSocketConnection(final String connectionId, final Channel channel,
            final ProtocolFrameCodec frameCodec, final int maxFrameLength, final long maxPendingBytes,
            final NettyOutboundPolicy policy) {
        this.connectionId = Objects.requireNonNull(connectionId, "connectionId");
        this.channel = Objects.requireNonNull(channel, "channel");
        Objects.requireNonNull(frameCodec, "frameCodec");
        if (maxFrameLength <= 0) {
            throw new IllegalArgumentException("maxFrameLength must be positive");
        }
        this.outbound = NettyOutbound.websocket(channel, frameCodec, maxFrameLength, maxPendingBytes,
                Objects.requireNonNull(policy, "policy"));
    }

    /** @return WebSocket 连接标识；不可为空；线程安全。 */
    @Override
    public String connectionId() {
        return connectionId;
    }

    /** {@inheritDoc} */
    @Override public boolean completeInitialization() { return NettyAcceptedChannel.completeInitialization(channel); }

    /** @return WebSocket；不可为空；线程安全。 */
    @Override
    public ServerType serverType() {
        return ServerType.WEBSOCKET;
    }

    /** @return 远端地址；可能为空；线程安全。 */
    @Override
    public SocketAddress remoteAddress() {
        return channel.remoteAddress();
    }

    /** @return 本地地址；可能为空；线程安全。 */
    @Override
    public SocketAddress localAddress() {
        return channel.localAddress();
    }

    /** @return 连接属性；不可为空；线程安全。 */
    @Override
    public ConnectionAttributes attributes() {
        return attributes;
    }

    /**
     * 发送协议帧。
     *
     * @param message 消息；必须为 {@link ProtocolFrame}。
     * @return 写完成信号；不可为空；线程安全。
     */
    @Override
    public CompletionStage<Void> send(final Object message) {
        if (!(message instanceof ProtocolFrame frame)) {
            return CompletableFuture.failedFuture(ZeroException.of(
                    NetErrorCode.INVALID_MESSAGE,
                    "WebSocket connection only supports ProtocolFrame",
                    null));
        }
        return sendFrame(frame);
    }

    /**
     * 发送协议帧的二进制 WebSocket message。
     *
     * @param frame 协议帧；不可为空。
     * @return 写完成信号；不可为空；线程安全。
     */
    @Override
    public CompletionStage<Void> sendFrame(final ProtocolFrame frame) {
        Objects.requireNonNull(frame, "frame");
        return outbound.send(frame);
    }

    /**
     * 按列表顺序发送多个 WebSocket message。
     *
     * @param frames 有序帧列表；不可为空；调用期间不得并发修改。
     * @return 全部写及 flush 完成信号；不可为空；线程安全。取消此信号不撤回已准入发送，
     *         也不提前释放本连接和 listener 共享预算。拒绝发生在 EventLoop 入队及编码前。
     */
    public CompletionStage<Void> sendFrames(final List<ProtocolFrame> frames) {
        Objects.requireNonNull(frames, "frames");
        return outbound.send(frames);
    }

    /** provider响应保持原请求期限；实际写责任仍由outbound持有。 */
    CompletionStage<Void> sendFrames(final List<ProtocolFrame> frames, final group.zn.zero.net.RequestDeadline deadline) {
        return outbound.send(Objects.requireNonNull(frames, "frames"), deadline);
    }

    /** @return 已准入且尚未全部写完成的保守字节预算；线程安全，仅为诊断快照。 */
    public long pendingOutboundBytes() { return outbound.pendingBytes(); }

    /**
     * 关闭 WebSocket 连接。
     *
     * @return 关闭完成信号；不可为空；线程安全。
     */
    @Override
    public CompletionStage<Void> close() {
        NettyAcceptedChannel.closing(channel);
        CompletableFuture<Void> result = new CompletableFuture<>();
        ChannelFuture future = channel.close();
        future.addListener(done -> {
            if (done.isSuccess()) {
                result.complete(null);
            } else {
                result.completeExceptionally(ZeroException.of(
                        NetErrorCode.CONNECTION_CLOSE_FAILED,
                        "close WebSocket connection failed", done.cause()));
            }
        });
        return result;
    }

}
