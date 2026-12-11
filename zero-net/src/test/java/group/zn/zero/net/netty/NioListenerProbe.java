package group.zn.zero.net.netty;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import io.netty.channel.Channel;
import io.netty.channel.SingleThreadEventLoop;
import java.net.InetSocketAddress;
import java.util.concurrent.TimeUnit;

/** 验证本次测试实际监听通道的关闭，避开操作系统对临时端口的再分配和 TIME_WAIT。 */
final class NioListenerProbe {
    private NioListenerProbe() { }

    static Channel capture(final NettyIoResources io, final int port) throws Exception {
        var loop = (SingleThreadEventLoop) io.boss().next();
        return loop.submit(() -> {
            var channels = loop.registeredChannelsIterator();
            while (channels.hasNext()) {
                var channel = channels.next();
                if (channel.localAddress() instanceof InetSocketAddress address && address.getPort() == port) return channel;
            }
            throw new AssertionError("active listener missing");
        }).get(3, TimeUnit.SECONDS);
    }

    static void assertClosed(final Channel listener) {
        assertTrue(listener.closeFuture().isSuccess());
        assertFalse(listener.isOpen());
        assertFalse(listener.isActive());
    }
}
