package group.zn.zero.hotupdate.cglib;

import java.time.Instant;
import java.util.Objects;

/**
 * CGLIB 修复审计记录。
 *
 * @author zn
 */
public record CglibPatchAudit(
        String operationId,
        String operator,
        String targetClass,
        CglibPatchResult.Status status,
        Instant occurredAt,
        String message) {

    /**
     * 校验审计字段。
     *
     * @throws NullPointerException 必填字段为空时抛出。
     */
    public CglibPatchAudit {
        Objects.requireNonNull(operationId, "operationId");
        Objects.requireNonNull(operator, "operator");
        Objects.requireNonNull(targetClass, "targetClass");
        Objects.requireNonNull(status, "status");
        Objects.requireNonNull(occurredAt, "occurredAt");
        Objects.requireNonNull(message, "message");
    }
}
