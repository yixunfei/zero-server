/// 真实监听、监控认证、失败回滚和输入校验，独立于仓库测试制品。
const networkPostgresqlMonitorTestJava = r'''package group.zn.zero.prototype;

import group.zn.zero.net.ServerType;
import group.zn.zero.data.postgresql.PostgresqlDriverSettings;
import java.sql.DriverManager;
import java.util.UUID;
import group.zn.zero.prototype.handler.GreetingProtocol;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.net.Socket;
import java.net.http.WebSocket;
import java.nio.ByteBuffer;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import group.zn.zero.prototype.handler.HandlerServer;
import java.io.ByteArrayInputStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.EnumMap;
import java.util.Map;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 验证同进程生命周期及监控语义；真实业务传输另由HandlerContractTest覆盖。 @author zn */
@EnabledIfEnvironmentVariable(named = "ZERO_POSTGRESQL_URL", matches = ".+")
class NetworkPostgresqlMonitorContractTest {
    private final PostgresqlDriverSettings base = PostgresqlDriverSettings.fromSystemProperties();
    private final PostgresqlDriverSettings settings = new PostgresqlDriverSettings(base.jdbcUrl(), base.username(),
            base.password(), "zero_pg_monitor_" + UUID.randomUUID().toString().replace("-", ""));
    @AfterEach void cleanupOwnedTable() throws Exception {
        try (var connection = DriverManager.getConnection(base.jdbcUrl(), base.username(), base.password());
             var statement = connection.createStatement()) {
            statement.executeUpdate("drop table if exists " + settings.tableName());
        }
    }
    private static final String TOKEN = "local-test-token-012345678901234567890";
    @Test void selectedListenersAndAuthenticatedMonitorCloseTogether() throws Exception {
        var ports = new EnumMap<ServerType, Integer>(ServerType.class);
        int monitoring;
        try (var app = new NetworkPostgresqlMonitorMain(HandlerServer.SELECTED, settings, api -> api::execute, 0, TOKEN);
             var http = HttpClient.newHttpClient()) {
            monitoring = app.monitorPort();
            for (var type : HandlerServer.SELECTED.keySet()) {
                assertTrue(app.port(type) > 0); ports.put(type, app.port(type));
            }
            assertEquals(-1, app.port(ServerType.KCP));
            long deadline = System.nanoTime() + Duration.ofSeconds(10).toNanos();
            while (!app.ready() && System.nanoTime() < deadline) { Thread.sleep(20); }
            assertTrue(app.ready());
            for (String path : new String[] {"metrics", "health", "ready"}) {
                var uri = URI.create("http://127.0.0.1:" + monitoring + "/" + path);
                assertEquals(401, http.send(HttpRequest.newBuilder(uri).timeout(Duration.ofSeconds(3)).build(), HttpResponse.BodyHandlers.ofString()).statusCode());
                var response = http.send(HttpRequest.newBuilder(uri).timeout(Duration.ofSeconds(3)).header("Authorization", "Bearer " + TOKEN).build(), HttpResponse.BodyHandlers.ofString());
                assertEquals(200, response.statusCode());
                if (path.equals("metrics")) { assertTrue(response.body().contains("jvm_")); }
            }
            app.close(); app.close(); assertFalse(app.ready());
        }
        released(monitoring);
        for (int port : ports.values()) { released(port); }
    }
    @Test void businessBindFailureRollsBackStartedMonitor() throws Exception {
        try (var occupied = socket(); var reserve = socket()) {
            int monitor = reserve.getLocalPort(); reserve.close();
            var ports = new EnumMap<ServerType, Integer>(ServerType.class); ports.putAll(HandlerServer.SELECTED);
            ports.put(ports.keySet().iterator().next(), occupied.getLocalPort());
            assertThrows(RuntimeException.class, () -> new NetworkPostgresqlMonitorMain(ports, settings, api -> api::execute, monitor, TOKEN));
            released(monitor); assertFalse(occupied.isClosed());
        }
    }
    @Test void monitorBindFailureNeverAcquiresBusinessListener() throws Exception {
        try (var occupied = socket(); var reserve = socket()) {
            int free = reserve.getLocalPort(); reserve.close();
            var ports = new EnumMap<ServerType, Integer>(ServerType.class); ports.putAll(HandlerServer.SELECTED);
            ports.put(ports.keySet().iterator().next(), free);
            assertThrows(RuntimeException.class, () -> new NetworkPostgresqlMonitorMain(ports, settings, api -> api::execute, occupied.getLocalPort(), TOKEN));
            released(free); assertFalse(occupied.isClosed());
            try (var connection = DriverManager.getConnection(base.jdbcUrl(), base.username(), base.password());
                 var statement = connection.createStatement();
                 var rows = statement.executeQuery("select to_regclass('" + settings.tableName() + "')")) {
                rows.next(); assertEquals(null, rows.getString(1));
            }
        }
    }
    @Test void preflightRejectsInvalidInputsAndCliHasSafeExit() throws Exception {
        for (int port : new int[] {-1, 65536}) {
            assertThrows(IllegalArgumentException.class, () -> new NetworkPostgresqlMonitorMain(HandlerServer.SELECTED, settings, api -> api::execute, port, TOKEN));
            var invalid = new EnumMap<ServerType, Integer>(ServerType.class); invalid.putAll(HandlerServer.SELECTED);
            invalid.put(invalid.keySet().iterator().next(), port);
            assertThrows(IllegalArgumentException.class, () -> new NetworkPostgresqlMonitorMain(invalid, settings, api -> api::execute, 0, TOKEN));
        }
        assertThrows(IllegalArgumentException.class, () -> new NetworkPostgresqlMonitorMain(Map.of(), settings, api -> api::execute, 0, TOKEN));
        assertThrows(NullPointerException.class, () -> new NetworkPostgresqlMonitorMain(HandlerServer.SELECTED, settings, null, 0, TOKEN));
        for (String token : new String[] {null, "short", "!".repeat(32)}) {
            assertThrows(IllegalArgumentException.class, () -> new NetworkPostgresqlMonitorMain(HandlerServer.SELECTED, settings, api -> api::execute, 0, token));
        }
        assertEquals(1, NetworkPostgresqlMonitorMain.execute(new String[0], TOKEN));
        assertEquals(1, NetworkPostgresqlMonitorMain.execute(new String[] {"bad"}, TOKEN));
        var input = System.in;
        String prior = System.getProperty(PostgresqlDriverSettings.TABLE_NAME_PROPERTY);
        try {
            System.setProperty(PostgresqlDriverSettings.TABLE_NAME_PROPERTY, settings.tableName());
            System.setIn(new ByteArrayInputStream(new byte[0]));
            assertEquals(0, NetworkPostgresqlMonitorMain.execute(new String[] {"0"}, TOKEN));
        } finally {
            System.setIn(input);
            if (prior == null) System.clearProperty(PostgresqlDriverSettings.TABLE_NAME_PROPERTY);
            else System.setProperty(PostgresqlDriverSettings.TABLE_NAME_PROPERTY, prior);
        }
    }
    @Test void databaseFailureRollsBackMonitorWithoutCallingFactory() throws Exception {
        try (var reserve = socket()) {
            int port = reserve.getLocalPort(); reserve.close();
            var calls = new AtomicInteger();
            var bad = new PostgresqlDriverSettings(base.jdbcUrl(), base.username(), "canary-invalid-secret", settings.tableName());
            assertThrows(RuntimeException.class, () -> new NetworkPostgresqlMonitorMain(HandlerServer.SELECTED, bad,
                    api -> { calls.incrementAndGet(); return api::execute; }, port, TOKEN));
            assertEquals(0, calls.get()); released(port);
        }
    }
    @Test void factoryFailureRollsBackStartedMonitorAndPool() throws Exception {
        try (var reserve = socket()) {
            int port = reserve.getLocalPort(); reserve.close();
            assertThrows(IllegalStateException.class, () -> new NetworkPostgresqlMonitorMain(HandlerServer.SELECTED, settings,
                    api -> { throw new IllegalStateException("user factory failed"); }, port, TOKEN));
            released(port);
            assertThrows(NullPointerException.class, () -> new NetworkPostgresqlMonitorMain(HandlerServer.SELECTED, settings,
                    api -> null, port, TOKEN));
            released(port);
            String name = "zero-network-document:" + settings.tableName();
            name = name.substring(0, Math.min(63, name.length()));
            try (var connection = DriverManager.getConnection(base.jdbcUrl(), base.username(), base.password());
                 var statement = connection.createStatement();
                 var rows = statement.executeQuery("select count(*) from pg_stat_activity where application_name='" + name + "'")) {
                rows.next(); assertEquals(0, rows.getInt(1));
            }
        }
    }
    @Test void drainingBusinessRetainsPoolAndMonitorUntilCompletion() throws Exception {
        var entered = new CountDownLatch(1); var release = new CountDownLatch(1); var calls = new AtomicInteger();
        try (var app = new NetworkPostgresqlMonitorMain(HandlerServer.SELECTED, settings, api -> {
            calls.incrementAndGet(); return request -> {
                assertTrue(Thread.currentThread().isVirtual()); entered.countDown();
                try { if (!release.await(2, TimeUnit.SECONDS)) throw new IllegalStateException("release timed out"); }
                catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new IllegalStateException(failure); }
                return NetworkPostgresqlDataMain.executeDocument(api, request);
            };
        }, 0, TOKEN); var http = HttpClient.newHttpClient()) {
            assertEquals(1, calls.get());
            var type = HandlerServer.SELECTED.keySet().iterator().next();
            var response = CompletableFuture.supplyAsync(() -> {
                try { return exchange(type, app.port(type), "{\"operation\":\"create\",\"domain\":\"documents\",\"id\":\"drain\",\"expectedVersion\":\"0\",\"operationId\":\"a\",\"document\":{\"ok\":true}}"); }
                catch (Exception failure) { throw new IllegalStateException(failure); }
            });
            assertTrue(entered.await(2, TimeUnit.SECONDS));
            var closing = CompletableFuture.runAsync(app::close);
            try {
                Thread.sleep(100); assertFalse(closing.isDone());
                var request = HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + app.monitorPort() + "/health"))
                        .timeout(Duration.ofSeconds(1)).header("Authorization", "Bearer " + TOKEN).build();
                assertEquals(200, http.send(request, HttpResponse.BodyHandlers.ofString()).statusCode());
            } finally { release.countDown(); }
            assertTrue(response.get(5, TimeUnit.SECONDS).contains("\"ok\":true"));
            closing.get(10, TimeUnit.SECONDS);
        } finally { release.countDown(); }
    }
    private static ServerSocket socket() throws Exception { return new ServerSocket(0, 1, InetAddress.getLoopbackAddress()); }
    private static void released(final int port) throws Exception {
        try (var socket = new ServerSocket(port, 1, InetAddress.getLoopbackAddress())) { assertEquals(port, socket.getLocalPort()); }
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
