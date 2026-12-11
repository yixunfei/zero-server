package group.zn.zero.protocol.codec;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import group.zn.zero.protocol.ProtocolDefinition;
import group.zn.zero.protocol.ProtocolDirection;
import java.nio.charset.StandardCharsets;
import org.junit.jupiter.api.Test;

/** protobuf 标准方法反射适配测试。 @author zn */
class ProtobufProtocolCodecTest {

    /** toByteArray/parseFrom 标准形状应可往返，不需要 protobuf runtime 依赖。 */
    @Test
    void reflectiveAdapterShouldRoundTrip() {
        ProtocolDefinition definition = new ProtocolDefinition(1002, "proto.message",
                ProtocolDirection.CLIENT_TO_SERVER, 1, "protobuf", java.util.Set.of());
        ProtobufProtocolCodec<GeneratedLike> codec = ProtobufProtocolCodec.reflective(GeneratedLike.class);
        GeneratedLike source = new GeneratedLike("hello");
        byte[] payload = codec.encode(definition, source);
        assertArrayEquals("hello".getBytes(StandardCharsets.UTF_8), payload);
        assertEquals(source, codec.decode(definition, payload, GeneratedLike.class));
    }

    /** 模拟 protoc Java message 的标准静态 parseFrom 形状。 */
    public record GeneratedLike(String value) {
        /** @return 模拟 protobuf wire bytes。 */
        public byte[] toByteArray() {
            return value.getBytes(StandardCharsets.UTF_8);
        }

        /** @param bytes 模拟 wire bytes。 @return message。 */
        public static GeneratedLike parseFrom(final byte[] bytes) {
            return new GeneratedLike(new String(bytes, StandardCharsets.UTF_8));
        }
    }
}
