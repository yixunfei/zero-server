package group.zn.zero.net.netty;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import io.netty.bootstrap.ServerBootstrap;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelInitializer;
import io.netty.channel.ChannelOption;
import io.netty.channel.ChannelOutboundHandlerAdapter;
import io.netty.channel.ChannelPromise;
import io.netty.channel.embedded.EmbeddedChannel;
import io.netty.channel.socket.SocketChannel;
import io.netty.channel.socket.nio.NioServerSocketChannel;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.BooleanSupplier;
import org.junit.jupiter.api.Test;

/** 单槽父级准入和生命周期交汇，真实 NIO 与受控关闭分别标明。 @author zn */
class NettyAcceptGateTest {
    /** 一组明确拥有的本地资源。 */
    private static final ServerOptions OPTIONS = ServerOptions.tcp("127.0.0.1", 0).withIoThreads(1, 1);

    @Test void rejectedRealSocketKeepsTemporarySlotUntilActualCloseAndThenResumes() throws Exception {
        var budget = new NettyConnectionAdmission(1, 1);
        var delayed = new DelayedClose();
        var initialized = new AtomicInteger();
        var sockets = new ArrayList<Socket>();
        try (var io = NettyIoResources.open(OPTIONS)) {
            var resources = new NettyServerResources(OPTIONS, io, 1000, budget);
            try {
                var bootstrap = bootstrap(resources, new ChannelInitializer<SocketChannel>() {
                    @Override protected void initChannel(final SocketChannel channel) {
                        if (initialized.incrementAndGet() == 2) channel.pipeline().addLast(delayed);
                        NettyAcceptedChannel.initialize(channel);
                    }
                });
                var parent = resources.bind(bootstrap.bind("127.0.0.1", 0));
                int port = ((InetSocketAddress) parent.localAddress()).getPort();
                sockets.add(new Socket("127.0.0.1", port));
                await(() -> budget.snapshot().admitted() == 1);
                sockets.add(new Socket("127.0.0.1", port));
                assertTrue(delayed.started.await(3, TimeUnit.SECONDS));
                assertEquals(1, budget.snapshot().temporary());
                for (int i = 0; i < 8; i++) sockets.add(new Socket("127.0.0.1", port));
                parent.eventLoop().submit(() -> { }).get(3, TimeUnit.SECONDS);
                io.workers().submit(() -> { }).get(3, TimeUnit.SECONDS);
                assertEquals(2, initialized.get(), "a pending rejected close must prevent another parent read");
                assertEquals(2, budget.snapshot().admitted() + budget.snapshot().temporary());
                delayed.finish();
                await(() -> initialized.get() == sockets.size() && budget.snapshot().temporary() == 0);
                assertEquals(1, budget.snapshot().admitted());
                for (int i = 1; i < sockets.size(); i++) {
                    sockets.get(i).setSoTimeout(3000);
                    assertEquals(-1, sockets.get(i).getInputStream().read());
                }
            } finally {
                delayed.finish();
                for (var socket : sockets) socket.close();
                resources.close();
            }
            assertEquals(0, budget.snapshot().admitted());
            assertEquals(0, budget.snapshot().temporary());
            assertFalse(io.snapshot().closing());
        }
    }

    @Test void registeredLateChildMustCloseAfterTheOldCloseSnapshotBeforeTermination() throws Exception {
        try (var io = NettyIoResources.open(OPTIONS)) {
            var resources = new NettyServerResources(OPTIONS, io, 40);
            var parentClose = new DelayedClose();
            var childClose = new DelayedClose();
            var parent = new EmbeddedChannel(parentClose);
            var late = new EmbeddedChannel(childClose);
            try {
                resources.bind(parent.newSucceededFuture());
                assertThrows(ZeroException.class, resources::close);
                resources.track(late); // 模拟 close 请求之后、parent 尚未静止的已 accepted 交接。
                assertTrue(childClose.started.await(3, TimeUnit.SECONDS));
                parentClose.finish(); parent.runPendingTasks();
                assertFalse(resources.termination().isDone());
                childClose.finish(); late.runPendingTasks();
                resources.termination().get(3, TimeUnit.SECONDS);
                assertFalse(io.snapshot().closing());
            } finally {
                parentClose.finish(); childClose.finish();
                parent.runPendingTasks(); late.runPendingTasks();
                resources.close();
                parent.finishAndReleaseAll(); late.finishAndReleaseAll();
            }
        }
    }

    @Test void workerQueuedBeforeStopCannotCreateAnUntrackedChildAfterParentStops() throws Exception {
        var budget = new NettyConnectionAdmission(1, 1);
        var releaseWorker = new CountDownLatch(1);
        var workerEntered = new CountDownLatch(1);
        var userInitialized = new AtomicInteger();
        try (var io = NettyIoResources.open(OPTIONS)) {
            var resources = new NettyServerResources(OPTIONS, io, 40, budget);
            try {
                var parent = resources.bind(bootstrap(resources, new ChannelInitializer<SocketChannel>() {
                    @Override protected void initChannel(final SocketChannel channel) {
                        if (NettyAcceptedChannel.initialize(channel)) userInitialized.incrementAndGet();
                    }
                }).bind("127.0.0.1", 0));
                io.workers().submit(() -> {
                    workerEntered.countDown();
                    try { assertTrue(releaseWorker.await(3, TimeUnit.SECONDS)); }
                    catch (InterruptedException failure) { throw new AssertionError(failure); }
                });
                assertTrue(workerEntered.await(3, TimeUnit.SECONDS));
                try (var socket = new Socket("127.0.0.1", ((InetSocketAddress) parent.localAddress()).getPort())) {
                    await(() -> budget.snapshot().admitted() == 1);
                    resources.stopAccepting().get(3, TimeUnit.SECONDS);
                    assertThrows(ZeroException.class, resources::close);
                    assertFalse(resources.termination().isDone());
                    assertEquals(1, budget.snapshot().admitted());
                    releaseWorker.countDown();
                    resources.termination().get(3, TimeUnit.SECONDS);
                    assertEquals(0, userInitialized.get());
                    socket.setSoTimeout(3000);
                    assertEquals(-1, socket.getInputStream().read());
                }
            } finally { releaseWorker.countDown(); resources.close(); }
        }
    }

    @Test void standardAcceptorRegistrationFailureClosesAndSettlesItsUnregisteredSocket() throws Exception {
        var budget = new NettyConnectionAdmission(1, 1);
        var initialized = new AtomicInteger();
        try (var io = NettyIoResources.open(OPTIONS)) {
            var resources = new NettyServerResources(OPTIONS, io, 1000, budget);
            var rejectedWorkers = (io.netty.channel.EventLoopGroup) java.lang.reflect.Proxy.newProxyInstance(
                    getClass().getClassLoader(), new Class<?>[]{io.netty.channel.EventLoopGroup.class}, (proxy, method, args) -> {
                        if (method.getName().equals("register")) throw new IllegalStateException("controlled registration rejection");
                        try { return method.invoke(io.workers(), args); }
                        catch (java.lang.reflect.InvocationTargetException failure) { throw failure.getCause(); }
                    });
            try {
                var parent = resources.bind(new ServerBootstrap().group(io.boss(), rejectedWorkers)
                        .channel(NioServerSocketChannel.class).option(ChannelOption.AUTO_READ, false)
                        .option(ChannelOption.MAX_MESSAGES_PER_READ, 1).handler(resources.acceptGate())
                        .childHandler(new ChannelInitializer<SocketChannel>() {
                            @Override protected void initChannel(final SocketChannel channel) {
                                initialized.incrementAndGet();
                                NettyAcceptedChannel.initialize(channel);
                            }
                        }).bind("127.0.0.1", 0));
                try (var socket = new Socket("127.0.0.1", ((InetSocketAddress) parent.localAddress()).getPort())) {
                    socket.setSoTimeout(3000);
                    assertEquals(-1, socket.getInputStream().read());
                    await(() -> budget.snapshot().listeners() == 0);
                    assertEquals(0, initialized.get());
                    assertEquals(0, budget.snapshot().admitted());
                    assertEquals(0, budget.snapshot().temporary());
                    assertThrows(ZeroException.class, resources::close);
                    assertTrue(resources.termination().isCompletedExceptionally());
                    assertFalse(io.snapshot().closing());
                }
            } finally {
                try { resources.close(); }
                catch (ZeroException expected) { assertTrue(resources.termination().isCompletedExceptionally()); }
            }
        }
    }

    @Test void pendingTerminationRejectsRestartWithoutReplacingItsOwner() throws Exception {
        var server = new NettyTcpServer(OPTIONS, new ZeroBinaryFrameCodec(),
                (connection, frame) -> CompletableFuture.completedFuture(List.of(frame)), new ConnectionListener() { },
                Runnable::run, null, null, null, TcpAdmissionOptions.defaults(), 40);
        var releaseWorker = new CountDownLatch(1);
        var entered = new CountDownLatch(1);
        try {
            server.start();
            var field = NettyTcpServer.class.getDeclaredField("resources"); field.setAccessible(true);
            var previous = (NettyServerResources) field.get(server);
            previous.io().workers().submit(() -> {
                entered.countDown();
                try { assertTrue(releaseWorker.await(3, TimeUnit.SECONDS)); }
                catch (InterruptedException failure) { throw new AssertionError(failure); }
            });
            assertTrue(entered.await(3, TimeUnit.SECONDS));
            assertThrows(ZeroException.class, server::stop);
            assertFalse(server.termination().toCompletableFuture().isDone());
            assertThrows(ZeroException.class, server::start);
            assertTrue(previous == field.get(server));
            releaseWorker.countDown();
            server.termination().toCompletableFuture().get(3, TimeUnit.SECONDS);
            server.stop();
            server.start();
            assertFalse(previous == field.get(server));
        } finally { releaseWorker.countDown(); server.stop(); }
    }

    private static ServerBootstrap bootstrap(final NettyServerResources resources,
            final ChannelInitializer<SocketChannel> child) {
        return new ServerBootstrap().group(resources.io().boss(), resources.io().workers())
                .channel(NioServerSocketChannel.class).option(ChannelOption.AUTO_READ, false)
                .option(ChannelOption.MAX_MESSAGES_PER_READ, 1).handler(resources.acceptGate()).childHandler(child);
    }
    private static void await(final BooleanSupplier condition) throws Exception {
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(3);
        while (!condition.getAsBoolean() && System.nanoTime() < deadline) Thread.sleep(5);
        assertTrue(condition.getAsBoolean(), "expected real resource state within three seconds");
    }

    /** 持有真实 pipeline close promise；只由测试显式解门，不把观察取消当完成。 */
    private static final class DelayedClose extends ChannelOutboundHandlerAdapter {
        /** 关闭请求已经到达。 */
        private final CountDownLatch started = new CountDownLatch(1);
        /** 安全发布 worker 的续段。 */
        private volatile ChannelHandlerContext context;
        /** 原始关闭 promise。 */
        private volatile ChannelPromise promise;
        @Override public void close(final ChannelHandlerContext ctx, final ChannelPromise result) {
            context = ctx; promise = result; started.countDown();
        }
        void finish() {
            var current = context;
            var result = promise;
            if (current != null && result != null && !result.isDone()) current.executor().execute(() -> current.close(result));
        }
    }
}
