package group.zn.zero.security;

import java.time.Instant;
import java.util.Map;

/**
 * 与 zeroServer 安全上下文绑定的 OIDC 会话。
 *
 * @author zn
 */
public record OidcSession(
        String sessionId,
        SecurityContext securityContext,
        Instant expiresAt,
        Map<String, String> attributes) {

    /**
     * 冻结会话并校验到期时间。
     *
     * @throws IllegalArgumentException sessionId 非法时抛出。
     * @throws NullPointerException 必填字段为空时抛出。
     */
    public OidcSession {
        SecurityValues.require(sessionId, "sessionId", 256);
        java.util.Objects.requireNonNull(securityContext, "securityContext");
        java.util.Objects.requireNonNull(expiresAt, "expiresAt");
        attributes = SecurityValues.safeAttributes(java.util.Objects.requireNonNull(attributes, "attributes"));
    }
    /** 日志摘要隐藏认证材料与身份数据。 */
    @Override public String toString() { return "OidcSession[redacted]"; }
}
