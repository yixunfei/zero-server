package group.zn.zero.net.probe;

import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.netty.NettyUdpServer;
import group.zn.zero.net.netty.UdpSessionOptions;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.net.InetSocketAddress;
import java.time.Duration;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;

/** 真实监听的提交预算和地址上下文资源回收；使用短测试空闲期限验证同一实现。 @author zn */
class UdpProbeResourcesTest {
    /** 任务在提交阶段就占名额；第 65 个报文丢弃，关闭使排队任务失效。 */
    @Test void realUdpIngressBoundsQueuedWork() throws Exception {
        var queue = new CopyOnWriteArrayList<Runnable>();
        try (var server = new ProbeServer(java.util.Map.of(ProbeTransport.UDP, 0), queue::add);
                var socket = UdpProbeNetworkTest.connected(server.port(ProbeTransport.UDP))) {
            byte[] frame = UdpProbeCodec.INSTANCE.encode(ProbeProtocol.request(ProbeProtocol.PING, "budget", null));
            for (int i = 0; i < 64; i++) {
                UdpProbeNetworkTest.send(socket, frame);
                final int expected = i + 1;
                await(() -> queue.size() == expected);
            }
            UdpProbeNetworkTest.send(socket, frame);
            assertThrows(java.net.SocketTimeoutException.class, () -> UdpProbeNetworkTest.receive(socket));
            assertEquals(64, queue.size());
            queue.removeFirst().run();
            assertNotNull(UdpProbeNetworkTest.receive(socket));
            UdpProbeNetworkTest.send(socket, frame);
            await(() -> queue.size() == 64);
            server.close();
            queue.forEach(Runnable::run);
            assertThrows(java.net.SocketTimeoutException.class, () -> UdpProbeNetworkTest.receive(socket));
        }
    }

    /** 到达容量时淘汰最久未访问地址；同一地址的新报文更新 LRU。 */
    @Test void peerCapacityUsesLru() throws Exception {
        var closed = new LinkedBlockingQueue<Integer>();
        try (var runtime = ZeroRuntimeExecutors.remoteIo("udp-lru")) {
            var server = server(runtime, closed, new UdpSessionOptions(2, Duration.ofSeconds(30)));
            try {
                server.start();
                try (var first = UdpProbeNetworkTest.connected(server.boundPort());
                        var second = UdpProbeNetworkTest.connected(server.boundPort());
                        var third = UdpProbeNetworkTest.connected(server.boundPort())) {
                    byte[] frame = UdpProbeCodec.INSTANCE.encode(ProbeProtocol.request(ProbeProtocol.PING, "lru", null));
                    for (var socket : java.util.List.of(first, second, first, third)) {
                        UdpProbeNetworkTest.send(socket, frame); UdpProbeNetworkTest.receive(socket);
                    }
                    assertEquals(second.getLocalPort(), closed.poll(3, TimeUnit.SECONDS));
                }
            } finally { server.stop(); }
        }
    }

    /** 周期回收已空闲的地址上下文；后来相同地址仍可再次正常诊断。 */
    @Test void idlePeerIsReleasedAndRecreated() throws Exception {
        var closed = new LinkedBlockingQueue<Integer>();
        try (var runtime = ZeroRuntimeExecutors.remoteIo("udp-idle")) {
            var server = server(runtime, closed, new UdpSessionOptions(256, Duration.ofMillis(100)));
            try {
                server.start();
                try (var socket = UdpProbeNetworkTest.connected(server.boundPort())) {
                    byte[] frame = UdpProbeCodec.INSTANCE.encode(ProbeProtocol.request(ProbeProtocol.PING, "idle", null));
                    UdpProbeNetworkTest.send(socket, frame); UdpProbeNetworkTest.receive(socket);
                    assertEquals(socket.getLocalPort(), closed.poll(3, TimeUnit.SECONDS));
                    UdpProbeNetworkTest.send(socket, frame); assertNotNull(UdpProbeNetworkTest.receive(socket));
                }
            } finally { server.stop(); }
        }
    }

    private static NettyUdpServer server(final ZeroRuntimeExecutors runtime,
            final LinkedBlockingQueue<Integer> closed, final UdpSessionOptions sessions) {
        return new NettyUdpServer(ServerOptions.udp("127.0.0.1", 0).withIoThreads(1, 1).withMaxFrameLength(1200),
                UdpProbeCodec.INSTANCE, (connection, frame) -> CompletableFuture.completedFuture(UdpProbeCodec.responses(frame)),
                new ConnectionListener() {
                    @Override public void onClose(final IConnection connection) {
                        closed.add(((InetSocketAddress) connection.remoteAddress()).getPort());
                    }
                }, runtime.remoteIoExecutor(), null, sessions);
    }

    private static void await(final java.util.function.BooleanSupplier condition) throws Exception {
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(3);
        while (!condition.getAsBoolean()) {
            if (System.nanoTime() >= deadline) { throw new AssertionError("condition deadline"); }
            Thread.sleep(2);
        }
    }
}
