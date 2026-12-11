package group.zn.zero.security;

import java.net.URI;
import java.util.concurrent.CompletionStage;

/**
 * OIDC discovery 与 JWKS 获取 SPI。
 *
 * @author zn
 */
public interface OidcDiscoveryClient {

    /**
     * 获取并校验 discovery 文档。
     *
     * @param issuer 配置的 issuer；不可为空。
     * @return discovery 结果；不可为空。
     */
    CompletionStage<OidcProviderMetadata> discover(String issuer);

    /**
     * 获取当前 JWKS 快照。
     *
     * @param jwksUri discovery 文档中的 JWKS 地址；不可为空。
     * @return JWKS 快照；不可为空。
     */
    CompletionStage<OidcJwks> fetchJwks(URI jwksUri);
}
