package group.zn.zero.hotupdate;

import group.zn.zero.hotupdate.config.RemoteConfigKey;
import group.zn.zero.hotupdate.config.RemoteConfigManager;
import group.zn.zero.hotupdate.config.RemoteConfigFailurePolicy;
import group.zn.zero.hotupdate.config.RemoteConfigRequest;
import group.zn.zero.hotupdate.config.RemoteConfigSnapshot;
import group.zn.zero.hotupdate.config.RemoteConfigProvider;
import group.zn.zero.hotupdate.config.RemoteConfigListener;
import java.time.Duration;
import java.time.Instant;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.fail;

/** 远程配置的失败保留、禁用、超时隔离和资源回收验证。 @author zn */
class RemoteConfigLifecycleTest {
    /** 单一配置地址。 */
    private static final RemoteConfigKey KEY = new RemoteConfigKey("default", "game", "config");

    /** 取消等待或使用超大合法期限不能永久占住刷新名额。 */
    @Test
    void callerCancellationCannotStrandRefresh() throws Exception {
        var provider = new Provider();
        try (var manager = new RemoteConfigManager(provider, RemoteConfigFailurePolicy.FAIL_CLOSED)) {
            var observation = manager.refresh(request()).toCompletableFuture();
            assertTrue(observation.cancel(false));
            var value = snapshot();
            provider.pending.complete(value);
            var huge = new RemoteConfigRequest(KEY, Duration.ofSeconds(Long.MAX_VALUE));
            assertEquals(value, manager.refresh(huge).toCompletableFuture().join());
        }
    }

    /** 替换订阅后，排队的旧通知不得再修改快照或调用原监听器。 */
    @Test
    void previousSubscriptionCannotPublishAfterReplacement() throws Exception {
        var provider = new Provider();
        provider.failSubscriptionClose = false;
        try (var manager = new RemoteConfigManager(provider, RemoteConfigFailurePolicy.FAIL_CLOSED)) {
            manager.subscribe(KEY, ignored -> fail("retired subscription delivered"));
            var retired = provider.listener;
            manager.subscribe(KEY, ignored -> { });
            var current = snapshot();
            provider.listener.onSnapshot(current);
            retired.onSnapshot(snapshot());
            assertEquals(current, manager.lastSnapshot().orElseThrow());
        }
    }

    /** 订阅句柄尚未交付时并发关闭，须先等注册结束，再注销句柄并关闭 provider。 */
    @Test
    void closeWaitsForSubscriptionRegistration() throws Exception {
        var entered = new CountDownLatch(1);
        var release = new CountDownLatch(1);
        var closing = new CountDownLatch(1);
        var calls = new java.util.concurrent.CopyOnWriteArrayList<String>();
        var provider = new Provider() {
            @Override public AutoCloseable subscribe(RemoteConfigKey key, RemoteConfigListener listener) {
                entered.countDown();
                try {
                    if (!release.await(5, TimeUnit.SECONDS)) throw new AssertionError("registration timed out");
                } catch (InterruptedException failure) {
                    Thread.currentThread().interrupt();
                    throw new AssertionError(failure);
                }
                calls.add("registered");
                return () -> calls.add("unsubscribed");
            }
            @Override public void close() { calls.add("closed"); }
        };
        var manager = new RemoteConfigManager(provider, RemoteConfigFailurePolicy.FAIL_CLOSED);
        var registering = CompletableFuture.runAsync(() -> manager.subscribe(KEY, ignored -> { }));
        try {
            assertTrue(entered.await(5, TimeUnit.SECONDS));
            var shutdown = new java.util.concurrent.FutureTask<Void>(() -> {
                closing.countDown();
                manager.close();
                return null;
            });
            Thread closer = Thread.ofPlatform().start(shutdown);
            try {
                assertTrue(closing.await(5, TimeUnit.SECONDS));
                // 关闭线程已在入口竞争锁，或已错误地抢先返回，此时才放行 provider。
                long start = System.nanoTime();
                while (closer.getState() != Thread.State.BLOCKED && !shutdown.isDone()) {
                    if (System.nanoTime() - start >= TimeUnit.SECONDS.toNanos(5)) fail("close did not reach lifecycle gate");
                    Thread.yield();
                }
            } finally { release.countDown(); }
            shutdown.get(5, TimeUnit.SECONDS);
            registering.get(5, TimeUnit.SECONDS);
            assertEquals(java.util.List.of("registered", "unsubscribed", "closed"), calls);
        } finally { release.countDown(); }
    }

    /** 注销可以等待最后一条旧通知确认退出。 */
    @Test
    void unsubscribeMayWaitForRetiredCallback() throws Exception {
        var provider = new Provider() {
            @Override public AutoCloseable subscribe(RemoteConfigKey key, RemoteConfigListener listener) {
                return () -> CompletableFuture.runAsync(() -> listener.onSnapshot(snapshot())).get(2, TimeUnit.SECONDS);
            }
        };
        var manager = new RemoteConfigManager(provider, RemoteConfigFailurePolicy.FAIL_CLOSED);
        manager.subscribe(KEY, ignored -> fail("retired notification reached listener"));
        manager.close();
        assertTrue(manager.lastSnapshot().isEmpty());
    }

    /** provider 同步抛出的 Error 原样传播且释放当前刷新名额。 */
    @Test
    void synchronousErrorReleasesRefreshSlot() throws Exception {
        var fatal = new AssertionError("fetch failed");
        var provider = new Provider() {
            private boolean first = true;
            @Override public CompletionStage<RemoteConfigSnapshot> fetch(RemoteConfigRequest request) {
                if (first) { first = false; throw fatal; }
                return CompletableFuture.completedFuture(snapshot());
            }
        };
        try (var manager = new RemoteConfigManager(provider, RemoteConfigFailurePolicy.FAIL_CLOSED)) {
            assertEquals(fatal, assertThrows(AssertionError.class, () -> manager.refresh(request())));
            assertEquals(KEY, manager.refresh(request()).toCompletableFuture().join().key());
        }
    }

    @Test
    void keepLastHandlesSynchronousFailureAndRejectsOtherKeys() throws Exception {
        var provider = new Provider();
        try (var manager = new RemoteConfigManager(provider, RemoteConfigFailurePolicy.KEEP_LAST)) {
            var snapshot = snapshot();
            provider.pending.complete(snapshot);
            assertEquals(snapshot, manager.refresh(request()).toCompletableFuture().join());
            provider.failFetch = true;
            assertEquals(snapshot, manager.refresh(request()).toCompletableFuture().join());
            assertTrue(manager.lastFailure().isPresent());
            assertThrows(IllegalArgumentException.class, () -> manager.refresh(new RemoteConfigRequest(
                    new RemoteConfigKey("another", "game", "config"), Duration.ofSeconds(1))));
        }
    }

    @Test
    void disabledProviderCannotBeRefreshedAgain() throws Exception {
        var provider = new Provider();
        provider.failFetch = true;
        try (var manager = new RemoteConfigManager(provider, RemoteConfigFailurePolicy.DISABLE_PROVIDER)) {
            assertThrows(Exception.class, () -> manager.refresh(request()).toCompletableFuture().join());
            assertThrows(IllegalStateException.class, () -> manager.refresh(request()));
        }
    }

    @Test
    void timeoutDoesNotCompleteProvidersFutureOrPublishLateResult() throws Exception {
        var provider = new Provider();
        try (var manager = new RemoteConfigManager(provider, RemoteConfigFailurePolicy.FAIL_CLOSED)) {
            assertThrows(Exception.class, () -> manager.refresh(new RemoteConfigRequest(KEY, Duration.ofMillis(10)))
                    .toCompletableFuture().join());
            assertFalse(provider.pending.isDone());
            provider.pending.complete(snapshot());
            assertTrue(manager.lastSnapshot().isEmpty());
        }
    }

    @Test
    void closeAlwaysClosesProviderAndRejectsLatePublication() {
        var provider = new Provider();
        var manager = new RemoteConfigManager(provider, RemoteConfigFailurePolicy.FAIL_CLOSED);
        manager.subscribe(KEY, ignored -> fail("closed manager published a snapshot"));
        var pending = manager.refresh(request());
        assertThrows(Exception.class, manager::close);
        assertTrue(provider.closed);
        provider.pending.complete(snapshot());
        assertThrows(Exception.class, () -> pending.toCompletableFuture().join());
        assertTrue(manager.lastSnapshot().isEmpty());
        assertDoesNotThrow(manager::close);
    }

    private static RemoteConfigRequest request() { return new RemoteConfigRequest(KEY, Duration.ofSeconds(1)); }
    private static RemoteConfigSnapshot snapshot() {
        return new RemoteConfigSnapshot(KEY, "v1", "sha", Map.of("enabled", "true"), Instant.now());
    }

    /** 可控 provider，注入同步失败及订阅释放失败。 */
    private static class Provider implements RemoteConfigProvider {
        /** 外部仍拥有完成权的异步结果。 */
        private final CompletableFuture<RemoteConfigSnapshot> pending = new CompletableFuture<>();
        /** 同步失败开关。 */
        private boolean failFetch;
        /** 资源释放观察。 */
        private boolean closed;
        private RemoteConfigListener listener;
        private boolean failSubscriptionClose = true;
        @Override public CompletionStage<RemoteConfigSnapshot> fetch(final RemoteConfigRequest request) {
            if (failFetch) throw new IllegalStateException("fetch failed");
            return pending;
        }
        @Override public AutoCloseable subscribe(final RemoteConfigKey key, final RemoteConfigListener listener) {
            this.listener = listener;
            return () -> {
                if (failSubscriptionClose) throw new IllegalStateException("subscription close failed");
            };
        }
        @Override public void close() { closed = true; }
    }
}
