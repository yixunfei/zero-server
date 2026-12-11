package group.zn.zero.game.persistence;

/** 货币命令的稳定结果；重复请求返回同一业务结果。 @author zn */
public record WalletResult(String idempotencyKey, WalletStatus status, long balanceAfter,
        long accountVersion, String reasonCode) {
    /** 创建并校验持久化结果。 */
    public WalletResult {
        if (idempotencyKey == null || idempotencyKey.isBlank() || balanceAfter < 0 || accountVersion < 0
                || reasonCode == null || reasonCode.isBlank()) {
            throw new IllegalArgumentException("wallet result is invalid");
        }
        if (status == null) throw new NullPointerException("status");
    }
}
