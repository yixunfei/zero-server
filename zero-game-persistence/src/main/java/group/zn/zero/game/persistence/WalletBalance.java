package group.zn.zero.game.persistence;

/** 玩家某种货币的当前余额视图；事实仍由账本核对。 @author zn */
public record WalletBalance(String realmId, long playerUid, String currencyId,
        long balanceMinor, long accountVersion) {
    /** 创建并校验余额视图。 */
    public WalletBalance {
        if (realmId == null || realmId.isBlank() || playerUid <= 0 || currencyId == null || currencyId.isBlank()
                || balanceMinor < 0 || accountVersion < 0) throw new IllegalArgumentException("wallet balance is invalid");
    }
}
