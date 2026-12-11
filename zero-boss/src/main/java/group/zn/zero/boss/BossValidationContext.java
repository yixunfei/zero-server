package group.zn.zero.boss;

/** 不可变服务端验证上下文；服务器真实elapsed以许可签发时间和校验时刻计算。 @author zn */
public record BossValidationContext(BossPermit permit, BossSnapshot boss, long serverNowMillis) { }
