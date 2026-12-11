package group.zn.zero.data.json;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonNull;
import com.google.gson.JsonObject;
import com.google.gson.JsonPrimitive;
import com.google.gson.Strictness;
import com.google.gson.stream.JsonReader;
import com.google.gson.stream.JsonToken;
import group.zn.zero.core.error.ZeroException;
import java.io.IOException;
import java.io.StringReader;
import java.math.BigDecimal;
import java.util.HashSet;

/** 有界严格 JSON 解析；拒绝重复字段、尾随内容及过深嵌套。@author zn */
public final class StrictDocumentJson {
    /** 输入 UTF-8 预算。 */
    public static final int MAX_BYTES = 65_536;
    /** 深度预算。 */
    private static final int MAX_DEPTH = 32;

    private StrictDocumentJson() { }

    /**
     * 解析单个对象；纯计算，可并发，返回独立可变树。
     * @param text UTF-8 JSON 对象文本
     * @return 独立对象；非空
     * @throws ZeroException 语法、重复字段、Unicode 或预算不合法
     */
    public static JsonObject parse(final String text) {
        if (text == null || text.length() > MAX_BYTES || exceedsByteBudget(text)) {
            throw ZeroException.of(DocumentErrorCode.INVALID_REQUEST);
        }
        return parseObject(text, 0);
    }

    /** 信封自身不占业务文档深度预算；损坏的持久字节不得被替换为其他字符。 */
    static JsonObject parseEnvelope(final byte[] bytes) {
        if (bytes.length > MAX_BYTES) throw ZeroException.of(DocumentErrorCode.CORRUPT_DOCUMENT);
        try {
            String text = java.nio.charset.StandardCharsets.UTF_8.newDecoder()
                    .decode(java.nio.ByteBuffer.wrap(bytes)).toString();
            return parseObject(text, -1);
        } catch (java.nio.charset.CharacterCodingException failure) {
            throw ZeroException.of(DocumentErrorCode.CORRUPT_DOCUMENT, "invalid document encoding", failure);
        }
    }

    private static JsonObject parseObject(final String text, final int rootDepth) {
        try (JsonReader reader = new JsonReader(new StringReader(text))) {
            reader.setStrictness(Strictness.STRICT);
            JsonElement value = read(reader, rootDepth);
            if (!value.isJsonObject() || reader.peek() != JsonToken.END_DOCUMENT) {
                throw ZeroException.of(DocumentErrorCode.INVALID_REQUEST);
            }
            return value.getAsJsonObject();
        } catch (IOException | IllegalArgumentException failure) {
            throw ZeroException.of(DocumentErrorCode.INVALID_REQUEST, "invalid JSON document", failure);
        }
    }

    /** 只计算预算，不创建编码副本；短文本的 Unicode 合法性仍由解析过程检查。 */
    private static boolean exceedsByteBudget(final String text) {
        if (text.length() <= MAX_BYTES / 3) return false;
        int bytes = 0;
        for (int i = 0; i < text.length(); i++) {
            char current = text.charAt(i);
            if (current < 0x80) {
                bytes++;
            } else if (current < 0x800) {
                bytes += 2;
            } else if (Character.isHighSurrogate(current)) {
                if (++i >= text.length() || !Character.isLowSurrogate(text.charAt(i))) {
                    throw ZeroException.of(DocumentErrorCode.INVALID_REQUEST);
                }
                bytes += 4;
            } else if (Character.isLowSurrogate(current)) {
                throw ZeroException.of(DocumentErrorCode.INVALID_REQUEST);
            } else {
                bytes += 3;
            }
            if (bytes > MAX_BYTES) return true;
        }
        return false;
    }

    private static JsonElement read(final JsonReader reader, final int depth) throws IOException {
        if (depth > MAX_DEPTH) throw ZeroException.of(DocumentErrorCode.INVALID_REQUEST);
        return switch (reader.peek()) {
            case BEGIN_OBJECT -> object(reader, depth);
            case BEGIN_ARRAY -> array(reader, depth);
            case STRING -> new JsonPrimitive(unicode(reader.nextString()));
            case NUMBER -> new JsonPrimitive(new BigDecimal(reader.nextString()));
            case BOOLEAN -> new JsonPrimitive(reader.nextBoolean());
            case NULL -> { reader.nextNull(); yield JsonNull.INSTANCE; }
            default -> throw ZeroException.of(DocumentErrorCode.INVALID_REQUEST);
        };
    }

    private static JsonObject object(final JsonReader reader, final int depth) throws IOException {
        reader.beginObject();
        JsonObject result = new JsonObject();
        var names = new HashSet<String>();
        while (reader.hasNext()) {
            String name = unicode(reader.nextName());
            if (!names.add(name)) throw ZeroException.of(DocumentErrorCode.INVALID_REQUEST);
            result.add(name, read(reader, depth + 1));
        }
        reader.endObject();
        return result;
    }

    private static JsonArray array(final JsonReader reader, final int depth) throws IOException {
        reader.beginArray();
        JsonArray result = new JsonArray();
        while (reader.hasNext()) result.add(read(reader, depth + 1));
        reader.endArray();
        return result;
    }

    private static String unicode(final String value) {
        for (int i = 0; i < value.length(); i++) {
            char current = value.charAt(i);
            if (Character.isHighSurrogate(current)) {
                if (++i >= value.length() || !Character.isLowSurrogate(value.charAt(i))) {
                    throw ZeroException.of(DocumentErrorCode.INVALID_REQUEST);
                }
            } else if (Character.isLowSurrogate(current)) {
                throw ZeroException.of(DocumentErrorCode.INVALID_REQUEST);
            }
        }
        return value;
    }
}

