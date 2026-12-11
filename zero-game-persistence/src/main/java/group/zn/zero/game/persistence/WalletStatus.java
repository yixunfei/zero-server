package group.zn.zero.game.persistence;

/** 已持久化的货币业务结果。 @author zn */
public enum WalletStatus {
    /** 余额已变更，账本和收据均已提交。 */ APPLIED,
    /** 确定性业务拒绝，例如余额不足。 */ REJECTED
}
