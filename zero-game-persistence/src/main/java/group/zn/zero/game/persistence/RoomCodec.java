package group.zn.zero.game.persistence;

import group.zn.zero.protocol.buffer.ZeroReader;
import group.zn.zero.protocol.buffer.ZeroWriter;
import group.zn.zero.protocol.codec.ZeroPayloadCodec;
import group.zn.zero.room.PlayerSlot;
import group.zn.zero.room.RoomId;
import group.zn.zero.room.RoomMember;
import group.zn.zero.room.RoomSnapshot;
import group.zn.zero.room.RoomState;
import group.zn.zero.room.RoomStats;
import java.util.ArrayList;

/** 房间检查点 v2；枚举使用稳定名称，恢复语义由 RoomRecoveryState 校验。 @author zn */
final class RoomCodec implements ZeroPayloadCodec<RoomCheckpoint> {
    /** 返回稳定 codec 名称；纯函数。 */
    @Override public String name() { return "game-room-checkpoint-v2"; }
    /** 返回不可变检查点类型；纯函数。 */
    @Override public Class<RoomCheckpoint> messageType() { return RoomCheckpoint.class; }

    /** 编码单个完整检查点；writer 由调用方独占，不修改业务状态。 */
    @Override public void write(final ZeroWriter writer, final RoomCheckpoint value) {
        RoomSnapshot room = value.snapshot();
        writer.writeString(value.id());
        writer.writeLong(value.version());
        writer.writeLong(value.reconnectWindowMillis());
        writer.writeLong(value.checkpointAtMillis());
        writer.writeString(room.state().name());
        writer.writeInt(room.capacity());
        writer.writeLong(room.sequence());
        writer.writeNullableString(room.settlementId());
        writer.writeNullableString(room.settlementResult());
        writer.writeInt(room.members().size());
        for (RoomMember member : room.members()) {
            writer.writeString(member.playerId());
            writer.writeString(member.slot().name());
            writer.writeLong(member.disconnectedAtMillis());
        }
        RoomStats stats = value.stats();
        writer.writeLong(stats.joins());
        writer.writeLong(stats.leaves());
        writer.writeLong(stats.reconnects());
        writer.writeLong(stats.readyChanges());
        writer.writeLong(stats.starts());
        writer.writeLong(stats.settlements());
    }

    /** 解码有界成员列表并校验状态；reader 由调用方独占，非法数据向上抛出。 */
    @Override public RoomCheckpoint read(final ZeroReader reader) {
        String id = reader.readString();
        long version = reader.readLong();
        long window = reader.readLong();
        long checkpointAt = reader.readLong();
        RoomState state = RoomState.valueOf(reader.readString());
        int capacity = reader.readInt();
        long sequence = reader.readLong();
        String settlementId = reader.readNullableString();
        String result = reader.readNullableString();
        int count = reader.readInt();
        if (count < 0 || count > capacity || capacity < 1 || capacity > 1024) {
            throw new IllegalArgumentException("invalid room checkpoint member count");
        }
        var members = new ArrayList<RoomMember>(count);
        for (int index = 0; index < count; index++) {
            members.add(new RoomMember(reader.readString(), PlayerSlot.valueOf(reader.readString()), reader.readLong()));
        }
        RoomStats stats = new RoomStats(reader.readLong(), reader.readLong(), reader.readLong(),
                reader.readLong(), reader.readLong(), reader.readLong());
        return new RoomCheckpoint(id, version,
                new RoomSnapshot(new RoomId(id), state, capacity, members, sequence, settlementId, result), stats, window, checkpointAt);
    }
}
