package group.zn.zero.ownership;

import group.zn.zero.core.error.ErrorCategory;
import group.zn.zero.core.error.ErrorCode;

/** 所有权与持久提交的稳定错误分类；不包含资源内容或凭据。 @author zn */
public enum OwnershipErrorCode implements ErrorCode {
    /** 权威路由或租约不存在。 */
    NO_OWNER("NO-OWNER"),
    /** 资源租约、epoch 或 incarnation 已失效。 */
    STALE_FENCE("STALE-FENCE"),
    /** 请求到达非指定进程。 */
    WRONG_OWNER("WRONG-OWNER"),
    /** owner 对应端点缺失、重复或冲突。 */
    ROUTE_UNAVAILABLE("ROUTE-UNAVAILABLE"),
    /** 状态 CAS 版本冲突。 */
    VERSION_CONFLICT("VERSION-CONFLICT"),
    /** 同一请求 ID 被赋予不同提交内容。 */
    REQUEST_CONFLICT("REQUEST-CONFLICT"),
    /** 权威持久存储不可用；提交结果可能未知。 */
    STORAGE_UNAVAILABLE("STORAGE-UNAVAILABLE"),
    /** 持久状态/收据预算已满；该事务已拒绝，历史收据仍可查询。 */
    STORAGE_CAPACITY("STORAGE-CAPACITY"),
    /** 原调用期限耗尽，已进入存储的提交结果仍可能未知。 */
    DEADLINE_EXCEEDED("DEADLINE-EXCEEDED"),
    /** 持久状态格式或读取预算不匹配，不允许静默创建空状态。 */
    CORRUPT_STATE("CORRUPT-STATE"),
    /** 本地有界准入已满。 */
    OVERLOADED("OVERLOADED"),
    /** 服务停止或未开放准入。 */
    CLOSED("CLOSED"),
    /** 请求格式、期限或认证不合法。 */
    INVALID_REQUEST("INVALID-REQUEST");

    /** 对外稳定机器码。 */
    private final String code;

    OwnershipErrorCode(final String suffix) { code = "ZERO-OWNERSHIP-" + suffix; }

    /** @return 服务器调用错误；线程安全，无变更。 */
    @Override public ErrorCategory category() { return ErrorCategory.SERVER_CALL; }
    /** @return 稳定错误码；线程安全，无变更。 */
    @Override public String code() { return code; }
    /** @return 不含业务数据的说明；线程安全，无变更。 */
    @Override public String message() { return name().toLowerCase(java.util.Locale.ROOT).replace('_', ' '); }
}
