/// 实际CSV、认证HTTP、失败回滚及端口复用。
const configMonitorContractTest = r'''package group.zn.zero.prototype.config;

import java.nio.file.Path;
import java.nio.file.Files;
import java.net.ServerSocket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;

/** 组合的真实资源验收，不依赖仓库测试制品。 @author zn */
class ConfigMonitorContractTest {
    /** 测试合成凭据，非运行凭据。 */
    private static final String TOKEN = "synthetic-config-monitor-0000000000";
    /** 无CSV的隔离目录。 */
    @TempDir Path missing;
    @Test void lifecycle() throws Exception {
        int port;
        var app = new ConfigMonitorMain(Path.of("config"), 0, TOKEN);
        try (app; var client = HttpClient.newHttpClient()) {
            assertFalse(app.ready());
            assertFalse(app.config().tables().isEmpty());
            assertThrows(UnsupportedOperationException.class, () -> app.config().tables().clear());
            app.start();
            port = app.port();
            long deadline = System.nanoTime() + Duration.ofSeconds(5).toNanos();
            while (!app.ready() && System.nanoTime() < deadline) { Thread.sleep(10); }
            assertTrue(app.ready());
            for (String path : new String[]{"/metrics", "/health", "/ready"}) {
                var uri = URI.create("http://127.0.0.1:" + port + path);
                assertEquals(401, client.send(HttpRequest.newBuilder(uri).build(), HttpResponse.BodyHandlers.ofString()).statusCode());
                assertEquals(200, client.send(HttpRequest.newBuilder(uri).header("Authorization", "Bearer " + TOKEN).build(),
                        HttpResponse.BodyHandlers.ofString()).statusCode());
            }
        }
        assertFalse(app.ready());
        app.close();
        assertThrows(IllegalStateException.class, app::start);
        try (var again = new ConfigMonitorMain(Path.of("config"), port, TOKEN)) { again.start(); }
    }
    @Test void invalidAndBindRollback() throws Exception {
        assertThrows(IllegalArgumentException.class, () -> new ConfigMonitorMain(null, 0, TOKEN));
        assertThrows(IllegalArgumentException.class, () -> new ConfigMonitorMain(missing, 65536, TOKEN));
        assertThrows(IllegalArgumentException.class, () -> new ConfigMonitorMain(missing, 0, null));
        assertThrows(IllegalArgumentException.class, () -> new ConfigMonitorMain(missing, -1, TOKEN));
        assertThrows(IllegalArgumentException.class, () -> new ConfigMonitorMain(missing, 0, "bad"));
        assertThrows(RuntimeException.class, () -> new ConfigMonitorMain(missing, 0, TOKEN));
        try (var occupied = new ServerSocket(0);
                var app = new ConfigMonitorMain(Path.of("config"), occupied.getLocalPort(), TOKEN)) {
            assertThrows(RuntimeException.class, app::start);
            assertFalse(app.ready());
            app.close();
        }
    }
    @Test void cliNormalAndFailure() throws Exception {
        assertEquals(0, process(Path.of("config"), "0", "1", true));
        assertEquals(1, process(missing, "0", "1", true));
        assertEquals(1, process(Path.of("config"), "0", "1", false));
        assertEquals(1, process(Path.of("config"), "0", "-1", true));
        assertEquals(1, process(Path.of("config"), "bad", "1", true));
    }
    private int process(Path root, String port, String seconds, boolean token) throws Exception {
        var log = missing.resolve("process.log");
        var builder = new ProcessBuilder(Path.of(System.getProperty("java.home"), "bin", "java").toString(),
            "-cp", System.getProperty("java.class.path"), ConfigMonitorMain.class.getName(), root.toString(), port, seconds);
        builder.environment().remove("ZERO_MONITOR_BEARER_TOKEN");
        if (token) { builder.environment().put("ZERO_MONITOR_BEARER_TOKEN", TOKEN); }
        var process = builder.redirectErrorStream(true).redirectOutput(log.toFile()).start();
        try {
            assertTrue(process.waitFor(15, java.util.concurrent.TimeUnit.SECONDS));
            assertFalse(Files.readString(log).contains(TOKEN));
            return process.exitValue();
        } finally { process.destroyForcibly(); }
    }
}
''';
