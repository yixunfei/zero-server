package group.zn.zero.net.netty;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import io.netty.channel.ChannelFuture;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelOutboundHandlerAdapter;
import io.netty.channel.ChannelPromise;
import io.netty.channel.DefaultChannelPromise;
import io.netty.channel.embedded.EmbeddedChannel;
import io.netty.util.concurrent.Future;
import io.netty.util.concurrent.GenericFutureListener;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;

/** 关闭期限实际生效、真实终止信号和资源归属测试；等待门仅属于测试。 @author zn */
class NettyCloseBudgetTest {
    /** 单线程真实 NIO 资源；随机端口不依赖外部服务。 */
    private static final ServerOptions OPTIONS = ServerOptions.tcp("127.0.0.1", 0).withIoThreads(1, 1);
    /** 短运行参数；测试观察期限仍有独立上限。 */
    private static final long CLOSE_MILLIS = 40;

    @Test void invalidBudgetsFailBeforeOpeningResourcesAndOldApisKeepFiveSeconds() {
        for (long invalid : new long[]{-1, 0, 300001, Long.MAX_VALUE}) {
            assertThrows(IllegalArgumentException.class, () -> NettyIoResources.open(OPTIONS, invalid));
            assertThrows(IllegalArgumentException.class, () -> tcp(null, invalid));
            assertThrows(IllegalArgumentException.class, () -> websocket(null, invalid));
            assertThrows(IllegalArgumentException.class, () -> http(null, invalid));
            assertThrows(IllegalArgumentException.class, () -> new NettyServerResources(OPTIONS, null, invalid));
        }
        try (var io = NettyIoResources.open(OPTIONS)) {
            assertEquals(5000, io.closeMillis());
            var tcp = new NettyTcpServer(OPTIONS, (connection, frame) ->
                    CompletableFuture.completedFuture(List.of()), Runnable::run);
            var websocket = new NettyWebSocketServer(ServerOptions.websocket("127.0.0.1", 0), "/state",
                    new ZeroBinaryFrameCodec(), (connection, frame) -> CompletableFuture.completedFuture(List.of()),
                    new ConnectionListener() { }, Runnable::run);
            assertEquals(5000, tcp.closeMillis());
            assertEquals(5000, websocket.closeMillis());
            assertTrue(tcp.termination().toCompletableFuture().isDone());
            assertTrue(websocket.termination().toCompletableFuture().isDone());
            var http = new NettyHttpServer(ServerOptions.http("127.0.0.1", 0),
                    request -> CompletableFuture.completedFuture(group.zn.zero.net.http.HttpResponse.text(200, "ok")),
                    Runnable::run);
            assertEquals(5000, http.closeMillis());
            assertTrue(http.termination().toCompletableFuture().isDone());
        }
    }

    @Test void ioCloseHonorsBudgetAndInterruptionWithoutClaimingActualTermination() throws Exception {
        var io = NettyIoResources.open(OPTIONS, CLOSE_MILLIS);
        var gate = blockWorker(io);
        try {
            Thread.currentThread().interrupt();
            assertShortFailure(io::close);
            assertTrue(Thread.currentThread().isInterrupted());
            assertTrue(io.boss().isShuttingDown());
            assertTrue(io.workers().isShuttingDown());
            assertFalse(io.termination().toCompletableFuture().isDone());
            io.termination().toCompletableFuture().cancel(true);
            assertFalse(io.termination().toCompletableFuture().isDone());
        } finally {
            Thread.interrupted();
            gate.countDown();
            io.termination().toCompletableFuture().get(3, TimeUnit.SECONDS);
            io.close();
        }
    }

    @Test void tcpUsesOneTotalDeadlineAndReportsActualOwnedTermination() throws Exception {
        var server = tcp(null, CLOSE_MILLIS);
        server.start();
        var io = resources(server).io();
        var gate = blockWorker(io);
        try {
            assertShortFailure(server::stop);
            assertTrue(io.snapshot().closing());
            assertFalse(server.termination().toCompletableFuture().isDone());
            server.termination().toCompletableFuture().cancel(true);
            assertFalse(server.termination().toCompletableFuture().isDone());
        } finally {
            gate.countDown();
            server.termination().toCompletableFuture().get(3, TimeUnit.SECONDS);
            server.stop();
        }
        assertTrue(io.snapshot().terminated());
    }

    @Test void httpUsesConfiguredDeadlineAndPreservesBorrowedOwner() throws Exception {
        var server = http(null, CLOSE_MILLIS);
        server.start();
        var io = resources(server).io();
        var gate = blockWorker(io);
        try {
            assertEquals(CLOSE_MILLIS, server.closeMillis());
            assertShortFailure(server::stop);
            assertFalse(server.termination().toCompletableFuture().isDone());
            server.termination().toCompletableFuture().cancel(true);
            assertFalse(server.termination().toCompletableFuture().isDone());
        } finally {
            gate.countDown();
            server.termination().toCompletableFuture().get(3, TimeUnit.SECONDS);
            server.stop();
        }
        try (var shared = NettyIoResources.open(OPTIONS, 1000)) {
            var borrowed = http(shared, CLOSE_MILLIS);
            try {
                borrowed.start();
                shared.workers().submit(borrowed::stop).get(3, TimeUnit.SECONDS);
                borrowed.termination().toCompletableFuture().get(3, TimeUnit.SECONDS);
                assertFalse(shared.snapshot().closing());
            } finally { borrowed.stop(); }
        }
    }

    @Test void websocketUsesConfiguredDeadlineAndIoThreadStopDoesNotSelfWait() throws Exception {
        var server = websocket(null, CLOSE_MILLIS);
        server.start();
        var io = resources(server).io();
        var gate = blockWorker(io);
        try {
            assertShortFailure(server::stop);
            assertFalse(server.termination().toCompletableFuture().isDone());
        } finally {
            gate.countDown();
            server.termination().toCompletableFuture().get(3, TimeUnit.SECONDS);
            server.stop();
        }
        try (var shared = NettyIoResources.open(OPTIONS, 1000)) {
            var borrowed = websocket(shared, CLOSE_MILLIS);
            try {
                borrowed.start();
                shared.workers().submit(borrowed::stop).get(3, TimeUnit.SECONDS);
                borrowed.termination().toCompletableFuture().get(3, TimeUnit.SECONDS);
                assertFalse(shared.snapshot().closing());
            } finally { borrowed.stop(); }
        }
    }

    @Test void channelTimeoutStillInitiatesAllOwnedGroupShutdowns() throws Exception {
        var resources = new NettyServerResources(OPTIONS, null, CLOSE_MILLIS);
        var delayed = new DelayedClose();
        var channel = new EmbeddedChannel(delayed);
        resources.track(channel);
        try {
            assertShortFailure(resources::close);
            assertTrue(resources.io().boss().isShuttingDown());
            assertTrue(resources.io().workers().isShuttingDown());
            assertFalse(resources.termination().isDone());
            resources.io().termination().toCompletableFuture().get(3, TimeUnit.SECONDS);
        } finally {
            delayed.finish();
            resources.termination().get(3, TimeUnit.SECONDS);
            resources.close();
            channel.finishAndReleaseAll();
        }
    }

    @Test void channelTimeoutNeverClosesBorrowedGroupsAndLateCloseCompletesSignal() throws Exception {
        try (var io = NettyIoResources.open(OPTIONS, 1000)) {
            var resources = new NettyServerResources(OPTIONS, io, CLOSE_MILLIS);
            var delayed = new DelayedClose();
            var channel = new EmbeddedChannel(delayed);
            resources.track(channel);
            try {
                assertShortFailure(resources::close);
                assertFalse(io.snapshot().closing());
                assertFalse(resources.termination().isDone());
            } finally {
                delayed.finish();
                resources.termination().get(3, TimeUnit.SECONDS);
                resources.close();
                channel.finishAndReleaseAll();
            }
            assertFalse(io.snapshot().closing());
        }
    }

    /** EmbeddedChannel 可在 close 返回之前完成关闭，此后自有事件循环也可能已经退出。 */
    @Test void observesListenerBeforeSynchronousCloseCanShutDownIo() throws Exception {
        var resources = new NettyServerResources(OPTIONS, null, 3000);
        var listener = new EmbeddedChannel() {
            private boolean registeredWhileOpen;
            private final DefaultChannelPromise observed = new DefaultChannelPromise(this) {
                @Override public ChannelPromise addListener(
                        final GenericFutureListener<? extends Future<? super Void>> callback) {
                    registeredWhileOpen = !isDone();
                    return super.addListener(callback);
                }
            };
            {
                super.closeFuture().addListener(done -> observed.trySuccess());
            }
            @Override public ChannelFuture closeFuture() { return observed; }
        };
        try {
            resources.bind(listener.newSucceededFuture());
            resources.close();
            resources.termination().get(3, TimeUnit.SECONDS);
            assertFalse(listener.isOpen());
            assertTrue(listener.registeredWhileOpen);
        } finally {
            listener.finishAndReleaseAll();
        }
    }

    @Test void unfinishedListenerStillClosesChildrenAndDoesNotPretendToTerminate() throws Exception {
        var resources = new NettyServerResources(OPTIONS, null, CLOSE_MILLIS);
        var listenerClose = new DelayedClose();
        var childClose = new DelayedClose();
        var listener = new EmbeddedChannel(listenerClose);
        var child = new EmbeddedChannel(childClose);
        resources.bind(listener.newSucceededFuture());
        resources.track(child);
        try {
            assertShortFailure(resources::close);
            assertTrue(childClose.requested());
            childClose.finish();
            resources.io().termination().toCompletableFuture().get(3, TimeUnit.SECONDS);
            assertFalse(resources.termination().isDone());
        } finally {
            childClose.finish();
            listenerClose.finish();
            resources.termination().get(3, TimeUnit.SECONDS);
            listener.finishAndReleaseAll();
            child.finishAndReleaseAll();
        }
    }

    @Test void connectionAndIoWaitsShareTheSameDeadline() throws Exception {
        var resources = new NettyServerResources(OPTIONS, null, 300);
        var delayed = new DelayedClose();
        var channel = new EmbeddedChannel(delayed);
        resources.track(channel);
        var gate = blockWorker(resources.io());
        var done = new CompletableFuture<Long>();
        var closer = Thread.ofPlatform().start(() -> {
            long started = System.nanoTime();
            try {
                assertThrows(ZeroException.class, resources::close);
                done.complete(TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - started));
            } catch (Throwable failure) { done.completeExceptionally(failure); }
        });
        try {
            assertTrue(delayed.started.await(3, TimeUnit.SECONDS));
            Thread.sleep(200);
            delayed.finish();
            long elapsed = done.get(3, TimeUnit.SECONDS);
            assertTrue(elapsed >= 295, "must wait the total budget");
            assertTrue(elapsed < 430, "must not start a fresh IO wait after channel close: " + elapsed);
            assertFalse(resources.termination().isDone());
        } finally {
            delayed.finish();
            gate.countDown();
            resources.termination().get(3, TimeUnit.SECONDS);
            closer.join(3000);
            assertFalse(closer.isAlive());
            channel.finishAndReleaseAll();
        }
    }

    private static NettyTcpServer tcp(final NettyIoResources io, final long closeMillis) {
        return new NettyTcpServer(OPTIONS, new ZeroBinaryFrameCodec(),
                (connection, frame) -> CompletableFuture.completedFuture(List.of(frame)),
                new ConnectionListener() { }, Runnable::run, null, null, io,
                TcpAdmissionOptions.defaults(), closeMillis);
    }

    private static NettyHttpServer http(final NettyIoResources io, final long closeMillis) {
        return new NettyHttpServer(ServerOptions.http("127.0.0.1", 0).withIoThreads(1, 1),
                request -> CompletableFuture.completedFuture(group.zn.zero.net.http.HttpResponse.text(200, "ok")),
                Runnable::run, group.zn.zero.security.SecurityMetadataVerifier.failClosed(), io,
                java.time.Duration.ofSeconds(3), 256, closeMillis);
    }

    private static NettyWebSocketServer websocket(final NettyIoResources io, final long closeMillis) {
        return new NettyWebSocketServer(ServerOptions.websocket("127.0.0.1", 0).withIoThreads(1, 1), "/state",
                new ZeroBinaryFrameCodec(), (connection, frame) -> CompletableFuture.completedFuture(List.of(frame)),
                new ConnectionListener() { }, Runnable::run, io, closeMillis);
    }

    private static NettyServerResources resources(final Object server) throws Exception {
        var field = server.getClass().getDeclaredField("resources");
        field.setAccessible(true);
        return (NettyServerResources) field.get(server);
    }

    private static CountDownLatch blockWorker(final NettyIoResources io) throws Exception {
        var started = new CountDownLatch(1);
        var gate = new CountDownLatch(1);
        io.workers().submit(() -> {
            started.countDown();
            try { assertTrue(gate.await(3, TimeUnit.SECONDS)); }
            catch (InterruptedException failure) { throw new AssertionError(failure); }
        });
        assertTrue(started.await(3, TimeUnit.SECONDS));
        return gate;
    }

    private static void assertShortFailure(final Runnable close) {
        long start = System.nanoTime();
        var failure = assertThrows(ZeroException.class, close::run);
        long elapsedMillis = TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - start);
        assertEquals(NetErrorCode.STOP_FAILED, failure.errorCode());
        assertTrue(elapsedMillis >= CLOSE_MILLIS - 5, "must actually wait for configured budget");
        assertTrue(elapsedMillis < 1000, "must not retain the old five-second wait: " + elapsedMillis);
    }

    /** 持有真实 channel close promise，模拟关闭回调尚未结束，不把取消当作结束。 */
    private static final class DelayedClose extends ChannelOutboundHandlerAdapter {
        /** 供测试在关闭请求真正到达后控制下一阶段。 */
        private final CountDownLatch started = new CountDownLatch(1);
        /** 实际 pipeline 续段。 */
        private ChannelHandlerContext context;
        /** 尚未结束的关闭 promise。 */
        private ChannelPromise promise;

        @Override public void close(final ChannelHandlerContext current, final ChannelPromise result) {
            context = current;
            promise = result;
            started.countDown();
        }

        boolean requested() { return started.getCount() == 0; }
        void finish() { if (promise != null && !promise.isDone()) context.close(promise); }
    }
}
