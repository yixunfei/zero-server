package group.zn.zero.hotupdate.cluster;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.TimeUnit;
import java.util.function.LongSupplier;

/**
 * 无线程创建的集群配置协调器。
 *
 * <p>它提供节点级 prepare/apply/补偿边界，但不宣称网络分区下的严格原子性。
 * 节点实现必须自行保证 operationId 幂等；本地协调器只串行保护并发发布。
 *
 * @author zn
 */
public final class DefaultClusterConfigCoordinator implements ClusterConfigCoordinator {

    private final List<ClusterConfigNode> nodes;
    private final LongSupplier nanoTime;
    private final Map<String, ClusterConfigResult> history = new HashMap<>();
    /** 有界幂等窗口满后拒绝新发布，由应用创建新的发布周期。 */
    private static final int MAX_HISTORY = 1024;
    private boolean publishing;

    /**
     * 创建协调器。
     *
     * @param nodes 节点集合；不可为空且身份不得重复。
     */
    public DefaultClusterConfigCoordinator(final List<ClusterConfigNode> nodes) {
        this(nodes, System::nanoTime);
    }

    DefaultClusterConfigCoordinator(final List<ClusterConfigNode> nodes, final LongSupplier nanoTime) {
        this.nanoTime = Objects.requireNonNull(nanoTime, "nanoTime");
        Objects.requireNonNull(nodes, "nodes");
        List<ClusterConfigNode> copy = List.copyOf(nodes);
        Set<String> ids = new HashSet<>();
        for (ClusterConfigNode node : copy) {
            Objects.requireNonNull(node, "node");
            if (!ids.add(Objects.requireNonNull(node.nodeId(), "nodeId"))) {
                throw new IllegalArgumentException("duplicate nodeId");
            }
        }
        this.nodes = copy;
    }

    /**
     * 顺序执行两阶段发布并在 apply 失败时回滚已确认节点。
     *
     * @param publication 发布请求；不可为空。
     * @return 发布结果；不可为空；节点列表有序。
     */
    @Override
    public synchronized ClusterConfigResult publish(final ClusterConfigPublication publication) {
        Objects.requireNonNull(publication, "publication");
        ClusterConfigResult previous = history.get(publication.operationId());
        if (previous != null || publishing) {
            return new ClusterConfigResult(publication.operationId(), ClusterConfigStatus.DUPLICATE,
                    List.of(), List.of(), "operation is already known or another publication is running");
        }
        if (history.size() >= MAX_HISTORY) throw new IllegalStateException("publication history capacity exhausted");
        if (nodes.isEmpty()) {
            return remember(new ClusterConfigResult(publication.operationId(), ClusterConfigStatus.TIMED_OUT,
                    List.of(), List.of(), "no cluster nodes are registered"));
        }
        publishing = true;
        List<ClusterConfigNode> attempted = new ArrayList<>();
        boolean compensating = false;
        try {
            long started = nanoTime.getAsLong();
            long budget = TimeUnit.NANOSECONDS.convert(publication.timeout());
            List<ClusterConfigNode> prepared = new ArrayList<>();
            List<String> failed = new ArrayList<>();
            for (ClusterConfigNode node : nodes) {
                if (expired(started, budget)) {
                    failed.add(node.nodeId());
                    break;
                }
                attempted.add(node);
                boolean accepted = node.prepare(publication.operationId(), publication.snapshot());
                if (accepted) {
                    prepared.add(node);
                } else {
                    failed.add(node.nodeId());
                }
            }
            if (!failed.isEmpty() || prepared.size() != nodes.size()) {
                boolean timedOut = expired(started, budget);
                compensating = true;
                rollback(attempted, publication.operationId(), null);
                return remember(new ClusterConfigResult(publication.operationId(),
                        timedOut ? ClusterConfigStatus.TIMED_OUT
                                : ClusterConfigStatus.PREPARE_REJECTED,
                        ids(prepared), failed, "one or more nodes rejected prepare"));
            }
            List<ClusterConfigNode> applied = new ArrayList<>();
            for (ClusterConfigNode node : prepared) {
                boolean appliedSuccessfully = !expired(started, budget)
                        && node.apply(publication.operationId());
                boolean timedOut = expired(started, budget);
                if (!appliedSuccessfully || timedOut) {
                    failed.add(node.nodeId());
                    // apply 失败后，所有已 prepare 节点都可能持有临时状态；必须完整补偿，
                    // 包括尚未轮到 apply 的节点，避免 prepare 状态泄漏到下一次发布。
                    compensating = true;
                    rollback(attempted, publication.operationId(), null);
                    return remember(new ClusterConfigResult(publication.operationId(),
                            timedOut ? ClusterConfigStatus.TIMED_OUT
                                    : ClusterConfigStatus.APPLY_FAILED,
                            ids(applied), failed, "apply failed; compensating rollback was attempted"));
                }
                applied.add(node);
            }
            return remember(new ClusterConfigResult(publication.operationId(), ClusterConfigStatus.APPLIED,
                    ids(applied), List.of(), "all nodes acknowledged configuration"));
        } catch (RuntimeException failure) {
            if (!compensating) rollback(attempted, publication.operationId(), failure);
            remember(new ClusterConfigResult(publication.operationId(), ClusterConfigStatus.APPLY_FAILED,
                    List.of(), ids(attempted), "publication failed; inspect the propagated exception"));
            throw failure;
        } finally {
            publishing = false;
        }
    }

    private boolean expired(final long started, final long budget) {
        return nanoTime.getAsLong() - started >= budget;
    }

    /** 逆序尝试所有补偿，保留原异常及每个失败，节点 rollback 必须幂等。 */
    private static void rollback(final List<ClusterConfigNode> attempted, final String operationId,
            final RuntimeException original) {
        RuntimeException failure = original;
        for (ClusterConfigNode node : attempted.reversed()) {
            try { node.rollback(operationId); }
            catch (RuntimeException cleanup) {
                if (failure == null) failure = cleanup; else if (failure != cleanup) failure.addSuppressed(cleanup);
            }
        }
        if (original == null && failure != null) throw failure;
    }

    private ClusterConfigResult remember(final ClusterConfigResult result) {
        history.put(result.operationId(), result);
        return result;
    }

    private static List<String> ids(final List<ClusterConfigNode> selected) {
        return selected.stream().map(ClusterConfigNode::nodeId).toList();
    }
}
