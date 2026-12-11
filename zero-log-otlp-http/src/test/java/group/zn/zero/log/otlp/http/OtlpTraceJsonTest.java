package group.zn.zero.log.otlp.http;

import com.google.gson.JsonParser;
import group.zn.zero.log.SpanData;
import group.zn.zero.log.TraceContext;
import group.zn.zero.log.TraceSpanKind;
import org.junit.jupiter.api.Test;

import java.time.Instant;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

class OtlpTraceJsonTest {
    private static final TraceContext CONTEXT = new TraceContext("1234567890abcdef1234567890abcdef",
            "fedcba9876543210", null);
    private static final Instant MAX_OTLP_TIME = Instant.ofEpochSecond(18_446_744_073L, 709_551_615);
    private final OtlpTraceJson codec = new OtlpTraceJson("edge-1");

    @Test
    void encodesTheFullUnsignedNanosecondRangeAsDecimalStrings() {
        var signedMax = Instant.ofEpochSecond(9_223_372_036L, 854_775_807);
        var body = codec.encode(List.of(span(Instant.EPOCH), span(signedMax),
                span(signedMax.plusNanos(1)), span(MAX_OTLP_TIME)));
        var spans = JsonParser.parseString(body).getAsJsonObject().getAsJsonArray("resourceSpans")
                .get(0).getAsJsonObject().getAsJsonArray("scopeSpans")
                .get(0).getAsJsonObject().getAsJsonArray("spans");
        var expected = List.of("0", "9223372036854775807", "9223372036854775808", "18446744073709551615");
        assertEquals(expected.size(), spans.size());
        for (int index = 0; index < expected.size(); index++) {
            var record = spans.get(index).getAsJsonObject();
            var start = record.getAsJsonPrimitive("startTimeUnixNano");
            var end = record.getAsJsonPrimitive("endTimeUnixNano");
            assertTrue(start.isString() && end.isString());
            assertEquals(expected.get(index), start.getAsString());
            assertEquals(expected.get(index), end.getAsString());
        }
    }

    @Test
    void rejectsOneNanosecondBelowAndAboveTheRange() {
        for (var time : List.of(Instant.EPOCH.minusNanos(1), MAX_OTLP_TIME.plusNanos(1), Instant.MAX)) {
            var failure = assertThrows(IllegalArgumentException.class, () -> codec.encode(span(time)));
            assertEquals("span time is outside OTLP range", failure.getMessage());
        }
    }

    private static SpanData span(final Instant time) {
        return new SpanData(CONTEXT, "service.rpc.test", TraceSpanKind.CLIENT, time, time, Map.of(), null);
    }
}
