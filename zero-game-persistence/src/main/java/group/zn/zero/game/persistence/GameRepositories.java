package group.zn.zero.game.persistence;

import group.zn.zero.data.repository.RepositoryDefinition;
import group.zn.zero.protocol.buffer.ZeroReader;
import group.zn.zero.protocol.buffer.ZeroWriter;
import group.zn.zero.protocol.codec.ZeroPayloadCodec;

/** 持久身份与结算 codec v1；不选择后端。 @author zn */
public final class GameRepositories {
    /** 账号正向映射。 */
    public static final RepositoryDefinition<String, PlayerIdentity> IDENTITIES =
            RepositoryDefinition.of("game-identities", String.class, PlayerIdentity.class, new IdentityCodec(), 1);
    /** UID 唯一预留。 */
    public static final RepositoryDefinition<Long, UidReservation> RESERVATIONS =
            RepositoryDefinition.of("game-uids", Long.class, UidReservation.class, new ReservationCodec(), 1);
    /** 单进程房间完整检查点；不包含连接或事件历史。 */
    public static final RepositoryDefinition<String, RoomCheckpoint> ROOMS =
            RepositoryDefinition.of("game-room-checkpoints", String.class, RoomCheckpoint.class, new RoomCodec(), 2);
    /** 不可变结算事实。 */
    public static final RepositoryDefinition<String, MatchSettlement> SETTLEMENTS =
            RepositoryDefinition.of("game-settlements", String.class, MatchSettlement.class, new SettlementCodec(), 1);
    private GameRepositories() { }

    /** 正向映射编码，无共享可变状态。 */
    private static final class IdentityCodec implements ZeroPayloadCodec<PlayerIdentity> {
        @Override public String name() { return "game-identity-v1"; }
        @Override public Class<PlayerIdentity> messageType() { return PlayerIdentity.class; }
        @Override public void write(ZeroWriter writer, PlayerIdentity value) {
            writer.writeString(value.id()); writer.writeLong(value.version()); writer.writeLong(value.uid());
        }
        @Override public PlayerIdentity read(ZeroReader reader) {
            return new PlayerIdentity(reader.readString(), reader.readLong(), reader.readLong());
        }
    }
    /** UID 预留编码，无共享可变状态。 */
    private static final class ReservationCodec implements ZeroPayloadCodec<UidReservation> {
        @Override public String name() { return "game-uid-v1"; }
        @Override public Class<UidReservation> messageType() { return UidReservation.class; }
        @Override public void write(ZeroWriter writer, UidReservation value) {
            writer.writeLong(value.id()); writer.writeLong(value.version()); writer.writeString(value.principal());
        }
        @Override public UidReservation read(ZeroReader reader) {
            return new UidReservation(reader.readLong(), reader.readLong(), reader.readString());
        }
    }
    /** 结算事实编码，无共享可变状态。 */
    private static final class SettlementCodec implements ZeroPayloadCodec<MatchSettlement> {
        @Override public String name() { return "game-settlement-v1"; }
        @Override public Class<MatchSettlement> messageType() { return MatchSettlement.class; }
        @Override public void write(ZeroWriter writer, MatchSettlement value) {
            writer.writeString(value.id()); writer.writeLong(value.version()); writer.writeString(value.roomId());
            writer.writeString(value.firstPlayer()); writer.writeString(value.secondPlayer()); writer.writeString(value.outcome());
        }
        @Override public MatchSettlement read(ZeroReader reader) {
            return new MatchSettlement(reader.readString(), reader.readLong(), reader.readString(),
                    reader.readString(), reader.readString(), reader.readString());
        }
    }
}

