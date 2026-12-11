/// 配置命令和查询适配器，复用 GM 严格 JSON、审计及幂等链。
const configLiveGmJava = r'''package group.zn.zero.prototype.config;
import group.zn.zero.prototype.gm.GmCapability;
import group.zn.zero.prototype.gm.MaintenanceState;
import group.zn.zero.gm.GmApprovalDecision;
import group.zn.zero.gm.GmCommand;
import group.zn.zero.gm.GmCommandDefinition;
import group.zn.zero.gm.GmCommandExecutionRequest;
import group.zn.zero.gm.GmCommandExecutionResult;
import group.zn.zero.gm.GmCommandExecutor;
import group.zn.zero.gm.GmCommandHandler;
import group.zn.zero.gm.GmCommandRegistry;
import group.zn.zero.gm.GmCommandRisk;
import group.zn.zero.gm.GmDryRunResult;
import group.zn.zero.gm.GmIdempotencyStore;
import group.zn.zero.gm.GmOperationAuthorizationPolicy;
import group.zn.zero.gm.GmOperationAuthorizer;
import group.zn.zero.gm.GmOperationEndpoint;
import group.zn.zero.net.http.HttpRequest;
import group.zn.zero.net.http.HttpResponse;
import com.google.gson.Gson;
import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.nio.charset.StandardCharsets;

/** 显式启用的配置能力；配置审批与维护审批完全隔离。 @author zn */
public final class ConfigGmCapability implements GmCapability {
    /** 独立配置 owner。 */
    private final ConfigLiveService service;
    /** 注册时绑定的维护提交屏障。 */
    private MaintenanceState maintenance;
    /** 构造不启动线程或监听。 */
    public ConfigGmCapability(ConfigLiveService service) { this.service = Objects.requireNonNull(service); }
    /** 注册固定命令；只在服务器启动前调用。 */
    @Override public void register(GmCommandRegistry registry, MaintenanceState state) {
        maintenance = state;
        add(registry, "prepare", List.of());
        add(registry, "discard", List.of("candidate"));
        add(registry, "approve", List.of("candidate", "digest", "revision", "key"));
        add(registry, "publish", List.of("candidate", "digest", "revision"));
    }
    private void add(GmCommandRegistry registry, String action, List<String> fields) {
        registry.register(GmCommandDefinition.of(List.of("config", action), fields, "configuration operation",
                action.equals("publish") ? GmCommandRisk.CRITICAL : GmCommandRisk.LOW, ""), new Command(action));
    }
    /** 精确选择角色/审批策略；所有端点共享外层幂等 store。 */
    @Override public GmOperationEndpoint endpoint(String command, GmCommandExecutor executor, GmIdempotencyStore store) {
        if (!Set.of("config prepare", "config discard", "config approve", "config publish").contains(command)) return null;
        boolean approve = command.equals("config approve"), publish = command.equals("config publish");
        var policy = new GmOperationAuthorizationPolicy(Set.of(approve ? "reviewer" : "operator"),
                Set.of(approve ? "gm.config.approve" : "gm.config.write"), Set.of("127.0.0.1"), publish, publish);
        var authorizer = publish ? new GmOperationAuthorizer(policy, policy.sourceIpPolicy(),
                (context, target, token) -> "server".equals(target) && "local-operator".equals(context.operator()) && service.hasApproval(token)
                        ? GmApprovalDecision.APPROVED : GmApprovalDecision.REJECTED, this::reviewer, event -> { })
                : new GmOperationAuthorizer(policy, event -> { });
        return new GmOperationEndpoint(executor, authorizer, store);
    }
    private String reviewer(GmCommandExecutionRequest r, String target, String token, String claimed) {
        try {
            return "local-reviewer".equals(claimed) && "config publish".equals(r.commandKey()) && "server".equals(target)
                    && service.authorized(token, r.arguments().get(0), r.arguments().get(1), Long.parseLong(r.arguments().get(2)), key(r))
                    ? "local-reviewer" : "";
        } catch (IllegalArgumentException invalid) { return ""; }
    }
    /** 返回不可变权限集合；默认维护配方不获得这些权限。 */
    @Override public Set<String> operatorPermissions() { return Set.of("gm.config.write"); }
    /** 返回不可变复核权限集合。 */
    @Override public Set<String> reviewerPermissions() { return Set.of("gm.config.approve"); }
    /** 允许输出的固定安全字段。 */
    @Override public Set<String> resultFields() { return Set.of("taskId", "contentDigest"); }
    /** 永久停止配置准入和提交；不等待磁盘。 */
    @Override public void closeAdmission() { service.closeAdmission(); }
    /** 认证由宿主完成；只读状态在审计写隔离后仍可用于确认结果。 */
    @Override public HttpResponse query(HttpRequest request) {
        if (!Set.of("/gm/config", "/gm/config/tasks").contains(request.uri())) return null;
        JsonObject body = new JsonObject();
        int status = 200;
        if (!"GET".equals(request.method()) || request.body().length != 0) {
            body.addProperty("code", "ZERO-GM-METHOD-NOT-ALLOWED"); status = 405;
        } else if (request.uri().equals("/gm/config/tasks")) {
            JsonArray tasks = new JsonArray();
            for (var task : service.tasks()) {
                JsonObject row = new JsonObject();
                row.addProperty("taskId", task.id()); row.addProperty("idempotencyKey", task.key());
                row.addProperty("status", task.status().name()); row.addProperty("baselineRevision", task.baseline());
                row.addProperty("contentDigest", task.digest()); row.addProperty("createdAt", task.createdAt().toString());
                row.addProperty("expiresAt", task.expiresAt().toString()); tasks.add(row);
            }
            body.add("tasks", tasks);
            body.addProperty("schemaDigest", service.current().schemaDigest());
            body.add("candidateTables", new Gson().toJsonTree(service.candidateTables()));
        } else {
            var view = service.current();
            body.addProperty("revision", view.revision()); body.addProperty("schemaDigest", view.schemaDigest());
            body.addProperty("contentDigest", view.contentDigest()); body.addProperty("publishedAt", view.publishedAt().toString());
            JsonArray tables = new JsonArray();
            for (var table : view.config().tables()) {
                JsonObject row = new JsonObject(); row.addProperty("table", table.tableName());
                row.addProperty("rows", table.rowCount()); row.addProperty("sourceDigest", table.checksum()); tables.add(row);
            }
            body.add("tables", tables);
        }
        return new HttpResponse(status, Map.of("content-type", "application/json; charset=utf-8", "cache-control", "no-store"),
                body.toString().getBytes(StandardCharsets.UTF_8));
    }
    private static String key(GmCommandExecutionRequest r) { return r.context().attributes().get("gm.idempotencyKey"); }
    /** 命令只在前置审计成功后改变配置状态；无磁盘等待。 */
    private final class Command implements GmCommandHandler {
        /** 注册时固定的操作。 */
        private final String action;
        Command(String action) { this.action = action; }
        /** 检查意图，不创建任务、不签发或核销审批。 */
        @Override public GmDryRunResult dryRun(GmCommandExecutionRequest r) {
            return valid(r) ? GmDryRunResult.accepted(r.commandKey(), "validated", Map.of())
                    : GmDryRunResult.rejected(r.commandKey(), "conflict", Map.of());
        }
        private boolean valid(GmCommandExecutionRequest r) {
            try {
                if (!ConfigLiveService.validKey(key(r))) return false;
                return switch (action) {
                    case "prepare" -> service.canPrepare();
                    case "discard" -> service.canDiscard(r.arguments().get(0));
                    case "publish" -> service.canPublish(maintenance, r.arguments().get(0), r.arguments().get(1), Long.parseLong(r.arguments().get(2)));
                    default -> service.matches(r.arguments().get(0), r.arguments().get(1), Long.parseLong(r.arguments().get(2)))
                            && (!action.equals("approve") || ConfigLiveService.validKey(r.arguments().get(3)));
                };
            } catch (IllegalArgumentException invalid) { return false; }
        }
        /** 返回 rejected 仅限无副作用路径；任务调度失败仍返回任务 ID 查询。 */
        @Override public GmCommandExecutionResult execute(GmCommandExecutionRequest r) {
            if (!valid(r)) return rejected(r);
            var args = r.arguments();
            switch (action) {
                case "prepare": {
                    String id = service.prepare(key(r));
                    return id == null ? rejected(r) : success(r, Map.of("taskId", id));
                }
                case "discard": return service.discard(args.get(0)) ? success(r, Map.of()) : rejected(r);
                case "approve": {
                    String token = service.approve(args.get(0), args.get(1), Long.parseLong(args.get(2)), args.get(3));
                    return token == null ? rejected(r) : success(r, Map.of("approvalToken", token, "secondReviewer", "local-reviewer"));
                }
                default: return service.publish(maintenance, r.context().approvalId(), args.get(0), args.get(1),
                        Long.parseLong(args.get(2)), key(r)) ? success(r, Map.of("revision", Long.toString(service.current().revision()))) : rejected(r);
            }
        }
        private GmCommandExecutionResult success(GmCommandExecutionRequest r, Map<String, String> data) {
            return GmCommandExecutionResult.success(r.commandKey(), "committed", data);
        }
        private GmCommandExecutionResult rejected(GmCommandExecutionRequest r) {
            return GmCommandExecutionResult.rejected(r.commandKey(), "conflict", Map.of());
        }
    }
}
''';
