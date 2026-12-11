package __PACKAGE__;

/**
 * 显式进程适配端口。应用实现负责 RPC、discovery、ownership 和所选业务 runtime 的装配。
 * 构造必须无外部副作用；run 失败也会 close。不得在 IO/Actor 线程阻塞。
 * @author zn
 */
public interface DeploymentAdapter extends AutoCloseable {
    /**
     * 前台运行已校验的角色；只有身份/路由/所需 provider 就绪后才能宣告 ready。
     * @param topology 不可变拓扑与调用预算。
     * @param roleId 唯一进程角色 ID；重启须使用新 incarnation 防止旧实例撤销新注册。
     * @throws Exception 启动、运行或 drain 失败；不得吞掉。
     */
    void run(DeploymentTopology topology, String roleId) throws Exception;

    /** 先 drain/unregister 再逆序释放资源；幂等；传播清理异常。 */
    @Override void close() throws Exception;
}
