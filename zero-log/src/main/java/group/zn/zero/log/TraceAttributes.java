package group.zn.zero.log;

import group.zn.zero.core.error.ZeroException;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Objects;

/** span内容的固定预算与共享默认安全策略；不依赖导出器是否自律。 @author zn */
final class TraceAttributes {
    /** 单span属性数量；结构上限，不是指标基数承诺。 */
    private static final int MAX_FIELDS = 32;
    /** 键值累计UTF-16码元上限，避免在结束之前积累无界内容。 */
    private static final int MAX_CHARACTERS = 4096;

    private TraceAttributes() { }

    /** 校验并脱敏新属性，原map不会在失败时改变。 */
    static String checkedValue(final Map<String, String> current, final String key, final String value) {
        requireText(key, 64);
        requireText(value, 256);
        if (!current.containsKey(key) && current.size() >= MAX_FIELDS) throw invalid();
        String safe = safeValue(key, value);
        int total = key.length() + safe.length();
        for (var entry : current.entrySet()) {
            if (!entry.getKey().equals(key)) total += entry.getKey().length() + entry.getValue().length();
        }
        if (total > MAX_CHARACTERS) throw invalid();
        return safe;
    }

    /** 公共导出模型也验证全部输入，不允许通过直接构造旁路。 */
    static Map<String, String> snapshot(final Map<String, String> input) {
        Objects.requireNonNull(input, "attributes");
        if (input.size() > MAX_FIELDS) throw invalid();
        var checked = new LinkedHashMap<String, String>();
        for (var entry : input.entrySet()) {
            String value = checkedValue(checked, entry.getKey(), entry.getValue());
            checked.put(entry.getKey(), value);
        }
        return Map.copyOf(checked);
    }

    /** 名称不得包含凭据，复用不可关闭的日志安全策略。 */
    static void requireSafeName(final String name) {
        if (DefaultSensitiveFieldPolicy.instance().actionFor("span.name", name) != SensitiveFieldAction.ALLOW) {
            throw ZeroException.of(LogErrorCode.SENSITIVE_FIELD_REJECTED);
        }
    }

    private static String safeValue(final String key, final String value) {
        return switch (DefaultSensitiveFieldPolicy.instance().actionFor(key, value)) {
            case ALLOW -> value;
            case REDACT -> "[REDACTED]";
            case REJECT -> throw ZeroException.of(LogErrorCode.SENSITIVE_FIELD_REJECTED);
        };
    }

    private static void requireText(final String value, final int maximum) {
        Objects.requireNonNull(value, "trace field");
        if (value.isBlank() || value.length() > maximum || LogTextEscaper.containsControl(value)) throw invalid();
    }

    private static ZeroException invalid() { return ZeroException.of(LogErrorCode.INVALID_RECORD); }
}
