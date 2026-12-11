package group.zn.zero.net.netty;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import io.netty.bootstrap.ServerBootstrap;
import io.netty.buffer.ByteBuf;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelInboundHandlerAdapter;
import io.netty.channel.ChannelInitializer;
import io.netty.channel.ChannelOption;
import io.netty.channel.ChannelOutboundHandlerAdapter;
import io.netty.channel.ChannelPromise;
import io.netty.channel.socket.SocketChannel;
import io.netty.channel.socket.nio.NioServerSocketChannel;
import java.net.InetSocketAddress;
import java.time.Duration;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;

/** 读到期只是关闭请求；真实 NIO closeFuture 前不能提前归还 socket lease 或 decoder buffer。 @author zn */
class NettyPartialReadCloseTest {
    @Test void timeoutSealsButKeepsAdmissionAndPartialBufferUntilActualClose() throws Exception {
        var budget = new NettyConnectionAdmission(1, 1); var held = new HeldClose();
        var received = new AtomicReference<ByteBuf>(); var failure = new AtomicReference<Throwable>();
        var inactive = new CountDownLatch(1);
        try (var io = NettyIoResources.open(NettyInitializationDeadlineTest.TCP)) {
            var resources = new NettyServerResources(NettyInitializationDeadlineTest.TCP, io, 1000, budget);
            try {
                var listener = resources.bind(new ServerBootstrap().group(io.boss(), io.workers())
                        .channel(NioServerSocketChannel.class).option(ChannelOption.AUTO_READ, false)
                        .option(ChannelOption.MAX_MESSAGES_PER_READ, 1)
                        .handler(resources.acceptGate(NettyInitializationDeadlineTest.application(2000)))
                        .childHandler(new ChannelInitializer<SocketChannel>() {
                            @Override protected void initChannel(final SocketChannel channel) {
                                if (!NettyAcceptedChannel.initialize(channel)) return;
                                assertTrue(NettyAcceptedChannel.completeInitialization(channel));
                                channel.pipeline().addLast(held).addLast(new ChannelInboundHandlerAdapter() {
                                    @Override public void channelRead(final ChannelHandlerContext context, final Object message) {
                                        received.set((ByteBuf) message); context.fireChannelRead(message);
                                    }
                                }).addLast(new NettyLengthFrameDecoder(128, new NettyPartialReadOptions(Duration.ofMillis(50))))
                                        .addLast(new ChannelInboundHandlerAdapter() {
                                            @Override public void exceptionCaught(final ChannelHandlerContext context, final Throwable cause) {
                                                failure.set(cause);
                                            }
                                            @Override public void channelInactive(final ChannelHandlerContext context) {
                                                context.fireChannelInactive(); inactive.countDown();
                                            }
                                        });
                            }
                        }).bind("127.0.0.1", 0));
                try (var socket = NettyInitializationDeadlineTest.connect(((InetSocketAddress) listener.localAddress()).getPort())) {
                    socket.getOutputStream().write(0); socket.getOutputStream().flush();
                    assertTrue(held.started.await(3, TimeUnit.SECONDS));
                    assertEquals(1, budget.snapshot().admitted()); assertTrue(received.get().refCnt() > 0);
                    assertFalse(held.context.get().channel().closeFuture().isDone());
                    assertTrue(failure.get() instanceof group.zn.zero.core.error.ZeroException);
                    held.finish(); NettyInitializationDeadlineTest.eof(socket);
                    NettyInitializationDeadlineTest.await(() -> budget.snapshot().admitted() == 0);
                    // socket lease 的 closeFuture 可先于 decoder 的 channelInactive；分别等待实际 owner。
                    assertTrue(inactive.await(3, TimeUnit.SECONDS));
                    assertEquals(0, received.get().refCnt());
                }
            } finally { held.finish(); resources.close(); }
            assertFalse(resources.termination().isCompletedExceptionally()); assertFalse(io.snapshot().closing());
        }
        assertEquals(0, budget.snapshot().listeners());
    }

    /** 在真正 close 转发前持有一次请求，未伪完成 promise。 */
    private static final class HeldClose extends ChannelOutboundHandlerAdapter {
        /** 已收到关闭请求。 */
        private final CountDownLatch started = new CountDownLatch(1);
        /** 当前实际 context。 */
        private final AtomicReference<ChannelHandlerContext> context = new AtomicReference<>();
        /** 当前实际关闭信号。 */
        private final AtomicReference<ChannelPromise> promise = new AtomicReference<>();
        @Override public void close(final ChannelHandlerContext current, final ChannelPromise result) {
            context.set(current); promise.set(result); started.countDown();
        }
        void finish() {
            var current = context.get(); var result = promise.getAndSet(null);
            if (current != null && result != null) current.executor().execute(() -> current.close(result));
        }
    }
}
