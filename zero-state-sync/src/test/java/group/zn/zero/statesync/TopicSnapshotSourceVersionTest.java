package group.zn.zero.statesync;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.Callable;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 外部owner版本发布：不把迟到通知覆盖成旧状态，不改原订阅/真实IO生命周期。 @author zn */
class TopicSnapshotSourceVersionTest {
    @Test void sourceSnapshotsJumpAndRepeatedVersionIsExactAndSideEffectFree() {
        try (var hub = hub(4)) {
            List<Long> seen = new ArrayList<>();
            var subscriber = hub.subscribe("a", snapshot -> { seen.add(snapshot.version()); return completed(); });
            byte[] value = {9};
            assertEquals(new BoundedTopicSnapshots.PublishResult(true, 9, 1, 0), hub.publishAtVersion("a", 9, value));
            value[0] = 1;
            assertArrayEquals(new byte[] {9}, hub.snapshot("a").payload());
            assertEquals(new BoundedTopicSnapshots.PublishResult(false, 9, 0, 0), hub.publishAtVersion("a", 9, new byte[] {9}));
            assertEquals(new BoundedTopicSnapshots.PublishResult(false, 9, 0, 0), hub.publishAtVersion("a", 3, new byte[] {3}));
            error(TopicSnapshotException.Code.VERSION_CONTENT_CONFLICT, () -> hub.publishAtVersion("a", 9, new byte[] {8}));
            error(TopicSnapshotException.Code.VERSION_CONTENT_CONFLICT, () -> hub.publishAtVersion("a", 9, new byte[] {9, 0}));
            assertArrayEquals(new byte[] {9}, hub.snapshot("a").payload());
            assertEquals(List.of(0L, 9L), seen);
            assertNull(subscriber.closeReason());
        }
    }

    @Test void trueZeroMustMatchAndOnlySuccessfulIntentSelectsMode() {
        try (var hub = hub(2)) {
            error(TopicSnapshotException.Code.VERSION_CONTENT_CONFLICT, () -> hub.publishAtVersion("a", 0, new byte[] {2}));
            assertTrue(hub.publish("a", 0, new byte[] {2}).applied());
            error(TopicSnapshotException.Code.PUBLISH_MODE_CONFLICT, () -> hub.publishAtVersion("a", 2, new byte[] {2}));
        }
        try (var hub = hub(2)) {
            assertFalse(hub.publish("a", 5, new byte[] {2}).applied());
            assertEquals(new BoundedTopicSnapshots.PublishResult(false, 0, 0, 0), hub.publishAtVersion("a", 0, new byte[] {0}));
            error(TopicSnapshotException.Code.PUBLISH_MODE_CONFLICT, () -> hub.publish("a", 0, new byte[] {2}));
            assertTrue(hub.publishAtVersion("a", 5, new byte[] {5}).applied());
        }
    }

    @Test void eachTopicHasOneIndependentVersionAuthority() {
        try (var hub = new BoundedTopicSnapshots(new BoundedTopicSnapshots.Config(2, 1, 2, 2, 8),
                Map.of("a", new byte[] {0}, "b", new byte[] {0}))) {
            assertTrue(hub.publish("a", 0, new byte[] {1}).applied());
            assertTrue(hub.publishAtVersion("b", 42, new byte[] {4}).applied());
            error(TopicSnapshotException.Code.PUBLISH_MODE_CONFLICT, () -> hub.publishAtVersion("a", 0, new byte[] {0}));
            error(TopicSnapshotException.Code.PUBLISH_MODE_CONFLICT, () -> hub.publish("b", 0, new byte[] {0}));
            assertTrue(hub.publish("a", 1, new byte[] {2}).applied());
            assertTrue(hub.publishAtVersion("b", 99, new byte[] {9}).applied());
        }
    }

    @Test void initialZeroSourceSelectionRacesCasUnderSameLock() throws Exception {
        var pool = Executors.newFixedThreadPool(2);
        CountDownLatch start = new CountDownLatch(1);
        try (var hub = hub(3)) {
            var source = pool.submit(() -> select(start, () -> hub.publishAtVersion("a", 0, new byte[] {0})));
            var cas = pool.submit(() -> select(start, () -> hub.publish("a", 0, new byte[] {1})));
            start.countDown();
            Object first = source.get(2, TimeUnit.SECONDS);
            Object second = cas.get(2, TimeUnit.SECONDS);
            if (first instanceof BoundedTopicSnapshots.PublishResult result) {
                assertEquals(new BoundedTopicSnapshots.PublishResult(false, 0, 0, 0), result);
                assertEquals(TopicSnapshotException.Code.PUBLISH_MODE_CONFLICT, second);
                assertEquals(0, hub.snapshot("a").version());
                assertTrue(hub.publishAtVersion("a", 3, new byte[] {3}).applied());
            } else {
                assertEquals(TopicSnapshotException.Code.PUBLISH_MODE_CONFLICT, first);
                assertEquals(new BoundedTopicSnapshots.PublishResult(true, 1, 0, 0), second);
                assertEquals(1, hub.snapshot("a").version());
                assertTrue(hub.publish("a", 1, new byte[] {2}).applied());
            }
        } finally { start.countDown(); pool.shutdownNow(); assertTrue(pool.awaitTermination(2, TimeUnit.SECONDS)); }
    }

    @Test void inputAndLongBoundaryNeverWrapOrReplaceInitialState() {
        try (var hub = hub(2)) {
            assertThrows(IllegalArgumentException.class, () -> hub.publishAtVersion("a", -1, new byte[0]));
            assertThrows(IllegalArgumentException.class, () -> hub.publishAtVersion("a", 1, new byte[9]));
            assertThrows(NullPointerException.class, () -> hub.publishAtVersion("a", 1, null));
            error(TopicSnapshotException.Code.UNKNOWN_TOPIC, () -> hub.publishAtVersion("missing", 1, new byte[0]));
            assertEquals(0, hub.snapshot("a").version());
            assertTrue(hub.publishAtVersion("a", Long.MAX_VALUE, new byte[] {7}).applied());
            assertFalse(hub.publishAtVersion("a", Long.MAX_VALUE, new byte[] {7}).applied());
            assertEquals(Long.MAX_VALUE, hub.publishAtVersion("a", 0, new byte[] {0}).version());
            assertEquals(Long.MAX_VALUE, hub.snapshot("a").version());
            hub.close();
            error(TopicSnapshotException.Code.CLOSED, () -> hub.publishAtVersion("a", Long.MAX_VALUE, new byte[] {7}));
        }
    }

    @Test void duplicateDoesNotConsumePendingSlotOrDisconnectSlowConsumer() {
        try (var hub = hub(1)) {
            assertTrue(hub.publishAtVersion("a", 9, new byte[] {9}).applied());
            var actual = new CompletableFuture<Void>();
            var subscriber = hub.subscribe("a", snapshot -> actual);
            assertFalse(hub.publishAtVersion("a", 9, new byte[] {9}).applied());
            assertFalse(hub.publishAtVersion("a", 5, new byte[] {5}).applied());
            assertNull(subscriber.closeReason());
            assertEquals(1, hub.retainedSubscriptions());
            assertEquals(new BoundedTopicSnapshots.PublishResult(true, 10, 0, 1), hub.publishAtVersion("a", 10, new byte[] {10}));
            assertEquals(BoundedTopicSnapshots.CloseReason.SLOW_CONSUMER, subscriber.closeReason());
            error(TopicSnapshotException.Code.SUBSCRIPTION_LIMIT, () -> hub.subscribe("a", snapshot -> completed()));
            actual.complete(null);
            List<Long> restored = new ArrayList<>();
            hub.subscribe("a", snapshot -> { restored.add(snapshot.version()); return completed(); });
            assertEquals(List.of(10L), restored);
        }
    }

    @Test void initialSnapshotAndJumpedUpdatesStayInOneSerialQueue() {
        try (var hub = hub(3)) {
            List<Long> seen = new ArrayList<>();
            List<CompletableFuture<Void>> actual = new ArrayList<>();
            var subscriber = hub.subscribe("a", snapshot -> {
                seen.add(snapshot.version());
                var completion = new CompletableFuture<Void>(); actual.add(completion); return completion;
            });
            hub.publishAtVersion("a", 5, new byte[] {5});
            hub.publishAtVersion("a", 9, new byte[] {9});
            assertEquals(List.of(0L), seen);
            actual.getFirst().complete(null);
            assertEquals(List.of(0L, 5L), seen);
            actual.get(1).complete(null);
            assertEquals(List.of(0L, 5L, 9L), seen);
            subscriber.close();
            assertFalse(subscriber.drained().toCompletableFuture().isDone());
            actual.get(2).complete(null);
            assertTrue(subscriber.drained().toCompletableFuture().isDone());
        }
    }

    @Test void concurrentPublishersKeepMaximumAndOrderedFullSnapshots() throws Exception {
        var pool = Executors.newFixedThreadPool(4);
        try (var hub = hub(100)) {
            List<Long> observed = new CopyOnWriteArrayList<>();
            var subscriber = hub.subscribe("a", snapshot -> { observed.add(snapshot.version()); return completed(); });
            List<Callable<BoundedTopicSnapshots.PublishResult>> writes = new ArrayList<>();
            for (int i = 64; i > 0; i--) {
                int version = i;
                writes.add(() -> hub.publishAtVersion("a", version, new byte[] {(byte) version}));
            }
            for (var future : pool.invokeAll(writes, 2, TimeUnit.SECONDS)) future.get(2, TimeUnit.SECONDS);
            assertEquals(64, hub.snapshot("a").version());
            assertArrayEquals(new byte[] {64}, hub.snapshot("a").payload());
            assertEquals(0, observed.getFirst());
            assertEquals(64, observed.getLast());
            for (int i = 1; i < observed.size(); i++) assertTrue(observed.get(i) > observed.get(i - 1));
            assertNull(subscriber.closeReason());
        } finally { pool.shutdownNow(); assertTrue(pool.awaitTermination(2, TimeUnit.SECONDS)); }
    }

    @Test void delayedOldPublisherAndCallbackCannotHoldHubLock() throws Exception {
        var pool = Executors.newFixedThreadPool(2);
        CountDownLatch callbackEntered = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        try (var hub = hub(3)) {
            var subscriber = hub.subscribe("a", snapshot -> {
                if (snapshot.version() == 9) {
                    callbackEntered.countDown();
                    await(release);
                }
                return completed();
            });
            var newer = pool.submit(() -> hub.publishAtVersion("a", 9, new byte[] {9}));
            try {
                assertTrue(callbackEntered.await(2, TimeUnit.SECONDS));
                var stale = pool.submit(() -> hub.publishAtVersion("a", 5, new byte[] {5}));
                assertEquals(new BoundedTopicSnapshots.PublishResult(false, 9, 0, 0), stale.get(2, TimeUnit.SECONDS));
                assertEquals(9, pool.submit(() -> hub.snapshot("a").version()).get(2, TimeUnit.SECONDS));
            } finally { release.countDown(); }
            assertTrue(newer.get(2, TimeUnit.SECONDS).applied());
            assertNull(subscriber.closeReason(), "callback assertions must not be hidden as delivery failure");
        } finally { release.countDown(); pool.shutdownNow(); assertTrue(pool.awaitTermination(2, TimeUnit.SECONDS)); }
    }

    @Test void deliveryFailureAndCancellationKeepExistingRecoveryResponsibilities() {
        try (var hub = hub(2)) {
            var subscriber = hub.subscribe("a", snapshot -> {
                if (snapshot.version() > 0) throw new IllegalStateException("delivery unavailable");
                return completed();
            });
            assertTrue(hub.publishAtVersion("a", 7, new byte[] {7}).applied());
            assertEquals(7, hub.snapshot("a").version());
            assertEquals(BoundedTopicSnapshots.CloseReason.DELIVERY_FAILED, subscriber.closeReason());
            assertEquals(0, hub.retainedSubscriptions());
        }
        try (var hub = hub(2)) {
            var actual = new CompletableFuture<Void>();
            var subscriber = hub.subscribe("a", snapshot -> snapshot.version() == 0 ? completed() : actual);
            hub.publishAtVersion("a", 3, new byte[] {3});
            actual.cancel(false);
            assertEquals(BoundedTopicSnapshots.CloseReason.DELIVERY_CANCELLED, subscriber.closeReason());
            assertEquals(1, hub.retainedSubscriptions());
            hub.close();
            assertFalse(hub.drained().toCompletableFuture().isDone());
            var transport = new CompletableFuture<Void>();
            subscriber.releaseAfterTransportClosed(transport);
            assertEquals(1, hub.retainedSubscriptions());
            transport.complete(null);
            assertTrue(hub.drained().toCompletableFuture().isDone());
        }
    }

    @Test void closingDuringSourceDeliveryRetainsActualWorkAndDropsOnlyClosedQueue() throws Exception {
        var pool = Executors.newSingleThreadExecutor();
        CountDownLatch entered = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        var actual = new CompletableFuture<Void>();
        AtomicInteger deliveries = new AtomicInteger();
        try (var hub = hub(3)) {
            var subscriber = hub.subscribe("a", snapshot -> {
                deliveries.incrementAndGet();
                if (snapshot.version() == 5) { entered.countDown(); await(release); return actual; }
                return completed();
            });
            var publishing = pool.submit(() -> hub.publishAtVersion("a", 5, new byte[] {5}));
            try {
                assertTrue(entered.await(2, TimeUnit.SECONDS));
                hub.publishAtVersion("a", 9, new byte[] {9});
                hub.close();
                assertEquals(BoundedTopicSnapshots.CloseReason.HUB_CLOSED, subscriber.closeReason());
                assertFalse(hub.drained().toCompletableFuture().isDone());
                assertEquals(1, hub.retainedSubscriptions());
            } finally { release.countDown(); }
            assertTrue(publishing.get(2, TimeUnit.SECONDS).applied());
            assertEquals(2, deliveries.get());
            actual.complete(null);
            hub.drained().toCompletableFuture().get(2, TimeUnit.SECONDS);
            assertEquals(0, hub.retainedSubscriptions());
        } finally {
            release.countDown(); actual.complete(null); pool.shutdownNow();
            assertTrue(pool.awaitTermination(2, TimeUnit.SECONDS));
        }
    }

    private static BoundedTopicSnapshots hub(final int pending) {
        return new BoundedTopicSnapshots(new BoundedTopicSnapshots.Config(1, 1, 1, pending, 8), Map.of("a", new byte[] {0}));
    }
    private static CompletableFuture<Void> completed() { return CompletableFuture.completedFuture(null); }
    private static Object select(final CountDownLatch start, final Callable<BoundedTopicSnapshots.PublishResult> action) throws Exception {
        await(start);
        try { return action.call(); }
        catch (TopicSnapshotException failure) { return failure.code(); }
    }
    private static void error(final TopicSnapshotException.Code expected, final org.junit.jupiter.api.function.Executable operation) {
        assertEquals(expected, assertThrows(TopicSnapshotException.class, operation).code());
    }
    private static void await(final CountDownLatch latch) {
        try { if (!latch.await(2, TimeUnit.SECONDS)) throw new AssertionError("source callback probe timed out"); }
        catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new AssertionError(failure); }
    }
}
