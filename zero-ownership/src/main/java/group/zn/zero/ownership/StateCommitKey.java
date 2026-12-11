package group.zn.zero.ownership;

import java.util.Objects;

/** 一个资源代际内的持久提交收据键；不携带租约，不授予查询权限。 @author zn */
public record StateCommitKey(OwnershipResource resource, String requestId) {
    /** 资源不可空；请求ID不可空白且最多512个UTF-16单元，与受限协议/持久字段一致。 */
    public StateCommitKey {
        Objects.requireNonNull(resource, "resource");
        validateRequestId(requestId);
    }

    /** 提交与查询共享同一长度不变量，不在提交热点上额外分配键。 */
    static void validateRequestId(final String value) {
        if (Objects.requireNonNull(value, "requestId").isBlank() || value.length() > 512) {
            throw new IllegalArgumentException("requestId must contain 1..512 characters");
        }
    }
}
