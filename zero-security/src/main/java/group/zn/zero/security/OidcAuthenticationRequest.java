package group.zn.zero.security;

import java.net.URI;
import java.util.Objects;

/**
 * OIDC Authorization Code + PKCE 登录请求。
 *
 * @author zn
 */
public record OidcAuthenticationRequest(
        String code,
        String state,
        String expectedState,
        String codeVerifier,
        URI redirectUri,
        String nonce) {

    /**
     * 校验一次性登录参数。
     *
     * @throws IllegalArgumentException 参数含控制字符或过长时抛出。
     * @throws NullPointerException 必填字段为空时抛出。
     */
    public OidcAuthenticationRequest {
        SecurityValues.require(code, "code", 8192);
        SecurityValues.require(state, "state", 256);
        SecurityValues.require(expectedState, "expectedState", 256);
        SecurityValues.require(codeVerifier, "codeVerifier", 256);
        Objects.requireNonNull(redirectUri, "redirectUri");
        if (redirectUri.getFragment() != null || redirectUri.getUserInfo() != null) {
            throw new IllegalArgumentException("redirectUri must not include credentials or fragment");
        }
        SecurityValues.require(nonce, "nonce", 256);
    }
    /** 日志摘要隐藏认证材料与身份数据。 */
    @Override public String toString() { return "OidcAuthenticationRequest[redacted]"; }
}
