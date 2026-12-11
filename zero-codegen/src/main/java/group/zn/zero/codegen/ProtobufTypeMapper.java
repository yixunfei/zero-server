package group.zn.zero.codegen;

import group.zn.zero.codegen.error.CodegenErrorCode;
import group.zn.zero.core.error.ZeroException;
import java.util.Map;
import java.util.Objects;
import java.util.regex.Pattern;

/**
 * protoc scalar 到 Java DTO 类型的明确映射边界。
 *
 * <p>消息、枚举和 well-known type 由 protoc 生成物负责，不能被此类猜测；未知
 * 类型会直接拒绝，避免生成看似可用但线格式不一致的 DTO。</p>
 *
 * @author zn
 */
public final class ProtobufTypeMapper {

    /** 合法消息/枚举引用。 */
    private static final Pattern MESSAGE_REFERENCE = Pattern.compile("(?:[A-Za-z_][\\w]*\\.)*[A-Za-z_][\\w]*");
    /** 标量类型映射。 */
    private static final Map<String, String> SCALARS = Map.ofEntries(
            Map.entry("double", "double"), Map.entry("float", "float"),
            Map.entry("int32", "int"), Map.entry("sint32", "int"),
            Map.entry("sfixed32", "int"), Map.entry("uint32", "int"),
            Map.entry("fixed32", "int"), Map.entry("int64", "long"),
            Map.entry("sint64", "long"), Map.entry("sfixed64", "long"),
            Map.entry("uint64", "long"), Map.entry("fixed64", "long"),
            Map.entry("bool", "boolean"), Map.entry("string", "String"),
            Map.entry("bytes", "byte[]"));

    /**
     * 映射 protobuf 字段类型。
     *
     * @param protoType 标量、消息或枚举类型名；不可为空。
     * @return Java 类型名；不可为空；线程安全。
     * @throws ZeroException 类型空白或格式不受支持。
     */
    public String map(final String protoType) {
        String type = Objects.requireNonNull(protoType, "protoType").trim();
        String scalar = SCALARS.get(type);
        if (scalar != null) {
            return scalar;
        }
        if (MESSAGE_REFERENCE.matcher(type.startsWith(".") ? type.substring(1) : type).matches()) {
            return type.substring(0, 1).equals(".") ? type.substring(1) : type;
        }
        throw ZeroException.of(CodegenErrorCode.PROTOBUF_TYPE_UNSUPPORTED,
                "unsupported protobuf type: " + protoType, null);
    }
}
