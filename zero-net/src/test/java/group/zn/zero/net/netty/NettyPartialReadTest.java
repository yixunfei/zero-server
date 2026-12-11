package group.zn.zero.net.netty;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.error.NetErrorCode;
import io.netty.buffer.ByteBuf;
import io.netty.buffer.Unpooled;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelInboundHandlerAdapter;
import io.netty.channel.embedded.EmbeddedChannel;
import io.netty.handler.codec.http.websocketx.BinaryWebSocketFrame;
import io.netty.handler.codec.http.websocketx.WebSocketDecoderConfig;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.atomic.AtomicLong;
import org.junit.jupiter.api.Test;

/** 受控绝对时刻、真实 decoder 边界及引用释放；无等待预算替代产品配置。 @author zn */
class NettyPartialReadTest {
    @Test void optionsRejectAmbiguousValuesBeforeAnyResource() {
        assertEquals(Duration.ofSeconds(10), NettyPartialReadOptions.defaults().timeout());
        for (var value : List.of(Duration.ZERO, Duration.ofMillis(-1), Duration.ofMillis(300001), Duration.ofNanos(1000001))) {
            assertThrows(IllegalArgumentException.class, () -> new NettyPartialReadOptions(value));
        }
        assertThrows(NullPointerException.class, () -> new NettyPartialReadOptions(null));
        assertEquals(Duration.ofMillis(300000), new NettyPartialReadOptions(Duration.ofMillis(300000)).timeout());
    }

    @Test void absoluteClockRejectsLateCompletionAndSealsOnlyOnce() {
        var clock = new AtomicLong();
        var failure = new CaptureFailure();
        var channel = new EmbeddedChannel(new ChannelInboundHandlerAdapter(), failure);
        try {
            var owner = new NettyPartialRead(channel.pipeline().firstContext(), options(100), "tcp-frame", clock::get);
            owner.begin(0); owner.arm();
            assertTrue(owner.timerPending());
            clock.set(Duration.ofMillis(90).toNanos()); owner.begin(clock.get());
            assertTrue(owner.allowed(), "progress must not replace original deadline");
            clock.set(Duration.ofMillis(100).toNanos());
            assertFalse(owner.allowed());
            assertFalse(owner.allowed());
            assertFalse(owner.timerPending());
            assertFalse(channel.isOpen());
            assertEquals(1, failure.count);
            assertEquals(NetErrorCode.PARTIAL_READ_TIMEOUT, ((ZeroException) failure.cause).errorCode());
        } finally { channel.finishAndReleaseAll(); }
    }

    @Test void completionAndExternalCloseCancelWithoutNewTimers() {
        var clock = new AtomicLong();
        var channel = new EmbeddedChannel(new ChannelInboundHandlerAdapter());
        try {
            var owner = new NettyPartialRead(channel.pipeline().firstContext(), options(100), "tcp-frame", clock::get);
            owner.begin(0); owner.complete(); owner.arm();
            assertFalse(owner.timerPending());
            owner.begin(0); owner.arm(); owner.complete();
            clock.set(Duration.ofMillis(101).toNanos());
            assertTrue(owner.allowed(), "completed read is outside the timeout responsibility");
            owner.begin(clock.get()); owner.arm();
            NettyAcceptedChannel.closing(channel);
            assertFalse(owner.timerPending());
            assertFalse(owner.allowed());
            assertTrue(channel.isOpen(), "seal must not pretend actual socket closure");
        } finally { channel.finishAndReleaseAll(); }
    }

    @Test void tcpCompleteBatchHasNoTimerAndRemainingHeaderGetsItsOwnDeadline() throws Exception {
        var failure = new CaptureFailure();
        var channel = new EmbeddedChannel(new NettyLengthFrameDecoder(128, options(40)), failure);
        try {
            channel.writeInbound(Unpooled.buffer().writeInt(1).writeByte(7).writeInt(1).writeByte(8));
            ByteBuf first = channel.readInbound(); ByteBuf second = channel.readInbound();
            assertEquals(7, first.readUnsignedByte()); assertEquals(8, second.readUnsignedByte());
            first.release(); second.release();
            assertEquals(-1, channel.runScheduledPendingTasks(), "complete fast path allocates no scheduled work");
            var partial = Unpooled.buffer().writeInt(1).writeByte(9).writeByte(0);
            channel.writeInbound(partial);
            ByteBuf third = channel.readInbound(); assertEquals(9, third.readUnsignedByte()); third.release();
            Thread.sleep(60); channel.runScheduledPendingTasks();
            assertFalse(channel.isOpen()); assertEquals(0, partial.refCnt()); assertEquals(1, failure.count);
        } finally { channel.finishAndReleaseAll(); }
    }

    @Test void tcpLateInputCannotBeatAQueuedTimerAndDecodeLastReleasesInput() throws Exception {
        var failure = new CaptureFailure();
        var channel = new EmbeddedChannel(new NettyLengthFrameDecoder(128, options(30)), failure);
        try {
            var header = Unpooled.buffer().writeInt(2).writeByte(7);
            channel.writeInbound(header);
            Thread.sleep(50);
            channel.writeInbound(Unpooled.buffer().writeByte(8));
            assertNull(channel.readInbound()); assertFalse(channel.isOpen()); assertEquals(0, header.refCnt());
        } finally { channel.finishAndReleaseAll(); }
        var closingChannel = new EmbeddedChannel(new NettyLengthFrameDecoder(128, options(100)));
        try {
            var partial = Unpooled.buffer().writeByte(0); closingChannel.writeInbound(partial);
            closingChannel.close(); assertNull(closingChannel.readInbound()); assertEquals(0, partial.refCnt());
            assertEquals(-1, closingChannel.runScheduledPendingTasks());
        } finally { closingChannel.finishAndReleaseAll(); }
    }

    @Test void websocketPartialConsumedHeaderAndLegacyReplayRemainBounded() throws Exception {
        var config = WebSocketDecoderConfig.newBuilder().maxFramePayloadLength(128).build();
        for (boolean legacy : List.of(false, true)) {
            var decoder = legacy ? new NettyWebSocketReadDeadline.LegacyDecoder(config, options(30))
                    : new NettyWebSocketReadDeadline.ModernDecoder(config, options(30));
            var failure = new CaptureFailure();
            var channel = new EmbeddedChannel(decoder, failure);
        try {
                var partial = Unpooled.buffer().writeByte(legacy ? 0x80 : 0x82);
                channel.writeInbound(partial);
                Thread.sleep(50); channel.runScheduledPendingTasks();
                assertFalse(channel.isOpen()); assertEquals(0, partial.refCnt()); assertEquals(1, failure.count);
            } finally { channel.finishAndReleaseAll(); }
        }
    }

    @Test void websocketCompleteWireFrameCancelsAndLegacyCompleteFrameStillWorks() {
        var config = WebSocketDecoderConfig.newBuilder().maxFramePayloadLength(128).build();
        for (boolean legacy : List.of(false, true)) {
            var decoder = legacy ? new NettyWebSocketReadDeadline.LegacyDecoder(config, options(100))
                    : new NettyWebSocketReadDeadline.ModernDecoder(config, options(100));
            var channel = new EmbeddedChannel(decoder);
        try {
                var frame = legacy ? Unpooled.wrappedBuffer(new byte[]{(byte) 0x80, 1, 7})
                        : Unpooled.wrappedBuffer(new byte[]{(byte) 0x82, (byte) 0x81, 0, 0, 0, 0, 7});
                channel.writeInbound(frame);
                BinaryWebSocketFrame actual = channel.readInbound(); assertNotNull(actual);
                assertEquals(7, actual.content().readUnsignedByte()); actual.release();
                assertEquals(-1, channel.runScheduledPendingTasks());
            } finally { channel.finishAndReleaseAll(); }
        }
    }

    private static NettyPartialReadOptions options(final long millis) { return new NettyPartialReadOptions(Duration.ofMillis(millis)); }

    /** 只收安全错误对象，不输出输入载荷。 */
    private static final class CaptureFailure extends ChannelInboundHandlerAdapter {
        /** 第一个真实错误。 */
        private Throwable cause;
        /** 每个失败只能通知一次。 */
        private int count;
        @Override public void exceptionCaught(final ChannelHandlerContext context, final Throwable failure) { cause = failure; count++; }
    }
}
