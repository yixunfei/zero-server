package group.zn.zero.net.netty;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.error.NetErrorCode;
import io.netty.buffer.ByteBuf;
import io.netty.channel.ChannelHandler;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelDuplexHandler;
import io.netty.channel.ChannelPromise;
import io.netty.handler.codec.http.HttpResponse;
import io.netty.handler.codec.http.HttpServerCodec;
import io.netty.handler.codec.http.websocketx.BinaryWebSocketFrame;
import io.netty.handler.codec.http.websocketx.ContinuationWebSocketFrame;
import io.netty.handler.codec.http.websocketx.TextWebSocketFrame;
import io.netty.handler.codec.http.websocketx.WebSocket00FrameDecoder;
import io.netty.handler.codec.http.websocketx.WebSocket07FrameDecoder;
import io.netty.handler.codec.http.websocketx.WebSocket08FrameDecoder;
import io.netty.handler.codec.http.websocketx.WebSocket13FrameDecoder;
import io.netty.handler.codec.http.websocketx.WebSocketDecoderConfig;
import io.netty.handler.codec.http.websocketx.WebSocketFrame;
import io.netty.util.ReferenceCountUtil;
import java.util.List;

/**
 * 101 写出前替换刚同步安装、尚未收输入的 Netty decoder。锁定 4.2.18 的 handshaker 顺序；
 * 不在 HandshakeComplete 后替换已可能消费部分 header 的 parser，不复制握手/掩码协议。
 * @author zn
 */
final class NettyWebSocketReadDeadline extends ChannelDuplexHandler {
    /** 与原 protocol handler 共用，保留原 mask/扩展/长度设置。 */
    private final WebSocketDecoderConfig config;
    /** 部分 wire 与分片消息共用一个期限。 */
    private final NettyPartialReadOptions options;
    /** 一次升级只安装一次。 */
    private boolean installed;

    NettyWebSocketReadDeadline(final WebSocketDecoderConfig config, final NettyPartialReadOptions options) {
        this.config = config;
        this.options = options;
    }

    /**
     * Netty 4.2.18 移除 HTTP codec 时可能向后转交升级请求同批的原始残留，绕过前置 wsdecoder。
     * 客户端必须先等 101；此提前输入明确拒绝，不将 raw buffer 转交业务，也不另造握手缓冲队列。
     */
    @Override public void channelRead(final ChannelHandlerContext context, final Object message) {
        if (message instanceof ByteBuf) {
            ReferenceCountUtil.release(message);
            NettyAcceptedChannel.closing(context.channel());
            context.fireExceptionCaught(ZeroException.of(NetErrorCode.HANDSHAKE_REJECTED,
                    "WebSocket input arrived before upgrade completed", null));
            context.close();
        } else { context.fireChannelRead(message); }
    }

    @Override public void write(final ChannelHandlerContext context, final Object message,
            final ChannelPromise promise) throws Exception {
        if (message instanceof HttpResponse response && response.status().code() == 101) {
            try { install(context); }
            catch (RuntimeException failure) {
                ReferenceCountUtil.release(message);
                promise.tryFailure(failure);
                context.fireExceptionCaught(failure);
                context.close();
                return;
            }
            // 留到当前写完成回调（包含 HTTP removal/残留转交）结束；之后不在正常入站链上驻留。
            promise.addListener(done -> {
                if (done.isSuccess()) {
                    try {
                        context.executor().execute(() -> {
                            if (context.pipeline().context(this) != null) context.pipeline().remove(this);
                        });
                    } catch (RuntimeException rejected) {
                        context.fireExceptionCaught(rejected);
                        context.close();
                    }
                }
            });
        }
        context.write(message, promise);
    }

    private void install(final ChannelHandlerContext context) {
        ChannelHandler original = context.pipeline().get("wsdecoder");
        if (installed || context.pipeline().get(HttpServerCodec.class) == null || original == null) {
            throw unsupported();
        }
        ChannelHandler replacement;
        if (original.getClass() == WebSocket00FrameDecoder.class) {
            replacement = new LegacyDecoder(config, options);
        } else if (original.getClass() == WebSocket13FrameDecoder.class
                || original.getClass() == WebSocket08FrameDecoder.class || original.getClass() == WebSocket07FrameDecoder.class) {
            replacement = new ModernDecoder(config, options);
        } else { throw unsupported(); }
        context.pipeline().replace("wsdecoder", "wsdecoder", replacement);
        installed = true;
    }

    private static ZeroException unsupported() {
        return ZeroException.of(NetErrorCode.HANDSHAKE_REJECTED,
                "cannot install a fresh bounded WebSocket decoder before upgrade", null);
    }

    /** 仅观察 parser 已有输出，不持有 payload 副本或聚合缓冲。 */
    private static final class MessageRead {
        /** 单连接 owner。 */
        private final NettyPartialRead read;
        /** 当前完整 wire frame 是否属于未完分片消息。 */
        private boolean fragmented;
        /** 同批每个新消息都从输入观察时刻起算。 */
        private long observed;

        MessageRead(final ChannelHandlerContext context, final NettyPartialReadOptions options) {
            read = new NettyPartialRead(context, options, "ws-message");
        }

        boolean before(final int readable) {
            if (readable > 0) read.begin(observed);
            return read.allowed();
        }

        void after(final List<Object> output, final int first) {
            if (!read.allowed()) {
                while (output.size() > first) ReferenceCountUtil.release(output.remove(output.size() - 1));
                return;
            }
            for (int index = first; index < output.size(); index++) {
                WebSocketFrame frame = (WebSocketFrame) output.get(index);
                if (frame instanceof BinaryWebSocketFrame || frame instanceof TextWebSocketFrame
                        || frame instanceof ContinuationWebSocketFrame) fragmented = !frame.isFinalFragment();
                if (!fragmented) read.complete();
            }
        }
    }

    /** 07/08/13 共用 Netty 的原解析器、协议拒绝和长度上限。 */
    static final class ModernDecoder extends WebSocket08FrameDecoder {
        /** 无资源配置。 */
        private final NettyPartialReadOptions options;
        /** 每连接消息边界。 */
        private MessageRead messageRead;

        ModernDecoder(final WebSocketDecoderConfig config, final NettyPartialReadOptions options) {
            super(config); this.options = options;
        }

        @Override public void handlerAdded(final ChannelHandlerContext context) {
            messageRead = new MessageRead(context, options);
        }

        @Override public void channelRead(final ChannelHandlerContext context, final Object message) throws Exception {
            messageRead.observed = messageRead.read.now();
            try { super.channelRead(context, message); }
            catch (Exception | Error failure) { messageRead.read.seal(); throw failure; }
            finally { messageRead.read.arm(); }
        }

        @Override protected void decode(final ChannelHandlerContext context, final ByteBuf input,
                final List<Object> output) throws Exception {
            if (!messageRead.before(actualReadableBytes())) { input.skipBytes(actualReadableBytes()); return; }
            int first = output.size();
            super.decode(context, input, output);
            messageRead.after(output, first);
        }

        @Override public void channelInactive(final ChannelHandlerContext context) throws Exception {
            messageRead.read.seal(); super.channelInactive(context);
        }

        @Override protected void handlerRemoved0(final ChannelHandlerContext context) { messageRead.read.seal(); }
    }

    /** 00 保留原 ReplayingDecoder 的回滚语义，首字节时刻不随 replay 重新起算。 */
    static final class LegacyDecoder extends WebSocket00FrameDecoder {
        /** 无资源配置。 */
        private final NettyPartialReadOptions options;
        /** 每连接消息边界。 */
        private MessageRead messageRead;

        LegacyDecoder(final WebSocketDecoderConfig config, final NettyPartialReadOptions options) {
            super(config); this.options = options;
        }

        @Override public void handlerAdded(final ChannelHandlerContext context) {
            messageRead = new MessageRead(context, options);
        }

        @Override public void channelRead(final ChannelHandlerContext context, final Object message) throws Exception {
            messageRead.observed = messageRead.read.now();
            try { super.channelRead(context, message); }
            catch (Exception | Error failure) { messageRead.read.seal(); throw failure; }
            finally { messageRead.read.arm(); }
        }

        @Override protected void decode(final ChannelHandlerContext context, final ByteBuf input,
                final List<Object> output) throws Exception {
            if (!messageRead.before(actualReadableBytes())) { input.skipBytes(actualReadableBytes()); return; }
            int first = output.size();
            super.decode(context, input, output);
            messageRead.after(output, first);
        }

        @Override public void channelInactive(final ChannelHandlerContext context) throws Exception {
            messageRead.read.seal(); super.channelInactive(context);
        }

        @Override protected void handlerRemoved0(final ChannelHandlerContext context) { messageRead.read.seal(); }
    }
}
