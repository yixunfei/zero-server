package group.zn.zero.ownership.rpc;

import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.OwnershipException;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.ProcessIncarnation;
import group.zn.zero.ownership.InMemoryOwnershipRouter;
import group.zn.zero.ownership.InMemoryOwnershipStore;
import group.zn.zero.rpc.discovery.RpcServiceQuery;
import java.time.Duration;
import java.util.Set;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 自定义服务端点的精确规则；内存契约验证，不冒充真实Kafka/PG运行。 @author zn */
class ServiceOwnerRouteTest {
    /** 测试项目范围与稳定ID，启动代际固定仅用于可复现断言。 */
    private static final String NAMESPACE = "zero.service.qa";
    private static final String SERVICE = "service.authority_1";
    private static final ProcessIncarnation PROCESS = new ProcessIncarnation("process.main_1", "a".repeat(32));

    /** 解析只读取权威资源，服务名与物理进程身份各自保留，不借用旧样本服务名。 */
    @Test void routesOnlyBoundServiceProcessAndOriginalEpoch() {
        var owners = new InMemoryOwnershipStore();
        var router = new InMemoryOwnershipRouter();
        var resource = new OwnershipResource("service-state", "data.state1", 1);
        var lease = owners.acquire(resource, PROCESS, Duration.ofSeconds(30));
        var endpoint = StaticOwnerRpcRoutes.serviceEndpoint(NAMESPACE, SERVICE, PROCESS);
        router.publish(lease, endpoint.requestTopic());
        var query = RpcServiceQuery.of(SERVICE, 1).withTransport("kafka").withGroupName(NAMESPACE);
        var resolver = StaticOwnerRpcRoutes.forService(router, query, NAMESPACE, Set.of(PROCESS.processId()));
        var target = resolver.resolve(resource);
        assertEquals(lease, target.lease());
        assertEquals(SERVICE, target.provider().serviceName());
        assertEquals(PROCESS.processId(), target.provider().instanceId());
        assertEquals(endpoint.consumerGroup(), target.provider().consumerGroup());
        assertEquals(OwnershipErrorCode.ROUTE_UNAVAILABLE, assertThrows(OwnershipException.class,
                () -> StaticOwnerRpcRoutes.forService(router, query, NAMESPACE, Set.of("process.other"))
                        .resolve(resource)).errorCode());
        assertEquals(OwnershipErrorCode.ROUTE_UNAVAILABLE, assertThrows(OwnershipException.class,
                () -> StaticOwnerRpcRoutes.forService(router, RpcServiceQuery.of("service.other", 1).withTransport("kafka"),
                        NAMESPACE, Set.of(PROCESS.processId())).resolve(resource)).errorCode());
        router.publish(lease, "wrong.request");
        assertEquals(OwnershipErrorCode.ROUTE_UNAVAILABLE,
                assertThrows(OwnershipException.class, () -> resolver.resolve(resource)).errorCode());
        router.withdraw(lease);
        assertEquals(OwnershipErrorCode.NO_OWNER,
                assertThrows(OwnershipException.class, () -> resolver.resolve(resource)).errorCode());
    }

    /** 服务、进程、代际或项目不同即得到不同独占地址；最长稳定ID也不超过Kafka上限。 */
    @Test void namesAreBoundedUnambiguousAndStableAcrossCallers() {
        var endpoint = StaticOwnerRpcRoutes.serviceEndpoint(NAMESPACE, SERVICE, PROCESS);
        assertEquals(endpoint, StaticOwnerRpcRoutes.serviceEndpoint(NAMESPACE, SERVICE, PROCESS));
        assertNotEquals(endpoint, StaticOwnerRpcRoutes.serviceEndpoint(NAMESPACE, "service.other", PROCESS));
        assertNotEquals(endpoint, StaticOwnerRpcRoutes.serviceEndpoint(NAMESPACE, SERVICE,
                new ProcessIncarnation("process.other", PROCESS.incarnationId())));
        assertNotEquals(endpoint, StaticOwnerRpcRoutes.serviceEndpoint(NAMESPACE, SERVICE,
                new ProcessIncarnation(PROCESS.processId(), "b".repeat(32))));
        assertNotEquals(endpoint, StaticOwnerRpcRoutes.serviceEndpoint("other", SERVICE, PROCESS));
        assertNotEquals(StaticOwnerRpcRoutes.serviceEndpoint(NAMESPACE, "ab", new ProcessIncarnation("c", "a".repeat(32))),
                StaticOwnerRpcRoutes.serviceEndpoint(NAMESPACE, "a", new ProcessIncarnation("bc", "a".repeat(32))));
        var longest = StaticOwnerRpcRoutes.serviceEndpoint("n".repeat(80), "s".repeat(96),
                new ProcessIncarnation("p".repeat(96), "a".repeat(32)));
        assertTrue(longest.requestTopic().length() <= 192);
        assertTrue(longest.consumerGroup().length() <= 192);
        assertThrows(IllegalArgumentException.class, () -> StaticOwnerRpcRoutes.serviceEndpoint(NAMESPACE, "s".repeat(97), PROCESS));
        assertThrows(IllegalArgumentException.class, () -> StaticOwnerRpcRoutes.serviceEndpoint(NAMESPACE, "bad/service", PROCESS));
        assertThrows(IllegalArgumentException.class, () -> StaticOwnerRpcRoutes.serviceEndpoint(NAMESPACE, SERVICE,
                new ProcessIncarnation(PROCESS.processId(), "not-a-boot")));
    }

    /** 新入口仍要求健康Kafka v1，旧入口仍严格限定原协议；不为自定义放宽原契约。 */
    @Test void invalidContractsAndLegacyNamesAreRejectedBeforeIo() {
        var router = new InMemoryOwnershipRouter();
        var query = RpcServiceQuery.of(SERVICE, 1).withTransport("kafka");
        assertThrows(IllegalArgumentException.class, () -> StaticOwnerRpcRoutes.create(router, query, "qa", Set.of("node")));
        assertThrows(IllegalArgumentException.class, () -> StaticOwnerRpcRoutes.forService(router,
                query.withHealthyOnly(false), NAMESPACE, Set.of(PROCESS.processId())));
        assertThrows(IllegalArgumentException.class, () -> StaticOwnerRpcRoutes.forService(router,
                query.withTransport("tcp"), NAMESPACE, Set.of(PROCESS.processId())));
        assertThrows(IllegalArgumentException.class, () -> StaticOwnerRpcRoutes.forService(router,
                RpcServiceQuery.of(SERVICE, 2).withTransport("kafka"), NAMESPACE, Set.of(PROCESS.processId())));
        assertThrows(IllegalArgumentException.class, () -> StaticOwnerRpcRoutes.forService(router, query, NAMESPACE, Set.of()));
        assertThrows(IllegalArgumentException.class, () -> StaticOwnerRpcRoutes.forService(router, query, NAMESPACE, Set.of("invalid/process")));
    }
}
