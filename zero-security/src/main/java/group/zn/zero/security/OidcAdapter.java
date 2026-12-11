package group.zn.zero.security;

import java.net.URI;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.time.Clock;
import java.time.Instant;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;

/**
 * 传输中立的 OIDC Authorization Code + PKCE 适配器。
 *
 * <p>该实现负责 discovery、JWKS 快照、claims 边界和会话绑定；HTTP、JWT 算法和
 * 供应商凭证必须通过 SPI 注入。默认不缓存密钥，调用方可在 discovery adapter 中实现缓存与轮换。
 *
 * @author zn
 */
public final class OidcAdapter {

    private final OidcConfiguration configuration;
    private final OidcDiscoveryClient discoveryClient;
    private final OidcCodeExchange codeExchange;
    private final OidcTokenVerifier tokenVerifier;
    private final OidcSessionBinder sessionBinder;
    private final Clock clock;

    /**
     * 创建 OIDC 适配器。
     *
     * @param configuration 安全配置；不可为空。
     * @param discoveryClient discovery/JWKS SPI；不可为空。
     * @param codeExchange code 交换 SPI；不可为空。
     * @param tokenVerifier JWT 验证 SPI；不可为空。
     * @param sessionBinder 会话绑定 SPI；不可为空。
     */
    public OidcAdapter(
            final OidcConfiguration configuration,
            final OidcDiscoveryClient discoveryClient,
            final OidcCodeExchange codeExchange,
            final OidcTokenVerifier tokenVerifier,
            final OidcSessionBinder sessionBinder) {
        this(configuration, discoveryClient, codeExchange, tokenVerifier, sessionBinder, Clock.systemUTC());
    }

    OidcAdapter(
            final OidcConfiguration configuration,
            final OidcDiscoveryClient discoveryClient,
            final OidcCodeExchange codeExchange,
            final OidcTokenVerifier tokenVerifier,
            final OidcSessionBinder sessionBinder,
            final Clock clock) {
        this.configuration = Objects.requireNonNull(configuration, "configuration");
        this.discoveryClient = Objects.requireNonNull(discoveryClient, "discoveryClient");
        this.codeExchange = Objects.requireNonNull(codeExchange, "codeExchange");
        this.tokenVerifier = Objects.requireNonNull(tokenVerifier, "tokenVerifier");
        this.sessionBinder = Objects.requireNonNull(sessionBinder, "sessionBinder");
        this.clock = Objects.requireNonNull(clock, "clock");
    }

    /**
     * 构造授权地址。state、nonce 和 codeVerifier 的生成及持久化由调用方负责。
     *
     * @param metadata discovery 文档；不可为空。
     * @param state CSRF state；不可为空。
     * @param codeChallenge PKCE challenge；不可为空。
     * @param redirectUri 回调地址；不可为空。
     * @param nonce OIDC nonce；不可为空。
     * @return 带标准参数的授权地址；不可为空。
     */
    public URI authorizationUri(
            final OidcProviderMetadata metadata,
            final String state,
            final String codeChallenge,
            final URI redirectUri,
            final String nonce) {
        Objects.requireNonNull(metadata, "metadata");
        if (!configuration.issuer().equals(metadata.issuer())) throw new SecurityException("OIDC issuer mismatch");
        SecurityValues.require(state, "state", 256);
        SecurityValues.require(codeChallenge, "codeChallenge", 256);
        Objects.requireNonNull(redirectUri, "redirectUri");
        if (redirectUri.getFragment() != null || redirectUri.getUserInfo() != null) {
            throw new IllegalArgumentException("redirectUri must not include credentials or fragment");
        }
        SecurityValues.require(nonce, "nonce", 256);
        String separator = metadata.authorizationEndpoint().getQuery() == null ? "?" : "&";
        String query = "response_type=code&client_id=" + encode(configuration.clientId())
                + "&redirect_uri=" + encode(redirectUri.toString())
                + "&scope=" + encode(String.join(" ", configuration.scopes()))
                + "&state=" + encode(state)
                + "&nonce=" + encode(nonce)
                + "&code_challenge=" + encode(codeChallenge)
                + "&code_challenge_method=S256";
        return URI.create(metadata.authorizationEndpoint() + separator + query);
    }

    /**
     * 执行 discovery、code 交换、JWKS 获取、claims 校验和会话绑定。
     *
     * @param request Authorization Code 请求；不可为空。
     * @return 异步会话；不可为空。
     */
    public CompletionStage<OidcSession> authenticate(final OidcAuthenticationRequest request) {
        Objects.requireNonNull(request, "request");
        if (!request.state().equals(request.expectedState())) {
            return CompletableFuture.failedFuture(new SecurityException("OIDC state validation failed"));
        }
        return discoveryClient.discover(configuration.issuer())
                .thenCompose(metadata -> verifyIssuer(metadata)
                        .thenCompose(ignored -> discoveryClient.fetchJwks(metadata.jwksUri())
                                .thenCompose(jwks -> codeExchange.exchange(request, metadata)
                                        .thenApply(response -> validateAndBind(request, metadata, jwks, response)))))
                .exceptionallyCompose(exception -> {
                    CompletableFuture<OidcSession> failed = new CompletableFuture<>();
                    failed.completeExceptionally(unwrap(exception));
                    return failed;
                });
    }

    private CompletionStage<Void> verifyIssuer(final OidcProviderMetadata metadata) {
        if (!configuration.issuer().equals(metadata.issuer())) {
            return CompletableFuture.failedFuture(new SecurityException("OIDC issuer mismatch"));
        }
        return CompletableFuture.completedFuture(null);
    }

    private OidcSession validateAndBind(
            final OidcAuthenticationRequest request,
            final OidcProviderMetadata metadata,
            final OidcJwks jwks,
            final OidcTokenResponse response) {
        Objects.requireNonNull(response, "response");
        OidcClaims claims = tokenVerifier.verify(response.idToken(), metadata, jwks);
        Instant now = clock.instant();
        Instant earliest = now.minus(configuration.clockSkew());
        Instant latest = now.plus(configuration.clockSkew());
        if (!configuration.issuer().equals(claims.issuer())
                || !claims.audiences().contains(configuration.audience())
                || !claims.expiresAt().isAfter(earliest)
                || claims.issuedAt().isAfter(latest)
                || !request.nonce().equals(claims.nonce())) {
            throw new SecurityException("OIDC claims validation failed");
        }
        OidcSession session = Objects.requireNonNull(sessionBinder.bind(claims, response, now), "bound session");
        if (!withinSessionLifetime(now, session.expiresAt())
                || !withinSessionLifetime(now, session.securityContext().expiresAt())) {
            throw new SecurityException("OIDC session lifetime exceeds configured bounds");
        }
        return session;
    }

    private boolean withinSessionLifetime(final Instant now, final Instant expiresAt) {
        return expiresAt.isAfter(now)
                && java.time.Duration.between(now, expiresAt).compareTo(configuration.sessionTtl()) <= 0;
    }

    private static String encode(final String value) {
        return URLEncoder.encode(value, StandardCharsets.UTF_8);
    }

    private static Throwable unwrap(final Throwable exception) {
        if (exception instanceof CompletionException completion && completion.getCause() != null) {
            return completion.getCause();
        }
        return exception;
    }
}
