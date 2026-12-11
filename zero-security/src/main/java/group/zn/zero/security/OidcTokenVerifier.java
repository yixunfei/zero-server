package group.zn.zero.security;

/**
 * OIDC ID Token 签名与 claims 验证 SPI。
 *
 * @author zn
 */
@FunctionalInterface
public interface OidcTokenVerifier {

    /**
     * 验证签名并解析 claims。实现必须拒绝未知算法和未知 kid。
     *
     * @param idToken ID Token；不可为空。
     * @param metadata discovery 文档；不可为空。
     * @param jwks JWKS 快照；不可为空。
     * @return 已验证 claims；不可为空。
     */
    OidcClaims verify(String idToken, OidcProviderMetadata metadata, OidcJwks jwks);
}
