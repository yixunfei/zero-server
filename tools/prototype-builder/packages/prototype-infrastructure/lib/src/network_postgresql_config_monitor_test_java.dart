import 'package:prototype_application/prototype_application.dart';
import 'config_csv_java.dart';

/// 独立组合的真实配置、工厂顺序、传输与失败回滚验收，不依赖仓库测试。
String networkPostgresqlConfigMonitorTestJava(ConfigCsvSchema schema) =>
    r'''package group.zn.zero.prototype;

import group.zn.zero.net.ServerType;
import group.zn.zero.data.postgresql.PostgresqlDriverSettings;
import java.sql.DriverManager;
import java.util.UUID;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import group.zn.zero.prototype.config.GameConfig;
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
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.EnumMap;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 配置与真实监听组合；临时目录独立，关闭后检查端口可复用。 @author zn */
@EnabledIfEnvironmentVariable(named = "ZERO_POSTGRESQL_URL", matches = ".+")
class NetworkPostgresqlConfigMonitorContractTest {
    private static final String TOKEN = "local-test-token-012345678901234567890";
    private final PostgresqlDriverSettings base = PostgresqlDriverSettings.fromSystemProperties();
    private final PostgresqlDriverSettings settings = new PostgresqlDriverSettings(base.jdbcUrl(), base.username(),
            base.password(), "zero_pg_config_" + UUID.randomUUID().toString().replace("-", ""));
    @AfterEach void cleanupOwnedTable() throws Exception {
        try (var connection = DriverManager.getConnection(base.jdbcUrl(), base.username(), base.password());
             var statement = connection.createStatement()) { statement.executeUpdate("drop table if exists " + settings.tableName()); }
    }
    private void assertTableAbsent() throws Exception {
        try (var connection = DriverManager.getConnection(base.jdbcUrl(), base.username(), base.password());
             var statement = connection.createStatement(); var rows = statement.executeQuery("select to_regclass('" + settings.tableName() + "')")) {
            rows.next(); assertEquals(null, rows.getString(1));
        }
    }
    /** 隔离CSV测试目录。 */
    @TempDir Path root;
    private void samples() throws Exception {
@COPY@
    }
    @Test void factoryOnceSnapshotStableAndEveryTransportUsesIt() throws Exception {
        samples();
        var calls = new AtomicInteger();
        var ports = new EnumMap<ServerType, Integer>(ServerType.class);
        try (var app = new NetworkPostgresqlConfigMonitorMain(root, HandlerServer.SELECTED, settings, (config, api) -> {
            calls.incrementAndGet();
            return name -> "配置😀 " + config.tables().stream().mapToInt(t -> t.rowCount()).sum() + ":" + name;
        }, 0, TOKEN)) {
            ports.put(ServerType.UDP, app.monitorPort());
            assertEquals(1, calls.get());
            assertSame(app.config(), app.config());
@EMPTY@
            assertEquals(0, GameConfig.load(root).tables().stream().mapToInt(t -> t.rowCount()).sum());
            for (var type : HandlerServer.SELECTED.keySet()) {
                int port = app.port(type); ports.put(type, port);
                assertEquals("配置😀 @ROWS@:中文", exchange(type, port, "中文"));
            }
            assertEquals(-1, app.port(ServerType.UDP));
            assertEquals(-1, app.port(ServerType.KCP));
            app.close(); app.close();
        }
        for (int port : ports.values()) released(port);
        try (var restarted = new NetworkPostgresqlConfigMonitorMain(root, HandlerServer.SELECTED, settings, (config, api) -> value -> value, 0, TOKEN)) {
            assertEquals(0, restarted.config().tables().stream().mapToInt(t -> t.rowCount()).sum());
        }
    }
    @Test void configurationAndFactoryFailuresLeavePortsFree() throws Exception {
        samples();
        var ports = new EnumMap<ServerType, Integer>(ServerType.class);
        for (var type : HandlerServer.SELECTED.keySet()) {
            try (var reserved = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
                ports.put(type, reserved.getLocalPort());
            }
        }
        var calls = new AtomicInteger();
        assertThrows(RuntimeException.class, () -> new NetworkPostgresqlConfigMonitorMain(root.resolve("missing"), ports, settings, (config, api) -> {
            calls.incrementAndGet(); return value -> value;
        }, 0, TOKEN));
        assertEquals(0, calls.get());
        assertTableAbsent();
        var csv = root.resolve("@FIRST_FILE@");
        byte[] originalCsv = Files.readAllBytes(csv);
        try {
            Files.writeString(csv, "unknown_header\nsecret-canary\n");
            assertThrows(RuntimeException.class, () -> new NetworkPostgresqlConfigMonitorMain(root, ports, settings, (config, api) -> {
                calls.incrementAndGet(); return api::execute;
            }, 0, TOKEN));
            assertEquals(0, calls.get()); assertTableAbsent();
        } finally { Files.write(csv, originalCsv); }
        assertThrows(IllegalStateException.class, () -> new NetworkPostgresqlConfigMonitorMain(root, ports, settings, (config, api) -> {
            throw new IllegalStateException("factory failed");
        }, 0, TOKEN));
        assertThrows(NullPointerException.class, () -> new NetworkPostgresqlConfigMonitorMain(root, ports, settings, (config, api) -> null, 0, TOKEN));
        for (int port : ports.values()) released(port);
    }
    @Test void bindingFailureReleasesEarlierListener() throws Exception {
        samples();
        var ports = new EnumMap<ServerType, Integer>(ServerType.class);
        ports.putAll(HandlerServer.SELECTED);
        var last = ports.containsKey(ServerType.WEBSOCKET) ? ServerType.WEBSOCKET : ServerType.TCP;
        try (var occupied = new ServerSocket(0, 1, InetAddress.getLoopbackAddress());
             var reserve = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
            int free = reserve.getLocalPort(); reserve.close();
            if (ports.size() == 2) ports.put(ServerType.TCP, free);
            ports.put(last, occupied.getLocalPort());
            assertThrows(RuntimeException.class, () -> new NetworkPostgresqlConfigMonitorMain(root, ports, settings, (config, api) -> value -> value, 0, TOKEN));
            released(free); assertFalse(occupied.isClosed());
        }
    }
    @Test void preflightAndCliExitPaths() throws Exception {
        samples();
        assertThrows(NullPointerException.class, () -> new NetworkPostgresqlConfigMonitorMain(null, HandlerServer.SELECTED, settings, (c, api) -> v -> v, 0, TOKEN));
        assertThrows(NullPointerException.class, () -> new NetworkPostgresqlConfigMonitorMain(root, HandlerServer.SELECTED, settings, null, 0, TOKEN));
        assertThrows(IllegalArgumentException.class, () -> new NetworkPostgresqlConfigMonitorMain(root, Map.of(), settings, (c, api) -> v -> v, 0, TOKEN));
        var invalid = new EnumMap<ServerType, Integer>(ServerType.class); invalid.putAll(HandlerServer.SELECTED);
        invalid.put(invalid.keySet().iterator().next(), -1);
        assertThrows(IllegalArgumentException.class, () -> new NetworkPostgresqlConfigMonitorMain(root, invalid, settings, (c, api) -> v -> v, 0, TOKEN));
        invalid.replaceAll((type, port) -> 65536);
        assertThrows(IllegalArgumentException.class, () -> new NetworkPostgresqlConfigMonitorMain(root, invalid, settings, (c, api) -> v -> v, 0, TOKEN));
        assertEquals(1, NetworkPostgresqlConfigMonitorMain.execute(new String[0], TOKEN));
        assertEquals(1, NetworkPostgresqlConfigMonitorMain.execute(new String[] {root.resolve("missing").toString(), "0"}, TOKEN));
        var original = System.in;
        String priorTable = System.getProperty(PostgresqlDriverSettings.TABLE_NAME_PROPERTY);
        try {
            System.setProperty(PostgresqlDriverSettings.TABLE_NAME_PROPERTY, settings.tableName());
            System.setIn(new java.io.ByteArrayInputStream(new byte[0]));
            assertEquals(0, NetworkPostgresqlConfigMonitorMain.execute(new String[] {root.toString(), "0"}, TOKEN));
        } finally {
            System.setIn(original);
            if (priorTable == null) System.clearProperty(PostgresqlDriverSettings.TABLE_NAME_PROPERTY);
            else System.setProperty(PostgresqlDriverSettings.TABLE_NAME_PROPERTY, priorTable);
        }
    }
    @Test void configFactoryPersistsItsInputAndRestartReadsIt() throws Exception {
        samples();
        var calls = new AtomicInteger();
        try (var app = new NetworkPostgresqlConfigMonitorMain(root, HandlerServer.SELECTED, settings, (config, api) -> {
            calls.incrementAndGet();
            int rows = config.tables().stream().mapToInt(t -> t.rowCount()).sum();
            String created = api.execute("{\"operation\":\"create\",\"domain\":\"documents\",\"id\":\"configured\",\"expectedVersion\":\"0\",\"operationId\":\"seed\",\"document\":{\"rows\":" + rows + "}}");
            assertTrue(created.contains("\"ok\":true"));
            return request -> { assertTrue(Thread.currentThread().isVirtual()); return api.execute(request); };
        }, 0, TOKEN)) {
            assertEquals(1, calls.get());
            for (var type : HandlerServer.SELECTED.keySet()) {
                assertTrue(exchange(type, app.port(type), "{\"operation\":\"read\",\"domain\":\"documents\",\"id\":\"configured\"}").contains("\"rows\":@ROWS@"));
            }
        }
        try (var app = new NetworkPostgresqlConfigMonitorMain(root, HandlerServer.SELECTED, settings, (config, api) -> api::execute, 0, TOKEN)) {
            var type = HandlerServer.SELECTED.keySet().iterator().next();
            assertTrue(exchange(type, app.port(type), "{\"operation\":\"read\",\"domain\":\"documents\",\"id\":\"configured\"}").contains("\"rows\":@ROWS@"));
        }
        String name = "zero-network-document:" + settings.tableName(); name = name.substring(0, Math.min(63, name.length()));
        try (var connection = DriverManager.getConnection(base.jdbcUrl(), base.username(), base.password());
             var statement = connection.createStatement(); var rows = statement.executeQuery("select count(*) from pg_stat_activity where application_name='" + name + "'")) {
            rows.next(); assertEquals(0, rows.getInt(1));
        }
    }
    @Test void invalidConfigNeverBindsMonitorOrCreatesTable() throws Exception {
        try (var reserve = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
            int port = reserve.getLocalPort(); reserve.close();
            var calls = new AtomicInteger();
            assertThrows(RuntimeException.class, () -> new NetworkPostgresqlConfigMonitorMain(root.resolve("missing"),
                    HandlerServer.SELECTED, settings, (config, api) -> { calls.incrementAndGet(); return api::execute; }, port, TOKEN));
            assertEquals(0, calls.get()); assertTableAbsent(); released(port);
        }
    }
    @Test void authenticatedMonitoringAndFactoryRollback() throws Exception {
        samples();
        try (var reserve = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
            int port = reserve.getLocalPort(); reserve.close();
            assertThrows(IllegalStateException.class, () -> new NetworkPostgresqlConfigMonitorMain(root, HandlerServer.SELECTED,
                    settings, (config, api) -> { throw new IllegalStateException("factory failed"); }, port, TOKEN));
            released(port);
        }
        try (var app = new NetworkPostgresqlConfigMonitorMain(root, HandlerServer.SELECTED, settings, (config, api) -> api::execute, 0, TOKEN);
             var http = HttpClient.newHttpClient()) {
            long deadline = System.nanoTime() + java.time.Duration.ofSeconds(10).toNanos();
            while (!app.ready() && System.nanoTime() < deadline) Thread.sleep(20);
            assertTrue(app.ready());
            for (String path : new String[] {"metrics", "health", "ready"}) {
                var uri = URI.create("http://127.0.0.1:" + app.monitorPort() + "/" + path);
                assertEquals(401, http.send(java.net.http.HttpRequest.newBuilder(uri).build(), java.net.http.HttpResponse.BodyHandlers.ofString()).statusCode());
                assertEquals(200, http.send(java.net.http.HttpRequest.newBuilder(uri).header("Authorization", "Bearer " + TOKEN).build(), java.net.http.HttpResponse.BodyHandlers.ofString()).statusCode());
            }
            app.close(); assertFalse(app.ready()); assertTrue(app.config().tables().size() > 0);
        }
    }
    @Test void invalidMonitorOptionsAreRejectedBeforeConfigIo() throws Exception {
        samples();
        for (int port : new int[] {-1, 65536}) {
            assertThrows(IllegalArgumentException.class, () -> new NetworkPostgresqlConfigMonitorMain(root.resolve("missing"), HandlerServer.SELECTED,
                    settings, (config, api) -> api::execute, port, TOKEN));
        }
        for (String token : new String[] {null, "short", "!".repeat(32)}) {
            assertThrows(IllegalArgumentException.class, () -> new NetworkPostgresqlConfigMonitorMain(root.resolve("missing"), HandlerServer.SELECTED,
                    settings, (config, api) -> api::execute, 0, token));
        }
        assertTableAbsent();
    }
    @Test void interruptedBusinessDrainStillClosesMonitorAndPool() throws Exception {
        samples();
        var entered = new java.util.concurrent.CountDownLatch(1); var release = new java.util.concurrent.CountDownLatch(1);
        var app = new NetworkPostgresqlConfigMonitorMain(root, HandlerServer.SELECTED, settings, (config, api) -> value -> {
            entered.countDown();
            try { release.await(); } catch (InterruptedException failure) { Thread.currentThread().interrupt(); }
            return value;
        }, 0, TOKEN);
        int monitoring = app.monitorPort();
        var type = HandlerServer.SELECTED.keySet().iterator().next(); int port = app.port(type);
        var response = CompletableFuture.runAsync(() -> {
            try { exchange(type, port, "waiting"); }
            catch (Exception closed) { assertEquals(0, entered.getCount()); }
        });
        try {
            assertTrue(entered.await(5, TimeUnit.SECONDS));
            Thread.currentThread().interrupt();
            try {
                assertThrows(RuntimeException.class, app::close);
                assertTrue(Thread.currentThread().isInterrupted());
            } finally { Thread.interrupted(); release.countDown(); }
            response.get(10, TimeUnit.SECONDS); assertFalse(app.ready()); released(port); released(monitoring);
        } finally { release.countDown(); app.close(); }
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
'''
        .replaceAll('@FIRST_FILE@', schema.tables.first.file)
        .replaceAll(
            '@COPY@',
            schema.tables
                .map((t) =>
                    '        Files.copy(Path.of("config", "${t.file}"), root.resolve("${t.file}"));')
                .join('\n'))
        .replaceAll(
            '@EMPTY@',
            schema.tables
                .map((t) =>
                    '            Files.writeString(root.resolve("${t.file}"), ${configJavaString('${t.fields.map((f) => f.name).join(',')}\n')});')
                .join('\n'))
        .replaceAll('@ROWS@', schema.tables.length.toString());
