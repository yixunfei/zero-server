package group.zn.zero.boss;

/** 服务端预声明Boss/规则版本；HP与版本由一个owner维护，不含房间语义。 @author zn */
public record BossDefinition(String bossId, String ruleVersion, long maximumHp) {
    public BossDefinition {
        BossInputs.id(bossId); BossInputs.id(ruleVersion);
        if (maximumHp < 1 || maximumHp > 1_000_000_000_000_000L) throw new IllegalArgumentException("invalid Boss HP");
    }
}
