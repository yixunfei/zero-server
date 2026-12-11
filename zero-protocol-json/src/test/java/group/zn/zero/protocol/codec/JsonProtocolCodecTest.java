package group.zn.zero.protocol.codec;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.protocol.ProtocolDefinition;
import group.zn.zero.protocol.ProtocolDirection;
import java.nio.charset.StandardCharsets;
import org.junit.jupiter.api.Test;

/** JSON payload codec 测试。 @author zn */
class JsonProtocolCodecTest {

    /** DTO JSON 应可往返，非法文档和目标类型必须绑定协议错误。 */
    @Test
    void jsonShouldRoundTripAndRejectMalformedPayload() {
        ProtocolDefinition definition = new ProtocolDefinition(1001, "json.message",
                ProtocolDirection.CLIENT_TO_SERVER, 1, "json-gson", java.util.Set.of());
        JsonProtocolCodec<Message> codec = new JsonProtocolCodec<>(Message.class);
        byte[] encoded = codec.encode(definition, new Message(7, "hello"));
        Message decoded = codec.decode(definition, encoded, Message.class);
        assertEquals(new Message(7, "hello"), decoded);
        assertThrows(ZeroException.class, () -> codec.decode(definition,
                "{bad}".getBytes(StandardCharsets.UTF_8), Message.class));
    }

    /** 非法字节、宽松语法和第二个值须绑定解码错误，合法替换字符可正常读取。 */
    @Test
    void rejectsInvalidUtf8AndNonJsonSyntax() {
        var definition = new ProtocolDefinition(1001, "json.message", ProtocolDirection.CLIENT_TO_SERVER,
                1, "json-gson", java.util.Set.of());
        var codec = new JsonProtocolCodec<>(String.class);
        for (byte[] invalid : java.util.List.of(new byte[] {'"', (byte) 0xff, '"'},
                "'value'".getBytes(StandardCharsets.UTF_8), "\"valid\" 0".getBytes(StandardCharsets.UTF_8))) {
            var failure = assertThrows(ZeroException.class, () -> codec.decode(definition, invalid, String.class));
            assertEquals(group.zn.zero.protocol.error.ProtocolErrorCode.DECODE_FAILED, failure.errorCode());
        }
        assertEquals("�", codec.decode(definition, "\"�\"".getBytes(StandardCharsets.UTF_8), String.class));
        var failure = assertThrows(ZeroException.class, () -> codec.encode(definition, "\uD800"));
        assertEquals(group.zn.zero.protocol.error.ProtocolErrorCode.ENCODE_FAILED, failure.errorCode());
        assertEquals("🎮", codec.decode(definition, codec.encode(definition, "🎮"), String.class));
    }

    /** Gson 可绑定的最小 DTO。 */
    private record Message(int id, String text) {
    }
}
