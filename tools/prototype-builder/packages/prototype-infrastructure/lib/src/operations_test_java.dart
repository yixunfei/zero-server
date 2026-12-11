/// 真实回环监听、故障回滚与进程内状态验收；每个测试使用独立审计文件。
const localOperationsContractTest = r'''package group.zn.zero.prototype.ops;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import group.zn.zero.runtime.bootstrap.MonitoringExecutors;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import java.net.ServerSocket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.concurrent.CountDownLatch;
import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 组合根验收；端口断言均针对实际绑定值。 @author zn */
class LocalOperationsContractTest {
    /** 每次运行新建内存凭据，不写入产物。 */
    private final String operator = java.util.UUID.randomUUID().toString();
    /** 独立审核者。 */
    private final String reviewer = java.util.UUID.randomUUID().toString();
    /** 独立监控身份。 */
    private final String monitor = java.util.UUID.randomUUID().toString();
    /** 测试独占目录。 */
    @TempDir Path directory;

    @Test void rejectsCredentialsAndPortsBeforeListening() {
        assertThrows(IllegalArgumentException.class, () -> new LocalOperationsMain(0, 0, operator, operator, monitor));
        assertThrows(IllegalArgumentException.class, () -> new LocalOperationsMain(0, 0, null, reviewer, monitor));
        assertThrows(IllegalArgumentException.class, () -> new LocalOperationsMain(0, 0, operator, reviewer, "短".repeat(40)));
        assertThrows(IllegalArgumentException.class, () -> app(12345, 12345));
    }

    @Test void gmBindFailureRollsBackActualMonitorPort() throws Exception {
        try (var occupied = new ServerSocket(0); var app = app(occupied.getLocalPort(), 0)) {
            assertThrows(RuntimeException.class, app::start);
            assertTrue(app.monitorPort() > 0);
            released(app.monitorPort());
            assertFalse(app.monitorReady());
            assertThrows(IllegalStateException.class, app::start);
            assertDoesNotThrow(app::close);
        }
    }

    @Test void monitorBindFailureNeverStartsGm() throws Exception {
        try (var occupied = new ServerSocket(0); var app = app(0, occupied.getLocalPort())) {
            assertThrows(RuntimeException.class, app::start);
            assertFalse(app.monitorReady());
            assertThrows(IllegalStateException.class, app::start);
        }
    }

    @Test void schedulerFailureRollsBackListenerAndResources() throws Exception {
        int port;
        try (var reservation = new ServerSocket(0)) { port = reservation.getLocalPort(); }
        try (var app = app(0, port)) {
            var field = LocalOperationsMain.class.getDeclaredField("monitorResources");
            field.setAccessible(true);
            var resources = (MonitoringExecutors) field.get(app);
            resources.scheduler().shutdown();
            assertThrows(RuntimeException.class, app::start);
            assertTrue(resources.scheduler().isTerminated());
            assertFalse(app.monitorReady());
            released(port);
            assertThrows(IllegalStateException.class, app::start);
        }
    }

    @Test void damagedAuditRejectsConstruction() throws Exception {
        Files.writeString(directory.resolve("audit.jsonl"), "{broken\n");
        assertThrows(RuntimeException.class, () -> app(0, 0));
    }

    @Test void interruptedCloseStillReleasesListenersAndKeepsInterrupt() throws Exception {
        var app = app(0, 0);
        app.start(); int gmPort = app.gmPort(); int monitorPort = app.monitorPort();
        var field = LocalOperationsMain.class.getDeclaredField("monitorResources");
        field.setAccessible(true);
        var resources = (MonitoringExecutors) field.get(app);
        var running = new CountDownLatch(1);
        var release = new CountDownLatch(1);
        resources.httpExecutor().execute(() -> {
            running.countDown();
            try { release.await(); }
            catch (InterruptedException stopped) { Thread.currentThread().interrupt(); }
        });
        try {
            assertTrue(running.await(5, java.util.concurrent.TimeUnit.SECONDS));
            Thread.currentThread().interrupt();
            assertThrows(RuntimeException.class, app::close);
            assertTrue(Thread.currentThread().isInterrupted());
        } finally { Thread.interrupted(); release.countDown(); app.close(); }
        assertFalse(app.monitorReady());
        released(gmPort); released(monitorPort);
        assertThrows(IllegalStateException.class, app::start);
    }

    @Test void cleanupFailureStillStopsBothListenersAndExecutors() throws Exception {
        var app = app(0, 0);
        app.start();
        int gmPort = app.gmPort(); int monitorPort = app.monitorPort();
        var monitorField = LocalOperationsMain.class.getDeclaredField("monitor");
        monitorField.setAccessible(true);
        var service = monitorField.get(app);
        var taskField = service.getClass().getDeclaredField("task");
        taskField.setAccessible(true);
        ((java.util.concurrent.Future<?>) taskField.get(service)).cancel(true);
        taskField.set(service, java.lang.reflect.Proxy.newProxyInstance(getClass().getClassLoader(),
                new Class<?>[]{java.util.concurrent.ScheduledFuture.class}, (proxy, method, args) -> {
                    throw new IllegalStateException("injected cancel failure");
                }));
        assertThrows(RuntimeException.class, app::close);
        assertFalse(app.monitorReady());
        released(gmPort); released(monitorPort);
        assertDoesNotThrow(app::close);
        assertThrows(IllegalStateException.class, app::start);
    }

    @Test void startCloseRaceCannotReopen() throws Exception {
        for (int attempt = 0; attempt < 8; attempt++) {
            try (var app = app(0, 0)) {
                var gate = new CountDownLatch(1);
                var error = new java.util.concurrent.atomic.AtomicReference<Throwable>();
                Thread starter = Thread.ofPlatform().start(() -> {
                    try { gate.await(); app.start(); }
                    catch (IllegalStateException closed) { assertFalse(app.monitorReady()); }
                    catch (Throwable failure) { error.set(failure); }
                });
                gate.countDown(); app.close(); starter.join(15000);
                assertFalse(starter.isAlive()); assertNull(error.get());
                assertThrows(IllegalStateException.class, app::start);
                assertFalse(app.monitorReady());
                if (app.monitorPort() > 0) released(app.monitorPort());
            }
        }
    }

    @Test void maintenanceAndMonitoringRemainIndependentAcrossRestart() throws Exception {
        int gmPort; int monitorPort;
        try (var client = HttpClient.newHttpClient(); var app = app(0, 0)) {
            app.start(); gmPort = app.gmPort(); monitorPort = app.monitorPort();
            assertNotEquals(gmPort, monitorPort);
            for (String path : new String[]{"/metrics", "/health", "/ready"}) {
                assertEquals(401, get(client, monitorPort, path, operator).statusCode());
                assertEquals(401, get(client, monitorPort, path, reviewer).statusCode());
                assertEquals(401, get(client, monitorPort, path, null).statusCode());
            }
            assertEquals(401, get(client, gmPort, "/gm/maintenance", monitor).statusCode());
            assertEquals(200, get(client, gmPort, "/probe/traffic", operator).statusCode());
            var approval = post(client, gmPort, operation("/maintenance approve ON reason 0 key", "approve", ""), reviewer);
            assertEquals(200, approval.statusCode());
            String token = json(approval).getAsJsonObject("result").getAsJsonObject("data").get("approvalToken").getAsString();
            assertEquals(200, post(client, gmPort, operation("/maintenance set ON reason 0", "key", token), operator).statusCode());
            assertEquals(503, get(client, gmPort, "/probe/traffic", operator).statusCode());
            long until = System.nanoTime() + Duration.ofSeconds(15).toNanos();
            while (!app.monitorReady() && System.nanoTime() < until) Thread.sleep(20);
            assertEquals(200, get(client, monitorPort, "/ready", monitor).statusCode());
            assertTrue(get(client, monitorPort, "/metrics", monitor).body().contains("zero_jvm_memory_used_bytes"));
        }
        released(gmPort); released(monitorPort);
        try (var client = HttpClient.newHttpClient(); var restarted = app(gmPort, monitorPort)) {
            restarted.start();
            var status = json(get(client, gmPort, "/gm/maintenance", operator));
            assertEquals("OFF", status.get("mode").getAsString());
            assertEquals(0, status.get("revision").getAsInt());
        }
        String audit = Files.readString(directory.resolve("audit.jsonl"));
        for (String secret : new String[]{operator, reviewer, monitor}) assertFalse(audit.contains(secret));
    }

    private LocalOperationsMain app(int gmPort, int monitorPort) {
        return new LocalOperationsMain(gmPort, monitorPort, operator, reviewer, monitor, directory.resolve("audit.jsonl"));
    }
    private static void released(int port) throws Exception {
        assertTrue(port > 0);
        try (var socket = new ServerSocket()) {
            socket.setReuseAddress(true); socket.bind(new java.net.InetSocketAddress("127.0.0.1", port));
            assertEquals(port, socket.getLocalPort());
        }
    }
    private static HttpResponse<String> get(HttpClient client, int port, String path, String token) throws Exception {
        var request = HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + path)).timeout(Duration.ofSeconds(5));
        if (token != null) request.header("Authorization", "Bearer " + token);
        return client.send(request.GET().build(), HttpResponse.BodyHandlers.ofString());
    }
    private static HttpResponse<String> post(HttpClient client, int port, JsonObject body, String token) throws Exception {
        return client.send(HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + "/gm/operation"))
                .timeout(Duration.ofSeconds(5)).header("Authorization", "Bearer " + token).header("Content-Type", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString(body.toString())).build(), HttpResponse.BodyHandlers.ofString());
    }
    private static JsonObject json(HttpResponse<String> response) { return JsonParser.parseString(response.body()).getAsJsonObject(); }
    private static JsonObject operation(String command, String key, String token) {
        var body = new JsonObject();
        body.addProperty("traceId", "test-trace"); body.addProperty("correlationId", "test-correlation");
        body.addProperty("idempotencyKey", key); body.addProperty("command", command); body.addProperty("target", "server");
        body.addProperty("approvalToken", token); body.addProperty("secondReviewer", "local-reviewer"); body.addProperty("dryRun", false);
        return body;
    }
}
''';
