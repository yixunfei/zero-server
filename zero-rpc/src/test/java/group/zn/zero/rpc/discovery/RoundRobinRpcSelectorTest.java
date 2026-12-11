package group.zn.zero.rpc.discovery;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import group.zn.zero.core.error.ZeroException;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicIntegerArray;
import org.junit.jupiter.api.Test;

/** 查询范围隔离、并发和有界位置生命周期；不将轮询误称owner亲和。 @author zn */
class RoundRobinRpcSelectorTest {
    /** 完整范围各自轮转；缓存淘汰只丢位置，摘除候选不回退旧端点。 */
    @Test void scopesEvictWithoutCachingEndpoints() {
        var selector = new RoundRobinRpcSelector(2);
        var a = snapshot("a", 1, "g", "c");
        var b = snapshot("a", 2, "g", "c");
        var c = snapshot("a", 1, "other", "c");
        assertEquals("p0", selector.select(a).instance().instanceId());
        assertEquals("p0", selector.select(b).instance().instanceId());
        assertEquals("p1", selector.select(a).instance().instanceId());
        assertEquals("p0", selector.select(c).instance().instanceId());
        assertEquals(2, selector.trackedQueries());
        assertEquals("p0", selector.select(b).instance().instanceId());
        var empty = RpcServiceSnapshot.now(b.query(), List.of());
        assertThrows(ZeroException.class, () -> selector.select(empty));
        var remaining = RpcServiceSnapshot.now(b.query(), List.of(b.instances().get(1)));
        assertEquals("p1", selector.select(remaining).instance().instanceId());
        var cluster = snapshot("a", 1, "g", "other");
        assertEquals("p0", selector.select(cluster).instance().instanceId());
        assertEquals(2, selector.trackedQueries());
        assertThrows(IllegalArgumentException.class, () -> new RoundRobinRpcSelector(0));
        assertThrows(IllegalArgumentException.class, () -> new RoundRobinRpcSelector(65_537));
    }

    /** 并发位置分配有序且有界；不延长原有3秒类测试等待。 */
    @Test void concurrentCallsBalanceOneScope() throws Exception {
        var selector = new RoundRobinRpcSelector();
        var snapshot = snapshot("a", 1, "g", "c");
        var counts = new AtomicIntegerArray(2);
        var futures = new java.util.ArrayList<CompletableFuture<Void>>();
        for (int worker = 0; worker < 4; worker++) {
            var done = new CompletableFuture<Void>();
            futures.add(done);
            Thread.ofVirtual().start(() -> {
                try {
                    for (int i = 0; i < 100; i++) {
                        counts.incrementAndGet(selector.select(snapshot).instance().instanceId().equals("p0") ? 0 : 1);
                    }
                    done.complete(null);
                } catch (Throwable failure) { done.completeExceptionally(failure); }
            });
        }
        CompletableFuture.allOf(futures.toArray(CompletableFuture<?>[]::new)).get(3, TimeUnit.SECONDS);
        assertEquals(200, counts.get(0));
        assertEquals(200, counts.get(1));
        assertEquals(1, selector.trackedQueries());
    }

    private static RpcServiceSnapshot snapshot(final String service, final int version, final String group, final String cluster) {
        var query = RpcServiceQuery.of(service, version).withTransport("kafka").withGroupName(group).withClusterName(cluster);
        return RpcServiceSnapshot.now(query, List.of(instance(query, "p0"), instance(query, "p1")));
    }

    private static RpcServiceInstance instance(final RpcServiceQuery query, final String id) {
        return new RpcServiceInstance(query.serviceName(), query.serviceVersion(), id, query.transport(), "request." + id,
                "group." + id, "127.0.0.1", 0, query.groupName(), query.clusterName(), "local", true, true, 1, Map.of());
    }
}
