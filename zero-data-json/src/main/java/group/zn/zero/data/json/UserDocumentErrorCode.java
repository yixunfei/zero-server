package group.zn.zero.data.json;

import group.zn.zero.core.error.ErrorCategory;
import group.zn.zero.core.error.ErrorCode;

/** 用户私有文档入口的稳定错误码；不包含身份或输入内容，线程安全。@author zn */
public enum UserDocumentErrorCode implements ErrorCode {
    /** 调用方未提供符合契约的已认证主体；本服务不负责认证。 */
    INVALID_SUBJECT;

    /** 返回权限分类；无状态、无副作用。 */
    @Override public ErrorCategory category() { return ErrorCategory.PERMISSION; }
    /** 返回稳定错误标识；不包含主体内容。 */
    @Override public String code() { return "ZERO-USER-DOCUMENT-" + name().replace('_', '-'); }
    /** 返回非敏感说明；无状态、无副作用。 */
    @Override public String message() { return "verified subject is required"; }
}
