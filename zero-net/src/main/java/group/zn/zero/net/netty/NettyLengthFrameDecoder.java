package group.zn.zero.net.netty;

import io.netty.buffer.ByteBuf;
import io.netty.channel.ChannelHandlerContext;
import io.netty.handler.codec.LengthFieldBasedFrameDecoder;
import io.netty.util.ReferenceCountUtil;

/** 保留 Netty 长度解析/上限/丢弃规则，仅在真实帧边界管理绝对期限。 @author zn */
final class NettyLengthFrameDecoder extends LengthFieldBasedFrameDecoder {
    /** 无资源的配置。 */
    private final NettyPartialReadOptions options;
    /** 添加到 pipeline 时创建，不拥有 buffer。 */
    private NettyPartialRead read;
    /** 同一输入批的首字节观察时刻。 */
    private long observed;

    NettyLengthFrameDecoder(final int maxFrameLength, final NettyPartialReadOptions options) {
        super(maxFrameLength, 0, 4, 0, 4);
        this.options = options;
    }

    @Override public void handlerAdded(final ChannelHandlerContext context) {
        read = new NettyPartialRead(context, options, "tcp-frame");
    }

    @Override public void channelRead(final ChannelHandlerContext context, final Object message) throws Exception {
        observed = read.now();
        try { super.channelRead(context, message); }
        catch (Exception | Error failure) { read.seal(); throw failure; }
        finally { read.arm(); }
    }

    @Override protected Object decode(final ChannelHandlerContext context, final ByteBuf input) throws Exception {
        if (input.isReadable()) read.begin(observed);
        if (!read.allowed()) { input.skipBytes(input.readableBytes()); return null; }
        Object frame = super.decode(context, input);
        if (frame != null) {
            if (!read.allowed()) { ReferenceCountUtil.release(frame); return null; }
            read.complete();
        }
        return frame;
    }

    @Override public void channelInactive(final ChannelHandlerContext context) throws Exception {
        read.seal();
        super.channelInactive(context);
    }

    @Override protected void handlerRemoved0(final ChannelHandlerContext context) { read.seal(); }
}
