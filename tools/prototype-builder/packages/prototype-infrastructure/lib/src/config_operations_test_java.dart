/// 新组合根的启动失败、关闭及实际子进程测试。
const configOperationsTestJava = r'''package group.zn.zero.prototype.ops;
import java.nio.file.Files;
import java.nio.file.Path;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.Arrays;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
/** 配置根完整生命周期验收。 @author zn */
class ConfigOperationsContractTest {
    /** 隔离审计目录。 */
    @TempDir Path directory;
    /** 测试凭据仅在内存和子进程环境。 */
    private final String operator = UUID.randomUUID().toString(), reviewer = UUID.randomUUID().toString(), monitor = UUID.randomUUID().toString();
    private ConfigOperationsMain app(int gmPort, int monitorPort) {
        return new ConfigOperationsMain(gmPort, monitorPort, operator, reviewer, monitor, directory.resolve("audit.jsonl"), Path.of("config"));
    }
    @Test void invalidConfigNeverStartsListenersAndReleasesResources() {
        assertThrows(RuntimeException.class, () -> new ConfigOperationsMain(0, 0, operator, reviewer, monitor, directory.resolve("audit.jsonl"), directory));
        assertThrows(IllegalArgumentException.class, () -> new ConfigOperationsMain(0, 0, operator, operator, monitor, Path.of("config")));
        assertTrue(Thread.getAllStackTraces().keySet().stream().noneMatch(t -> t.isAlive() && t.getName().startsWith("config-live")));
    }
    @Test void gmBindFailureRollsBackActualMonitorPort() throws Exception {
        try (var occupied = new ServerSocket(0); var app = app(occupied.getLocalPort(), 0)) {
            assertThrows(RuntimeException.class, app::start);
            released(app.monitorPort()); assertFalse(app.monitorReady());
            assertThrows(IllegalStateException.class, app::start);
        }
    }
    @Test void monitorBindAndDamagedAuditFailClosed() throws Exception {
        try (var occupied = new ServerSocket(0); var app = app(0, occupied.getLocalPort())) {
            assertThrows(RuntimeException.class, app::start); assertFalse(app.monitorReady());
        }
        Files.writeString(directory.resolve("audit.jsonl"), "broken");
        assertThrows(RuntimeException.class, () -> app(0, 0));
    }
    @Test void closeAndStartRaceCannotReopen() throws Exception {
        try (var runtime = group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors.remoteIo("root-test")) {
            for (int i = 0; i < 8; i++) {
                try (var app = app(0, 0)) {
                    var start = CompletableFuture.runAsync(() -> {
                        try { app.start(); } catch (IllegalStateException closed) { assertFalse(app.monitorReady()); }
                    }, runtime.remoteIoExecutor());
                    app.close(); start.get(10, TimeUnit.SECONDS);
                    assertThrows(IllegalStateException.class, app::start);
                    if (app.monitorPort() > 0) released(app.monitorPort());
                }
            }
        }
    }
    @Test void actualProcessQueriesBothListenersAndResetsRevision() throws Exception {
        for (int attempt = 0; attempt < 2; attempt++) {
            Path output = directory.resolve("process-" + attempt + ".log");
            var builder = new ProcessBuilder(Path.of(System.getProperty("java.home"), "bin", "java").toString(), "-cp",
                    absoluteClasspath(), ConfigOperationsMain.class.getName(), Path.of("config").toAbsolutePath().toString(), "3");
            builder.directory(directory.toFile()); builder.redirectErrorStream(true); builder.redirectOutput(output.toFile());
            builder.environment().put("ZERO_GM_OPERATOR_TOKEN", operator);
            builder.environment().put("ZERO_GM_REVIEWER_TOKEN", reviewer);
            builder.environment().put("ZERO_MONITOR_BEARER_TOKEN", monitor);
            var process = builder.start();
            try (var client = HttpClient.newHttpClient()) {
                long until = System.nanoTime() + TimeUnit.SECONDS.toNanos(15);
                String line = "";
                while (process.isAlive() && System.nanoTime() < until) {
                    line = Files.readString(output);
                    if (line.contains("OPS_LISTEN")) break;
                    Thread.sleep(10);
                }
                var match = java.util.regex.Pattern.compile("gm=127[.]0[.]0[.]1:([0-9]+) monitor=127[.]0[.]0[.]1:([0-9]+)").matcher(line);
                assertTrue(match.find(), line);
                int gm = Integer.parseInt(match.group(1)), mon = Integer.parseInt(match.group(2));
                var config = get(client, gm, "/gm/config", operator);
                assertEquals(200, config.statusCode());
                assertEquals(1, com.google.gson.JsonParser.parseString(config.body()).getAsJsonObject().get("revision").getAsInt());
                assertEquals(401, get(client, gm, "/gm/config", monitor).statusCode());
                assertEquals(401, get(client, mon, "/metrics", operator).statusCode());
                assertEquals(200, get(client, mon, "/metrics", monitor).statusCode());
                assertTrue(process.waitFor(15, TimeUnit.SECONDS)); assertEquals(0, process.exitValue());
                released(gm); released(mon);
                String safe = Files.readString(output);
                for (String secret : List.of(operator, reviewer, monitor, directory.toString())) assertFalse(safe.contains(secret));
            } finally { if (process.isAlive()) { process.destroyForcibly(); process.waitFor(10, TimeUnit.SECONDS); } }
        }
    }
    private static String absoluteClasspath() {
        return Arrays.stream(System.getProperty("java.class.path").split(java.util.regex.Pattern.quote(java.io.File.pathSeparator)))
                .map(p -> Path.of(p).toAbsolutePath().toString()).collect(java.util.stream.Collectors.joining(java.io.File.pathSeparator));
    }
    private static HttpResponse<String> get(HttpClient client, int port, String path, String token) throws Exception {
        return client.send(HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + path)).timeout(Duration.ofSeconds(5))
                .header("Authorization", "Bearer " + token).GET().build(), HttpResponse.BodyHandlers.ofString());
    }
    private static void released(int port) throws Exception {
        assertTrue(port > 0);
        try (var socket = new ServerSocket()) { socket.setReuseAddress(true); socket.bind(new InetSocketAddress("127.0.0.1", port)); }
    }
}
''';
