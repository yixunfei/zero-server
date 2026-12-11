package group.zn.zero.net.netty;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;

import io.netty.buffer.ByteBuf;
import io.netty.buffer.Unpooled;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelInboundHandlerAdapter;
import io.netty.channel.ChannelOutboundHandlerAdapter;
import io.netty.channel.ChannelPromise;
import io.netty.channel.embedded.EmbeddedChannel;
import io.netty.handler.codec.http.HttpObjectAggregator;
import io.netty.handler.codec.http.HttpServerCodec;
import io.netty.handler.codec.http.websocketx.BinaryWebSocketFrame;
import io.netty.handler.codec.http.websocketx.WebSocketDecoderConfig;
import io.netty.handler.codec.http.websocketx.WebSocketFrameAggregator;
import io.netty.handler.codec.http.websocketx.WebSocketServerProtocolHandler;
import io.netty.util.ReferenceCountUtil;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import org.junit.jupiter.api.Test;

/** 锁定 Netty 原升级时序；不把完成握手后的 parser 替换冒充 fresh 安装。 @author zn */
class NettyWebSocketReadDeadlineTest {
    /** 与真实服务相同的共享 decoder 配置。 */
    private static final WebSocketDecoderConfig CONFIG = WebSocketDecoderConfig.newBuilder()
            .allowExtensions(true).maxFramePayloadLength(128).build();

    @Test void decoderIsInstalledBeforeAStalledUpgradeWriteAndStillBoundsHalfWire() throws Exception {
        var held = new HeldWrite(); var failed = new AtomicFailure();
        var channel = channel(held, failed);
        try {
            channel.writeInbound(request());
            assertTrue(channel.pipeline().get("wsdecoder") instanceof NettyWebSocketReadDeadline.ModernDecoder);
            assertFalse(held.promises.isEmpty());
            assertTrue(held.promises.stream().noneMatch(ChannelPromise::isDone));
            channel.writeInbound(Unpooled.wrappedBuffer(new byte[]{(byte) 0x82}));
            Thread.sleep(60); channel.runScheduledPendingTasks();
            assertFalse(channel.isOpen()); assertNotNull(failed.cause);
        } finally {
            assertThrows(IllegalStateException.class, () -> { held.fail(); channel.checkException(); });
            channel.finishAndReleaseAll();
        }
    }

    @Test void upgradeAndFirstFrameInOneInputCannotBypassTheBoundedDecoder() {
        var failed = new AtomicFailure();
        var channel = channel(new ChannelOutboundHandlerAdapter(), failed);
        try {
            ByteBuf request = request(); request.writeBytes(new byte[]{(byte) 0x82, (byte) 0x81, 0, 0, 0, 0, 7});
            channel.writeInbound(request);
            assertNull(channel.readInbound()); assertFalse(channel.isOpen()); assertNotNull(failed.cause);
            assertEquals(0, request.refCnt());
        } finally { channel.finishAndReleaseAll(); }
    }

    @Test void firstFrameImmediatelyAfterSuccessfulUpgradeUsesTheNewDecoder() {
        var channel = channel(new ChannelOutboundHandlerAdapter(), new AtomicFailure());
        try {
            channel.writeInbound(request()); channel.runPendingTasks();
            assertNull(channel.pipeline().get(NettyWebSocketReadDeadline.class), "one-time installer leaves normal data path");
            channel.writeInbound(Unpooled.wrappedBuffer(new byte[]{(byte) 0x82, (byte) 0x81, 0, 0, 0, 0, 7}));
            BinaryWebSocketFrame frame = channel.readInbound(); assertNotNull(frame);
            assertEquals(7, frame.content().readUnsignedByte()); frame.release();
            assertTrue(channel.isOpen());
        } finally { channel.finishAndReleaseAll(); }
    }

    private static EmbeddedChannel channel(final ChannelOutboundHandlerAdapter first, final AtomicFailure failure) {
        return new EmbeddedChannel(first, new HttpServerCodec(), new NettyWebSocketReadDeadline(CONFIG,
                new NettyPartialReadOptions(Duration.ofMillis(40))), new HttpObjectAggregator(128),
                new WebSocketServerProtocolHandler("/game", null, false, true, 2000, CONFIG),
                new WebSocketFrameAggregator(128), failure);
    }

    private static ByteBuf request() {
        String request = "GET /game HTTP/1.1\r\nHost: localhost\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                + "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n";
        return Unpooled.buffer().writeBytes(request.getBytes(StandardCharsets.US_ASCII));
    }

    /** 出站被持有但未伪完成；finally 释放每个缓冲并失败其真实 promise。 */
    private static final class HeldWrite extends ChannelOutboundHandlerAdapter {
        /** 升级响应的有限缓冲。 */
        private final List<Object> messages = new ArrayList<>();
        /** 对应尚未完成的写。 */
        private final List<ChannelPromise> promises = new ArrayList<>();
        @Override public void write(final ChannelHandlerContext context, final Object message, final ChannelPromise promise) {
            messages.add(message); promises.add(promise);
        }
        void fail() {
            messages.forEach(ReferenceCountUtil::release); messages.clear();
            promises.forEach(value -> value.tryFailure(new IllegalStateException("controlled upgrade write ended")));
        }
    }

    /** 下游真实错误观察。 */
    private static final class AtomicFailure extends ChannelInboundHandlerAdapter {
        /** 第一个失败。 */
        private Throwable cause;
        @Override public void exceptionCaught(final ChannelHandlerContext context, final Throwable value) { cause = value; }
    }
}
