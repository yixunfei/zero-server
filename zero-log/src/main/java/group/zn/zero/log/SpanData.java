package group.zn.zero.log;

import java.time.Instant;
import java.util.Map;
import java.util.Objects;

/**
 * 已结束 span 的不可变导出模型。
 *
 * @author zn
 */
public record SpanData(
        TraceContext context,
        String name,
        TraceSpanKind kind,
        Instant startedAt,
        Instant endedAt,
        Map<String, String> attributes,
        TraceFailure error) {

    /**
     * 冻结属性并校验时间。
     *
     * @throws IllegalArgumentException 名称为空或结束时间早于开始时间时抛出。
     * @throws NullPointerException 必填字段为空时抛出。
     */
    public SpanData {
        Objects.requireNonNull(context, "context");
        requireName(name);
        Objects.requireNonNull(kind, "kind");
        Objects.requireNonNull(startedAt, "startedAt");
        Objects.requireNonNull(endedAt, "endedAt");
        if (endedAt.isBefore(startedAt)) {
            throw new IllegalArgumentException("endedAt must not precede startedAt");
        }
        attributes = TraceAttributes.snapshot(attributes);
    }

    /** 与开始边界共享名称校验，避免先取得作用域再在关闭时才发现非法配置。 */
    static void requireName(final String value) {
        Objects.requireNonNull(value, "name");
        if (value.isBlank() || value.length() > 256 || LogTextEscaper.containsControl(value)) {
            throw new IllegalArgumentException("name is invalid");
        }
        TraceAttributes.requireSafeName(value);
    }
}
