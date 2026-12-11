package group.zn.zero.cache;

import group.zn.zero.core.error.ZeroException;
import java.time.Duration;
import java.util.Objects;
import java.util.Optional;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ConcurrentMap;
import java.util.concurrent.Semaphore;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Supplier;
import java.util.function.Function;

/**
 * 缓存加载协调器。
 *
 * <p>该协调器按 key 做 singleflight，避免热点 key 同时触发多次 loader。
 *
 * @param <K> 缓存键类型。
 * @param <V> 缓存值类型。
 * @author zn
 */
public final class CacheLoadCoordinator<K, V> {

    /**
     * 单次加载最长等待时间。
     */
    private final long loadTimeoutNanos;

    /**
     * 加载容量许可。
     */
    private final Semaphore loadPermits;

    /**
     * 正在加载的 key。
     */
    private final ConcurrentMap<K, CompletableFuture<Optional<V>>> loading = new ConcurrentHashMap<>();

    /**
     * 拒绝次数。
     */
    private final AtomicLong rejectedCount = new AtomicLong();

    /**
     * 创建缓存加载协调器。
     *
     * @param maxConcurrentLoads 最大并发加载数；必须大于 0。
     * @throws IllegalArgumentException 当并发数非法时抛出。
     */
    public CacheLoadCoordinator(final int maxConcurrentLoads) {
        this(maxConcurrentLoads, CachePolicy.DEFAULT_LOAD_TIMEOUT);
    }

    /**
     * 创建有界单飞协调器；不创建线程池，使用 JDK 的 future 超时调度。
     * @param maxConcurrentLoads 最大并发加载数；必须为正数。
     * @param loadTimeout 单次加载等待上限；必须为正数。
     * @throws IllegalArgumentException 当容量或超时不合法时抛出。
     */
    public CacheLoadCoordinator(final int maxConcurrentLoads, final Duration loadTimeout) {
        if (maxConcurrentLoads <= 0) {
            throw new IllegalArgumentException("maxConcurrentLoads must be positive");
        }
        Objects.requireNonNull(loadTimeout, "loadTimeout");
        if (loadTimeout.isNegative() || loadTimeout.isZero()) {
            throw new IllegalArgumentException("loadTimeout must be positive");
        }
        this.loadTimeoutNanos = loadTimeout.toNanos();
        this.loadPermits = new Semaphore(maxConcurrentLoads);
    }

    /**
     * 获取加载结果。
     *
     * @param key 缓存键；不可为空。
     * @param loader 加载逻辑；不可为空。
     * @return 加载结果；不可为空；线程安全。
     * @throws ZeroException 当并发加载数超过限制时抛出，绑定 `CacheErrorCode.BACKPRESSURE_REJECTED`。
     */
    public CompletionStage<Optional<V>> getOrLoad(
            final K key,
            final Supplier<CompletionStage<Optional<V>>> loader) {
        return getOrLoad(key, loader, CompletableFuture::completedFuture);
    }

    /**
     * 单飞加载后仅由未超时的胜出结果执行一次回填；超时或取消后的迟到结果不回填。
     * @param key 缓存键；不可为空。
     * @param loader 加载逻辑；不可为空。
     * @param onLoaded 回填逻辑；不可为空；应快速返回异步结果。
     * @return 共享加载结果；不可为空；线程安全。等待超时或取消结束单飞组，
     *         已启动的加载或回填阶段完成后才归还许可。
     * @throws ZeroException 当并发容量耗尽时抛出。
     */
    public CompletionStage<Optional<V>> getOrLoad(final K key,
            final Supplier<CompletionStage<Optional<V>>> loader,
            final Function<Optional<V>, CompletionStage<Optional<V>>> onLoaded) {
        K currentKey = Objects.requireNonNull(key, "key");
        Objects.requireNonNull(loader, "loader");
        Objects.requireNonNull(onLoaded, "onLoaded");
        CompletableFuture<Optional<V>> existing = loading.get(currentKey);
        if (existing != null) {
            return existing;
        }
        CompletableFuture<Optional<V>> created = new CompletableFuture<>();
        // 同键的许可准入与登记必须原子完成；实际加载在映射锁外启动。
        var shared = loading.computeIfAbsent(currentKey, ignored -> {
            if (loadPermits.tryAcquire()) return created;
            rejectedCount.incrementAndGet();
            throw ZeroException.of(CacheErrorCode.BACKPRESSURE_REJECTED,
                    "cache loader rejected by maxConcurrentLoads", null);
        });
        if (shared != created) return shared;
        CompletableFuture<Optional<V>> boundedLoad = new CompletableFuture<>();
        CompletableFuture<Optional<V>> actualLoad = new CompletableFuture<>();
        created.whenComplete((ignored, ignoredFailure) -> {
            if (created.isCancelled()) {
                loading.remove(currentKey, created);
                boundedLoad.cancel(false);
            }
        });
        boundedLoad.orTimeout(loadTimeoutNanos, TimeUnit.NANOSECONDS).whenComplete((value, failure) -> {
            loading.remove(currentKey, created);
            relay(created, value, failure == null ? null : ZeroException.of(
                    CacheErrorCode.LOADER_FAILED, CacheErrorCode.LOADER_FAILED.message(), failure));
        });
        actualLoad.thenCompose(value -> {
            if (boundedLoad.isDone() || created.isCancelled()) return CompletableFuture.completedFuture(value);
            var backfill = new CompletableFuture<Optional<V>>();
            startActual(() -> onLoaded.apply(Objects.requireNonNull(value, "loader value")), backfill, boundedLoad);
            return backfill;
        }).whenComplete((value, failure) -> {
            loadPermits.release();
            relay(boundedLoad, value, failure);
        });
        startActual(loader, actualLoad, boundedLoad);
        return created;
    }

    /** 启动及观察真实阶段。缺少可观察的终态时，仅结束调用方等待。 */
    static <T> void startActual(final Supplier<CompletionStage<T>> operation,
            final CompletableFuture<T> actual, final CompletableFuture<?> observer) {
        CompletionStage<T> stage;
        try {
            stage = operation.get();
        } catch (RuntimeException | Error failure) {
            actual.completeExceptionally(failure);
            return;
        }
        try {
            Objects.requireNonNull(stage, "cache load stage").whenComplete((value, failure) -> relay(actual, value, failure));
        } catch (RuntimeException | Error failure) {
            observer.completeExceptionally(failure);
        }
    }

    static <T> void relay(final CompletableFuture<T> target, final T value, final Throwable failure) {
        if (failure == null) target.complete(value);
        else target.completeExceptionally(failure);
    }

    /**
     * 返回仍登记在等待组的 key 数量。已超时的实际加载仍可能占用许可。
     *
     * @return 等待组 key 数量；线程安全。
     */
    public int pendingCount() {
        return loading.size();
    }

    /**
     * 返回拒绝次数。
     *
     * @return 拒绝次数；线程安全。
     */
    public long rejectedCount() {
        return rejectedCount.get();
    }
}
