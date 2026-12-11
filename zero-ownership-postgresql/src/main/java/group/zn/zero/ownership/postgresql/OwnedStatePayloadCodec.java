package group.zn.zero.ownership.postgresql;

import group.zn.zero.ownership.OwnedStateService;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.OwnershipException;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Objects;

/**
 * 通用服务状态/原响应的版本化持久格式；不修改旧String payload或已有表结构。
 * 线程安全、无IO资源；格式/预算错误明确失败，不降级为空状态。
 * @author zn
 */
public final class OwnedStatePayloadCodec implements OwnershipPayloadCodec<OwnedStateService.CommittedState> {
    /** ZOS1，格式版本1。 */
    private static final int MAGIC = 0x5A4F5331;
    /** magic、三个长度及固定摘要的开销。 */
    private static final int OVERHEAD = 80;
    /** 与运行服务同一份预检预算。 */
    private final OwnedStateService.Limits limits;

    /** 只保存不可变预算；不创建schema、连接或线程。 */
    public OwnedStatePayloadCodec(final OwnedStateService.Limits limits) { this.limits = Objects.requireNonNull(limits); }

    /** 返回独立数组；先校验各字段预算与Unicode，不改变业务对象。 */
    @Override public byte[] encode(final OwnedStateService.CommittedState value) {
        limits.validate(value);
        byte[] state = value.state().getBytes(StandardCharsets.UTF_8);
        byte[] response = value.response().getBytes(StandardCharsets.UTF_8);
        try {
            var buffer = new ByteArrayOutputStream(OVERHEAD + state.length + response.length);
            try (var output = new DataOutputStream(buffer)) {
                output.writeInt(MAGIC);
                field(output, value.fingerprint().getBytes(StandardCharsets.US_ASCII));
                field(output, state); field(output, response);
            }
            return buffer.toByteArray();
        } catch (IOException impossible) { throw new IllegalStateException("in-memory state encoding failed", impossible); }
    }

    /** 严格拒绝截断、尾随字节、未知版本、畸形UTF-8和预算冲突；返回不可变字符串对象。 */
    @Override public OwnedStateService.CommittedState decode(final byte[] payload) {
        if (payload == null || payload.length > OVERHEAD + limits.stateBytes() + limits.responseBytes()) {
            throw corrupt(null);
        }
        try (var input = new DataInputStream(new ByteArrayInputStream(payload))) {
            if (input.readInt() != MAGIC) throw corrupt(null);
            String fingerprint = field(input, 64);
            String state = field(input, limits.stateBytes());
            String response = field(input, limits.responseBytes());
            if (input.read() != -1) throw corrupt(null);
            var decoded = new OwnedStateService.CommittedState(fingerprint, state, response);
            limits.validate(decoded);
            return decoded;
        } catch (IOException | IllegalArgumentException invalid) { throw corrupt(invalid); }
    }

    private static void field(final DataOutputStream output, final byte[] value) throws IOException {
        output.writeInt(value.length); output.write(value);
    }
    private static String field(final DataInputStream input, final int maximum) throws IOException {
        int length = input.readInt();
        if (length < 0 || length > maximum || length > input.available()) throw corrupt(null);
        byte[] bytes = input.readNBytes(length);
        return StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
    }
    private static OwnershipException corrupt(final Throwable cause) {
        return new OwnershipException(OwnershipErrorCode.CORRUPT_STATE, "invalid owned-service state format or budget", cause);
    }
}
