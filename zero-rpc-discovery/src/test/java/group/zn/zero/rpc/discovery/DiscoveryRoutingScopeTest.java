package group.zn.zero.rpc.discovery;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.discovery.InMemoryServiceDiscovery;
import group.zn.zero.discovery.ServiceInstance;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** 真实中立发现桥接的轮转、摘除和失败；不是外部Nacos通信验收。 @author zn */
class DiscoveryRoutingScopeTest {
    /** 交错服务各自均匀轮转；注销/故障后不能返回缓存端点。 */
    @Test void interleavedServicesAndRemovalUseCurrentDiscovery() {
        var discovery = new InMemoryServiceDiscovery();
        discovery.start();
        try {
            for (String name : new String[]{"a", "b"}) {
                discovery.register(instance(name, "p0", 1, 1));
                discovery.register(instance(name, "p1", 1, 1));
            }
            var resolver = new ServiceDiscoveryRpcServiceResolver(discovery, 2);
            var a = ServiceDiscoveryRpcServiceResolver.kafkaQuery("a", 1);
            var b = ServiceDiscoveryRpcServiceResolver.kafkaQuery("b", 1);
            for (int i = 0; i < 10; i++) {
                assertEquals("p" + i % 2, resolver.resolve(a).instance().instanceId());
                assertEquals("p" + i % 2, resolver.resolve(b).instance().instanceId());
            }
            discovery.unregister("a", "p0");
            assertEquals("p1", resolver.resolve(a).instance().instanceId());
            discovery.unregister("a", "p1");
            assertEquals(RpcErrorCode.SERVICE_NOT_FOUND, assertThrows(ZeroException.class, () -> resolver.resolve(a)).errorCode());
            discovery.register(new ServiceInstance("a", "bad", "127.0.0.1", 1, true, Map.of()));
            assertThrows(ZeroException.class, () -> resolver.resolve(a));
            assertEquals(1, resolver.rejectedInstances());
            discovery.stop();
            assertEquals(RpcErrorCode.SERVICE_NOT_FOUND, assertThrows(ZeroException.class, () -> resolver.resolve(b)).errorCode());
        } finally { discovery.stop(); }
    }

    /** 中立模型在发布/映射之前拒绝非有限权重和负载因子，零仍合法且不接默认流量。 */
    @Test void nonFiniteDiscoveryValuesAreRejectedBeforeRegistration() {
        for (double value : new double[]{Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY}) {
            assertThrows(IllegalArgumentException.class, () -> instance("a", "p", value, 1));
            assertThrows(IllegalArgumentException.class, () -> instance("a", "p", 1, value));
        }
        assertEquals(0, instance("a", "p", 0, 0).weight());
    }

    private static ServiceInstance instance(final String name, final String id, final double weight, final double load) {
        return new ServiceInstance(name, id, "127.0.0.1", 1, "DEFAULT_GROUP", "DEFAULT", true, true, true, weight, load,
                NacosRpcMetadataMapper.rpcProviderMetadata(name, 1, "kafka", "request." + name + id,
                        "group." + name + id, id, "1", "local", Map.of()));
    }
}
