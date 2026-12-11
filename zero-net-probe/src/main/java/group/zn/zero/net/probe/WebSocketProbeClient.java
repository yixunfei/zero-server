package group.zn.zero.net.probe;

import group.zn.zero.protocol.ProtocolFrame;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.nio.ByteBuffer;
import java.time.Duration;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;
import java.util.concurrent.TimeUnit;

/** 每次交换一个 WS 连接；借用受管执行器，按 message 累计分片预算。 @author zn */
public final class WebSocketProbeClient {
    private WebSocketProbeClient() { }

    /** 总期限 3 秒，完成或失败后释放连接及 HttpClient；线程安全，无重试。
     * @param port loopback 端口 @param request 合法请求 @param executor 借用执行器
     * @return 已校验的不可变响应 @throws Exception 连接/发送/协议错误、中断或超时 */
    public static ProbeProtocol.Message exchange(final int port, final ProtocolFrame request,
            final Executor executor) throws Exception {
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(3);
        byte[] body = ProbeProtocol.FRAME_CODEC.encode(request);
        if (body.length > ProbeProtocol.MAX_BODY) { throw new IOException("frame budget"); }
        HttpClient client = HttpClient.newBuilder().executor(executor).connectTimeout(Duration.ofSeconds(3)).build();
        ResponseListener listener = new ResponseListener();
        WebSocket socket = null;
        CompletableFuture<WebSocket> connecting = null;
        try {
            connecting = client.newWebSocketBuilder().connectTimeout(Duration.ofSeconds(3))
                    .buildAsync(URI.create("ws://127.0.0.1:" + port + "/probe"), listener);
            socket = connecting.get(remaining(deadline), TimeUnit.NANOSECONDS);
            socket.sendBinary(ByteBuffer.wrap(body), true).get(remaining(deadline), TimeUnit.NANOSECONDS);
            byte[] response = listener.response.get(remaining(deadline), TimeUnit.NANOSECONDS);
            return ProbeProtocol.verify(request, ProbeProtocol.FRAME_CODEC.decode(response));
        } finally {
            if (socket != null) { socket.abort(); }
            if (connecting != null) { connecting.thenAccept(WebSocket::abort); connecting.cancel(true); }
            client.shutdownNow();
        }
    }

    private static long remaining(final long deadline) throws java.util.concurrent.TimeoutException {
        long nanos = deadline - System.nanoTime();
        if (nanos <= 0) { throw new java.util.concurrent.TimeoutException("probe deadline exceeded"); }
        return nanos;
    }

    /** 单个 WS message 收集器，回调由 JDK 串行调用。 */
    private static final class ResponseListener implements WebSocket.Listener {
        /** 有界响应缓冲。 */
        private final ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        /** 一次交换结果。 */
        private final CompletableFuture<byte[]> response = new CompletableFuture<>();

        @Override public void onOpen(final WebSocket socket) { socket.request(1); }

        @Override public CompletionStage<?> onBinary(final WebSocket socket, final ByteBuffer data, final boolean last) {
            if (data.remaining() > ProbeProtocol.MAX_BODY - bytes.size()) {
                fail(socket, "response budget exceeded");
            } else if (!response.isDone()) {
                byte[] chunk = new byte[data.remaining()];
                data.get(chunk);
                bytes.writeBytes(chunk);
                if (last) { response.complete(bytes.toByteArray()); }
                else { socket.request(1); }
            }
            return CompletableFuture.completedFuture(null);
        }

        @Override public CompletionStage<?> onText(final WebSocket socket, final CharSequence data, final boolean last) {
            fail(socket, "binary response required");
            return CompletableFuture.completedFuture(null);
        }

        @Override public CompletionStage<?> onClose(final WebSocket socket, final int status, final String reason) {
            response.completeExceptionally(new IOException("connection closed before response"));
            return CompletableFuture.completedFuture(null);
        }

        @Override public void onError(final WebSocket socket, final Throwable cause) { response.completeExceptionally(cause); }

        private void fail(final WebSocket socket, final String reason) {
            response.completeExceptionally(new IOException(reason));
            socket.abort();
        }
    }
}
