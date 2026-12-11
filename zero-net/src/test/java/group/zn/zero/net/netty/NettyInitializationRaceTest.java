package group.zn.zero.net.netty;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import io.netty.bootstrap.ServerBootstrap;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelInitializer;
import io.netty.channel.ChannelOption;
import io.netty.channel.ChannelOutboundHandlerAdapter;
import io.netty.channel.ChannelPromise;
import io.netty.channel.socket.SocketChannel;
import io.netty.channel.socket.nio.NioServerSocketChannel;
import io.netty.channel.socket.nio.NioSocketChannel;
import java.net.InetSocketAddress;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;

/** 初始化绝对时刻、真实 closeFuture 与注册收敛的交汇；所有 executor 都显式拥有。 @author zn */
class NettyInitializationRaceTest {
    @Test void expiryBeforeEventLoopAssignmentDoesNotHideAnActualRegistrationFailure() throws Exception {
        try (var io = NettyIoResources.open(NettyInitializationDeadlineTest.TCP)) {
            var resources = new NettyServerResources(NettyInitializationDeadlineTest.TCP, io, 1000);
            var socket = new FailingRegistrationSocket();
            var record = resources.accepted(socket, null, () -> { });
            record.admitted(true);
            record.startInitialization(NettyInitializationDeadlineTest.application(1), io.boss().next());
            try {
                io.boss().schedule(() -> { }, 20, TimeUnit.MILLISECONDS).get(3, TimeUnit.SECONDS);
                assertFalse(record.initializationTimerPending());
                assertTrue(socket.isOpen(), "no event loop exists yet; expiry has not faked a close");
                var registration = io.workers().register(socket);
                record.finishHandoff();
                assertTrue(registration.await(3, TimeUnit.SECONDS));
                assertFalse(registration.isSuccess());
                io.workers().submit(() -> { }).get(3, TimeUnit.SECONDS);
                assertTrue(resources.acceptSealed());
                assertFalse(socket.isOpen());
                assertThrows(group.zn.zero.core.error.ZeroException.class, resources::close);
            } finally {
                socket.close().sync();
                assertThrows(group.zn.zero.core.error.ZeroException.class, resources::close);
            }
        }
    }

    @Test void forceClosedUnregisteredSocketStillCancelsItsInitializationTimerAndReportsRegistrationFailure() {
        try (var io = NettyIoResources.open(NettyInitializationDeadlineTest.TCP)) {
            var resources = new NettyServerResources(NettyInitializationDeadlineTest.TCP, io, 1000);
            var socket = new NioSocketChannel();
            var record = resources.accepted(socket, null, () -> { });
            record.admitted(true);
            record.startInitialization(NettyInitializationDeadlineTest.application(300000), io.boss().next());
            assertTrue(record.initializationTimerPending());
            try {
                socket.unsafe().closeForcibly();
                assertFalse(socket.closeFuture().isDone());
                record.finishHandoff();
                assertTrue(socket.closeFuture().isDone());
                assertFalse(socket.isOpen());
                assertFalse(record.initializationTimerPending());
                assertTrue(resources.acceptSealed());
                assertThrows(group.zn.zero.core.error.ZeroException.class, resources::close);
                assertTrue(resources.termination().isCompletedExceptionally());
            } finally {
                socket.unsafe().closeForcibly();
                assertThrows(group.zn.zero.core.error.ZeroException.class, resources::close);
            }
        }
    }

    @Test void expiredAcceptedSocketCannotOpenAfterDelayedWorkerRegistration() throws Exception {
        var budget = new NettyConnectionAdmission(1, 1);
        var entered = new CountDownLatch(1);
        var release = new CountDownLatch(1);
        var opened = new AtomicInteger();
        try (var io = NettyIoResources.open(NettyInitializationDeadlineTest.TCP)) {
            var tcp = NettyInitializationDeadlineTest.tcp(io, budget, NettyInitializationDeadlineTest.application(100),
                    NettyInitializationDeadlineTest.echo(), new group.zn.zero.net.ConnectionListener() {
                        @Override public void onOpen(final group.zn.zero.net.IConnection connection) { opened.incrementAndGet(); }
                    }, Runnable::run);
            try {
                tcp.start();
                io.workers().submit(() -> hold(entered, release));
                assertTrue(entered.await(3, TimeUnit.SECONDS));
                try (var socket = NettyInitializationDeadlineTest.connect(tcp.boundPort())) {
                    NettyInitializationDeadlineTest.await(() -> budget.snapshot().admitted() == 1);
                    io.boss().schedule(() -> { }, 160, TimeUnit.MILLISECONDS).get(3, TimeUnit.SECONDS);
                    assertEquals(1, budget.snapshot().admitted(), "expiry cannot release an unclosed accepted socket");
                    release.countDown();
                    NettyInitializationDeadlineTest.eof(socket);
                    NettyInitializationDeadlineTest.await(() -> budget.snapshot().admitted() == 0);
                    assertEquals(0, opened.get());
                }
            } finally { release.countDown(); tcp.stop(); }
            tcp.termination().toCompletableFuture().get(3, TimeUnit.SECONDS);
            assertFalse(io.snapshot().closing());
        }
    }

    @Test void absoluteDeadlineRejectsLateInitializationEvenWhenParentTimerHasNotRun() throws Exception {
        var parentEntered = new CountDownLatch(1);
        var parentRelease = new CountDownLatch(1);
        var workerEntered = new CountDownLatch(1);
        var workerRelease = new CountDownLatch(1);
        var initialized = new AtomicInteger();
        var socket = new NioSocketChannel();
        try (var io = NettyIoResources.open(NettyInitializationDeadlineTest.TCP)) {
            var resources = new NettyServerResources(NettyInitializationDeadlineTest.TCP, io, 1000);
            var record = resources.accepted(socket, null, () -> { });
            record.admitted(true);
            socket.pipeline().addLast(new ChannelInitializer<NioSocketChannel>() {
                @Override protected void initChannel(final NioSocketChannel channel) {
                    if (NettyAcceptedChannel.initialize(channel)) initialized.incrementAndGet();
                }
            });
            try {
                io.boss().submit(() -> hold(parentEntered, parentRelease));
                io.workers().submit(() -> hold(workerEntered, workerRelease));
                assertTrue(parentEntered.await(3, TimeUnit.SECONDS));
                assertTrue(workerEntered.await(3, TimeUnit.SECONDS));
                record.startInitialization(NettyInitializationDeadlineTest.application(80), io.boss().next());
                var registration = io.workers().register(socket);
                record.finishHandoff();
                // 有意越过被测运行期限，两个调度器仍被持有；不是延长测试观察上限。
                Thread.sleep(130);
                assertTrue(record.initializationTimerPending());
                workerRelease.countDown();
                assertTrue(registration.await(3, TimeUnit.SECONDS));
                assertTrue(socket.closeFuture().await(3, TimeUnit.SECONDS));
                assertEquals(0, initialized.get());
                assertFalse(record.initializationTimerPending());
                assertFalse(NettyAcceptedChannel.completeInitialization(socket));
                assertFalse(resources.acceptSealed(), "ordinary deadline expiry is not a registration failure");
            } finally {
                workerRelease.countDown(); parentRelease.countDown();
                socket.close().sync(); resources.close();
            }
            assertFalse(resources.termination().isCompletedExceptionally());
        }
    }

    @Test void expiryRetainsAdmissionUntilTheRealClosePromiseAndFutureFinish() throws Exception {
        var budget = new NettyConnectionAdmission(1, 1);
        var heldClose = new HeldClose();
        try (var io = NettyIoResources.open(NettyInitializationDeadlineTest.TCP)) {
            var resources = new NettyServerResources(NettyInitializationDeadlineTest.TCP, io, 1000, budget);
            try {
                var listener = resources.bind(new ServerBootstrap().group(io.boss(), io.workers())
                        .channel(NioServerSocketChannel.class).option(ChannelOption.AUTO_READ, false)
                        .option(ChannelOption.MAX_MESSAGES_PER_READ, 1)
                        .handler(resources.acceptGate(NettyInitializationDeadlineTest.application(100)))
                        .childHandler(new ChannelInitializer<SocketChannel>() {
                            @Override protected void initChannel(final SocketChannel channel) {
                                if (NettyAcceptedChannel.initialize(channel)) channel.pipeline().addLast(heldClose);
                            }
                        }).bind("127.0.0.1", 0));
                try (var socket = NettyInitializationDeadlineTest.connect(((InetSocketAddress) listener.localAddress()).getPort())) {
                    assertTrue(heldClose.started.await(3, TimeUnit.SECONDS));
                    assertEquals(1, budget.snapshot().admitted());
                    assertFalse(heldClose.context.get().channel().closeFuture().isDone());
                    heldClose.finish();
                    NettyInitializationDeadlineTest.eof(socket);
                    NettyInitializationDeadlineTest.await(() -> budget.snapshot().admitted() == 0);
                }
            } finally { heldClose.finish(); resources.close(); }
            assertFalse(resources.termination().isCompletedExceptionally());
            assertFalse(io.snapshot().closing());
        }
    }

    @Test void successfulConfirmationAndEarlyCloseBothCancelTheirActualParentTimers() throws Exception {
        try (var io = NettyIoResources.open(NettyInitializationDeadlineTest.TCP)) {
            for (boolean confirm : new boolean[]{true, false}) {
                var resources = new NettyServerResources(NettyInitializationDeadlineTest.TCP, io, 1000);
                var socket = new NioSocketChannel();
                var record = resources.accepted(socket, null, () -> { });
                record.admitted(true);
                record.startInitialization(NettyInitializationDeadlineTest.application(300000), io.boss().next());
                socket.pipeline().addLast(new ChannelInitializer<NioSocketChannel>() {
                    @Override protected void initChannel(final NioSocketChannel channel) { NettyAcceptedChannel.initialize(channel); }
                });
                try {
                    io.workers().register(socket).sync(); record.finishHandoff();
                    assertTrue(record.initializationTimerPending());
                    if (confirm) {
                        assertTrue(NettyAcceptedChannel.completeInitialization(socket));
                        assertTrue(NettyAcceptedChannel.completeInitialization(socket));
                    } else record.requestClose();
                    assertFalse(record.initializationTimerPending());
                    record.requestClose();
                    assertTrue(socket.closeFuture().await(3, TimeUnit.SECONDS));
                    assertFalse(NettyAcceptedChannel.completeInitialization(socket));
                } finally { socket.close().sync(); resources.close(); }
            }
        }
    }

    private static void hold(final CountDownLatch entered, final CountDownLatch release) {
        entered.countDown();
        try { assertTrue(release.await(3, TimeUnit.SECONDS)); }
        catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new AssertionError(failure); }
    }

    /** 真 NIO socket 的精确注册失败，区别于初始化期限主动发起的关闭。 */
    private static final class FailingRegistrationSocket extends NioSocketChannel {
        @Override protected void doRegister(final ChannelPromise promise) {
            promise.setFailure(new IllegalStateException("controlled registration failure after expiry"));
        }
    }

    /** 控制真实 NIO channel 的 close 转发；不伪完成 closeFuture。 */
    private static final class HeldClose extends ChannelOutboundHandlerAdapter {
        private final CountDownLatch started = new CountDownLatch(1);
        private final AtomicReference<ChannelHandlerContext> context = new AtomicReference<>();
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
