package group.zn.zero.ownership.rpc;

import group.zn.zero.ownership.OwnershipLease;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.ProcessIncarnation;
import java.nio.ByteBuffer;
import java.time.Instant;
import java.util.Arrays;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

/** 不透明业务载荷不能替换、续期或绕过原fence；无外部服务。 @author zn */
class FencedRpcPayloadTest {
    private static OwnershipLease lease() {
        return new OwnershipLease(new OwnershipResource("service-state", "domain.共享", 3),
                new ProcessIncarnation("process.authority", "1234567890abcdef1234567890abcdef"), 17,
                Instant.parse("2026-11-07T00:00:00.123456789Z"));
    }

    @Test void completeOriginalFenceAndPrivateMaximumPayloadRoundTrip() {
        byte[] body = new byte[FencedRpcPayload.PAYLOAD_BYTES]; Arrays.fill(body, (byte) 0x7f);
        var original = new FencedRpcPayload(lease(), body);
        body[0] = 0;
        var decoded = FencedRpcPayload.decode(original.encode());
        assertEquals(lease(), decoded.lease());
        assertArrayEquals(original.payload(), decoded.payload());
        byte[] observed = decoded.payload(); observed[0] = 1;
        assertEquals(0x7f, decoded.payload()[0]);
    }

    @Test void truncationUnknownFormatTailAndPayloadBoundariesAreRejected() {
        byte[] valid = new FencedRpcPayload(lease(), new byte[]{1, 2}).encode();
        for (int length = 0; length < valid.length; length++) {
            final int cut = length;
            assertThrows(IllegalArgumentException.class, () -> FencedRpcPayload.decode(Arrays.copyOf(valid, cut)));
        }
        assertThrows(IllegalArgumentException.class, () -> FencedRpcPayload.decode(Arrays.copyOf(valid, valid.length + 1)));
        byte[] wrong = valid.clone(); wrong[0] = 0;
        assertThrows(IllegalArgumentException.class, () -> FencedRpcPayload.decode(wrong));
        assertThrows(IllegalArgumentException.class, () -> FencedRpcPayload.decode(null));
        assertThrows(IllegalArgumentException.class, () -> FencedRpcPayload.decode(new byte[FencedRpcPayload.MAX_BYTES + 1]));
        for (int length : new int[]{0, FencedRpcPayload.PAYLOAD_BYTES + 1}) {
            assertThrows(IllegalArgumentException.class, () -> new FencedRpcPayload(lease(), new byte[length]));
        }
        assertThrows(IllegalArgumentException.class, () -> new FencedRpcPayload(lease(), null));
    }

    @Test void identityBoundsMalformedUtf8AndInvalidTimeAreRejectedWithoutNormalization() {
        byte[] valid = new FencedRpcPayload(lease(), new byte[]{42}).encode();
        for (int length : new int[]{-1, 0, 129, Integer.MAX_VALUE}) {
            byte[] wrong = valid.clone(); ByteBuffer.wrap(wrong).putInt(4, length);
            assertThrows(IllegalArgumentException.class, () -> FencedRpcPayload.decode(wrong));
        }
        byte[] utf8 = valid.clone(); utf8[8] = (byte) 0xff;
        assertThrows(IllegalArgumentException.class, () -> FencedRpcPayload.decode(utf8));
        for (int nanos : new int[]{-1, 1_000_000_000}) {
            byte[] wrong = valid.clone(); ByteBuffer.wrap(wrong).putInt(valid.length - 9, nanos);
            assertThrows(IllegalArgumentException.class, () -> FencedRpcPayload.decode(wrong));
        }
        for (String id : new String[]{"x".repeat(257), "中".repeat(100), "broken\uD800"}) {
            var original = lease();
            var wrong = new OwnershipLease(original.resource(), new ProcessIncarnation(id, "boot"), 1, original.expiresAt());
            assertThrows(IllegalArgumentException.class, () -> new FencedRpcPayload(wrong, new byte[]{1}).encode());
        }
    }
}
