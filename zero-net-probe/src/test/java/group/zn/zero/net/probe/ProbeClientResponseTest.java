package group.zn.zero.net.probe;

import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.netty.NettyWebSocketServer;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.io.IOException;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 客户端不能信任远端的长度前缀、分片累计字节或关联字段。 @author zn */
class ProbeClientResponseTest {
    /** 恶意长度前缀在分配内存前拒绝，截断和错误关联响应同样失败。 */
    @Test void tcpRejectsUntrustedResponses() throws Exception {
        byte[] wrong = ProbeProtocol.FRAME_CODEC.encode(ProbeProtocol.respond(
                ProbeProtocol.request(ProbeProtocol.PING, "other", null)));
        byte[] mismatch = java.nio.ByteBuffer.allocate(wrong.length + 4).putInt(wrong.length).put(wrong).array();
        for (byte[] response : new byte[][] {new byte[] {127, -1, -1, -1}, new byte[] {0, 0, 0, 20, 1}, mismatch}) {
            try (var runtime = ZeroRuntimeExecutors.remoteIo("probe-bad-response");
                    var server = new ServerSocket(0, 1, InetAddress.getByName("127.0.0.1"))) {
                var peer = CompletableFuture.runAsync(() -> {
                    try (var socket = server.accept()) {
                        socket.setSoTimeout(4000);
                        var input = new java.io.DataInputStream(socket.getInputStream());
                        input.readNBytes(input.readInt());
                        socket.getOutputStream().write(response);
                    } catch (IOException ex) { throw new java.util.concurrent.CompletionException(ex); }
                }, runtime.remoteIoExecutor());
                assertThrows(IOException.class, () -> TcpProbeClient.exchange(server.getLocalPort(),
                        ProbeProtocol.request(ProbeProtocol.PING, "expected", null)));
                peer.get(3, TimeUnit.SECONDS);
            }
        }
    }

    /** JDK 分多次回调的超大响应必须按整个 message 预算拒绝，并关闭连接。 */
    @Test void websocketBoundsResponseAggregation() throws Exception {
        try (var runtime = ZeroRuntimeExecutors.remoteIo("probe-large-response")) {
            var closed = new CompletableFuture<Boolean>();
            var server = new NettyWebSocketServer(ServerOptions.websocket("127.0.0.1", 0).withIoThreads(1, 1),
                    "/probe", new ZeroBinaryFrameCodec(), (connection, frame) -> CompletableFuture.completedFuture(
                            List.of(new ProtocolFrame(frame.protocolId(), 1, 0, new byte[0], new byte[70000]))),
                    new ConnectionListener() {
                        @Override public void onClose(final group.zn.zero.net.IConnection connection) { closed.complete(true); }
                    }, runtime.remoteIoExecutor());
            try {
                server.start();
                var exception = assertThrows(ExecutionException.class, () -> WebSocketProbeClient.exchange(server.boundPort(),
                        ProbeProtocol.request(ProbeProtocol.PING, "large", null), runtime.remoteIoExecutor()));
                assertEquals("response budget exceeded", exception.getCause().getMessage());
                assertTrue(closed.get(3, TimeUnit.SECONDS));
            } finally { server.stop(); }
        }
    }
}
