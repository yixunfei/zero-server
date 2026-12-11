package group.zn.zero.rpc.query;

import group.zn.zero.rpc.kafka.KafkaRpcConnectionOptions;

import java.io.IOException;
import java.io.StringReader;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Properties;
import java.util.Set;

/**
 * 非秘密启动快照；期限单位均为毫秒，0只在采样率中表示零采样。
 * 不改变身份、协议输入预算和业务幂等责任；重试须显式选择。
 * @author zn
 */
public record QueryRuntimeOptions(int requestTimeoutMillis, int maxInflight, int drainMillis, int closeMillis,
        boolean tracingEnabled, int traceSamplePerMille, int traceMaxInflight, int traceRetainedSpans,
        group.zn.zero.rpc.client.RpcRetryPolicy retryPolicy, KafkaRpcConnectionOptions connection) {
    /** 完整生成快照的精确字段，拒绝未知配置被静默忽略。 */
    private static final Set<String> KEYS = Set.of("runtime.rpc.requestTimeoutMillis", "runtime.rpc.maxInflight",
            "runtime.rpc.drainMillis", "runtime.rpc.closeMillis", "runtime.rpc.trace.enabled",
            "runtime.rpc.trace.samplePerMille", "runtime.rpc.trace.maxInflight", "runtime.rpc.trace.retainedSpans",
            "runtime.rpc.retry.enabled", "runtime.rpc.retry.maxAttempts", "runtime.rpc.retry.attemptTimeoutMillis",
            "runtime.rpc.retry.initialBackoffMillis", "runtime.rpc.retry.maxBackoffMillis", "runtime.rpc.retry.jitterPercent",
            "runtime.rpc.connection.connectTimeoutMillis", "runtime.rpc.connection.brokerRequestTimeoutMillis",
            "runtime.rpc.connection.startupTimeoutMillis", "runtime.rpc.connection.publishWaitMillis",
            "runtime.rpc.connection.deliveryTimeoutMillis", "runtime.rpc.connection.bufferBytes",
            "runtime.rpc.connection.pollMillis", "runtime.rpc.connection.maxPollRecords");

    /** 现有显式重试调用方沿用有名连接默认；高级调用方可传完整连接预算。 */
    public QueryRuntimeOptions(final int requestTimeoutMillis, final int maxInflight, final int drainMillis,
            final int closeMillis, final boolean tracingEnabled, final int traceSamplePerMille,
            final int traceMaxInflight, final int traceRetainedSpans,
            final group.zn.zero.rpc.client.RpcRetryPolicy retryPolicy) {
        this(requestTimeoutMillis, maxInflight, drainMillis, closeMillis, tracingEnabled, traceSamplePerMille,
                traceMaxInflight, traceRetainedSpans, retryPolicy, KafkaRpcConnectionOptions.defaults());
    }

    /** 既有程序化入口保持单次调用；null策略明确表示未选择，不创建重试owner。 */
    public QueryRuntimeOptions(final int requestTimeoutMillis, final int maxInflight, final int drainMillis,
            final int closeMillis, final boolean tracingEnabled, final int traceSamplePerMille,
            final int traceMaxInflight, final int traceRetainedSpans) {
        this(requestTimeoutMillis, maxInflight, drainMillis, closeMillis, tracingEnabled, traceSamplePerMille,
                traceMaxInflight, traceRetainedSpans, null);
    }

    /** 所有验证在任何provider/执行器取得前完成。 */
    public QueryRuntimeOptions {
        java.util.Objects.requireNonNull(connection, "connection");
        bounded(requestTimeoutMillis, 1, 300_000);
        bounded(maxInflight, 1, 65_536);
        bounded(drainMillis, 1, 300_000);
        bounded(closeMillis, 1, 300_000);
        bounded(traceSamplePerMille, 0, 1000);
        bounded(traceMaxInflight, 1, 65_536);
        bounded(traceRetainedSpans, 1, 4096);
    }

    /** @return 旧入口的有界默认行为；不创建trace出口或其它资源。 */
    public static QueryRuntimeOptions defaults() {
        return new QueryRuntimeOptions(3000, 64, 5000, 5000, false, 1000, 64, 256);
    }

    /**
     * 读取生成工程的必需classpath资源，最多16KiB，关闭输入流；不从外部秘密配置回退。
     * @param resource 以/开头的资源路径，不能为null。
     * @return 完整不可变快照；缺失/非法配置在provider取得前失败。
     */
    public static QueryRuntimeOptions loadResource(final String resource) {
        if (resource == null || !resource.startsWith("/")) throw invalid();
        try (var input = QueryRuntimeOptions.class.getResourceAsStream(resource)) {
            if (input == null) throw invalid();
            byte[] bytes = input.readNBytes(16_385);
            if (bytes.length > 16_384) throw invalid();
            return parse(StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString());
        } catch (IOException | RuntimeException failure) {
            throw invalid();
        }
    }

    /**
     * 解析完整非秘密properties；未知、重复、缺失和不规范数字/布尔拒绝。
     * @param text 最多16Ki字符的配置文本，调用者保留所有权。
     * @return 不可变快照；线程安全，无资源取得。
     */
    public static QueryRuntimeOptions parse(final String text) {
        if (text == null || text.length() > 16_384) throw invalid();
        try {
            Properties values = new UniqueProperties();
            values.load(new StringReader(text));
            if (!values.stringPropertyNames().equals(KEYS)) throw invalid();
            var retry = new group.zn.zero.rpc.client.RpcRetryPolicy(number(values, "retry.maxAttempts"),
                    number(values, "retry.attemptTimeoutMillis"), number(values, "retry.initialBackoffMillis"),
                    number(values, "retry.maxBackoffMillis"), number(values, "retry.jitterPercent"));
            return new QueryRuntimeOptions(number(values, "requestTimeoutMillis"), number(values, "maxInflight"),
                    number(values, "drainMillis"), number(values, "closeMillis"), enabled(values, "trace.enabled"),
                    number(values, "trace.samplePerMille"), number(values, "trace.maxInflight"), number(values, "trace.retainedSpans"),
                    enabled(values, "retry.enabled") ? retry : null,
                    new KafkaRpcConnectionOptions(number(values, "connection.connectTimeoutMillis"),
                            number(values, "connection.brokerRequestTimeoutMillis"), number(values, "connection.startupTimeoutMillis"),
                            number(values, "connection.publishWaitMillis"), number(values, "connection.deliveryTimeoutMillis"),
                            number(values, "connection.bufferBytes"), number(values, "connection.pollMillis"),
                            number(values, "connection.maxPollRecords")));
        } catch (IOException | RuntimeException failure) {
            throw invalid();
        }
    }

    private static int number(final Properties values, final String name) {
        String value = values.getProperty("runtime.rpc." + name);
        if (!value.matches("0|[1-9][0-9]{0,8}")) throw invalid();
        return Integer.parseInt(value);
    }

    private static boolean enabled(final Properties values, final String name) {
        String value = values.getProperty("runtime.rpc." + name);
        if (!value.equals("true") && !value.equals("false")) throw invalid();
        return Boolean.parseBoolean(value);
    }

    private static void bounded(final int value, final int minimum, final int maximum) {
        if (value < minimum || value > maximum) throw invalid();
    }

    private static group.zn.zero.core.error.ZeroException invalid() {
        return group.zn.zero.core.error.ZeroException.of(group.zn.zero.rpc.error.RpcErrorCode.INVALID_REQUEST,
                "invalid query runtime configuration", null);
    }

    /** Properties默认覆盖重复键，在启动快照中明确拒绝。 */
    private static final class UniqueProperties extends Properties {
        private static final long serialVersionUID = 1L;
        @Override public synchronized Object put(final Object key, final Object value) {
            if (containsKey(key)) throw invalid();
            return super.put(key, value);
        }
    }
}
