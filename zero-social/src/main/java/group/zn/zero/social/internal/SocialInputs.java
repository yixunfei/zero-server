package group.zn.zero.social.internal;

import group.zn.zero.social.SocialError;

/** 两个独立服务共享的有限输入检查，不持有状态或资源。 @author zn */
public final class SocialInputs {
    private SocialInputs() { }

    /** @param value 标识，1..128位ASCII字母数字/点/下划线/连字符。 @return 原不可变字符串。 */
    public static String identifier(final String value) {
        if (value == null || value.isEmpty() || value.length() > 128) throw SocialError.SOCIAL_INVALID_INPUT.failure();
        for (int i = 0; i < value.length(); i++) {
            char c = value.charAt(i);
            boolean letterOrDigit = c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9';
            if (!letterOrDigit && (i == 0 || c != '.' && c != '_' && c != '-')) {
                throw SocialError.SOCIAL_INVALID_INPUT.failure();
            }
        }
        return value;
    }

    /** @param value 正配置值。 @param maximum 公开配置上限。 @throws IllegalArgumentException 超界。 */
    public static void positive(final int value, final int maximum) {
        if (value < 1 || value > maximum) throw new IllegalArgumentException("social limit out of range");
    }

    /** 计算合法无控制符文本的UTF-8大小，不先分配编码数组；拒绝孤立代理字符。
     * @param value 短文本，不可空白。 @param maximum 字节上限。 @return 编码字节数。 */
    public static int textBytes(final String value, final int maximum) {
        if (value == null || value.isBlank() || value.length() > maximum) throw SocialError.SOCIAL_INVALID_INPUT.failure();
        int bytes = 0;
        for (int i = 0; i < value.length(); i++) {
            char c = value.charAt(i);
            if (Character.isISOControl(c)) throw SocialError.SOCIAL_INVALID_INPUT.failure();
            if (Character.isHighSurrogate(c)) {
                if (++i == value.length() || !Character.isLowSurrogate(value.charAt(i))) {
                    throw SocialError.SOCIAL_INVALID_INPUT.failure();
                }
                bytes += 4;
            } else if (Character.isLowSurrogate(c)) {
                throw SocialError.SOCIAL_INVALID_INPUT.failure();
            } else {
                bytes += c < 128 ? 1 : c < 2048 ? 2 : 3;
            }
            if (bytes > maximum) throw SocialError.SOCIAL_INVALID_INPUT.failure();
        }
        return bytes;
    }
}
