/// Finite independent JVM client. Uses generated protocol + JDK WebSocket, no framework replacement.
const serviceMixedAdmissionFiles = <String, String>{
  'src/main/java/game/capabilities/MixedAdmissionClient.java': _client,
};

const _client = r'''package game.capabilities;

import com.google.gson.JsonObject;
import group.zn.zero.prototype.ServiceJson;
import group.zn.zero.prototype.ServiceProtocol;
import group.zn.zero.prototype.ServiceSettings;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import java.io.ByteArrayOutputStream;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.SocketException;
import java.net.SocketTimeoutException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.Set;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;

/** Two raw pre-handshake sockets + authenticated TCP/WS share a finite selected service budget. */
public final class MixedAdmissionClient {
    private static final Duration WAIT = Duration.ofSeconds(3);
    private String stage = "configuration";
    private MixedAdmissionClient() { }

    /** Paths and numeric public parameters only; errors never print credential/input values. */
    public static void main(final String[] args) {
        var run = new MixedAdmissionClient();
        try {
            require(args.length == 6, "six-arguments");
            run.execute(Integer.parseInt(args[0]), Integer.parseInt(args[1]), Path.of(args[2]),
                    Path.of(args[3]), args[4], Integer.parseInt(args[5]));
        } catch (Throwable failure) {
            System.err.println("MIXED_ADMISSION_FAILED " + run.stage + " " + failure.getClass().getSimpleName());
            System.exit(2);
        }
    }

    private void execute(final int tcp, final int ws, final Path tokens, final Path config,
            final String service, final int capacity) throws Exception {
        require(capacity == 4 || capacity == 6, "finite-capacity-fixture");
        var settings = ServiceSettings.load(config);
        require(settings.number(service + ".runtime.network.maxConnections") == capacity, "effective-capacity");
        require(settings.number(service + ".runtime.network.idleTimeoutMillis") == 60000, "idle-precondition");
        String token = token(tokens);
        var raw = new ArrayList<Socket>();
        var http = HttpClient.newBuilder().connectTimeout(WAIT).build();
        Throwable primary = null;
        try {
            stage = "fill-shared-capacity";
            // Later authenticated connections to each same listener establish accept order;
            // a successful connect alone is never counted as proof of admission.
            for (int index = 0; index < capacity - 2; index++) raw.add(connect(index % 2 == 0 ? tcp : ws));
            try (var activeTcp = new CapabilityWire(tcp, token); var activeWs = new Ws(http, ws, token)) {
                snapshot(activeTcp.call(snapshot())); activeWs.snapshot();
                check("authenticated-tcp-and-websocket-with-earlier-raw-peers");
                stage = "reject-both-listeners";
                reject(tcp); reject(ws);
                snapshot(activeTcp.call(snapshot())); activeWs.snapshot();
                for (var pending : raw) quietOpen(pending);
                check("combined-capacity-rejects-both-listeners");
                stage = "release-one-raw-peer";
                var released = raw.remove(0);
                try (released) {
                    released.shutdownOutput();
                    require(released.getInputStream().read() == -1, "release-peer-eof");
                }
                snapshot(activeTcp.call(snapshot())); activeWs.snapshot();
                stage = "single-cross-transport-replacement";
                try (var replacement = new Ws(http, ws, token)) {
                    replacement.snapshot();
                    reject(tcp); reject(ws);
                    snapshot(activeTcp.call(snapshot())); activeWs.snapshot(); replacement.snapshot();
                    check("released-tcp-slot-reused-by-one-websocket");
                }
                // Still-live original raw sockets would have been read before the authenticated
                // peers above. Half-close/EOF here rejects silent earlier capacity eviction.
                stage = "retained-pre-handshake-peers";
                for (var pending : raw) {
                    quietOpen(pending);
                    pending.shutdownOutput();
                    require(pending.getInputStream().read() == -1, "pending-peer-eof");
                }
                check("pre-handshake-peers-retained-until-explicit-close");
            }
        } catch (Throwable failure) {
            primary = failure;
            throw failure;
        } finally {
            Exception cleanup = null;
            for (var socket : raw) {
                try { socket.close(); }
                catch (Exception failure) { if (cleanup == null) cleanup = failure; else cleanup.addSuppressed(failure); }
            }
            http.shutdown();
            if (!http.awaitTermination(WAIT)) {
                http.shutdownNow();
                var failure = new IllegalStateException("http-client-termination");
                if (cleanup == null) cleanup = failure; else cleanup.addSuppressed(failure);
            }
            if (cleanup != null) { if (primary != null) primary.addSuppressed(cleanup); else throw cleanup; }
        }
        System.out.println("MIXED_ADMISSION_OK " + capacity);
    }

    private static Socket connect(final int port) throws Exception {
        var socket = new Socket();
        try { socket.connect(new InetSocketAddress("127.0.0.1", port), 3000); socket.setSoTimeout(3000); return socket; }
        catch (Exception failure) { try { socket.close(); } catch (Exception cleanup) { failure.addSuppressed(cleanup); } throw failure; }
    }
    private static void reject(final int port) throws Exception {
        // Connect refusal or timeout fails. Only a connected peer's EOF/reset is rejection evidence.
        try (var socket = connect(port)) {
            try { require(socket.getInputStream().read() == -1, "excess-payload"); }
            catch (SocketException reset) { require(reset.getMessage() != null, "reset-without-context"); }
        }
    }
    private static void quietOpen(final Socket socket) throws Exception {
        socket.setSoTimeout(100);
        try { socket.getInputStream().read(); throw new IllegalStateException("raw-peer-data-or-early-eof"); }
        catch (SocketTimeoutException expectedQuiet) { return; /* Quiet only; never admission rejection. */ }
        finally { socket.setSoTimeout(3000); }
    }
    private static JsonObject snapshot() { var request = new JsonObject(); request.addProperty("operation", "snapshot"); return request; }
    private static void snapshot(final JsonObject response) {
        require(response.keySet().equals(Set.of("ok", "result")) && response.get("ok").isJsonPrimitive()
                && response.getAsJsonPrimitive("ok").isBoolean() && response.get("ok").getAsBoolean(), "authenticated-snapshot");
        var result = response.getAsJsonObject("result");
        require(result.keySet().equals(Set.of("version", "payloadBase64"))
                && result.get("version").getAsString().equals("0"), "unchanged-snapshot");
    }
    private static String token(final Path file) throws Exception {
        byte[] bytes;
        try (var input = Files.newInputStream(file)) { bytes = input.readNBytes(4097); }
        require(bytes.length <= 4096, "bounded-material");
        var text = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
        var values = new HashMap<String, String>();
        for (var line : text.lines().toList()) {
            var fields = line.split("\t", -1);
            require(fields.length == 2 && fields[1].matches("[A-Za-z0-9_-]{43}")
                    && values.putIfAbsent(fields[0], fields[1]) == null, "material-shape");
        }
        require(values.keySet().equals(Set.of("alice", "bob", "operator", "invalid")), "material-subjects");
        return values.get("alice");
    }
    private static void require(final boolean valid, final String code) { if (!valid) throw new IllegalStateException(code); }
    private static void check(final String name) { System.out.println("CHECK_OK " + name); }

    /** One in-flight read-only request, bounded binary aggregation and queue; never logs payload. */
    private static final class Ws implements WebSocket.Listener, AutoCloseable {
        private final ZeroBinaryFrameCodec codec = new ZeroBinaryFrameCodec(0, ServiceProtocol.TEXT_BYTES + 8);
        private final ArrayBlockingQueue<byte[]> replies = new ArrayBlockingQueue<>(1);
        private final AtomicReference<Throwable> failure = new AtomicReference<>();
        private final CompletableFuture<Void> closed = new CompletableFuture<>();
        private final ByteArrayOutputStream message = new ByteArrayOutputStream();
        private final String token;
        private final WebSocket socket;
        private long requestId;
        Ws(final HttpClient http, final int port, final String token) throws Exception {
            this.token = token;
            socket = http.newWebSocketBuilder().connectTimeout(WAIT)
                    .buildAsync(URI.create("ws://127.0.0.1:" + port + "/services"), this).get(3, TimeUnit.SECONDS);
        }
        @Override public void onOpen(final WebSocket webSocket) { webSocket.request(1); }
        @Override public CompletionStage<?> onBinary(final WebSocket webSocket, final ByteBuffer data, final boolean last) {
            try {
                require(data.remaining() <= ServiceProtocol.FRAME_BYTES - message.size(), "ws-frame-budget");
                byte[] bytes = new byte[data.remaining()]; data.get(bytes); message.writeBytes(bytes);
                if (last) { require(replies.offer(message.toByteArray()), "ws-reply-queue"); message.reset(); }
                webSocket.request(1);
            } catch (Throwable problem) { failure.compareAndSet(null, problem); webSocket.abort(); }
            return CompletableFuture.completedFuture(null);
        }
        @Override public CompletionStage<?> onText(final WebSocket webSocket, final CharSequence data, final boolean last) {
            failure.compareAndSet(null, new IllegalStateException("unexpected-ws-text")); webSocket.abort();
            return CompletableFuture.completedFuture(null);
        }
        @Override public void onError(final WebSocket webSocket, final Throwable error) { failure.compareAndSet(null, error); closed.completeExceptionally(error); }
        @Override public CompletionStage<?> onClose(final WebSocket webSocket, final int code, final String reason) {
            closed.complete(null); return CompletableFuture.completedFuture(null);
        }
        void snapshot() throws Exception {
            var envelope = new JsonObject(); envelope.addProperty("token", token); envelope.add("request", MixedAdmissionClient.snapshot());
            long id = ++requestId;
            socket.sendBinary(ByteBuffer.wrap(codec.encode(ServiceProtocol.encode(id, envelope.toString()))), true).get(3, TimeUnit.SECONDS);
            byte[] bytes = replies.poll(3, TimeUnit.SECONDS);
            require(failure.get() == null && bytes != null, "ws-response-required");
            var frame = codec.decode(bytes);
            require(frame.protocolId() == 910001 && frame.protocolVersion() == 2 && frame.flags() == 0 && frame.extensionLength() == 0,
                    "ws-response-protocol");
            var payload = ByteBuffer.wrap(frame.payload()); require(payload.remaining() > 8 && payload.getLong() == id, "ws-correlation");
            MixedAdmissionClient.snapshot(ServiceJson.parse(StandardCharsets.UTF_8.newDecoder().decode(payload).toString()));
        }
        @Override public void close() throws Exception {
            try { socket.sendClose(WebSocket.NORMAL_CLOSURE, "done").get(3, TimeUnit.SECONDS); closed.get(3, TimeUnit.SECONDS); }
            finally { socket.abort(); }
            require(failure.get() == null && replies.isEmpty(), "ws-close-clean");
        }
    }
}
''';
