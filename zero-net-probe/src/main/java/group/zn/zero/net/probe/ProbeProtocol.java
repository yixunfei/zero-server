package group.zn.zero.net.probe;

import com.google.gson.Strictness;
import com.google.gson.stream.JsonReader;
import com.google.gson.stream.JsonToken;
import group.zn.zero.protocol.ProtocolDefinition;
import group.zn.zero.protocol.ProtocolDirection;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.JsonProtocolCodec;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import java.io.IOException;
import java.io.StringReader;
import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;
import java.util.Set;

/** 无状态诊断协议；严格边界先校验，复用 JSON payload codec。所有方法线程安全。 @author zn */
public final class ProbeProtocol {
    /** 局部 ping 协议号。 */
    public static final int PING = 900001;
    /** 局部 echo 协议号。 */
    public static final int ECHO = 900002;
    /** TCP 含四字节前缀的完整帧预算。 */
    public static final int MAX_FRAME = 65536;
    /** 两种传输共用的帧体上限。 */
    public static final int MAX_BODY = MAX_FRAME - Integer.BYTES;
    /** 禁止扩展头；未能解码的帧由传输关闭连接。 */
    public static final ZeroBinaryFrameCodec FRAME_CODEC = new ZeroBinaryFrameCodec(0, MAX_BODY);
    /** Gson 仅负责经过校验的 DTO 编解码。 */
    private static final JsonProtocolCodec<Message> JSON = new JsonProtocolCodec<>(Message.class);
    /** 不可变局部协议表，不能隐式合并玩家注册表。 */
    private static final Map<Integer, ProtocolDefinition> DEFINITIONS = Map.of(
            PING, definition(PING, "probe.ping"), ECHO, definition(ECHO, "probe.echo"));

    private ProbeProtocol() { }

    /** 不可变诊断 DTO；空字段编码时省略。 @param requestId 关联号 @param text 回显
     * @param pong ping 应答 @param errorCode 稳定错误码 */
    public record Message(String requestId, String text, String pong, String errorCode) { }

    /** 构造合法请求；不修改状态。@param id ping/echo @param requestId ASCII 关联号
     * @param text echo 内容，ping 必须为空 @return 不可变帧 @throws IllegalArgumentException 字段非法 */
    public static ProtocolFrame request(final int id, final String requestId, final String text) {
        if (!DEFINITIONS.containsKey(id) || !validId(requestId)
                || (id == PING ? text != null : !validText(text))) {
            throw new IllegalArgumentException("invalid probe request");
        }
        return encode(id, new Message(requestId, text, null, null));
    }

    /** 处理一个已解码帧；无 IO/数据访问。@param frame 请求 @return 不可变响应，错误不回显非法输入 */
    public static ProtocolFrame respond(final ProtocolFrame frame) {
        if (!DEFINITIONS.containsKey(frame.protocolId())) {
            return error(frame.protocolId(), ProbeErrorCode.UNKNOWN_PROTOCOL);
        }
        if (frame.protocolVersion() != 1 || frame.flags() != 0 || frame.extensionLength() != 0) {
            return error(frame.protocolId(), ProbeErrorCode.UNSUPPORTED_HEADER);
        }
        try {
            Map<String, String> values = fields(frame.payload());
            Set<String> expected = frame.protocolId() == PING ? Set.of("requestId") : Set.of("requestId", "text");
            if (!values.keySet().equals(expected) || !validId(values.get("requestId"))
                    || (frame.protocolId() == ECHO && !validText(values.get("text")))) {
                return error(frame.protocolId(), ProbeErrorCode.INVALID_PAYLOAD);
            }
            Message request = JSON.decode(DEFINITIONS.get(frame.protocolId()), frame.payload(), Message.class);
            return encode(frame.protocolId(), new Message(request.requestId(), request.text(),
                    frame.protocolId() == PING ? "pong" : null, null));
        } catch (IOException | IllegalArgumentException ex) {
            return error(frame.protocolId(), ProbeErrorCode.INVALID_PAYLOAD);
        }
    }

    /** 验证响应与请求完整匹配；无变更。@param request 合法请求 @param response 收到的帧
     * @return 不可变 DTO @throws IOException 头、JSON、关联号或回显不匹配，或远端返回错误 */
    public static Message verify(final ProtocolFrame request, final ProtocolFrame response) throws IOException {
        if (response.protocolId() != request.protocolId() || response.protocolVersion() != 1
                || response.flags() != 0 || response.extensionLength() != 0) {
            throw new IOException("invalid probe response header");
        }
        Map<String, String> received = fields(response.payload());
        Map<String, String> expected = fields(respond(request).payload());
        if (received.containsKey("errorCode") || !received.equals(expected)) {
            throw new IOException("invalid probe response payload");
        }
        return JSON.decode(DEFINITIONS.get(request.protocolId()), response.payload(), Message.class);
    }

    private static Map<String, String> fields(final byte[] payload) throws IOException {
        if (payload.length > MAX_BODY) { throw new IOException("payload budget"); }
        String text;
        try {
            text = StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                    .onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(payload)).toString();
        } catch (CharacterCodingException ex) { throw new IOException("invalid UTF-8", ex); }
        Map<String, String> values = new HashMap<>();
        try (JsonReader reader = new JsonReader(new StringReader(text))) {
            reader.setStrictness(Strictness.STRICT);
            reader.beginObject();
            while (reader.hasNext()) {
                String name = reader.nextName();
                if (values.size() >= 2 || values.containsKey(name) || reader.peek() != JsonToken.STRING) {
                    throw new IOException("invalid fields");
                }
                values.put(name, reader.nextString());
            }
            reader.endObject();
            if (reader.peek() != JsonToken.END_DOCUMENT) { throw new IOException("trailing JSON"); }
        } catch (IllegalStateException ex) { throw new IOException("invalid JSON", ex); }
        return values;
    }

    private static boolean validId(final String id) {
        return id != null && id.matches("[A-Za-z0-9][A-Za-z0-9_.-]{0,127}");
    }

    private static boolean validText(final String text) {
        if (text == null || text.length() > 4096) { return false; }
        try {
            return StandardCharsets.UTF_8.newEncoder().onMalformedInput(CodingErrorAction.REPORT)
                    .encode(java.nio.CharBuffer.wrap(text)).remaining() <= 4096;
        } catch (CharacterCodingException ex) { return false; }
    }

    private static ProtocolDefinition definition(final int id, final String name) {
        return new ProtocolDefinition(id, name, ProtocolDirection.CLIENT_TO_SERVER, 1, "json-gson", Set.of());
    }

    private static ProtocolFrame error(final int id, final ProbeErrorCode code) {
        return encode(id, new Message(null, null, null, code.code()));
    }

    private static ProtocolFrame encode(final int id, final Message message) {
        return new ProtocolFrame(id, 1, 0, new byte[0],
                JSON.encode(DEFINITIONS.getOrDefault(id, DEFINITIONS.get(PING)), message));
    }
}
