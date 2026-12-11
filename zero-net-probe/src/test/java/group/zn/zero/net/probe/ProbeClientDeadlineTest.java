package group.zn.zero.net.probe;

import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.netty.NettyWebSocketServer;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.SocketTimeoutException;
import java.time.Duration;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertThrows;

/** 实际无响应对端下的总期限和连接回收，不使用伪时钟。 @author zn */
class ProbeClientDeadlineTest {
    /** 半个长度前缀不能使客户端永久等待；超时后对端观察 EOF。 */
    @Test void tcpDeadlineClosesPartialResponse() throws Exception {
        try (var runtime = ZeroRuntimeExecutors.remoteIo("probe-tcp-deadline");
                var server = new ServerSocket(0, 1, InetAddress.getByName("127.0.0.1"))) {
            var peer = CompletableFuture.supplyAsync(() -> {
                try (var socket = server.accept()) {
                    socket.setSoTimeout(5000);
                    var input = new java.io.DataInputStream(socket.getInputStream());
                    input.readNBytes(input.readInt());
                    socket.getOutputStream().write(new byte[] {0, 0});
                    return input.read();
                } catch (Exception ex) { throw new java.util.concurrent.CompletionException(ex); }
            }, runtime.remoteIoExecutor());
            long start = System.nanoTime();
            assertThrows(SocketTimeoutException.class, () -> TcpProbeClient.exchange(server.getLocalPort(),
                    ProbeProtocol.request(ProbeProtocol.PING, "deadline", null)));
            assertTrue(Duration.ofNanos(System.nanoTime() - start).toMillis() < 4500);
            assertEquals(-1, peer.get(2, TimeUnit.SECONDS));
        }
    }

    /** WS 已握手但不回应时总期限到期，服务端能观察连接关闭。 */
    @Test void websocketDeadlineClosesConnection() throws Exception {
        try (var runtime = ZeroRuntimeExecutors.remoteIo("probe-ws-deadline")) {
            var closed = new CompletableFuture<Boolean>();
            var server = new NettyWebSocketServer(ServerOptions.websocket("127.0.0.1", 0).withIoThreads(1, 1),
                    "/probe", ProbeProtocol.FRAME_CODEC, (connection, frame) -> new CompletableFuture<>(),
                    new ConnectionListener() {
                        @Override public void onClose(final group.zn.zero.net.IConnection connection) { closed.complete(true); }
                    }, runtime.remoteIoExecutor());
            try {
                server.start();
                long start = System.nanoTime();
                assertThrows(TimeoutException.class, () -> WebSocketProbeClient.exchange(server.boundPort(),
                        ProbeProtocol.request(ProbeProtocol.PING, "deadline", null), runtime.remoteIoExecutor()));
                assertTrue(Duration.ofNanos(System.nanoTime() - start).toMillis() < 4500);
                assertTrue(closed.get(2, TimeUnit.SECONDS));
            } finally { server.stop(); }
        }
    }
}
