package group.zn.zero.net.probe;

import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.io.IOException;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.InetSocketAddress;
import java.net.SocketTimeoutException;
import java.time.Duration;
import java.util.Arrays;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 真实有损/恶意 UDP 对端验证，单次发送且不接受错误来源。 @author zn */
class UdpProbeClientTest {
    /** 丢弃请求后 3 秒结束，服务端只收到一次；本地客户端端口可重用。 */
    @Test void droppedResponseTimesOutWithoutRetry() throws Exception {
        try (var server = new DatagramSocket(new InetSocketAddress("127.0.0.1", 0));
                var runtime = ZeroRuntimeExecutors.remoteIo("udp-drop")) {
            var started = System.nanoTime();
            var result = CompletableFuture.runAsync(() -> assertThrows(SocketTimeoutException.class,
                    () -> UdpProbeClient.exchange(server.getLocalPort(), ProbeProtocol.request(ProbeProtocol.PING, "loss", null))),
                    runtime.remoteIoExecutor());
            server.setSoTimeout(5000);
            var request = new DatagramPacket(new byte[1201], 1201); server.receive(request);
            result.get(5, TimeUnit.SECONDS);
            assertTrue(Duration.ofNanos(System.nanoTime() - started).toMillis() < 4500);
            server.setSoTimeout(200);
            assertThrows(SocketTimeoutException.class, () -> server.receive(new DatagramPacket(new byte[1201], 1201)));
            try (var recycled = new DatagramSocket(request.getSocketAddress())) { assertEquals(request.getPort(), recycled.getLocalPort()); }
        }
    }

    /** 对端超长、截断或关联不符立即失败；不继续等待或重试。 */
    @Test void malformedAndOversizedResponsesFail() throws Exception {
        var frame = UdpProbeNetworkTest.boundaryRequest();
        byte[] expected = UdpProbeCodec.INSTANCE.encode(ProbeProtocol.respond(frame));
        byte[] wrong = UdpProbeCodec.INSTANCE.encode(ProbeProtocol.respond(ProbeProtocol.request(ProbeProtocol.PING, "wrong", null)));
        for (byte[] bad : new byte[][] {new byte[0], new byte[]{1}, Arrays.copyOf(expected, 1201),
                Arrays.copyOf(expected, 65000), Arrays.copyOf(expected, expected.length - 1), wrong}) {
            try (var server = new DatagramSocket(new InetSocketAddress("127.0.0.1", 0));
                    var runtime = ZeroRuntimeExecutors.remoteIo("udp-bad-peer")) {
                var result = CompletableFuture.runAsync(() -> assertThrows(IOException.class,
                        () -> UdpProbeClient.exchange(server.getLocalPort(), frame)), runtime.remoteIoExecutor());
                server.setSoTimeout(3000);
                var request = new DatagramPacket(new byte[1201], 1201); server.receive(request);
                server.send(new DatagramPacket(bad, bad.length, request.getSocketAddress()));
                result.get(3, TimeUnit.SECONDS);
            }
        }
    }

    /** 错误源端口即使先发畸形数据也不进入解析；随后正确源应答成功。 */
    @Test void acceptsOnlyConnectedRemoteAddress() throws Exception {
        try (var server = new DatagramSocket(new InetSocketAddress("127.0.0.1", 0));
                var rogue = new DatagramSocket(new InetSocketAddress("127.0.0.1", 0));
                var runtime = ZeroRuntimeExecutors.remoteIo("udp-source")) {
            var frame = ProbeProtocol.request(ProbeProtocol.PING, "source", null);
            var result = CompletableFuture.supplyAsync(() -> {
                try { return UdpProbeClient.exchange(server.getLocalPort(), frame); }
                catch (IOException failure) { throw new java.util.concurrent.CompletionException(failure); }
            }, runtime.remoteIoExecutor());
            server.setSoTimeout(3000);
            var request = new DatagramPacket(new byte[1201], 1201); server.receive(request);
            rogue.send(new DatagramPacket(new byte[]{1}, 1, request.getSocketAddress()));
            // 刻意延迟合法应答，让错误来源先到达客户端 socket。
            Thread.sleep(100);
            byte[] body = UdpProbeCodec.INSTANCE.encode(ProbeProtocol.respond(frame));
            server.send(new DatagramPacket(body, body.length, request.getSocketAddress()));
            assertEquals("pong", result.get(3, TimeUnit.SECONDS).pong());
        }
    }
}
