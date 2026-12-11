package group.zn.zero.hotupdate.cluster;

/**
 * 集群配置发布结果状态。
 *
 * @author zn
 */
public enum ClusterConfigStatus {
    /** 所有节点已确认应用。 */
    APPLIED,
    /** prepare 阶段存在拒绝。 */
    PREPARE_REJECTED,
    /** apply 阶段存在失败并已尝试补偿。 */
    APPLY_FAILED,
    /** 节点集合为空或发布超时。 */
    TIMED_OUT,
    /** 已有相同 operationId 的发布正在执行或已完成。 */
    DUPLICATE
}
