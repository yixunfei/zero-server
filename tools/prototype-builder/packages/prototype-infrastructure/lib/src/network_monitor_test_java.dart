/// 真实监听、监控认证、失败回滚和输入校验，独立于仓库测试制品。
const networkMonitorTestJava = r'''package group.zn.zero.prototype;

import group.zn.zero.net.ServerType;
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
class NetworkMonitorContractTest {
    private static final String TOKEN = "local-test-token-012345678901234567890";
    @Test void selectedListenersAndAuthenticatedMonitorCloseTogether() throws Exception {
        var ports = new EnumMap<ServerType, Integer>(ServerType.class);
        int monitoring;
        try (var app = new NetworkMonitorMain(HandlerServer.SELECTED, value -> value, 0, TOKEN);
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
            assertThrows(RuntimeException.class, () -> new NetworkMonitorMain(ports, value -> value, monitor, TOKEN));
            released(monitor); assertFalse(occupied.isClosed());
        }
    }
    @Test void monitorBindFailureNeverAcquiresBusinessListener() throws Exception {
        try (var occupied = socket(); var reserve = socket()) {
            int free = reserve.getLocalPort(); reserve.close();
            var ports = new EnumMap<ServerType, Integer>(ServerType.class); ports.putAll(HandlerServer.SELECTED);
            ports.put(ports.keySet().iterator().next(), free);
            assertThrows(RuntimeException.class, () -> new NetworkMonitorMain(ports, value -> value, occupied.getLocalPort(), TOKEN));
            released(free); assertFalse(occupied.isClosed());
        }
    }
    @Test void preflightRejectsInvalidInputsAndCliHasSafeExit() throws Exception {
        for (int port : new int[] {-1, 65536}) {
            assertThrows(IllegalArgumentException.class, () -> new NetworkMonitorMain(HandlerServer.SELECTED, v -> v, port, TOKEN));
            var invalid = new EnumMap<ServerType, Integer>(ServerType.class); invalid.putAll(HandlerServer.SELECTED);
            invalid.put(invalid.keySet().iterator().next(), port);
            assertThrows(IllegalArgumentException.class, () -> new NetworkMonitorMain(invalid, v -> v, 0, TOKEN));
        }
        assertThrows(IllegalArgumentException.class, () -> new NetworkMonitorMain(Map.of(), v -> v, 0, TOKEN));
        assertThrows(NullPointerException.class, () -> new NetworkMonitorMain(HandlerServer.SELECTED, null, 0, TOKEN));
        for (String token : new String[] {null, "short", "!".repeat(32)}) {
            assertThrows(IllegalArgumentException.class, () -> new NetworkMonitorMain(HandlerServer.SELECTED, v -> v, 0, token));
        }
        assertEquals(1, NetworkMonitorMain.execute(new String[0], TOKEN));
        assertEquals(1, NetworkMonitorMain.execute(new String[] {"bad"}, TOKEN));
        var input = System.in;
        try {
            System.setIn(new ByteArrayInputStream(new byte[0]));
            assertEquals(0, NetworkMonitorMain.execute(new String[] {"0"}, TOKEN));
        } finally { System.setIn(input); }
    }
    private static ServerSocket socket() throws Exception { return new ServerSocket(0, 1, InetAddress.getLoopbackAddress()); }
    private static void released(final int port) throws Exception {
        try (var socket = new ServerSocket(port, 1, InetAddress.getLoopbackAddress())) { assertEquals(port, socket.getLocalPort()); }
    }
}
''';
