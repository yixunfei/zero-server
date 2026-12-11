package group.zn.zero.boss;

import group.zn.zero.core.error.ErrorCategory;
import group.zn.zero.core.error.ErrorCode;

/** 世界Boss稳定错误；说明不包含身份、许可或动作载荷。 @author zn */
public enum BossErrorCode implements ErrorCode {
    INVALID_REQUEST, FORBIDDEN, AUTHORIZATION_FAILED, AUTHORIZATION_CHANGED,
    CAPACITY, RATE_LIMITED, CLOSED, UNKNOWN_EPOCH, BOSS_NOT_FOUND, BOSS_DEFEATED,
    ATTEMPT_NOT_FOUND, ATTEMPT_CONSUMED, ATTEMPT_IN_PROGRESS, ATTEMPT_EXPIRED,
    TOO_EARLY, VERSION_CONFLICT, IDEMPOTENCY_CONFLICT, IN_PROGRESS,
    INVALID_EVIDENCE, VALIDATOR_FAILED, INVALID_EFFECT, CLOCK_UNSAFE;

    @Override public ErrorCategory category() { return ErrorCategory.CLIENT_REQUEST; }
    @Override public String code() { return "ZERO-BOSS-" + name().replace('_', '-'); }
    @Override public String message() { return name(); }
}
