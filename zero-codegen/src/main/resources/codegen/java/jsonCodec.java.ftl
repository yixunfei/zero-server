/*
 * ${generatedMarker}. Do not edit manually.
 */
package ${packageName};

<#list imports as import>
import ${import};
</#list>

/**
 * ${messageName} JSON payload 编解码器。
 */
public final class ${codecName} {

    /** 单例实例；Gson 配置由运行时 codec 固定。 */
    public static final ${codecName} INSTANCE = new ${codecName}();

    /** 委托 JSON codec。 */
    private final JsonProtocolCodec<${messageName}> delegate = new JsonProtocolCodec<>(${messageName}.class);

    /** 创建 JSON codec。 */
    private ${codecName}() {
    }

    /** @return provider 名称；不可为空；线程安全。 */
    public String name() {
        return delegate.name();
    }

    /**
     * 编码 JSON payload。
     * @param definition 协议定义；不可为空。
     * @param message 消息；不可为空。
     * @return UTF-8 JSON 字节；不可为空；线程安全性由 DTO 决定。
     */
    public byte[] encode(final ProtocolDefinition definition, final ${messageName} message) {
        return delegate.encode(definition, message);
    }

    /**
     * 解码 JSON payload。
     * @param definition 协议定义；不可为空。
     * @param payload JSON 字节；不可为空。
     * @return DTO；不可为空；线程安全性由 DTO 决定。
     */
    public ${messageName} decode(final ProtocolDefinition definition, final byte[] payload) {
        return delegate.decode(definition, payload, ${messageName}.class);
    }

    /**
     * 为生成的异步分发器创建 payload codec。外层 ProtocolFrame 仍由所选传输 codec 编码。
     * @param definition 当前消息对应的 JSON 协议定义；不可为空。
     * @return 只消费当前 payload 的 codec；线程安全性由 DTO 与 Gson adapter 决定。
     */
    public group.zn.zero.protocol.codec.ZeroPayloadCodec<${messageName}> asPayloadCodec(
            final ProtocolDefinition definition) {
        java.util.Objects.requireNonNull(definition, "definition");
        if (!JsonProtocolCodec.DEFAULT_NAME.equals(definition.codecName())) {
            throw new IllegalArgumentException("protocol definition does not select json-gson");
        }
        return new group.zn.zero.protocol.codec.ZeroPayloadCodec<>() {
            @Override public String name() { return delegate.name(); }
            @Override public Class<${messageName}> messageType() { return ${messageName}.class; }
            @Override public void write(final group.zn.zero.protocol.buffer.ZeroWriter writer,
                    final ${messageName} message) {
                writer.writeBytes(delegate.encode(definition, message));
            }
            @Override public ${messageName} read(final group.zn.zero.protocol.buffer.ZeroReader reader) {
                return delegate.decode(definition, reader.readBytes(reader.readableBytes()), ${messageName}.class);
            }
        };
    }
}
