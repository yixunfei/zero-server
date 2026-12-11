/// 生成工程以真实Mongo验证组合契约，缺少外部配置即失败，不跳过。
const networkMongoDataTestJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import group.zn.zero.data.json.DocumentErrorCode;
import group.zn.zero.data.mongo.MongoDriverSettings;
import group.zn.zero.net.ServerType;
import group.zn.zero.prototype.handler.GreetingProtocol;
import group.zn.zero.prototype.handler.HandlerServer;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.nio.ByteBuffer;
import group.zn.zero.data.mongo.MongoDataAdapter;
import group.zn.zero.data.json.JsonDocumentApi;
import java.time.Duration;
import java.nio.charset.StandardCharsets;
import java.util.HexFormat;
import java.util.concurrent.atomic.AtomicReference;
import java.util.EnumMap;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 仅操作本测试独有随机collection；不清理用户数据或数据库。 @author zn */
class NetworkMongoDataContractTest {
    /** 明确要求真实Mongo配置，缺失即失败，不把跳过当作验收。 */
    private final MongoDriverSettings settings = NetworkMongoDataMain.readSettings();
    /** 每个测试独有逻辑域，同时隔离真实物理collection。 */
    private final String domain = "network_test_" + UUID.randomUUID().toString().replace("-", "");
    private NetworkMongoDataMain open() {
        return new NetworkMongoDataMain(HandlerServer.SELECTED, settings, domain,
                api -> input -> NetworkMongoDataMain.executeDocument(api, input));
    }
    @AfterEach void dropOnlyOwnedCollection() {
        assertTrue(domain.startsWith("network_test_") && domain.length() == 45);
        try (var client = new MongoDataAdapter().createBoundedClient(settings, Duration.ofSeconds(2), 1)) {
            String name = "z_" + HexFormat.of().formatHex("mongo-v1".getBytes(StandardCharsets.UTF_8))
                    + "__" + HexFormat.of().formatHex(domain.getBytes(StandardCharsets.UTF_8));
            client.getDatabase(settings.databaseName()).getCollection(name).drop();
        }
    }
    @Test void sharedCrudCasReplayTombstoneAndRestartPersistence() throws Exception {
        var ports = new EnumMap<ServerType, Integer>(ServerType.class);
        try (var app = open()) {
            int index = 0;
            for (var type : HandlerServer.SELECTED.keySet()) {
                ports.put(type, app.port(type));
                assertTrue(query(app, type, write("create", "shared" + index++, "0", "a", "你好😀")).get("ok").getAsBoolean());
            }
            for (var type : HandlerServer.SELECTED.keySet()) {
                for (int n = 0; n < index; n++) {
                    var found = query(app, type, read("shared" + n));
                    assertEquals("你好😀", found.getAsJsonObject("result").getAsJsonObject("document").get("text").getAsString());
                    assertEquals(found, query(app, type, write("create", "shared" + n, "0", "a", "你好😀")));
                    assertError(query(app, type, write("create", "shared" + n, "0", "a", "other")), DocumentErrorCode.IDEMPOTENCY_CONFLICT);
                }
            }
            var type = HandlerServer.SELECTED.keySet().iterator().next();
            assertError(query(app, type, write("update", "shared0", "9", "stale", "bad")), DocumentErrorCode.VERSION_CONFLICT);
            assertEquals("2", query(app, type, write("update", "shared0", "1", "b", "new")).getAsJsonObject("result").get("version").getAsString());
            String delete = "{\"operation\":\"delete\",\"domain\":\"" + domain + "\",\"id\":\"shared0\",\"expectedVersion\":\"2\",\"operationId\":\"c\"}";
            assertEquals(query(app, type, delete), query(app, type, delete));
            assertError(query(app, type, write("create", "shared0", "0", "d", "reuse")), DocumentErrorCode.VERSION_CONFLICT);
            try (var second = open()) {
                assertTrue(query(second, type, read("shared0")).getAsJsonObject("result").get("deleted").getAsBoolean());
            }
            assertEquals(-1, app.port(ServerType.UDP)); assertEquals(-1, app.port(ServerType.KCP));
            app.close(); app.close();
        }
        for (int port : ports.values()) released(port);
        try (var restarted = open()) {
            var type = HandlerServer.SELECTED.keySet().iterator().next();
            assertTrue(query(restarted, type, read("shared0")).getAsJsonObject("result").get("deleted").getAsBoolean());
        }

    }
    @Test void invalidInputAndBudgetDoNotWrite() throws Exception {
        try (var app = open()) {
            var type = HandlerServer.SELECTED.keySet().iterator().next();
            assertError(query(app, type, "{}"), DocumentErrorCode.INVALID_REQUEST);
            assertError(query(app, type, read("a").replace(domain, "other")), DocumentErrorCode.DOMAIN_NOT_FOUND);
            assertError(query(app, type, write("create", "large", "0", "a", "中".repeat(800))), DocumentErrorCode.INVALID_REQUEST);
            assertError(query(app, type, read("large")), DocumentErrorCode.NOT_FOUND);
            assertTrue(query(app, type, write("create", "bounded", "0", "a", "x".repeat(1700))).get("ok").getAsBoolean());
        }
    }
    @Test void concurrentCasAcrossTwoInstancesHasOneWinner() throws Exception {
        try (var first = open(); var second = open()) {
            var type = HandlerServer.SELECTED.keySet().iterator().next();
            assertTrue(query(first, type, write("create", "race", "0", "create", "old")).get("ok").getAsBoolean());
            var gate = new CountDownLatch(1);
            var one = CompletableFuture.supplyAsync(() -> race(first, type, "one", gate));
            var two = CompletableFuture.supplyAsync(() -> race(second, type, "two", gate));
            gate.countDown();
            var a = one.get(5, TimeUnit.SECONDS); var b = two.get(5, TimeUnit.SECONDS);
            assertTrue(a.get("ok").getAsBoolean() != b.get("ok").getAsBoolean());
            assertError(a.get("ok").getAsBoolean() ? b : a, DocumentErrorCode.VERSION_CONFLICT);
            assertEquals("2", query(first, type, read("race")).getAsJsonObject("result").get("version").getAsString());
        }
    }
    private JsonObject race(NetworkMongoDataMain app, ServerType type, String op, CountDownLatch gate) {
        try { gate.await(); return query(app, type, write("update", "race", "1", op, op)); }
        catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new IllegalStateException(failure); }
        catch (Exception failure) { throw new IllegalStateException(failure); }
    }
    @Test void oversizedStoredResultUsesConservativeUnknownResponse() throws Exception {
        try (var app = new NetworkMongoDataMain(HandlerServer.SELECTED, settings, domain, api -> {
            assertTrue(JsonParser.parseString(api.execute(write("create", "external", "0", "a", "x".repeat(5000))))
                    .getAsJsonObject().get("ok").getAsBoolean());
            return request -> NetworkMongoDataMain.executeDocument(api, request);
        })) {
            var type = HandlerServer.SELECTED.keySet().iterator().next();
            assertError(query(app, type, read("external")), DocumentErrorCode.WRITE_UNKNOWN);
        }
    }
    @Test void factoryAndBindingFailuresReleaseResourcesAndPorts() throws Exception {
        var ports = new EnumMap<ServerType, Integer>(ServerType.class);
        for (var type : HandlerServer.SELECTED.keySet()) {
            try (var reserve = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) { ports.put(type, reserve.getLocalPort()); }
        }
        assertThrows(IllegalStateException.class, () -> new NetworkMongoDataMain(ports, settings, domain, api -> { throw new IllegalStateException("factory failed"); }));

        assertThrows(NullPointerException.class, () -> new NetworkMongoDataMain(ports, settings, domain, api -> null));

        for (int port : ports.values()) released(port);
        var last = ports.containsKey(ServerType.WEBSOCKET) ? ServerType.WEBSOCKET : ServerType.TCP;
        try (var occupied = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
            int free = ports.get(ServerType.TCP) == null ? ports.get(last) : ports.get(ServerType.TCP);
            ports.put(last, occupied.getLocalPort());
            assertThrows(RuntimeException.class, () -> new NetworkMongoDataMain(ports, settings, domain, api -> api::execute));
            released(free); assertFalse(occupied.isClosed());
        }

    }
    @Test void clientOutlivesDrainingBusinessAndRunsOnManagedIo() throws Exception {
        var entered = new CountDownLatch(1); var release = new CountDownLatch(1);
        var calls = new AtomicInteger();
        try (var app = new NetworkMongoDataMain(HandlerServer.SELECTED, settings, domain, api -> {
            calls.incrementAndGet(); return request -> {
                assertTrue(Thread.currentThread().isVirtual()); entered.countDown();
                try { if (!release.await(2, TimeUnit.SECONDS)) throw new IllegalStateException("release timeout"); }
                catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new IllegalStateException(failure); }
                return api.execute(request);
            };
        })) {
            assertEquals(1, calls.get());
            var type = HandlerServer.SELECTED.keySet().iterator().next();
            var response = CompletableFuture.supplyAsync(() -> {
                try { return query(app, type, write("create", "drain", "0", "a", "ok")); }
                catch (Exception failure) { throw new IllegalStateException(failure); }
            });
            assertTrue(entered.await(2, TimeUnit.SECONDS));
            var closing = CompletableFuture.runAsync(app::close);
            try { Thread.sleep(100); assertFalse(closing.isDone());  }
            finally { release.countDown(); }
            assertTrue(response.get(5, TimeUnit.SECONDS).get("ok").getAsBoolean());
            closing.get(10, TimeUnit.SECONDS);
        } finally { release.countDown(); }

    }
    @Test void unavailableStartupNeverCallsFactory() {
        var calls = new AtomicInteger();
        var invalid = new MongoDriverSettings("mongodb://127.0.0.1:1/?serverSelectionTimeoutMS=9000", settings.databaseName());
        long started = System.nanoTime();
        assertThrows(RuntimeException.class, () -> new NetworkMongoDataMain(HandlerServer.SELECTED, invalid, domain, api -> {
            calls.incrementAndGet(); return api::execute;
        }));
        assertEquals(0, calls.get());
        assertTrue(System.nanoTime() - started < TimeUnit.SECONDS.toNanos(8));
    }
    @Test void closedBorrowedApiFailsWithoutFallback() {
        var borrowed = new AtomicReference<JsonDocumentApi>();
        var app = new NetworkMongoDataMain(HandlerServer.SELECTED, settings, domain, api -> {
            borrowed.set(api); return api::execute;
        });
        app.close(); app.close();
        assertError(JsonParser.parseString(borrowed.get().execute(read("closed"))).getAsJsonObject(), DocumentErrorCode.READ_FAILED);
    }
    @Test void cliEofAndPreflight() throws Exception {
        assertThrows(NullPointerException.class, () -> new NetworkMongoDataMain(HandlerServer.SELECTED, settings, null));
        assertThrows(IllegalArgumentException.class, () -> new NetworkMongoDataMain(Map.of(), settings, domain, api -> api::execute));
        var invalid = new EnumMap<ServerType, Integer>(ServerType.class); invalid.putAll(HandlerServer.SELECTED);
        invalid.replaceAll((type, port) -> -1);
        assertThrows(IllegalArgumentException.class, () -> new NetworkMongoDataMain(invalid, settings, domain, api -> api::execute));
        invalid.replaceAll((type, port) -> 65536);
        assertThrows(IllegalArgumentException.class, () -> new NetworkMongoDataMain(invalid, settings, domain, api -> api::execute));
        assertEquals(1, NetworkMongoDataMain.execute(new String[] {"bad"}));
        var original = System.in;
        try {
            System.setIn(new java.io.ByteArrayInputStream(new byte[0]));
            assertEquals(0, NetworkMongoDataMain.execute(new String[0]));
        } finally { System.setIn(original); }
        assertThrows(IllegalArgumentException.class, () -> new NetworkMongoDataMain(HandlerServer.SELECTED,
                new MongoDriverSettings(settings.connectionString(), "invalid/database"), domain, api -> api::execute));
        assertThrows(IllegalArgumentException.class, () -> new NetworkMongoDataMain(HandlerServer.SELECTED,
                settings, "invalid/domain", api -> api::execute));
        assertThrows(IllegalArgumentException.class, () -> new NetworkMongoDataMain(HandlerServer.SELECTED,
                new MongoDriverSettings("mongodb://127.0.0.1:1/?w=0", settings.databaseName()), domain, api -> api::execute));
    }
    private String write(String op, String id, String version, String operationId, String text) {
        return "{\"operation\":\"" + op + "\",\"domain\":\"" + domain + "\",\"id\":\"" + id
                + "\",\"expectedVersion\":\"" + version + "\",\"operationId\":\"" + operationId
                + "\",\"document\":{\"text\":\"" + text + "\"}}";
    }
    private String read(String id) { return "{\"operation\":\"read\",\"domain\":\"" + domain + "\",\"id\":\"" + id + "\"}"; }
    private static JsonObject query(NetworkMongoDataMain app, ServerType type, String text) throws Exception {
        return JsonParser.parseString(exchange(type, app.port(type), text)).getAsJsonObject();
    }
    private static void assertError(JsonObject result, DocumentErrorCode code) {
        assertFalse(result.get("ok").getAsBoolean()); assertEquals(code.code(), result.get("errorCode").getAsString());
    }
    private static void released(int port) throws Exception {
        try (var socket = new ServerSocket(port, 1, InetAddress.getLoopbackAddress())) { assertTrue(socket.isBound()); }
    }
    private static String exchange(ServerType type, int port, String text) throws Exception {
        var codec = new ZeroBinaryFrameCodec(0, 8192);
        byte[] request = codec.encode(GreetingProtocol.encode(41, text));
        final byte[] response;
        if (type == ServerType.TCP) {
            try (var socket = new Socket("127.0.0.1", port)) {
                socket.setSoTimeout(5000);
                var output = new DataOutputStream(socket.getOutputStream());
                output.writeInt(request.length); output.write(request); output.flush();
                var input = new DataInputStream(socket.getInputStream());
                response = input.readNBytes(input.readInt());
            }
        } else {
            var received = new CompletableFuture<byte[]>();
            var bytes = new java.io.ByteArrayOutputStream();
            try (var client = HttpClient.newHttpClient()) {
                var ws = client.newWebSocketBuilder().buildAsync(URI.create("ws://127.0.0.1:" + port + "/business"),
                        new WebSocket.Listener() {
                            @Override public void onOpen(WebSocket socket) { socket.request(1); }
                            @Override public java.util.concurrent.CompletionStage<?> onBinary(WebSocket socket, ByteBuffer data, boolean last) {
                                byte[] part = new byte[data.remaining()]; data.get(part); bytes.writeBytes(part);
                                if (last) received.complete(bytes.toByteArray()); socket.request(1); return null;
                            }
                            @Override public void onError(WebSocket socket, Throwable failure) { received.completeExceptionally(failure); }
                        }).get(5, TimeUnit.SECONDS);
                try {
                    ws.sendBinary(ByteBuffer.wrap(request), true).get(5, TimeUnit.SECONDS);
                    response = received.get(5, TimeUnit.SECONDS);
                } finally { ws.abort(); }
            }
        }
        var decoded = GreetingProtocol.decode(codec.decode(response));
        assertEquals(41, decoded.requestId()); return decoded.text();
    }
}
''';
