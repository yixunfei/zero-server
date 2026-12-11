package group.zn.zero.ownership.rpc;

import group.zn.zero.ownership.InMemoryFencedStateStore;
import group.zn.zero.ownership.InMemoryOwnershipRouter;
import group.zn.zero.ownership.InMemoryOwnershipStore;
import group.zn.zero.ownership.OwnershipLease;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.ProcessIncarnation;
import group.zn.zero.ownership.StateVersion;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.discovery.RoundRobinRpcServiceResolver;
import group.zn.zero.rpc.discovery.RpcServiceInstance;
import group.zn.zero.rpc.discovery.RpcServiceQuery;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.List;
import java.util.Map;
import java.util.concurrent.Executor;

/** 无时序 sleep 的排队与所有权切换 fixture；只用于本地契约测试。 @author zn */
final class OwnerRpcFixture {
    /** 明确资源代际。 */
    final OwnershipResource resource = new OwnershipResource("document", "one", 1);
    /** 当前进程代际。 */
    final ProcessIncarnation process = new ProcessIncarnation("node-a", "boot-a");
    /** 确定性任务队列。 */
    final QueueExecutor queue = new QueueExecutor();
    /** 本地权威租约。 */
    final InMemoryOwnershipStore owners = new InMemoryOwnershipStore();
    /** 配套原子状态。 */
    final InMemoryFencedStateStore<String> states = new InMemoryFencedStateStore<>(owners);
    /** 本地路由快照，可刻意保留陈旧项。 */
    final InMemoryOwnershipRouter routes = new InMemoryOwnershipRouter();
    /** 正常租约。 */
    final OwnershipLease lease = owners.acquire(resource, process, Duration.ofMinutes(2));
    /** 受测接收器。 */
    final OwnerRpcReceiver receiver = new OwnerRpcReceiver(process, resource, "topic-a", owners, states,
            request -> true, queue, 2);

    OwnerRpcFixture() { routes.publish(lease, "topic-a"); }

    OwnedStateCommand command(final String id, final long version, final String value) {
        return new OwnedStateCommand(resource, id, new StateVersion(version), value);
    }

    RpcRequest request(final OwnershipLease token, final OwnedStateCommand command) {
        return new RpcRequest("call", "reply", OwnerRpcRouteResolver.SERVICE, OwnerRpcRouteResolver.METHOD,
                "trace", Instant.now().plusSeconds(30), RpcMode.REQUEST_RESPONSE, "topic-a", "group-a", "one",
                OwnerRpcCodec.encode(new OwnerRpcEnvelope(token, command)));
    }

    OwnerRpcRouteResolver resolver(final List<RpcServiceInstance> instances) {
        return new OwnerRpcRouteResolver(routes, new RoundRobinRpcServiceResolver(instances),
                RpcServiceQuery.of(OwnerRpcRouteResolver.SERVICE, 1).withTransport("kafka"));
    }

    static RpcServiceInstance instance(final String process, final String boot, final String topic) {
        return new RpcServiceInstance(OwnerRpcRouteResolver.SERVICE, 1, process, "kafka", topic, "group-a",
                "127.0.0.1", 1, "DEFAULT_GROUP", "DEFAULT", "default", true, true, 1,
                Map.of(OwnerRpcRouteResolver.INCARNATION, boot));
    }

    /** 单线程可控任务队列，不在调用线程内联执行。 */
    static final class QueueExecutor implements Executor {
        /** 等待执行的任务；测试单线程使用。 */
        final ArrayDeque<Runnable> tasks = new ArrayDeque<>();
        /** 接受并排队，不执行。 */
        @Override public void execute(final Runnable task) { tasks.add(task); }
        void run() { while (!tasks.isEmpty()) tasks.remove().run(); }
    }
}
