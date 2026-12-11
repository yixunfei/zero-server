package group.zn.zero.game.persistence;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Instant;
import java.util.HexFormat;
import java.util.List;
import java.util.stream.Collectors;

/** WalletChanged v1 的稳定摘要规范；字段顺序不可随 JSON 字段顺序变化。 @author zn */
public final class WalletEventHashes {
    private WalletEventHashes() { }

    /**
     * 计算 envelope 摘要。
     * @return 小写 SHA-256 十六进制摘要。
     */
    public static String sha256(int schemaVersion, String sourceId, String eventId, String aggregateId,
            Instant occurredAt, String traceId, WalletChangedEvent event) {
        List<String> fields = List.of(Integer.toString(schemaVersion), sourceId, eventId, aggregateId,
                occurredAt.toString(), traceId, event.realmId(), Long.toString(event.playerUid()), event.currencyId(),
                event.transactionId(), event.direction().name(), Long.toString(event.amountMinor()), event.reasonCode(),
                event.sourceRef(), event.requestHash(), Long.toString(event.balanceAfter()),
                Long.toString(event.accountVersion()));
        String canonical = fields.stream()
                .map(value -> value.getBytes(StandardCharsets.UTF_8).length + ":" + value)
                .collect(Collectors.joining());
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256")
                    .digest(canonical.getBytes(StandardCharsets.UTF_8)));
        } catch (NoSuchAlgorithmException impossible) {
            throw new IllegalStateException("SHA-256 is unavailable", impossible);
        }
    }
}
