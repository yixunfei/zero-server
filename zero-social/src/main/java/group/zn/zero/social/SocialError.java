package group.zn.zero.social;

import group.zn.zero.core.error.ErrorCategory;
import group.zn.zero.core.error.ErrorCode;
import group.zn.zero.core.error.ZeroException;

/** 聊天和关系的稳定错误；说明不包含主体、文本或凭据。 @author zn */
public enum SocialError implements ErrorCode {
    /** 输入无效。 */ SOCIAL_INVALID_INPUT,
    /** 当前身份没有操作权限。 */ SOCIAL_FORBIDDEN,
    /** 未声明的频道。 */ SOCIAL_UNKNOWN_CHANNEL,
    /** 有界预算不足，不驱逐收据。 */ SOCIAL_CAPACITY,
    /** 主体发送速率超限。 */ SOCIAL_RATE_LIMIT,
    /** 请求键已用于不同意图。 */ SOCIAL_IDEMPOTENCY_CONFLICT,
    /** 相同意图仍在真实执行中，不启动第二次。 */ SOCIAL_IN_PROGRESS,
    /** 乐观并发版本不匹配。 */ SOCIAL_VERSION_CONFLICT,
    /** 当前关系不允许该转换。 */ SOCIAL_RELATION_STATE,
    /** 顺序或版本号已经耗尽。 */ SOCIAL_SEQUENCE_EXHAUSTED,
    /** 已停止写入。 */ SOCIAL_CLOSED;

    /** @return 稳定错误分类。 */
    @Override public ErrorCategory category() { return ErrorCategory.CLIENT_REQUEST; }
    /** @return 不含业务数据的稳定代码。 */
    @Override public String code() { return name(); }
    /** @return 不含业务数据的默认说明。 */
    @Override public String message() { return name(); }
    /** @return 新异常，不共享可变异常实例。 */
    public ZeroException failure() { return ZeroException.of(this); }
}
