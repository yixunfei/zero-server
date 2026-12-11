package group.zn.zero.game.persistence;

/** 货币账本方向；金额本身始终为正整数最小单位。 @author zn */
public enum WalletDirection {
    /** 增加余额。 */ CREDIT,
    /** 扣减余额。 */ DEBIT
}
