package group.zn.zero.hotupdate.cluster;

/**
 * 集群配置两阶段协调 SPI。
 *
 * @author zn
 */
@FunctionalInterface
public interface ClusterConfigCoordinator {

    /**
     * 执行 prepare/apply/补偿回滚流程。
     *
     * @param publication 发布请求；不可为空。
     * @return 发布结果；不可为空。
     */
    ClusterConfigResult publish(ClusterConfigPublication publication);
}
