package group.zn.zero.game.persistence;

/** 钱包消费者发现同一幂等身份对应不同事件内容或版本时抛出的完整性异常。 @author zn */
public final class WalletConsumerConflictException extends group.zn.zero.core.error.ZeroException {
    /** 创建不可重试的消费者幂等冲突异常。 */
    public WalletConsumerConflictException(String message) {
        super(OutboxErrorCode.EVENT_IDEMPOTENCY_CONFLICT, message);
    }
}
