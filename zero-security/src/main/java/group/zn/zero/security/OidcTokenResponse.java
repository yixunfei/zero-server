package group.zn.zero.security;

import java.time.Instant;

/**
 * Authorization Code 交换结果。
 *
 * @author zn
 */
public record OidcTokenResponse(String idToken, String accessToken, Instant expiresAt) {

    /**
     * 校验 token 响应，不保留 refresh token 等长期秘密。
     *
     * @throws IllegalArgumentException token 为空或过期时间非法时抛出。
     * @throws NullPointerException 必填字段为空时抛出。
     */
    public OidcTokenResponse {
        SecurityValues.require(idToken, "idToken", 16384);
        SecurityValues.require(accessToken, "accessToken", 16384);
        if (expiresAt == null) {
            throw new NullPointerException("expiresAt");
        }
    }
    /** 日志摘要隐藏认证材料与身份数据。 */
    @Override public String toString() { return "OidcTokenResponse[redacted]"; }
}
