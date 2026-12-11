package group.zn.zero.auth;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.envelope.EnvelopeRepositoryFactory;
import group.zn.zero.data.repository.RepositoryDefinition;
import java.util.concurrent.CompletionException;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 认证业务契约：唯一性、稳定身份、秘密脱敏与故障关闭。 @author zn */
final class AccountServiceTest {
    /** 哈希带盐并拒绝篡改或错误密码。 */
    @Test void passwordHashIsSaltedAndVerifiable() {
        var hasher = new PasswordHasher();
        String first = hasher.hash("correct-password-123");
        String second = hasher.hash("correct-password-123");
        assertNotEquals(first, second);
        assertTrue(hasher.matches("correct-password-123", first));
        assertFalse(hasher.matches("correct-password-123", first + "$"));
        assertFalse(hasher.matches("incorrect-password", first));
        assertFalse(hasher.matches("correct-password-123", first.replace("$600000$", "$1$")));
        assertThrows(ZeroException.class, () -> hasher.hash("short"));
    }

    /** 重复注册不能覆盖账号，凭据错误不能触发 token 写入。 */
    @Test void repositoryCasProtectsStableIdentity() {
        try (var factory = EnvelopeRepositoryFactory.inMemory(Runnable::run)) {
            var tokens = new RecordingTokens();
            var service = new AccountService(factory.create(RepositoryDefinition.of(
                    "accounts", String.class, Account.class, new AccountCodec(), 1)), tokens, Runnable::run);
            String player = service.register("Alice", "correct-password-123", "local").toCompletableFuture().join();
            assertEquals(player, service.login("ALICE", "correct-password-123", "local")
                    .toCompletableFuture().join().identity().playerId());
            assertEquals(1, tokens.issued);
            assertCode(AuthErrorCode.ACCOUNT_EXISTS, () ->
                    service.register("alice", "another-password-123", "local").toCompletableFuture().join());
            assertCode(AuthErrorCode.AUTH_FAILED, () ->
                    service.login("alice", "incorrect-password", "local").toCompletableFuture().join());
            assertCode(AuthErrorCode.AUTH_FAILED, () ->
                    service.login("unknown", "incorrect-password", "local").toCompletableFuture().join());
            assertEquals(1, tokens.issued);
            tokens.unavailable = true;
            assertCode(AuthErrorCode.AUTH_BACKEND_UNAVAILABLE, () ->
                    service.login("alice", "correct-password-123", "local").toCompletableFuture().join());
        }
    }

    /** 凭据实体的字符串形式必须脱敏。 */
    @Test void secretsAreNotLoggedByValueObjects() {
        assertFalse(new Account("alice", 1, "player", "hash-secret").toString().contains("hash-secret"));
        assertFalse(new TokenGrant("token-secret", new TokenIdentity("player", 1)).toString().contains("token-secret"));
    }

    private void assertCode(AuthErrorCode expected, Runnable action) {
        CompletionException failure = assertThrows(CompletionException.class, action::run);
        assertEquals(expected, ((ZeroException) failure.getCause()).errorCode());
    }

    /** 认证池拒绝新任务时仍按异步接口返回统一故障。 */
    @Test void fullExecutorRejectsBothOperationsAsynchronously() {
        try (var factory = EnvelopeRepositoryFactory.inMemory(Runnable::run)) {
            var service = new AccountService(factory.create(RepositoryDefinition.of(
                    "accounts", String.class, Account.class, new AccountCodec(), 1)), new RecordingTokens(),
                    task -> { throw new java.util.concurrent.RejectedExecutionException(); });
            assertCode(AuthErrorCode.AUTH_BACKEND_UNAVAILABLE, () ->
                    service.register("alice", "correct-password-123", "local").toCompletableFuture().join());
            assertCode(AuthErrorCode.AUTH_BACKEND_UNAVAILABLE, () ->
                    service.login("alice", "correct-password-123", "local").toCompletableFuture().join());
        }
    }

    /** 同步 token 测试替身，不用于生产。 */
    private static final class RecordingTokens implements TokenStore {
        /** 成功签发数量。 */ private int issued;
        /** 故障注入。 */ private boolean unavailable;
        @Override public TokenGrant issue(String playerId) {
            if (unavailable) throw AuthErrorCode.AUTH_BACKEND_UNAVAILABLE.failure();
            issued++;
            return new TokenGrant("test-token", new TokenIdentity(playerId, 900000));
        }
        @Override public TokenIdentity verify(String token) { throw new UnsupportedOperationException(); }
        @Override public void revoke(String token) { throw new UnsupportedOperationException(); }
        @Override public void limit(String subject, int limit, long windowMillis) {
            if (unavailable) throw AuthErrorCode.AUTH_BACKEND_UNAVAILABLE.failure();
        }
    }
}

