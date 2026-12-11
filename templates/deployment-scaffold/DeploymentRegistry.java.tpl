package __PACKAGE__;

import java.util.HashMap;
import java.util.Map;

/**
 * 中心角色的有界本地注册状态。外部 discovery/ownership adapter 必须提供相应持久化与 fencing。
 * 本类不声称实现自动故障接管；同步方法只做内存操作，不执行网络 IO。
 * @author zn
 */
public final class DeploymentRegistry {
    /** 不可变部署约束。 */
    private final DeploymentTopology topology;
    /** 逻辑节点 ID 到 incarnation，受实例锁保护。 */
    private final Map<String, String> nodes = new HashMap<>();

    /** @param topology 已校验拓扑；构造无副作用。 */
    public DeploymentRegistry(final DeploymentTopology topology) { this.topology = java.util.Objects.requireNonNull(topology); }

    /** 认证由调用 adapter 完成；校验逻辑角色及非空 incarnation 后注册，冲突不覆盖。 */
    public synchronized void register(final String id, final String incarnation) {
        if (topology.requireRole(id) != DeploymentTopology.Role.LOGIC || incarnation == null
                || !incarnation.matches("[A-Za-z0-9-]{1,64}")) throw new IllegalArgumentException("invalid node registration");
        String current = nodes.putIfAbsent(id, incarnation);
        if (current != null && !current.equals(incarnation)) throw new IllegalStateException("node incarnation conflict");
    }

    /** 幂等撤销；旧实例不能移除不同 incarnation 的新注册。 */
    public synchronized boolean unregister(final String id, final String incarnation) { return nodes.remove(id, incarnation); }

    /** 校验心跳所属实例；无注册时拒绝，线程安全。 */
    public synchronized void heartbeat(final String id, final String incarnation) {
        if (!java.util.Objects.equals(nodes.get(id), incarnation) || incarnation == null) {
            throw new IllegalStateException("node is not registered");
        }
    }

    /** 返回不可变状态副本，供 drain 检查；可能为空，不含凭证。 */
    public synchronized Map<String, String> snapshot() { return Map.copyOf(nodes); }
}
