package group.zn.zero.game.persistence;

/** 一次发送尝试的确定性结果类别。 @author zn */
public enum PublishOutcome {
    /** provider 已确认追加。 */
    CONFIRMED,
    /** 不能判断 provider 是否已经追加。 */
    UNKNOWN,
    /** 明确可重试失败。 */
    RETRYABLE,
    /** 永久失败或 schema/config 错误。 */
    PERMANENT
}
