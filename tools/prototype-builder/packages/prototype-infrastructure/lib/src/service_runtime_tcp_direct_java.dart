const serviceTcpRequestFrameId = 910021;
const serviceTcpResponseFrameId = 910022;
const serviceTcpFrameVersion = 1;
const serviceWebSocketRpcPath = '/service-rpc';

String _wireConstants(String template) => template
    .replaceAll('@REQUEST_ID@', serviceTcpRequestFrameId.toString())
    .replaceAll('@RESPONSE_ID@', serviceTcpResponseFrameId.toString())
    .replaceAll('@FRAME_VERSION@', serviceTcpFrameVersion.toString());

String serviceTcpEndpointJava({required bool sharedFrames, bool readRetry = false}) =>
    _wireConstants(_tcpEndpoint
        .replaceFirst('@frameImports@', sharedFrames ? '' : _frameImports)
        .replaceFirst(
            '@codecImport@',
            sharedFrames
                ? ''
                : 'import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;\n')
        .replaceFirst(
            '@bufferImports@',
            sharedFrames
                ? ''
                : 'import java.nio.ByteBuffer;\nimport java.nio.charset.StandardCharsets;\n')
        .replaceFirst('@mapImport@',
            sharedFrames ? '' : 'import java.util.LinkedHashMap;\n')
        .replaceFirst(
            '@mapTypeImport@', sharedFrames ? '' : 'import java.util.Map;\n')
        .replaceFirst('@frameFields@', sharedFrames ? '' : _frameFields)
        .replaceFirst('@frameReceive@', sharedFrames ? '' : _frameReceive)
        .replaceFirst('@retryConnect@', readRetry ? _retryConnect : '')
        .replaceFirst('@verifyFrameResponse@',
            sharedFrames ? _sharedVerify : _verifyFrameResponse)
        .replaceFirst('@decodeFrameResponse@',
            sharedFrames ? _sharedDecode : _decodeFrameResponse)
        .replaceFirst(
            '@frameHelpers@', sharedFrames ? _sharedRequest : _frameHelpers)
        .replaceAll(
            '@frameOwner@', sharedFrames ? 'ServiceDirectFrames.' : ''));

final serviceDirectFramesJava = _wireConstants(_sharedFrames
    .replaceFirst(
        '@frameFields@',
        _frameFields.replaceFirst('private static final ZeroBinaryFrameCodec',
            'static final ZeroBinaryFrameCodec'))
    .replaceFirst('@frameReceive@',
        _frameReceive.replaceFirst('private static', 'static'))
    .replaceFirst('@verifyFrameResponse@', _verifyFrameResponse)
    .replaceFirst('@decodeFrameResponse@', _decodeFrameResponse)
    .replaceFirst('@frameHelpers@', _frameHelpers)
    .replaceAll('TCP ', 'service '));

const _tcpEndpoint = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.RequestDeadline;
import group.zn.zero.net.ServerFrameHandler;
import group.zn.zero.net.ServerOptions;
@frameImports@import group.zn.zero.net.http.HttpRequestHandler;
import group.zn.zero.net.http.HttpResponse;
import group.zn.zero.net.netty.NettyTcpServer;
import group.zn.zero.net.netty.TcpAdmissionOptions;
import group.zn.zero.protocol.ProtocolFrame;
@codecImport@import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.SocketTimeoutException;
@bufferImports@import java.time.Duration;
@mapImport@import java.util.List;
@mapTypeImport@import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.function.LongSupplier;

/** Signed service-to-service frames on a dedicated loopback listener. @author zn */
final class ServiceTcpEndpoint implements ServiceDirectEndpoint {
@frameFields@
    private final ServiceDirectRuntime.Prepared config;
    private final ZeroRuntimeExecutors execution;
    private final Set<Socket> sockets = ConcurrentHashMap.newKeySet();
    private ScheduledExecutorService timer;
    private NettyTcpServer server;
    private boolean closed;
    private final CloseSequence closing = new CloseSequence(
            CloseSequence.once(this::closeSockets),
            CloseSequence.once(() -> { if (server != null) server.stop(); }));

    ServiceTcpEndpoint(final ServiceDirectRuntime.Prepared config, final ZeroRuntimeExecutors execution) {
        this.config = config;
        this.execution = execution;
    }

    @Override public void start(final HttpRequestHandler handler) {
        if (!config.outbound().isEmpty()) timer = execution.scheduledExecutor("tcp-direct");
        if (config.inbound().isEmpty()) return;
        var listener = config.inbound().values().iterator().next().route();
        var duration = Duration.ofMillis(config.requestMillis());
        var options = ServerOptions.tcp(listener.listenAddress(), listener.port()).withIoThreads(1, 2)
                .withMaxFrameLength(@frameOwner@FRAME_BYTES).withFrameRequestTimeout(duration);
        var frames = new ServerFrameHandler() {
            @Override public CompletionStage<List<ProtocolFrame>> handle(final IConnection connection, final ProtocolFrame frame) {
                return handle(connection, frame, RequestDeadline.after(duration));
            }
            @Override public CompletionStage<List<ProtocolFrame>> handle(final IConnection connection, final ProtocolFrame frame,
                    final RequestDeadline deadline) {
                return @frameOwner@receive(handler, frame, deadline);
            }
        };
        server = new NettyTcpServer(options, @frameOwner@CODEC, frames, new ConnectionListener() { },
                execution.remoteIoExecutor(), null, null, null,
                new TcpAdmissionOptions(config.maxConnections(), Duration.ofSeconds(10)), config.closeMillis());
        ServiceEndpoints.startNettyListener(server, options, listener.endpointPrefix(), null);
    }

@frameReceive@    @Override public int port() { return server == null ? -1 : server.boundPort(); }

    @Override public CompletionStage<Void> stop() {
        return server == null ? CompletableFuture.completedStage(null) : server.drainRequests();
    }

    @Override public CompletionStage<JsonObject> send(final ServiceDirectRuntime.Route route, final ServiceDirectProof proof,
            final String subject, final JsonObject body, final LongSupplier remaining, final String traceId,
            final String traceParent) {
        var message = ServiceDirectProof.request(route, body, remaining, traceId, traceParent);
        var request = requestFrame(route.path(), proof.sign(route, false, subject, message), traceParent, message.body());
        final HttpResponse response;
        try (var socket = new Socket()) {
            own(socket);
            try {
                var timeout = timer.schedule(() -> closeSocket(socket), Math.max(0, remaining.getAsLong()), TimeUnit.NANOSECONDS);
                try {
                    socket.connect(new InetSocketAddress(ServiceDirectRuntime.HOST, route.port()), socketMillis(remaining));
                    socket.setSoTimeout(socketMillis(remaining));
                    write(socket, request);
                    response = readResponse(socket);
                } finally {
                    timeout.cancel(false);
                }
            } finally {
                sockets.remove(socket);
            }
        } catch (SocketTimeoutException failure) {
            return CompletableFuture.failedStage(ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT));
        } @retryConnect@catch (IOException failure) {
            ServiceDirectProof.requireRemaining(remaining, message.deadline());
            return CompletableFuture.failedStage(ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE));
        } catch (IllegalArgumentException failure) {
            return CompletableFuture.failedStage(ZeroException.of(RpcErrorCode.INVALID_REQUEST));
        }
@verifyFrameResponse@    }

    private synchronized void own(final Socket socket) {
        if (closed) throw ZeroException.of(RpcErrorCode.CLOSED);
        sockets.add(socket);
    }

    private static int socketMillis(final LongSupplier remaining) {
        long left = remaining.getAsLong();
        if (left <= 0) throw ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT);
        return (int) Math.max(1, TimeUnit.NANOSECONDS.toMillis(left));
    }

    @Override public void close() { closing.close(); }

    private synchronized void closeSockets() {
        closed = true;
        var actions = sockets.stream().map(socket -> CloseSequence.once(() -> closeSocket(socket)))
                .toArray(CloseSequence.Action[]::new);
        sockets.clear();
        new CloseSequence(actions).close();
    }

    private static void closeSocket(final Socket socket) {
        try { socket.close(); }
        catch (IOException failure) { throw new java.io.UncheckedIOException(failure); }
    }

    static void write(final Socket socket, final ProtocolFrame frame) throws IOException {
        var encoded = @frameOwner@CODEC.encode(frame);
        var output = new DataOutputStream(socket.getOutputStream());
        output.writeInt(encoded.length);
        output.write(encoded);
        output.flush();
    }

    static HttpResponse readResponse(final Socket socket) throws IOException {
        var input = new DataInputStream(socket.getInputStream());
        int length = input.readInt();
        if (length < 1 || length > @frameOwner@FRAME_BYTES - 4) throw new IllegalArgumentException("invalid TCP frame size");
        var encoded = input.readNBytes(length);
        if (encoded.length != length) throw new java.io.EOFException("partial TCP response");
@decodeFrameResponse@    }

@frameHelpers@}
''';

const _frameImports = '''import group.zn.zero.net.http.HttpRequest;
''';

const _retryConnect = r'''catch (java.net.ConnectException failure) {
            ServiceDirectProof.requireRemaining(remaining, message.deadline());
            return CompletableFuture.failedStage(ZeroException.of(ServiceTcpReadRetries.uses(route.id())
                    ? RpcErrorCode.TRANSIENT_TRANSPORT_FAILURE : RpcErrorCode.TRANSPORT_UNAVAILABLE));
        } ''';

const _sharedVerify =
    '''        return ServiceDirectFrames.verify(route, proof, subject, message, response, remaining);
''';

const _sharedDecode =
    '''        return ServiceDirectFrames.decodeResponse(encoded);
''';

const _sharedRequest =
    '''    static ProtocolFrame requestFrame(final String channel, final String assertion, final String trace, final byte[] body) {
        return ServiceDirectFrames.requestFrame(channel, assertion, trace, body);
    }
''';

const _sharedFrames = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.RequestDeadline;
import group.zn.zero.net.http.HttpRequest;
import group.zn.zero.net.http.HttpRequestHandler;
import group.zn.zero.net.http.HttpResponse;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.function.LongSupplier;

/** Signed binary request and response envelopes shared by TCP and WebSocket. @author zn */
final class ServiceDirectFrames {
@frameFields@
    private ServiceDirectFrames() { }

@frameReceive@    static CompletionStage<JsonObject> verify(final ServiceDirectRuntime.Route route, final ServiceDirectProof proof,
            final String subject, final ServiceDirectProof.Message message, final HttpResponse response,
            final LongSupplier remaining) {
@verifyFrameResponse@    }

    static HttpResponse decodeResponse(final byte[] encoded) {
@decodeFrameResponse@    }

@frameHelpers@}
''';

const _frameFields = r'''    static final int REQUEST_ID = @REQUEST_ID@;
    static final int RESPONSE_ID = @RESPONSE_ID@;
    private static final int CHANNEL_BYTES = 97;
    private static final int ASSERTION_BYTES = 8192;
    private static final int TRACE_BYTES = 128;
    private static final int PAYLOAD_BYTES = ServiceJson.TEXT_BYTES + CHANNEL_BYTES + ASSERTION_BYTES + TRACE_BYTES + 12;
    static final int FRAME_BYTES = PAYLOAD_BYTES + 64;
    private static final ZeroBinaryFrameCodec CODEC = new ZeroBinaryFrameCodec(0, PAYLOAD_BYTES);
''';

const _frameReceive =
    r'''    private static CompletionStage<List<ProtocolFrame>> receive(final HttpRequestHandler handler,
            final ProtocolFrame frame, final RequestDeadline deadline) {
        final HttpRequest request;
        try {
            var buffer = payload(frame, REQUEST_ID);
            String channel = readText(buffer, CHANNEL_BYTES);
            String assertion = readText(buffer, ASSERTION_BYTES);
            String trace = readText(buffer, TRACE_BYTES);
            var headers = new LinkedHashMap<String, String>();
            headers.put("content-type", "application/json");
            if (!assertion.isEmpty()) headers.put(ServiceDirectProof.HEADER, assertion);
            if (!trace.isEmpty()) headers.put("traceparent", trace);
            deadline.requireRemaining();
            headers.put("x-zero-local-deadline", Long.toString(System.nanoTime() + deadline.remainingNanos()));
            request = new HttpRequest("FRAME", channel, headers, readBody(buffer));
        } catch (IllegalArgumentException invalid) {
            return CompletableFuture.completedStage(List.of(responseFrame(new HttpResponse(400, Map.of(), new byte[0]))));
        }
        return handler.handle(request).thenApply(response -> List.of(responseFrame(response)));
    }

''';

const _verifyFrameResponse =
    r'''        ServiceDirectProof.requireRemaining(remaining, message.deadline());
        var error = switch (response.status()) {
            case 200 -> null;
            case 400, 401, 403, 409 -> RpcErrorCode.INVALID_REQUEST;
            case 404 -> RpcErrorCode.SERVICE_NOT_FOUND;
            case 408, 504 -> RpcErrorCode.REQUEST_TIMEOUT;
            case 503 -> RpcErrorCode.OVERLOADED;
            default -> RpcErrorCode.HANDLER_FAILED;
        };
        if (error != null) return CompletableFuture.failedStage(ZeroException.of(error));
        return proof.verifiedResult(route, subject, message, response.body(),
                ServiceDirectProof.header(response.headers(), ServiceDirectProof.HEADER), remaining);
''';

const _decodeFrameResponse =
    r'''        var buffer = payload(CODEC.decode(encoded), RESPONSE_ID);
        if (buffer.remaining() < 4) throw new IllegalArgumentException("invalid TCP response");
        int status = buffer.getInt();
        String assertion = readText(buffer, ASSERTION_BYTES);
        return new HttpResponse(status, Map.of(ServiceDirectProof.HEADER, assertion), readBody(buffer));
''';

const _frameHelpers =
    r'''    static ProtocolFrame requestFrame(final String channel, final String assertion, final String trace, final byte[] body) {
        requireBody(body);
        byte[] route = text(channel, CHANNEL_BYTES);
        byte[] proof = text(assertion == null ? "" : assertion, ASSERTION_BYTES);
        byte[] parent = text(trace, TRACE_BYTES);
        var buffer = ByteBuffer.allocate(12 + route.length + proof.length + parent.length + body.length);
        put(buffer, route);
        put(buffer, proof);
        put(buffer, parent);
        return frame(REQUEST_ID, buffer, body);
    }

    private static ProtocolFrame responseFrame(final HttpResponse response) {
        String assertion = ServiceDirectProof.header(response.headers(), ServiceDirectProof.HEADER);
        byte[] proof = text(assertion == null ? "" : assertion, ASSERTION_BYTES);
        byte[] body = response.body();
        requireBody(body);
        var buffer = ByteBuffer.allocate(8 + proof.length + body.length).putInt(response.status());
        put(buffer, proof);
        return frame(RESPONSE_ID, buffer, body);
    }

    private static ProtocolFrame frame(final int id, final ByteBuffer buffer, final byte[] body) {
        return new ProtocolFrame(id, @FRAME_VERSION@, 0, new byte[0], buffer.put(body).array());
    }

    private static void requireBody(final byte[] body) {
        if (body.length > ServiceJson.TEXT_BYTES) throw new IllegalArgumentException("TCP body out of bounds");
    }

    private static ByteBuffer payload(final ProtocolFrame frame, final int id) {
        if (frame.protocolId() != id || frame.protocolVersion() != @FRAME_VERSION@ || frame.flags() != 0 || frame.extensionLength() != 0) {
            throw new IllegalArgumentException("unexpected TCP frame");
        }
        return ByteBuffer.wrap(frame.payload());
    }

    private static byte[] text(final String value, final int limit) {
        if (value.length() > limit || !StandardCharsets.US_ASCII.newEncoder().canEncode(value)) {
            throw new IllegalArgumentException("invalid TCP header");
        }
        return value.getBytes(StandardCharsets.US_ASCII);
    }

    private static String readText(final ByteBuffer buffer, final int limit) {
        if (buffer.remaining() < 4) throw new IllegalArgumentException("invalid TCP header");
        int size = buffer.getInt();
        if (size < 0 || size > limit || size > buffer.remaining()) throw new IllegalArgumentException("invalid TCP header size");
        byte[] bytes = new byte[size];
        buffer.get(bytes);
        for (byte value : bytes) if (value < 0) throw new IllegalArgumentException("invalid TCP header byte");
        return new String(bytes, StandardCharsets.US_ASCII);
    }

    private static byte[] readBody(final ByteBuffer buffer) {
        if (buffer.remaining() > ServiceJson.TEXT_BYTES) throw new IllegalArgumentException("TCP body out of bounds");
        byte[] bytes = new byte[buffer.remaining()];
        buffer.get(bytes);
        return bytes;
    }

    private static void put(final ByteBuffer buffer, final byte[] value) { buffer.putInt(value.length).put(value); }
''';
