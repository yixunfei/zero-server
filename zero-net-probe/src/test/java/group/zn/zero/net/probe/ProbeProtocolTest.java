package group.zn.zero.net.probe;

import group.zn.zero.protocol.ProtocolFrame;
import java.nio.charset.StandardCharsets;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertThrows;

/** 严格协议边界与客户端验证；不依赖传输。 @author zn */
class ProbeProtocolTest {
    /** 合法空字符串、多字节预算、ping 和 echo 逐字段匹配。 */
    @Test void roundTrip() throws Exception {
        for (String text : new String[] {"", "中文😀", "a".repeat(4096)}) {
            var request = ProbeProtocol.request(ProbeProtocol.ECHO, "req-1", text);
            assertEquals(text, ProbeProtocol.verify(request, ProbeProtocol.respond(request)).text());
        }
        var ping = ProbeProtocol.request(ProbeProtocol.PING, "1", null);
        assertEquals("pong", ProbeProtocol.verify(ping, ProbeProtocol.respond(ping)).pong());
        assertThrows(IllegalArgumentException.class, () -> ProbeProtocol.request(ProbeProtocol.ECHO, "a", "中".repeat(1366)));
        assertThrows(IllegalArgumentException.class, () -> ProbeProtocol.request(ProbeProtocol.ECHO, "a", "\uD800"));
        assertThrows(IllegalArgumentException.class, () -> ProbeProtocol.request(ProbeProtocol.PING, "-a", null));
    }

    /** 拒绝 Gson 宽松输入、重复键、未知字段、非法类型及无效 Unicode。 */
    @Test void rejectsMalformedPayloads() {
        for (String json : new String[] {"{}", "null", "[]", "{requestId:'a'}", "{\"requestId\":1}",
                "{\"requestId\":\"a\",\"requestId\":\"b\"}", "{\"requestId\":\"a\",\"other\":\"b\"}",
                "{\"requestId\":\"a\"} {}", "{\"requestId\":\"a\",}", "{\"requestId\":\"a\"/*x*/}",
                "{\"requestId\":\"a\",\"text\":\"\\ud800\"}", "{\"requestId\":\"a\",\"text\":null}",
                "{\"requestId\":\"a\",\"text\":\"" + "a".repeat(4097) + "\"}"}) {
            assertError(ProbeErrorCode.INVALID_PAYLOAD, frame(json.contains("text") ? ProbeProtocol.ECHO : ProbeProtocol.PING,
                    1, 0, json.getBytes(StandardCharsets.UTF_8)));
        }
        assertError(ProbeErrorCode.INVALID_PAYLOAD, frame(ProbeProtocol.PING, 1, 0, new byte[] {(byte) 0xFF}));
    }

    /** 未知头部提供稳定错误；客户端不接受伪造关联响应。 */
    @Test void rejectsHeadersAndMismatchedResponse() {
        assertError(ProbeErrorCode.UNKNOWN_PROTOCOL, frame(42, 1, 0, new byte[0]));
        assertError(ProbeErrorCode.UNSUPPORTED_HEADER, frame(ProbeProtocol.PING, 2, 0, new byte[0]));
        assertError(ProbeErrorCode.UNSUPPORTED_HEADER, frame(ProbeProtocol.PING, 1, 1, new byte[0]));
        var first = ProbeProtocol.request(ProbeProtocol.PING, "first", null);
        var second = ProbeProtocol.request(ProbeProtocol.PING, "second", null);
        assertThrows(java.io.IOException.class, () -> ProbeProtocol.verify(first, ProbeProtocol.respond(second)));
    }

    private static ProtocolFrame frame(final int id, final int version, final int flags, final byte[] payload) {
        return new ProtocolFrame(id, version, flags, new byte[0], payload);
    }

    private static void assertError(final ProbeErrorCode expected, final ProtocolFrame request) {
        assertEquals("{\"errorCode\":\"" + expected.code() + "\"}",
                new String(ProbeProtocol.respond(request).payload(), StandardCharsets.UTF_8));
    }
}
