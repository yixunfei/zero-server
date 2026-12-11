package group.zn.zero.data.mongo.wallet;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.game.persistence.GameDataError;

/** 幂等键已被不同钱包命令占用。 @author zn */
public final class WalletIdempotencyConflictException extends ZeroException {
    /** 创建稳定冲突异常。 */
    public WalletIdempotencyConflictException(String message) { super(GameDataError.WALLET_IDEMPOTENCY_CONFLICT, message); }
}
