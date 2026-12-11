package group.zn.zero.log;

import java.util.Objects;

/**
 * 异步与跨模块传播的最小 trace/span 上下文。
 *
 * @author zn
 */
public record TraceContext(String traceId, String spanId, String parentSpanId, boolean sampled) {

    /** 创建显式已采样上下文；标识必须已经是标准格式，不进行截断或补零。 */
    public TraceContext(final String traceId, final String spanId, final String parentSpanId) {
        this(traceId, spanId, parentSpanId, true);
    }

    /**
     * 校验 version00 使用的非零小写十六进制标识，采样位不代表身份可信。
     *
     * @throws IllegalArgumentException 标识长度、格式或全零值非法时抛出。
     * @throws NullPointerException 必填字段为空时抛出。
     */
    public TraceContext {
        require(traceId, "traceId", 32);
        require(spanId, "spanId", 16);
        if (parentSpanId != null) {
            require(parentSpanId, "parentSpanId", 16);
        }
    }

    private static void require(final String value, final String name, final int length) {
        Objects.requireNonNull(value, name);
        if (value.length() != length) throw new IllegalArgumentException(name + " is invalid");
        boolean nonzero = false;
        for (int index = 0; index < length; index++) {
            char character = value.charAt(index);
            if (!(character >= '0' && character <= '9' || character >= 'a' && character <= 'f')) {
                throw new IllegalArgumentException(name + " is invalid");
            }
            nonzero |= character != '0';
        }
        if (!nonzero) throw new IllegalArgumentException(name + " is invalid");
    }
}
