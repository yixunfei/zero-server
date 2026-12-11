package group.zn.zero.game.persistence;

/** Outbox 自动投递状态；发送确认与消费者应用状态相互独立。 @author zn */
public enum OutboxStatus {
    /** 已由钱包事务提交，等待 claim。 */
    PENDING,
    /** 等待下一次退避重试。 */
    RETRY_WAIT,
    /** 已被 worker 租约领取。 */
    CLAIMED,
    /** broker 已确认收到。 */
    PUBLISHED,
    /** 超过自动尝试预算或永久错误，等待人工处理。 */
    DEAD
}
