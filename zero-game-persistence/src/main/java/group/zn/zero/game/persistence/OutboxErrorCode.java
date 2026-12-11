package group.zn.zero.game.persistence;

import group.zn.zero.core.error.ErrorCategory;
import group.zn.zero.core.error.ErrorCode;

/** Outbox/消费者跨系统边界的稳定错误码，不携带原始载荷或凭据。 @author zn */
public enum OutboxErrorCode implements ErrorCode {
    /** 旧 owner 不得覆盖当前租约。 */ OUTBOX_LEASE_LOST,
    /** broker 是否接受消息未知。 */ OUTBOX_PUBLISH_UNKNOWN,
    /** provider 配置或连接不可用。 */ OUTBOX_PROVIDER_UNAVAILABLE,
    /** 外部事件 schema/hash 无效。 */ OUTBOX_SCHEMA_INVALID,
    /** 同事件或账户版本的不可变内容冲突。 */ EVENT_IDEMPOTENCY_CONFLICT,
    /** 消费副作用结果未知，原位点需要重试或隔离。 */ CONSUMER_APPLY_UNKNOWN;
    /** 纯函数，线程安全。 */ @Override public ErrorCategory category() { return ErrorCategory.DATA_ACCESS; }
    /** 纯函数，线程安全。 */ @Override public String code() { return name(); }
    /** 不包含动态上下文的默认说明。 */ @Override public String message() { return name(); }
}
