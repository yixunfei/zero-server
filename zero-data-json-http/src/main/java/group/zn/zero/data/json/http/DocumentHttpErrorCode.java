package group.zn.zero.data.json.http;

import group.zn.zero.core.error.ErrorCategory;
import group.zn.zero.core.error.ErrorCode;

/** HTTP 边界错误；不改变既有文档错误码。线程安全。 @author zn */
public enum DocumentHttpErrorCode implements ErrorCode {
    /** 凭据缺失、非法或过期。 */
    UNAUTHORIZED(401),
    /** 域或操作未授权。 */
    FORBIDDEN(403),
    /** 路由不存在。 */
    ROUTE_NOT_FOUND(404),
    /** 方法不支持。 */
    METHOD_NOT_ALLOWED(405),
    /** 输入非法。 */
    INVALID_REQUEST(400),
    /** 请求体超过预算。 */
    TOO_LARGE(413),
    /** 媒体类型不支持。 */
    UNSUPPORTED_MEDIA_TYPE(415),
    /** 在途预算耗尽。 */
    OVERLOADED(429),
    /** 数据操作开始前期限耗尽。 */
    DEADLINE_EXCEEDED(503),
    /** 正在停止。 */
    STOPPING(503),
    /** 未预期内部错误。 */
    INTERNAL(500);

    /** HTTP 状态。 */
    private final int status;
    DocumentHttpErrorCode(final int status) { this.status = status; }
    /** @return HTTP 状态；线程安全，无变更。 */
    public int status() { return status; }
    /** @return 稳定错误码；线程安全，无变更。 */
    @Override public String code() { return "ZERO-DOCUMENT-HTTP-" + name().replace('_', '-'); }
    /** @return 无秘密的说明；线程安全，无变更。 */
    @Override public String message() { return name(); }
    /** @return 权限或客户端分类；线程安全，无变更。 */
    @Override public ErrorCategory category() {
        return this == UNAUTHORIZED || this == FORBIDDEN ? ErrorCategory.PERMISSION : ErrorCategory.CLIENT_REQUEST;
    }
}
