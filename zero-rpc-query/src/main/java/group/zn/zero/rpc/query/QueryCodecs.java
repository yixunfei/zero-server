package group.zn.zero.rpc.query;

import group.zn.zero.protocol.ProtocolDefinition;
import group.zn.zero.protocol.ProtocolDirection;
import group.zn.zero.protocol.buffer.ZeroReader;
import group.zn.zero.protocol.buffer.ZeroWriter;
import group.zn.zero.protocol.codec.GeneratedProtocolCodec;
import group.zn.zero.protocol.codec.ZeroPayloadCodec;
import group.zn.zero.rpc.codec.RpcCodecRegistry;
import java.util.function.Function;

/** 复用原生 payload SPI，局部 ID 不进入全局业务协议表。 @author zn */
public final class QueryCodecs {
    private QueryCodecs() { }

    /**
     * 创建独立 registry；无共享变更，线程安全。
     * @return 本次独占的可注册 codec 表，已包含输入/输出 1/2。
     */
    public static RpcCodecRegistry create() {
        RpcCodecRegistry registry = new RpcCodecRegistry();
        registry.register(EchoRequest.class,
                new ProtocolDefinition(1, "prototype.query.request", ProtocolDirection.CLIENT_TO_SERVER, 1),
                new GeneratedProtocolCodec<>(new TextCodec<>(EchoRequest.class, EchoRequest::text, EchoRequest::new)));
        registry.register(EchoResponse.class,
                new ProtocolDefinition(2, "prototype.query.response", ProtocolDirection.SERVER_TO_CLIENT, 1),
                new GeneratedProtocolCodec<>(new TextCodec<>(EchoResponse.class, EchoResponse::text, EchoResponse::new)));
        return registry;
    }

    /** 单字段 codec；使用长度前缀，拒绝尾随字节，由外层继续校验参数 envelope。 */
    private static final class TextCodec<T> implements ZeroPayloadCodec<T> {
        /** 不可变 DTO 类型。 */
        private final Class<T> type;
        /** 读取文本的纯函数。 */
        private final Function<T, String> text;
        /** 构造 DTO 的纯函数。 */
        private final Function<String, T> factory;
        private TextCodec(final Class<T> type, final Function<T, String> text, final Function<String, T> factory) {
            this.type = type;
            this.text = text;
            this.factory = factory;
        }
        /** @return 稳定名称；线程安全，无变更。 */
        @Override public String name() { return "query-" + type.getSimpleName(); }
        /** @return DTO 类型；线程安全，无变更。 */
        @Override public Class<T> messageType() { return type; }
        /** 写入受限文本；只修改独占 writer，非法输入抛 RPC 异常。 */
        @Override public void write(final ZeroWriter writer, final T message) {
            byte[] bytes = QueryText.encode(text.apply(message));
            writer.writeByteArray(bytes);
        }
        /** 读取受限文本；只推进独占 reader，非法/尾随输入抛 RPC 异常。 */
        @Override public T read(final ZeroReader reader) {
            int length = reader.readUnsignedInt();
            if (length < 0 || length > QueryText.MAX_BYTES || reader.readableBytes() != length) {
                throw QueryText.invalid();
            }
            return factory.apply(QueryText.decode(reader.readBytes(length)));
        }
    }
}
