package group.zn.zero.security;

import java.time.Instant;

/**
 * 将已验证 OIDC claims 绑定到应用会话的 SPI。
 *
 * @author zn
 */
@FunctionalInterface
public interface OidcSessionBinder {

    /**
     * 创建应用安全会话。会话和安全上下文均须晚于 now 到期，且不得超出配置的 sessionTtl。
     *
     * @param claims 已验证 claims；不可为空。
     * @param response token 响应；不可为空。
     * @param now 当前时间；不可为空。
     * @return 已绑定会话；不可为空。
     */
    OidcSession bind(OidcClaims claims, OidcTokenResponse response, Instant now);
}
