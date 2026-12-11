import 'package:prototype_application/prototype_application.dart';
import 'config_csv_java.dart';

/// 独立组合的真实配置、工厂顺序、传输与失败回滚验收，不依赖仓库测试。
String networkConfigTestJava(ConfigCsvSchema schema) =>
    r'''package group.zn.zero.prototype;

import group.zn.zero.net.ServerType;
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
class NetworkConfigContractTest {
    /** 隔离CSV测试目录。 */
    @TempDir Path root;
    private void samples() throws Exception {
@COPY@
    }
    @Test void factoryOnceSnapshotStableAndEveryTransportUsesIt() throws Exception {
        samples();
        var calls = new AtomicInteger();
        var ports = new EnumMap<ServerType, Integer>(ServerType.class);
        try (var app = new NetworkConfigMain(root, HandlerServer.SELECTED, config -> {
            calls.incrementAndGet();
            return name -> "配置😀 " + config.tables().stream().mapToInt(t -> t.rowCount()).sum() + ":" + name;
        })) {
            assertEquals(1, calls.get());
            assertSame(app.config(), app.config());
@EMPTY@
            assertEquals(0, GameConfig.load(root).tables().stream().mapToInt(t -> t.rowCount()).sum());
            for (var type : HandlerServer.SELECTED.keySet()) {
                int port = app.port(type); ports.put(type, port);
                assertEquals("配置😀 @ROWS@:中文", exchange(type, port));
            }
            assertEquals(-1, app.port(ServerType.UDP));
            assertEquals(-1, app.port(ServerType.KCP));
            app.close(); app.close();
        }
        for (int port : ports.values()) released(port);
        try (var restarted = new NetworkConfigMain(root, HandlerServer.SELECTED, config -> value -> value)) {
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
        assertThrows(RuntimeException.class, () -> new NetworkConfigMain(root.resolve("missing"), ports, config -> {
            calls.incrementAndGet(); return value -> value;
        }));
        assertEquals(0, calls.get());
        assertThrows(IllegalStateException.class, () -> new NetworkConfigMain(root, ports, config -> {
            throw new IllegalStateException("factory failed");
        }));
        assertThrows(NullPointerException.class, () -> new NetworkConfigMain(root, ports, config -> null));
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
            assertThrows(RuntimeException.class, () -> new NetworkConfigMain(root, ports, config -> value -> value));
            released(free); assertFalse(occupied.isClosed());
        }
    }
    @Test void preflightAndCliExitPaths() throws Exception {
        samples();
        assertThrows(NullPointerException.class, () -> new NetworkConfigMain(null, HandlerServer.SELECTED, c -> v -> v));
        assertThrows(NullPointerException.class, () -> new NetworkConfigMain(root, HandlerServer.SELECTED, null));
        assertThrows(IllegalArgumentException.class, () -> new NetworkConfigMain(root, Map.of(), c -> v -> v));
        var invalid = new EnumMap<ServerType, Integer>(ServerType.class); invalid.putAll(HandlerServer.SELECTED);
        invalid.put(invalid.keySet().iterator().next(), -1);
        assertThrows(IllegalArgumentException.class, () -> new NetworkConfigMain(root, invalid, c -> v -> v));
        invalid.replaceAll((type, port) -> 65536);
        assertThrows(IllegalArgumentException.class, () -> new NetworkConfigMain(root, invalid, c -> v -> v));
        assertEquals(1, NetworkConfigMain.execute(new String[0]));
        assertEquals(1, NetworkConfigMain.execute(new String[] {root.resolve("missing").toString()}));
        var original = System.in;
        try {
            System.setIn(new java.io.ByteArrayInputStream(new byte[0]));
            assertEquals(0, NetworkConfigMain.execute(new String[] {root.toString()}));
        } finally { System.setIn(original); }
    }
    private static void released(int port) throws Exception {
        try (var socket = new ServerSocket(port, 1, InetAddress.getLoopbackAddress())) { assertTrue(socket.isBound()); }
    }
    private static String exchange(ServerType type, int port) throws Exception {
        var codec = new ZeroBinaryFrameCodec(0, 8192);
        byte[] request = codec.encode(GreetingProtocol.encode(41, "中文"));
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
