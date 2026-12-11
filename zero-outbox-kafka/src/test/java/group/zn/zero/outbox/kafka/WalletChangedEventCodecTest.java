package group.zn.zero.outbox.kafka;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import group.zn.zero.game.persistence.WalletChangedEvent;
import group.zn.zero.game.persistence.WalletDirection;
import group.zn.zero.game.persistence.WalletEventHashes;
import java.time.Instant;
import org.junit.jupiter.api.Test;

/** WalletChanged wire schema 对 int64 精度、Unicode 与摘要的验证。 @author zn */
final class WalletChangedEventCodecTest {
    private final WalletChangedEventCodec codec = new WalletChangedEventCodec();

    @Test void roundTripsUnicodeAndLongIntegersWithoutJsonNumberLoss() {
        WalletChangedEvent event = event(Long.MAX_VALUE);
        assertEquals(event, codec.decode(codec.encode(event)));
    }

    @Test void matchesIndependentUtf8LengthPrefixedDigestVector() {
        assertEquals("f609565878106761a8e728d85264c3c964f08b441fb4ef96608f7e8489fedbfa", event(7).eventHash());
    }

    @Test void rejectsNonCanonicalIntegerAndTamperedPayload() {
        byte[] encoded = codec.encode(event(7));
        String json = new String(encoded, java.nio.charset.StandardCharsets.UTF_8);
        assertThrows(IllegalArgumentException.class, () -> codec.decode(json
                .replace("\"playerUid\":\"7\"", "\"playerUid\":\"07\"")
                .getBytes(java.nio.charset.StandardCharsets.UTF_8)));
        assertThrows(IllegalArgumentException.class, () -> codec.decode(json
                .replace("奖励", "篡改")
                .getBytes(java.nio.charset.StandardCharsets.UTF_8)));
    }

    @Test void rejectsDuplicateAndUnknownFields() {
        String json = new String(codec.encode(event(7)), java.nio.charset.StandardCharsets.UTF_8);
        assertThrows(IllegalArgumentException.class, () -> codec.decode((json.substring(0, json.length() - 1)
                + ",\"eventType\":\"WalletChanged\"}").getBytes(java.nio.charset.StandardCharsets.UTF_8)));
        assertThrows(IllegalArgumentException.class, () -> codec.decode((json.substring(0, json.length() - 1)
                + ",\"unexpected\":\"value\"}").getBytes(java.nio.charset.StandardCharsets.UTF_8)));
    }

    @Test void rejectsCoercedSchemaMalformedUtf8AndDates() {
        String json = new String(codec.encode(event(7)), java.nio.charset.StandardCharsets.UTF_8);
        for (String schema : java.util.List.of("\"1\"", "1.0", "1.5", "1e0", "null")) {
            assertThrows(IllegalArgumentException.class, () -> codec.decode(json
                    .replace("\"eventSchemaVersion\":1", "\"eventSchemaVersion\":" + schema)
                    .getBytes(java.nio.charset.StandardCharsets.UTF_8)));
        }
        assertThrows(IllegalArgumentException.class, () -> codec.decode(new byte[]{(byte) 0xc3, 0x28}));
        assertThrows(IllegalArgumentException.class, () -> codec.decode(null));
        assertThrows(IllegalArgumentException.class, () -> codec.decode(json.replace("1970-01-01T00:00:00Z", "bad-date")
                .getBytes(java.nio.charset.StandardCharsets.UTF_8)));
    }

    /** 为 wire 和消费行为测试创建带规范摘要的固定事件。 */
    static WalletChangedEvent event(long balance) {
        String aggregate = "5:realm1:74:gold";
        String eventId = aggregate + "2:tx";
        WalletChangedEvent base = new WalletChangedEvent(1, "source|域", eventId, aggregate, Instant.EPOCH,
                "trace", "realm", 7, "gold", "tx", WalletDirection.CREDIT, balance,
                "reward", "奖励😀", "a".repeat(64), balance, 1, "0".repeat(64));
        String hash = WalletEventHashes.sha256(1, base.sourceId(), base.eventId(), base.aggregateId(),
                base.occurredAt(), base.traceId(), base);
        return new WalletChangedEvent(1, base.sourceId(), base.eventId(), base.aggregateId(), base.occurredAt(),
                base.traceId(), base.realmId(), base.playerUid(), base.currencyId(), base.transactionId(),
                base.direction(), base.amountMinor(), base.reasonCode(), base.sourceRef(), base.requestHash(),
                base.balanceAfter(), base.accountVersion(), hash);
    }
}
