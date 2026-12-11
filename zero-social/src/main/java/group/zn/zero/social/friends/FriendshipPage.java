package group.zn.zero.social.friends;

import java.util.List;

/** 本人关系的目标标识排序分页，包含墓碑；每次为查询时点快照，不承诺跨分页事务。
 * @param epoch 进程代际。 @param relationships 不可变关系列表。
 * @param nextCursor 尚有结果时为本页最后目标，否则空字符串。 @author zn */
public record FriendshipPage(String epoch, List<Friendship> relationships, String nextCursor) {
    /** 防止外部集合修改。 */
    public FriendshipPage { relationships = List.copyOf(relationships); }
}
