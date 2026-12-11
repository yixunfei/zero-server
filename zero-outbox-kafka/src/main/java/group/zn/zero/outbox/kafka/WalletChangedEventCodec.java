package group.zn.zero.outbox.kafka;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.google.gson.stream.JsonReader;
import java.io.StringReader;
import java.io.IOException;
import java.util.HashSet;
import java.util.Set;
import group.zn.zero.game.persistence.WalletChangedEvent;
import group.zn.zero.game.persistence.WalletDirection;
import group.zn.zero.game.persistence.WalletEventHashes;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.Objects;

/** WalletChanged v1 JSON 编解码器；长整数使用规范十进制字符串保持客户端精度。 @author zn */
public final class WalletChangedEventCodec {
    /** 外部事件单条大小上限。 */
    public static final int MAX_EVENT_BYTES = 64 * 1024;

    /** 编码事件为 UTF-8 JSON。 */
    public byte[] encode(WalletChangedEvent event) {
        Objects.requireNonNull(event, "event");
        JsonObject json = new JsonObject();
        json.addProperty("eventSchemaVersion", event.eventSchemaVersion());
        json.addProperty("eventType", "WalletChanged");
        json.addProperty("sourceId", event.sourceId());
        json.addProperty("eventId", event.eventId());
        json.addProperty("aggregateId", event.aggregateId());
        json.addProperty("occurredAt", event.occurredAt().toString());
        json.addProperty("traceId", event.traceId());
        json.addProperty("realmId", event.realmId());
        json.addProperty("playerUid", Long.toString(event.playerUid()));
        json.addProperty("currencyId", event.currencyId());
        json.addProperty("transactionId", event.transactionId());
        json.addProperty("direction", event.direction().name());
        json.addProperty("amountMinor", Long.toString(event.amountMinor()));
        json.addProperty("reasonCode", event.reasonCode());
        json.addProperty("sourceRef", event.sourceRef());
        json.addProperty("requestHash", event.requestHash());
        json.addProperty("balanceAfter", Long.toString(event.balanceAfter()));
        json.addProperty("accountVersion", Long.toString(event.accountVersion()));
        json.addProperty("eventHash", event.eventHash());
        byte[] bytes = json.toString().getBytes(StandardCharsets.UTF_8);
        if (bytes.length > MAX_EVENT_BYTES) throw new IllegalArgumentException("wallet event is too large");
        return bytes;
    }

    /** 解码并校验 WalletChanged v1 envelope。 */
    public WalletChangedEvent decode(byte[] payload) {
        if (payload == null) throw new IllegalArgumentException("wallet event must not be a tombstone");
        try {
            return decodeValidated(payload);
        } catch (java.nio.charset.CharacterCodingException | java.time.DateTimeException
                | com.google.gson.JsonParseException | IllegalStateException | ArithmeticException failure) {
            throw new IllegalArgumentException("wallet event encoding or schema is invalid", failure);
        }
    }

    private WalletChangedEvent decodeValidated(byte[] payload) throws java.nio.charset.CharacterCodingException {
        if (payload.length == 0 || payload.length > MAX_EVENT_BYTES) throw new IllegalArgumentException("wallet event size is invalid");
        String text = StandardCharsets.UTF_8.newDecoder()
                .onMalformedInput(java.nio.charset.CodingErrorAction.REPORT)
                .onUnmappableCharacter(java.nio.charset.CodingErrorAction.REPORT)
                .decode(java.nio.ByteBuffer.wrap(payload)).toString();
        validateObject(text);
        JsonObject json = JsonParser.parseString(text).getAsJsonObject();
        if (json.entrySet().size() != 19 || json.entrySet().stream().anyMatch(entry -> !FIELDS.contains(entry.getKey()))) {
            throw new IllegalArgumentException("wallet event fields are invalid");
        }
        if (!"WalletChanged".equals(text(json, "eventType"))) throw new IllegalArgumentException("unsupported wallet event type");
        if (json.get("eventSchemaVersion").getAsInt() != 1) throw new IllegalArgumentException("unsupported wallet event schema");
        WalletChangedEvent event = new WalletChangedEvent(1, text(json, "sourceId"), text(json, "eventId"), text(json, "aggregateId"),
                Instant.parse(text(json, "occurredAt")), text(json, "traceId"), text(json, "realmId"),
                longValue(json, "playerUid"), text(json, "currencyId"), text(json, "transactionId"),
                WalletDirection.valueOf(text(json, "direction")), longValue(json, "amountMinor"),
                text(json, "reasonCode"), text(json, "sourceRef"), text(json, "requestHash"),
                longValue(json, "balanceAfter"), longValue(json, "accountVersion"), text(json, "eventHash"));
        if (!event.occurredAt().toString().equals(text(json, "occurredAt"))
                || !event.occurredAt().equals(Instant.ofEpochMilli(event.occurredAt().toEpochMilli()))) {
            throw new IllegalArgumentException("wallet event time must be canonical UTC with millisecond precision");
        }
        String expected = WalletEventHashes.sha256(event.eventSchemaVersion(), event.sourceId(), event.eventId(),
                event.aggregateId(), event.occurredAt(), event.traceId(), event);
        if (!expected.equals(event.eventHash())) throw new IllegalArgumentException("wallet event hash mismatch");
        return event;
    }

    private String text(JsonObject json, String name) {
        if (!json.has(name) || !json.get(name).isJsonPrimitive() || !json.get(name).getAsJsonPrimitive().isString()) {
            throw new IllegalArgumentException("wallet event field is invalid: " + name);
        }
        return json.get(name).getAsString();
    }

    private long longValue(JsonObject json, String name) {
        String value = text(json, name);
        if (!value.matches("0|-?[1-9][0-9]*")) throw new IllegalArgumentException("wallet event integer is not canonical");
        return Long.parseLong(value);
    }

    private static final Set<String> FIELDS = Set.of("eventSchemaVersion", "eventType", "sourceId", "eventId",
            "aggregateId", "occurredAt", "traceId", "realmId", "playerUid", "currencyId", "transactionId",
            "direction", "amountMinor", "reasonCode", "sourceRef", "requestHash", "balanceAfter",
            "accountVersion", "eventHash");

    /** 使用 JsonReader 逐项读取，拒绝重复字段、嵌套值和尾随内容。 */
    private void validateObject(String text) {
        try {
            JsonReader reader = new JsonReader(new StringReader(text));
            reader.setLenient(false);
            reader.beginObject();
            Set<String> seen = new HashSet<>();
            while (reader.hasNext()) {
                String name = reader.nextName();
                if (!seen.add(name) || !FIELDS.contains(name)) throw new IllegalArgumentException("wallet event field is duplicated or unknown");
                if (!reader.peek().toString().equals("STRING") && !name.equals("eventSchemaVersion")) {
                    throw new IllegalArgumentException("wallet event field must be a string");
                }
                if (name.equals("eventSchemaVersion")) {
                    if (reader.peek() != com.google.gson.stream.JsonToken.NUMBER || !"1".equals(reader.nextString())) {
                        throw new IllegalArgumentException("wallet event schema must be integer 1");
                    }
                } else reader.nextString();
            }
            reader.endObject();
            if (reader.peek() != com.google.gson.stream.JsonToken.END_DOCUMENT) throw new IllegalArgumentException("wallet event has trailing content");
        } catch (IOException | NumberFormatException failure) {
            throw new IllegalArgumentException("wallet event JSON is invalid", failure);
        }
    }
}
