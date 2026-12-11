/// 固定命令及 HTTP 路由，复用仓库授权、幂等、审计和严格 JSON。
const gmApplicationJava = r'''package group.zn.zero.prototype.gm;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import group.zn.zero.gm.GmApprovalDecision;
import group.zn.zero.gm.GmAuditAppendResult;
import group.zn.zero.gm.GmAuditRecord;
import group.zn.zero.gm.GmBusinessCommitState;
import group.zn.zero.gm.GmAuditPhase;
import group.zn.zero.gm.GmAuditRecordStore;
import group.zn.zero.gm.GmCommandDefinition;
import group.zn.zero.gm.GmCommandDsl;
import group.zn.zero.gm.GmCommandExecutionRequest;
import group.zn.zero.gm.GmCommandExecutionResult;
import group.zn.zero.gm.GmCommandExecutor;
import group.zn.zero.gm.GmCommandRegistry;
import group.zn.zero.gm.GmCommandRisk;
import group.zn.zero.gm.GmIdempotencyStore;
import group.zn.zero.gm.GmOperationAuthorizationPolicy;
import group.zn.zero.gm.GmOperationAuthorizer;
import group.zn.zero.gm.GmOperationEndpoint;
import group.zn.zero.gm.GmTransportAdapter;
import group.zn.zero.gm.InMemoryGmIdempotencyStore;
import group.zn.zero.gm.RecordGmAuditHook;
import group.zn.zero.gm.rest.GmRestTransportAdapter;
import group.zn.zero.net.http.HttpRequest;
import group.zn.zero.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.time.Clock;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

/** 本机维护业务组合；由受管 IO 域调用，状态与审批原子提交。 @author zn */
final class GmApplication {
    /** 唯一业务状态 owner。 */
    final MaintenanceState state = new MaintenanceState();
    /** 有界、进程内审批。 */
    final MaintenanceApprovals approvals;
    /** 身份仅由环境凭据决定。 */
    private final LocalGmIdentity identity;
    /** 文件审计查询源。 */
    private final GmAuditFileStore audit;
    /** 统一有界写入口；HTTP 边界仅写固定白名单，不接收请求原值。 */
    private final GmAuditRecordStore writes;
    /** 所有命令共享严格 REST 解码器。 */
    private final GmRestTransportAdapter rest;
    /** 关闭后永久拒绝新请求。 */
    private volatile boolean closed;
    /** 组合根明确启用的扩展；默认无权限或路由。 */
    private final GmCapability capability;

    GmApplication(String operator, String reviewer, GmAuditFileStore audit, GmAuditRecordStore writes, Clock clock) {
        this(operator, reviewer, audit, writes, clock, GmCapability.NONE);
    }
    GmApplication(String operator, String reviewer, GmAuditFileStore audit, GmAuditRecordStore writes, Clock clock, GmCapability capability) {
        this.capability = capability;
        this.identity = new LocalGmIdentity(operator, reviewer, capability);
        this.audit = audit;
        this.writes = writes;
        approvals = new MaintenanceApprovals(state, clock);
        var hook = new RecordGmAuditHook(writes);
        var registry = new GmCommandRegistry();
        registry.register(new GmCommandDefinition(List.of("maintenance", "set"),
                List.of("mode", "reason", "revision"), "maintenance switch", GmCommandRisk.CRITICAL, "", true),
                new MaintenanceCommand(state, approvals));
        registry.register(GmCommandDefinition.of(List.of("maintenance", "approve"),
                List.of("mode", "reason", "revision", "key"), "approve exact request", GmCommandRisk.LOW, ""),
                new ApprovalCommand(state, approvals));
        capability.register(registry, state);
        var executor = GmCommandExecutor.systemClock(registry, hook);
        var store = new InMemoryGmIdempotencyStore();
        var writePolicy = new GmOperationAuthorizationPolicy(Set.of("operator"), Set.of("gm.maintenance.write"),
                Set.of("127.0.0.1"), true, true);
        var approvePolicy = new GmOperationAuthorizationPolicy(Set.of("reviewer"), Set.of("gm.maintenance.approve"),
                Set.of("127.0.0.1"), false, false);
        var write = new GmOperationEndpoint(executor, new GmOperationAuthorizer(writePolicy,
                writePolicy.sourceIpPolicy(), approvals::verify, approvals::reviewer, event -> { }), store);
        var approve = new GmOperationEndpoint(executor, new GmOperationAuthorizer(approvePolicy, event -> { }), store);
        rest = new GmRestTransportAdapter((request, metadata) -> {
            GmTransportAdapter.requireAuthenticated(metadata);
            // 解析结果选择权限边界；未注册命令仍通过标准端点生成安全拒绝审计。
            String command;
            try { command = registry.resolve(GmCommandDsl.parse(request.rawCommand())).definition().commandKey(); }
            catch (RuntimeException invalid) { return write.handle(request); }
            if (!"server".equals(request.target())) return write.handle(request);
            var extra = capability.endpoint(command, executor, store);
            if (extra != null) return extra.handle(request);
            return ("maintenance approve".equals(command) ? approve : write).handle(request);
        }, identity, 65536, resultFields(capability));
    }
    private static Set<String> resultFields(GmCapability capability) {
        var fields = new HashSet<>(Set.of("mode", "revision", "approvalToken", "secondReviewer", "expiresInSeconds"));
        fields.addAll(capability.resultFields()); return Set.copyOf(fields);
    }

    /** 永久拒绝新准入；已进入的有界操作交由执行域关闭等待。 */
    void close() { closed = true; approvals.close(); capability.closeAdmission(); }

    /** 串行业务入口；请求不能指定身份，不回显原始异常。 */
    synchronized HttpResponse handle(HttpRequest request) {
        if (closed) return error(503, "ZERO-GM-CLOSED");
        // 配置结果查询必须能在审计隔离后确认提交事实；仅显式能力路由可走此边界。
        if (capability != GmCapability.NONE) {
            try { identity.authenticate(request.headers(), "gm-local"); }
            catch (IllegalArgumentException denied) { return error(401, "ZERO-GM-IDENTITY-REQUIRED"); }
            var query = capability.query(request);
            if (query != null) {
                try { auditEntry(); } catch (RuntimeException unavailable) {
                    var headers = new HashMap<>(query.headers());
                    headers.put("x-zero-audit-status", "ZERO-GM-AUDIT-UNAVAILABLE");
                    return new HttpResponse(query.status(), headers, query.body());
                }
                return query;
            }
        }
        try { auditEntry(); }
        catch (RuntimeException failure) { return error(503, "ZERO-GM-AUDIT-UNAVAILABLE"); }
        try { identity.authenticate(request.headers(), "gm-local"); }
        catch (IllegalArgumentException denied) { return error(401, "ZERO-GM-IDENTITY-REQUIRED"); }
        try {
            String uri = request.uri();
            if ("/gm/operation".equals(uri)) {
                String contentType = request.headers().entrySet().stream()
                        .filter(e -> e.getKey().equalsIgnoreCase("content-type")).map(Map.Entry::getValue).findFirst().orElse("");
                if (!contentType.equalsIgnoreCase("application/json")
                        && !contentType.equalsIgnoreCase("application/json; charset=utf-8"))
                    return error(415, "ZERO-GM-CONTENT-TYPE");
                return noStore(rest.handle(request));
            }
            if (!Set.of("/gm/maintenance", "/probe/traffic").contains(uri) && !uri.matches("/gm/audit(?:\\?offset=[0-9]{1,5}&limit=[0-9]{1,2})?"))
                return error(404, "ZERO-GM-ROUTE-NOT-FOUND");
            if (!"GET".equals(request.method()) || request.body().length != 0) return error(405, "ZERO-GM-METHOD-NOT-ALLOWED");
            if (uri.startsWith("/gm/audit")) return auditPage(uri);
            var snapshot = state.snapshot();
            var body = new JsonObject();
            body.addProperty("mode", snapshot.enabled() ? "ON" : "OFF");
            body.addProperty("revision", snapshot.revision());
            body.addProperty("changedAt", snapshot.changedAt().toString());
            body.addProperty("code", uri.equals("/probe/traffic")
                    ? snapshot.enabled() ? "MAINTENANCE_ACTIVE" : "TRAFFIC_ACCEPTED" : "ZERO-OK");
            return json(uri.equals("/probe/traffic") && snapshot.enabled() ? 503 : 200, body);
        } catch (RuntimeException failure) { return error(500, "ZERO-GM-LOCAL-FAILED"); }
    }

    private HttpResponse auditPage(String uri) {
        int offset = 0, limit = 20;
        if (uri.contains("?")) {
            String[] parts = uri.substring(uri.indexOf('?') + 1).split("&");
            offset = Integer.parseInt(parts[0].substring(7));
            limit = Integer.parseInt(parts[1].substring(6));
        }
        if (limit < 1 || limit > 50 || offset > 10000) return error(400, "ZERO-GM-PAGE-INVALID");
        var rows = audit.snapshot().stream().sorted(Comparator.comparing(GmAuditRecord::time)
                .thenComparing(GmAuditRecord::eventId)).skip(offset).limit(limit).toList();
        var array = new JsonArray();
        rows.forEach(r -> array.add(JsonParser.parseString(GmAuditFileStore.json(r))));
        var body = new JsonObject();
        body.add("records", array); body.addProperty("nextOffset", offset + rows.size());
        return json(200, body);
    }

    private void auditEntry() {
        var record = new GmAuditRecord(UUID.randomUUID().toString(), UUID.randomUUID().toString(),
                java.time.Instant.now(), GmAuditPhase.BEFORE_EXECUTE, "gm-http", "http entry", 0, false,
                "STARTED", GmBusinessCommitState.NOT_APPLICABLE, "", "HTTP entry", "[REDACTED]",
                "[REDACTED]", "server", "", "", "NONE", "http-rest-v1");
        if (writes.append(record) != GmAuditAppendResult.ACCEPTED) throw new IllegalStateException("audit entry failed");
    }

    /** 返回固定错误码，不携带凭据、命令文本或异常。 */
    static HttpResponse error(int status, String code) {
        var body = new JsonObject(); body.addProperty("code", code); return json(status, body);
    }
    private static HttpResponse json(int status, JsonObject body) {
        return new HttpResponse(status, Map.of("content-type", "application/json; charset=utf-8", "cache-control", "no-store"),
                body.toString().getBytes(StandardCharsets.UTF_8));
    }
    private static HttpResponse noStore(HttpResponse response) {
        var headers = new HashMap<>(response.headers()); headers.put("cache-control", "no-store");
        return new HttpResponse(response.status(), headers, response.body());
    }
}
''';

/// 业务命令单独维护，预演与提交共享参数约束。
const gmCommandsJava = r'''package group.zn.zero.prototype.gm;

import group.zn.zero.gm.GmCommandExecutionRequest;
import group.zn.zero.gm.GmCommandExecutionResult;
import group.zn.zero.gm.GmCommandHandler;
import group.zn.zero.gm.GmDryRunResult;
import java.util.Map;

/** 维护命令；返回 rejected 仅用于保证没有业务副作用的路径。 @author zn */
final class MaintenanceCommand implements GmCommandHandler {
    /** 快照所有者。 */
    private final MaintenanceState state;
    /** 核销和 CAS 协调器。 */
    private final MaintenanceApprovals approvals;
    MaintenanceCommand(MaintenanceState state, MaintenanceApprovals approvals) { this.state = state; this.approvals = approvals; }
    /** 线程安全预演；无状态/核销/幂等变更。 */
    @Override public GmDryRunResult dryRun(GmCommandExecutionRequest request) {
        return valid(request) ? GmDryRunResult.accepted(request.commandKey(), "validated", Map.of())
                : GmDryRunResult.rejected(request.commandKey(), "invalid intent or revision", Map.of());
    }
    /** 原子 CAS 和一次性核销；数据返回不可变安全摘要。 */
    @Override public GmCommandExecutionResult execute(GmCommandExecutionRequest request) {
        if (!valid(request) || !approvals.commit(request))
            return GmCommandExecutionResult.rejected(request.commandKey(), "conflict", Map.of());
        var snapshot = state.snapshot();
        return GmCommandExecutionResult.success(request.commandKey(), "committed",
                Map.of("mode", snapshot.enabled() ? "ON" : "OFF", "revision", Long.toString(snapshot.revision())));
    }
    private boolean valid(GmCommandExecutionRequest r) {
        try {
            long revision = Long.parseLong(r.arguments().get(2));
            MaintenanceApprovals.validateIntent(r.arguments().get(0), r.arguments().get(1), revision,
                    r.context().attributes().get("gm.idempotencyKey"));
            return state.snapshot().revision() == revision;
        } catch (IllegalArgumentException invalid) { return false; }
    }
}

/** reviewer 签发精确意图；凭据不在命令参数中，审批引用只返回给调用者。 @author zn */
final class ApprovalCommand implements GmCommandHandler {
    /** 用于预期版本验证。 */
    private final MaintenanceState state;
    /** 有界审批记录。 */
    private final MaintenanceApprovals approvals;
    ApprovalCommand(MaintenanceState state, MaintenanceApprovals approvals) { this.state = state; this.approvals = approvals; }
    /** 只检查意图，不签发 token。 */
    @Override public GmDryRunResult dryRun(GmCommandExecutionRequest r) {
        return valid(r) ? GmDryRunResult.accepted(r.commandKey(), "validated", Map.of())
                : GmDryRunResult.rejected(r.commandKey(), "invalid intent", Map.of());
    }
    /** 签发进程内审批，返回不可变引用和期限；满容量拒绝。 */
    @Override public GmCommandExecutionResult execute(GmCommandExecutionRequest r) {
        if (!valid(r)) return GmCommandExecutionResult.rejected(r.commandKey(), "invalid intent", Map.of());
        try {
            String token = approvals.issue(r.arguments().get(0), r.arguments().get(1), Long.parseLong(r.arguments().get(2)),
                    r.arguments().get(3), r.context().operator());
            return GmCommandExecutionResult.success(r.commandKey(), "approved",
                    Map.of("approvalToken", token, "secondReviewer", "local-reviewer", "expiresInSeconds", "600"));
        } catch (IllegalStateException capacity) {
            return GmCommandExecutionResult.rejected(r.commandKey(), "capacity", Map.of());
        }
    }
    private boolean valid(GmCommandExecutionRequest r) {
        try {
            long revision = Long.parseLong(r.arguments().get(2));
            MaintenanceApprovals.validateIntent(r.arguments().get(0), r.arguments().get(1), revision, r.arguments().get(3));
            return state.snapshot().revision() == revision && "local-reviewer".equals(r.context().operator());
        } catch (IllegalArgumentException invalid) { return false; }
    }
}
''';
