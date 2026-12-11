package group.zn.zero.net.probe;

import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.SocketTimeoutException;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 实际 UDP 报文、混合启动和关闭验收；不把本机成功当作可靠交付保证。 @author zn */
class UdpProbeNetworkTest {
    /** 三传输共同运行，UDP 空串/Unicode 回显并在关闭后释放数据报端口。 */
    @Test void mixedServerAndProductionClients() throws Exception {
        int udp;
        try (var runtime = ZeroRuntimeExecutors.remoteIo("udp-mixed");
                var server = new ProbeServer(Map.of(ProbeTransport.TCP, 0, ProbeTransport.WEBSOCKET, 0,
                        ProbeTransport.UDP, 0), runtime.remoteIoExecutor())) {
            udp = server.port(ProbeTransport.UDP);
            for (String text : new String[] {"", "中文😀", "a".repeat(1000)}) {
                assertEquals(text, UdpProbeClient.exchange(udp, ProbeProtocol.request(ProbeProtocol.ECHO, "echo", text)).text());
            }
            var ping = ProbeProtocol.request(ProbeProtocol.PING, "ping", null);
            assertEquals("pong", UdpProbeClient.exchange(udp, ping).pong());
            assertEquals("pong", TcpProbeClient.exchange(server.port(ProbeTransport.TCP), ping).pong());
            assertEquals("pong", WebSocketProbeClient.exchange(server.port(ProbeTransport.WEBSOCKET),
                    ping, runtime.remoteIoExecutor()).pong());
            server.close(); server.close();
        }
        try (var socket = new DatagramSocket(new InetSocketAddress("127.0.0.1", udp))) { assertEquals(udp, socket.getLocalPort()); }
    }

    /** 1200 可用，1201 或极长垃圾尾部丢弃；不把截断的合法前缀作为完整请求。 */
    @Test void exactDatagramBudgetAndTruncationProtection() throws Exception {
        ProtocolFrame boundary = boundaryRequest();
        byte[] bytes = UdpProbeCodec.INSTANCE.encode(boundary);
        assertEquals(1200, bytes.length);
        try (var runtime = ZeroRuntimeExecutors.remoteIo("udp-budget");
                var server = new ProbeServer(Map.of(ProbeTransport.UDP, 0), runtime.remoteIoExecutor());
                var socket = connected(server.port(ProbeTransport.UDP))) {
            assertEquals("edge", UdpProbeClient.exchange(server.port(ProbeTransport.UDP), boundary).requestId());
            for (int length : new int[] {1201, 4096, 65000}) {
                send(socket, Arrays.copyOf(bytes, length));
                assertThrows(SocketTimeoutException.class, () -> receive(socket));
            }
            send(socket, bytes);
            assertEquals("edge", ProbeProtocol.verify(boundary, UdpProbeCodec.INSTANCE.decode(receive(socket))).requestId());
        }
        var oversized = ProbeProtocol.request(ProbeProtocol.ECHO, "edge", "a".repeat(1200));
        assertThrows(java.io.IOException.class, () -> UdpProbeClient.exchange(1, oversized));
    }

    /** 无效 framing/空报文/拼接帧不响应；可解码协议错误沿用错误码，监听仍可用。 */
    @Test void invalidDatagramsDoNotStopListener() throws Exception {
        var ping = ProbeProtocol.request(ProbeProtocol.PING, "valid", null);
        byte[] good = UdpProbeCodec.INSTANCE.encode(ping);
        byte[] extended = new ZeroBinaryFrameCodec().encode(new ProtocolFrame(ProbeProtocol.PING, 1, 0, new byte[]{1}, ping.payload()));
        byte[] joined = java.nio.ByteBuffer.allocate(good.length * 2).put(good).put(good).array();
        try (var runtime = ZeroRuntimeExecutors.remoteIo("udp-invalid");
                var server = new ProbeServer(Map.of(ProbeTransport.UDP, 0), runtime.remoteIoExecutor());
                var socket = connected(server.port(ProbeTransport.UDP))) {
            for (byte[] invalid : new byte[][] {new byte[0], new byte[]{1}, extended, joined, Arrays.copyOf(good, good.length - 1)}) {
                send(socket, invalid); assertThrows(SocketTimeoutException.class, () -> receive(socket));
            }
            for (ProtocolFrame invalid : new ProtocolFrame[] {
                    new ProtocolFrame(42, 1, 0, new byte[0], new byte[0]),
                    new ProtocolFrame(ProbeProtocol.PING, 2, 0, new byte[0], new byte[0]),
                    new ProtocolFrame(ProbeProtocol.PING, 1, 0, new byte[0], "{}".getBytes(StandardCharsets.UTF_8))}) {
                send(socket, UdpProbeCodec.INSTANCE.encode(invalid));
                var response = UdpProbeCodec.INSTANCE.decode(receive(socket));
                assertTrue(new String(response.payload(), StandardCharsets.UTF_8).contains("ZERO-PROBE-"));
            }
            send(socket, good);
            assertEquals("pong", ProbeProtocol.verify(ping, UdpProbeCodec.INSTANCE.decode(receive(socket))).pong());
        }
    }

    /** 合法 JSON 的 HTML 转义可放大应答；响应也必须满足单报文上限。 */
    @Test void escapedResponseCannotExceedDatagramBudget() throws Exception {
        var raw = new ProtocolFrame(ProbeProtocol.ECHO, 1, 0, new byte[0],
                ("{\"requestId\":\"escape\",\"text\":\"" + "<".repeat(300) + "\"}").getBytes(StandardCharsets.UTF_8));
        assertTrue(UdpProbeCodec.INSTANCE.encodedLength(raw) < 1200);
        assertTrue(UdpProbeCodec.responses(raw).isEmpty());
        assertThrows(java.io.IOException.class, () -> UdpProbeClient.exchange(1, raw));
        try (var runtime = ZeroRuntimeExecutors.remoteIo("udp-escape");
                var server = new ProbeServer(Map.of(ProbeTransport.UDP, 0), runtime.remoteIoExecutor());
                var socket = connected(server.port(ProbeTransport.UDP))) {
            send(socket, UdpProbeCodec.INSTANCE.encode(raw));
            assertThrows(SocketTimeoutException.class, () -> receive(socket));
        }
    }

    /** 序号顺序不参与处理，重复 ID 独立回显；不断言数据报到达顺序。 */
    @Test void duplicateAndReorderedRequestsAreIndependent() throws Exception {
        try (var runtime = ZeroRuntimeExecutors.remoteIo("udp-order");
                var server = new ProbeServer(Map.of(ProbeTransport.UDP, 0), runtime.remoteIoExecutor());
                var socket = connected(server.port(ProbeTransport.UDP))) {
            socket.setSoTimeout(3000);
            for (String id : new String[] {"two", "one", "two"}) {
                send(socket, UdpProbeCodec.INSTANCE.encode(ProbeProtocol.request(ProbeProtocol.PING, id, null)));
            }
            var counts = new HashMap<String, Integer>();
            for (int i = 0; i < 3; i++) {
                String response = new String(UdpProbeCodec.INSTANCE.decode(receive(socket)).payload(), StandardCharsets.UTF_8);
                counts.merge(response.contains("two") ? "two" : "one", 1, Integer::sum);
            }
            assertEquals(Map.of("one", 1, "two", 2), counts);
        }
    }

    /** 第三个 UDP 端口占用时，已启动 TCP/WS 必须释放。 */
    @Test void udpBindFailureReleasesEarlierListeners() throws Exception {
        int tcp = freeTcpPort(); int websocket = freeTcpPort();
        try (var occupied = new DatagramSocket(new InetSocketAddress("127.0.0.1", 0));
                var runtime = ZeroRuntimeExecutors.remoteIo("udp-bind")) {
            assertThrows(RuntimeException.class, () -> new ProbeServer(Map.of(ProbeTransport.TCP, tcp,
                    ProbeTransport.WEBSOCKET, websocket, ProbeTransport.UDP, occupied.getLocalPort()), runtime.remoteIoExecutor()));
        }
        try (var first = new ServerSocket(tcp, 1, InetAddress.getByName("127.0.0.1"));
                var second = new ServerSocket(websocket, 1, InetAddress.getByName("127.0.0.1"))) {
            assertEquals(tcp, first.getLocalPort()); assertEquals(websocket, second.getLocalPort());
        }
    }

    static ProtocolFrame boundaryRequest() {
        for (int size = 1100; size < 1200; size++) {
            var request = ProbeProtocol.request(ProbeProtocol.ECHO, "edge", "a".repeat(size));
            if (UdpProbeCodec.INSTANCE.encodedLength(request) == 1200) { return request; }
        }
        throw new AssertionError("boundary fixture not found");
    }

    static DatagramSocket connected(final int port) throws Exception {
        var socket = new DatagramSocket(new InetSocketAddress("127.0.0.1", 0));
        socket.connect(InetAddress.getByName("127.0.0.1"), port); socket.setSoTimeout(200); return socket;
    }

    static void send(final DatagramSocket socket, final byte[] bytes) throws Exception {
        socket.send(new DatagramPacket(bytes, bytes.length));
    }

    static byte[] receive(final DatagramSocket socket) throws Exception {
        var packet = new DatagramPacket(new byte[65507], 65507); socket.receive(packet);
        return Arrays.copyOf(packet.getData(), packet.getLength());
    }

    private static int freeTcpPort() throws Exception {
        try (var socket = new ServerSocket(0, 1, InetAddress.getByName("127.0.0.1"))) { return socket.getLocalPort(); }
    }
}
