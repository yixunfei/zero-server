package group.zn.zero.game.persistence;

import java.util.Objects;

/** 一次玩家货币变更意图；不可变且不包含认证凭据。 @author zn */
public record WalletCommand(String realmId, long playerUid, String currencyId, String transactionId,
        WalletDirection direction, long amountMinor, String reasonCode, String sourceRef) {
    /** 创建并校验外部输入；金额使用正整数最小单位。 */
    public WalletCommand {
        requireIdentity(realmId, playerUid, currencyId, transactionId);
        Objects.requireNonNull(direction, "direction");
        if (amountMinor <= 0) throw new IllegalArgumentException("amountMinor must be positive");
        requireText(reasonCode, "reasonCode", 64);
        requireText(sourceRef, "sourceRef", 256);
    }

    /** 校验可公开用于收据查询的身份与业务键字段。 */
    public static void requireIdentity(String realmId, long playerUid, String currencyId, String transactionId) {
        requireText(realmId, "realmId", 64);
        if (playerUid <= 0) throw new IllegalArgumentException("playerUid must be positive");
        requireText(currencyId, "currencyId", 32);
        requireText(transactionId, "transactionId", 128);
    }

    /** 长度前缀复合幂等键；稳定无歧义，不用于身份认证或授权。 */
    public String idempotencyKey() {
        return part(realmId) + part(Long.toString(playerUid)) + part(currencyId) + part(transactionId);
    }

    private static String part(String value) { return value.length() + ":" + value; }

    private static void requireText(String value, String name, int max) {
        if (value == null || value.isBlank() || value.length() > max || value.chars().anyMatch(Character::isISOControl)) {
            throw new IllegalArgumentException(name + " is invalid");
        }
    }
}
