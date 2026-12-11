package group.zn.zero.social.friends;

/** canonical pair的不可变权威状态；双方索引引用同一版本，不保存两份关系。
 * @param first 字典序较小主体。 @param second 另一主体。 @param requester 当前申请的发起方。
 * @param version 单调版本，删除不重置。 @param state 当前关系状态。 @author zn */
public record Friendship(String first, String second, String requester, long version, State state) {
    /** 关系阶段；REMOVED为保留版本的墓碑。 */
    public enum State { /** 待接受。 */ PENDING, /** 双方好友。 */ ACCEPTED, /** 已删除/取消。 */ REMOVED }
}
