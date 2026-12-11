package group.zn.zero.hotupdate.config;

import java.util.regex.Pattern;

/** 生成 schema 的严格标量转换；线程安全，无 IO/副作用，错误不包含输入值。 @author zn */
public final class ConfigScalarValues {
    /** 十进制整数语法，不接受空格、加号、小数或指数。 */
    private static final Pattern INTEGER = Pattern.compile("-?[0-9]+");

    private ConfigScalarValues() { }

    /** @param value 非空原文。 @return int32 值。 @throws IllegalArgumentException 语法或范围非法。 */
    public static int int32(final String value) {
        requireInteger(value);
        try {
            return Integer.parseInt(value);
        } catch (NumberFormatException ex) {
            throw new IllegalArgumentException("invalid int32");
        }
    }

    /** @param value 非空原文。 @return int64 值。 @throws IllegalArgumentException 语法或范围非法。 */
    public static long int64(final String value) {
        requireInteger(value);
        try {
            return Long.parseLong(value);
        } catch (NumberFormatException ex) {
            throw new IllegalArgumentException("invalid int64");
        }
    }

    /** @param value 原文。 @return 精确 true/false。 @throws IllegalArgumentException 不是小写布尔量。 */
    public static boolean bool(final String value) {
        if ("true".equals(value)) {
            return true;
        }
        if ("false".equals(value)) {
            return false;
        }
        throw new IllegalArgumentException("invalid boolean");
    }

    private static void requireInteger(final String value) {
        if (value == null || !INTEGER.matcher(value).matches()) {
            throw new IllegalArgumentException("invalid integer");
        }
    }
}
