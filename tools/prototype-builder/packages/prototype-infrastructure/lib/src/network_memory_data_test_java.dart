/// 独立工程中验证真实业务与数据的组合边界。
const networkMemoryDataTestJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import group.zn.zero.data.json.DocumentErrorCode;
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
import java.util.EnumMap;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;


/** 真实业务入口与共享数据契约；不依赖外部服务。 @author zn */
class NetworkMemoryDataContractTest {
    @Test void sharedCrudCasReplayTombstoneAndRestartIsolation() throws Exception {
        var calls = new AtomicInteger();
        var ports = new EnumMap<ServerType, Integer>(ServerType.class);
        try (var app = new NetworkMemoryDataMain(HandlerServer.SELECTED, api -> {
            calls.incrementAndGet(); return api::execute;
        })) {
            assertEquals(1, calls.get());
            int index = 0;
            for (var type : HandlerServer.SELECTED.keySet()) {
                ports.put(type, app.port(type));
                var created = query(app, type, write("create", "shared" + index, "0", "a", "你好😀"));
                assertTrue(created.get("ok").getAsBoolean());
                index++;
            }
            for (var type : HandlerServer.SELECTED.keySet()) {
                for (int n = 0; n < index; n++) {
                    String id = "shared" + n;
                    var found = query(app, type, read(id));
                    assertEquals("你好😀", found.getAsJsonObject("result").getAsJsonObject("document").get("text").getAsString());
                    assertEquals(found, query(app, type, write("create", id, "0", "a", "你好😀")));
                    assertError(query(app, type, write("create", id, "0", "a", "different")), DocumentErrorCode.IDEMPOTENCY_CONFLICT);
                    assertError(query(app, type, write("update", id, "9", "stale", "bad")), DocumentErrorCode.VERSION_CONFLICT);
                }
            }
            var type = HandlerServer.SELECTED.keySet().iterator().next();
            var updated = query(app, type, write("update", "shared0", "1", "b", "new"));
            assertEquals("2", updated.getAsJsonObject("result").get("version").getAsString());
            String delete = "{\"operation\":\"delete\",\"domain\":\"documents\",\"id\":\"shared0\",\"expectedVersion\":\"2\",\"operationId\":\"c\"}";
            assertEquals(query(app, type, delete), query(app, type, delete));
            assertTrue(query(app, type, read("shared0")).getAsJsonObject("result").get("deleted").getAsBoolean());
            assertError(query(app, type, write("create", "shared0", "0", "d", "reuse")), DocumentErrorCode.VERSION_CONFLICT);
            try (var isolated = new NetworkMemoryDataMain(HandlerServer.SELECTED, api -> api::execute)) {
                assertError(query(isolated, type, read("shared0")), DocumentErrorCode.NOT_FOUND);
            }
            assertEquals(-1, app.port(ServerType.UDP)); assertEquals(-1, app.port(ServerType.KCP));
            app.close(); app.close();
        }
        for (int port : ports.values()) released(port);
        try (var restarted = new NetworkMemoryDataMain(HandlerServer.SELECTED, api -> api::execute)) {
            var type = HandlerServer.SELECTED.keySet().iterator().next();
            assertError(query(restarted, type, read("shared0")), DocumentErrorCode.NOT_FOUND);
        }
    }
    @Test void invalidJsonAndByteBudgetAreObservableAndDoNotChangeState() throws Exception {
        try (var app = new NetworkMemoryDataMain(HandlerServer.SELECTED, api -> api::execute)) {
            for (var type : HandlerServer.SELECTED.keySet()) {
                assertError(query(app, type, "{}"), DocumentErrorCode.INVALID_REQUEST);
                assertError(query(app, type, "{\"operation\":\"read\",\"operation\":\"read\",\"domain\":\"documents\",\"id\":\"a\"}"), DocumentErrorCode.INVALID_REQUEST);
                assertError(query(app, type, read("a").replace("documents", "other")), DocumentErrorCode.DOMAIN_NOT_FOUND);
                assertError(query(app, type, write("create", "large", "0", "a", "x".repeat(2500))), DocumentErrorCode.WRITE_UNKNOWN);
                assertError(query(app, type, read("large")), DocumentErrorCode.NOT_FOUND);
                var reply = query(app, type, write("create", "bounded", "0", "a", "x".repeat(1800)));
                assertTrue(reply.get("ok").getAsBoolean());
            }
        }
    }
    @Test void capacityIncludesTombstonesAndFactoryCanInjectBusiness() throws Exception {
        try (var app = new NetworkMemoryDataMain(HandlerServer.SELECTED, api -> {
            for (int n = 0; n < 1000; n++) {
                assertTrue(JsonParser.parseString(api.execute(write("create", "r" + n, "0", "a", "x"))).getAsJsonObject().get("ok").getAsBoolean());
            }
            return request -> { assertTrue(Thread.currentThread().isVirtual()); return api.execute(request); };
        })) {
            var type = HandlerServer.SELECTED.keySet().iterator().next();
            assertError(query(app, type, write("create", "overflow", "0", "a", "x")), DocumentErrorCode.WRITE_UNKNOWN);
            String delete = "{\"operation\":\"delete\",\"domain\":\"documents\",\"id\":\"r0\",\"expectedVersion\":\"1\",\"operationId\":\"b\"}";
            assertTrue(query(app, type, delete).get("ok").getAsBoolean());
            assertError(query(app, type, write("create", "overflow", "0", "a", "x")), DocumentErrorCode.WRITE_UNKNOWN);
            assertError(query(app, type, read("overflow")), DocumentErrorCode.NOT_FOUND);
        }
    }
    @Test void factoryAndBindingFailuresLeavePortsFree() throws Exception {
        var ports = new EnumMap<ServerType, Integer>(ServerType.class);
        for (var type : HandlerServer.SELECTED.keySet()) {
            try (var reserve = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) { ports.put(type, reserve.getLocalPort()); }
        }
        assertThrows(IllegalStateException.class, () -> new NetworkMemoryDataMain(ports, api -> { throw new IllegalStateException("factory failed"); }));
        assertThrows(NullPointerException.class, () -> new NetworkMemoryDataMain(ports, api -> null));
        for (int port : ports.values()) released(port);
        var last = ports.containsKey(ServerType.WEBSOCKET) ? ServerType.WEBSOCKET : ServerType.TCP;
        try (var occupied = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
            int free = ports.get(ServerType.TCP) == null ? ports.get(last) : ports.get(ServerType.TCP);
            ports.put(last, occupied.getLocalPort());
            assertThrows(RuntimeException.class, () -> new NetworkMemoryDataMain(ports, api -> api::execute));
            released(free); assertFalse(occupied.isClosed());
        }
    }
    @Test void preflightAndCliExitPaths() throws Exception {
        var calls = new AtomicInteger();
        assertThrows(NullPointerException.class, () -> new NetworkMemoryDataMain(HandlerServer.SELECTED, null));
        assertThrows(IllegalArgumentException.class, () -> new NetworkMemoryDataMain(Map.of(), api -> {
            calls.incrementAndGet(); return api::execute;
        }));
        assertEquals(0, calls.get());
        var invalid = new EnumMap<ServerType, Integer>(ServerType.class); invalid.putAll(HandlerServer.SELECTED);
        invalid.replaceAll((type, port) -> -1);
        assertThrows(IllegalArgumentException.class, () -> new NetworkMemoryDataMain(invalid, api -> api::execute));
        invalid.replaceAll((type, port) -> 65536);
        assertThrows(IllegalArgumentException.class, () -> new NetworkMemoryDataMain(invalid, api -> api::execute));
        assertEquals(1, NetworkMemoryDataMain.execute(new String[] {"bad"}));
        var original = System.in;
        try {
            System.setIn(new java.io.ByteArrayInputStream(new byte[0]));
            assertEquals(0, NetworkMemoryDataMain.execute(new String[0]));
        } finally { System.setIn(original); }
    }
    private static String write(String op, String id, String version, String operationId, String text) {
        return "{\"operation\":\"" + op + "\",\"domain\":\"documents\",\"id\":\"" + id
                + "\",\"expectedVersion\":\"" + version + "\",\"operationId\":\"" + operationId
                + "\",\"document\":{\"text\":\"" + text + "\"}}";
    }
    private static String read(String id) { return "{\"operation\":\"read\",\"domain\":\"documents\",\"id\":\"" + id + "\"}"; }
    private static JsonObject query(NetworkMemoryDataMain app, ServerType type, String text) throws Exception {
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
