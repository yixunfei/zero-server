package group.zn.zero.game.persistence;

import group.zn.zero.core.error.ErrorCategory;
import group.zn.zero.core.error.ErrorCode;
import group.zn.zero.core.error.ZeroException;

/** 游戏持久化边界错误，外部不暴露驱动异常。 @author zn */
public enum GameDataError implements ErrorCode {
    /** 输入或版本无效。 */ INVALID_GAME_DATA,
    /** CAS 冲突，调用方重新读取版本。 */ PROFILE_VERSION_CONFLICT,
    /** 主数据不可读，拒绝猜测状态。 */ GAME_DATA_UNAVAILABLE,
    /** 写入是否提交未知，需按业务 ID 查询。 */ GAME_WRITE_UNKNOWN,
    /** 房间检查点读取、CAS 或恢复失败；写入结果可能未知。 */ ROOM_PERSISTENCE_UNAVAILABLE,
    /** 结算 ID 未确认。 */ SETTLEMENT_UNAVAILABLE,
    /** 非参与玩家不可访问结果。 */ SETTLEMENT_FORBIDDEN,
    /** 相同 matchId 的结算内容不一致。 */ SETTLEMENT_CONFLICT,
    /** 余额不足，确定性业务拒绝。 */ WALLET_INSUFFICIENT_BALANCE,
    /** 整数金额或账户版本超出范围。 */ WALLET_AMOUNT_OVERFLOW,
    /** 未配置的币种不允许创建账户或查询。 */ WALLET_UNKNOWN_CURRENCY,
    /** 相同业务键携带了不同请求内容。 */ WALLET_IDEMPOTENCY_CONFLICT,
    /** 钱包持久化结果未知，必须按业务键查询。 */ WALLET_WRITE_UNKNOWN;
    /** 错误分类；纯函数。 */ @Override public ErrorCategory category() { return ErrorCategory.DATA_ACCESS; }
    /** 稳定码；纯函数。 */ @Override public String code() { return name(); }
    /** 默认说明不含敏感上下文。 */ @Override public String message() { return name(); }
    /** 返回统一异常；无状态。 @return 错误对象。 */
    public ZeroException failure() { return ZeroException.of(this, message(), null); }
}

