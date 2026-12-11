package group.zn.zero.hotupdate.cluster;

import group.zn.zero.hotupdate.config.RemoteConfigSnapshot;

/**
 * 集群配置发布节点 SPI。
 *
 * @author zn
 */
public interface ClusterConfigNode {

    /** @return 稳定节点身份；不可为空。 */
    String nodeId();

    /**
     * 预提交配置并执行版本/校验和检查。
     *
     * @param operationId 幂等操作号；不可为空。
     * @param snapshot 待发布快照；不可为空。
     * @return 节点可以应用时为 true。
     */
    boolean prepare(String operationId, RemoteConfigSnapshot snapshot);

    /**
     * 应用已准备配置。
     *
     * @param operationId 幂等操作号；不可为空。
     * @return 应用成功时为 true。
     */
    boolean apply(String operationId);

    /**
     * 补偿回滚本次已应用版本。
     *
     * @param operationId 操作号；不可为空。
     */
    void rollback(String operationId);
}
