package group.zn.zero.ownership.prototype;

import group.zn.zero.rpc.discovery.RpcServiceInstance;
import group.zn.zero.rpc.discovery.RpcServiceResolver;

/** 可选外部发现的组合端口；静态原型不创建该资源或引入 Nacos 依赖。 @author zn */
public interface OwnerPrototypeDirectory extends AutoCloseable {
    /** @return 可阻塞的线程安全实例快照端口；调用方放入受管 IO 域，不修改 ownership。 */
    RpcServiceResolver resolver();
    /** 发布本进程实例，返回精确撤销句柄；仅启动线程调用，失败不得留下本进程注册。 */
    AutoCloseable register(RpcServiceInstance instance);
    /** 关闭本发现资源，幂等；组合根调用，异常保留，不关闭业务资源。 */
    @Override void close();
}
