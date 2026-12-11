package group.zn.zero.data.mongo.wallet;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.game.persistence.GameDataError;

/** Mongo 提交结果未知，调用方必须按相同幂等键查询。 @author zn */
public final class WalletWriteUnknownException extends ZeroException {
    /** 创建脱敏业务基础设施异常。 */
    public WalletWriteUnknownException(String message, Throwable cause) {
        super(GameDataError.WALLET_WRITE_UNKNOWN, message, cause);
    }
}
