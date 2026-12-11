package group.zn.zero.boss;

/** 服务端授权快照；禁止从客户端证据覆盖攻击属性/配额/权限版本。 @author zn */
public record BossGrant(String authorizationVersion, int attackPower, int actionQuota, long maxDamage) {
    public BossGrant {
        BossInputs.id(authorizationVersion);
        BossInputs.range(attackPower, 1, 1_000_000); BossInputs.range(actionQuota, 1, 1_000_000_000);
        if (maxDamage < 1 || maxDamage > 1_000_000_000_000_000L) throw new IllegalArgumentException("invalid damage quota");
    }
}
