/// 配置发布在审计前后失败时的业务事实与查询隔离验收。
const configAuditTestJava = r'''package group.zn.zero.prototype.gm;
import group.zn.zero.prototype.config.ConfigGmCapability;
import group.zn.zero.prototype.config.ConfigLiveService;
import group.zn.zero.prototype.config.GameConfig;
import group.zn.zero.gm.GmAuditAppendResult;
import group.zn.zero.gm.GmAuditPhase;
import group.zn.zero.gm.GmAuditRecord;
import group.zn.zero.gm.GmAuditRecordStore;
import group.zn.zero.net.http.HttpRequest;
import group.zn.zero.net.http.HttpResponse;
import com.google.gson.JsonObject;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.charset.StandardCharsets;
import java.time.Clock;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
/** 故障注入只作用于本测试的审计边界。 @author zn */
class ConfigAuditContractTest {
    /** 独立配置目录。 */
    @TempDir Path root;
    /** 测试凭据。 */
    private static final String OP = "o".repeat(40), REVIEW = "r".repeat(40);
    private GameConfig[] versions() throws Exception {
        try (var files = Files.newDirectoryStream(Path.of("config"), "*.csv")) {
            for (var file : files) Files.copy(file, root.resolve(file.getFileName()));
        }
        var initial = GameConfig.load(root);
        try (var files = Files.newDirectoryStream(Path.of("config"), "*.csv")) {
            for (var file : files) Files.writeString(root.resolve(file.getFileName()), Files.readString(file).split("\r?\n", 2)[0] + "\n");
        }
        return new GameConfig[]{initial, GameConfig.load(root)};
    }
    @Test void preAuditBlocksAndPostAuditKeepsCommitWithAuthenticatedQueries() throws Exception {
        var versions = versions();
        for (boolean after : List.of(false, true)) {
            var service = new ConfigLiveService(versions[0], Runnable::run, () -> versions[1], Clock.systemUTC());
            var file = new GmAuditFileStore(root.resolve(after ? "after.jsonl" : "before.jsonl"));
            var writes = new FaultStore(file);
            var app = new GmApplication(OP, REVIEW, file, writes, Clock.systemUTC(), new ConfigGmCapability(service));
            assertTrue(app.state.compareAndSet(0, true, Instant.now()));
            String id = service.prepare("prepare"); var task = service.tasks().getLast();
            String token = service.approve(id, task.digest(), 1, "pub");
            writes.fail = true; writes.after = after;
            var result = post(app, "/config publish " + id + " " + task.digest() + " 1", "pub", token);
            assertNotEquals(200, result.status());
            assertEquals(after ? 2 : 1, service.current().revision());
            assertEquals(after ? ConfigLiveService.Status.PUBLISHED : ConfigLiveService.Status.READY, service.tasks().getLast().status());
            assertNotEquals(200, post(app, "/config prepare", "blocked", "").status());
            var query = app.handle(new HttpRequest("GET", "/gm/config", Map.of("Authorization", "Bearer " + OP), new byte[0]));
            assertEquals(200, query.status()); assertEquals("ZERO-GM-AUDIT-UNAVAILABLE", query.headers().get("x-zero-audit-status"));
            assertEquals(401, app.handle(new HttpRequest("GET", "/gm/config", Map.of(), new byte[0])).status());
            app.close();
            Path auditPath = root.resolve(after ? "after.jsonl" : "before.jsonl");
            String audit = Files.exists(auditPath) ? Files.readString(auditPath) : "";
            for (String secret : List.of(OP, REVIEW, token, root.toString())) assertFalse(audit.contains(secret));
        }
    }
    @Test void maintenanceTransitionAndConfigCommitShareBarrier() throws Exception {
        var versions = versions(); var state = new MaintenanceState();
        assertTrue(state.compareAndSet(0, true, Instant.now()));
        try (var runtime = group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors.remoteIo("barrier-test")) {
            for (int i = 0; i < 100; i++) {
                var current = state.snapshot(); if (!current.enabled()) assertTrue(state.compareAndSet(current.revision(), true, Instant.now()));
                var service = new ConfigLiveService(versions[0], Runnable::run, () -> versions[1], Clock.systemUTC());
                String id = service.prepare("p"); String digest = service.tasks().getLast().digest();
                String token = service.approve(id, digest, 1, "pub");
                long rev = state.snapshot().revision();
                var off = java.util.concurrent.CompletableFuture.supplyAsync(() -> state.compareAndSet(rev, false, Instant.now()), runtime.remoteIoExecutor());
                var publish = java.util.concurrent.CompletableFuture.supplyAsync(() -> service.publish(state, token, id, digest, 1, "pub"), runtime.remoteIoExecutor());
                assertTrue(off.get(5, java.util.concurrent.TimeUnit.SECONDS));
                boolean committed = publish.get(5, java.util.concurrent.TimeUnit.SECONDS);
                assertEquals(committed ? 2 : 1, service.current().revision());
                assertFalse(service.publish(state, token, id, digest, 1, "pub"));
            }
        }
    }
    private static HttpResponse post(GmApplication app, String command, String key, String token) {
        var json = new JsonObject();
        json.addProperty("traceId", "test"); json.addProperty("correlationId", "test"); json.addProperty("command", command);
        json.addProperty("target", "server"); json.addProperty("idempotencyKey", key); json.addProperty("approvalToken", token);
        json.addProperty("secondReviewer", "local-reviewer"); json.addProperty("dryRun", false);
        return app.handle(new HttpRequest("POST", "/gm/operation", Map.of("Authorization", "Bearer " + OP, "content-type", "application/json"), json.toString().getBytes(StandardCharsets.UTF_8)));
    }
    /** 模拟实际 timed store 的永久隔离，按阶段确定性失败。 */
    private static final class FaultStore implements GmAuditRecordStore {
        /** 实际脱敏文件。 */
        private final GmAuditRecordStore delegate;
        /** 测试启用失败。 */
        boolean fail;
        /** 选择提交后阶段。 */
        boolean after;
        /** 永久隔离标志。 */
        boolean isolated;
        FaultStore(GmAuditRecordStore delegate) { this.delegate = delegate; }
        @Override public GmAuditAppendResult append(GmAuditRecord record) {
            if (isolated || fail && (!after || record.phase() == GmAuditPhase.AFTER_EXECUTE)) {
                isolated = true; throw new IllegalStateException("injected audit failure");
            }
            return delegate.append(record);
        }
        @Override public boolean containsExact(GmAuditRecord record) { return !isolated && delegate.containsExact(record); }
    }
}
''';
