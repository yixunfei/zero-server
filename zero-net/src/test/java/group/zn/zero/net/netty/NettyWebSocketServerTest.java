package group.zn.zero.net.netty;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertFalse;

import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.NetworkTuning;
import group.zn.zero.net.NetworkTransport;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ProtocolFrameCodec;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CompletionException;
import org.junit.jupiter.api.Test;

/** WebSocket 服务端最小生命周期和 binary frame 闭环测试。 @author zn */
class NettyWebSocketServerTest {

    /** 握手、帧处理和 close 回调必须完整执行。 */
    @Test
    void websocketShouldExchangeBinaryFrameAndClose() throws Exception {
        ProtocolFrameCodec codec = new ZeroBinaryFrameCodec();
        ExecutorService executor = Executors.newSingleThreadExecutor();
        CountDownLatch opened = new CountDownLatch(1);
        CountDownLatch closed = new CountDownLatch(1);
        AtomicInteger exceptions = new AtomicInteger();
        NettyWebSocketServer server = new NettyWebSocketServer(
                ServerOptions.websocket("127.0.0.1", 0).withIoThreads(1, 1), "/game", codec,
                (connection, frame) -> CompletableFuture.completedFuture(List.of(new ProtocolFrame(
                        frame.protocolId(), frame.protocolVersion(), frame.flags(), frame.extension(),
                        ("ws:" + new String(frame.payload(), StandardCharsets.UTF_8))
                                .getBytes(StandardCharsets.UTF_8)))), new ConnectionListener() {
                    @Override
                    public void onOpen(final IConnection connection) {
                        opened.countDown();
                    }

                    @Override
                    public void onClose(final IConnection connection) {
                        closed.countDown();
                    }

                    @Override
                    public void onException(final IConnection connection, final Throwable cause) {
                        exceptions.incrementAndGet();
                    }
                }, executor);
        try {
            server.start();
            CompletableFuture<ProtocolFrame> response = new CompletableFuture<>();
            WebSocket socket = HttpClient.newHttpClient().newWebSocketBuilder()
                    .buildAsync(URI.create("ws://127.0.0.1:" + server.boundPort() + "/game"),
                            new WebSocket.Listener() {
                                private final java.io.ByteArrayOutputStream bytes = new java.io.ByteArrayOutputStream();

                                @Override
                                public void onOpen(final WebSocket webSocket) {
                                    webSocket.request(1);
                                    webSocket.sendBinary(ByteBuffer.wrap(codec.encode(frame("ping"))), true);
                                }

                                @Override
                                public CompletionStage<?> onBinary(final WebSocket webSocket,
                                        final ByteBuffer data, final boolean last) {
                                    byte[] chunk = new byte[data.remaining()];
                                    data.get(chunk);
                                    bytes.writeBytes(chunk);
                                    if (last) {
                                        response.complete(codec.decode(bytes.toByteArray()));
                                        webSocket.sendClose(WebSocket.NORMAL_CLOSURE, "done");
                                    }
                                    webSocket.request(1);
                                    return CompletableFuture.completedFuture(null);
                                }

                                @Override
                                public CompletionStage<?> onClose(final WebSocket webSocket,
                                        final int statusCode, final String reason) {
                                    return CompletableFuture.completedFuture(null);
                                }

                                @Override
                                public void onError(final WebSocket webSocket, final Throwable error) {
                                    response.completeExceptionally(error);
                                }
                            }).join();
            assertTrue(opened.await(3, TimeUnit.SECONDS));
            assertEquals("ws:ping", new String(response.get(3, TimeUnit.SECONDS).payload(), StandardCharsets.UTF_8));
            socket.abort();
            assertTrue(closed.await(3, TimeUnit.SECONDS));
            assertEquals(0, exceptions.get());
        } finally {
            server.stop();
            executor.shutdownNow();
            assertTrue(executor.awaitTermination(Duration.ofSeconds(3).toMillis(), TimeUnit.MILLISECONDS));
        }
    }

    /** 超出单 message 上限时必须拒绝写出并触发连接异常回调。 */
    @Test
    void websocketShouldRejectOversizedOutboundFrame() throws Exception {
        ProtocolFrameCodec codec = new ZeroBinaryFrameCodec();
        ExecutorService executor = Executors.newSingleThreadExecutor();
        CountDownLatch failure = new CountDownLatch(1);
        NettyWebSocketServer server = new NettyWebSocketServer(
                ServerOptions.websocket("127.0.0.1", 0).withIoThreads(1, 1).withMaxFrameLength(64), "/game",
                codec, (connection, frame) -> CompletableFuture.completedFuture(List.of(new ProtocolFrame(
                        frame.protocolId(), frame.protocolVersion(), frame.flags(), frame.extension(),
                        new byte[256]))), new ConnectionListener() {
                    @Override
                    public void onException(final IConnection connection, final Throwable cause) {
                        failure.countDown();
                    }
                }, executor);
        try {
            server.start();
            HttpClient.newHttpClient().newWebSocketBuilder()
                    .buildAsync(URI.create("ws://127.0.0.1:" + server.boundPort() + "/game"),
                            new WebSocket.Listener() {
                                @Override
                                public void onOpen(final WebSocket webSocket) {
                                    webSocket.request(1);
                                    webSocket.sendBinary(ByteBuffer.wrap(codec.encode(frame("x"))), true);
                                }
                            }).join();
            assertTrue(failure.await(3, TimeUnit.SECONDS));
        } finally {
            server.stop();
            executor.shutdownNow();
            assertTrue(executor.awaitTermination(Duration.ofSeconds(3).toMillis(), TimeUnit.MILLISECONDS));
        }
    }

    /** 两条真实 WS 连接竞争同一 listener 预算，停住 IO 时不可绕过准入。 */
    @Test
    void realConnectionsShareListenerBudgetBeforeIoResumes() throws Exception {
        var options = ServerOptions.websocket("127.0.0.1", 0).withIoThreads(1, 1).withTuning(
                new NetworkTuning(NetworkTransport.NIO, 128, 1024, 2048, 512, 512, 0));
        var connections = new CopyOnWriteArrayList<NettyWebSocketConnection>();
        var opened = new CountDownLatch(2);
        var paused = new CountDownLatch(1);
        var resume = new CountDownLatch(1);
        var received = new CountDownLatch(1);
        var io = NettyIoResources.open(options);
        var sockets = new java.util.ArrayList<WebSocket>();
        var server = new NettyWebSocketServer(options, "/game", new ZeroBinaryFrameCodec(),
                (connection, frame) -> CompletableFuture.completedFuture(List.of()), new ConnectionListener() {
                    @Override public void onOpen(final IConnection connection) {
                        connections.add((NettyWebSocketConnection) connection);
                        opened.countDown();
                    }
                }, Runnable::run, io);
        var client = HttpClient.newHttpClient();
        try {
            server.start();
            for (int i = 0; i < 2; i++) {
                sockets.add(client.newWebSocketBuilder().buildAsync(
                        URI.create("ws://127.0.0.1:" + server.boundPort() + "/game"), new WebSocket.Listener() {
                            @Override public void onOpen(final WebSocket socket) { socket.request(1); }
                            @Override public CompletionStage<?> onBinary(final WebSocket socket,
                                    final ByteBuffer data, final boolean last) {
                                if (last) received.countDown();
                                socket.request(1);
                                return CompletableFuture.completedFuture(null);
                            }
                        }).get(3, TimeUnit.SECONDS));
            }
            assertTrue(opened.await(3, TimeUnit.SECONDS));
            var pause = io.workers().next().submit(() -> {
                paused.countDown();
                assertTrue(resume.await(3, TimeUnit.SECONDS));
                return null;
            });
            assertTrue(paused.await(3, TimeUnit.SECONDS));
            var frame = new ProtocolFrame(62001, 1, 0, null, new byte[64]);
            var first = connections.getFirst().sendFrame(frame).toCompletableFuture();
            assertFalse(first.isDone());
            var second = connections.getLast().sendFrame(frame).toCompletableFuture();
            var failure = assertThrows(CompletionException.class, second::join);
            assertEquals(NetErrorCode.OUTBOUND_OVERFLOW, ((ZeroException) failure.getCause()).errorCode());
            assertEquals(0, connections.getLast().pendingOutboundBytes());
            resume.countDown();
            pause.get(3, TimeUnit.SECONDS);
            first.get(3, TimeUnit.SECONDS);
            assertTrue(received.await(3, TimeUnit.SECONDS));
            assertEquals(0, connections.getFirst().pendingOutboundBytes());
            connections.getLast().sendFrame(frame).toCompletableFuture().get(3, TimeUnit.SECONDS);
        } finally {
            resume.countDown();
            for (var socket : sockets) socket.abort();
            server.stop();
            io.close();
            client.shutdownNow();
            assertTrue(client.awaitTermination(Duration.ofSeconds(3)));
        }
    }

    private static ProtocolFrame frame(final String payload) {
        return new ProtocolFrame(62001, 1, 0, null, payload.getBytes(StandardCharsets.UTF_8));
    }
}
