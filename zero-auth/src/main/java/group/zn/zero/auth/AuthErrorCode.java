package group.zn.zero.auth;

import group.zn.zero.core.error.ErrorCategory;
import group.zn.zero.core.error.ErrorCode;
import group.zn.zero.core.error.ZeroException;

/** 认证边界错误；不携带凭据或后端错误详情。 @author zn */
public enum AuthErrorCode implements ErrorCode {
    /** 输入不符合约束。 */ INVALID_CREDENTIAL,
    /** 账号已存在。 */ ACCOUNT_EXISTS,
    /** 账号或密码错误，统一返回。 */ AUTH_FAILED,
    /** token 不存在、已撤销或已过期。 */ SESSION_UNAVAILABLE,
    /** 依赖故障，拒绝继续认证。 */ AUTH_BACKEND_UNAVAILABLE,
    /** 固定窗口限流。 */ AUTH_RATE_LIMITED;

    /** 返回权限分类；纯函数、线程安全。 */
    @Override public ErrorCategory category() { return ErrorCategory.PERMISSION; }
    /** 返回稳定错误码；纯函数、线程安全。 */
    @Override public String code() { return name(); }
    /** 返回不含敏感信息的说明；纯函数、线程安全。 */
    @Override public String message() { return name(); }
    /** 创建不含后端原因的异常；线程安全，无状态变更。 @return 统一异常。 */
    public ZeroException failure() { return ZeroException.of(this, message(), null); }
}

