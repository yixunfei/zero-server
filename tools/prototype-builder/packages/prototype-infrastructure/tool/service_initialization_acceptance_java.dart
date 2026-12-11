/// 独立只读业务探针；仅输出固定阶段、公开耗时与结果，不输出身份/请求载荷。
const serviceInitializationAcceptanceJava = r'''package game.capabilities;

import com.google.gson.JsonObject;
import group.zn.zero.prototype.ServiceJson;
import group.zn.zero.prototype.ServiceProtocol;
import group.zn.zero.prototype.ServiceSettings;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import java.io.ByteArrayOutputStream;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.SocketException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.HashMap;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;

/** 真实生成工程 F02 探针；不创建服务替身、不修改策略、不重发请求。 */
public final class InitializationDeadlineClient {
    private static final Duration WAIT = Duration.ofSeconds(3);
    private String stage = "configuration";
    private InitializationDeadlineClient() { }

    /** 仅路径与公开参数；任何失败都不打印异常 message/stack 或输入。 */
    public static void main(final String[] args) {
        var run = new InitializationDeadlineClient();
        try {
            require(args.length == 6, "six-arguments");
            run.execute(Integer.parseInt(args[0]), Integer.parseInt(args[1]), Path.of(args[2]),
                    Path.of(args[3]), args[4], Integer.parseInt(args[5]));
        } catch (Throwable failure) {
            System.err.println("INITIALIZATION_ACCEPTANCE_FAILED " + run.stage + " " + failure.getClass().getSimpleName());
            System.exit(2);
        }
    }

    private void execute(final int tcp, final int websocket, final Path tokensFile, final Path config,
            final String service, final int millis) throws Exception {
        require(millis == 100 || millis == 400, "finite-deadline-values");
        require(tcp > 0 && websocket > 0 && tcp != websocket, "distinct-ports");
        var settings = ServiceSettings.load(config);
        require(settings.number(service + ".runtime.network.initializationTimeoutMillis") == millis, "actual-configured-value");
        require(settings.number(service + ".runtime.network.idleTimeoutMillis") == 60000, "independent-idle-precondition");
        require(settings.number(service + ".runtime.network.maxConnections") >= 4, "independent-connection-budget");
        Map<String, String> tokens = tokens(tokensFile);
        // Local setup precedes the timed sockets; each actual connection still gets no retry.
        new ZeroBinaryFrameCodec(0, ServiceProtocol.TEXT_BYTES + 8).encode(ServiceProtocol.encode(1, "{}"));
        var http = HttpClient.newBuilder().connectTimeout(WAIT).build();
        Throwable primary = null;
        try {
            stage = "tcp-no-first-packet";
            long start = System.nanoTime();
            try (var socket = connect(tcp)) { requireClosedWithoutPayload(socket); }
            measure(stage, start, millis); check(stage);

            stage = "ws-incomplete-http-head";
            start = System.nanoTime();
            try (var socket = connect(websocket)) {
                socket.getOutputStream().write(("GET /services HTTP/1.1\r\nHost: localhost\r\n"
                        + "Upgrade: websocket\r\n").getBytes(StandardCharsets.US_ASCII));
                socket.getOutputStream().flush();
                requireClosedWithoutPayload(socket);
            }
            measure(stage, start, millis); check(stage);

            stage = "ws-upgrade-without-authentication";
            start = System.nanoTime();
            try (var socket = connect(websocket)) { upgradeThenClose(socket); }
            measure(stage, start, millis); check(stage);

            if (millis == 400) {
                stage = "authenticated-tcp-ws-survive-initialization-deadline";
                authenticated(tcp, websocket, tokens.get("alice"), http, millis);
                check(stage);
                stage = "invalid-token-does-not-confirm-initialization";
                start = System.nanoTime();
                try (var invalid = new CapabilityWire(tcp, tokens.get("invalid"))) {
                    JsonObject rejected = invalid.call(snapshot());
                    require(rejected.keySet().equals(Set.of("ok", "errorCode"))
                            && rejected.getAsJsonPrimitive("ok").isBoolean() && !rejected.get("ok").getAsBoolean()
                            && "INVALID_OR_UNAUTHORIZED_REQUEST".equals(rejected.get("errorCode").getAsString()), "invalid-identity-rejected");
                    invalid.closedWithoutPayload();
                }
                measure(stage, start, millis); check(stage);
            }
        } catch (Throwable failure) {
            primary = failure;
            throw failure;
        } finally {
            http.shutdown();
            if (!http.awaitTermination(WAIT)) {
                http.shutdownNow();
                var cleanup = new IllegalStateException("http-client-termination");
                if (primary != null) primary.addSuppressed(cleanup); else throw cleanup;
            }
        }
        System.out.println("INITIALIZATION_ACCEPTANCE_OK " + millis);
    }

    private static void authenticated(final int tcp, final int websocket, final String token,
            final HttpClient http, final int millis) throws Exception {
        // Authenticate TCP before even opening WS: no unrelated setup consumes its first-auth budget.
        try (var first = new CapabilityWire(tcp, token)) {
            snapshot(first.call(snapshot()));
            try (var second = new Ws(http, websocket, token)) {
                second.snapshot();
                // A single finite quiet interval proves that initialization was completed rather
                // than refreshed by traffic. No reconnect, ping, retry, or fresh request during it.
                TimeUnit.MILLISECONDS.sleep(millis + 200L);
                snapshot(first.call(snapshot()));
                second.snapshot();
            }
        }
    }

    private static Socket connect(final int port) throws Exception {
        var socket = new Socket();
        try {
            socket.connect(new InetSocketAddress("127.0.0.1", port), 3000); socket.setSoTimeout(3000); return socket;
        } catch (Exception failure) {
            try { socket.close(); } catch (Exception cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    private static void requireClosedWithoutPayload(final Socket socket) throws Exception {
        // SocketTimeoutException is not SocketException: quiet/open does not count as closure.
        try { require(socket.getInputStream().read() == -1, "unexpected-payload-before-authentication"); }
        catch (SocketException reset) { require(socket.isConnected(), "reset-before-real-connect"); }
    }

    /** Real RFC 6455 Upgrade, followed only by an optional bounded close frame and actual EOF/reset. */
    private static void upgradeThenClose(final Socket socket) throws Exception {
        String request = "GET /services HTTP/1.1\r\nHost: localhost\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                + "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n";
        socket.getOutputStream().write(request.getBytes(StandardCharsets.US_ASCII)); socket.getOutputStream().flush();
        var headers = new ByteArrayOutputStream();
        while (!headers.toString(StandardCharsets.US_ASCII).endsWith("\r\n\r\n")) {
            int value = socket.getInputStream().read();
            require(value >= 0 && headers.size() < 8192, "complete-bounded-websocket-upgrade-required");
            headers.write(value);
        }
        String head = StandardCharsets.US_ASCII.newDecoder().decode(ByteBuffer.wrap(headers.toByteArray())).toString();
        require(head.startsWith("HTTP/1.1 101 "), "real-upgrade-status-required");
        var fields = new HashMap<String, String>();
        for (String line : head.split("\r\n")) {
            int separator = line.indexOf(':');
            if (separator > 0) require(fields.putIfAbsent(line.substring(0, separator).toLowerCase(java.util.Locale.ROOT),
                    line.substring(separator + 1).trim()) == null, "unique-upgrade-header");
        }
        require("s3pPLMBiTxaQ9kYGzzhZRbK+xOo=".equals(fields.get("sec-websocket-accept")), "real-upgrade-accept-key");
        int first;
        try { first = socket.getInputStream().read(); }
        catch (SocketException reset) { require(socket.isConnected(), "reset-before-upgrade"); return; }
        if (first == -1) return;
        require(first == 0x88, "only-final-websocket-close-no-application-message");
        int length = socket.getInputStream().read();
        require(length == 0 || length >= 2 && length <= 125, "unmasked-bounded-server-close");
        byte[] close = socket.getInputStream().readNBytes(length);
        require(close.length == length, "complete-server-close-frame");
        if (length >= 2) {
            int code = (close[0] & 255) * 256 + (close[1] & 255);
            require(code >= 1000 && code < 5000 && code != 1004 && code != 1005 && code != 1006 && code != 1015,
                    "valid-server-close-code");
            StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(close, 2, length - 2));
        }
        requireClosedWithoutPayload(socket);
    }

    private static void measure(final String name, final long start, final int millis) {
        long elapsed = System.nanoTime() - start;
        long minimum = TimeUnit.MILLISECONDS.toNanos(millis == 100 ? 70 : 300);
        require(elapsed >= minimum && elapsed < WAIT.toNanos(), "deadline-observation-outside-bounds");
        System.out.println("MEASURE " + name + " " + elapsed);
    }

    private static Map<String, String> tokens(final Path file) throws Exception {
        byte[] bytes;
        try (var input = Files.newInputStream(file)) { bytes = input.readNBytes(4097); }
        require(bytes.length <= 4096, "bounded-material");
        String text = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
        var result = new HashMap<String, String>();
        for (String line : text.lines().toList()) {
            String[] fields = line.split("\t", -1);
            require(fields.length == 2 && fields[1].matches("[A-Za-z0-9_-]{43}")
                    && result.putIfAbsent(fields[0], fields[1]) == null, "exact-material-rows");
        }
        require(result.keySet().equals(Set.of("alice", "bob", "operator", "invalid")), "exact-material-subjects");
        return result;
    }
    private static JsonObject snapshot() {
        var request = new JsonObject(); request.addProperty("operation", "snapshot"); return request;
    }
    private static void snapshot(final JsonObject response) {
        require(response.keySet().equals(Set.of("ok", "result")) && response.getAsJsonPrimitive("ok").isBoolean()
                && response.get("ok").getAsBoolean(), "authenticated-success-required");
        var result = response.getAsJsonObject("result");
        require(result.keySet().equals(Set.of("version", "payloadBase64"))
                && result.get("version").getAsString().equals("0")
                && result.getAsJsonPrimitive("payloadBase64").isString(), "unchanged-authenticated-snapshot");
        require(java.util.Base64.getDecoder().decode(result.get("payloadBase64").getAsString()).length <= ServiceProtocol.TEXT_BYTES,
                "bounded-snapshot-payload");
    }
    private static void check(final String code) { System.out.println("CHECK_OK " + code); }
    private static void require(final boolean valid, final String code) { if (!valid) throw new IllegalStateException(code); }

    /** One logical response in flight; real generated codec and explicit EOF/success distinction. */
    private static final class Ws implements WebSocket.Listener, AutoCloseable {
        private final ZeroBinaryFrameCodec codec = new ZeroBinaryFrameCodec(0, ServiceProtocol.TEXT_BYTES + 8);
        private final ArrayBlockingQueue<byte[]> replies = new ArrayBlockingQueue<>(1);
        private final AtomicReference<Throwable> failure = new AtomicReference<>();
        private final CompletableFuture<Void> closed = new CompletableFuture<>();
        private final ByteArrayOutputStream message = new ByteArrayOutputStream();
        private final String token;
        private final WebSocket socket;
        private boolean authenticated;
        private long requestId;

        Ws(final HttpClient http, final int port, final String token) throws Exception {
            this.token = token;
            var opening = http.newWebSocketBuilder().connectTimeout(WAIT)
                    .buildAsync(URI.create("ws://127.0.0.1:" + port + "/services"), this);
            try { socket = opening.get(3, TimeUnit.SECONDS); }
            catch (Exception error) {
                // A late successful upgrade must not leak when the observation has already failed.
                opening.whenComplete((late, ignored) -> { if (late != null) late.abort(); });
                opening.cancel(true);
                throw error;
            }
        }
        @Override public void onOpen(final WebSocket current) { current.request(1); }
        @Override public CompletionStage<?> onBinary(final WebSocket current, final ByteBuffer data, final boolean last) {
            try {
                require(data.remaining() <= ServiceProtocol.FRAME_BYTES - message.size(), "ws-message-budget");
                byte[] bytes = new byte[data.remaining()]; data.get(bytes); message.writeBytes(bytes);
                if (last) {
                    require(replies.offer(message.toByteArray()), "ws-response-queue-budget"); message.reset();
                }
                current.request(1);
            } catch (Throwable error) { failure.compareAndSet(null, error); current.abort(); closed.complete(null); }
            return CompletableFuture.completedFuture(null);
        }
        @Override public CompletionStage<?> onText(final WebSocket current, final CharSequence data, final boolean last) {
            failure.compareAndSet(null, new IllegalStateException("unexpected-text-message"));
            current.abort(); closed.complete(null); return CompletableFuture.completedFuture(null);
        }
        @Override public void onError(final WebSocket current, final Throwable error) {
            failure.compareAndSet(null, error); closed.complete(null);
        }
        @Override public CompletionStage<?> onClose(final WebSocket current, final int code, final String reason) {
            closed.complete(null); return CompletableFuture.completedFuture(null);
        }
        void snapshot() throws Exception {
            var envelope = new JsonObject(); envelope.addProperty("token", token);
            envelope.add("request", InitializationDeadlineClient.snapshot());
            long id = ++requestId;
            socket.sendBinary(ByteBuffer.wrap(codec.encode(ServiceProtocol.encode(id, envelope.toString()))), true)
                    .get(3, TimeUnit.SECONDS);
            byte[] bytes = replies.poll(3, TimeUnit.SECONDS);
            require(bytes != null && failure.get() == null, "actual-ws-response-required");
            var frame = codec.decode(bytes);
            require(frame.protocolId() == 910001 && frame.protocolVersion() == 2 && frame.flags() == 0
                    && frame.extensionLength() == 0, "ws-response-protocol");
            var body = ByteBuffer.wrap(frame.payload());
            require(body.remaining() > 8 && body.getLong() == id, "ws-response-correlation");
            InitializationDeadlineClient.snapshot(ServiceJson.parse(StandardCharsets.UTF_8.newDecoder().decode(body).toString()));
            authenticated = true;
        }
        @Override public void close() throws Exception {
            try {
                if (!closed.isDone()) {
                    socket.sendClose(WebSocket.NORMAL_CLOSURE, "done").get(3, TimeUnit.SECONDS);
                    closed.get(3, TimeUnit.SECONDS);
                }
                if (authenticated) require(failure.get() == null && replies.isEmpty(), "authenticated-ws-close-clean");
            } finally { socket.abort(); }
        }
    }
}
''';
