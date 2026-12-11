package group.zn.zero.ownership.rpc;

import group.zn.zero.ownership.OwnershipLease;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.ProcessIncarnation;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.Objects;

/**
 * 精确状态调用的原fence与不透明业务载荷；外层RPC必须对完整编码结果签名。
 * 不执行业务、不推导身份、不刷新租约；接收者仍必须核对资源/实例并在存储端验证fence。
 * 线程安全、无IO资源；不同于旧OwnerRpcCodec的直接状态写入协议。
 * @author zn
 */
public final class FencedRpcPayload {
    /** 业务载荷互通上限；头部单独计费，不减少业务JSON原有预算。 */
    public static final int PAYLOAD_BYTES = 131072;
    /** 包括固定有界身份头部的总上限，在解析/分配前检查。 */
    public static final int MAX_BYTES = PAYLOAD_BYTES + 2048;
    private static final int FORMAT = 0x5A465031;
    private final OwnershipLease lease;
    private final byte[] payload;

    /** 复制调用方载荷，不接受空或越界；租约保持不可变原值。 */
    public FencedRpcPayload(final OwnershipLease lease, final byte[] payload) {
        this.lease = Objects.requireNonNull(lease, "lease");
        if (payload == null || payload.length == 0 || payload.length > PAYLOAD_BYTES) throw invalid(null);
        this.payload = payload.clone();
    }

    /** @return 原不可变租约，不代表当前仍有效。 */
    public OwnershipLease lease() { return lease; }
    /** @return 私有可变载荷副本，顺序保持；不解释或记录业务内容。 */
    public byte[] payload() { return payload.clone(); }

    /** @return 可交给外层签名的完整私有字节数组；非法UTF-8身份或越界明确拒绝。 */
    public byte[] encode() {
        try {
            var bytes = new ByteArrayOutputStream();
            var output = new DataOutputStream(bytes);
            output.writeInt(FORMAT);
            text(output, lease.resource().resourceType(), 128);
            text(output, lease.resource().resourceId(), 512);
            output.writeLong(lease.resource().generation());
            text(output, lease.owner().processId(), 256);
            text(output, lease.owner().incarnationId(), 256);
            output.writeLong(lease.epoch());
            output.writeLong(lease.expiresAt().getEpochSecond());
            output.writeInt(lease.expiresAt().getNano());
            output.writeInt(payload.length); output.write(payload);
            return bytes.toByteArray();
        } catch (IOException failure) { throw invalid(failure); }
    }

    /** 解码完整已验签载荷；拒绝截断、未知版本、非法UTF-8/纳秒、尾随和越界，不刷新任何字段。 */
    public static FencedRpcPayload decode(final byte[] bytes) {
        if (bytes == null || bytes.length > MAX_BYTES) throw invalid(null);
        try {
            var input = new DataInputStream(new ByteArrayInputStream(bytes));
            if (input.readInt() != FORMAT) throw invalid(null);
            var resource = new OwnershipResource(text(input, 128), text(input, 512), input.readLong());
            var owner = new ProcessIncarnation(text(input, 256), text(input, 256));
            long epoch = input.readLong(), seconds = input.readLong();
            int nanos = input.readInt();
            if (nanos < 0 || nanos > 999_999_999) throw invalid(null);
            var lease = new OwnershipLease(resource, owner, epoch, Instant.ofEpochSecond(seconds, nanos));
            int length = input.readInt();
            if (length < 1 || length > PAYLOAD_BYTES || length != input.available()) throw invalid(null);
            return new FencedRpcPayload(lease, input.readNBytes(length));
        } catch (IOException | java.time.DateTimeException failure) { throw invalid(failure); }
    }

    private static String text(final DataInputStream input, final int maximum) throws IOException {
        int length = input.readInt();
        if (length < 1 || length > maximum || length > input.available()) throw invalid(null);
        return StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(input.readNBytes(length))).toString();
    }

    private static void text(final DataOutputStream output, final String value, final int maximum) throws IOException {
        if (value.length() > maximum) throw invalid(null);
        var bytes = StandardCharsets.UTF_8.newEncoder().encode(java.nio.CharBuffer.wrap(value));
        if (bytes.remaining() < 1 || bytes.remaining() > maximum) throw invalid(null);
        output.writeInt(bytes.remaining());
        while (bytes.hasRemaining()) output.writeByte(bytes.get());
    }

    private static IllegalArgumentException invalid(final Throwable failure) {
        return new IllegalArgumentException("invalid fenced RPC payload", failure);
    }
}
