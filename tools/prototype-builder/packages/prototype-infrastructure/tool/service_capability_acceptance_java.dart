/// 真实用户扩展，仅借用生成组合根；不复制认证、监听或资源生命周期。
const serviceCapabilityBusinessFiles = <String, String>{
  'src/main/java/game/capabilities/CapabilityRules.java': _rules,
  'src/main/java/game/capabilities/CapabilityBusiness.java': _business,
  'src/main/java/game/capabilities/CapabilityApplication.java': _application,
};

const _rules = r'''package game.capabilities;

import group.zn.zero.boss.BossAccessPolicy;
import group.zn.zero.boss.BossEffect;
import group.zn.zero.boss.BossGrant;
import group.zn.zero.boss.BossResultValidator;
import group.zn.zero.boss.QuotaActionValidator;
import group.zn.zero.prototype.ServiceRules;
import group.zn.zero.social.chat.ChatAccess;
import java.util.concurrent.atomic.AtomicBoolean;

/** 固定world的有限参考规则；只收紧服务端验证影响，不证明完整反作弊。 @author zn */
public final class CapabilityRules implements ServiceRules {
    private final AtomicBoolean chatRevoked = new AtomicBoolean();
    private final AtomicBoolean bossRevoked = new AtomicBoolean();

    /** 已知主体检查仍由框架强制；动态规则每次投递前生效。 */
    @Override public ChatAccess chatAccess() {
        return (subject, channel, action) -> !"alice".equals(subject) || !chatRevoked.get();
    }
    /** 权限与属性来自服务端；客户端不能提交角色或攻击力。 */
    @Override public BossAccessPolicy bossAccess() {
        return (subject, bossId) -> "alice".equals(subject) && bossRevoked.get()
                ? null : new BossGrant("reference-v1", 1, 10, 100);
    }
    /** 保留可信时间、额度、动作表、剩余HP校验；候选伤害最多3。 */
    @Override public BossResultValidator bossValidator() {
        var reference = QuotaActionValidator.defaults();
        return (context, evidence) -> new BossEffect(Math.min(reference.validate(context, evidence).damage(), 3));
    }
    /** 仅CapabilityBusiness的已认证operator入口调用，无客户端角色属性。 */
    public void revokeChat() { chatRevoked.set(true); }
    /** 仅CapabilityBusiness的已认证operator入口调用。 */
    public void revokeBoss() { bossRevoked.set(true); }
}
''';

const _business = r'''package game.capabilities;

import com.google.gson.JsonObject;
import group.zn.zero.boss.BossReceipt;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.prototype.DefaultServiceBusiness;
import group.zn.zero.prototype.ServiceBusiness;
import group.zn.zero.prototype.ServiceJson;
import group.zn.zero.prototype.ServiceResources;
import group.zn.zero.ranking.RankingEntry;
import group.zn.zero.ranking.RankingErrorCode;
import group.zn.zero.ranking.ScoreMergeMode;
import java.nio.charset.StandardCharsets;
import java.util.Objects;
import java.util.Set;

/**
 * world战果→排行奖励→本人通知的非事务示例。Boss原提交、排行收据和通知各自独立。
 * 只信任Boss服务中的原收据，不接受客户端分数。固定world版本作为序号；不适用于跨Boss共用序号域。
 * 资源全部借用。同步串行只用于这个小样本的业务桥接，不创建线程、连接或第二份存储。
 * @author zn
 */
public final class CapabilityBusiness implements ServiceBusiness {
    private final ServiceResources resources;
    private final CapabilityRules rules;
    private final DefaultServiceBusiness reference;

    /** 借用组合根资源和同一个规则实例，不转移关闭责任。 */
    public CapabilityBusiness(final ServiceResources resources, final CapabilityRules rules) {
        this.resources = Objects.requireNonNull(resources); this.rules = Objects.requireNonNull(rules);
        reference = new DefaultServiceBusiness(resources);
    }
    /** 固定用户入口；网络已认证主体是唯一身份来源。写失败不自动换key重试。 */
    @Override public synchronized JsonObject execute(final String subject, final JsonObject request) {
        String operation = ServiceJson.string(request, "operation");
        if ("revokeChat".equals(operation) || "revokeBoss".equals(operation)) return revoke(subject, request, operation);
        if ("refreshReward".equals(operation)) {
            ServiceJson.keys(request, Set.of("operation", "epoch", "operationId"));
            var query = new JsonObject(); query.addProperty("operation", "bossReceipt");
            query.addProperty("epoch", ServiceJson.string(request, "epoch"));
            query.addProperty("operationId", ServiceJson.string(request, "operationId"));
            return reward(subject, reference.execute(subject, query));
        }
        JsonObject response = reference.execute(subject, request);
        return "bossSubmit".equals(operation) ? reward(subject, response) : response;
    }
    private JsonObject revoke(final String subject, final JsonObject request, final String operation) {
        ServiceJson.keys(request, Set.of("operation"));
        if (!"operator".equals(subject)) return ServiceJson.error("FORBIDDEN");
        if ("revokeChat".equals(operation)) rules.revokeChat(); else rules.revokeBoss();
        var result = new JsonObject(); result.addProperty("revoked", operation); return ServiceJson.success(result);
    }
    private JsonObject reward(final String subject, final JsonObject response) {
        if (!response.has("result") || !response.getAsJsonObject("result").has("receipt")) return response;
        JsonObject result = response.getAsJsonObject("result");
        JsonObject original = result.getAsJsonObject("receipt");
        if (!"COMMITTED".equals(ServiceJson.string(original, "outcome"))) return response;
        var details = new JsonObject(); details.addProperty("rankingState", "NOT_ATTEMPTED");
        details.addProperty("pushState", "NOT_ATTEMPTED"); result.add("reward", details);
        details.addProperty("recovery", "bossReceipt + rankingReceipt + snapshot; explicit refreshReward with original epoch/operationId");
        try {
            // 不从网络请求取damage/version/receiptId；重新取得可信主体的服务端原始收据。
            BossReceipt receipt = resources.boss().querySubmission(subject, ServiceJson.string(original, "epoch"),
                    ServiceJson.string(original, "operationId")).receipt();
            if (receipt == null || receipt.outcome() != BossReceipt.Outcome.COMMITTED || !"world".equals(receipt.bossId())) {
                return partial(response, "BOSS_COMMITTED_REWARD_UNAVAILABLE");
            }
            details.addProperty("rankingEpoch", resources.ranking().epoch()); details.addProperty("rankingId", "r");
            details.addProperty("seasonId", "s"); details.addProperty("seasonSequence", "1");
            details.addProperty("sequence", Long.toString(receipt.version())); details.addProperty("operationId", receipt.receiptId());
            RankingEntry entry;
            try {
                entry = resources.ranking().submitScore("r", "s", subject, receipt.damage(), 0, ScoreMergeMode.ADD,
                        receipt.version(), receipt.receiptId());
                details.addProperty("rankingState", "COMMITTED"); details.addProperty("score", Long.toString(entry.score()));
            } catch (RuntimeException failure) {
                // 当前LocalRankingService的收据容量检查先于索引/分数/收据修改。
                // 只将此已核实稳定错误分类为明确拒绝；其他异常仍可能发生于提交后回调。
                if (failure instanceof ZeroException known
                        && known.errorCode() == RankingErrorCode.RANKING_IDEMPOTENCY_CAPACITY_EXCEEDED) {
                    details.addProperty("rankingState", "REJECTED_BEFORE_COMMIT");
                    details.addProperty("rankingErrorCode", known.code());
                } else details.addProperty("rankingState", "RESULT_UNKNOWN_QUERY_RECEIPT");
                return partial(response, "BOSS_COMMITTED_REWARD_FAILED");
            }
            return publishReward(subject, receipt, entry, response, details);
        } catch (RuntimeException failure) {
            return partial(response, "BOSS_COMMITTED_REWARD_UNAVAILABLE");
        }
    }
    private JsonObject publishReward(final String subject, final BossReceipt receipt, final RankingEntry entry,
            final JsonObject response, final JsonObject details) {
        var payload = new JsonObject(); payload.addProperty("event", "worldReward");
        payload.addProperty("receiptId", receipt.receiptId()); payload.addProperty("bossVersion", Long.toString(receipt.version()));
        payload.addProperty("damage", Long.toString(receipt.damage())); payload.addProperty("score", Long.toString(entry.score()));
        try {
            // 本样本的私有主题专用于world奖励，来源版本不能与CAS发布混用；旧重放不会覆盖新通知。
            var publication = resources.topics().publishAtVersion(ServiceResources.topic(subject), receipt.version(),
                    payload.toString().getBytes(StandardCharsets.UTF_8));
            details.addProperty("pushState", publication.applied() ? "PUBLISHED" : "CURRENT_OR_NEWER");
            details.addProperty("pushVersion", Long.toString(publication.version()));
            details.addProperty("acceptedSubscribers", Integer.toString(publication.acceptedSubscribers()));
            details.addProperty("disconnectedSubscribers", Integer.toString(publication.disconnectedSubscribers()));
            // 这些是准入/主动摘除统计，不表示可靠送达；原Boss通知失败的信封仍保留。
            return response;
        } catch (RuntimeException failure) {
            details.addProperty("pushState", "FAILED_QUERY_SNAPSHOT");
            return partial(response, "BOSS_COMMITTED_REWARD_NOTIFICATION_FAILED");
        }
    }
    private static JsonObject partial(final JsonObject original, final String code) {
        var failed = ServiceJson.error(code); failed.addProperty("committed", true);
        failed.add("result", original.getAsJsonObject("result"));
        if (original.has("errorCode")) failed.add("bossNotificationError", original.get("errorCode"));
        return failed;
    }
}
''';

const _application = r'''package game.capabilities;

import group.zn.zero.net.ServerType;
import group.zn.zero.prototype.ServiceApplication;
import group.zn.zero.prototype.ServiceSettings;
import java.nio.file.Path;

/** 用户入口仅替换业务/规则工厂；生成组合根继续拥有身份、监听、资源和关闭责任。 @author zn */
public final class CapabilityApplication {
    private CapabilityApplication() { }
    /** 参数只有外部配置路径；stdin一行请求正常关闭，不输出材料或业务载荷。 */
    public static void main(final String[] args) throws Exception {
        if (args.length != 1) throw new IllegalArgumentException("one configuration path required");
        var rules = new CapabilityRules();
        try (var app = new ServiceApplication(ServiceSettings.load(Path.of(args[0])),
                ignored -> resources -> new CapabilityBusiness(resources, rules), ignored -> rules)) {
            var hook = new Thread(app::close, "capabilities-shutdown"); Runtime.getRuntime().addShutdownHook(hook);
            try {
                for (var spec : ServiceApplication.SERVICES) {
                    System.out.println("SERVICE_READY " + spec.id() + " tcp=" + app.port(spec.id(), ServerType.TCP)
                            + " websocket=" + app.port(spec.id(), ServerType.WEBSOCKET));
                }
                System.out.flush(); System.in.read();
            } finally { Runtime.getRuntime().removeShutdownHook(hook); }
        }
        System.out.println("CAPABILITIES_CLOSED");
    }
}
''';
