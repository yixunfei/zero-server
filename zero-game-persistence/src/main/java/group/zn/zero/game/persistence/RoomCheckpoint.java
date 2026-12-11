package group.zn.zero.game.persistence;

import group.zn.zero.data.mapping.ZeroDataId;
import group.zn.zero.data.mapping.ZeroDataObject;
import group.zn.zero.data.mapping.ZeroDataVersion;
import group.zn.zero.data.model.VersionedEntity;
import group.zn.zero.room.RoomRecoveryState;
import group.zn.zero.room.RoomSnapshot;
import group.zn.zero.room.RoomStats;
import java.util.Objects;

/**
 * 单进程房间完整检查点；version 是存储 CAS 版本，sequence 是房间状态序号。
 *
 * @param id 稳定房间 ID。 @param version 存储版本。 @param snapshot 同一提交的房间状态。
 * @param stats 同一提交的统计。 @param reconnectWindowMillis 创建时确定的断线窗口。
 * @param checkpointAtMillis 捕获本次候选检查点的非负 epoch 毫秒；确认保存后成为恢复时间依据。 @author zn
 */
@ZeroDataObject(namespace = "game", collection = "room_checkpoint")
public record RoomCheckpoint(@ZeroDataId String id, @ZeroDataVersion long version,
        RoomSnapshot snapshot, RoomStats stats, long reconnectWindowMillis, long checkpointAtMillis) implements VersionedEntity<String> {
    /** 校验对象归属与不可空值；状态语义由 zero-room 恢复入口统一验证。 */
    public RoomCheckpoint {
        Objects.requireNonNull(id, "id");
        Objects.requireNonNull(snapshot, "snapshot");
        Objects.requireNonNull(stats, "stats");
        if (!id.equals(snapshot.roomId().value()) || id.length() > 128 || version < 0 || checkpointAtMillis < 0
                || snapshot.capacity() > 1024 || snapshot.members().stream().anyMatch(m -> m.playerId().length() > 128)
                || (snapshot.settlementId() != null && snapshot.settlementId().length() > 128)
                || (snapshot.settlementResult() != null && snapshot.settlementResult().length() > 4096)) {
            throw new IllegalArgumentException("invalid room checkpoint identity or bounds");
        }
        new RoomRecoveryState(snapshot, stats, reconnectWindowMillis);
    }

    /**
     * 生成启动恢复视图；纯函数，不改变持久快照或统计，不伪造业务事件。
     * 已断线成员保留原时间；其余成员按检查点时间视为断线，停机时间计入窗口。
     * @return 不可变恢复状态；可重复调用，结果相同；线程安全。
     */
    public RoomRecoveryState recoveryState() {
        var members = snapshot.members().stream().map(member ->
                member.slot() == group.zn.zero.room.PlayerSlot.DISCONNECTED ? member
                        : new group.zn.zero.room.RoomMember(member.playerId(),
                                group.zn.zero.room.PlayerSlot.DISCONNECTED, checkpointAtMillis)).toList();
        var recovered = new RoomSnapshot(snapshot.roomId(), snapshot.state(), snapshot.capacity(), members,
                snapshot.sequence(), snapshot.settlementId(), snapshot.settlementResult());
        return new RoomRecoveryState(recovered, stats, reconnectWindowMillis);
    }

    /** 保留业务状态并替换存储版本；纯函数。 @param version 新存储版本。 @return 不可变副本。 */
    @Override public RoomCheckpoint withVersion(final long version) {
        return new RoomCheckpoint(id, version, snapshot, stats, reconnectWindowMillis, checkpointAtMillis);
    }
}
