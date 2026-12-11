package group.zn.zero.rpc.discovery;

import group.zn.zero.core.error.ZeroException;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Objects;
import java.util.concurrent.atomic.AtomicReference;

/**
 * 基于本地不可变快照的 RPC round-robin 服务解析器。
 *
 * <p>该实现用于本地测试、服务发现 adapter 桥接和最小生产路由。它不创建线程，不直接订阅注册中心，
 * 调用方需要在服务发现快照变化时显式替换实例列表。
 *
 * @author zn
 */
public final class RoundRobinRpcServiceResolver implements RpcServiceResolver {

    /**
     * 当前实例快照。
     */
    private final AtomicReference<List<RpcServiceInstance>> instances = new AtomicReference<>(List.of());

    /**
     * 按查询范围隔离且有界的轮询位置，不缓存端点。
     */
    private final RoundRobinRpcSelector selector;

    /**
     * 创建空 resolver。
     */
    public RoundRobinRpcServiceResolver() {
        this(List.of());
    }

    /**
     * 创建带初始实例列表的 resolver。
     *
     * @param instances 初始实例列表；不可为空。
     */
    public RoundRobinRpcServiceResolver(final List<RpcServiceInstance> instances) {
        this(instances, RoundRobinRpcSelector.DEFAULT_TRACKED_QUERIES);
    }

    /**
     * 指定高级查询位置保留预算；构造无IO，冷查询淘汰后允许从头轮转。
     * @param instances 初始实例列表，拷贝后不可变。
     * @param maxTrackedQueries 最多保留的查询位置，1..65536。
     */
    public RoundRobinRpcServiceResolver(final List<RpcServiceInstance> instances, final int maxTrackedQueries) {
        selector = new RoundRobinRpcSelector(maxTrackedQueries);
        replaceInstances(instances);
    }

    /**
     * 替换全部实例快照。
     *
     * @param newInstances 新实例列表；不可为空。
     */
    public void replaceInstances(final List<RpcServiceInstance> newInstances) {
        List<RpcServiceInstance> copied = new ArrayList<>(Objects.requireNonNull(newInstances, "newInstances"));
        copied.sort(Comparator.comparing(RpcServiceInstance::instanceId));
        instances.set(List.copyOf(copied));
    }

    /**
     * 追加或替换指定查询范围内的实例快照。
     *
     * @param snapshot 服务实例快照；不可为空。
     */
    public void replaceSnapshot(final RpcServiceSnapshot snapshot) {
        RpcServiceSnapshot current = Objects.requireNonNull(snapshot, "snapshot");
        instances.updateAndGet(previous -> {
        List<RpcServiceInstance> copied = new ArrayList<>(previous.stream()
                .filter(instance -> !sameScope(instance, current.query()))
                .toList());
        copied.addAll(current.instances());
        copied.sort(Comparator.comparing(RpcServiceInstance::instanceId));
        return List.copyOf(copied);
        });
    }

    /**
     * 解析并选择一个 RPC 服务实例。
     *
     * @param query 查询条件；不可为空。
     * @return 选择结果；不可为空；线程安全。
     * @throws ZeroException 无可用实例时抛出，绑定 `RpcErrorCode.SERVICE_NOT_FOUND`。
     */
    @Override
    public RpcServiceSelection resolve(final RpcServiceQuery query) {
        return selector.select(snapshot(query));
    }

    /**
     * 返回当前查询对应的实例快照。
     *
     * @param query 查询条件；不可为空。
     * @return 快照；不可为空；实例列表不可变、有序、可能为空、线程安全。
     */
    @Override
    public RpcServiceSnapshot snapshot(final RpcServiceQuery query) {
        RpcServiceQuery current = Objects.requireNonNull(query, "query");
        // Snapshot owns filtering and sorting; capture once without an intermediate copy.
        return RpcServiceSnapshot.now(current, instances.get());
    }

    private boolean sameScope(final RpcServiceInstance instance, final RpcServiceQuery query) {
        if (!instance.serviceName().equals(query.serviceName()) || instance.serviceVersion() != query.serviceVersion()) {
            return false;
        }
        // 清理时必须精确匹配 transport：query 不指定 transport 时不同 transport 的实例不属于同一 scope。
        if (!instance.transport().equals(query.transport())) {
            return false;
        }
        if (!instance.groupName().equals(query.groupName())) {
            return false;
        }
        return query.clusterName().isBlank() || instance.clusterName().equals(query.clusterName());
    }
}
