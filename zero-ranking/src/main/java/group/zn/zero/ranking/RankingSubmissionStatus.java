package group.zn.zero.ranking;

import java.util.Objects;

/**
 * 不可变的原次评分查询结果。仅COMMITTED携带原提交条目，即使后来评分已变化。
 * NOT_RECORDED只说明同epoch查询线性化时点没有记录，不能证明传输中的请求不会随后到达。
 * RETIRED不等于未执行；应用须查询自己保存的归档。未知epoch禁止自动补交新键。
 * @param state 查询状态。
 * @param entry COMMITTED的原始条目，其余状态为null。
 * @author zn
 */
public record RankingSubmissionStatus(State state, RankingEntry entry) {
    /** 校验状态与结果一致，不允许未知结果携带伪造成功条目。 */
    public RankingSubmissionStatus {
        Objects.requireNonNull(state, "state");
        if ((state == State.COMMITTED) != (entry != null)) {
            throw new IllegalArgumentException("ranking submission state and entry disagree");
        }
    }

    /** 服务内同步提交不存在释放锁后仍未提交的内部验证阶段。 */
    public enum State {
        /** 查到原始提交；后续通知失败不改变该事实。 */
        COMMITTED,
        /** 当前epoch本查询时点没有收据，不作为自动重试授权。 */
        NOT_RECORDED,
        /** 调用者已确认归档并释放收据，须查外部归档。 */
        RETIRED,
        /** 服务重启或查错owner，无法根据当前内存断言原提交。 */
        UNKNOWN_EPOCH
    }
}
