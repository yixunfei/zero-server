/// 生成的维护状态 owner，使用单个不可变快照和同步 CAS。
String get gmMaintenanceStateJava => r'''package group.zn.zero.prototype.gm;

import java.time.Instant;
import java.util.Objects;

/** 进程内维护开关；状态只通过 compare-and-set 更新。 @author zn */
public final class MaintenanceState {
    /** 不可变的业务状态快照。 */
    record Snapshot(boolean enabled, long revision, Instant changedAt) { }

    /** 当前状态；新进程总是 OFF/revision 0。 */
    private Snapshot current = new Snapshot(false, 0, Instant.EPOCH);
    /** 永久关闭提交屏障，防止慢审计之后的迟到提交。 */
    private boolean closed;
    /** 停止后禁止任何维护提交；不等待 IO，线程安全。 */
    synchronized void close() { closed = true; }
    /** 在维护 ON 且开放时执行无 IO 的配置提交；与维护 CAS 共用此锁。
     * @param commit 只访问配置内存状态的操作，不可调用维护审批。
     * @return 是否完成提交；线程安全，可能修改配置状态。 */
    public synchronized boolean commitWhileEnabled(java.util.function.BooleanSupplier commit) {
        return !closed && current.enabled() && commit.getAsBoolean();
    }

    /** 返回单一一致性快照。 @return 不可变状态；线程安全且无状态变更。 */
    synchronized Snapshot snapshot() { return current; }

    /** 按预期 revision 原子切换维护状态。 @return false 表示并发版本冲突。 */
    synchronized boolean compareAndSet(long expectedRevision, boolean enabled, Instant now) {
        Objects.requireNonNull(now, "now");
        if (closed || current.revision() != expectedRevision) return false;
        if (current.revision() == Long.MAX_VALUE) throw new IllegalStateException("revision exhausted");
        current = new Snapshot(enabled, current.revision() + 1, now);
        return true;
    }
}
''';

/// 本地双人审批请求存储；审批 token 只是随机请求引用，非登录凭据。
String get gmMaintenanceApprovalJava => r'''package group.zn.zero.prototype.gm;

import group.zn.zero.gm.GmCommandExecutionRequest;
import group.zn.zero.gm.GmApprovalDecision;
import java.time.Instant;
import java.util.Objects;

/** 固定演示用审批 provider；精确绑定完整命令并在成功提交后一次性核销。 @author zn */
final class MaintenanceApprovals {
    /** 审批与消费记录共享容量，过期才释放；进程重启全部失效。 */
    private final java.util.Map<String, Approval> approvals = new java.util.HashMap<>();
    /** 可注入时间源，用于确定性过期验收。 */
    private final java.time.Clock clock;
    /** 不可变审批事实；used 只在成功 CAS 后替换。 */
    private record Approval(String mode, String reason, String revision, String key, Instant expires, boolean used) { }
    /** 实际维护状态 owner。 */
    private final MaintenanceState state;
    /** 关闭后禁止签发，已有引用只保留用于诊断。 */
    private boolean closed;
    /** 永久关闭签发和提交，不等待文件 IO。 */
    synchronized void close() { closed = true; state.close(); }

    MaintenanceApprovals(MaintenanceState state, java.time.Clock clock) {
        this.state = Objects.requireNonNull(state, "state");
        this.clock = Objects.requireNonNull(clock, "clock");
    }

    /** reviewer 对确定的操作者、命令、参数、目标、幂等键与 10 分钟期限签发审批。 */
    synchronized String issue(String mode, String reason, long revision, String idempotencyKey, String reviewer) {
        validateIntent(mode, reason, revision, idempotencyKey);
        if (closed) throw new IllegalStateException("approvals closed");
        if (!"local-reviewer".equals(reviewer)) throw new IllegalArgumentException("reviewer required");
        approvals.values().removeIf(a -> !a.expires().isAfter(clock.instant()));
        if (approvals.size() >= 4096) throw new IllegalStateException("approval capacity exceeded");
        String token = java.util.UUID.randomUUID().toString();
        approvals.put(token, new Approval(mode, reason, Long.toString(revision), idempotencyKey,
                clock.instant().plusSeconds(600), false));
        return token;
    }

    /** 授权检查审批存在、期限及操作者；不消费，dry-run 和幂等重放仍可通过。 */
    synchronized GmApprovalDecision verify(group.zn.zero.gm.GmCommandContext context, String target, String token) {
        return payload(context.operator(), target, token) == null
                ? GmApprovalDecision.REJECTED : GmApprovalDecision.APPROVED;
    }

    /** 第二复核验证完整解析后的命令，并返回已签发审批中的可信 reviewer 主体。 */
    synchronized String reviewer(GmCommandExecutionRequest request, String target, String token, String claimed) {
        Approval a = payload(request.context().operator(), target, token);
        if (a == null || !"local-reviewer".equals(claimed) || !"maintenance set".equals(request.commandKey())
                || request.arguments().size() != 3 || !a.mode().equals(request.arguments().get(0))
                || !a.reason().equals(request.arguments().get(1)) || !a.revision().equals(request.arguments().get(2))
                || !a.key().equals(request.context().attributes().get("gm.idempotencyKey"))) return "";
        return "local-reviewer";
    }

    /** 原子核销并执行 CAS；审批绑定幂等键，不同 key 不可复用审批。 */
    synchronized boolean commit(GmCommandExecutionRequest request) {
        String token = request.context().approvalId();
        Approval a = payload(request.context().operator(), "server", token);
        String reviewer = reviewer(request, "server", token, request.context().attributes().getOrDefault("gm.secondReviewer", ""));
        if (closed || a == null || reviewer.isBlank() || a.used()) return false;
        if (!state.compareAndSet(Long.parseLong(a.revision()), "ON".equals(a.mode()), clock.instant())) return false;
        approvals.put(token, new Approval(a.mode(), a.reason(), a.revision(), a.key(), a.expires(), true));
        return true;
    }

    private Approval payload(String operator, String target, String token) {
        Approval a = approvals.get(token);
        return a != null && a.expires().isAfter(clock.instant()) && "local-operator".equals(operator)
                && "server".equals(target) ? a : null;
    }

    static void validateIntent(String mode, String reason, long revision, String key) {
        if (!"ON".equals(mode) && !"OFF".equals(mode) || reason == null
                || reason.isBlank() || !reason.matches("[A-Za-z0-9 ., _-]{1,120}") || revision < 0
                || key == null || !key.matches("[A-Za-z0-9._-]{1,128}"))
            throw new IllegalArgumentException("approval intent invalid");
    }
}
''';

/// 从两个外部 Bearer 凭据映射到固定本机运维主体。
String get gmMaintenanceIdentityJava => r'''package group.zn.zero.prototype.gm;

import group.zn.zero.gm.GmCommandContext;
import group.zn.zero.gm.GmIdentityProvider;
import group.zn.zero.gm.GmTransportRequest;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Map;
import java.util.Set;

/** 只从两个运行环境 Bearer 凭据产生固定主体；不信任请求体角色。 @author zn */
final class LocalGmIdentity implements GmIdentityProvider {
    /** 外部配置的操作者凭据字节，不进入诊断。 */
    private final byte[] operator;
    /** 与操作者不同的复核凭据。 */
    private final byte[] reviewer;
    /** 显式装配能力的额外权限；独立配方为空。 */
    private final GmCapability capability;

    LocalGmIdentity(String operator, String reviewer) {
        this(operator, reviewer, GmCapability.NONE);
    }
    LocalGmIdentity(String operator, String reviewer, GmCapability capability) {
        this.capability = capability;
        this.operator = checked(operator).getBytes(StandardCharsets.UTF_8);
        this.reviewer = checked(reviewer).getBytes(StandardCharsets.UTF_8);
        if (MessageDigest.isEqual(this.operator, this.reviewer)) throw new IllegalArgumentException("credentials must differ");
    }

    /** 从已通过严格 JSON 解码的请求提取审批声明；身份只取 Bearer，线程安全且无业务变更。 */
    @Override public GmCommandContext resolve(GmTransportRequest request) {
        var json = com.google.gson.JsonParser.parseString(request.body()).getAsJsonObject();
        var c = authenticate(request.headers(), json.get("traceId").getAsString());
        return new GmCommandContext(c.operator(), c.operatorIp(), c.traceId(), c.roles(), c.permissions(),
                value(json, "approvalToken"), "", Map.of("gm.secondReviewer", value(json, "secondReviewer"),
                "gm.idempotencyKey", value(json, "idempotencyKey")));
    }

    GmCommandContext authenticate(Map<String, String> headers, String traceId) {
        String token = bearer(headers);
        if (matches(token, operator)) return context("local-operator", "operator",
                permissions(Set.of("gm.maintenance.request", "gm.maintenance.write"), capability.operatorPermissions()), traceId);
        if (matches(token, reviewer)) return context("local-reviewer", "reviewer",
                permissions(Set.of("gm.maintenance.approve"), capability.reviewerPermissions()), traceId);
        throw new IllegalArgumentException("identity required");
    }

    private static GmCommandContext context(String operator, String role, Set<String> permissions, String trace) {
        return new GmCommandContext(operator, "127.0.0.1", trace, Set.of(role), permissions,
                "", "", Map.of());
    }
    private static Set<String> permissions(Set<String> base, Set<String> extra) {
        var result = new java.util.HashSet<>(base); result.addAll(extra); return Set.copyOf(result);
    }

    private static String bearer(Map<String, String> headers) {
        String value = headers.entrySet().stream().filter(entry -> entry.getKey().equalsIgnoreCase("authorization"))
                .map(Map.Entry::getValue).findFirst().orElse("");
        if (!value.startsWith("Bearer ") || value.length() > 150) throw new IllegalArgumentException("identity required");
        return value.substring(7);
    }

    private static boolean matches(String token, byte[] expected) {
        return MessageDigest.isEqual(token.getBytes(StandardCharsets.UTF_8), expected);
    }

    private static String checked(String token) {
        if (token == null || !token.matches("[A-Za-z0-9_-]{32,128}")) throw new IllegalArgumentException("credential invalid");
        return token;
    }

    private static String value(com.google.gson.JsonObject json, String key) {
        return json.has(key) ? json.get(key).getAsString() : "";
    }
}
''';

/// 有界本地 JSONL 审计 store；每条白名单记录同步落盘并强制 flush。
String get gmMaintenanceAuditJava => r'''package group.zn.zero.prototype.gm;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import group.zn.zero.gm.GmAuditAppendResult;
import group.zn.zero.gm.GmAuditRecord;
import group.zn.zero.gm.GmAuditRecordStore;
import group.zn.zero.gm.GmAuditPhase;
import group.zn.zero.gm.GmBusinessCommitState;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.time.Instant;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** 只追加安全审计字段，重启恢复索引；容量或文件损坏时 fail-closed。 @author zn */
final class GmAuditFileStore implements GmAuditRecordStore {
    /** 文件索引条数上限。 */
    private static final int MAX_RECORDS = 10000;
    /** 文件字节上限。 */
    private static final long MAX_FILE_BYTES = 10L * 1024 * 1024;
    /** 单条 UTF-8 行预算。 */
    private static final int MAX_LINE_BYTES = 16384;
    /** 持久化字段白名单，固定 REST 来源。 */
    private static final String[] FIELDS = {"entryType", "eventId", "operationId", "time", "phase", "traceId", "commandKey",
        "parameterCount", "dryRun", "result", "businessCommitState", "errorCode", "safeMessage", "operatorRef",
        "sourceAddressRef", "targetType", "targetRef", "approvalRef", "approvalState", "structureFingerprint"};
    /** 规范绝对文件路径。 */
    private final Path file;
    /** 由实例锁保护的事件索引。 */
    private final Map<String, GmAuditRecord> records = new LinkedHashMap<>();
    /** 已确认落盘的文件长度。 */
    private long fileBytes;
    /** 查询快照与慢文件 IO 隔离；只在完整写入后发布。 */
    private volatile List<GmAuditRecord> published = List.of();

    GmAuditFileStore(Path file) { this.file = file.toAbsolutePath().normalize(); checkPath(); load(); }

    /** 同步落盘并发布索引；精确重复不写入，冲突拒绝，IO失败抛出且不发布。 */
    @Override public synchronized GmAuditAppendResult append(GmAuditRecord record) {
        java.util.Objects.requireNonNull(record, "record");
        GmAuditRecord existing = records.get(record.eventId());
        if (existing != null) return existing.equals(record) ? GmAuditAppendResult.DUPLICATE : GmAuditAppendResult.REJECTED;
        if (records.size() >= MAX_RECORDS) throw new IllegalStateException("audit capacity exceeded");
        byte[] line = (json(record) + "\n").getBytes(StandardCharsets.UTF_8);
        if (line.length > MAX_LINE_BYTES || fileBytes + line.length > MAX_FILE_BYTES)
            throw new IllegalStateException("audit file budget exceeded");
        try {
            checkPath();
            Path parent = file.getParent();
            Files.createDirectories(parent);
            if (Files.isSymbolicLink(parent) || Files.isSymbolicLink(file)) throw new IOException("audit symlink rejected");
            try (FileChannel channel = FileChannel.open(file, StandardOpenOption.CREATE, StandardOpenOption.WRITE,
                    StandardOpenOption.APPEND, LinkOption.NOFOLLOW_LINKS)) {
                if (channel.size() != fileBytes) throw new IOException("audit changed externally");
                ByteBuffer bytes = ByteBuffer.wrap(line);
                while (bytes.hasRemaining()) channel.write(bytes);
                channel.force(true);
            }
            fileBytes += line.length;
            records.put(record.eventId(), record);
            published = List.copyOf(records.values());
            return GmAuditAppendResult.ACCEPTED;
        } catch (IOException failure) { throw new IllegalStateException("audit append failed", failure); }
    }

    /** 线程安全精确查询，无文件 IO 或业务变更。 */
    @Override public synchronized boolean containsExact(GmAuditRecord record) {
        return record.equals(records.get(record.eventId()));
    }

    List<GmAuditRecord> snapshot() { return published; }

    private void checkPath() {
        for (Path p = file; p != null; p = p.getParent()) {
            if (Files.isSymbolicLink(p)) throw new IllegalStateException("audit linked path rejected");
        }
    }

    private void load() {
        try {
            if (!Files.exists(file, LinkOption.NOFOLLOW_LINKS)) return;
            if (Files.isSymbolicLink(file) || Files.size(file) > MAX_FILE_BYTES) throw new IOException("audit file invalid");
            byte[] bytes = Files.readAllBytes(file);
            fileBytes = bytes.length;
            String text = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
            if (!text.isEmpty() && !text.endsWith("\n")) throw new IOException("partial audit line");
            for (String line : text.split("\n")) {
                if (line.isEmpty()) throw new IOException("empty audit line");
                if (line.getBytes(StandardCharsets.UTF_8).length > MAX_LINE_BYTES || records.size() >= MAX_RECORDS)
                    throw new IOException("audit record budget exceeded");
                GmAuditRecord record = parse(line);
                if (records.putIfAbsent(record.eventId(), record) != null) throw new IOException("duplicate audit event");
            }
            published = List.copyOf(records.values());
        } catch (Exception failure) { throw new IllegalStateException("audit recovery failed", failure); }
    }

    private static GmAuditRecord parse(String line) {
        JsonObject value = JsonParser.parseString(line).getAsJsonObject();
        if (value.size() != FIELDS.length || java.util.Arrays.stream(FIELDS).anyMatch(field -> !value.has(field)))
            throw new IllegalArgumentException("audit schema invalid");
        GmAuditRecord record = new GmAuditRecord(value.get("eventId").getAsString(), value.get("operationId").getAsString(),
            Instant.parse(value.get("time").getAsString()), GmAuditPhase.valueOf(value.get("phase").getAsString()),
            value.get("traceId").getAsString(), value.get("commandKey").getAsString(),
            value.get("parameterCount").getAsInt(), value.get("dryRun").getAsBoolean(), value.get("result").getAsString(),
            GmBusinessCommitState.valueOf(value.get("businessCommitState").getAsString()), value.get("errorCode").getAsString(),
            value.get("safeMessage").getAsString(), value.get("operatorRef").getAsString(), value.get("sourceAddressRef").getAsString(),
            value.get("targetType").getAsString(), value.get("targetRef").getAsString(), value.get("approvalRef").getAsString(),
            value.get("approvalState").getAsString(), value.get("structureFingerprint").getAsString());
        if (!json(record).equals(line)) throw new IllegalArgumentException("noncanonical audit record");
        return record;
    }

    static String json(GmAuditRecord r) {
        JsonObject j = new JsonObject();
        j.addProperty("entryType", "rest");
        j.addProperty("eventId", r.eventId()); j.addProperty("operationId", r.operationId()); j.addProperty("time", r.time().toString());
        j.addProperty("phase", r.phase().name()); j.addProperty("traceId", r.traceId()); j.addProperty("commandKey", r.commandKey());
        j.addProperty("parameterCount", r.parameterCount()); j.addProperty("dryRun", r.dryRun()); j.addProperty("result", r.result());
        j.addProperty("businessCommitState", r.businessCommitState().name()); j.addProperty("errorCode", r.errorCode());
        j.addProperty("safeMessage", r.safeMessage()); j.addProperty("operatorRef", r.operatorRef());
        j.addProperty("sourceAddressRef", r.sourceAddressRef()); j.addProperty("targetType", r.targetType());
        j.addProperty("targetRef", r.targetRef()); j.addProperty("approvalRef", r.approvalRef());
        j.addProperty("approvalState", r.approvalState()); j.addProperty("structureFingerprint", r.structureFingerprint());
        return j.toString();
    }
}
''';
