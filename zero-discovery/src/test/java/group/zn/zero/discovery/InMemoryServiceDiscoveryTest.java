package group.zn.zero.discovery;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** 验证内存注册表标识、摘除和分集群快照。 @author zn */
class InMemoryServiceDiscoveryTest {
    /** 同一实例改变集群时，两个集群都收到各自当前的完整快照。 */
    @Test void movingInstanceNotifiesOldAndNewCluster() {
        var registry = new InMemoryServiceDiscovery();
        registry.start();
        try {
            var old = new ArrayList<ServiceEvent>();
            var next = new ArrayList<ServiceEvent>();
            registry.subscribe(query("old"), old::add);
            registry.subscribe(query("next"), next::add);
            registry.register(instance("g", "id", "old"));
            var moved = instance("g", "id", "next");
            registry.register(moved);
            assertEquals(2, old.size());
            assertTrue(old.getLast().instances().isEmpty());
            assertEquals(List.of(moved), next.getLast().instances());
        } finally { registry.stop(); }
    }

    /** 分组和实例字段独立匹配，注销最后一个实例后同时释放服务名。 */
    @Test void instanceKeysRetainFieldBoundariesAndEmptyServicesAreReleased() {
        var registry = new InMemoryServiceDiscovery();
        registry.start();
        try {
            var left = instance("a", "b\0c", "cluster");
            var right = instance("a\0b", "c", "cluster");
            registry.register(left);
            registry.register(right);
            registry.unregister(left.serviceName(), left.groupName(), left.instanceId());
            assertEquals(List.of(right), registry.snapshot().get("s"));
            registry.unregister(right.serviceName(), right.groupName(), right.instanceId());
            assertTrue(registry.snapshot().isEmpty());
        } finally { registry.stop(); }
    }

    private static ServiceQuery query(final String cluster) {
        return new ServiceQuery("s", "g", List.of(cluster), false, false);
    }

    private static ServiceInstance instance(final String group, final String id, final String cluster) {
        return new ServiceInstance("s", id, "localhost", 1, group, cluster, true, true, true, 1, 1, Map.of());
    }
}
