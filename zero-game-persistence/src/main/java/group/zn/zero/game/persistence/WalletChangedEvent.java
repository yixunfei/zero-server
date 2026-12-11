package group.zn.zero.game.persistence;

import java.time.Instant;
import java.util.Objects;

/**
 * 钱包事务提交后产生的不可变外部事件；事件身份在重试和人工重放期间保持不变。
 * @author zn
 */
public record WalletChangedEvent(
        int eventSchemaVersion,
        String sourceId,
        String eventId,
        String aggregateId,
        Instant occurredAt,
        String traceId,
        String realmId,
        long playerUid,
        String currencyId,
        String transactionId,
        WalletDirection direction,
        long amountMinor,
        String reasonCode,
        String sourceRef,
        String requestHash,
        long balanceAfter,
        long accountVersion,
        String eventHash) {

    /** 创建并验证 v1 钱包变化事件。 */
    public WalletChangedEvent {
        if (eventSchemaVersion != 1) throw new IllegalArgumentException("unsupported event schema version");
        requireText(sourceId, "sourceId", 128);
        requireText(eventId, "eventId", 512);
        requireText(aggregateId, "aggregateId", 1024);
        Objects.requireNonNull(occurredAt, "occurredAt");
        requireText(traceId, "traceId", 128);
        WalletCommand.requireIdentity(realmId, playerUid, currencyId, transactionId);
        String expectedAggregate = part(realmId) + part(Long.toString(playerUid)) + part(currencyId);
        String expectedEventId = expectedAggregate + part(transactionId);
        if (!expectedAggregate.equals(aggregateId) || !expectedEventId.equals(eventId)) {
            throw new IllegalArgumentException("wallet event identity does not match aggregate or event key");
        }
        Objects.requireNonNull(direction, "direction");
        if (amountMinor <= 0 || balanceAfter < 0 || accountVersion <= 0) {
            throw new IllegalArgumentException("wallet event numeric fields are invalid");
        }
        requireText(reasonCode, "reasonCode", 64);
        requireText(sourceRef, "sourceRef", 256);
        requireText(requestHash, "requestHash", 64);
        requireText(eventHash, "eventHash", 64);
        if (!requestHash.matches("[0-9a-f]{64}") || !eventHash.matches("[0-9a-f]{64}")) {
            throw new IllegalArgumentException("wallet digest must be lowercase SHA-256");
        }
    }

    /** 事件的稳定消费去重键。 */
    public String consumerKey(String consumerId) {
        requireText(consumerId, "consumerId", 128);
        return part(consumerId) + part(sourceId) + part(eventId);
    }

    /** Kafka 分区 key；长度前缀保证 source 与 aggregate 组合无歧义。 */
    public String kafkaKey() {
        return sourceId.length() + ":" + sourceId + aggregateId.length() + ":" + aggregateId;
    }

    private static void requireText(String value, String name, int max) {
        if (value == null || value.isBlank() || value.length() > max
                || value.chars().anyMatch(Character::isISOControl)) {
            throw new IllegalArgumentException(name + " is invalid");
        }
        for (int index = 0; index < value.length(); index++) {
            char current = value.charAt(index);
            if (Character.isHighSurrogate(current)) {
                if (++index >= value.length() || !Character.isLowSurrogate(value.charAt(index))) {
                    throw new IllegalArgumentException(name + " has an unpaired Unicode surrogate");
                }
            } else if (Character.isLowSurrogate(current)) {
                throw new IllegalArgumentException(name + " has an unpaired Unicode surrogate");
            }
        }
    }

    private static String part(String value) { return value.length() + ":" + value; }
}
