/// 生成项目真实 HTTP 与故障验收，不依赖来源 checkout。
String gmContractTestJava({String componentType = 'GmMain'}) =>
    r'''package group.zn.zero.prototype.gm;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import group.zn.zero.gm.GmAuditAppendResult;
import group.zn.zero.gm.GmAuditRecord;
import group.zn.zero.gm.GmAuditRecordStore;
import group.zn.zero.net.http.HttpRequest;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.nio.charset.StandardCharsets;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpResponse;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.fail;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTimeoutPreemptively;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 共享 GM 组件业务/安全/重启合同验收。 @author zn */
class GmContractTest {
    /** 临时审计目录，不写真实凭据。 */
    @TempDir Path directory;
    /** 仅测试内存凭据。 */
    private static final String OP = "o".repeat(40), REVIEW = "r".repeat(40);
    /** HTTP 会话，测试关闭后释放连接。 */
    private final HttpClient client = HttpClient.newHttpClient();

    @Test void realHttpSwitchDryRunReplayRestartAndPortReuse() throws Exception {
        Path audit = directory.resolve("audit.jsonl");
        int port;
        String approval;
        try (var app = new __COMPONENT_TYPE__(0, OP, REVIEW, audit)) {
            app.start(); port = app.port();
            assertEquals(401, get(port, "/gm/maintenance", null).statusCode());
            assertEquals(200, get(port, "/probe/traffic", OP).statusCode());
            approval = approve(port, "ON", 0, "change-1", "approval-1");
            var intent = operation("/maintenance set ON reason 0", "change-1", approval, true);
            assertEquals(200, post(port, intent, OP).statusCode());
            assertEquals(200, get(port, "/probe/traffic", OP).statusCode());
            intent.addProperty("dryRun", false);
            assertEquals(200, post(port, intent, OP).statusCode());
            assertEquals(503, get(port, "/probe/traffic", OP).statusCode());
            assertEquals(200, post(port, intent, OP).statusCode());
            assertEquals(1, body(get(port, "/gm/maintenance", OP)).get("revision").getAsInt());
            intent.addProperty("command", "/maintenance set OFF reason 0");
            assertEquals(403, post(port, intent, OP).statusCode());
            var off = approve(port, "OFF", 1, "change-2", "approval-2");
            assertEquals(200, post(port, operation("/maintenance set OFF reason 1", "change-2", off, false), OP).statusCode());
            assertEquals(200, get(port, "/probe/traffic", OP).statusCode());
            assertEquals(2, body(get(port, "/gm/audit?offset=0&limit=2", OP)).getAsJsonArray("records").size());
        }
        try (var restarted = new __COMPONENT_TYPE__(port, OP, REVIEW, audit)) {
            restarted.start();
            assertEquals(0, body(get(port, "/gm/maintenance", OP)).get("revision").getAsInt());
            assertEquals(403, post(port, operation("/maintenance set ON reason 0", "change-1", approval, false), OP).statusCode());
        }
        String text = Files.readString(audit);
        for (String secret : List.of(OP, REVIEW, approval, "reason", "127.0.0.1", "/maintenance set")) assertFalse(text.contains(secret), secret);
        client.close();
    }

    @Test void strictHttpPermissionsAndApprovalBinding() throws Exception {
        try (var app = new __COMPONENT_TYPE__(0, OP, REVIEW, directory.resolve("audit.jsonl"))) {
            app.start(); int port = app.port();
            assertEquals(404, get(port, "/gm/maintenance?x=1", OP).statusCode());
            assertEquals(404, get(port, "/%67m/maintenance", OP).statusCode());
            assertEquals(401, get(port, "/gm/maintenance", "x".repeat(40)).statusCode());
            var approve = operation("/maintenance approve ON reason 0 key", "approve", "", false);
            assertEquals(403, post(port, approve, OP).statusCode());
            String token = approve(port, "ON", 0, "key", "approve");
            var set = operation("/maintenance set ON reason 0", "key", token, false);
            assertEquals(403, post(port, set, REVIEW).statusCode());
            set.addProperty("secondReviewer", "local-operator");
            assertEquals(403, post(port, set, OP).statusCode());
            set.addProperty("secondReviewer", "local-reviewer");
            set.addProperty("idempotencyKey", "different");
            assertEquals(403, post(port, set, OP).statusCode());
            set.addProperty("idempotencyKey", "key");
            set.addProperty("roles", "admin");
            assertEquals(400, post(port, set, OP).statusCode());
            set.remove("roles"); set.addProperty("dryRun", "false");
            assertEquals(400, post(port, set, OP).statusCode());
            set.addProperty("dryRun", false);
            assertEquals(400, raw(port, set.toString().replace("{", "{\"dryRun\":false,"), OP).statusCode());
            assertEquals(413, raw(port, " ".repeat(65537), OP).statusCode());
            var duplicate = java.net.http.HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + "/gm/maintenance"))
                    .header("Authorization", "Bearer " + OP).header("authorization", "Bearer " + OP).GET().build();
            assertEquals(401, client.send(duplicate, HttpResponse.BodyHandlers.ofString()).statusCode());
        }
        client.close();
    }

    @Test void auditRestartCorruptionExactDuplicateAndPrePostFailures() throws Exception {
        Path path = directory.resolve("audit.jsonl");
        var store = new GmAuditFileStore(path);
        var app = new GmApplication(OP, REVIEW, store, store, Clock.systemUTC());
        String issued = localApprove(app);
        var before = store.snapshot();
        assertEquals(GmAuditAppendResult.DUPLICATE, store.append(before.getFirst()));
        assertTrue(store.containsExact(before.getFirst()));
        assertEquals(before, new GmAuditFileStore(path).snapshot());
        var preFailure = new GmApplication(OP, REVIEW, store, failing(0), Clock.systemUTC());
        assertEquals(503, local(preFailure, operation("/maintenance approve ON reason 0 k", "a", "", false), REVIEW).status());
        assertFalse(preFailure.state.snapshot().enabled());
        var postFailure = new GmApplication(OP, REVIEW, store, failing(2), Clock.systemUTC());
        String token = postFailure.approvals.issue("ON", "reason", 0, "k", "local-reviewer");
        var response = local(postFailure, operation("/maintenance set ON reason 0", "k", token, false), OP);
        var json = JsonParser.parseString(new String(response.body(), StandardCharsets.UTF_8)).getAsJsonObject();
        assertTrue(json.get("auditFailed").getAsBoolean());
        assertEquals("COMMITTED", json.get("businessCommitState").getAsString());
        assertTrue(postFailure.state.snapshot().enabled());
        Files.writeString(path, "partial", StandardOpenOption.APPEND);
        assertThrows(IllegalStateException.class, () -> new GmAuditFileStore(path));
        assertNotNull(issued);
    }

    @Test void approvalExpiryCapacityAndCasConflict() {
        var clock = new MutableClock();
        var store = new GmAuditFileStore(directory.resolve("audit.jsonl"));
        var app = new GmApplication(OP, REVIEW, store, store, clock);
        String token = app.approvals.issue("ON", "reason", 0, "k", "local-reviewer");
        clock.now = clock.now.plusSeconds(600);
        assertEquals(403, local(app, operation("/maintenance set ON reason 0", "k", token, false), OP).status());
        String stale = app.approvals.issue("ON", "reason", 0, "stale", "local-reviewer");
        assertTrue(app.state.compareAndSet(0, false, clock.instant()));
        assertEquals(409, local(app, operation("/maintenance set ON reason 0", "stale", stale, false), OP).status());
        assertEquals(1, app.state.snapshot().revision());
        var bounded = new MaintenanceApprovals(new MaintenanceState(), clock);
        for (int i = 0; i < 4096; i++) bounded.issue("ON", "reason", 0, "k" + i, "local-reviewer");
        assertThrows(IllegalStateException.class, () -> bounded.issue("ON", "reason", 0, "full", "local-reviewer"));
        clock.now = clock.now.plusSeconds(601);
        assertNotNull(bounded.issue("ON", "reason", 0, "new", "local-reviewer"));
    }

    @Test void concurrentReplayAndConflictingIdempotency() throws Exception {
        var store = new GmAuditFileStore(directory.resolve("race.jsonl"));
        var app = new GmApplication(OP, REVIEW, store, store, Clock.systemUTC());
        String token = app.approvals.issue("ON", "reason", 0, "race", "local-reviewer");
        var request = operation("/maintenance set ON reason 0", "race", token, false);
        try (var pool = java.util.concurrent.Executors.newVirtualThreadPerTaskExecutor()) {
            var calls = new ArrayList<java.util.concurrent.Future<Integer>>();
            for (int i = 0; i < 16; i++) calls.add(pool.submit(() -> local(app, request, OP).status()));
            for (var call : calls) assertEquals(200, call.get());
        }
        assertEquals(1, app.state.snapshot().revision());
        String second = app.approvals.issue("OFF", "reason", 1, "race", "local-reviewer");
        assertEquals(409, local(app, operation("/maintenance set OFF reason 1", "race", second, false), OP).status());
        assertEquals(1, app.state.snapshot().revision());
        app.close();
        assertEquals(503, local(app, request, OP).status());
        assertFalse(app.state.compareAndSet(1, false, Instant.now()));
        assertThrows(IllegalStateException.class, () -> app.approvals.issue("OFF", "reason", 1, "closed", "local-reviewer"));
    }

    @Test void connectionBudgetRejectsOverflowAndReleasesCapacity() throws Exception {
        try (var app = new __COMPONENT_TYPE__(0, OP, REVIEW, directory.resolve("connections.jsonl"))) {
            app.start();
            var sockets = new ArrayList<java.net.Socket>();
            try {
                for (int i = 0; i < 32; i++) {
                    var socket = new java.net.Socket("127.0.0.1", app.port());
                    socket.setSoTimeout(2000);
                    sockets.add(socket);
                    socket.getOutputStream().write(("GET /gm/maintenance HTTP/1.1\r\nHost: localhost\r\nAuthorization: Bearer "
                            + OP + "\r\n\r\n").getBytes(StandardCharsets.US_ASCII));
                    // Read the whole response to ensure each channel has completed admission.
                    readRawResponse(socket);
                }
                try (var overflow = new java.net.Socket("127.0.0.1", app.port())) {
                    overflow.setSoTimeout(2000);
                    assertEquals(-1, overflow.getInputStream().read());
                }
            } finally { for (var socket : sockets) socket.close(); }
        }
    }

    @Test void auditCapacityCorruptionAndTimeoutIsolation() throws Exception {
        Path path = directory.resolve("capacity.jsonl");
        var seed = new GmAuditFileStore(path);
        var app = new GmApplication(OP, REVIEW, seed, seed, Clock.systemUTC());
        localApprove(app);
        var record = seed.snapshot().getFirst();
        String line = GmAuditFileStore.json(record);
        var text = new StringBuilder();
        for (int i = 0; i < 10000; i++) {
            var j = JsonParser.parseString(line).getAsJsonObject(); j.addProperty("eventId", "event-" + i);
            text.append(j).append('\n');
        }
        Files.writeString(path, text);
        var full = new GmAuditFileStore(path);
        assertEquals(10000, full.snapshot().size());
        assertThrows(IllegalStateException.class, () -> full.append(record));
        Files.writeString(path, line.replace("\"dryRun\":false", "\"dryRun\":\"false\"") + "\n");
        assertThrows(IllegalStateException.class, () -> new GmAuditFileStore(path));
        try (var runtime = group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors.remoteIo("audit-test")) {
            GmAuditRecordStore slow = new GmAuditRecordStore() {
                @Override public GmAuditAppendResult append(GmAuditRecord r) {
                    try { Thread.sleep(10000); }
                    catch (InterruptedException interrupted) { Thread.currentThread().interrupt(); throw new IllegalStateException(interrupted); }
                    return GmAuditAppendResult.ACCEPTED;
                }
                @Override public boolean containsExact(GmAuditRecord r) { return false; }
            };
            var timed = new TimedGmAuditStore(slow, runtime.remoteIoExecutor());
            assertTimeoutPreemptively(Duration.ofSeconds(5), () -> assertThrows(IllegalStateException.class, () -> timed.append(record)));
            assertTimeoutPreemptively(Duration.ofMillis(500), () -> assertThrows(IllegalStateException.class, () -> timed.append(record)));
        }
    }

    private static void readRawResponse(java.net.Socket socket) throws Exception {
        var input = socket.getInputStream();
        var headers = new StringBuilder();
        while (!headers.toString().endsWith("\r\n\r\n")) {
            int c = input.read(); if (c < 0) fail("connection unexpectedly rejected"); headers.append((char)c);
        }
        assertTrue(headers.toString().startsWith("HTTP/1.1 200"));
        int length = Arrays.stream(headers.toString().split("\r\n"))
                .filter(s -> s.toLowerCase(Locale.ROOT).startsWith("content-length:"))
                .mapToInt(s -> Integer.parseInt(s.substring(s.indexOf(':') + 1).trim())).findFirst().orElseThrow();
        assertEquals(length, input.readNBytes(length).length);
    }

    private static GmAuditRecordStore failing(int allowed) {
        return new GmAuditRecordStore() {
            /** 成功调用余量，仅本测试线程使用。 */
            int remaining = allowed;
            @Override public GmAuditAppendResult append(GmAuditRecord record) {
                if (remaining-- <= 0) throw new IllegalStateException("injected");
                return GmAuditAppendResult.ACCEPTED;
            }
            @Override public boolean containsExact(GmAuditRecord record) { return false; }
        };
    }
    private static group.zn.zero.net.http.HttpResponse local(GmApplication app, JsonObject body, String token) {
        return app.handle(new HttpRequest("POST", "/gm/operation", Map.of("Authorization", "Bearer " + token,
                "content-type", "application/json"), body.toString().getBytes(StandardCharsets.UTF_8)));
    }
    private static String localApprove(GmApplication app) {
        var r = local(app, operation("/maintenance approve ON reason 0 k", "a", "", false), REVIEW);
        return JsonParser.parseString(new String(r.body(), StandardCharsets.UTF_8)).getAsJsonObject()
                .getAsJsonObject("result").getAsJsonObject("data").get("approvalToken").getAsString();
    }
    private String approve(int port, String mode, long revision, String key, String approvalKey) throws Exception {
        var response = post(port, operation("/maintenance approve " + mode + " reason " + revision + " " + key, approvalKey, "", false), REVIEW);
        assertEquals(200, response.statusCode(), response.body());
        return body(response).getAsJsonObject("result").getAsJsonObject("data").get("approvalToken").getAsString();
    }
    private static JsonObject operation(String command, String key, String token, boolean dry) {
        var j = new JsonObject();
        j.addProperty("traceId", "test-trace"); j.addProperty("correlationId", "test-correlation");
        j.addProperty("idempotencyKey", key); j.addProperty("command", command); j.addProperty("target", "server");
        j.addProperty("approvalToken", token); j.addProperty("secondReviewer", "local-reviewer"); j.addProperty("dryRun", dry);
        return j;
    }
    private HttpResponse<String> get(int port, String path, String token) throws Exception {
        var builder = java.net.http.HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + path));
        if (token != null) builder.header("Authorization", "Bearer " + token);
        return client.send(builder.GET().build(), HttpResponse.BodyHandlers.ofString());
    }
    private HttpResponse<String> post(int port, JsonObject j, String token) throws Exception { return raw(port, j.toString(), token); }
    private HttpResponse<String> raw(int port, String text, String token) throws Exception {
        return client.send(java.net.http.HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + "/gm/operation"))
                .header("Authorization", "Bearer " + token).header("Content-Type", "application/json")
                .POST(java.net.http.HttpRequest.BodyPublishers.ofString(text)).build(), HttpResponse.BodyHandlers.ofString());
    }
    private static JsonObject body(HttpResponse<String> response) { return JsonParser.parseString(response.body()).getAsJsonObject(); }
    /** 可控时间，仅测试单线程修改。 */
    private static final class MutableClock extends Clock {
        /** 测试当前时间。 */
        Instant now = Instant.parse("2026-10-24T00:00:00Z");
        @Override public java.time.ZoneId getZone() { return java.time.ZoneOffset.UTC; }
        @Override public Clock withZone(java.time.ZoneId zone) { return this; }
        @Override public Instant instant() { return now; }
    }
}
'''
        .replaceAll('__COMPONENT_TYPE__', componentType);
