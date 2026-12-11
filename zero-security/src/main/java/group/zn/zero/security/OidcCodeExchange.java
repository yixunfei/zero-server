package group.zn.zero.security;

import java.util.concurrent.CompletionStage;

/**
 * Authorization Code token 交换 SPI。
 *
 * @author zn
 */
@FunctionalInterface
public interface OidcCodeExchange {

    /**
     * 使用 discovery token endpoint 交换一次性 code。
     *
     * @param request 登录请求；不可为空。
     * @param metadata discovery 文档；不可为空。
     * @return token 响应；不可为空。
     */
    CompletionStage<OidcTokenResponse> exchange(OidcAuthenticationRequest request, OidcProviderMetadata metadata);
}
