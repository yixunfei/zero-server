package group.zn.zero.ownership.rpc;

import group.zn.zero.ownership.OwnershipRouter;
import group.zn.zero.ownership.ProcessIncarnation;
import group.zn.zero.rpc.discovery.RpcServiceInstance;
import group.zn.zero.rpc.discovery.RpcServiceQuery;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;

/** 静态进程白名单及独占 topic 规则；incarnation 只取自权威路由，不保存在配置中。 @author zn */
public final class StaticOwnerRpcRoutes {
    private StaticOwnerRpcRoutes() { }

    /**
     * 创建静态规则解析器，构造无 IO；运行时仍查询权威 ownership。
     * @param owners 权威路由端口；不可空。
     * @param query 服务范围；必须为健康 kafka owned-state v1。
     * @param namespace 仅字母、数字、点、横线的 topic 前缀，最长 80。
     * @param processes 有限白名单，元素仅字母数字与横线，最长 32；拷贝为不可变无序集合。
     * @return 线程安全解析器；不允许未配置进程，无降级或缓存写 owner。
     */
    public static OwnerRpcRouteResolver create(final OwnershipRouter owners, final RpcServiceQuery query,
            final String namespace, final Set<String> processes) {
        validate(namespace, "[a-zA-Z0-9.-]{1,80}");
        Set<String> allowed = Set.copyOf(Objects.requireNonNull(processes));
        if (allowed.isEmpty()) throw new IllegalArgumentException("empty owner process whitelist");
        allowed.forEach(process -> validate(process, "[a-zA-Z0-9-]{1,32}"));
        return new OwnerRpcRouteResolver(owners, query, route -> {
            if (!allowed.contains(route.owner().processId())) return List.of();
            String boot = route.owner().incarnationId();
            validate(boot, "[a-f0-9]{32}");
            String suffix = route.owner().processId() + "." + boot;
            return List.of(new RpcServiceInstance(OwnerRpcRouteResolver.SERVICE, 1, route.owner().processId(),
                    "kafka", namespace + ".request." + suffix, namespace + ".group." + suffix,
                    "127.0.0.1", 0, query.groupName(), query.clusterName(), "local", true, true, 1,
                    Map.of(OwnerRpcRouteResolver.INCARNATION, boot)));
        });
    }

    /**
     * 自定义服务的精确实例规则；与旧owned-state协议隔离，构造不执行IO。
     * @param owners 权威路由，只借用，不取得租约。
     * @param query 已选服务名、v1、健康Kafka查询；分组/集群保持原范围。
     * @param namespace 项目范围前缀，最长80，规则与旧接口一致。
     * @param processes 物理进程稳定ID白名单，1..128个，不能使用服务ID代替物理进程。
     * @return 线程安全解析器；缺失/错端点/未知进程直接拒绝，无轮询或回退。
     */
    public static OwnerRpcRouteResolver forService(final OwnershipRouter owners, final RpcServiceQuery query,
            final String namespace, final Set<String> processes) {
        Objects.requireNonNull(query, "query");
        validate(namespace, "[a-zA-Z0-9.-]{1,80}");
        validateId(query.serviceName());
        Set<String> allowed = Set.copyOf(Objects.requireNonNull(processes));
        if (allowed.isEmpty() || allowed.size() > 128) throw new IllegalArgumentException("invalid service process whitelist");
        allowed.forEach(StaticOwnerRpcRoutes::validateId);
        return new OwnerRpcRouteResolver(owners, query, route -> {
            if (!allowed.contains(route.owner().processId())) return List.of();
            var endpoint = serviceEndpoint(namespace, query.serviceName(), route.owner());
            return List.of(new RpcServiceInstance(query.serviceName(), 1, route.owner().processId(),
                    "kafka", endpoint.requestTopic(), endpoint.consumerGroup(), "127.0.0.1", 0,
                    query.groupName(), query.clusterName(), "local", true, true, 1,
                    Map.of(OwnerRpcRouteResolver.INCARNATION, route.owner().incarnationId())));
        }, query.serviceName());
    }

    /**
     * 计算同一服务/物理进程/启动代际的唯一端点；无IO、不截断稳定ID、不改变租约。
     * @param namespace 项目前缀，最长80。
     * @param service 服务稳定ID，字母开头、字母数字点横线下划线，最长96。
     * @param process 物理进程ID同服务ID约束；启动代际为32位小写十六进制，重启必须重新生成。
     * @return 不可变端点，topic和group最长192字符；摘要不替代接收/存储端fence校验。
     */
    public static Endpoint serviceEndpoint(final String namespace, final String service, final ProcessIncarnation process) {
        validate(namespace, "[a-zA-Z0-9.-]{1,80}");
        validateId(service); Objects.requireNonNull(process, "process"); validateId(process.processId());
        validate(process.incarnationId(), "[a-f0-9]{32}");
        try {
            var digest = java.security.MessageDigest.getInstance("SHA-256");
            // 长度定界避免service/process拼接歧义；ASCII校验使字符长度等于UTF-8字节长度。
            String identity = service.length() + ":" + service + process.processId().length() + ":" + process.processId();
            String suffix = java.util.HexFormat.of().formatHex(digest.digest(identity.getBytes(java.nio.charset.StandardCharsets.UTF_8)))
                    + "." + process.incarnationId();
            return new Endpoint(namespace + ".owner.request." + suffix, namespace + ".owner.group." + suffix);
        } catch (java.security.NoSuchAlgorithmException impossible) {
            throw new IllegalStateException("SHA-256 unavailable", impossible);
        }
    }

    /** 规则计算所得不可变精确地址；不携带凭据，也不表示端点已经就绪。 */
    public record Endpoint(String requestTopic, String consumerGroup) {
        /** 拒绝空和越界地址；记录构造本身不授权注册或发布。 */
        public Endpoint {
            validate(requestTopic, "[a-zA-Z0-9.-]{1,249}");
            validate(consumerGroup, "[a-zA-Z0-9.-]{1,249}");
        }
    }

    private static void validateId(final String value) { validate(value, "[a-zA-Z][a-zA-Z0-9_.-]{0,95}"); }

    private static void validate(final String value, final String pattern) {
        if (value == null || !value.matches(pattern)) throw new IllegalArgumentException("invalid static owner endpoint rule");
    }
}
