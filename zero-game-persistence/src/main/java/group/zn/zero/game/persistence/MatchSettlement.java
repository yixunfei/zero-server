package group.zn.zero.game.persistence;

import group.zn.zero.data.mapping.ZeroDataId;
import group.zn.zero.data.mapping.ZeroDataObject;
import group.zn.zero.data.mapping.ZeroDataVersion;
import group.zn.zero.data.model.VersionedEntity;

/** 单条结算事实，不承担跨玩家资产事务。 @param id 全局 matchId。 @param version CAS 版本。
 * @param roomId 显示房间 ID。 @param firstPlayer 参与 principal。 @param secondPlayer 参与 principal。
 * @param outcome 结算结果。 @author zn */
@ZeroDataObject(namespace = "game", collection = "settlement")
public record MatchSettlement(@ZeroDataId String id, @ZeroDataVersion long version,
        String roomId, String firstPlayer, String secondPlayer, String outcome) implements VersionedEntity<String> {
    /** 不可变版本副本。 @param version 新版本。 @return 副本。 */
    @Override public MatchSettlement withVersion(final long version) {
        return new MatchSettlement(id, version, roomId, firstPlayer, secondPlayer, outcome);
    }
    /** 判断结果访问权限；纯函数。 @param principal 可信登录身份。 @return 是否参与本局。 */
    public boolean includes(final String principal) {
        return firstPlayer.equals(principal) || secondPlayer.equals(principal);
    }
    /** 判断同一结算内容；不比较存储版本。 @param other 候选。 @return 是否完全相同。 */
    public boolean sameResult(final MatchSettlement other) {
        return id.equals(other.id) && roomId.equals(other.roomId) && firstPlayer.equals(other.firstPlayer)
                && secondPlayer.equals(other.secondPlayer) && outcome.equals(other.outcome);
    }
}

