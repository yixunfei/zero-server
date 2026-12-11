package group.zn.zero.security;

import java.time.Instant;
import java.util.Map;
import java.util.Objects;
import java.util.Set;

/**
 * 已由适配层验证的 OIDC ID Token claims。
 *
 * <p>实现 {@link OidcTokenVerifier} 时必须先完成签名、issuer、audience 和有效期验证，
 * 调用方不应把此类型当作未验证 JWT 的容器。
 *
 * @author zn
 */
public record OidcClaims(
        String issuer,
        String subject,
        Set<String> audiences,
        Instant issuedAt,
        Instant expiresAt,
        String nonce,
        Map<String, String> attributes) {

    /**
     * 冻结 claims 并校验时间边界。
     *
     * @throws IllegalArgumentException subject 或时间范围非法时抛出。
     * @throws NullPointerException 必填字段为空时抛出。
     */
    public OidcClaims {
        SecurityValues.require(issuer, "issuer", 2048);
        SecurityValues.require(subject, "subject", 256);
        Objects.requireNonNull(audiences, "audiences");
        if (audiences.isEmpty()) {
            throw new IllegalArgumentException("audiences must not be empty");
        }
        audiences = Set.copyOf(audiences);
        audiences.forEach(audience -> SecurityValues.require(audience, "audience", 256));
        Objects.requireNonNull(issuedAt, "issuedAt");
        Objects.requireNonNull(expiresAt, "expiresAt");
        if (!expiresAt.isAfter(issuedAt)) {
            throw new IllegalArgumentException("expiresAt must be after issuedAt");
        }
        if (nonce != null) {
            SecurityValues.require(nonce, "nonce", 256);
        }
        attributes = SecurityValues.safeAttributes(Objects.requireNonNull(attributes, "attributes"));
    }
    /** 日志摘要隐藏认证材料与身份数据。 */
    @Override public String toString() { return "OidcClaims[redacted]"; }
}
