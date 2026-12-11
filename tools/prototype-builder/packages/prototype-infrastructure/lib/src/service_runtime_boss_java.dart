/// WorldBossService 的严格协议适配；借用状态 owner 与快照 hub，不拥有线程或生命周期。
const serviceBossOperationsJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import group.zn.zero.boss.BossAction;
import group.zn.zero.boss.BossDefinition;
import group.zn.zero.boss.BossErrorCode;
import group.zn.zero.boss.BossEvidence;
import group.zn.zero.boss.BossPermit;
import group.zn.zero.boss.BossReceipt;
import group.zn.zero.boss.BossSnapshot;
import group.zn.zero.boss.BossSubmission;
import group.zn.zero.boss.WorldBossService;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.statesync.BoundedTopicSnapshots;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;

/** Boss协议边界；身份来自已认证入口，伤害/权限/属性不接受客户端覆盖。 @author zn */
public final class BossOperations {
    private static final Set<String> READ_KEYS = Set.of("operation", "bossId");
    private static final Set<String> SUBMIT_KEYS = Set.of("operation", "epoch", "attemptId", "operationId", "expectedVersion", "actions");
    private static final Set<String> RECEIPT_KEYS = Set.of("operation", "epoch", "operationId");
    private static final Set<String> ACTION_KEYS = Set.of("sequence", "actionId", "elapsedMillis");
    private final WorldBossService boss;
    private final BoundedTopicSnapshots topics;
    private final int maxEvidenceActions;

    /** 借用资源；maxEvidenceActions必须与此owner的BossLimits一致，由同一有效配置装配。 */
    public BossOperations(final WorldBossService boss, final BoundedTopicSnapshots topics, final int maxEvidenceActions) {
        if (maxEvidenceActions < 1 || maxEvidenceActions > 4096) throw new IllegalArgumentException("invalid Boss action budget");
        this.boss = Objects.requireNonNull(boss); this.topics = Objects.requireNonNull(topics);
        this.maxEvidenceActions = maxEvidenceActions;
    }

    /** 固定操作集合；严格字段和十进制字符串，不自动重试写入，异常不回显消息或原请求。 */
    public JsonObject execute(final String trustedSubject, final JsonObject request) {
        try {
            if (request == null) throw new IllegalArgumentException("INVALID_REQUEST");
            return switch (ServiceJson.string(request, "operation")) {
                case "bossSnapshot" -> {
                    ServiceJson.keys(request, READ_KEYS);
                    BossSnapshot snapshot = boss.snapshot(trustedSubject, ServiceJson.string(request, "bossId"));
                    publish(snapshot); yield ServiceJson.success(snapshotJson(snapshot));
                }
                case "bossIssue" -> {
                    ServiceJson.keys(request, READ_KEYS);
                    yield ServiceJson.success(permitJson(boss.issue(trustedSubject, ServiceJson.string(request, "bossId"))));
                }
                case "bossSubmit" -> submit(trustedSubject, request);
                case "bossReceipt" -> {
                    ServiceJson.keys(request, RECEIPT_KEYS);
                    var status = boss.querySubmission(trustedSubject, ServiceJson.string(request, "epoch"), ServiceJson.string(request, "operationId"));
                    var out = new JsonObject(); out.addProperty("epoch", boss.epoch()); out.addProperty("status", status.status().name());
                    if (status.receipt() != null) out.add("receipt", receiptJson(status.receipt()));
                    yield ServiceJson.success(out);
                }
                default -> ServiceJson.error("UNKNOWN_OPERATION");
            };
        } catch (ZeroException failure) {
            return ServiceJson.error(failure.errorCode() instanceof BossErrorCode code ? code.code() : "BOSS_OPERATION_FAILED");
        } catch (SnapshotPublicationFailure failure) {
            return ServiceJson.error("BOSS_SNAPSHOT_NOTIFICATION_FAILED");
        } catch (IllegalArgumentException failure) {
            return ServiceJson.error("INVALID_REQUEST");
        } catch (RuntimeException failure) {
            return ServiceJson.error("BOSS_OPERATION_FAILED");
        }
    }

    private JsonObject submit(final String subject, final JsonObject request) {
        ServiceJson.keys(request, SUBMIT_KEYS);
        var actionsValue = request.get("actions");
        if (actionsValue == null || !actionsValue.isJsonArray()) throw new IllegalArgumentException("INVALID_REQUEST");
        JsonArray values = actionsValue.getAsJsonArray(); int count = values.size();
        if (count < 1 || count > maxEvidenceActions) throw new IllegalArgumentException("INVALID_REQUEST");
        var actions = new ArrayList<BossAction>(count);
        for (int i = 0; i < count; i++) {
            var value = values.get(i);
            if (!value.isJsonObject()) throw new IllegalArgumentException("INVALID_REQUEST");
            JsonObject action = value.getAsJsonObject(); ServiceJson.keys(action, ACTION_KEYS);
            actions.add(new BossAction((int) ServiceJson.longValue(action, "sequence", 1, 4096),
                    ServiceJson.string(action, "actionId"), ServiceJson.longValue(action, "elapsedMillis", 0, 300000)));
        }
        var submission = new BossSubmission(ServiceJson.string(request, "epoch"), ServiceJson.string(request, "attemptId"),
                ServiceJson.string(request, "operationId"), ServiceJson.longValue(request, "expectedVersion", 0, Long.MAX_VALUE - 1), new BossEvidence(actions));
        BossReceipt receipt = boss.submit(subject, submission);
        // 已记录REJECTED是确定业务终态，信封成功表示协议处理完成，不表示战果提交。
        if (receipt.outcome() == BossReceipt.Outcome.REJECTED) return ServiceJson.success(receiptResult(receipt));
        try {
            // 提交和通知不是事务。重新读取当前权威状态，迟到快照由来源版本拒绝覆盖。
            var notification = publish(boss.snapshot(subject, receipt.bossId()));
            var result = receiptResult(receipt); result.add("notification", notificationJson(notification));
            return ServiceJson.success(result);
        } catch (RuntimeException failure) {
            var failed = ServiceJson.error("BOSS_COMMITTED_NOTIFICATION_FAILED"); failed.addProperty("committed", true);
            failed.add("result", receiptResult(receipt)); return failed;
        }
    }

    /** 先按可信主体授权并修复当前快照，再由调用方在同一hub原子订阅；主题不是权限或房间。 */
    public String subscriptionTopic(final String trustedSubject, final String bossId) {
        BossSnapshot snapshot = boss.snapshot(trustedSubject, bossId); publish(snapshot); return topic(snapshot.bossId());
    }

    private BoundedTopicSnapshots.PublishResult publish(final BossSnapshot snapshot) {
        try {
            return topics.publishAtVersion(topic(snapshot.bossId()), snapshot.version(), bytes(snapshot));
        } catch (RuntimeException failure) { throw new SnapshotPublicationFailure(); }
    }

    /** 验证完整ASCII业务ID再摘要；保留模块128字符空间，不以主题名称替代授权。 */
    public static String topic(final String bossId) {
        id(bossId);
        try { return "boss." + HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(bossId.getBytes(StandardCharsets.US_ASCII))); }
        catch (NoSuchAlgorithmException failure) { throw new IllegalStateException("SHA-256 unavailable", failure); }
    }

    /** 固定顺序的权威全量快照；所有协议整数使用十进制字符串。 */
    public static JsonObject snapshotJson(final BossSnapshot snapshot) {
        Objects.requireNonNull(snapshot); var out = new JsonObject();
        out.addProperty("epoch", snapshot.epoch()); out.addProperty("bossId", snapshot.bossId()); out.addProperty("ruleVersion", snapshot.ruleVersion());
        out.addProperty("hp", Long.toString(snapshot.hp())); out.addProperty("maximumHp", Long.toString(snapshot.maximumHp()));
        out.addProperty("version", Long.toString(snapshot.version())); return out;
    }

    /** hub启动必须使用此真实版本0/满HP初态，不能用空载荷占位后以同版替换。 */
    public static Map<String, byte[]> initialSnapshots(final String epoch, final List<BossDefinition> definitions) {
        id(epoch); Objects.requireNonNull(definitions); int count = definitions.size();
        if (count < 1 || count > 1024) throw new IllegalArgumentException("invalid Boss definitions");
        var result = new LinkedHashMap<String, byte[]>();
        for (int i = 0; i < count; i++) {
            BossDefinition definition = Objects.requireNonNull(definitions.get(i));
            var snapshot = new BossSnapshot(epoch, definition.bossId(), definition.ruleVersion(), definition.maximumHp(), definition.maximumHp(), 0);
            if (result.putIfAbsent(topic(definition.bossId()), bytes(snapshot)) != null) throw new IllegalArgumentException("duplicate Boss definition");
        }
        if (definitions.size() != count) throw new IllegalArgumentException("Boss definitions changed");
        return Map.copyOf(result);
    }

    private static byte[] bytes(final BossSnapshot snapshot) { return snapshotJson(snapshot).toString().getBytes(StandardCharsets.UTF_8); }
    private static void id(final String value) {
        if (value == null || value.length() > 128 || !value.matches("[A-Za-z0-9][A-Za-z0-9_.-]{0,127}")) throw new IllegalArgumentException("INVALID_REQUEST");
    }
    private static JsonObject permitJson(final BossPermit permit) {
        var out = new JsonObject(); out.addProperty("epoch", permit.epoch()); out.addProperty("attemptId", permit.attemptId());
        out.addProperty("bossId", permit.bossId()); out.addProperty("ruleVersion", permit.ruleVersion());
        out.addProperty("bossVersion", Long.toString(permit.bossVersion())); out.addProperty("issuedAtMillis", Long.toString(permit.issuedAtMillis()));
        out.addProperty("expiresAtMillis", Long.toString(permit.expiresAtMillis())); out.addProperty("maxActions", Integer.toString(permit.maxActions()));
        out.addProperty("actionQuota", Integer.toString(permit.grant().actionQuota())); out.addProperty("maxDamage", Long.toString(permit.grant().maxDamage()));
        return out;
    }
    private static JsonObject receiptJson(final BossReceipt receipt) {
        var out = new JsonObject(); out.addProperty("receiptId", receipt.receiptId()); out.addProperty("epoch", receipt.epoch());
        out.addProperty("operationId", receipt.operationId()); out.addProperty("attemptId", receipt.attemptId()); out.addProperty("bossId", receipt.bossId());
        out.addProperty("outcome", receipt.outcome().name()); out.addProperty("damage", Long.toString(receipt.damage()));
        out.addProperty("hp", Long.toString(receipt.hp())); out.addProperty("version", Long.toString(receipt.version()));
        if (receipt.rejection() != null) out.addProperty("rejection", receipt.rejection().code()); return out;
    }
    private static JsonObject receiptResult(final BossReceipt receipt) {
        var result = new JsonObject(); result.addProperty("epoch", receipt.epoch()); result.add("receipt", receiptJson(receipt)); return result;
    }
    /** 仅报告快照/通知准入及本次主动摘除；不是远端已收到，后续IO失败由closed和重连恢复。 */
    private static JsonObject notificationJson(final BoundedTopicSnapshots.PublishResult publication) {
        var result = new JsonObject(); result.addProperty("status", publication.applied() ? "PUBLISHED" : "CURRENT_OR_NEWER");
        result.addProperty("version", Long.toString(publication.version()));
        result.addProperty("acceptedSubscribers", Integer.toString(publication.acceptedSubscribers()));
        result.addProperty("disconnectedSubscribers", Integer.toString(publication.disconnectedSubscribers())); return result;
    }
    /** 只暴露稳定通知阶段错误，不保存底层异常或载荷。 @author zn */
    private static final class SnapshotPublicationFailure extends IllegalStateException {
        private static final long serialVersionUID = 1L;
        private SnapshotPublicationFailure() { super("BOSS_SNAPSHOT_NOTIFICATION_FAILED"); }
    }
}
''';
