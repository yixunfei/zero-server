package group.zn.zero.net.probe;

import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.io.DataInputStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertThrows;

/** 真实 TCP/WS 异常边界及资源回收验收。 @author zn */
class ProbeNetworkTest {
    /** 两个生产客户端与共享 handler 完成 ping/echo；关闭后端口可重绑定。 */
    @Test void clientsAndLifecycle() throws Exception {
        int tcp;
        int ws;
        try (var runtime = ZeroRuntimeExecutors.remoteIo("probe-test");
                var server = new ProbeServer(java.util.Map.of(ProbeTransport.TCP, 0, ProbeTransport.WEBSOCKET, 0), runtime.remoteIoExecutor())) {
            tcp = server.port(ProbeTransport.TCP); ws = server.port(ProbeTransport.WEBSOCKET);
            for (int id : new int[] {ProbeProtocol.PING, ProbeProtocol.ECHO}) {
                var request = ProbeProtocol.request(id, "both", id == ProbeProtocol.ECHO ? "中文😀" : null);
                assertEquals("both", TcpProbeClient.exchange(tcp, request).requestId());
                assertEquals("both", WebSocketProbeClient.exchange(ws, request, runtime.remoteIoExecutor()).requestId());
            }
            server.close(); server.close();
        }
        assertPortReleased(tcp); assertPortReleased(ws);
    }

    /** TCP 长度前缀和帧体拆包、连续请求粘包保持响应顺序。 */
    @Test void tcpSplitAndCoalescedFrames() throws Exception {
        try (var runtime = ZeroRuntimeExecutors.remoteIo("probe-split");
                var server = new ProbeServer(java.util.Map.of(ProbeTransport.TCP, 0), runtime.remoteIoExecutor());
                var socket = connect(server.port(ProbeTransport.TCP))) {
            var first = ProbeProtocol.request(ProbeProtocol.PING, "first", null);
            byte[] wire = wire(first);
            for (byte part : wire) { socket.getOutputStream().write(part); socket.getOutputStream().flush(); }
            assertEquals("first", ProbeProtocol.verify(first, read(socket)).requestId());
            var second = ProbeProtocol.request(ProbeProtocol.ECHO, "second", "hello");
            socket.getOutputStream().write(ByteBuffer.allocate(wire.length + wire(second).length)
                    .put(wire).put(wire(second)).array());
            assertEquals("first", ProbeProtocol.verify(first, read(socket)).requestId());
            assertEquals("hello", ProbeProtocol.verify(second, read(socket)).text());
        }
    }

    /** 超长/负长度、坏帧、扩展头关闭连接；截断请求不产生响应。 */
    @Test void tcpRejectsInvalidFraming() throws Exception {
        try (var runtime = ZeroRuntimeExecutors.remoteIo("probe-invalid");
                var server = new ProbeServer(java.util.Map.of(ProbeTransport.TCP, 0), runtime.remoteIoExecutor())) {
            byte[] extension = new ZeroBinaryFrameCodec().encode(new ProtocolFrame(
                    ProbeProtocol.PING, 1, 0, new byte[] {1}, new byte[0]));
            for (byte[] bad : new byte[][] {ByteBuffer.allocate(4).putInt(65533).array(),
                    ByteBuffer.allocate(4).putInt(-1).array(), new byte[] {0, 0, 0, 1, 0},
                    ByteBuffer.allocate(extension.length + 4).putInt(extension.length).put(extension).array()}) {
                try (var socket = connect(server.port(ProbeTransport.TCP))) {
                    socket.getOutputStream().write(bad);
                    assertClosed(socket);
                }
            }
            try (var socket = connect(server.port(ProbeTransport.TCP))) {
                socket.getOutputStream().write(new byte[] {0, 0, 0, 40, 1});
                socket.shutdownOutput();
                assertClosed(socket);
            }
            var invalid = new ProtocolFrame(ProbeProtocol.PING, 2, 0, new byte[0], new byte[0]);
            try (var socket = connect(server.port(ProbeTransport.TCP))) {
                socket.getOutputStream().write(wire(invalid));
                assertTrue(new String(read(socket).payload(), StandardCharsets.UTF_8).contains("UNSUPPORTED-HEADER"));
            }
        }
    }

    /** WS 分片聚合后按单个二进制帧处理；文本拒绝、路径拒绝和累计预算不能绕过。 */
    @Test void websocketFragmentsAndRejections() throws Exception {
        try (var runtime = ZeroRuntimeExecutors.remoteIo("probe-ws");
                var server = new ProbeServer(java.util.Map.of(ProbeTransport.WEBSOCKET, 0), runtime.remoteIoExecutor())) {
            var client = HttpClient.newBuilder().executor(runtime.remoteIoExecutor()).build();
            try {
            var request = ProbeProtocol.request(ProbeProtocol.ECHO, "fragment", "分片");
            var listener = new Listener();
            var socket = open(client, server.port(ProbeTransport.WEBSOCKET), "/probe", listener);
            try {
                byte[] body = ProbeProtocol.FRAME_CODEC.encode(request);
                socket.sendBinary(ByteBuffer.wrap(body, 0, 5), false).join();
                socket.sendBinary(ByteBuffer.wrap(body, 5, body.length - 5), true).join();
                assertEquals("分片", ProbeProtocol.verify(request,
                        ProbeProtocol.FRAME_CODEC.decode(listener.body.get(3, TimeUnit.SECONDS))).text());
            } finally { socket.abort(); }
            var textListener = new Listener();
            socket = open(client, server.port(ProbeTransport.WEBSOCKET), "/probe", textListener);
            try {
                socket.sendText("{}", true).join();
                assertTrue(textListener.closed.get(3, TimeUnit.SECONDS));
            } finally { socket.abort(); }
            assertThrows(Exception.class, () -> open(client, server.port(ProbeTransport.WEBSOCKET), "/wrong", new Listener()));
            var largeListener = new Listener();
            socket = open(client, server.port(ProbeTransport.WEBSOCKET), "/probe", largeListener);
            try {
                socket.sendBinary(ByteBuffer.allocate(40000), false).join();
                socket.sendBinary(ByteBuffer.allocate(30000), true).join();
                assertTrue(largeListener.closed.get(3, TimeUnit.SECONDS));
            } finally { socket.abort(); }
            } finally { client.shutdownNow(); }
        }
    }

    /** 启动第二个监听失败不得遗留第一个端口。 */
    @Test void failedStartReleasesTcpPort() throws Exception {
        int tcp;
        try (var reservation = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) { tcp = reservation.getLocalPort(); }
        try (var occupied = new ServerSocket(0, 1, InetAddress.getByName("127.0.0.1"));
                var runtime = ZeroRuntimeExecutors.remoteIo("probe-bind")) {
            assertThrows(RuntimeException.class, () -> new ProbeServer(java.util.Map.of(ProbeTransport.TCP, tcp,
                    ProbeTransport.WEBSOCKET, occupied.getLocalPort()), runtime.remoteIoExecutor()));
        }
        assertPortReleased(tcp);
    }

    private static Socket connect(final int port) throws Exception {
        var socket = new Socket("127.0.0.1", port); socket.setSoTimeout(4000); return socket;
    }

    private static byte[] wire(final ProtocolFrame frame) {
        byte[] body = ProbeProtocol.FRAME_CODEC.encode(frame);
        return ByteBuffer.allocate(body.length + 4).putInt(body.length).put(body).array();
    }

    private static ProtocolFrame read(final Socket socket) throws Exception {
        var input = new DataInputStream(socket.getInputStream());
        int length = input.readInt(); assertTrue(length > 0 && length <= ProbeProtocol.MAX_BODY);
        byte[] body = new byte[length]; input.readFully(body); return ProbeProtocol.FRAME_CODEC.decode(body);
    }

    private static void assertClosed(final Socket socket) throws Exception {
        try { assertEquals(-1, socket.getInputStream().read()); }
        catch (java.net.SocketException expected) { assertTrue(socket.isConnected()); }
    }

    private static void assertPortReleased(final int port) throws Exception {
        try (var socket = new ServerSocket(port, 1, InetAddress.getByName("127.0.0.1"))) { assertEquals(port, socket.getLocalPort()); }
    }

    private static WebSocket open(final HttpClient client, final int port, final String path, final Listener listener) throws Exception {
        var future = client.newWebSocketBuilder().buildAsync(URI.create("ws://127.0.0.1:" + port + path), listener);
        try { return future.get(3, TimeUnit.SECONDS); }
        catch (Exception ex) { future.thenAccept(WebSocket::abort); future.cancel(true); throw ex; }
    }

    /** 测试消息聚合器与关闭观察器。 */
    private static final class Listener implements WebSocket.Listener {
        /** 响应完成事件。 */
        private final CompletableFuture<byte[]> body = new CompletableFuture<>();
        /** 关闭或错误事件。 */
        private final CompletableFuture<Boolean> closed = new CompletableFuture<>();
        /** 测试响应缓冲。 */
        private final java.io.ByteArrayOutputStream bytes = new java.io.ByteArrayOutputStream();
        @Override public void onOpen(final WebSocket socket) { socket.request(1); }
        @Override public CompletionStage<?> onBinary(final WebSocket socket, final ByteBuffer data, final boolean last) {
            byte[] chunk = new byte[data.remaining()]; data.get(chunk); bytes.writeBytes(chunk);
            if (last) { body.complete(bytes.toByteArray()); }
            socket.request(1); return CompletableFuture.completedFuture(null);
        }
        @Override public CompletionStage<?> onClose(final WebSocket socket, final int status, final String reason) {
            closed.complete(true); return CompletableFuture.completedFuture(null);
        }
        @Override public void onError(final WebSocket socket, final Throwable error) { closed.complete(true); body.completeExceptionally(error); }
    }
}
