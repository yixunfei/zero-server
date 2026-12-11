package group.zn.zero.cache;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;

import group.zn.zero.core.error.ZeroException;
import java.util.Optional;
import java.util.concurrent.CompletableFuture;
import java.time.Duration;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;

/**
 * 缓存加载许可生命周期测试。
 *
 * @author zn
 */
class CacheLoadCoordinatorTest {

    /** 加载失败不能因业务键的诊断渲染失败而丢失完成信号。 */
    @Test
    void failingLoaderCompletesWithoutRenderingKey() throws Exception {
        var key = new Object() {
            @Override public String toString() { throw new AssertionError("opaque key"); }
        };
        var failure = new IllegalStateException("loader failed");
        var coordinator = new CacheLoadCoordinator<Object, String>(1);
        var memory = new InMemoryCacheService<Object, String>();
        var stages = java.util.List.of(
                coordinator.getOrLoad(key, () -> CompletableFuture.failedFuture(failure)),
                memory.getOrLoad(key, ignored -> CompletableFuture.failedFuture(failure)));
        for (var stage : stages) {
            var error = assertThrows(ExecutionException.class,
                    () -> stage.toCompletableFuture().get(1, TimeUnit.SECONDS));
            assertEquals(CacheErrorCode.LOADER_FAILED, ((ZeroException) error.getCause()).errorCode());
        }
    }

    /** 同一键争用最后一个许可时，登记中的首个请求也必须能被后来的调用合并。 */
    @Test
    void concurrentSameKeyRegistrationSharesLastPermit() throws Exception {
        var coordinator = new CacheLoadCoordinator<Object, String>(1);
        var registering = new java.util.concurrent.CountDownLatch(1);
        var resume = new java.util.concurrent.CountDownLatch(1);
        var actual = new CompletableFuture<Optional<String>>();
        AtomicInteger calls = new AtomicInteger();
        // 第一次查找结束后，在首次登记键的哈希计算处让另一线程加入。
        Object key = new Object() {
            private final AtomicInteger hashes = new AtomicInteger();
            @Override public int hashCode() {
                if (hashes.incrementAndGet() == 2) {
                    registering.countDown();
                    try {
                        if (!resume.await(5, TimeUnit.SECONDS)) throw new AssertionError("registration did not resume");
                    } catch (InterruptedException interrupted) {
                        Thread.currentThread().interrupt();
                        throw new AssertionError(interrupted);
                    }
                }
                return 37;
            }
        };
        java.util.function.Supplier<java.util.concurrent.CompletionStage<Optional<String>>> load = () -> {
            calls.incrementAndGet();
            return actual;
        };
        try (var workers = java.util.concurrent.Executors.newVirtualThreadPerTaskExecutor()) {
            var first = workers.submit(() -> coordinator.getOrLoad(key, load));
            org.junit.jupiter.api.Assertions.assertTrue(registering.await(5, TimeUnit.SECONDS));
            try {
                coordinator.getOrLoad(key, load);
            } finally {
                resume.countDown();
            }
            var joined = first.get(5, TimeUnit.SECONDS);
            actual.complete(Optional.of("shared"));
            assertEquals(Optional.of("shared"), joined.toCompletableFuture().join());
            assertEquals(1, calls.get());
        }
    }

    /** 等待超时仍占实际加载容量，迟到结果只归还许可。 */
    @Test
    void timedOutLoadKeepsPermitUntilActualCompletion() throws Exception {
        var coordinator = new CacheLoadCoordinator<String, String>(1, Duration.ofMillis(50));
        var never = new CompletableFuture<Optional<String>>();
        AtomicInteger backfills = new AtomicInteger();
        var first = coordinator.getOrLoad("key", () -> never, value -> {
            backfills.incrementAndGet();
            return CompletableFuture.completedFuture(value);
        }).toCompletableFuture();
        assertThrows(ExecutionException.class, () -> first.get(2, TimeUnit.SECONDS));
        assertEquals(0, coordinator.pendingCount());
        assertThrows(ZeroException.class, () -> coordinator.getOrLoad("second",
                () -> CompletableFuture.completedFuture(Optional.of("new"))));
        never.complete(Optional.of("old"));
        assertEquals(Optional.of("new"), coordinator.getOrLoad("key",
                () -> CompletableFuture.completedFuture(Optional.of("new"))).toCompletableFuture().join());
        assertEquals(0, backfills.get());
        assertEquals(0, coordinator.pendingCount());
    }

    /** 已开始的回填按所给阶段的真实终态归还。 */
    @Test
    void stalledBackfillHoldsPermitUntilItSettles() throws Exception {
        var coordinator = new CacheLoadCoordinator<String, String>(1, Duration.ofMillis(50));
        var backfill = new CompletableFuture<Optional<String>>();
        var first = coordinator.getOrLoad("key",
                () -> CompletableFuture.completedFuture(Optional.of("value")),
                value -> backfill).toCompletableFuture();
        assertThrows(ExecutionException.class, () -> first.get(2, TimeUnit.SECONDS));
        assertEquals(0, coordinator.pendingCount());
        assertFalse(backfill.isDone());
        assertThrows(ZeroException.class, () -> coordinator.getOrLoad("next",
                () -> CompletableFuture.completedFuture(Optional.of("new"))));
        backfill.complete(Optional.of("value"));
        assertEquals(Optional.of("new"), coordinator.getOrLoad("next",
                () -> CompletableFuture.completedFuture(Optional.of("new"))).toCompletableFuture().join());
    }

    /** 取消等待保留实际许可，失败的加载同样归还。 */
    @Test
    void cancelledLoadRetainsPermitUntilActualFailure() {
        CacheLoadCoordinator<String, String> coordinator = new CacheLoadCoordinator<>(1);
        CompletableFuture<Optional<String>> never = new CompletableFuture<>();
        CompletableFuture<Optional<String>> load = coordinator
                .getOrLoad("first", () -> never)
                .toCompletableFuture();

        load.cancel(false);

        assertThrows(ZeroException.class, () -> coordinator.getOrLoad("second",
                () -> CompletableFuture.completedFuture(Optional.of("ok"))));
        assertFalse(never.isDone());
        never.completeExceptionally(new IllegalStateException("loader failure"));
        CompletableFuture<Optional<String>> second = coordinator
                .getOrLoad("second", () -> CompletableFuture.completedFuture(Optional.of("ok")))
                .toCompletableFuture();
        assertEquals(Optional.of("ok"), second.join());
        assertEquals(0, coordinator.pendingCount());
    }

    /** loader 同步抛出 Error 后也必须清理 singleflight 和许可。 */
    @Test
    void synchronousErrorReleasesPermit() {
        var coordinator = new CacheLoadCoordinator<String, String>(1);
        var failed = coordinator.getOrLoad("error", () -> {
            throw new AssertionError("loader error");
        }).toCompletableFuture();

        assertThrows(java.util.concurrent.CompletionException.class, failed::join);
        assertEquals(0, coordinator.pendingCount());
        assertEquals(Optional.of("ok"), coordinator.getOrLoad(
                "next", () -> CompletableFuture.completedFuture(Optional.of("ok")))
                .toCompletableFuture().join());
    }
}
