package group.zn.zero.rpc.discovery;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** 不同服务交错请求不能占用彼此的轮询位置；非法元数据在资源前拒绝。 @author zn */
class RoutingScopeTest {
    /** 两个双实例服务交替调用仍须分别轮转。 */
    @Test void interleavedServicesRotateIndependently() {
        var resolver = new RoundRobinRpcServiceResolver(List.of(
                instance("a", "a1", 1), instance("a", "a2", 1),
                instance("b", "b1", 1), instance("b", "b2", 1)));
        var a = RpcServiceQuery.of("a", 1);
        var b = RpcServiceQuery.of("b", 1);
        assertEquals("a1", resolver.resolve(a).instance().instanceId());
        assertEquals("b1", resolver.resolve(b).instance().instanceId());
        assertEquals("a2", resolver.resolve(a).instance().instanceId());
        assertEquals("b2", resolver.resolve(b).instance().instanceId());
    }

    /** NaN和无穷不是合法的非负负载权重。 */
    @Test void rejectsNonFiniteWeight() {
        for (double weight : new double[]{Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY}) {
            assertThrows(IllegalArgumentException.class, () -> instance("a", "a1", weight));
        }
    }

    private static RpcServiceInstance instance(final String service, final String id, final double weight) {
        return new RpcServiceInstance(service, 1, id, "kafka", "request." + id, "group." + id,
                "127.0.0.1", 0, "DEFAULT_GROUP", "DEFAULT", "local", true, true, weight, Map.of());
    }
}
