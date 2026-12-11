package group.zn.zero.boss;

/** 不可变服务预算；所有数量含在途保留，收据不静默驱逐，时间单位毫秒。 @author zn */
public record BossLimits(int maxBosses, int maxSubjects, int maxOpenAttempts,
        int maxOpenAttemptsPerSubject, int maxReceipts, int maxReceiptsPerSubject,
        int maxInflight, int maxEvidenceActions, int attemptTtlMillis,
        int minIssueIntervalMillis, int minSubmitMillis) {
    /** 启动前拒绝非法/跨字段预算，不取得资源。 */
    public BossLimits {
        BossInputs.range(maxBosses, 1, 1024); BossInputs.range(maxSubjects, 1, 1_000_000);
        BossInputs.range(maxOpenAttempts, 1, 1_000_000); BossInputs.range(maxOpenAttemptsPerSubject, 1, 1024);
        BossInputs.range(maxReceipts, 1, 1_000_000); BossInputs.range(maxReceiptsPerSubject, 1, 65536);
        BossInputs.range(maxInflight, 1, 65536); BossInputs.range(maxEvidenceActions, 1, 4096);
        BossInputs.range(attemptTtlMillis, 100, 300000); BossInputs.range(minIssueIntervalMillis, 1, 60000);
        BossInputs.range(minSubmitMillis, 1, 60000);
        if (maxOpenAttemptsPerSubject > maxOpenAttempts || maxReceiptsPerSubject > maxReceipts
                || maxInflight > maxReceipts || minSubmitMillis >= attemptTtlMillis) {
            throw new IllegalArgumentException("conflicting Boss budgets");
        }
    }
    /** 默认值均有界；不是生产容量保证。 */
    public static BossLimits defaults() { return new BossLimits(16, 10000, 4096, 4, 65536, 256, 64, 64, 30000, 100, 25); }
}
