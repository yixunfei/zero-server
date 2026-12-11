package group.zn.zero.rpc.discovery;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.Objects;

/**
 * 按完整查询范围隔离轮询位置；只存位置，不缓存端点，不承担状态owner或亲和路由。
 * 有界LRU表淘汰冷查询后允许从头轮转；无线程或外部资源。正权重仅参与准入，不做加权分配。
 * @author zn
 */
public final class RoundRobinRpcSelector {
    /** 默认只保留1024个活跃查询的轮转位置。 */
    public static final int DEFAULT_TRACKED_QUERIES = 1024;
    /** 内存位置表的数量上限。 */
    private final int maxTrackedQueries;
    /** 仅位置分配期间持锁；发现IO和业务回调不进入此锁。 */
    private final LinkedHashMap<RpcServiceQuery, Position> positions = new LinkedHashMap<>(16, 0.75F, true);

    /** 使用默认有界位置表；构造不取得资源。 */
    public RoundRobinRpcSelector() { this(DEFAULT_TRACKED_QUERIES); }

    /**
     * 指定高级内存预算；只影响冷查询位置保留，不改变候选快照或可用性。
     * @param maxTrackedQueries 同时保留的查询位置数，1..65536。
     */
    public RoundRobinRpcSelector(final int maxTrackedQueries) {
        if (maxTrackedQueries < 1 || maxTrackedQueries > 65_536) {
            throw new IllegalArgumentException("invalid rpc round robin query budget");
        }
        this.maxTrackedQueries = maxTrackedQueries;
    }

    /**
     * 从本次真实快照选择一个实例；候选为空时明确失败，不使用上次端点。
     * @param snapshot 已按完整查询过滤/排序的不可变快照。
     * @return 不可变选择；线程安全，同一查询且候选稳定时依次轮转。
     * @throws ZeroException 无候选时为SERVICE_NOT_FOUND。
     */
    public RpcServiceSelection select(final RpcServiceSnapshot snapshot) {
        var current = Objects.requireNonNull(snapshot, "snapshot");
        if (current.instances().isEmpty()) {
            throw ZeroException.of(RpcErrorCode.SERVICE_NOT_FOUND, "rpc service instance not found", null);
        }
        int index = next(current.query(), current.instances().size());
        return new RpcServiceSelection(current.query(), current.instances().get(index), current.instances().size(), Instant.now());
    }

    private synchronized int next(final RpcServiceQuery query, final int candidates) {
        Position position = positions.get(query);
        if (position == null) {
            if (positions.size() == maxTrackedQueries) positions.pollFirstEntry();
            position = new Position();
            positions.put(query, position);
        }
        int index = position.next % candidates;
        position.next = index == candidates - 1 ? 0 : index + 1;
        return index;
    }

    /** @return 当前保留的位置数；线程安全，不包含端点或业务数据。 */
    public synchronized int trackedQueries() { return positions.size(); }

    /** 持锁修改的小计数，避免每次选择分配新的装箱Long或AtomicLong。 */
    private static final class Position {
        private int next;
    }
}
