package group.zn.zero.game.persistence;

/** 消费者幂等处理结果；DUPLICATE 不代表再次执行了副作用。 @author zn */
public enum WalletProjectionResult {
    APPLIED,
    DUPLICATE,
    QUARANTINED
}
