package group.zn.zero.boss;

/** 不可预测许可绑定可信主体/属性、Boss、epoch、规则/状态版本、时间和动作额度。 @author zn */
public record BossPermit(String attemptId, String epoch, String subject, String bossId, String ruleVersion,
        long bossVersion, long issuedAtMillis, long expiresAtMillis, int maxActions, BossGrant grant) { }
