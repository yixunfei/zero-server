package group.zn.zero.security;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.net.URI;
import java.time.Duration;
import java.time.Instant;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import org.junit.jupiter.api.Test;

/**
 * OIDC discovery、claims 边界和会话绑定契约测试。
 *
 * @author zn
 */
class OidcAdapterTest {

    private static final Instant NOW = Instant.parse("2026-10-16T00:00:00Z");

    /** HTTP(S) 身份端点必须包含主机。 */
    @Test
    void rejectsHostlessProviderAddresses() {
        assertThrows(IllegalArgumentException.class, () -> new OidcConfiguration(
                "https:issuer", "client", Set.of("openid"), Duration.ofMinutes(1), Duration.ZERO));
        var valid = metadata();
        assertThrows(IllegalArgumentException.class, () -> new OidcProviderMetadata(
                valid.issuer(), URI.create("https:/authorize"), valid.tokenEndpoint(), valid.jwksUri(), null));
    }

    /** 验证 Authorization Code + PKCE 参数和成功会话绑定。 */
    @Test
    void authenticatesAndBindsVerifiedClaims() {
        OidcProviderMetadata metadata = metadata();
        OidcConfiguration configuration = new OidcConfiguration(
                "https://issuer.example", "client-1", "game-api", Set.of("openid"),
                Duration.ofMinutes(30), Duration.ofSeconds(5));
        var sessionSeconds = new java.util.concurrent.atomic.AtomicLong(300);
        OidcAdapter adapter = new OidcAdapter(
                configuration,
                new OidcDiscoveryClient() {
                    @Override
                    public java.util.concurrent.CompletionStage<OidcProviderMetadata> discover(final String issuer) {
                        return CompletableFuture.completedFuture(metadata);
                    }

                    @Override
                    public java.util.concurrent.CompletionStage<OidcJwks> fetchJwks(final URI jwksUri) {
                        return CompletableFuture.completedFuture(new OidcJwks(Set.of("kid-1"), NOW));
                    }
                },
                (request, discovered) -> CompletableFuture.completedFuture(
                        new OidcTokenResponse("id-token", "access-token", NOW.plusSeconds(300))),
                (token, discovered, jwks) -> new OidcClaims(
                        discovered.issuer(), "user-1", Set.of("game-api"), NOW,
                        NOW.plusSeconds(300), "nonce-1", Map.of("tenant", "test")),
                (claims, response, now) -> new OidcSession(
                        "session-1", new SecurityContext(
                                claims.subject(), now, now.plusSeconds(300), "web", "peer", "source",
                                "trace", "correlation", Set.of(), Map.of()), now.plusSeconds(sessionSeconds.get()),
                        claims.attributes()),
                java.time.Clock.fixed(NOW, java.time.ZoneOffset.UTC));

        URI authorization = adapter.authorizationUri(
                metadata, "state-1", "challenge-1", URI.create("https://app.example/callback"), "nonce-1");
        assertTrue(authorization.toString().contains("client_id=client-1"));
        assertThrows(Exception.class, () -> adapter.authenticate(new OidcAuthenticationRequest(
                "code-1", "attacker-state", "state-1", "verifier-1", URI.create("https://app.example/callback"), "nonce-1"))
                .toCompletableFuture().join());
        var request = new OidcAuthenticationRequest("code-1", "state-1", "state-1", "verifier-1",
                URI.create("https://app.example/callback"), "nonce-1");
        OidcSession session = adapter.authenticate(request).toCompletableFuture().join();
        assertEquals("user-1", session.securityContext().subject());
        assertEquals("test", session.attributes().get("tenant"));
        assertFalse(request.toString().contains("verifier-1"));
        assertFalse(session.toString().contains("session-1"));
        assertFalse(new OidcTokenResponse("id-token", "access-token", NOW).toString().contains("token"));
        sessionSeconds.set(configuration.sessionTtl().toSeconds() + 1);
        var failure = assertThrows(java.util.concurrent.CompletionException.class,
                () -> adapter.authenticate(request).toCompletableFuture().join());
        assertTrue(failure.getCause() instanceof SecurityException);
    }

    /** 验证 issuer、audience 和 nonce 任一不匹配都会失败关闭。 */
    @Test
    void rejectsUntrustedClaims() {
        OidcProviderMetadata metadata = metadata();
        OidcConfiguration configuration = new OidcConfiguration(
                "https://issuer.example", "client-1", "game-api", Set.of("openid"),
                Duration.ofMinutes(30), Duration.ZERO);
        OidcAdapter adapter = new OidcAdapter(
                configuration,
                new OidcDiscoveryClient() {
                    @Override
                    public java.util.concurrent.CompletionStage<OidcProviderMetadata> discover(final String issuer) {
                        return CompletableFuture.completedFuture(metadata);
                    }

                    @Override
                    public java.util.concurrent.CompletionStage<OidcJwks> fetchJwks(final URI jwksUri) {
                        return CompletableFuture.completedFuture(new OidcJwks(Set.of("kid-1"), NOW));
                    }
                },
                (request, discovered) -> CompletableFuture.completedFuture(
                        new OidcTokenResponse("id-token", "access-token", NOW.plusSeconds(300))),
                (token, discovered, jwks) -> new OidcClaims(
                        discovered.issuer(), "user-1", Set.of("other-api"), NOW,
                        NOW.plusSeconds(300), "wrong-nonce", Map.of()),
                (claims, response, now) -> {
                    throw new AssertionError("binder must not run for rejected claims");
                },
                java.time.Clock.fixed(NOW, java.time.ZoneOffset.UTC));

        Exception failure = assertThrows(Exception.class, () -> adapter.authenticate(
                new OidcAuthenticationRequest("code", "state", "state", "verifier",
                        URI.create("https://app.example/callback"), "nonce"))
                .toCompletableFuture().join());
        assertNotNull(failure);
        assertFalse(failure.getMessage() == null || failure.getMessage().isBlank());
    }

    private static OidcProviderMetadata metadata() {
        return new OidcProviderMetadata(
                "https://issuer.example",
                URI.create("https://issuer.example/authorize"),
                URI.create("https://issuer.example/token"),
                URI.create("https://issuer.example/jwks"),
                null);
    }
}
