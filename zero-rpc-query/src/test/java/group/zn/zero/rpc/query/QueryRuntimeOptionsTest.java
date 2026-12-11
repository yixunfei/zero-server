package group.zn.zero.rpc.query;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.junit.jupiter.api.Test;

/** 非秘密生成配置的严格入口；不把解析通过当外部资源实际生效。 @author zn */
class QueryRuntimeOptionsTest {
    /** 完整默认快照，与旧无配置入口保持原行为。 */
    private static final String DEFAULTS = """
            runtime.rpc.requestTimeoutMillis=3000
            runtime.rpc.maxInflight=64
            runtime.rpc.drainMillis=5000
            runtime.rpc.closeMillis=5000
            runtime.rpc.trace.enabled=false
            runtime.rpc.trace.samplePerMille=1000
            runtime.rpc.trace.maxInflight=64
            runtime.rpc.trace.retainedSpans=256
            runtime.rpc.retry.enabled=false
            runtime.rpc.retry.maxAttempts=3
            runtime.rpc.retry.attemptTimeoutMillis=1000
            runtime.rpc.retry.initialBackoffMillis=50
            runtime.rpc.retry.maxBackoffMillis=500
            runtime.rpc.retry.jitterPercent=20
            runtime.rpc.connection.connectTimeoutMillis=1000
            runtime.rpc.connection.brokerRequestTimeoutMillis=1000
            runtime.rpc.connection.startupTimeoutMillis=10000
            runtime.rpc.connection.publishWaitMillis=500
            runtime.rpc.connection.deliveryTimeoutMillis=2000
            runtime.rpc.connection.bufferBytes=1048576
            runtime.rpc.connection.pollMillis=100
            runtime.rpc.connection.maxPollRecords=16
            """;

    /** 零采样与关闭追踪是不同选择，其它0值不能兼指默认或无限。 */
    @Test void completeSnapshotAndExplicitZeroSampling() {
        assertEquals(QueryRuntimeOptions.defaults(), QueryRuntimeOptions.parse(DEFAULTS));
        var selected = QueryRuntimeOptions.parse(DEFAULTS.replace("trace.enabled=false", "trace.enabled=true")
                .replace("samplePerMille=1000", "samplePerMille=0").replace("requestTimeoutMillis=3000", "requestTimeoutMillis=17"));
        assertTrue(selected.tracingEnabled());
        assertEquals(0, selected.traceSamplePerMille());
        assertEquals(17, selected.requestTimeoutMillis());
    }

    /** 安全重试必须显式启用，未选时不创建owner；保留合法但暂时未激活的预算。 */
    @Test void retryIsExplicitAndValidatesCrossFieldBudget() {
        assertEquals(null, QueryRuntimeOptions.parse(DEFAULTS).retryPolicy());
        var selected = QueryRuntimeOptions.parse(DEFAULTS.replace("retry.enabled=false", "retry.enabled=true"));
        assertEquals(new group.zn.zero.rpc.client.RpcRetryPolicy(3, 1000, 50, 500, 20), selected.retryPolicy());
        assertThrows(RuntimeException.class, () -> QueryRuntimeOptions.parse(DEFAULTS.replace("maxBackoffMillis=500", "maxBackoffMillis=49")));
        assertThrows(RuntimeException.class, () -> QueryRuntimeOptions.parse(DEFAULTS.replace("retry.enabled=false", "retry.enabled=1")));
        assertThrows(RuntimeException.class, () -> QueryRuntimeOptions.parse(DEFAULTS.replace("maxAttempts=3", "maxAttempts=1")));
    }

    /** 连接参数完整读取并在资源取得之前拒绝跨字段冲突、缺字段和越界。 */
    @Test void connectionBudgetsAreCompleteAndBounded() {
        var custom = QueryRuntimeOptions.parse(DEFAULTS.replace("connectTimeoutMillis=1000", "connectTimeoutMillis=123")
                .replace("bufferBytes=1048576", "bufferBytes=67108864").replace("maxPollRecords=16", "maxPollRecords=7"));
        assertEquals(123, custom.connection().connectTimeoutMillis());
        assertEquals(67_108_864, custom.connection().bufferBytes());
        assertEquals(7, custom.connection().maxPollRecords());
        for (String bad : new String[] {
                DEFAULTS.replace("connection.startupTimeoutMillis=10000", "connection.startupTimeoutMillis=999"),
                DEFAULTS.replace("connection.deliveryTimeoutMillis=2000", "connection.deliveryTimeoutMillis=999"),
                DEFAULTS.replace("connection.publishWaitMillis=500", "connection.publishWaitMillis=0"),
                DEFAULTS.replace("connection.bufferBytes=1048576", "connection.bufferBytes=16383"),
                DEFAULTS.replace("connection.bufferBytes=1048576", "connection.bufferBytes=67108865"),
                DEFAULTS.replace("connection.pollMillis=100", "connection.pollMillis=1001"),
                DEFAULTS.replace("connection.maxPollRecords=16", "connection.maxPollRecords=1025"),
                DEFAULTS.replace("runtime.rpc.connection.connectTimeoutMillis=1000\n", "")}) {
            assertThrows(RuntimeException.class, () -> QueryRuntimeOptions.parse(bad));
        }
    }

    /** 拒绝丢字段、重复/未知键、溢出、空白/符号别名及预算越界。 */
    @Test void rejectsAmbiguousOrUnboundedConfiguration() {
        for (String changed : new String[] {
                DEFAULTS + "runtime.rpc.maxInflight=64\n", DEFAULTS + "unexpected=1\n",
                DEFAULTS.replace("runtime.rpc.maxInflight=64\n", ""),
                DEFAULTS.replace("maxInflight=64", "maxInflight=0"),
                DEFAULTS.replace("requestTimeoutMillis=3000", "requestTimeoutMillis=300001"),
                DEFAULTS.replace("closeMillis=5000", "closeMillis=-1"),
                DEFAULTS.replace("drainMillis=5000", "drainMillis=99999999999999999"),
                DEFAULTS.replace("samplePerMille=1000", "samplePerMille=1001"),
                DEFAULTS.replace("retainedSpans=256", "retainedSpans=4097"),
                DEFAULTS.replace("enabled=false", "enabled=FALSE"),
                DEFAULTS.replace("maxInflight=64", "maxInflight=064"),
                DEFAULTS.replace("maxInflight=64", "maxInflight=+64")}) {
            assertThrows(RuntimeException.class, () -> QueryRuntimeOptions.parse(changed));
        }
        assertThrows(RuntimeException.class, () -> QueryRuntimeOptions.loadResource("/absent-runtime-options.properties"));
        assertThrows(RuntimeException.class, () -> QueryRuntimeOptions.loadResource("relative"));
        assertThrows(RuntimeException.class, () -> new QueryRuntimeOptions(1, 1, 1, 1, false, 0, 65_537, 1));
    }
}
