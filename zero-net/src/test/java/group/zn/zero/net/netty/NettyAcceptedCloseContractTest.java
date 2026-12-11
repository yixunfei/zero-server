package group.zn.zero.net.netty;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ServerOptions;
import io.netty.channel.ChannelInitializer;
import io.netty.channel.ChannelPromise;
import io.netty.channel.DefaultChannelPromise;
import io.netty.channel.nio.NioEventLoopGroup;
import io.netty.channel.socket.nio.NioSocketChannel;
import io.netty.util.concurrent.ImmediateEventExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.CountDownLatch;
import org.junit.jupiter.api.Test;

/** 锁定 Netty 的真实 socket 关闭/注册信号；不绑定端口。 @author zn */
class NettyAcceptedCloseContractTest {
    @Test void alreadyClosedUnregisteredSocketCanFinishNormalCloseWithoutEarlyListeners() {
        var channel = new NioSocketChannel();
        try {
            channel.unsafe().closeForcibly();
            assertFalse(channel.isOpen());
            assertFalse(channel.isRegistered());
            assertFalse(channel.closeFuture().isDone());
            var close = new DefaultChannelPromise(channel, ImmediateEventExecutor.INSTANCE);
            channel.unsafe().close(close);
            assertTrue(close.isSuccess());
            assertTrue(channel.closeFuture().isDone());
            assertFalse(channel.isOpen());
        } finally { channel.unsafe().closeForcibly(); }
    }

    @Test void rejectedRegistrationCompletesRealCloseEvenWhenWorkerCannotNotifyListeners() throws Exception {
        var workers = new NioEventLoopGroup(1);
        workers.shutdownGracefully(0, 1, TimeUnit.SECONDS).sync();
        var channel = new NioSocketChannel();
        try {
            var registration = workers.register(channel);
            assertTrue(registration.isDone());
            assertFalse(registration.isSuccess());
            assertTrue(channel.closeFuture().isDone());
            assertFalse(channel.isOpen());
        } finally { channel.unsafe().closeForcibly(); }
    }

    @Test void initializerFailureClosesAfterEventLoopAssignment() throws Exception {
        var workers = new NioEventLoopGroup(1);
        var channel = new NioSocketChannel();
        channel.pipeline().addLast(new ChannelInitializer<NioSocketChannel>() {
            @Override protected void initChannel(final NioSocketChannel child) {
                throw new IllegalArgumentException("controlled initializer failure");
            }
        });
        try {
            workers.register(channel).sync();
            assertTrue(channel.closeFuture().await(3, TimeUnit.SECONDS));
            assertFalse(channel.isOpen());
        } finally {
            channel.close().sync();
            workers.shutdownGracefully(0, 1, TimeUnit.SECONDS).sync();
        }
    }

    @Test void lateRegistrationFailureIsReportedBeforeOwnedRecordCanDisappear() throws Exception {
        var releaseWorker = new CountDownLatch(1);
        var entered = new CountDownLatch(1);
        var channel = new FailingRegistrationSocket();
        try (var io = NettyIoResources.open(ServerOptions.tcp("127.0.0.1", 0).withIoThreads(1, 1))) {
            var resources = new NettyServerResources(ServerOptions.tcp("127.0.0.1", 0).withIoThreads(1, 1), io, 1000);
            var record = resources.accepted(channel, null, () -> { });
            record.admitted(true);
            io.workers().submit(() -> {
                entered.countDown();
                try { assertTrue(releaseWorker.await(3, TimeUnit.SECONDS)); }
                catch (InterruptedException failure) { throw new AssertionError(failure); }
            });
            try {
                assertTrue(entered.await(3, TimeUnit.SECONDS));
                var registration = io.workers().register(channel);
                record.finishHandoff();
                assertFalse(channel.closeFuture().isDone());
                assertFalse(resources.acceptSealed());
                releaseWorker.countDown();
                assertTrue(registration.await(3, TimeUnit.SECONDS));
                assertFalse(registration.isSuccess());
                io.workers().submit(() -> { }).get(3, TimeUnit.SECONDS);
                assertTrue(resources.acceptSealed());
                assertThrows(ZeroException.class, resources::close);
                assertTrue(resources.termination().isCompletedExceptionally());
                assertFalse(channel.isOpen());
                assertFalse(io.snapshot().closing());
            } finally {
                releaseWorker.countDown();
                channel.close().sync();
                try { resources.close(); }
                catch (ZeroException expected) { assertTrue(resources.termination().isCompletedExceptionally()); }
            }
        }
    }

    /** 真实 NIO socket，在 worker 的 doRegister 阶段精确失败，无 mock close future。 */
    private static final class FailingRegistrationSocket extends NioSocketChannel {
        @Override protected void doRegister(final ChannelPromise promise) {
            promise.setFailure(new IllegalStateException("controlled asynchronous registration failure"));
        }
    }
}
