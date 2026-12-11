package group.zn.zero.data.mongo;

import static java.util.concurrent.TimeUnit.MILLISECONDS;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.time.Duration;
import org.junit.jupiter.api.Test;

/** 新增有界工厂不改变旧调用方；纯配置测试不取得连接。 @author zn */
class MongoBoundedClientSettingsTest {
    /** URI 可选认证/TLS/拓扑保留，较宽松资源值与重试被显式预算覆盖。 */
    @Test
    void shouldBoundPoolAndOperationAndDisableBothRetries() {
        var input = new MongoDriverSettings("mongodb://user:canary-pass@mongo.example:27018/db"
                + "?tls=true&replicaSet=rs0&w=majority&maxPoolSize=99&minPoolSize=12"
                + "&waitQueueTimeoutMS=9000&timeoutMS=9000&retryReads=true&retryWrites=true", "db");
        var settings = new MongoDataAdapter().createBoundedClientSettings(input, Duration.ofMillis(1250), 8);
        assertEquals(1250, settings.getTimeout(MILLISECONDS));
        assertEquals(1250, settings.getClusterSettings().getServerSelectionTimeout(MILLISECONDS));
        assertEquals(1250, settings.getSocketSettings().getReadTimeout(MILLISECONDS));
        assertEquals(1250, settings.getSocketSettings().getConnectTimeout(MILLISECONDS));
        var pool = settings.getConnectionPoolSettings();
        assertEquals(8, pool.getMaxSize());
        assertEquals(0, pool.getMinSize());
        assertEquals(2, pool.getMaxConnecting());
        assertEquals(1250, pool.getMaxWaitTime(MILLISECONDS));
        assertFalse(settings.getRetryReads());
        assertFalse(settings.getRetryWrites());
        assertEquals("user", settings.getCredential().getUserName());
        assertTrue(settings.getSslSettings().isEnabled());
        assertEquals("majority", settings.getWriteConcern().getWString());
        assertEquals("rs0", settings.getClusterSettings().getRequiredReplicaSetName());
    }

    /** 不确认写不能满足 CAS/未知结果契约，非法资源参数在创建 client 前拒绝。 */
    @Test
    void shouldRejectUnsafeOrUnboundedParametersWithoutConnecting() {
        var adapter = new MongoDataAdapter();
        var ordinary = new MongoDriverSettings("mongodb://mongo.example/db", "db");
        for (int maximum : new int[] {0, -1, 1025}) {
            assertThrows(IllegalArgumentException.class,
                    () -> adapter.createBoundedClientSettings(ordinary, Duration.ofSeconds(2), maximum));
        }
        assertThrows(IllegalArgumentException.class, () -> adapter.createBoundedClientSettings(
                new MongoDriverSettings("mongodb://mongo.example/db?w=0", "db"), Duration.ofSeconds(2), 8));
        assertThrows(IllegalArgumentException.class,
                () -> adapter.createBoundedClientSettings(ordinary, Duration.ZERO, 8));
        assertThrows(NullPointerException.class,
                () -> adapter.createBoundedClientSettings(null, Duration.ofSeconds(2), 8));
        assertThrows(NullPointerException.class,
                () -> adapter.createBoundedClientSettings(ordinary, null, 8));
    }

    /** 极小正数仍为一毫秒，单连接池只并发创建一个连接。 */
    @Test
    void shouldClampNativePrecisionAndKeepLegacyFactoryPolicy() {
        var input = new MongoDriverSettings("mongodb://mongo.example/db?retryWrites=true&maxPoolSize=17", "db");
        var adapter = new MongoDataAdapter();
        var bounded = adapter.createBoundedClientSettings(input, Duration.ofNanos(1), 1);
        assertEquals(1, bounded.getTimeout(MILLISECONDS));
        assertEquals(1, bounded.getConnectionPoolSettings().getMaxConnecting());
        var legacy = adapter.createClientSettings(input, Duration.ofSeconds(2));
        assertTrue(legacy.getRetryWrites());
        assertEquals(17, legacy.getConnectionPoolSettings().getMaxSize());
    }
}
