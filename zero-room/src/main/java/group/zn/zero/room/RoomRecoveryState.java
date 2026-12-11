package group.zn.zero.room;

import java.util.HashSet;
import java.util.Objects;

/**
 * 同一提交的房间恢复状态；不包含连接、命令收据或事件历史。
 * @param snapshot 不可变房间快照。
 * @param stats 同一提交的累计统计。
 * @param reconnectWindowMillis 创建时的非负重连窗口。
 * @author zn
 */
public record RoomRecoveryState(RoomSnapshot snapshot, RoomStats stats, long reconnectWindowMillis) {
    /**
     * 校验恢复不变量；纯函数，不发布或修改房间。
     * @throws NullPointerException 必要对象为空。
     * @throws IllegalArgumentException 状态、成员、序号或统计不一致。
     */
    public RoomRecoveryState {
        Objects.requireNonNull(snapshot, "snapshot");
        Objects.requireNonNull(stats, "stats");
        if (reconnectWindowMillis < 0 || snapshot.capacity() < 1
                || snapshot.members().size() > snapshot.capacity()
                || snapshot.sequence() < 0 || snapshot.sequence() == Long.MAX_VALUE
                || snapshot.state() == RoomState.CLOSED) {
            throw new IllegalArgumentException("invalid room recovery bounds");
        }
        boolean settled = snapshot.state() == RoomState.SETTLED;
        if (settled != (snapshot.settlementId() != null)
                || settled != (snapshot.settlementResult() != null)
                || (settled && snapshot.settlementId().isBlank())) {
            throw new IllegalArgumentException("invalid room recovery settlement");
        }
        validateMembers(snapshot);
        validateStatistics(snapshot, stats);
    }

    private static void validateMembers(final RoomSnapshot snapshot) {
        var ids = new HashSet<String>();
        for (RoomMember member : snapshot.members()) {
            if (member.playerId().isBlank() || !ids.add(member.playerId())
                    || member.slot() == PlayerSlot.LEFT || member.disconnectedAtMillis() < 0
                    || (member.slot() != PlayerSlot.DISCONNECTED && member.disconnectedAtMillis() != 0)
                    || (snapshot.state() == RoomState.WAITING && member.slot() == PlayerSlot.PLAYING)
                    || (snapshot.state() == RoomState.RUNNING
                            && member.slot() != PlayerSlot.PLAYING && member.slot() != PlayerSlot.DISCONNECTED)) {
                throw new IllegalArgumentException("invalid room recovery member");
            }
        }
    }

    private static void validateStatistics(final RoomSnapshot snapshot, final RoomStats stats) {
        long remaining = snapshot.sequence();
        long[] counters = {stats.joins(), stats.leaves(), stats.reconnects(), stats.readyChanges(),
                stats.starts(), stats.settlements()};
        for (long counter : counters) {
            if (counter < 0 || counter > remaining) {
                throw new IllegalArgumentException("invalid room recovery counters");
            }
            remaining -= counter;
        }
        if (stats.joins() < stats.leaves()
                || stats.joins() - stats.leaves() != snapshot.members().size()
                || stats.starts() != (snapshot.state() == RoomState.WAITING ? 0 : 1)
                || stats.settlements() != (snapshot.state() == RoomState.SETTLED ? 1 : 0)) {
            throw new IllegalArgumentException("inconsistent room recovery counters");
        }
    }
}
