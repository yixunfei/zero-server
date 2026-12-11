package group.zn.zero.net.probe;

import group.zn.zero.net.kcp.KcpConnectInfo;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import javax.net.ssl.SSLSocket;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.Timeout;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 真实 TLS 控制面、KCP、失败清理及握手前容量验证。 @author zn */
@Timeout(30)
class KcpProbeNetworkTest {
    /** 测试专属临时材料。 */
    @TempDir static Path directory;
    /** 合法 IP 证书及身份。 */
    private static KcpProbeFixture good;
    /** 受信但主机名不匹配的证书。 */
    private static KcpProbeFixture wrongHost;
    @BeforeAll static void materials() throws Exception {
        good = new KcpProbeFixture(directory.resolve("good"), "ip:127.0.0.1");
        wrongHost = new KcpProbeFixture(directory.resolve("wrong"), "dns:wrong.invalid");
    }
    @Test void fourTransportsAndExternalMaterials() throws Exception {
        int controlPort; int dataPort;
        try (var runtime = ZeroRuntimeExecutors.remoteIo("kcp-probe-test");
                var server = new ProbeServer(Map.of(ProbeTransport.TCP, 0, ProbeTransport.WEBSOCKET, 0,
                        ProbeTransport.UDP, 0, ProbeTransport.KCP, 0), runtime.remoteIoExecutor(), good.server)) {
            controlPort = server.port(ProbeTransport.KCP); dataPort = server.kcpDataPort();
            for (String value : new String[] {"", "中文😀", "<".repeat(4000)}) {
                var request = ProbeProtocol.request(ProbeProtocol.ECHO, "all", value);
                assertEquals(value, KcpProbeClient.exchange(controlPort, request, good.client, runtime.remoteIoExecutor()).text());
            }
            var ping = ProbeProtocol.request(ProbeProtocol.PING, "ping", null);
            assertEquals("pong", TcpProbeClient.exchange(server.port(ProbeTransport.TCP), ping).pong());
            assertEquals("pong", WebSocketProbeClient.exchange(server.port(ProbeTransport.WEBSOCKET), ping, runtime.remoteIoExecutor()).pong());
            assertEquals("pong", UdpProbeClient.exchange(server.port(ProbeTransport.UDP), ping).pong());
        }
        try (var tcp = new java.net.ServerSocket(controlPort, 1, InetAddress.getByName("127.0.0.1"));
                var udp = new java.net.DatagramSocket(new InetSocketAddress("127.0.0.1", dataPort))) {
            assertEquals(controlPort, tcp.getLocalPort()); assertEquals(dataPort, udp.getLocalPort());
        }
    }
    @Test void badTokenTrustAndHostnameFailClosed() throws Exception {
        Path invalid = directory.resolve("invalid-token"); Files.writeString(invalid, "x".repeat(43));
        var badToken = new KcpProbeSettings.Client(good.client.tls(), invalid);
        var ping = ProbeProtocol.request(ProbeProtocol.PING, "rejected", null);
        try (var runtime = ZeroRuntimeExecutors.remoteIo("kcp-auth-test")) {
            var server = new KcpProbeServer(0, good.server, runtime.remoteIoExecutor()); server.start();
            try {
                assertThrows(Exception.class, () -> KcpProbeClient.exchange(server.boundPort(), ping, badToken, runtime.remoteIoExecutor()));
                assertThrows(Exception.class, () -> KcpProbeClient.exchange(server.boundPort(), ping, wrongHost.client, runtime.remoteIoExecutor()));
                assertEquals(0, server.snapshot().sessions());
            } finally { server.stop(); }
            var wrong = new KcpProbeServer(0, wrongHost.server, runtime.remoteIoExecutor()); wrong.start();
            try {
                assertThrows(Exception.class, () -> KcpProbeClient.exchange(wrong.boundPort(), ping, wrongHost.client, runtime.remoteIoExecutor()));
                assertEquals(0, wrong.snapshot().sessions());
            } finally { wrong.stop(); }
        }
    }
    @Test void replacementRevocationAndMalformedControl() throws Exception {
        try (var runtime = ZeroRuntimeExecutors.remoteIo("kcp-ticket-test")) {
            var server = new KcpProbeServer(0, good.server, runtime.remoteIoExecutor()); server.start();
            try (var socket = loginSocket(server.boundPort())) {
                write(socket, new ProtocolFrame(KcpProbePolicy.ACQUIRE, 1, 0, null, good.token.getBytes(StandardCharsets.US_ASCII)));
                var first = KcpConnectInfo.decode(read(socket).payload());
                assertEquals(KcpProbePolicy.OPTIONS, first.options());
                write(socket, new ProtocolFrame(KcpProbePolicy.ACQUIRE, 1, 0, null, new byte[0]));
                var second = KcpConnectInfo.decode(read(socket).payload());
                assertNotEquals(first.ticket().conv(), second.ticket().conv());
                assertEquals(1, server.snapshot().sessions());
                write(socket, new ProtocolFrame(KcpProbePolicy.REVOKE, 1, 0, null,
                        ByteBuffer.allocate(4).putInt(second.ticket().conv()).array()));
                assertEquals(KcpProbePolicy.REVOKE, read(socket).protocolId());
                assertEquals(0, server.snapshot().sessions());
                write(socket, new ProtocolFrame(KcpProbePolicy.ACQUIRE, 2, 0, null, new byte[0]));
                assertThrows(Exception.class, () -> read(socket));
            } finally { server.stop(); }
        }
    }
    @Test void totalDeadlineClosesBlockedTls() throws Exception {
        try (var runtime = ZeroRuntimeExecutors.remoteIo("kcp-timeout-test");
                var listener = new java.net.ServerSocket(0, 1, InetAddress.getByName("127.0.0.1"))) {
            var accepted = java.util.concurrent.CompletableFuture.supplyAsync(() -> {
                try { return listener.accept(); } catch (java.io.IOException ex) { throw new java.io.UncheckedIOException(ex); }
            }, runtime.remoteIoExecutor());
            long start = System.nanoTime();
            assertThrows(Exception.class, () -> KcpProbeClient.exchange(listener.getLocalPort(),
                    ProbeProtocol.request(ProbeProtocol.PING, "timeout", null), good.client, runtime.remoteIoExecutor()));
            long elapsed = TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - start);
            assertTrue(elapsed >= 2500 && elapsed < 5500, "deadline millis=" + elapsed);
            try (Socket peer = accepted.get(1, TimeUnit.SECONDS)) {
                peer.setSoTimeout(2000);
                while (peer.getInputStream().read() >= 0) { /* TLS bytes before peer EOF. */ }
            }
        }
    }
    @Test void preTlsCapacityAndFailedStartupRelease() throws Exception {
        try (var runtime = ZeroRuntimeExecutors.remoteIo("kcp-capacity-test")) {
            var server = new KcpProbeServer(0, good.server, runtime.remoteIoExecutor()); server.start();
            var sockets = new ArrayList<Socket>();
            try {
                for (int i = 0; i < 65; i++) { sockets.add(new Socket("127.0.0.1", server.boundPort())); }
                Socket excess = sockets.getLast(); excess.setSoTimeout(2000);
                assertEquals(-1, excess.getInputStream().read());
            } finally { for (Socket socket : sockets) { socket.close(); } server.stop(); }
            try (var occupied = new java.net.ServerSocket(0, 1, InetAddress.getByName("127.0.0.1"))) {
                var failing = new KcpProbeServer(occupied.getLocalPort(), good.server, runtime.remoteIoExecutor());
                assertThrows(RuntimeException.class, failing::start);
                try (var udp = new java.net.DatagramSocket(new InetSocketAddress("127.0.0.1", failing.dataPort()))) {
                    assertEquals(failing.dataPort(), udp.getLocalPort());
                }
            }
        }
    }
    @Test void invalidIdentityAndMissingSecurityRejected() throws Exception {
        Path file = directory.resolve("invalid-identity.json");
        for (String text : new String[] {"{}", "{\"subject\":\"one\",\"subject\":\"two\"}",
                "{\"subject\":\"probe\",\"tokenSha256\":\"" + "0".repeat(64) + "\",\"expiresAt\":\"2000-01-01T00:00:00Z\"}"}) {
            Files.writeString(file, text);
            assertThrows(java.io.IOException.class, () -> ProbeServiceIdentity.load(file));
        }
        assertThrows(NullPointerException.class, () -> new ProbeServer(Map.of(ProbeTransport.KCP, 0), Runnable::run));
    }
    private static SSLSocket loginSocket(final int port) throws Exception {
        var socket = (SSLSocket) good.client.tls().getSocketFactory().createSocket("127.0.0.1", port);
        socket.setSoTimeout(3000);
        var params = socket.getSSLParameters(); params.setEndpointIdentificationAlgorithm("HTTPS"); socket.setSSLParameters(params);
        socket.startHandshake(); return socket;
    }
    private static void write(final SSLSocket socket, final ProtocolFrame frame) throws Exception {
        byte[] bytes = KcpProbeServer.CONTROL_CODEC.encode(frame);
        var output = new DataOutputStream(socket.getOutputStream()); output.writeInt(bytes.length); output.write(bytes); output.flush();
    }
    private static ProtocolFrame read(final SSLSocket socket) throws Exception {
        var input = new DataInputStream(socket.getInputStream()); int size = input.readInt();
        assertTrue(size > 0 && size <= KcpProbePolicy.CONTROL_BODY);
        return KcpProbeServer.CONTROL_CODEC.decode(input.readNBytes(size));
    }
}
