package group.zn.zero.data.redis;

import java.net.URI;
import java.time.Duration;
import java.util.Objects;
import java.util.Set;
import redis.clients.jedis.DefaultJedisClientConfig;
import redis.clients.jedis.ConnectionPoolConfig;
import redis.clients.jedis.HostAndPort;
import redis.clients.jedis.RedisClient;
import redis.clients.jedis.RedisClusterClient;
import redis.clients.jedis.util.JedisURIHelper;

/**
 * Redis driver client 创建工厂。
 *
 * <p>工厂从标准 Redis URI 保留 endpoint、身份、库号、协议与 SSL 语义，并显式覆盖连接和读超时。
 *
 * @author zn
 */
public final class RedisDriverClientFactory {

    private RedisDriverClientFactory() {
    }

    /**
     * 使用统一原生超时创建 Redis client。
     *
     * <p>Jedis 仅支持毫秒精度，小于一毫秒的正数会按一毫秒处理。
     *
     * @param settings Redis driver 连接配置；不可为空。
     * @param timeout 连接、socket 与阻塞 socket 超时；必须为正数。
     * @return Redis client；不可为空；调用方负责关闭；线程安全性由 Jedis 声明。
     * @throws NullPointerException 当配置或超时为空时抛出。
     * @throws IllegalArgumentException 当 URI 非法或超时非正数时抛出；异常不会回显 URI。
     */
    public static RedisClient create(final RedisDriverSettings settings, final Duration timeout) {
        RedisDriverSettings checkedSettings = Objects.requireNonNull(settings, "settings");
        URI uri = parseUri(checkedSettings);
        int timeoutMillis = nativeTimeoutMillis(timeout);
        try {
            return RedisClient.builder()
                    .hostAndPort(JedisURIHelper.getHostAndPort(uri))
                    .clientConfig(clientConfig(uri, timeoutMillis))
                    .build();
        } catch (RuntimeException ex) {
            throw new IllegalArgumentException("create Redis client failed");
        }
    }

    /**
     * 创建业务入口拥有的有界client；保留URI身份、库号、TLS与原生读写期限。
     *
     * <p>物理连接、借用等待均显式有界；不预热、不启用idle后台检查或JMX，不配置自动命令重试。
     * 返回client不表示已真实通信；调用方停止准入并排空后必须关闭。
     *
     * @param settings 显式Redis配置；不可为空。
     * @param timeout 借用、连接和原生读写期限；必须为正，最小一毫秒。
     * @param maximumConnections 物理连接上限，必须为1..1024。
     * @return 调用方独占关闭责任的client。
     */
    public static RedisClient createBounded(final RedisDriverSettings settings, final Duration timeout,
            final int maximumConnections) {
        var pool = boundedPoolConfig(timeout, maximumConnections);
        URI uri = parseUri(Objects.requireNonNull(settings, "settings"));
        int timeoutMillis = nativeTimeoutMillis(timeout);
        try {
            return RedisClient.builder()
                    .hostAndPort(JedisURIHelper.getHostAndPort(uri))
                    .clientConfig(clientConfig(uri, timeoutMillis))
                    .poolConfig(pool)
                    .build();
        } catch (RuntimeException failure) {
            throw new IllegalArgumentException("create bounded Redis client failed");
        }
    }

    /** Cluster 使用 0 号库，单节点连接池限制由调用者声明，重定向在选定读写期限内完成。 */
    public static RedisClusterClient createBoundedCluster(final RedisDriverSettings settings,
            final Set<HostAndPort> seeds, final Duration timeout, final int maximumConnectionsPerNode,
            final boolean readReplicas) {
        var pool = boundedPoolConfig(timeout, maximumConnectionsPerNode);
        var uri = parseUri(Objects.requireNonNull(settings, "settings"));
        if (JedisURIHelper.getDBIndex(uri) != 0 || seeds.isEmpty() || seeds.size() > 18) {
            throw new IllegalArgumentException("Redis Cluster requires database 0 and an explicit seed list");
        }
        int millis = nativeTimeoutMillis(timeout);
        var client = DefaultJedisClientConfig.builder().from(clientConfig(uri, millis));
        if (readReplicas) client.readOnlyForRedisClusterReplicas();
        try {
            return RedisClusterClient.builder().nodes(Set.copyOf(seeds)).clientConfig(client.build())
                    .poolConfig(pool).maxAttempts(3).maxTotalRetriesDuration(Duration.ofMillis(millis)).build();
        } catch (RuntimeException failure) {
            throw new IllegalArgumentException("create bounded Redis Cluster client failed");
        }
    }

    /** 纯池配置构造；先校验，再取得client/连接或后台资源。 */
    static ConnectionPoolConfig boundedPoolConfig(final Duration timeout, final int maximumConnections) {
        if (maximumConnections < 1 || maximumConnections > 1024) {
            throw new IllegalArgumentException("bounded pool capacity must be 1..1024");
        }
        int timeoutMillis = nativeTimeoutMillis(timeout);
        var pool = new ConnectionPoolConfig();
        pool.setMaxTotal(maximumConnections);
        pool.setMaxIdle(maximumConnections);
        pool.setMinIdle(0);
        pool.setMaxWait(Duration.ofMillis(timeoutMillis));
        pool.setBlockWhenExhausted(true);
        pool.setTestWhileIdle(false);
        pool.setTimeBetweenEvictionRuns(Duration.ofMillis(-1));
        pool.setJmxEnabled(false);
        return pool;
    }

    /**
     * 构造保留 URI 语义且应用原生超时的 Jedis client config。
     *
     * @param settings Redis driver 连接配置；不可为空。
     * @param timeout 原生超时；必须为正数。
     * @return Jedis client config；不可为空；不可变；线程安全。
     */
    static DefaultJedisClientConfig clientConfig(
            final RedisDriverSettings settings,
            final Duration timeout) {
        return clientConfig(parseUri(Objects.requireNonNull(settings, "settings")), nativeTimeoutMillis(timeout));
    }

    /**
     * 解析 Redis endpoint。
     *
     * @param settings Redis driver 连接配置；不可为空。
     * @return Redis endpoint；不可为空；不可变；线程安全。
     */
    static HostAndPort hostAndPort(final RedisDriverSettings settings) {
        try {
            return JedisURIHelper.getHostAndPort(parseUri(Objects.requireNonNull(settings, "settings")));
        } catch (RuntimeException ex) {
            throw new IllegalArgumentException("invalid Redis URI");
        }
    }

    private static DefaultJedisClientConfig clientConfig(final URI uri, final int timeoutMillis) {
        return DefaultJedisClientConfig.builder()
                .connectionTimeoutMillis(timeoutMillis)
                .socketTimeoutMillis(timeoutMillis)
                .blockingSocketTimeoutMillis(timeoutMillis)
                .user(JedisURIHelper.getUser(uri))
                .password(JedisURIHelper.getPassword(uri))
                .database(JedisURIHelper.getDBIndex(uri))
                .protocol(JedisURIHelper.getRedisProtocol(uri))
                .ssl(JedisURIHelper.isRedisSSLScheme(uri))
                .build();
    }

    private static URI parseUri(final RedisDriverSettings settings) {
        try {
            URI uri = URI.create(settings.uri());
            if (!JedisURIHelper.isValid(uri)) {
                throw new IllegalArgumentException("invalid Redis URI");
            }
            return uri;
        } catch (RuntimeException ex) {
            throw new IllegalArgumentException("invalid Redis URI");
        }
    }

    private static int nativeTimeoutMillis(final Duration timeout) {
        Duration checked = Objects.requireNonNull(timeout, "timeout");
        if (checked.isZero() || checked.isNegative()) {
            throw new IllegalArgumentException("timeout must be positive");
        }
        Duration maximum = Duration.ofMillis(Integer.MAX_VALUE);
        if (checked.compareTo(maximum) >= 0) {
            return Integer.MAX_VALUE;
        }
        return (int) Math.max(1L, checked.toMillis());
    }
}
