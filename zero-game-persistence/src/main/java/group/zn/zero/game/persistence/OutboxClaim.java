package group.zn.zero.game.persistence;

import java.time.Instant;
import java.util.Objects;

/** 一次带 fencing token 的 outbox 租约。 @author zn */
public record OutboxClaim(WalletChangedEvent event, String owner, String leaseToken,
        Instant leaseUntil, int attemptsTotal, int attemptsInCycle) {
    /** 创建并验证 claim 快照。 */
    public OutboxClaim {
        Objects.requireNonNull(event, "event");
        requireText(owner, "owner", 128);
        requireText(leaseToken, "leaseToken", 64);
        Objects.requireNonNull(leaseUntil, "leaseUntil");
        if (attemptsTotal <= 0 || attemptsInCycle <= 0) throw new IllegalArgumentException("attempts must be positive");
    }

    private static void requireText(String value, String name, int max) {
        if (value == null || value.isBlank() || value.length() > max) throw new IllegalArgumentException(name + " is invalid");
    }
}
