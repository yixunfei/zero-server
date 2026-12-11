package group.zn.zero.boss;

import group.zn.zero.core.error.ZeroException;
import java.util.Map;
import java.util.Objects;

/** quota-action-v1最小参考规则：有限动作/可信额度/服务端动作表；不证明真实游玩或完整反作弊。 @author zn */
public final class QuotaActionValidator implements BossResultValidator {
    /** 固定服务端规则版本。 */
    public static final String RULE_VERSION = "quota-action-v1";
    /** 每个动作的服务端消耗、伤害系数、与前一动作最短间隔。 */
    public record ActionRule(int cost, int damagePerPower, int minimumIntervalMillis) {
        public ActionRule {
            BossInputs.range(cost, 1, 1_000_000); BossInputs.range(damagePerPower, 1, 1000);
            BossInputs.range(minimumIntervalMillis, 1, 60000);
        }
    }
    private final Map<String, ActionRule> actions;
    /** 只接受1..64个可信动作定义，先限长后复制；不读取客户端装备或攻击力。 */
    public QuotaActionValidator(final Map<String, ActionRule> actions) {
        if (actions == null || actions.isEmpty() || actions.size() > 64) throw new IllegalArgumentException("invalid action table");
        actions.forEach((id, rule) -> { BossInputs.id(id); if (id.length() > 32) throw new IllegalArgumentException("action id too long"); Objects.requireNonNull(rule); });
        this.actions = Map.copyOf(actions);
    }
    /** 参考动作表；服务端允许替换，规则版本由Boss定义明确绑定。 */
    public static QuotaActionValidator defaults() {
        return new QuotaActionValidator(Map.of("strike", new ActionRule(1, 10, 100), "heavy", new ActionRule(3, 25, 300)));
    }
    @Override public BossEffect validate(final BossValidationContext context, final BossEvidence evidence) {
        if (!RULE_VERSION.equals(context.permit().ruleVersion())) throw invalid();
        long realElapsed = context.serverNowMillis() - context.permit().issuedAtMillis();
        long cost = 0, damage = 0, previous = 0;
        int sequence = 0;
        if (realElapsed < 0 || evidence.actions().size() > context.permit().maxActions()) throw invalid();
        for (BossAction step : evidence.actions()) {
            ActionRule rule = actions.get(step.actionId());
            if (rule == null || step.sequence() != ++sequence || step.elapsedMillis() > realElapsed
                    || step.elapsedMillis() - previous < rule.minimumIntervalMillis()) throw invalid();
            previous = step.elapsedMillis();
            cost = Math.addExact(cost, rule.cost());
            damage = Math.addExact(damage, Math.multiplyExact((long) rule.damagePerPower(), context.permit().grant().attackPower()));
            if (cost > context.permit().grant().actionQuota() || damage > context.permit().grant().maxDamage()) throw invalid();
        }
        return new BossEffect(Math.min(damage, context.boss().hp()));
    }
    private static ZeroException invalid() { return ZeroException.of(BossErrorCode.INVALID_EVIDENCE); }
}
