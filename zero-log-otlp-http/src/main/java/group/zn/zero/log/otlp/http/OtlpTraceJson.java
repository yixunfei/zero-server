package group.zn.zero.log.otlp.http;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParseException;
import com.google.gson.JsonParser;
import com.google.gson.Strictness;
import com.google.gson.stream.JsonReader;
import com.google.gson.stream.JsonToken;
import group.zn.zero.log.SpanData;

import java.io.IOException;
import java.io.StringReader;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.List;

/** 固定 OTLP JSON 字段及安全的响应分类。 */
final class OtlpTraceJson {
    private static final long NANOS_PER_SECOND = 1_000_000_000L;
    private static final long MAX_OTLP_SECOND = Long.divideUnsigned(-1L, NANOS_PER_SECOND);
    private static final long MAX_OTLP_NANOS = Long.remainderUnsigned(-1L, NANOS_PER_SECOND);

    private final JsonObject resource;

    OtlpTraceJson(final String serviceId) {
        var value = new JsonObject();
        value.addProperty("stringValue", serviceId);
        var name = new JsonObject();
        name.addProperty("key", "service.name");
        name.add("value", value);
        resource = new JsonObject();
        resource.add("attributes", singleton(name));
    }

    String encode(final SpanData span) {
        return encodeDocument(singleton(encodeSpan(span)));
    }

    String encode(final List<SpanData> spans) {
        var encoded = new JsonArray(spans.size());
        for (var span : spans) {
            encoded.add(encodeSpan(span));
        }
        return encodeDocument(encoded);
    }

    private static JsonObject encodeSpan(final SpanData span) {
        var encoded = new JsonObject();
        var context = span.context();
        encoded.addProperty("traceId", context.traceId());
        encoded.addProperty("spanId", context.spanId());
        if (context.parentSpanId() != null) encoded.addProperty("parentSpanId", context.parentSpanId());
        encoded.addProperty("flags", context.sampled() ? 1 : 0);
        encoded.addProperty("name", span.name());
        encoded.addProperty("kind", switch (span.kind()) {
            case INTERNAL -> 1;
            case SERVER -> 2;
            case CLIENT -> 3;
            case PRODUCER -> 4;
            case CONSUMER -> 5;
        });
        encoded.addProperty("startTimeUnixNano", unixNanos(span.startedAt()));
        encoded.addProperty("endTimeUnixNano", unixNanos(span.endedAt()));
        if (span.error() != null) {
            var status = new JsonObject();
            status.addProperty("code", 2);
            status.addProperty("message", span.error().name());
            encoded.add("status", status);
        }
        return encoded;
    }

    private String encodeDocument(final JsonArray spans) {
        var scope = new JsonObject();
        scope.addProperty("name", "zero-server");
        var scopeSpans = new JsonObject();
        scopeSpans.add("scope", scope);
        scopeSpans.add("spans", spans);
        var resourceSpans = new JsonObject();
        resourceSpans.add("resource", resource);
        resourceSpans.add("scopeSpans", singleton(scopeSpans));
        var body = new JsonObject();
        body.add("resourceSpans", singleton(resourceSpans));
        return body.toString();
    }

    static void requireAccepted(final byte[] bytes) {
        long rejected = rejectedSpans(bytes);
        if (rejected > 0) {
            throw new IllegalStateException("OTLP HTTP collector rejected a span");
        }
    }

    private static long rejectedSpans(final byte[] bytes) {
        try {
            String json = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
            var reader = new JsonReader(new StringReader(json));
            reader.setStrictness(Strictness.STRICT);
            JsonObject root = JsonParser.parseReader(reader).getAsJsonObject();
            if (reader.peek() != JsonToken.END_DOCUMENT) throw new IllegalStateException();
            JsonElement partial = root.get("partialSuccess");
            if (partial == null || partial.isJsonNull()) return 0;
            JsonElement count = partial.getAsJsonObject().get("rejectedSpans");
            if (count == null || count.isJsonNull()) return 0;
            if (!count.isJsonPrimitive()) throw new IllegalStateException();
            long rejected = count.getAsBigDecimal().longValueExact();
            if (rejected < 0) throw new IllegalStateException();
            return rejected;
        } catch (IOException | JsonParseException | IllegalStateException | UnsupportedOperationException
                | NumberFormatException | ArithmeticException invalid) {
            throw new IllegalStateException("invalid OTLP HTTP response body");
        }
    }

    private static String unixNanos(final Instant time) {
        long seconds = time.getEpochSecond();
        int nanos = time.getNano();
        if (seconds < 0 || seconds > MAX_OTLP_SECOND || (seconds == MAX_OTLP_SECOND && nanos > MAX_OTLP_NANOS)) {
            throw new IllegalArgumentException("span time is outside OTLP range");
        }
        // 范围校验后的 long 位模式表示无符号纳秒，包括高位为 1 的区间。
        return Long.toUnsignedString(seconds * NANOS_PER_SECOND + nanos);
    }

    private static JsonArray singleton(final JsonObject value) {
        var array = new JsonArray();
        array.add(value);
        return array;
    }
}
