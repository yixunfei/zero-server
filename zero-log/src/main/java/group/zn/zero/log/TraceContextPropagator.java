package group.zn.zero.log;

import java.util.Objects;
import java.util.Optional;

/**
 * 传输中立的 W3C traceparent 编解码边界。
 *
 * <p>RPC、DB、MQ 和 HTTP adapter 可以使用此类型传递上下文；无效或过长输入返回空，
 * 不会把外部 header 直接信任为已采样身份。
 *
 * @author zn
 */
public final class TraceContextPropagator {

    private TraceContextPropagator() {
    }

    /**
     * 编码当前上下文。
     *
     * @param context 上下文；不可为空。
     * @return W3C traceparent 值；不可为空。
     */
    public static String inject(final TraceContext context) {
        Objects.requireNonNull(context, "context");
        return "00-" + context.traceId() + "-" + context.spanId() + (context.sampled() ? "-01" : "-00");
    }

    /**
     * 解析外部 traceparent。
     *
     * @param header 外部 header；可为空。
     * @return 合法上下文；无效或为空时返回 empty。
     */
    public static Optional<TraceContext> extract(final String header) {
        if (header == null || header.length() != 55
                || !header.matches("00-[0-9a-f]{32}-[0-9a-f]{16}-[0-9a-f]{2}")) {
            return Optional.empty();
        }
        String[] parts = header.split("-");
        if (parts[1].chars().allMatch(character -> character == '0')
                || parts[2].chars().allMatch(character -> character == '0')) {
            return Optional.empty();
        }
        return Optional.of(new TraceContext(parts[1], parts[2], null, (Integer.parseInt(parts[3], 16) & 1) != 0));
    }
}
