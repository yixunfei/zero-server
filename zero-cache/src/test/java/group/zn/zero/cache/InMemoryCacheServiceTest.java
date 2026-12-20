package group.zn.zero.cache;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import java.time.Duration;
import java.util.Optional;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;

/**
 * 本地内存缓存服务测试。
 *
 * @author zn
 */
class InMemoryCacheServiceTest {

    /** 首次查不到条目后，若原加载已经回填并退出单飞组，准入时应复用刚写好的值。 */
    @Test
    void completedLoadBetweenMissAndAdmissionDoesNotStartAnotherLoad() {
        var cache = new InMemoryCacheService<Object, String>();
        var source = new CompletableFuture<Optional<String>>();
        var lookups = new AtomicInteger();
        // 只在第二次请求的条目查找与单飞表查找之间完成原加载，不依赖线程调度。
        Object key = new Object() {
            @Override public int hashCode() {
                if (lookups.decrementAndGet() == 0) source.complete(Optional.of("first"));
                return 37;
            }
        };
        var first = cache.getOrLoad(key, ignored -> source);
        lookups.set(2);
        var second = cache.getOrLoad(key, ignored -> CompletableFuture.completedFuture(Optional.of("duplicate")));

        assertEquals(Optional.of("first"), second.toCompletableFuture().join());
        assertEquals(Optional.of("first"), first.toCompletableFuture().join());
        assertEquals(1, cache.statistics().loadCount());
    }

    /** 并发写入越过容量边界后恰好保留上限条目，更新条目排在写入顺序末端。 */
    @Test
    void concurrentWritersMaintainExactCapacity() throws Exception {
        CachePolicy policy = new CachePolicy(Duration.ofMinutes(1), Duration.ofMinutes(1),
                Duration.ZERO, 8, 32, false);
        var cache = new InMemoryCacheService<Integer, String>(policy);
        try (var executor = java.util.concurrent.Executors.newFixedThreadPool(8)) {
            var start = new java.util.concurrent.CountDownLatch(1);
            var writes = new java.util.ArrayList<java.util.concurrent.Future<?>>();
            for (int i = 0; i < 64; i++) {
                int key = i;
                writes.add(executor.submit(() -> {
                    try {
                        start.await();
                    } catch (InterruptedException failure) {
                        Thread.currentThread().interrupt();
                        throw new IllegalStateException(failure);
                    }
                    cache.put(key, "value").toCompletableFuture().join();
                }));
            }
            start.countDown();
            for (var write : writes) {
                write.get(3, java.util.concurrent.TimeUnit.SECONDS);
            }
        }
        assertEquals(8, cache.snapshot().size());
        for (int key = 100; key < 108; key++) {
            cache.put(key, "new").toCompletableFuture().join();
        }
        assertEquals(8, cache.snapshot().size());
        assertTrue(cache.snapshot().keySet().stream().allMatch(key -> key >= 100));
        cache.put(100, "updated").toCompletableFuture().join();
        cache.put(108, "last").toCompletableFuture().join();
        assertEquals(Optional.of("updated"), cache.get(100).toCompletableFuture().join());
        assertTrue(cache.get(101).toCompletableFuture().join().isEmpty());
    }

    /**
     * 验证自动加载、防击穿和版本号。
     */
    @Test
    void cacheShouldLoadOnceAndExposeVersion() {
        InMemoryCacheService<String, String> cache = new InMemoryCacheService<>(
                Duration.ofMinutes(1),
                Duration.ofMinutes(1));
        AtomicInteger loadCount = new AtomicInteger();
        CacheLoader<String, String> loader = CacheLoader.sync(key -> {
            loadCount.incrementAndGet();
            return Optional.of("value-" + key);
        });

        Optional<String> first = cache.getOrLoad("player-1", loader).toCompletableFuture().join();
        Optional<String> second = cache.getOrLoad("player-1", loader).toCompletableFuture().join();

        assertEquals(Optional.of("value-player-1"), first);
        assertEquals(Optional.of("value-player-1"), second);
        assertEquals(1, loadCount.get());
        assertEquals(Optional.of(1L), cache.versionOf("player-1"));
        assertEquals(1L, cache.statistics().loadCount());
        assertTrue(cache.statistics().hitCount() >= 1L);
    }

    /**
     * 验证负缓存可以阻断穿透并支持失效。
     */
    @Test
    void cacheShouldStoreNegativeEntryAndInvalidate() {
        InMemoryCacheService<String, String> cache = new InMemoryCacheService<>(
                Duration.ofMinutes(1),
                Duration.ofMinutes(1));
        AtomicInteger loadCount = new AtomicInteger();
        CacheLoader<String, String> loader = CacheLoader.sync(key -> {
            loadCount.incrementAndGet();
            return Optional.empty();
        });

        Optional<String> first = cache.getOrLoad("missing", loader).toCompletableFuture().join();
        Optional<String> second = cache.getOrLoad("missing", loader).toCompletableFuture().join();
        cache.invalidate("missing").toCompletableFuture().join();

        assertFalse(first.isPresent());
        assertFalse(second.isPresent());
        assertEquals(1, loadCount.get());
        assertTrue(cache.versionOf("missing").isEmpty());
        assertEquals(1L, cache.statistics().invalidateCount());
    }

    /** 并发写入超过容量时只保留最新容量内条目。 */
    @Test
    void cacheShouldEvictOldestEntryAtCapacity() {
        CachePolicy policy = new CachePolicy(
                Duration.ofMinutes(1), Duration.ofMinutes(1), Duration.ZERO, 2, 2, false);
        InMemoryCacheService<String, String> cache = new InMemoryCacheService<>(policy);

        cache.put("a", "a").toCompletableFuture().join();
        cache.put("b", "b").toCompletableFuture().join();
        cache.put("c", "c").toCompletableFuture().join();

        assertEquals(2, cache.snapshot().size());
        assertTrue(cache.get("b").toCompletableFuture().join().isPresent());
        assertTrue(cache.get("c").toCompletableFuture().join().isPresent());
    }

    @Test
    void timeoutRetainsActualCapacityAndDiscardsLateValue() throws Exception {
        var cache = cacheWithOneLoad(Duration.ofMillis(75));
        var source = new CompletableFuture<Optional<String>>();
        var waiting = cache.getOrLoad("first", key -> source).toCompletableFuture();
        assertThrows(ExecutionException.class, () -> waiting.get(3, TimeUnit.SECONDS));
        var next = CacheLoader.<String, String>sync(key -> Optional.of("new"));
        var rejection = assertThrows(ZeroException.class, () -> cache.getOrLoad("second", next));
        assertEquals(CacheErrorCode.BACKPRESSURE_REJECTED, rejection.errorCode());
        assertFalse(source.isDone());
        source.complete(Optional.of("late"));
        assertTrue(cache.get("first").toCompletableFuture().join().isEmpty());
        assertEquals(Optional.of("new"), cache.getOrLoad("second", next).toCompletableFuture().join());
    }

    private static InMemoryCacheService<String, String> cacheWithOneLoad(final Duration timeout) {
        return new InMemoryCacheService<>(new CachePolicy(Duration.ofMinutes(1), Duration.ofMinutes(1),
                Duration.ZERO, 8, 1, false, timeout, CachePolicy.DEFAULT_WRITE_TIMEOUT));
    }
}
