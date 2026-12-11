package group.zn.zero.hotupdate.cluster;

import java.util.List;
import java.util.Objects;

/**
 * 集群配置发布结果。
 *
 * @author zn
 */
public record ClusterConfigResult(
        String operationId,
        ClusterConfigStatus status,
        List<String> acknowledgedNodes,
        List<String> failedNodes,
        String message) {

    /**
     * 冻结节点列表并校验结果。
     *
     * @throws NullPointerException 必填字段为空时抛出。
     */
    public ClusterConfigResult {
        Objects.requireNonNull(operationId, "operationId");
        Objects.requireNonNull(status, "status");
        acknowledgedNodes = List.copyOf(Objects.requireNonNull(acknowledgedNodes, "acknowledgedNodes"));
        failedNodes = List.copyOf(Objects.requireNonNull(failedNodes, "failedNodes"));
        Objects.requireNonNull(message, "message");
    }
}
