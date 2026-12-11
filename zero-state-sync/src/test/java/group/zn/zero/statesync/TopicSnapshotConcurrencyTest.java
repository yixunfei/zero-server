package group.zn.zero.statesync;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;

/** 真实线程验证锁外回调、版本并发和关闭交汇。 @author zn */
class TopicSnapshotConcurrencyTest {
    /** 用户发送和closed续段均可等待另一线程读同一hub，组件不得持锁调用它们。 */
    @Test
    void callbacksAndCompletionObserversRunWithoutGlobalLock() throws Exception {
        try (var pool = Executors.newSingleThreadExecutor(); var hub = hub(2, 2, 2)) {
            var sub = hub.subscribe("a", value -> {
                try { assertEquals(0, pool.submit(() -> hub.snapshot("a").version()).get(1, TimeUnit.SECONDS)); }
                catch (Exception error) { throw new AssertionError(error); }
                return CompletableFuture.completedFuture(null);
            });
            var observed = sub.closed().thenRun(() -> {
                try { assertEquals(0, pool.submit(hub::retainedSubscriptions).get(1, TimeUnit.SECONDS)); }
                catch (Exception error) { throw new AssertionError(error); }
            });
            assertNull(sub.closeReason(), "delivery assertion must not be hidden as a callback failure");
            sub.close();
            observed.toCompletableFuture().get(1, TimeUnit.SECONDS);
        }
    }

    /** 两个真实并发CAS只能有一个成功，不重复提交/跳版本。 */
    @Test
    void concurrentCompareAndSetHasOneWinner() throws Exception {
        try (var pool = Executors.newFixedThreadPool(2); var hub = hub(2, 2, 2)) {
            CountDownLatch start = new CountDownLatch(1);
            var first = pool.submit(() -> { start.await(); return hub.publish("a", 0, new byte[] {1}); });
            var second = pool.submit(() -> { start.await(); return hub.publish("a", 0, new byte[] {2}); });
            start.countDown();
            var one = first.get(1, TimeUnit.SECONDS);
            var two = second.get(1, TimeUnit.SECONDS);
            assertEquals(1, (one.applied() ? 1 : 0) + (two.applied() ? 1 : 0));
            assertEquals(1, one.version()); assertEquals(1, two.version());
            assertEquals(1, hub.snapshot("a").version());
        }
    }

    /** 关闭与正在执行的回调交汇：已认领发送保留预算，不启动已清除的下一项。 */
    @Test
    void closeDuringClaimedCallbackRetainsBudgetUntilCompletion() throws Exception {
        try (var pool = Executors.newSingleThreadExecutor()) {
            var hub = hub(2, 2, 2);
            CountDownLatch entered = new CountDownLatch(1);
            CountDownLatch leave = new CountDownLatch(1);
            var actual = new CompletableFuture<Void>();
            AtomicInteger callbacks = new AtomicInteger();
            var registration = pool.submit(() -> hub.subscribe("a", value -> {
                callbacks.incrementAndGet(); entered.countDown();
                try { assertTrue(leave.await(1, TimeUnit.SECONDS)); }
                catch (InterruptedException error) { Thread.currentThread().interrupt(); throw new AssertionError(error); }
                return actual;
            }));
            assertTrue(entered.await(1, TimeUnit.SECONDS));
            hub.publish("a", 0, new byte[] {1});
            hub.close(); hub.close();
            assertFalse(hub.drained().toCompletableFuture().isDone());
            assertEquals(1, hub.retainedSubscriptions());
            leave.countDown();
            var subscription = registration.get(1, TimeUnit.SECONDS);
            assertEquals(BoundedTopicSnapshots.CloseReason.HUB_CLOSED, subscription.closeReason());
            assertFalse(hub.drained().toCompletableFuture().isDone());
            actual.complete(null);
            hub.drained().toCompletableFuture().get(1, TimeUnit.SECONDS);
            assertEquals(1, callbacks.get());
            assertEquals(0, hub.retainedSubscriptions());
            assertEquals(TopicSnapshotException.Code.CLOSED,
                    assertThrows(TopicSnapshotException.class, () -> hub.snapshot("a")).code());
            assertThrows(TopicSnapshotException.class, () -> hub.publish("a", 1, new byte[0]));
            assertThrows(TopicSnapshotException.class, () -> hub.subscribe("a", value -> actual));
        }
    }

    /** 主题和全局独立限额同时生效，另一主题不因关闭在途的slot被偷偷超配。 */
    @Test
    void topicAndGlobalLimitsIncludeRetiredInflightSubscriptions() {
        try (var hub = hub(1, 2, 2)) {
            var actual = new CompletableFuture<Void>();
            var a = hub.subscribe("a", value -> actual);
            assertThrows(TopicSnapshotException.class, () -> hub.subscribe("a", value -> completed()));
            var b = hub.subscribe("b", value -> completed());
            a.close();
            assertEquals(2, hub.retainedSubscriptions());
            assertThrows(TopicSnapshotException.class, () -> hub.subscribe("b", value -> completed()));
            b.close();
            var newB = hub.subscribe("b", value -> completed());
            actual.complete(null);
            assertEquals(1, hub.retainedSubscriptions());
            newB.close();
        }
    }

    /** 真实关闭确认可早于被取消的发送stage回调，旧完成不能释放后来订阅的slot。 */
    @Test
    void transportTerminationAndLateCallbackCannotDoubleRelease() {
        try (var hub = hub(1, 1, 2)) {
            var actual = new CompletableFuture<Void>();
            var old = hub.subscribe("a", value -> actual);
            old.close();
            old.releaseAfterTransportClosed(completed());
            List<Long> seen = new java.util.ArrayList<>();
            var current = hub.subscribe("a", value -> { seen.add(value.version()); return completed(); });
            actual.complete(null);
            assertEquals(1, hub.retainedSubscriptions());
            hub.publish("a", 0, new byte[0]);
            assertEquals(List.of(0L, 1L), seen);
            current.close();
        }
    }

    /** 实际发送完成与连接关闭确认同刻竞争，不抛错、不双重释放或损坏主题容量。 */
    @Test
    void actualCompletionAndTransportConfirmationCanRace() throws Exception {
        try (var pool = Executors.newFixedThreadPool(2); var hub = hub(1, 1, 2)) {
            for (int attempt = 0; attempt < 100; attempt++) {
                var actual = new CompletableFuture<Void>();
                var subscription = hub.subscribe("a", value -> actual);
                subscription.close();
                var start = new CountDownLatch(1);
                var delivery = pool.submit(() -> { start.await(); actual.complete(null); return null; });
                var transport = pool.submit(() -> {
                    start.await(); subscription.releaseAfterTransportClosed(completed()); return null;
                });
                start.countDown();
                delivery.get(1, TimeUnit.SECONDS);
                transport.get(1, TimeUnit.SECONDS);
                assertTrue(subscription.drained().toCompletableFuture().isDone());
                assertEquals(0, hub.retainedSubscriptions());
                subscription.releaseAfterTransportClosed(completed());
                var replacement = hub.subscribe("a", value -> completed());
                assertEquals(1, hub.retainedSubscriptions());
                assertThrows(TopicSnapshotException.class, () -> hub.subscribe("a", value -> completed()));
                replacement.close();
            }
        }
    }

    /** 空组件关闭立即排空，不创建任何线程/端点。 */
    @Test
    void emptyHubClosesWithoutResources() {
        var hub = new BoundedTopicSnapshots(new BoundedTopicSnapshots.Config(1, 1, 1, 1, 1), Map.of());
        hub.close();
        assertTrue(hub.drained().toCompletableFuture().isDone());
    }

    /** 两个固定主题。 */
    private static BoundedTopicSnapshots hub(final int perTopic, final int total, final int pending) {
        return new BoundedTopicSnapshots(new BoundedTopicSnapshots.Config(2, perTopic, total, pending, 32),
                Map.of("a", new byte[0], "b", new byte[0]));
    }

    /** 无外部异步任务的完成发送。 */
    private static CompletableFuture<Void> completed() { return CompletableFuture.completedFuture(null); }
}
