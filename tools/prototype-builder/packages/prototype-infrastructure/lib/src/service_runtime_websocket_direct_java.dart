import 'service_runtime_tcp_direct_java.dart' show serviceWebSocketRpcPath;

final serviceWebSocketEndpointJava =
    _endpoint.replaceFirst('@HANDSHAKE_PATH@', serviceWebSocketRpcPath);

const _endpoint = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.RequestDeadline;
import group.zn.zero.net.ServerFrameHandler;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.http.HttpRequestHandler;
import group.zn.zero.net.netty.NettyConnectionAdmission;
import group.zn.zero.net.netty.NettyInitializationOptions;
import group.zn.zero.net.netty.NettyPartialReadOptions;
import group.zn.zero.net.netty.NettyWebSocketServer;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.io.ByteArrayOutputStream;
import java.net.ProxySelector;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.nio.ByteBuffer;
import java.time.Duration;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.function.LongSupplier;

/** 签名帧使用独立回环 WebSocket 监听。每次调用持有一个有界二进制交换。 @author zn */
final class ServiceWebSocketEndpoint implements ServiceDirectEndpoint {
    static final String PATH = "@HANDSHAKE_PATH@";

    private final ServiceDirectRuntime.Prepared config;
    private final ZeroRuntimeExecutors execution;
    private final Set<Exchange> active = new HashSet<>();
    private HttpClient client;
    private NettyWebSocketServer server;
    private boolean closed;
    private final CloseSequence closing = new CloseSequence(
            CloseSequence.once(this::closeExchanges),
            CloseSequence.once(this::closeClient),
            CloseSequence.once(() -> { if (server != null) server.stop(); }));

    ServiceWebSocketEndpoint(final ServiceDirectRuntime.Prepared config, final ZeroRuntimeExecutors execution) {
        this.config = config;
        this.execution = execution;
    }

    @Override public void start(final HttpRequestHandler handler) {
        if (!config.outbound().isEmpty()) {
            client = HttpClient.newBuilder().executor(execution.remoteIoExecutor())
                    .proxy(ProxySelector.of(null)).followRedirects(HttpClient.Redirect.NEVER)
                    .version(HttpClient.Version.HTTP_1_1).build();
        }
        if (config.inbound().isEmpty()) return;
        var listener = config.inbound().values().iterator().next().route();
        var duration = Duration.ofMillis(config.requestMillis());
        var options = ServerOptions.websocket(listener.listenAddress(), listener.port()).withIoThreads(1, 2)
                .withMaxFrameLength(ServiceDirectFrames.FRAME_BYTES).withFrameRequestTimeout(duration);
        var frames = new ServerFrameHandler() {
            @Override public CompletionStage<List<ProtocolFrame>> handle(final IConnection connection, final ProtocolFrame frame) {
                return handle(connection, frame, RequestDeadline.after(duration));
            }
            @Override public CompletionStage<List<ProtocolFrame>> handle(final IConnection connection, final ProtocolFrame frame,
                    final RequestDeadline deadline) {
                return ServiceDirectFrames.receive(handler, frame, deadline);
            }
        };
        server = new NettyWebSocketServer(options, PATH, ServiceDirectFrames.CODEC, frames, new ConnectionListener() { },
                execution.remoteIoExecutor(), null, config.closeMillis(), new NettyConnectionAdmission(config.maxConnections(), 1),
                new NettyInitializationOptions(Duration.ofMillis(config.handshakeMillis()),
                        NettyInitializationOptions.Completion.TRANSPORT_READY),
                new NettyPartialReadOptions(Duration.ofMillis(config.partialReadMillis())));
        ServiceEndpoints.startNettyListener(server, options, listener.endpointPrefix(), null);
    }

    @Override public int port() { return server == null ? -1 : server.boundPort(); }

    @Override public CompletionStage<Void> stop() {
        return server == null ? CompletableFuture.completedStage(null) : server.drainRequests();
    }

    @Override public CompletionStage<JsonObject> send(final ServiceDirectRuntime.Route route, final ServiceDirectProof proof,
            final String subject, final JsonObject body, final LongSupplier remaining, final String traceId,
            final String traceParent) {
        var message = ServiceDirectProof.request(route, body, remaining, traceId, traceParent);
        var request = ServiceDirectFrames.requestFrame(route.path(), proof.sign(route, false, subject, message), traceParent, message.body());
        var exchange = new Exchange();
        own(exchange);
        try (exchange) {
            var uri = URI.create("ws://" + ServiceDirectRuntime.HOST + ":" + route.port() + PATH);
            byte[] response = exchange(client, uri, request, exchange, remaining);
            var envelope = ServiceDirectFrames.decodeResponse(response);
            return ServiceDirectFrames.verify(route, proof, subject, message, envelope, remaining);
        } catch (TimeoutException failure) {
            return CompletableFuture.failedStage(ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT));
        } catch (InterruptedException failure) {
            Thread.currentThread().interrupt();
            return CompletableFuture.failedStage(ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE,
                    "WebSocket direct call interrupted", failure));
        } catch (ExecutionException failure) {
            ServiceDirectProof.requireRemaining(remaining, message.deadline());
            var cause = failure.getCause();
            return CompletableFuture.failedStage(cause instanceof ZeroException ? cause
                    : ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE));
        } catch (IllegalArgumentException failure) {
            return CompletableFuture.failedStage(ZeroException.of(RpcErrorCode.INVALID_REQUEST));
        } finally {
            forget(exchange);
        }
    }

    private static byte[] exchange(final HttpClient client, final URI uri, final ProtocolFrame request,
            final Exchange listener, final LongSupplier remaining)
            throws InterruptedException, ExecutionException, TimeoutException {
        var upgrade = client.newWebSocketBuilder().connectTimeout(Duration.ofNanos(timeLeft(remaining)))
                .buildAsync(uri, listener);
        try {
            var socket = upgrade.get(timeLeft(remaining), TimeUnit.NANOSECONDS);
            socket.sendBinary(ByteBuffer.wrap(ServiceDirectFrames.CODEC.encode(request)), true)
                    .get(timeLeft(remaining), TimeUnit.NANOSECONDS);
            return listener.reply.get(timeLeft(remaining), TimeUnit.NANOSECONDS);
        } finally {
            upgrade.cancel(true);
        }
    }

    private static long timeLeft(final LongSupplier remaining) throws TimeoutException {
        long left = remaining.getAsLong();
        if (left <= 0) throw new TimeoutException();
        return left;
    }

    private synchronized void own(final Exchange exchange) {
        if (closed) throw ZeroException.of(RpcErrorCode.CLOSED);
        active.add(exchange);
    }

    private synchronized void forget(final Exchange exchange) { active.remove(exchange); }

    @Override public void close() { closing.close(); }

    private void closeExchanges() {
        final List<Exchange> exchanges;
        synchronized (this) {
            closed = true;
            exchanges = List.copyOf(active);
        }
        exchanges.forEach(Exchange::close);
    }

    private void closeClient() {
        if (client == null) return;
        client.shutdownNow();
        try {
            if (!client.awaitTermination(Duration.ofMillis(config.closeMillis()))) {
                throw new IllegalStateException("WebSocket direct client did not terminate");
            }
        } catch (InterruptedException failure) {
            Thread.currentThread().interrupt();
            throw new IllegalStateException("WebSocket direct client close interrupted", failure);
        }
    }

    /** 单次调用只接收一个二进制响应。迟到的握手随同本次交换关闭。 */
    private static final class Exchange implements WebSocket.Listener, AutoCloseable {
        private final CompletableFuture<byte[]> reply = new CompletableFuture<>();
        private final ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        private WebSocket socket;
        private boolean closed;

        @Override public void onOpen(final WebSocket opened) {
            synchronized (this) {
                if (!closed) {
                    socket = opened;
                    opened.request(1);
                    return;
                }
            }
            opened.abort();
        }

        @Override public CompletionStage<?> onBinary(final WebSocket peer, final ByteBuffer data, final boolean last) {
            if (reply.isDone()) return null;
            if (data.remaining() > ServiceDirectFrames.FRAME_BYTES - bytes.size()) {
                reply.completeExceptionally(ZeroException.of(RpcErrorCode.INVALID_REQUEST));
                return null;
            }
            var part = new byte[data.remaining()];
            data.get(part);
            bytes.writeBytes(part);
            if (last) reply.complete(bytes.toByteArray()); else peer.request(1);
            return null;
        }

        @Override public CompletionStage<?> onText(final WebSocket peer, final CharSequence text, final boolean last) {
            reply.completeExceptionally(ZeroException.of(RpcErrorCode.INVALID_REQUEST));
            return null;
        }

        @Override public CompletionStage<?> onClose(final WebSocket peer, final int status, final String reason) {
            reply.completeExceptionally(ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE));
            return null;
        }

        @Override public void onError(final WebSocket peer, final Throwable failure) {
            reply.completeExceptionally(failure);
        }

        @Override public void close() {
            final WebSocket peer;
            synchronized (this) {
                closed = true;
                peer = socket;
                socket = null;
            }
            reply.completeExceptionally(ZeroException.of(RpcErrorCode.CLOSED));
            if (peer != null) peer.abort();
        }
    }
}
''';
