package group.zn.zero.prototype;

import group.zn.zero.cache.CacheService;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotSame;
import static org.junit.jupiter.api.Assertions.assertThrows;

/** CLI 双缓存夹具的仓库外验收。复制到生成工程的用户测试目录运行。 */
final class ModuleCacheProbeTest {
    @TempDir Path directory;

    @Test void selectedModulesConsumeIndependentBudgetsAndClose() throws Exception {
        var fast = new AtomicReference<CacheService<String, String>>();
        var reference = new AtomicReference<CacheService<String, String>>();
        try (var app = ServiceApplication.forLocal(ServiceSettings.load(null), id -> resources -> {
            fast.set(resources.localCache("cache-fast"));
            reference.set(resources.localCache("cache-reference"));
            assertThrows(IllegalArgumentException.class, () -> resources.localCache("missing"));
            return (subject, request) -> request.deepCopy();
        })) {
            assertEquals(1, app.activeServices().size());
            assertNotSame(fast.get(), reference.get());
            put(fast.get(), "same", "f");
            put(reference.get(), "same", "reference");
            assertEquals(Optional.of("f"), get(fast.get(), "same"));
            assertEquals(Optional.of("reference"), get(reference.get(), "same"));
            assertThrows(IllegalArgumentException.class, () -> put(fast.get(), "new", "缓存"));
            put(reference.get(), "new", "缓存");
            put(fast.get(), "new", "1234");
            assertEquals(Optional.empty(), get(fast.get(), "same"));
            assertEquals(Optional.of("reference"), get(reference.get(), "same"));
            long deadline = System.nanoTime() + java.util.concurrent.TimeUnit.SECONDS.toNanos(5);
            while (get(fast.get(), "new").isPresent() && System.nanoTime() < deadline) {
                Thread.sleep(20);
            }
            assertEquals(Optional.empty(), get(fast.get(), "new"));
            assertEquals(Optional.of("缓存"), get(reference.get(), "new"));
        }
        assertThrows(IllegalStateException.class, () -> get(fast.get(), "new"));
        assertThrows(IllegalStateException.class, () -> get(reference.get(), "new"));
    }

    @Test void startupOverrideIsScopedAndPreflightRejectsOutOfRange() throws Exception {
        Path override = directory.resolve("override.properties");
        Files.writeString(override, "cache-fast.runtime.cache.local.maxValueBytes=7\n");
        try (var app = ServiceApplication.forLocal(ServiceSettings.load(override), id -> resources -> {
            put(resources.localCache("cache-fast"), "key", "缓存");
            return (subject, request) -> request;
        })) {
            assertEquals(1, app.activeServices().size());
        }
        Files.writeString(override, "cache-fast.runtime.cache.local.maxValueBytes=0\n");
        assertThrows(IllegalArgumentException.class, () -> ServiceSettings.load(override));
        Files.writeString(override, "missing.runtime.cache.local.maxValueBytes=7\n");
        assertThrows(IllegalArgumentException.class, () -> ServiceSettings.load(override));
    }

    @Test void failedFactoryClosesEveryBorrowedCache() throws Exception {
        var borrowed = new AtomicReference<ServiceResources>();
        var fast = new AtomicReference<CacheService<String, String>>();
        var reference = new AtomicReference<CacheService<String, String>>();
        var settings = ServiceSettings.load(null);
        assertThrows(IllegalStateException.class,
            () -> ServiceApplication.forLocal(settings, id -> resources -> {
                borrowed.set(resources);
                fast.set(resources.localCache("cache-fast"));
                reference.set(resources.localCache("cache-reference"));
                throw new IllegalStateException("test factory refused");
            }));
        assertThrows(IllegalStateException.class, () -> borrowed.get().localCache("cache-fast"));
        assertThrows(IllegalStateException.class, () -> get(fast.get(), "key"));
        assertThrows(IllegalStateException.class, () -> get(reference.get(), "key"));
    }

    private static void put(CacheService<String, String> cache, String key, String value) {
        cache.put(key, value).toCompletableFuture().join();
    }

    private static Optional<String> get(CacheService<String, String> cache, String key) {
        return cache.get(key).toCompletableFuture().join();
    }
}
