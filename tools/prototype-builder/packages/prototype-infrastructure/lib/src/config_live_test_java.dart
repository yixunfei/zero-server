/// 独立生成工程的异步状态机、真实 HTTP 和并发读取验收。
const configLiveTestJava = r'''package group.zn.zero.prototype.config;
import group.zn.zero.prototype.gm.GmComponent;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import java.nio.file.Files;
import java.nio.file.Path;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertTrue;
/** 真实 HTTP 与状态生命周期验收；资源由测试关闭。 @author zn */
class ConfigLiveContractTest {
    /** 隔离的配置和审计目录。 */
    @TempDir Path root;
    /** 仅测试内存凭据。 */
    private static final String OP = "o".repeat(40), REVIEW = "r".repeat(40);
    private void samples() throws Exception {
        int count = 0;
        try (var files = Files.newDirectoryStream(Path.of("config"), "*.csv")) {
            for (var file : files) { Files.copy(file, root.resolve(file.getFileName())); count++; }
        }
        assertTrue(count > 0);
    }
    private void emptyTables() throws Exception {
        try (var files = Files.newDirectoryStream(Path.of("config"), "*.csv")) {
            for (var file : files) {
                String header = Files.readString(file).split("\r?\n", 2)[0];
                Files.writeString(root.resolve(file.getFileName()), header + "\n");
            }
        }
    }
    private Path first() throws Exception {
        try (var files = Files.newDirectoryStream(Path.of("config"), "*.csv")) { return root.resolve(files.iterator().next().getFileName()); }
    }
    @Test void realHttpApprovalPreparedBytesPublishReplayAndConcurrentReaders() throws Exception {
        samples();
        try (var runtime = ZeroRuntimeExecutors.remoteIo("config-test"); var client = HttpClient.newHttpClient()) {
            var service = new ConfigLiveService(GameConfig.load(root), runtime.remoteIoExecutor(), () -> GameConfig.loadOnManagedIo(root), Clock.systemUTC());
            var old = service.current();
            try (var gm = new GmComponent(0, OP, REVIEW, root.resolve("audit.jsonl"), new ConfigGmCapability(service))) {
                gm.start(); int port = gm.port();
                assertEquals(401, get(client, port, "/gm/config", "invalid").statusCode());
                assertEquals(403, post(client, port, "/config prepare", "denied", "", false, REVIEW).statusCode());
                assertEquals(200, post(client, port, "/config prepare", "dry", "", true, OP).statusCode());
                assertTrue(service.tasks().isEmpty());
                emptyTables();
                var prepared = post(client, port, "/config prepare", "prepare", "", false, OP);
                assertEquals(200, prepared.statusCode(), prepared.body());
                String id = data(prepared).get("taskId").getAsString();
                await(service, ConfigLiveService.Status.READY);
                var task = service.tasks().getLast();
                assertNull(service.approve(id, task.digest(), 0, "stale"));
                assertFalse(service.matches(id, task.digest(), 0));
                String intent = id + " " + task.digest() + " 1";
                assertEquals(403, post(client, port, "/config approve " + intent + " pub", "self", "", false, OP).statusCode());
                var issued = post(client, port, "/config approve " + intent + " pub", "approve", "", false, REVIEW);
                assertEquals(200, issued.statusCode(), issued.body());
                String token = data(issued).get("approvalToken").getAsString();
                Files.writeString(first(), "private-canary");
                assertNotEquals(200, post(client, port, "/config publish " + intent, "wrong-key", token, false, OP).statusCode());
                String maintenance = data(post(client, port, "/maintenance approve ON reason 0 maintenance", "ma", "", false, REVIEW)).get("approvalToken").getAsString();
                assertEquals(403, post(client, port, "/config publish " + intent, "pub", maintenance, false, OP).statusCode());
                assertEquals(200, post(client, port, "/maintenance set ON reason 0", "maintenance", maintenance, false, OP).statusCode());
                assertEquals(200, post(client, port, "/config publish " + intent, "pub", token, true, OP).statusCode());
                assertEquals(1, service.current().revision());
                var readers = java.util.stream.IntStream.range(0, 16).mapToObj(i -> CompletableFuture.runAsync(() -> {
                    for (int j = 0; j < 10000; j++) {
                        var view = service.current(); long count = view.revision() == 1 ? 1 : 0;
                        view.config().tables().forEach(t -> assertEquals(count, t.rowCount()));
                    }
                }, runtime.remoteIoExecutor())).toList();
                var published = post(client, port, "/config publish " + intent, "pub", token, false, OP);
                assertEquals(200, published.statusCode(), published.body());
                for (var reader : readers) reader.get(10, TimeUnit.SECONDS);
                assertEquals(200, post(client, port, "/config publish " + intent, "pub", token, false, OP).statusCode());
                assertNotEquals(200, post(client, port, "/config prepare", "pub", "", false, OP).statusCode());
                assertEquals(2, service.current().revision());
                assertEquals(ConfigLiveService.Status.PUBLISHED, service.tasks().getLast().status());
                old.config().tables().forEach(t -> assertEquals(1, t.rowCount()));
                service.current().config().tables().forEach(t -> assertEquals(0, t.rowCount()));
                assertFalse(get(client, port, "/gm/config/tasks", OP).body().contains("private-canary"));
                emptyTables();
            }
            var restarted = new ConfigLiveService(GameConfig.load(root), runtime.remoteIoExecutor(), () -> GameConfig.loadOnManagedIo(root), Clock.systemUTC());
            assertEquals(1, restarted.current().revision()); assertTrue(restarted.tasks().isEmpty()); restarted.closeAdmission();
        }
    }
    @Test void noChangeFailureCapacityAndLateCompletion() throws Exception {
        samples(); var initial = GameConfig.load(root);
        var queued = new ArrayList<Runnable>();
        var service = new ConfigLiveService(initial, queued::add, () -> GameConfig.loadOnManagedIo(root), Clock.systemUTC());
        assertNotNull(service.prepare("one")); assertNull(service.prepare("busy"));
        queued.removeFirst().run(); assertEquals(ConfigLiveService.Status.NO_CHANGE, service.tasks().getLast().status());
        Files.writeString(first(), "bad"); service.prepare("bad"); queued.removeFirst().run();
        assertEquals(ConfigLiveService.Status.FAILED, service.tasks().getLast().status()); assertSame(initial, service.current().config());
        emptyTables(); service.prepare("late"); service.closeAdmission(); queued.removeFirst().run();
        assertEquals(ConfigLiveService.Status.DISCARDED, service.tasks().getLast().status()); assertSame(initial, service.current().config());
        var full = new ConfigLiveService(initial, Runnable::run, () -> initial, Clock.systemUTC());
        for (int i = 0; i < 256; i++) assertNotNull(full.prepare("k" + i));
        assertNull(full.prepare("overflow")); assertEquals(256, full.tasks().size());
        var rejected = new ConfigLiveService(initial, command -> { throw new RejectedExecutionException("test"); }, () -> initial, Clock.systemUTC());
        assertNotNull(rejected.prepare("rejected"));
        assertEquals(ConfigLiveService.Status.FAILED, rejected.tasks().getLast().status());
    }
    @Test void blockedLoaderDoesNotBlockQueriesAndCloseDiscardsCompletion() throws Exception {
        samples(); var initial = GameConfig.load(root); emptyTables(); var changed = GameConfig.load(root);
        var entered = new CountDownLatch(1); var release = new CountDownLatch(1);
        try (var runtime = ZeroRuntimeExecutors.remoteIo("blocked-config-test"); var client = HttpClient.newHttpClient()) {
            var service = new ConfigLiveService(initial, runtime.remoteIoExecutor(), () -> {
                entered.countDown();
                try { if (!release.await(10, TimeUnit.SECONDS)) throw new IllegalStateException("test timeout"); }
                catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new IllegalStateException("interrupted", failure); }
                return changed;
            }, Clock.systemUTC());
            try (var gm = new GmComponent(0, OP, REVIEW, root.resolve("audit.jsonl"), new ConfigGmCapability(service))) {
                gm.start();
                assertEquals(200, post(client, gm.port(), "/config prepare", "prepare", "", false, OP).statusCode());
                assertTrue(entered.await(5, TimeUnit.SECONDS));
                assertEquals(200, get(client, gm.port(), "/gm/config/tasks", OP).statusCode());
                assertEquals(200, get(client, gm.port(), "/probe/traffic", OP).statusCode());
                gm.closeAdmission(); release.countDown();
                await(service, ConfigLiveService.Status.DISCARDED);
                assertSame(initial, service.current().config());
            } finally { release.countDown(); }
        }
    }
    @Test void expiryDiscardAndMaintenanceBarrier() throws Exception {
        samples(); var initial = GameConfig.load(root); emptyTables(); var changed = GameConfig.load(root);
        var clock = new MutableClock();
        var service = new ConfigLiveService(initial, Runnable::run, () -> changed, clock);
        String id = service.prepare("one"); var task = service.tasks().getLast();
        String token = service.approve(id, task.digest(), 1, "pub"); assertNotNull(token);
        var maintenance = new group.zn.zero.prototype.gm.MaintenanceState();
        assertFalse(service.publish(maintenance, token, id, task.digest(), 1, "pub"));
        clock.now = clock.now.plusSeconds(600);
        assertEquals(ConfigLiveService.Status.EXPIRED, service.tasks().getLast().status()); assertFalse(service.hasApproval(token));
        String second = service.prepare("two"); assertTrue(service.discard(second));
        assertEquals(ConfigLiveService.Status.DISCARDED, service.tasks().getLast().status()); assertNull(service.approve(second, task.digest(), 1, "pub"));
    }
    private static void await(ConfigLiveService service, ConfigLiveService.Status status) throws Exception {
        long end = System.nanoTime() + TimeUnit.SECONDS.toNanos(10);
        while (service.tasks().getLast().status() == ConfigLiveService.Status.PREPARING && System.nanoTime() < end) Thread.sleep(10);
        assertEquals(status, service.tasks().getLast().status());
    }
    private static JsonObject data(HttpResponse<String> response) { return JsonParser.parseString(response.body()).getAsJsonObject().getAsJsonObject("result").getAsJsonObject("data"); }
    private static HttpResponse<String> get(HttpClient client, int port, String route, String bearer) throws Exception {
        return client.send(HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + route)).header("Authorization", "Bearer " + bearer).GET().build(), HttpResponse.BodyHandlers.ofString());
    }
    private static HttpResponse<String> post(HttpClient client, int port, String command, String key, String token, boolean dry, String bearer) throws Exception {
        var json = new JsonObject();
        json.addProperty("traceId", "config-test"); json.addProperty("correlationId", "config-test"); json.addProperty("command", command);
        json.addProperty("target", "server"); json.addProperty("idempotencyKey", key); json.addProperty("approvalToken", token);
        json.addProperty("secondReviewer", "local-reviewer"); json.addProperty("dryRun", dry);
        return client.send(HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + "/gm/operation")).header("Authorization", "Bearer " + bearer)
            .header("content-type", "application/json").POST(HttpRequest.BodyPublishers.ofString(json.toString())).build(), HttpResponse.BodyHandlers.ofString());
    }
    /** 单线程可推进时钟。 */
    private static final class MutableClock extends Clock {
        /** 测试当前时间。 */
        Instant now = Instant.parse("2026-10-25T00:00:00Z");
        @Override public ZoneId getZone() { return ZoneOffset.UTC; }
        @Override public Clock withZone(ZoneId zone) { return this; }
        @Override public Instant instant() { return now; }
    }
}
''';
