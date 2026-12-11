package group.zn.zero.rpc.common;

/**
 * 调用方本地尝试摘要，不进入业务响应线格式。未知结果指可能已执行但没有确认结果，后续成功不清除它。
 * @param attempts 实际开始的尝试数；0 表示未记录或尚未发送。
 * @param unknownOutcomes 未确认结果的尝试数，不能据此断言未执行。
 * @author zn
 */
public record RpcAttemptSummary(int attempts, int unknownOutcomes) {
    /** 不保存载荷、身份或可无限增长的历史。 */
    public RpcAttemptSummary {
        if (attempts < 0 || attempts > 8 || unknownOutcomes < 0 || unknownOutcomes > attempts) {
            throw new IllegalArgumentException("invalid rpc attempt summary");
        }
    }
}
