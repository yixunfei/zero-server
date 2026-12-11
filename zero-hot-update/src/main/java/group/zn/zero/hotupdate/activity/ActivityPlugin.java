package group.zn.zero.hotupdate.activity;

/**
 * 活动插件生命周期 SPI。
 *
 * <p>插件不得创建未注册的后台线程、定时器或连接；所有资源必须在 close 中释放。
 *
 * @author zn
 */
public interface ActivityPlugin extends AutoCloseable {

    /**
     * 启动插件业务。
     */
    void start();

    /**
     * 停止插件业务。
     */
    void stop();

    /**
     * 释放插件全部资源。
     *
     * @throws Exception 资源释放失败时抛出。
     */
    @Override
    void close() throws Exception;
}
