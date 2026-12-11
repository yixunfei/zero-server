package group.zn.zero.data.json;

import group.zn.zero.core.error.ErrorCategory;
import group.zn.zero.core.error.ErrorCode;

/** JSON 文档操作的稳定错误码；线程安全。@author zn */
public enum DocumentErrorCode implements ErrorCode {
    /** 请求格式或预算非法。 */
    INVALID_REQUEST,
    /** 数据域不在显式注册表中。 */
    DOMAIN_NOT_FOUND,
    /** 文档不存在。 */
    NOT_FOUND,
    /** 期望版本不匹配，或文档已经删除。 */
    VERSION_CONFLICT,
    /** 同一操作标识的内容发生变化。 */
    IDEMPOTENCY_CONFLICT,
    /** 写入可能已提交，须查询原键，不能盲重试新操作。 */
    WRITE_UNKNOWN,
    /** 后端读取失败。 */
    READ_FAILED,
    /** 存量 payload 与 JSON v1 契约不匹配。 */
    CORRUPT_DOCUMENT;

    /** 返回错误分类；无状态，不修改数据。 */
    @Override public ErrorCategory category() { return ErrorCategory.DATA_ACCESS; }
    /** 返回稳定代码；无状态，不修改数据。 */
    @Override public String code() { return "ZERO-DOCUMENT-" + name().replace('_', '-'); }
    /** 返回非敏感说明；无状态，不修改数据。 */
    @Override public String message() { return name(); }
}

