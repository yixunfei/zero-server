package group.zn.zero.ownership.rpc;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.ownership.CommitResult;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.OwnershipLease;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.ProcessIncarnation;
import group.zn.zero.ownership.StateVersion;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.time.Instant;

/** 有界 UTF-8 ownership RPC 信封；不更改外层 Kafka RPC 格式。 @author zn */
public final class OwnerRpcCodec {
    /** 信封总字节硬上限，先检查后解析。 */
    public static final int MAX_BYTES = 8192;
    /** 此独立消息契约的版本。 */
    private static final int VERSION = 1;

    private OwnerRpcCodec() { }

    /** 编码命令；线程安全、无 IO；返回私有可变有序非空数组，非法输入明确失败。 */
    public static byte[] encode(final OwnerRpcEnvelope envelope) {
        try {
            var bytes = new ByteArrayOutputStream();
            var output = new DataOutputStream(bytes);
            output.writeInt(VERSION);
            var command = envelope.command();
            var lease = envelope.lease();
            text(output, command.resource().resourceType());
            text(output, command.resource().resourceId());
            output.writeLong(command.resource().generation());
            text(output, lease.owner().processId());
            text(output, lease.owner().incarnationId());
            output.writeLong(lease.epoch());
            output.writeLong(lease.expiresAt().getEpochSecond());
            output.writeInt(lease.expiresAt().getNano());
            text(output, command.requestId());
            output.writeLong(command.expectedVersion().value());
            text(output, command.value());
            return bytes.toByteArray();
        } catch (IOException failure) { throw invalid(failure); }
    }

    /** 解码并拒绝超长、尾随、错误版本和非法 UTF-8；无业务变更，线程安全。 */
    public static OwnerRpcEnvelope decode(final byte[] bytes) {
        try {
            var input = input(bytes);
            var resource = new OwnershipResource(text(input, 128), text(input, 512), input.readLong());
            var owner = new ProcessIncarnation(text(input, 256), text(input, 256));
            long epoch = input.readLong();
            long seconds = input.readLong();
            int nanos = input.readInt();
            if (nanos < 0 || nanos > 999_999_999) throw invalid(null);
            var lease = new OwnershipLease(resource, owner, epoch, Instant.ofEpochSecond(seconds, nanos));
            var command = new OwnedStateCommand(resource, text(input, 512), new StateVersion(input.readLong()),
                    text(input, OwnedStateCommand.MAX_VALUE_BYTES));
            end(input);
            return new OwnerRpcEnvelope(lease, command);
        } catch (IOException | IllegalArgumentException | java.time.DateTimeException failure) {
            throw invalid(failure);
        }
    }

    /** 编码已提交或重放结果；无 IO；返回私有有序非空数组，线程安全。 */
    public static byte[] encodeResult(final CommitResult<String> result) {
        try {
            if (result.committed() == result.replayed() || result.newVersion().value() < 1
                    || OwnedStateCommand.bytes(result.payload()) > OwnedStateCommand.MAX_VALUE_BYTES) throw invalid(null);
            var bytes = new ByteArrayOutputStream();
            var output = new DataOutputStream(bytes);
            output.writeInt(VERSION);
            output.writeBoolean(result.replayed());
            output.writeLong(result.newVersion().value());
            text(output, result.payload());
            return bytes.toByteArray();
        } catch (IOException | IllegalArgumentException failure) { throw invalid(failure); }
    }

    /** 解码提交结果；非法格式明确失败，不把错误回执解释为提交成功。 */
    public static CommitResult<String> decodeResult(final byte[] bytes) {
        try {
            var input = input(bytes);
            int replay = input.readUnsignedByte();
            if (replay > 1) throw invalid(null);
            var version = new StateVersion(input.readLong());
            if (version.value() < 1) throw invalid(null);
            String value = text(input, OwnedStateCommand.MAX_VALUE_BYTES);
            end(input);
            return new CommitResult<>(replay == 0, replay == 1, version, value);
        } catch (IOException | IllegalArgumentException failure) { throw invalid(failure); }
    }

    private static DataInputStream input(final byte[] bytes) throws IOException {
        if (bytes == null || bytes.length > MAX_BYTES) throw invalid(null);
        var input = new DataInputStream(new ByteArrayInputStream(bytes));
        if (input.readInt() != VERSION) throw invalid(null);
        return input;
    }

    private static String text(final DataInputStream input, final int maximum) throws IOException {
        int size = input.readInt();
        if (size < 0 || size > maximum || size > input.available()) throw invalid(null);
        return StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(input.readNBytes(size))).toString();
    }

    private static void text(final DataOutputStream output, final String text) throws IOException {
        byte[] encoded = text.getBytes(StandardCharsets.UTF_8);
        output.writeInt(encoded.length);
        output.write(encoded);
    }

    private static void end(final DataInputStream input) throws IOException {
        if (input.available() != 0) throw invalid(null);
    }

    private static ZeroException invalid(final Throwable cause) {
        return ZeroException.of(OwnershipErrorCode.INVALID_REQUEST, "invalid ownership envelope", cause);
    }
}
