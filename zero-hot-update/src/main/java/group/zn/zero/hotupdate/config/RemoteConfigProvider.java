package group.zn.zero.hotupdate.config;

import java.util.concurrent.CompletionStage;

/**
 * 远程配置中心适配 SPI。
 *
 * <p>实现负责凭证引用、网络协议、版本游标和订阅资源；调用方负责失败策略和应用事务。
 * 典型实现可以放在 Nacos adapter 中，核心热更模块不依赖具体配置中心。
 *
 * @author zn
 */
public interface RemoteConfigProvider extends AutoCloseable {

    /**
     * 读取一次远程快照。
     *
     * @param request 请求；不可为空。
     * @return 异步快照；不可为空。
     */
    CompletionStage<RemoteConfigSnapshot> fetch(RemoteConfigRequest request);

    /**
     * 订阅远程变更。
     *
     * @param key 配置地址；不可为空。
     * @param listener 更新监听器；不可为空。
     * @return 可关闭订阅；不可为空。
     */
    AutoCloseable subscribe(RemoteConfigKey key, RemoteConfigListener listener);

    /**
     * 关闭 provider，注销订阅并释放客户端资源。
     *
     * @throws Exception 释放底层资源失败时抛出。
     */
    @Override
    void close() throws Exception;
}
