package group.zn.zero.game.persistence;

/** 分区退避信号；保持位点未提交并持续心跳，不属于永久毒消息。 @author zn */
public final class WalletConsumerRetryException extends RuntimeException {
    /** 到下一次尝试的有界延迟。 */
    private final java.time.Duration delay;
    /** 构造安全重试信号；无外部副作用。 */
    public WalletConsumerRetryException(java.time.Duration delay) {
        super("consumer record is awaiting retry");
        this.delay = java.util.Objects.requireNonNull(delay, "delay");
    }
    /** 返回延迟，纯读取且线程安全。 */
    public java.time.Duration delay() { return delay; }
}
