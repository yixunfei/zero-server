package group.zn.zero.rpc.kafka;

import group.zn.zero.core.error.ErrorCategory;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.security.SecurityMetadataSnapshot;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.Objects;

/**
 * Kafka RPC envelope 编解码器。
 *
 * @author zn
 */
public final class KafkaRpcEnvelopeCodec {

    /**
     * 当前线格式魔数。
     */
    private static final int MAGIC = 0x5A524B31;

    /**
     * 当前线格式版本。
     */
    private static final byte VERSION = 2;

    /** 无父上下文继续使用v1，与既有保留消息/旧节点的线格式一致。 */
    private static final byte LEGACY_VERSION = 1;

    /**
     * 最大字符串字节数。
     */
    private static final int MAX_STRING_BYTES = 1024 * 1024;

    /**
     * 最大 payload 字节数。
     */
    private static final int MAX_PAYLOAD_BYTES = 16 * 1024 * 1024;

    /** 单 envelope 接受上限；不代表 Kafka 原始拉取批次的内存上界。 */
    static final int MAX_ENVELOPE_BYTES = 32 * 1024 * 1024;

    /**
     * 编码请求 envelope。
     *
     * @param request RPC 请求；不可为空。
     * @return Kafka value 字节副本；可能为空；无序；线程安全。
     * @throws ZeroException 当编码失败时抛出。
     */
    public byte[] encodeRequest(final RpcRequest request) {
        RpcRequest current = Objects.requireNonNull(request, "request");
        try {
            ByteArrayOutputStream bytes = new BoundedEnvelopeOutput();
            DataOutputStream out = new DataOutputStream(bytes);
            byte version = current.traceParent().isEmpty() ? LEGACY_VERSION : VERSION;
            writeHeader(out, KafkaRpcEnvelopeKind.REQUEST, version);
            writeString(out, current.correlationId());
            writeString(out, current.replyTopic());
            writeString(out, current.serviceName());
            writeString(out, current.methodName());
            writeString(out, current.traceId());
            out.writeLong(current.timeoutAt().toEpochMilli());
            writeString(out, current.mode().name());
            writeString(out, current.topic());
            writeString(out, current.group());
            writeString(out, current.partitionKey());
            writeMetadata(out, current.securityMetadata());
            writeBytes(out, current.payload());
            if (version == VERSION) writeString(out, current.traceParent());
            out.flush();
            return bytes.toByteArray();
        } catch (IOException | RuntimeException ex) {
            throw ZeroException.of(RpcErrorCode.CODEC_FAILED, "kafka rpc request encode failed", ex);
        }
    }

    /**
     * 编码响应 envelope。
     *
     * @param response RPC 响应；不可为空。
     * @return Kafka value 字节副本；可能为空；无序；线程安全。
     * @throws ZeroException 当编码失败时抛出。
     */
    public byte[] encodeResponse(final RpcResponse response) {
        RpcResponse current = Objects.requireNonNull(response, "response");
        try {
            ByteArrayOutputStream bytes = new BoundedEnvelopeOutput();
            DataOutputStream out = new DataOutputStream(bytes);
            writeHeader(out, KafkaRpcEnvelopeKind.RESPONSE, LEGACY_VERSION);
            writeString(out, current.correlationId());
            writeString(out, current.traceId());
            writeString(out, current.errorCode().category().name());
            writeString(out, current.errorCode().code());
            writeString(out, current.errorMessage());
            writeBytes(out, current.payload());
            out.flush();
            return bytes.toByteArray();
        } catch (IOException | RuntimeException ex) {
            throw ZeroException.of(RpcErrorCode.CODEC_FAILED, "kafka rpc response encode failed", ex);
        }
    }

    /**
     * 解码 Kafka value 为 envelope。
     *
     * @param payload Kafka value 字节；不可为空。
     * @return Kafka RPC envelope；不可为空；线程安全。
     * @throws ZeroException 当解码失败时抛出。
     */
    public KafkaRpcEnvelope decode(final byte[] payload) {
        Objects.requireNonNull(payload, "payload");
        try {
            if (payload.length > MAX_ENVELOPE_BYTES) throw new IllegalArgumentException("kafka rpc envelope is too large");
            DataInputStream in = new DataInputStream(new ByteArrayInputStream(payload));
            byte version = readHeader(in);
            KafkaRpcEnvelopeKind kind = KafkaRpcEnvelopeKind.fromWireCode(in.readByte());
            KafkaRpcEnvelope envelope = kind == KafkaRpcEnvelopeKind.REQUEST
                    ? KafkaRpcEnvelope.request(readRequest(in, version)) : KafkaRpcEnvelope.response(readResponse(in));
            if (in.available() != 0) throw new IllegalArgumentException("trailing kafka rpc envelope bytes");
            return envelope;
        } catch (IOException | RuntimeException ex) {
            throw ZeroException.of(RpcErrorCode.CODEC_FAILED, "kafka rpc envelope decode failed", ex);
        }
    }

    private void writeHeader(final DataOutputStream out, final KafkaRpcEnvelopeKind kind, final byte version) throws IOException {
        out.writeInt(MAGIC);
        out.writeByte(version);
        out.writeByte(kind.wireCode());
    }

    private byte readHeader(final DataInputStream in) throws IOException {
        int magic = in.readInt();
        if (magic != MAGIC) {
            throw new IllegalArgumentException("invalid kafka rpc envelope magic");
        }
        byte version = in.readByte();
        if (version != VERSION && version != LEGACY_VERSION) {
            throw new IllegalArgumentException("unsupported kafka rpc envelope version: " + version);
        }
        return version;
    }

    private RpcRequest readRequest(final DataInputStream in, final byte version) throws IOException {
        String correlation = readString(in);
        String reply = readString(in);
        String service = readString(in);
        String method = readString(in);
        String trace = readString(in);
        Instant timeout = Instant.ofEpochMilli(in.readLong());
        RpcMode mode = RpcMode.valueOf(readString(in));
        String topic = readString(in);
        String group = readString(in);
        String partition = readString(in);
        SecurityMetadataSnapshot metadata = readMetadata(in);
        byte[] payload = readBytes(in);
        String parent = version == VERSION ? readTraceParent(in) : "";
        return new RpcRequest(correlation, reply, service, method, trace, timeout, mode,
                topic, group, partition, metadata, payload, parent);
    }

    /** 父上下文在分配前使用独立55字节预算，不采用普通字符串的1MiB上限。 */
    private String readTraceParent(final DataInputStream in) throws IOException {
        int length = readLength(in, RpcRequest.MAX_TRACE_PARENT_CHARACTERS, "trace parent is too large");
        if (length != RpcRequest.MAX_TRACE_PARENT_CHARACTERS) throw new IllegalArgumentException("trace parent length is invalid");
        byte[] bytes = new byte[length];
        in.readFully(bytes);
        return new String(bytes, StandardCharsets.UTF_8);
    }

    private RpcResponse readResponse(final DataInputStream in) throws IOException {
        String correlationId = readString(in);
        String traceId = readString(in);
        ErrorCategory category = ErrorCategory.valueOf(readString(in));
        String code = readString(in);
        String message = readString(in);
        return new RpcResponse(correlationId, traceId,
                new KafkaRpcWireErrorCode(category, code, message),
                message,
                readBytes(in));
    }

    private void writeMetadata(final DataOutputStream out, final SecurityMetadataSnapshot metadata) throws IOException {
        out.writeBoolean(metadata != null);
        if (metadata == null) return;
        writeString(out, metadata.subject());
        writeString(out, metadata.transport());
        writeString(out, metadata.peerAddress());
        writeString(out, metadata.trustedSourceAddress());
        writeString(out, metadata.traceId());
        writeString(out, metadata.correlationId());
        writeString(out, String.join("\u001f", metadata.permissions()));
        writeString(out, metadata.assertionReference());
        writeString(out, metadata.signature());
        out.writeLong(metadata.issuedAt().toEpochMilli());
        out.writeLong(metadata.expiresAt().toEpochMilli());
    }

    private SecurityMetadataSnapshot readMetadata(final DataInputStream in) throws IOException {
        if (!in.readBoolean()) return null;
        String subject = readString(in);
        String transport = readString(in);
        String peer = readString(in);
        String trusted = readString(in);
        String trace = readString(in);
        String correlation = readString(in);
        java.util.Set<String> permissions = java.util.Arrays.stream(readString(in).split("\u001f", -1))
                .filter(value -> !value.isBlank()).collect(java.util.stream.Collectors.toUnmodifiableSet());
        String assertion = readString(in);
        String signature = readString(in);
        return new SecurityMetadataSnapshot(subject, transport, peer, trusted, trace, correlation,
                permissions, assertion, Instant.ofEpochMilli(in.readLong()), Instant.ofEpochMilli(in.readLong()), signature);
    }
    private void writeString(final DataOutputStream out, final String value) throws IOException {
        byte[] bytes = Objects.requireNonNull(value, "value").getBytes(StandardCharsets.UTF_8);
        if (bytes.length > MAX_STRING_BYTES) {
            throw new IllegalArgumentException("kafka rpc string is too large");
        }
        out.writeInt(bytes.length);
        out.write(bytes);
    }


    private String readString(final DataInputStream in) throws IOException {
        int length = readLength(in, MAX_STRING_BYTES, "kafka rpc string is too large");
        byte[] bytes = new byte[length];
        in.readFully(bytes);
        return new String(bytes, StandardCharsets.UTF_8);
    }

    private byte[] readBytes(final DataInputStream in) throws IOException {
        int length = readLength(in, MAX_PAYLOAD_BYTES, "kafka rpc payload is too large");
        byte[] bytes = new byte[length];
        in.readFully(bytes);
        return bytes;
    }

    private int readLength(final DataInputStream in, final int maxLength, final String tooLargeMessage)
            throws IOException {
        int length = in.readInt();
        if (length < 0) {
            throw new IllegalArgumentException("kafka rpc payload length must not be negative");
        }
        if (length > maxLength) {
            throw new IllegalArgumentException(tooLargeMessage);
        }
        if (length > in.available()) {
            throw new IllegalArgumentException("declared kafka rpc length exceeds remaining payload");
        }
        return length;
    }

    private void writeBytes(final DataOutputStream out, final byte[] value) throws IOException {
        byte[] bytes = Objects.requireNonNull(value, "value");
        if (bytes.length > MAX_PAYLOAD_BYTES) {
            throw new IllegalArgumentException("kafka rpc payload is too large");
        }
        out.writeInt(bytes.length);
        out.write(bytes);
    }

    /** 仅编码调用栈持有的有界输出；每次增长前校验，禁止先分配再拒绝。 @author zn */
    private static final class BoundedEnvelopeOutput extends ByteArrayOutputStream {
        @Override public synchronized void write(final int value) {
            requireRemaining(1);
            buf[count++] = (byte) value;
        }

        @Override public synchronized void write(final byte[] bytes, final int offset, final int length) {
            Objects.checkFromIndexSize(offset, length, bytes.length);
            requireRemaining(length);
            System.arraycopy(bytes, offset, buf, count, length);
            count += length;
        }

        private void requireRemaining(final int length) {
            if (length > MAX_ENVELOPE_BYTES - count) throw new IllegalArgumentException("kafka rpc envelope is too large");
            int required = count + length;
            if (required > buf.length) {
                buf = java.util.Arrays.copyOf(buf, Math.max(required, Math.min(MAX_ENVELOPE_BYTES, buf.length * 2)));
            }
        }
    }
}
