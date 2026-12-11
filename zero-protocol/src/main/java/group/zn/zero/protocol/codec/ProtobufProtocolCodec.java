package group.zn.zero.protocol.codec;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.protocol.ProtocolDefinition;
import group.zn.zero.protocol.error.ProtocolErrorCode;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.lang.reflect.Modifier;
import java.util.Objects;

/**
 * 标准 protobuf message 的 payload codec 适配器。
 *
 * <p>zero-protocol 不直接依赖 protobuf runtime；生成工程只需提供标准 Java protobuf
 * message（实例包含 {@code toByteArray()}，类型包含静态 {@code parseFrom(byte[])}）。
 * 这样可以复用 protoc 生成物，同时保持核心协议模块的依赖方向。应用也可以注入自有
 * {@link ProtobufMessageAdapter}，用于其它语言或受控 runtime。</p>
 *
 * @param <T> protobuf message 类型。
 * @author zn
 */
public final class ProtobufProtocolCodec<T> implements ProtocolCodec<T> {

    /** 标准 provider 名称。 */
    public static final String DEFAULT_NAME = "protobuf";
    /** 消息类型。 */
    private final Class<T> messageType;
    /** protobuf 适配器。 */
    private final ProtobufMessageAdapter<T> adapter;
    /** provider 名称。 */
    private final String name;

    /**
     * 创建注入式 protobuf codec。
     *
     * @param messageType 消息类型；不可为空。
     * @param adapter 编解码适配器；不可为空；实现必须线程安全。
     */
    public ProtobufProtocolCodec(final Class<T> messageType, final ProtobufMessageAdapter<T> adapter) {
        this(messageType, adapter, DEFAULT_NAME);
    }

    /**
     * 创建注入式 protobuf codec。
     *
     * @param messageType 消息类型；不可为空。
     * @param adapter 编解码适配器；不可为空。
     * @param name provider 名称；不可为空且不可为空白。
     */
    public ProtobufProtocolCodec(final Class<T> messageType, final ProtobufMessageAdapter<T> adapter,
            final String name) {
        this.messageType = Objects.requireNonNull(messageType, "messageType");
        this.adapter = Objects.requireNonNull(adapter, "adapter");
        this.name = Objects.requireNonNull(name, "name");
        if (name.isBlank()) {
            throw new IllegalArgumentException("name must not be blank");
        }
    }

    /**
     * 为 protoc 标准 Java 生成 message 创建反射适配器。
     *
     * @param messageType 标准 protobuf message 类型；不可为空。
     * @param <T> message 类型。
     * @return 线程安全 codec；不可为空。
     * @throws IllegalArgumentException 类型缺少标准方法或方法签名非法。
     */
    public static <T> ProtobufProtocolCodec<T> reflective(final Class<T> messageType) {
        Objects.requireNonNull(messageType, "messageType");
        try {
            Method encode = messageType.getMethod("toByteArray");
            Method decode = messageType.getMethod("parseFrom", byte[].class);
            if (encode.getReturnType() != byte[].class || !Modifier.isStatic(decode.getModifiers())
                    || !messageType.isAssignableFrom(decode.getReturnType())) {
                throw new IllegalArgumentException("protobuf type must expose toByteArray and static parseFrom");
            }
            return new ProtobufProtocolCodec<>(messageType, new ReflectiveAdapter<>(encode, decode));
        } catch (NoSuchMethodException ex) {
            throw new IllegalArgumentException(
                    "protobuf type must expose toByteArray() and static parseFrom(byte[])", ex);
        }
    }

    /** @return provider 名称；不可为空；线程安全。 */
    @Override
    public String name() {
        return name;
    }

    /** @return protobuf message 类型；不可为空；线程安全。 */
    public Class<T> messageType() {
        return messageType;
    }

    /** 编码 protobuf payload。 */
    @Override
    public byte[] encode(final ProtocolDefinition definition, final T message) {
        Objects.requireNonNull(definition, "definition");
        Objects.requireNonNull(message, "message");
        if (!messageType.isInstance(message)) {
            throw ZeroException.of(ProtocolErrorCode.ENCODE_FAILED,
                    "message type does not match protobuf codec: " + message.getClass().getName(), null);
        }
        try {
            return Objects.requireNonNull(adapter.encode(message), "protobuf payload");
        } catch (RuntimeException ex) {
            if (ex instanceof ZeroException zeroException) {
                throw zeroException;
            }
            throw ZeroException.of(ProtocolErrorCode.ENCODE_FAILED, "protobuf encode failed", ex);
        }
    }

    /** 解码 protobuf payload。 */
    @Override
    public T decode(final ProtocolDefinition definition, final byte[] payload, final Class<T> targetType) {
        Objects.requireNonNull(definition, "definition");
        Objects.requireNonNull(payload, "payload");
        Objects.requireNonNull(targetType, "targetType");
        if (!messageType.equals(targetType)) {
            throw ZeroException.of(ProtocolErrorCode.DECODE_FAILED,
                    "message type does not match protobuf codec: " + targetType.getName(), null);
        }
        try {
            return Objects.requireNonNull(adapter.decode(payload), "protobuf message");
        } catch (RuntimeException ex) {
            if (ex instanceof ZeroException zeroException) {
                throw zeroException;
            }
            throw ZeroException.of(ProtocolErrorCode.DECODE_FAILED, "protobuf decode failed", ex);
        }
    }

    /**
     * protobuf message 的最小适配 SPI。
     *
     * @param <T> message 类型。
     * @author zn
     */
    public interface ProtobufMessageAdapter<T> {
        /** @param message message；不可为空。 @return protobuf wire bytes；不可为空。 */
        byte[] encode(T message);

        /**
         * 解码 protobuf wire bytes。
         *
         * @param payload wire bytes；不可为空。
         * @return message；不可为空。
         */
        T decode(byte[] payload);
    }

    /** 标准 protoc Java message 的反射适配器。 */
    private static final class ReflectiveAdapter<T> implements ProtobufMessageAdapter<T> {
        private final Method encode;
        private final Method decode;

        private ReflectiveAdapter(final Method encode, final Method decode) {
            this.encode = encode;
            this.decode = decode;
        }

        @Override
        public byte[] encode(final T message) {
            try {
                return (byte[]) encode.invoke(message);
            } catch (IllegalAccessException | InvocationTargetException ex) {
                throw new IllegalStateException("invoke protobuf toByteArray failed", unwrap(ex));
            }
        }

        @Override
        @SuppressWarnings("unchecked")
        public T decode(final byte[] payload) {
            try {
                return (T) decode.invoke(null, payload);
            } catch (IllegalAccessException | InvocationTargetException ex) {
                throw new IllegalStateException("invoke protobuf parseFrom failed", unwrap(ex));
            }
        }

        private static Throwable unwrap(final ReflectiveOperationException ex) {
            return ex instanceof InvocationTargetException invocation && invocation.getCause() != null
                    ? invocation.getCause() : ex;
        }
    }
}
