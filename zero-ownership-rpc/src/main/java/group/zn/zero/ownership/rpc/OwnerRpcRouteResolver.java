package group.zn.zero.ownership.rpc;

import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.OwnershipException;
import group.zn.zero.ownership.OwnershipLease;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.OwnershipRouter;
import group.zn.zero.ownership.OwnershipRoute;
import group.zn.zero.rpc.discovery.RpcServiceInstance;
import group.zn.zero.rpc.discovery.RpcServiceQuery;
import group.zn.zero.rpc.discovery.RpcServiceResolver;
import java.util.Objects;
import java.util.List;
import java.util.function.Function;

/** 权威 owner 到精确 provider 的桥接；绝不调用轮询 resolve。 @author zn */
public final class OwnerRpcRouteResolver {
    /** 独立服务契约名。 */
    public static final String SERVICE = "zero.owned-state";
    /** 持久状态提交方法。 */
    public static final String METHOD = "commit";
    /** Provider 的进程代际元数据，重启必须变化。 */
    public static final String INCARNATION = "zero.owner.incarnation";
    /** 权威路由端口。 */
    private final OwnershipRouter owners;
    /** 静态快照或动态发现端口。 */
    private final Function<OwnershipRoute, List<RpcServiceInstance>> directory;
    /** 固定服务范围。 */
    private final RpcServiceQuery query;

    /** 注入线程安全端口；构造无 IO；查询必须限定本契约、版本 1 和 kafka。 */
    public OwnerRpcRouteResolver(final OwnershipRouter owners, final RpcServiceResolver services,
            final RpcServiceQuery query) {
        this(owners, query, route -> Objects.requireNonNull(services).snapshot(query).instances());
        Objects.requireNonNull(services);
    }

    OwnerRpcRouteResolver(final OwnershipRouter owners, final RpcServiceQuery query,
            final Function<OwnershipRoute, List<RpcServiceInstance>> directory) {
        this(owners, query, directory, SERVICE);
    }

    /** 仅由经过边界校验的服务端点规则构建；精确匹配算法与旧契约相同。 */
    OwnerRpcRouteResolver(final OwnershipRouter owners, final RpcServiceQuery query,
            final Function<OwnershipRoute, List<RpcServiceInstance>> directory, final String service) {
        this.owners = Objects.requireNonNull(owners, "owners");
        this.directory = Objects.requireNonNull(directory, "directory");
        this.query = Objects.requireNonNull(query, "query");
        if (!Objects.requireNonNull(service).equals(query.serviceName()) || query.serviceVersion() != 1
                || !"kafka".equals(query.transport()) || !query.healthyOnly()) {
            throw new IllegalArgumentException("owner query must match its healthy kafka v1 contract");
        }
    }

    /**
     * 查询并精确匹配资源 owner/进程代际和独占 topic；依赖调用可能阻塞，只能在受管 IO 域执行。
     * @param resource 完整资源身份；不可空。
     * @return 不可变路由，线程安全；不发布或修改 ownership。
     * @throws OwnershipException 无 owner、路由缺失/重复/共享 topic 时抛出；依赖故障原样传播。
     */
    public Target resolve(final OwnershipResource resource) {
        var route = owners.resolve(Objects.requireNonNull(resource)).orElseThrow(
                () -> new OwnershipException(OwnershipErrorCode.NO_OWNER, "resource has no route"));
        if (!route.resource().equals(resource)) throw unavailable();
        var instances = directory.apply(route);
        var matches = instances.stream().filter(instance -> instance.matches(query)
                && instance.instanceId().equals(route.owner().processId())
                && route.owner().incarnationId().equals(instance.attributes().get(INCARNATION))).toList();
        if (matches.size() != 1) throw unavailable();
        var selected = matches.getFirst();
        if (selected.requestTopic().isBlank() || selected.consumerGroup().isBlank()
                || !route.endpoint().equals(selected.requestTopic())
                || instances.stream().filter(i -> i.requestTopic().equals(selected.requestTopic())).count() != 1) {
            throw unavailable();
        }
        return new Target(new OwnershipLease(resource, route.owner(), route.epoch(), route.expiresAt()), selected);
    }

    private static OwnershipException unavailable() {
        return new OwnershipException(OwnershipErrorCode.ROUTE_UNAVAILABLE, "owner endpoint is unavailable or ambiguous");
    }

    /** 仅用于一次调用的身份快照；不是可绕过接收/存储 fence 的授权。 */
    public record Target(OwnershipLease lease, RpcServiceInstance provider) {
        /** 校验非空；无 IO、无变更。 */
        public Target { Objects.requireNonNull(lease); Objects.requireNonNull(provider); }
    }
}
