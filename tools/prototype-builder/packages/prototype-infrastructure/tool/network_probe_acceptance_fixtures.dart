/// Ordinary acceptance client source: reuses framework protocol/security APIs,
/// adds assertions only, and never implements/replaces a server or codec.
const probeBoundarySource = r'''package example;

import com.google.gson.JsonParser;
import group.zn.zero.net.probe.KcpProbeSettings;
import group.zn.zero.net.probe.ProbeProtocol;
import group.zn.zero.net.probe.ProbeServer;
import group.zn.zero.net.probe.ProbeTransport;
import group.zn.zero.net.probe.UdpProbeClient;
import group.zn.zero.net.probe.UdpProbeCodec;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.SocketTimeoutException;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.EnumMap;
import java.util.Map;
import javax.net.ssl.SSLSocket;

/** User-owned finite diagnostic boundary assertions, not a runtime provider. @author zn */
public final class ProbeBoundaryAcceptance {
    private ProbeBoundaryAcceptance() { }
    /** @param args udp port, kcp control data, or rollback selected. @throws Exception Failed assertion. */
    public static void main(String[] args) throws Exception {
        if (args.length == 2 && args[0].equals("udp")) udp(Integer.parseInt(args[1]));
        else if (args.length == 3 && args[0].equals("kcp")) kcp(Integer.parseInt(args[1]), Integer.parseInt(args[2]));
        else if (args.length == 2 && args[0].equals("rollback")) rollback(args[1]);
        else throw new IllegalArgumentException("udp port | kcp control data | rollback selected");
    }

    private static void udp(int port) throws Exception {
        try (var socket = udpSocket(port)) {
            for (byte[] bad : new byte[][] {new byte[0], new byte[] {1, 2, 3}, new byte[1201]}) {
                silentDrop(socket, bad);
            }
            var exact = exactDatagram();
            byte[] legal = UdpProbeCodec.INSTANCE.encode(exact);
            require(legal.length == 1200, "exact UDP budget fixture");
            send(socket, legal);
            ProbeProtocol.verify(exact, UdpProbeCodec.INSTANCE.decode(receive(socket)));
            silentDrop(socket, Arrays.copyOf(legal, legal.length + 1));
            error(socket, new ProtocolFrame(900999, 1, 0, null, "{}".getBytes(StandardCharsets.UTF_8)), "ZERO-PROBE-UNKNOWN-PROTOCOL");
            error(socket, new ProtocolFrame(ProbeProtocol.PING, 2, 0, null,
                    "{\"requestId\":\"header\"}".getBytes(StandardCharsets.UTF_8)), "ZERO-PROBE-UNSUPPORTED-HEADER");
            error(socket, new ProtocolFrame(ProbeProtocol.PING, 1, 0, null,
                    "{\"requestId\":\"one\",\"requestId\":\"two\"}".getBytes(StandardCharsets.UTF_8)), "ZERO-PROBE-INVALID-PAYLOAD");
            error(socket, new ProtocolFrame(ProbeProtocol.PING, 1, 0, null, new byte[] {(byte) 0xc3, 0x28}), "ZERO-PROBE-INVALID-PAYLOAD");
        }
        boolean rejected = false;
        try { UdpProbeClient.exchange(port, ProbeProtocol.request(ProbeProtocol.ECHO, "budget", "x".repeat(4096))); }
        catch (java.io.IOException expected) { rejected = true; }
        require(rejected, "UDP oversized client request accepted");
        UdpProbeClient.exchange(port, ProbeProtocol.request(ProbeProtocol.PING, "after-invalid", null));
        System.out.println("PROBE_UDP_BOUNDARIES_PASSED");
    }
    private static void error(DatagramSocket socket, ProtocolFrame request, String code) throws Exception {
        send(socket, UdpProbeCodec.INSTANCE.encode(request));
        var frame = UdpProbeCodec.INSTANCE.decode(receive(socket));
        require(code.equals(JsonParser.parseString(new String(frame.payload(), StandardCharsets.UTF_8))
                .getAsJsonObject().get("errorCode").getAsString()), "UDP error code differs");
    }
    private static ProtocolFrame exactDatagram() {
        // Payload length is a varint; use the actual codec rather than a fixed header assumption.
        int low = 0; int high = 1200;
        for (int attempt = 0; attempt < 11 && low <= high; attempt++) {
            int count = (low + high) / 2;
            var candidate = ProbeProtocol.request(ProbeProtocol.ECHO, "boundary", "x".repeat(count));
            int bytes = ProbeProtocol.FRAME_CODEC.encodedLength(candidate);
            if (bytes == 1200) return candidate;
            if (bytes < 1200) low = count + 1;
            else high = count - 1;
        }
        throw new AssertionError("no exact1200-byte fixture");
    }
    private static DatagramSocket udpSocket(int port) throws Exception {
        var socket = new DatagramSocket(new InetSocketAddress("127.0.0.1", 0));
        socket.connect(InetAddress.getByName("127.0.0.1"), port); socket.setSoTimeout(3000); return socket;
    }
    private static void silentDrop(DatagramSocket socket, byte[] bytes) throws Exception {
        int previous = socket.getSoTimeout(); socket.setSoTimeout(500);
        send(socket, bytes);
        try { receive(socket); throw new AssertionError("invalid datagram received a response"); }
        catch (SocketTimeoutException expected) { /* Observable silence, not an execution guarantee. */ }
        finally { socket.setSoTimeout(previous); }
    }
    private static void send(DatagramSocket socket, byte[] bytes) throws Exception {
        socket.send(new DatagramPacket(bytes, bytes.length));
    }
    private static byte[] receive(DatagramSocket socket) throws Exception {
        var packet = new DatagramPacket(new byte[1201], 1201); socket.receive(packet);
        return Arrays.copyOf(packet.getData(), packet.getLength());
    }

    private static void kcp(int control, int data) throws Exception {
        var settings = KcpProbeSettings.clientFromEnvironment();
        try (var socket = (SSLSocket) settings.tls().getSocketFactory().createSocket("127.0.0.1", control)) {
            var parameters = socket.getSSLParameters(); parameters.setEndpointIdentificationAlgorithm("HTTPS");
            socket.setSSLParameters(parameters); socket.setSoTimeout(3000); socket.startHandshake();
            byte[] frame = ProbeProtocol.FRAME_CODEC.encode(new ProtocolFrame(900999, 1, 0, null, new byte[0]));
            var output = new java.io.DataOutputStream(socket.getOutputStream()); output.writeInt(frame.length); output.write(frame); output.flush();
            try { require(socket.getInputStream().read() == -1, "invalid control frame was accepted"); }
            catch (javax.net.ssl.SSLException expected) { /* Explicit TLS peer closure also rejects the frame. */ }
        }
        try (var socket = udpSocket(data)) { silentDrop(socket, new byte[] {1, 2, 3, 4}); }
        System.out.println("PROBE_KCP_BOUNDARIES_PASSED");
    }

    private static void rollback(String selection) throws Exception {
        var ports = new EnumMap<ProbeTransport, Integer>(ProbeTransport.class);
        for (String name : selection.split(",")) ports.put(ProbeTransport.valueOf(name.toUpperCase(java.util.Locale.ROOT)), 0);
        require(!ports.isEmpty(), "selected transports required");
        ProbeTransport blocked = ports.containsKey(ProbeTransport.KCP) ? ProbeTransport.KCP : ProbeTransport.UDP;
        try (var runtime = ZeroRuntimeExecutors.remoteIo("probe-rollback")) {
            if (blocked == ProbeTransport.UDP) {
                try (var blocker = new DatagramSocket(new InetSocketAddress("127.0.0.1", 0))) {
                    reserveOthers(ports, blocked); ports.put(blocked, blocker.getLocalPort());
                    reject(ports, runtime, false);
                }
            } else {
                try (var blocker = new ServerSocket(0, 1, InetAddress.getByName("127.0.0.1"))) {
                    reserveOthers(ports, blocked); ports.put(blocked, blocker.getLocalPort());
                    reject(ports, runtime, true);
                }
            }
            for (var entry : ports.entrySet()) {
                if (entry.getKey() == ProbeTransport.UDP) {
                    try (var free = new DatagramSocket(new InetSocketAddress("127.0.0.1", entry.getValue()))) {
                        require(free.getLocalPort() == entry.getValue(), "UDP rollback port not released");
                    }
                } else {
                    try (var free = new ServerSocket(entry.getValue(), 1, InetAddress.getByName("127.0.0.1"))) {
                        require(free.getLocalPort() == entry.getValue(), "TCP rollback port not released");
                    }
                }
            }
        }
        System.out.println("PROBE_STARTUP_ROLLBACK_PASSED");
    }
    private static void reserveOthers(Map<ProbeTransport, Integer> ports, ProbeTransport blocked) throws Exception {
        for (ProbeTransport transport : ports.keySet()) {
            if (transport == blocked) continue;
            if (transport == ProbeTransport.UDP) {
                try (var socket = new DatagramSocket(new InetSocketAddress("127.0.0.1", 0))) { ports.put(transport, socket.getLocalPort()); }
            } else {
                try (var socket = new ServerSocket(0, 1, InetAddress.getByName("127.0.0.1"))) { ports.put(transport, socket.getLocalPort()); }
            }
        }
    }
    private static void reject(Map<ProbeTransport, Integer> ports, ZeroRuntimeExecutors runtime, boolean kcp) throws Exception {
        boolean failed = false;
        try (var server = new ProbeServer(ports, runtime.remoteIoExecutor(), kcp ? KcpProbeSettings.serverFromEnvironment() : null)) {
            require(server.port(kcp ? ProbeTransport.KCP : ProbeTransport.UDP) > 0, "unexpected server state");
        } catch (RuntimeException expected) { failed = true; }
        require(failed, "occupied-port startup unexpectedly passed");
    }
    private static void require(boolean condition, String reason) {
        if (!condition) throw new AssertionError(reason);
    }
}
''';
