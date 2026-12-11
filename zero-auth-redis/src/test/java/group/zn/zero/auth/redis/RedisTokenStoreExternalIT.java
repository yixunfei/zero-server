package group.zn.zero.auth.redis;

import group.zn.zero.auth.AuthErrorCode;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.redis.RedisDriverSettings;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assumptions.assumeTrue;

/** 真实 Redis ACL 与权威 token 契约；环境未指定时显式跳过。 @author zn */
final class RedisTokenStoreExternalIT {
    /** 写口签发、只读校验、撤销与多会话隔离。 */
    @Test void independentClientsObserveRevocationAndReadOnlyAcl() {
        String login = System.getenv("ZERO_LOGIN_REDIS_URI");
        String game = System.getenv("ZERO_GAME_REDIS_URI");
        assumeTrue(login != null && game != null, "explicit external Redis credentials required");
        String namespace = "test_" + UUID.randomUUID().toString().replace("-", "");
        String player = UUID.randomUUID().toString();
        try (var writer = new RedisTokenStore(new RedisDriverSettings(login), namespace, 10000);
             var reader = new RedisTokenStore(new RedisDriverSettings(game), namespace, 10000)) {
            var first = writer.issue(player);
            var second = writer.issue(player);
            assertEquals(player, reader.verify(first.token()).playerId());
            assertEquals(AuthErrorCode.AUTH_BACKEND_UNAVAILABLE,
                    assertThrows(ZeroException.class, () -> reader.issue(player)).errorCode());
            writer.revoke(first.token());
            assertEquals(AuthErrorCode.SESSION_UNAVAILABLE,
                    assertThrows(ZeroException.class, () -> reader.verify(first.token())).errorCode());
            assertEquals(player, reader.verify(second.token()).playerId());
            writer.revoke(second.token());
            writer.limit("account:test", 1, 10000);
            assertEquals(AuthErrorCode.AUTH_RATE_LIMITED,
                    assertThrows(ZeroException.class, () -> writer.limit("account:test", 1, 10000)).errorCode());
        }
    }
}
