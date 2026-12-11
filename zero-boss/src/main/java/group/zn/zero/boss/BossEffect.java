package group.zn.zero.boss;

/** 可替换验证器给出的候选影响；服务仍验证非负、许可上限和剩余HP，不能直接信任。 @author zn */
public record BossEffect(long damage) { }
