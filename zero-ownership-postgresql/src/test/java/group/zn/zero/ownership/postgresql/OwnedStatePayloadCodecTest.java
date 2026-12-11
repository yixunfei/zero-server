package group.zn.zero.ownership.postgresql;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import group.zn.zero.ownership.OwnedStateService;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.OwnershipException;
import java.nio.ByteBuffer;
import java.util.Arrays;
import org.junit.jupiter.api.Test;

/** 新格式只供明确选择的服务状态；不改变既有owner String payload。 @author zn */
class OwnedStatePayloadCodecTest {
    /** UTF-8预算按字节，状态和原响应独立保留，调用数组不被共享。 */
    @Test void immutableRoundTripAndFieldBudgets() {
        var codec = new OwnedStatePayloadCodec(new OwnedStateService.Limits(4, 4, 3));
        var state = new OwnedStateService.CommittedState("a".repeat(64), "😀", "界");
        byte[] bytes = codec.encode(state);
        assertEquals(state, codec.decode(bytes)); assertEquals(87, bytes.length);
        assertThrows(IllegalArgumentException.class, () -> codec.encode(
                new OwnedStateService.CommittedState("a".repeat(64), "😀x", "界")));
        assertThrows(IllegalArgumentException.class, () -> codec.encode(
                new OwnedStateService.CommittedState("a".repeat(64), "", "\uDC00")));
    }

    /** 长度/版本/Unicode/摘要/尾随内容损坏都明确拒绝，不创建空业务状态。 */
    @Test void corruptionNeverBecomesEmptyState() {
        var codec = new OwnedStatePayloadCodec(new OwnedStateService.Limits(32, 32, 32));
        byte[] original = codec.encode(new OwnedStateService.CommittedState("a".repeat(64), "aa", "reply"));
        byte[] version = original.clone(); version[0] = 0;
        byte[] size = original.clone(); ByteBuffer.wrap(size).putInt(72, Integer.MAX_VALUE);
        byte[] negative = original.clone(); ByteBuffer.wrap(negative).putInt(72, -1);
        byte[] unicode = original.clone(); unicode[76] = (byte) 0xC0; unicode[77] = (byte) 0xAF;
        byte[] fingerprint = original.clone(); fingerprint[8] = 'x';
        for (byte[] invalid : new byte[][]{null, new byte[0], version, size, negative, unicode, fingerprint,
                Arrays.copyOf(original, original.length - 1), Arrays.copyOf(original, original.length + 1)}) {
            assertEquals(OwnershipErrorCode.CORRUPT_STATE,
                    assertThrows(OwnershipException.class, () -> codec.decode(invalid)).errorCode());
        }
        var smaller = new OwnedStatePayloadCodec(new OwnedStateService.Limits(1, 1, 1));
        assertEquals(OwnershipErrorCode.CORRUPT_STATE,
                assertThrows(OwnershipException.class, () -> smaller.decode(original)).errorCode());
    }
}
