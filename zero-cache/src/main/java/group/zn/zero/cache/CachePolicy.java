package group.zn.zero.cache;

import java.time.Duration;
import java.util.Objects;

/**
 * 缓存策略。
 *
 * @param ttl 正常缓存有效期。
 * @param negativeTtl 负缓存有效期。
 * @param ttlJitter TTL 抖动上限。
 * @param maxLocalEntries 本地缓存最大条目数。
 * @param maxConcurrentLoads 最大并发加载数。
 * @param allowStaleOnBackendFailure 保留的配置校验位；目前只允许 false，true 明确拒绝。
 * @param loadTimeout 单次加载最长等待时间；必须为正数。
 * @param writeTimeout 已准入写入的观察期限；结果超时不撤销物理写入，必须为正数。
 * @author zn
 */
public record CachePolicy(
        Duration ttl,
        Duration negativeTtl,
        Duration ttlJitter,
        int maxLocalEntries,
        int maxConcurrentLoads,
        boolean allowStaleOnBackendFailure,
        Duration loadTimeout,
        Duration writeTimeout) {

    /** 默认加载观察期限。实际加载完成后才归还并发许可。 */
    public static final Duration DEFAULT_LOAD_TIMEOUT = Duration.ofSeconds(3);

    /** 默认写入观察期限；不是后端取消期限。 */
    public static final Duration DEFAULT_WRITE_TIMEOUT = Duration.ofSeconds(3);

    /**
     * 使用默认加载超时创建缓存策略；策略不可变，可并发共享。
     * @param ttl 正常缓存有效期。
     * @param negativeTtl 负缓存有效期。
     * @param ttlJitter TTL 抖动上限。
     * @param maxLocalEntries 本地容量。
     * @param maxConcurrentLoads 并发加载上限。
     * @param allowStaleOnBackendFailure 目前只允许 false；尚未实现有界旧值回退。
     * @throws IllegalArgumentException 当时间或容量不合法时抛出。
     */
    public CachePolicy(final Duration ttl, final Duration negativeTtl, final Duration ttlJitter,
            final int maxLocalEntries, final int maxConcurrentLoads, final boolean allowStaleOnBackendFailure) {
        this(ttl, negativeTtl, ttlJitter, maxLocalEntries, maxConcurrentLoads,
                allowStaleOnBackendFailure, DEFAULT_LOAD_TIMEOUT, DEFAULT_WRITE_TIMEOUT);
    }

    /**
     * 默认缓存有效期。
     */
    public static final Duration DEFAULT_TTL = Duration.ofMinutes(5);

    /**
     * 默认负缓存有效期。
     */
    public static final Duration DEFAULT_NEGATIVE_TTL = Duration.ofSeconds(30);

    /**
     * 默认 TTL 抖动。
     */
    public static final Duration DEFAULT_TTL_JITTER = Duration.ofSeconds(5);

    /**
     * 默认本地缓存最大条目数。
     */
    public static final int DEFAULT_MAX_LOCAL_ENTRIES = 100_000;

    /**
     * 默认最大并发加载数。
     */
    public static final int DEFAULT_MAX_CONCURRENT_LOADS = 4096;

    /**
     * 创建缓存策略。
     *
     * @throws NullPointerException 当有效期为空时抛出。
     * @throws IllegalArgumentException 当有效期、容量或并发数非法时抛出。
     */
    public CachePolicy {
        if (allowStaleOnBackendFailure) {
            throw new IllegalArgumentException("allowStaleOnBackendFailure=true is not supported");
        }
        ttl = positive(ttl, "ttl");
        negativeTtl = positive(negativeTtl, "negativeTtl");
        ttlJitter = nonNegative(ttlJitter, "ttlJitter");
        loadTimeout = positive(loadTimeout, "loadTimeout");
        writeTimeout = positive(writeTimeout, "writeTimeout");
        loadTimeout.toNanos();
        writeTimeout.toNanos();
        if (maxLocalEntries <= 0) {
            throw new IllegalArgumentException("maxLocalEntries must be positive");
        }
        if (maxConcurrentLoads <= 0) {
            throw new IllegalArgumentException("maxConcurrentLoads must be positive");
        }
    }

    /**
     * 创建默认策略。
     *
     * @return 默认缓存策略；不可为空；线程安全。
     */
    public static CachePolicy defaults() {
        return new CachePolicy(
                DEFAULT_TTL,
                DEFAULT_NEGATIVE_TTL,
                DEFAULT_TTL_JITTER,
                DEFAULT_MAX_LOCAL_ENTRIES,
                DEFAULT_MAX_CONCURRENT_LOADS,
                false);
    }

    /**
     * 使用指定 TTL 创建策略。
     *
     * @param ttl 正常缓存有效期；不可为空且必须大于 0。
     * @param negativeTtl 负缓存有效期；不可为空且必须大于 0。
     * @return 缓存策略；不可为空；线程安全。
     */
    public static CachePolicy of(final Duration ttl, final Duration negativeTtl) {
        return new CachePolicy(
                ttl,
                negativeTtl,
                DEFAULT_TTL_JITTER,
                DEFAULT_MAX_LOCAL_ENTRIES,
                DEFAULT_MAX_CONCURRENT_LOADS,
                false);
    }

    private static Duration positive(final Duration duration, final String name) {
        Duration current = Objects.requireNonNull(duration, name);
        if (current.isZero() || current.isNegative()) {
            throw new IllegalArgumentException(name + " must be positive");
        }
        return current;
    }

    private static Duration nonNegative(final Duration duration, final String name) {
        Duration current = Objects.requireNonNull(duration, name);
        if (current.isNegative()) {
            throw new IllegalArgumentException(name + " must not be negative");
        }
        return current;
    }
}
