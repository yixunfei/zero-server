package __PACKAGE__;

import __PACKAGE__.generated.protocol.GeneratedProtocolDefinitions;
import group.zn.zero.protocol.ProtocolDefinition;
import group.zn.zero.protocol.codec.JsonProtocolCodec;
import java.util.Objects;

/** 本地客户端使用的 JSON payload 适配；帧封装仍由选定传输负责。 @author zn */
final class LocalGameJsonAdapter {
    private LocalGameJsonAdapter() { }

    /**
     * 编码已声明为 JSON 的协议消息；无 IO，不改变 DTO。
     * @param protocolId 生成的协议号。
     * @param message 请求或响应 DTO，不可为空。
     * @return UTF-8 JSON 字节；调用者拥有副本，线程安全性由 DTO 决定。
     */
    static byte[] encode(final int protocolId, final Object message) {
        Objects.requireNonNull(message, "message");
        return encodeTyped(jsonDefinition(protocolId), message);
    }

    /**
     * 解码 JSON payload；未知协议或无效 JSON 直接传播框架异常。
     * @param protocolId 生成的协议号。
     * @param payload UTF-8 JSON 字节，不可为空。
     * @param messageType 生成 DTO 类型。
     * @param <T> DTO 类型。
     * @return 独立 DTO；可变性由生成类型决定。
     */
    static <T> T decode(final int protocolId, final byte[] payload, final Class<T> messageType) {
        return new JsonProtocolCodec<>(messageType).decode(jsonDefinition(protocolId), payload, messageType);
    }

    private static ProtocolDefinition jsonDefinition(final int protocolId) {
        ProtocolDefinition definition = GeneratedProtocolDefinitions.require(protocolId);
        if (!JsonProtocolCodec.DEFAULT_NAME.equals(definition.codecName())) {
            throw new IllegalArgumentException("selected protocol is not JSON: " + protocolId);
        }
        return definition;
    }

    private static <T> byte[] encodeTyped(final ProtocolDefinition definition, final T message) {
        @SuppressWarnings("unchecked")
        Class<T> messageType = (Class<T>) message.getClass();
        return new JsonProtocolCodec<>(messageType).encode(definition, message);
    }
}