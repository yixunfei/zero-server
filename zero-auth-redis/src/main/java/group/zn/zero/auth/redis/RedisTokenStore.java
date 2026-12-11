package group.zn.zero.auth.redis;

import group.zn.zero.auth.AuthErrorCode;
import group.zn.zero.auth.TokenGrant;
import group.zn.zero.auth.TokenIdentity;
import group.zn.zero.auth.TokenStore;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.redis.RedisDriverClientFactory;
import group.zn.zero.data.redis.RedisDriverSettings;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.time.Duration;
import java.util.Base64;
import java.util.HexFormat;
import java.util.List;
import java.util.Objects;
import java.util.UUID;
import redis.clients.jedis.RedisClient;

/** Redis 权威会话；仅保存 token 摘要，使用 Redis 时间和原子 TTL。 @author zn */
public final class RedisTokenStore implements TokenStore, AutoCloseable {
    /** token 签发和到期时间以 Redis 时间为准。 */
    private static final String ISSUE = "local t=redis.call('TIME'); "
            + "local e=t[1]*1000+math.floor(t[2]/1000)+tonumber(ARGV[2]); "
            + "if redis.call('SET',KEYS[1],ARGV[1]..'|'..e,'NX','PX',ARGV[2]) then return e end; return 0";
    /** 原子计数与窗口初始化，避免 INCR 成功而 EXPIRE 失败。 */
    private static final String LIMIT = "local n=redis.call('INCR',KEYS[1]); "
            + "if n==1 then redis.call('PEXPIRE',KEYS[1],ARGV[1]) end; return n";
    /** 本实例拥有的客户端。 */
    private final RedisClient client;
    /** 应用隔离前缀。 */
    private final String prefix;
    /** token TTL 毫秒。 */
    private final long ttlMillis;
    /** 并发安全随机源。 */
    private final SecureRandom random = new SecureRandom();

    /** 创建客户端；线程安全调用，生命周期由组合根管理。 @param settings Redis 配置。
     * @param application ASCII 应用隔离名。 @param ttlMillis 1ms–24h。
     * @throws IllegalArgumentException 配置非法。 */
    public RedisTokenStore(final RedisDriverSettings settings, final String application, final long ttlMillis) {
        Objects.requireNonNull(application, "application");
        if (!application.matches("[a-zA-Z0-9_-]{1,64}") || ttlMillis < 1 || ttlMillis > 86400000) {
            throw new IllegalArgumentException("invalid token namespace or TTL");
        }
        this.prefix = "zero:auth:" + application + ":";
        this.ttlMillis = ttlMillis;
        this.client = RedisDriverClientFactory.create(settings, Duration.ofSeconds(2));
    }

    /** 原子写入新 token；线程安全、同步 IO。 @param playerId UUID 玩家 ID。 @return 明文凭据仅交付调用方。
     * @throws ZeroException 存储失败时不返回凭据。 */
    @Override public TokenGrant issue(final String playerId) {
        UUID.fromString(playerId);
        byte[] bytes = new byte[32];
        random.nextBytes(bytes);
        String token = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
        try {
            long expires = ((Number) client.eval(ISSUE, List.of(tokenKey(token)),
                    List.of(playerId, Long.toString(ttlMillis)))).longValue();
            if (expires <= 0) throw AuthErrorCode.AUTH_BACKEND_UNAVAILABLE.failure();
            return new TokenGrant(token, new TokenIdentity(playerId, expires));
        } catch (RuntimeException error) {
            throw AuthErrorCode.AUTH_BACKEND_UNAVAILABLE.failure();
        }
    }

    /** 每次直接 GET，Redis TTL 是过期判定权威；线程安全、同步 IO。 @param token token。
     * @return 当前有效身份。 @throws ZeroException 未找到、值损坏或后端不可用。 */
    @Override public TokenIdentity verify(final String token) {
        String key = tokenKey(token);
        String value;
        try { value = client.get(key); }
        catch (RuntimeException error) { throw AuthErrorCode.AUTH_BACKEND_UNAVAILABLE.failure(); }
        if (value == null) throw AuthErrorCode.SESSION_UNAVAILABLE.failure();
        try {
            String[] parts = value.split("\\|", -1);
            if (parts.length != 2) throw new IllegalArgumentException("invalid identity");
            String player = UUID.fromString(parts[0]).toString();
            long expiry = Long.parseLong(parts[1]);
            if (expiry <= 0) throw new IllegalArgumentException("invalid expiry");
            return new TokenIdentity(player, expiry);
        } catch (IllegalArgumentException error) {
            throw AuthErrorCode.AUTH_BACKEND_UNAVAILABLE.failure();
        }
    }

    /** 删除给定凭据；线程安全、幂等。 @param token token。 @throws ZeroException 后端故障。 */
    @Override public void revoke(final String token) {
        String key = tokenKey(token);
        try { client.del(key); }
        catch (RuntimeException error) { throw AuthErrorCode.AUTH_BACKEND_UNAVAILABLE.failure(); }
    }

    /** 固定窗口限流；线程安全、同步 IO。 @param subject IP/账号。 @param limit 上限。
     * @param windowMillis 窗口。 @throws ZeroException 超限或后端不可用。 */
    @Override public void limit(final String subject, final int limit, final long windowMillis) {
        if (limit < 1 || windowMillis < 1) throw new IllegalArgumentException("invalid rate budget");
        long count;
        try {
            count = ((Number) client.eval(LIMIT, List.of(prefix + "rate:" + digest(subject)),
                    List.of(Long.toString(windowMillis)))).longValue();
        } catch (RuntimeException error) { throw AuthErrorCode.AUTH_BACKEND_UNAVAILABLE.failure(); }
        if (count > limit) throw AuthErrorCode.AUTH_RATE_LIMITED.failure();
    }

    private String tokenKey(final String token) {
        if (token == null || !token.matches("[A-Za-z0-9_-]{43}")) {
            throw AuthErrorCode.SESSION_UNAVAILABLE.failure();
        }
        return prefix + "token:" + digest(token);
    }

    private static String digest(final String text) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256")
                    .digest(text.getBytes(StandardCharsets.UTF_8)));
        } catch (NoSuchAlgorithmException error) { throw new IllegalStateException("SHA-256 unavailable", error); }
    }

    /** 关闭自有连接；只在组合根排空调用后执行，不得与 IO 并发。 */
    @Override public void close() { client.close(); }
}
