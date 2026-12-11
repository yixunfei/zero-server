package group.zn.zero.protocol.codec;

import com.google.gson.Gson;
import com.google.gson.JsonParser;
import com.google.gson.Strictness;
import com.google.gson.stream.JsonReader;
import com.google.gson.stream.JsonToken;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.protocol.ProtocolDefinition;
import group.zn.zero.protocol.error.ProtocolErrorCode;
import java.io.IOException;
import java.io.StringReader;
import java.nio.ByteBuffer;
import java.nio.CharBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.StandardCharsets;
import java.util.Objects;

/**
 * 基于 Gson 的 JSON payload 编解码器。
 *
 * <p>该实现只负责应用 payload，不隐式添加协议号或传输层 framing。调用方可以在
 * TCP、WebSocket 或 HTTP 适配器中复用相同的 payload codec。Gson 实例由调用方注入
 * 时必须在运行期保持配置不变。</p>
 *
 * <p>为每个消息类型注册对应 codec，传入恰好一个 UTF-8 JSON 值。
 * 非法字节或非标准语法返回 DECODE_FAILED；编码无法表示为 UTF-8 的文本返回 ENCODE_FAILED。</p>
 *
 * @param <T> 消息类型。
 * @author zn
 */
public final class JsonProtocolCodec<T> implements ProtocolCodec<T> {

    /** 默认 provider 名称。 */
    public static final String DEFAULT_NAME = "json-gson";
    /** JSON 序列化器。 */
    private final Gson gson;
    /** 消息类型。 */
    private final Class<T> messageType;
    /** provider 名称。 */
    private final String name;

    /**
     * 使用默认 Gson 创建 JSON codec。
     *
     * @param messageType 消息类型；不可为空。
     */
    public JsonProtocolCodec(final Class<T> messageType) {
        this(new Gson(), messageType, DEFAULT_NAME);
    }

    /**
     * 使用指定 Gson 创建 JSON codec。
     *
     * @param gson Gson 实例；不可为空。
     * @param messageType 消息类型；不可为空。
     */
    public JsonProtocolCodec(final Gson gson, final Class<T> messageType) {
        this(gson, messageType, DEFAULT_NAME);
    }

    /**
     * 使用指定 provider 名称创建 JSON codec。
     *
     * @param gson Gson 实例；不可为空；调用方负责其线程安全配置。
     * @param messageType 消息类型；不可为空。
     * @param name provider 名称；不可为空且不可为空白。
     */
    public JsonProtocolCodec(final Gson gson, final Class<T> messageType, final String name) {
        this.gson = Objects.requireNonNull(gson, "gson");
        this.messageType = Objects.requireNonNull(messageType, "messageType");
        this.name = Objects.requireNonNull(name, "name");
        if (name.isBlank()) {
            throw new IllegalArgumentException("name must not be blank");
        }
    }

    /** @return provider 名称；不可为空；线程安全。 */
    @Override
    public String name() {
        return name;
    }

    /** @return codec 消息类型；不可为空；线程安全。 */
    public Class<T> messageType() {
        return messageType;
    }

    /**
     * 编码 JSON payload。
     *
     * @param definition 协议定义；不可为空；当前只用于校验调用契约。
     * @param message 消息；不可为空且必须为目标类型。
     * @return UTF-8 JSON 字节；不可为空；有序；线程安全。
     * @throws ZeroException 消息类型不匹配或 JSON 编码失败。
     */
    @Override
    public byte[] encode(final ProtocolDefinition definition, final T message) {
        Objects.requireNonNull(definition, "definition");
        Objects.requireNonNull(message, "message");
        if (!messageType.isInstance(message)) {
            throw ZeroException.of(ProtocolErrorCode.ENCODE_FAILED,
                    "message type does not match JSON codec: " + message.getClass().getName(), null);
        }
        try {
            var encoded = StandardCharsets.UTF_8.newEncoder().encode(CharBuffer.wrap(gson.toJson(message, messageType)));
            byte[] result = new byte[encoded.remaining()];
            encoded.get(result);
            return result;
        } catch (CharacterCodingException | RuntimeException ex) {
            throw ZeroException.of(ProtocolErrorCode.ENCODE_FAILED, "JSON encode failed", ex);
        }
    }

    /**
     * 解码 JSON payload。
     *
     * @param definition 协议定义；不可为空。
     * @param payload UTF-8 JSON 字节；不可为空。
     * @param targetType 目标类型；必须与构造时消息类型一致。
     * @return 解码消息；不可为空；线程安全性由消息类型决定。
     * @throws ZeroException JSON 非法、目标类型不匹配或结果为空。
     */
    @Override
    public T decode(final ProtocolDefinition definition, final byte[] payload, final Class<T> targetType) {
        Objects.requireNonNull(definition, "definition");
        Objects.requireNonNull(payload, "payload");
        Objects.requireNonNull(targetType, "targetType");
        if (!messageType.equals(targetType)) {
            throw ZeroException.of(ProtocolErrorCode.DECODE_FAILED,
                    "message type does not match JSON codec: " + targetType.getName(), null);
        }
        // 默认字符解码会将坏字节替换为 U+FFFD；协议层须区分坏输入与合法的替换字符。
        try {
            String json = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(payload)).toString();
            var reader = new JsonReader(new StringReader(json));
            reader.setStrictness(Strictness.STRICT);
            var element = JsonParser.parseReader(reader);
            if (reader.peek() != JsonToken.END_DOCUMENT) {
                throw ZeroException.of(ProtocolErrorCode.DECODE_FAILED, "expected one JSON value", null);
            }
            T result = gson.fromJson(element, messageType);
            if (result == null) {
                throw ZeroException.of(ProtocolErrorCode.DECODE_FAILED, "JSON payload decoded to null", null);
            }
            return result;
        } catch (ZeroException ex) {
            throw ex;
        } catch (IOException | RuntimeException ex) {
            throw ZeroException.of(ProtocolErrorCode.DECODE_FAILED, "JSON decode failed", ex);
        }
    }
}
