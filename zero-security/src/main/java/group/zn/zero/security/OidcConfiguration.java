package group.zn.zero.security;

import java.time.Duration;
import java.util.Objects;
import java.util.Set;

/**
 * OIDC 客户端的安全约束。
 *
 * @author zn
 */
public record OidcConfiguration(
        String issuer,
        String clientId,
        String audience,
        Set<String> scopes,
        Duration sessionTtl,
        Duration clockSkew) {

    /**
     * 使用 audience 兼作 clientId 的兼容构造器，适用于仅有单一标识的原型配置。
     *
     * @param issuer issuer；不可为空。
     * @param audience client/audience 标识；不可为空。
     * @param scopes scope 集合；不可为空。
     * @param sessionTtl 会话时长；必须为正。
     * @param clockSkew 时钟偏差；不可为负。
     */
    public OidcConfiguration(
            final String issuer,
            final String audience,
            final Set<String> scopes,
            final Duration sessionTtl,
            final Duration clockSkew) {
        this(issuer, audience, audience, scopes, sessionTtl, clockSkew);
    }

    /**
     * 创建配置并冻结 scope 集合。
     *
     * @throws IllegalArgumentException 时长不是正数或 issuer/audience 非法时抛出。
     * @throws NullPointerException 必填字段为空时抛出。
     */
    public OidcConfiguration {
        OidcProviderMetadata.validateIssuer(issuer);
        SecurityValues.require(clientId, "clientId", 256);
        SecurityValues.require(audience, "audience", 256);
        Objects.requireNonNull(scopes, "scopes");
        if (scopes.isEmpty()) {
            throw new IllegalArgumentException("scopes must not be empty");
        }
        scopes = Set.copyOf(scopes);
        scopes.forEach(scope -> SecurityValues.require(scope, "scope", 128));
        requirePositive(sessionTtl, "sessionTtl");
        requireNonNegative(clockSkew, "clockSkew");
    }

    private static void requirePositive(final Duration value, final String name) {
        Objects.requireNonNull(value, name);
        if (value.isZero() || value.isNegative()) {
            throw new IllegalArgumentException(name + " must be positive");
        }
    }

    private static void requireNonNegative(final Duration value, final String name) {
        Objects.requireNonNull(value, name);
        if (value.isNegative()) {
            throw new IllegalArgumentException(name + " must not be negative");
        }
    }
}
