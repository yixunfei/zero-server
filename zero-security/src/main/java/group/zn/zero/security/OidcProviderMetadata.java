package group.zn.zero.security;

import java.net.URI;
import java.util.Objects;

/**
 * OIDC discovery 文档的受限、不可变表示。
 *
 * <p>该类型只描述端点，不负责下载、缓存或验证签名。具体身份平台通过
 * {@link OidcDiscoveryClient} 注入，避免核心安全模块绑定某个供应商。
 *
 * @author zn
 */
public record OidcProviderMetadata(
        String issuer,
        URI authorizationEndpoint,
        URI tokenEndpoint,
        URI jwksUri,
        URI userInfoEndpoint) {

    /**
     * 校验 discovery 文档端点。
     *
     * @throws IllegalArgumentException issuer 或端点不是 HTTP(S) 地址时抛出。
     * @throws NullPointerException 必填字段为空时抛出。
     */
    public OidcProviderMetadata {
        validateIssuer(issuer);
        validateUri(authorizationEndpoint, "authorizationEndpoint");
        validateUri(tokenEndpoint, "tokenEndpoint");
        validateUri(jwksUri, "jwksUri");
        if (userInfoEndpoint != null) {
            validateUri(userInfoEndpoint, "userInfoEndpoint");
        }
    }

    private static void validateUri(final URI value, final String name) {
        Objects.requireNonNull(value, name);
        String scheme = value.getScheme();
        if (!("https".equalsIgnoreCase(scheme) || "http".equalsIgnoreCase(scheme))
                || value.getHost() == null || value.getUserInfo() != null || value.getFragment() != null) {
            throw new IllegalArgumentException(name + " must be an HTTP(S) URI without credentials or fragment");
        }
    }

    static void validateIssuer(final String value) {
        SecurityValues.require(value, "issuer", 2048);
        URI uri = URI.create(value);
        validateUri(uri, "issuer");
        if (uri.getQuery() != null) {
            throw new IllegalArgumentException("issuer must be an HTTP(S) URI without credentials, query or fragment");
        }
    }
}
