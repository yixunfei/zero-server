package group.zn.zero.rpc.kafka;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import java.time.Instant;
import java.util.HexFormat;
import java.util.Arrays;
import java.nio.ByteBuffer;
import group.zn.zero.core.error.ZeroException;
import org.junit.jupiter.api.Test;

/** 冻结未选追踪的旧线格式，随后验证有界父上下文的显式新版本。 @author zn */
class KafkaTraceWireTest {
    /** 由修改前实际v1源码取得，见M19/rpc-wire/legacy-golden-01.log。 */
    private static final String LEGACY_GOLDEN =
            "5a524b3101010000000b636f7272656c6174696f6e000000057265706c79000000077365"
            + "7276696365000000066d6574686f640000000c6c65676163792d74726163650000000000"
            + "12d45000000010524551554553545f524553504f4e534500000005746f70696300000005"
            + "67726f757000000009706172746974696f6e0000000003010203";
    /** 固定无秘密样本，先由原codec取得golden；不使用历史编译产物代替源码。 */
    @Test void legacyWireGolden() {
        var codec = new KafkaRpcEnvelopeCodec();
        var request = new RpcRequest("correlation", "reply", "service", "method", "legacy-trace",
                Instant.ofEpochSecond(1234), RpcMode.REQUEST_RESPONSE, "topic", "group", "partition", null, new byte[] {1, 2, 3});
        byte[] encoded = codec.encodeRequest(request);
        assertEquals(1, encoded[4]);
        assertArrayEquals(new byte[] {1, 2, 3}, codec.decode(encoded).request().payload());
        assertEquals(LEGACY_GOLDEN, HexFormat.of().formatHex(encoded));
        assertEquals("", codec.decode(HexFormat.of().parseHex(LEGACY_GOLDEN)).request().traceParent());
    }

    /** 仅显式父上下文升级请求版本，采样位和原字段原样往返。 */
    @Test void selectedParentUsesVersionTwoAndCanBeRemoved() {
        var codec = new KafkaRpcEnvelopeCodec();
        var legacy = codec.decode(HexFormat.of().parseHex(LEGACY_GOLDEN)).request();
        for (String flag : java.util.List.of("00", "01")) {
            String parent = "00-" + "1".repeat(32) + "-" + "2".repeat(16) + "-" + flag;
            var request = legacy.withTraceParent(parent);
            byte[] bytes = codec.encodeRequest(request);
            assertEquals(2, bytes[4]);
            var restored = codec.decode(bytes).request();
            assertEquals(parent, restored.traceParent());
            assertEquals(request.traceId(), restored.traceId());
            assertEquals(request.timeoutAt(), restored.timeoutAt());
            assertArrayEquals(request.payload(), restored.payload());
            assertEquals(LEGACY_GOLDEN, HexFormat.of().formatHex(codec.encodeRequest(restored.withTraceParent(null))));
        }
    }

    /** 新字段独立预算在分配前拒绝，原尾部/版本/截断严格性保持。 */
    @Test void invalidTraceWireCannotRelaxEnvelopeBoundaries() {
        var codec = new KafkaRpcEnvelopeCodec();
        var legacy = codec.decode(HexFormat.of().parseHex(LEGACY_GOLDEN)).request();
        byte[] bytes = codec.encodeRequest(legacy.withTraceParent("00-" + "1".repeat(32) + "-" + "2".repeat(16) + "-01"));
        byte[] oversized = bytes.clone();
        ByteBuffer.wrap(oversized).putInt(oversized.length - 59, Integer.MAX_VALUE);
        var failure = assertThrows(ZeroException.class, () -> codec.decode(oversized));
        assertEquals("trace parent is too large", failure.getCause().getMessage());
        assertThrows(ZeroException.class, () -> codec.decode(Arrays.copyOf(bytes, bytes.length - 1)));
        assertThrows(ZeroException.class, () -> codec.decode(Arrays.copyOf(bytes, bytes.length + 1)));
        byte[] unsupported = bytes.clone(); unsupported[4] = 3;
        assertThrows(ZeroException.class, () -> codec.decode(unsupported));
        byte[] downgrade = bytes.clone(); downgrade[4] = 1;
        assertThrows(ZeroException.class, () -> codec.decode(downgrade));
        byte[] empty = Arrays.copyOf(bytes, bytes.length - 55);
        ByteBuffer.wrap(empty).putInt(empty.length - 4, 0);
        assertThrows(ZeroException.class, () -> codec.decode(empty));
        assertThrows(IllegalArgumentException.class, () -> legacy.withTraceParent("x".repeat(54)));
        assertThrows(IllegalArgumentException.class, () -> legacy.withTraceParent("汉".repeat(55)));
    }
}
