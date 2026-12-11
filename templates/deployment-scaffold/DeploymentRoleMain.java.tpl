package __PACKAGE__;

import java.nio.file.Path;

/** 独立 JVM 角色入口；无默认外部 adapter，配置不完整时启动前拒绝。 @author zn */
public final class DeploymentRoleMain {
    private DeploymentRoleMain() { }

    /**
     * 参数：拓扑路径、角色 ID、可信应用提供的 DeploymentAdapter 实现类。
     * 实现类是部署代码而非远程输入；不会从网络下载代码或自动扫描 provider。
     * @param args 三个显式参数；适配器必须提供无副作用公共无参构造器。
     * @throws Exception 拓扑/绑定错误、运行或关闭失败；进程非零退出。
     */
    public static void main(final String[] args) throws Exception {
        if (args.length != 3) throw new IllegalArgumentException("required: topologyPath roleId trustedAdapterClass");
        var topology = DeploymentTopology.load(Path.of(args[0]));
        topology.requireRole(args[1]);
        Class<? extends DeploymentAdapter> type = Class.forName(args[2]).asSubclass(DeploymentAdapter.class);
        try (var adapter = type.getConstructor().newInstance()) { adapter.run(topology, args[1]); }
    }
}
