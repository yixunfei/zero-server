package group.zn.zero.social.friends;

import group.zn.zero.social.internal.SocialInputs;

/** 关系/墓碑/收据不隐式淘汰；上限包括已删除pair，索引和收据生命周期由服务owner持有。
 * @param maxSubjects 关系涉及的主体数。 @param maxPairs 总pair数（含墓碑）。
 * @param maxPairsPerSubject 每主体pair数（含墓碑）。 @param maxPendingPerSubject 双方各自待处理数。
 * @param maxFriendsPerSubject 每主体已接受数。 @param maxReceiptsPerSubject 主体写收据数。
 * @param maxReceiptsTotal 总写收据数。 @param maxPageSize 查询上限。 @author zn */
public record FriendshipLimits(int maxSubjects, int maxPairs, int maxPairsPerSubject,
        int maxPendingPerSubject, int maxFriendsPerSubject, int maxReceiptsPerSubject,
        int maxReceiptsTotal, int maxPageSize) {
    /** 校验在状态创建前完成。 */
    public FriendshipLimits {
        for (int value : new int[] {maxSubjects, maxPairs, maxPairsPerSubject, maxPendingPerSubject,
                maxFriendsPerSubject, maxReceiptsPerSubject, maxReceiptsTotal}) SocialInputs.positive(value, 1_000_000);
        SocialInputs.positive(maxPageSize, 1000);
        if (maxSubjects < 2 || maxPairsPerSubject > maxPairs || maxPendingPerSubject > maxPairsPerSubject
                || maxFriendsPerSubject > maxPairsPerSubject || maxReceiptsPerSubject > maxReceiptsTotal
                || maxPageSize > maxPairsPerSubject) throw new IllegalArgumentException("conflicting friendship limits");
    }
    /** @return 有界参考默认；不自动释放墓碑或未知请求收据。 */
    public static FriendshipLimits defaults() { return new FriendshipLimits(1024, 10_000, 100, 20, 100, 256, 20_000, 100); }
}
