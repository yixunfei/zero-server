package group.zn.zero.discovery.nacos;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.discovery.DiscoveryErrorCode;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** 验证生成配置在取得资源前严格拒绝，并验证SDK真实属性契约。 @author zn */
class NacosDiscoveryTuningTest {
    private static final String VALID = "runtime.discovery.requestTimeoutMillis=1237\n"
            + "runtime.discovery.notificationCapacity=7\n";

    @Test void acceptsCompleteSnapshotAndBounds() {
        assertEquals(new NacosDiscoveryTuning(1237, 7), NacosDiscoveryTuning.parse(VALID));
        assertEquals(new NacosDiscoveryTuning(1237, 7), NacosDiscoveryTuning.loadResource("/discovery-tuning-test.properties"));
        assertEquals(new NacosDiscoveryTuning(3000, 1024), NacosDiscoveryTuning.defaults());
        assertEquals(1, new NacosDiscoveryTuning(1, 1).notificationCapacity());
        assertEquals(300_000, new NacosDiscoveryTuning(300_000, 65_536).requestTimeoutMillis());
    }

    @Test void rejectsIncompleteAmbiguousAndUnboundedInputWithoutLeakingIt() {
        String[] invalid = {"", VALID + "secret=private-marker\n", VALID + "runtime.discovery.notificationCapacity=1\n",
                VALID.replace("1237", "0"), VALID.replace("1237", "300001"), VALID.replace("1237", "+1"),
                VALID.replace("1237", "01"), VALID.replace("1237", "9999999"), VALID.replace("=7", "=65537"),
                VALID.replace("=7", "=0"), VALID.replace("=7", "=-1"), "x".repeat(4097), "x=\\uQQQQ"};
        for (String input : invalid) {
            ZeroException failure = assertThrows(ZeroException.class, () -> NacosDiscoveryTuning.parse(input));
            assertEquals(DiscoveryErrorCode.NACOS_CONFIGURATION_ERROR, failure.errorCode());
            assertFalse(failure.toString().contains("private-marker"));
        }
        assertThrows(ZeroException.class, () -> NacosDiscoveryTuning.parse(null));
        assertThrows(ZeroException.class, () -> new NacosDiscoveryTuning(-1, 1));
    }

    @Test void missingInvalidAndOversizeResourcesFailClosed() {
        assertThrows(ZeroException.class, () -> NacosDiscoveryTuning.loadResource(null));
        assertThrows(ZeroException.class, () -> NacosDiscoveryTuning.loadResource("relative"));
        assertThrows(ZeroException.class, () -> NacosDiscoveryTuning.loadResource("/missing-tuning"));
        assertThrows(ZeroException.class, () -> NacosDiscoveryTuning.loadResource(
                "/group/zn/zero/discovery/nacos/NacosDiscoveryAdapter.class"));
    }

    @Test void cannotEnableHiddenSdkRequestRetries() {
        for (String value : new String[] {"1", "3", "-1", "00", "private-marker"}) {
            var failure = assertThrows(ZeroException.class, () -> settings(value));
            assertEquals(DiscoveryErrorCode.NACOS_CONFIGURATION_ERROR, failure.errorCode());
            assertFalse(failure.toString().contains("private-marker"));
        }
        assertEquals(0, com.alibaba.nacos.common.remote.client.RpcClientConfigFactory.getInstance()
                .createGrpcClientConfig(settings("0").toProperties(), Map.of()).retryTimes());
    }

    private static NacosDiscoverySettings settings(final String retries) {
        return new NacosDiscoverySettings("127.0.0.1:8848", "public", "", "", "", "", "DEFAULT_GROUP", "DEFAULT",
                1237, false, NacosHealthUpdateMode.REREGISTER, Map.of("nacos.remote.client.grpc.retry.times", retries));
    }
}
