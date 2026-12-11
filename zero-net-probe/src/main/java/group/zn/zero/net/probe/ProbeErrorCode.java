package group.zn.zero.net.probe;

import group.zn.zero.core.error.ErrorCategory;
import group.zn.zero.core.error.ErrorCode;

/** 诊断协议稳定错误码；线程安全，无业务状态。 @author zn */
public enum ProbeErrorCode implements ErrorCode {
    /** 协议号不属于诊断注册表。 */
    UNKNOWN_PROTOCOL,
    /** 版本、标志或扩展不支持。 */
    UNSUPPORTED_HEADER,
    /** JSON、字段或预算非法。 */
    INVALID_PAYLOAD;

    /** @return 稳定公开错误码；线程安全，无变更。 */
    @Override public String code() { return "ZERO-PROBE-" + name().replace('_', '-'); }
    /** @return 无敏感信息的说明；线程安全，无变更。 */
    @Override public String message() { return name(); }
    /** @return 协议分类；线程安全，无变更。 */
    @Override public ErrorCategory category() { return ErrorCategory.PROTOCOL; }
}
