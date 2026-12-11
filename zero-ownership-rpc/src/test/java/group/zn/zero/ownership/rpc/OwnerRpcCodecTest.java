package group.zn.zero.ownership.rpc;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import group.zn.zero.core.error.ZeroException;
import java.nio.ByteBuffer;
import java.util.Arrays;
import org.junit.jupiter.api.Test;

/** 严格信封与预算拒绝，防止格式错误进入业务。 @author zn */
class OwnerRpcCodecTest {
    /** 身份、纳秒精度、版本和非 ASCII 值均完整往返。 */
    @Test void roundTripsIdentityAndState() {
        var f = new OwnerRpcFixture();
        var envelope = new OwnerRpcEnvelope(f.lease, f.command("request", 7, "状态😀"));
        assertEquals(envelope, OwnerRpcCodec.decode(OwnerRpcCodec.encode(envelope)));
    }

    /** 总量、尾随、版本、截断和声明长度均不能绕过预算。 */
    @Test void rejectsMalformedFrames() {
        var f = new OwnerRpcFixture();
        byte[] bytes = OwnerRpcCodec.encode(new OwnerRpcEnvelope(f.lease, f.command("id", 0, "v")));
        assertThrows(ZeroException.class, () -> OwnerRpcCodec.decode(Arrays.copyOf(bytes, bytes.length + 1)));
        assertThrows(ZeroException.class, () -> OwnerRpcCodec.decode(Arrays.copyOf(bytes, bytes.length - 1)));
        assertThrows(ZeroException.class, () -> OwnerRpcCodec.decode(new byte[OwnerRpcCodec.MAX_BYTES + 1]));
        byte[] version = bytes.clone(); ByteBuffer.wrap(version).putInt(2);
        assertThrows(ZeroException.class, () -> OwnerRpcCodec.decode(version));
        byte[] length = bytes.clone(); ByteBuffer.wrap(length).putInt(4, Integer.MAX_VALUE);
        assertThrows(ZeroException.class, () -> OwnerRpcCodec.decode(length));
        byte[] utf8 = bytes.clone(); utf8[8] = (byte) 0xff;
        assertThrows(ZeroException.class, () -> OwnerRpcCodec.decode(utf8));
    }

    /** 输入在发送前拒绝超预算文本和空 requestId。 */
    @Test void rejectsOversizedStateAndBlankRequestId() {
        var f = new OwnerRpcFixture();
        assertThrows(IllegalArgumentException.class, () -> f.command("id", 0, "中".repeat(2000)));
        assertThrows(IllegalArgumentException.class, () -> f.command(" ", 0, "value"));
        assertThrows(IllegalArgumentException.class, () -> f.command("id", 0, "\uD800"));
        assertThrows(IllegalArgumentException.class, () -> f.command("\uD800", 0, "value"));
        assertThrows(ZeroException.class, () -> OwnerRpcCodec.encodeResult(
                new group.zn.zero.ownership.CommitResult<>(true, false,
                    new group.zn.zero.ownership.StateVersion(1), "中".repeat(2000))));
    }
}
