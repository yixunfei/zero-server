package group.zn.zero.net.netty;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.NetworkTransport;
import group.zn.zero.net.NetworkTuning;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import io.netty.bootstrap.Bootstrap;
import io.netty.channel.Channel;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelOutboundHandlerAdapter;
import io.netty.channel.ChannelPromise;
import io.netty.channel.EventLoop;
import io.netty.channel.embedded.EmbeddedChannel;
import io.netty.channel.nio.NioEventLoopGroup;
import io.netty.channel.socket.nio.NioSocketChannel;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.lang.reflect.Proxy;
import java.net.ServerSocket;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 写期限与真实完成责任：故障注入只在Netty边界，不替代资源归还断言。 @author zn */
class NettyWriteDeadlineTest {
    private static ServerOptions options() {
        return ServerOptions.tcp("localhost", 0).withMaxFrameLength(1024).withTuning(
                new NetworkTuning(NetworkTransport.NIO, 128, 32, 64, 1000, 1000, 0));
    }
    private static ProtocolFrame frame() { return new ProtocolFrame(1, 1, 0, null, new byte[100]); }
    private static NettyOutboundPolicy policy() { return new NettyOutboundPolicy(Duration.ofMillis(100), 1000); }

    @Test void configurationRejectsAmbiguousOrInvalidBudgetsWithoutResources() {
        assertThrows(NullPointerException.class, () -> new NettyOutboundPolicy(null, 1000));
        for (var value : List.of(Duration.ZERO, Duration.ofNanos(1), Duration.ofMillis(300001))) {
            assertThrows(IllegalArgumentException.class, () -> new NettyOutboundPolicy(value, 1000));
        }
        assertThrows(IllegalArgumentException.class, () -> new NettyOutboundPolicy(Duration.ofSeconds(1), 127));
        assertThrows(IllegalArgumentException.class,
                () -> new NettyOutboundPolicy(Duration.ofSeconds(1), 2000).validate(options()));
    }

    @Test void synchronousCompleteBatchDoesNotLeaveScheduledWork() {
        var channel = new EmbeddedChannel();
        var policy = policy();
        try {
            var outbound = new NettyOutbound(channel, new ZeroBinaryFrameCodec(), options(), policy);
            outbound.send(List.of(frame(), frame())).toCompletableFuture().join();
            assertEquals(0, policy.pendingBytes());
            assertEquals(-1, channel.runScheduledPendingTasks());
            assertTrue(channel.isActive());
        } finally { channel.finishAndReleaseAll(); }
    }

    @Test void timeoutClosesButHeldPromisesAndCancelledObserverKeepRealBudget() throws Exception {
        for (boolean cancel : List.of(false, true)) {
            var held = new HoldingWrites();
            var channel = new EmbeddedChannel(held);
            var policy = policy();
            try {
                var outbound = new NettyOutbound(channel, new ZeroBinaryFrameCodec(), options(), policy);
                var sent = outbound.send(List.of(frame(), frame())).toCompletableFuture();
                long reserved = policy.pendingBytes();
                assertTrue(reserved > 0);
                held.promises.getFirst().setSuccess();
                if (cancel) assertTrue(sent.cancel(true));
                Thread.sleep(150);
                channel.runScheduledPendingTasks();
                assertFalse(channel.isActive());
                assertEquals(reserved, policy.pendingBytes());
                if (!cancel) assertFalse(sent.isDone(), "timeout is not actual write termination");
                held.promises.getLast().setSuccess();
                assertEquals(0, policy.pendingBytes());
                assertEquals(0, outbound.pendingBytes());
                if (!cancel) assertCode(sent, NetErrorCode.WRITE_TIMEOUT);
                else assertTrue(sent.isCancelled());
                assertEquals(-1, channel.runScheduledPendingTasks());
            } finally { held.complete(); channel.finishAndReleaseAll(); }
        }
    }

    @Test void tcpAndWebsocketUseSameQuotaUntilLastActualCompletion() {
        var first = new HoldingWrites(); var second = new HoldingWrites();
        var tcp = new EmbeddedChannel(first); var websocket = new EmbeddedChannel(second);
        var policy = new NettyOutboundPolicy(Duration.ofSeconds(5), 1000);
        try {
            var left = new NettyOutbound(tcp, new ZeroBinaryFrameCodec(), options(), policy);
            var right = NettyOutbound.websocket(websocket, new ZeroBinaryFrameCodec(), 1024, 1000, policy);
            var sent = left.send(List.of(frame(), frame())).toCompletableFuture();
            assertCode(right.send(frame()).toCompletableFuture(), NetErrorCode.OUTBOUND_OVERFLOW);
            first.complete(); sent.join();
            assertEquals(0, policy.pendingBytes());
            var recovered = right.send(frame()).toCompletableFuture();
            assertTrue(policy.pendingBytes() > 0);
            second.complete(); recovered.join();
            assertEquals(0, policy.pendingBytes());
        } finally { first.complete(); second.complete(); tcp.finishAndReleaseAll(); websocket.finishAndReleaseAll(); }
    }

    @Test void lateFlushDoesNotReleaseBudgetAtSynchronousWriteSuccess() {
        var actual = new EmbeddedChannel();
        var policy = policy();
        Channel channel = (Channel) Proxy.newProxyInstance(Channel.class.getClassLoader(),
                new Class<?>[] {Channel.class}, (proxy, method, args) -> {
                    if (method.getName().equals("flush")) {
                        Object value = invoke(actual, method, args);
                        assertTrue(policy.pendingBytes() > 0, "flush has not returned to the owner");
                        Thread.sleep(150);
                        assertTrue(policy.pendingBytes() > 0);
                        return value;
                    }
                    return invoke(actual, method, args);
                });
        try {
            var sent = new NettyOutbound(channel, new ZeroBinaryFrameCodec(), options(), policy)
                    .send(frame()).toCompletableFuture();
            assertCode(sent, NetErrorCode.WRITE_TIMEOUT);
            assertEquals(0, policy.pendingBytes());
            assertFalse(actual.isActive());
            assertEquals(-1, actual.runScheduledPendingTasks());
        } finally { actual.finishAndReleaseAll(); }
    }

    @Test void earlyWriteFailureWaitsForLatePromiseAndPreservesCauseAtDeadline() throws Exception {
        var held = new HoldingWrites(); var channel = new EmbeddedChannel(held);
        var policy = policy();
        var firstFailure = new IllegalStateException("controlled write failure");
        try {
            var sent = new NettyOutbound(channel, new ZeroBinaryFrameCodec(), options(), policy)
                    .send(List.of(frame(), frame())).toCompletableFuture();
            long reserved = policy.pendingBytes();
            held.promises.getFirst().setFailure(firstFailure);
            assertFalse(sent.isDone());
            Thread.sleep(150); channel.runScheduledPendingTasks();
            assertFalse(channel.isActive());
            assertFalse(sent.isDone());
            assertEquals(reserved, policy.pendingBytes());
            held.promises.getLast().setFailure(new java.nio.channels.ClosedChannelException());
            assertCode(sent, NetErrorCode.WRITE_TIMEOUT);
            var failure = assertThrows(CompletionException.class, sent::join);
            assertEquals(firstFailure, failure.getCause().getCause());
            assertEquals(0, policy.pendingBytes());
        } finally { held.complete(); channel.finishAndReleaseAll(); }
    }

    @Test void schedulerRejectionClosesAndWaitsForRealWriteBeforeFailure() {
        var held = new HoldingWrites(); var actual = new EmbeddedChannel(held);
        EventLoop rejecting = (EventLoop) Proxy.newProxyInstance(EventLoop.class.getClassLoader(),
                new Class<?>[] {EventLoop.class}, (proxy, method, args) -> {
                    if (method.getName().equals("schedule")) throw new RejectedExecutionException("controlled scheduler rejection");
                    return invoke(actual.eventLoop(), method, args);
                });
        Channel channel = (Channel) Proxy.newProxyInstance(Channel.class.getClassLoader(),
                new Class<?>[] {Channel.class}, (proxy, method, args) -> method.getName().equals("eventLoop")
                        ? rejecting : invoke(actual, method, args));
        var policy = policy();
        try {
            var sent = new NettyOutbound(channel, new ZeroBinaryFrameCodec(), options(), policy).send(frame()).toCompletableFuture();
            assertFalse(actual.isActive());
            assertFalse(sent.isDone());
            assertTrue(policy.pendingBytes() > 0);
            held.complete();
            assertCode(sent, NetErrorCode.SEND_FAILED);
            assertEquals(0, policy.pendingBytes());
        } finally { held.complete(); actual.finishAndReleaseAll(); }
    }

    @Test void stalledRealEventLoopDoesNotWriteExpiredQueuedFrameOnResume() throws Exception {
        var loops = new NioEventLoopGroup(1);
        var entered = new CountDownLatch(1); var resume = new CountDownLatch(1);
        var writes = new AtomicInteger();
        Channel channel = null;
        try (var peer = new ServerSocket(0, 1, java.net.InetAddress.getLoopbackAddress())) {
            channel = new Bootstrap().group(loops).channel(NioSocketChannel.class).handler(new ChannelOutboundHandlerAdapter() {
                @Override public void write(final ChannelHandlerContext ctx, final Object message, final ChannelPromise promise) {
                    writes.incrementAndGet(); io.netty.util.ReferenceCountUtil.release(message); promise.setSuccess();
                }
            }).connect(peer.getLocalSocketAddress()).sync().channel();
            try (var socket = peer.accept()) {
                var policy = policy();
                var outbound = new NettyOutbound(channel, new ZeroBinaryFrameCodec(), options(), policy);
                channel.eventLoop().execute(() -> {
                    entered.countDown();
                    try { assertTrue(resume.await(5, TimeUnit.SECONDS)); }
                    catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new IllegalStateException(failure); }
                });
                assertTrue(entered.await(5, TimeUnit.SECONDS));
                var sent = outbound.send(frame()).toCompletableFuture();
                assertTrue(policy.pendingBytes() > 0);
                Thread.sleep(150); assertFalse(sent.isDone()); resume.countDown();
                sent.handle((value, failure) -> null).get(5, TimeUnit.SECONDS);
                assertCode(sent, NetErrorCode.WRITE_TIMEOUT);
                assertEquals(0, writes.get()); assertEquals(0, policy.pendingBytes());
                assertTrue(channel.closeFuture().await(5, TimeUnit.SECONDS));
                socket.setSoTimeout(5000); assertEquals(-1, socket.getInputStream().read());
            }
        } finally {
            resume.countDown();
            if (channel != null) channel.close().syncUninterruptibly();
            loops.shutdownGracefully(0, 1, TimeUnit.SECONDS).syncUninterruptibly();
        }
    }

    private static Object invoke(final Object target, final Method method, final Object[] args) throws Throwable {
        try { return method.invoke(target, args); }
        catch (InvocationTargetException failure) { throw failure.getCause(); }
    }
    private static void assertCode(final CompletableFuture<Void> stage, final NetErrorCode code) {
        var failure = assertThrows(CompletionException.class, stage::join);
        assertEquals(code, ((ZeroException) failure.getCause()).errorCode());
    }
    /** 保留真实promise，消息在测试边界已释放；关闭不伪造promise完成。 */
    private static final class HoldingWrites extends ChannelOutboundHandlerAdapter {
        private final List<ChannelPromise> promises = new ArrayList<>();
        @Override public void write(final ChannelHandlerContext ctx, final Object message, final ChannelPromise promise) {
            io.netty.util.ReferenceCountUtil.release(message); promises.add(promise);
        }
        private void complete() { promises.forEach(value -> value.trySuccess()); }
    }
}
