package group.zn.zero.statesync;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotSame;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;

/** 固定主题、版本、所有权和有界失败语义。 @author zn */
class BoundedTopicSnapshotsTest {
    /** 配置和输入在取得回调/线程/网络资源前拒绝，0不表示无限。 */
    @Test
    void validatesBudgetsTopicsAndPayloadBeforePublication() {
        assertThrows(IllegalArgumentException.class, () -> new BoundedTopicSnapshots.Config(0, 1, 1, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> new BoundedTopicSnapshots.Config(1, 0, 1, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> new BoundedTopicSnapshots.Config(1, 1, 0, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> new BoundedTopicSnapshots.Config(1, 1, 1, 0, 1));
        assertThrows(IllegalArgumentException.class, () -> new BoundedTopicSnapshots.Config(1, 1, 1, 1, 0));
        assertThrows(IllegalArgumentException.class, () -> new BoundedTopicSnapshots.Config(1, 2, 1, 1, 1));
        var budget = new BoundedTopicSnapshots.Config(1, 1, 1, 1, 2);
        assertThrows(IllegalArgumentException.class, () -> new BoundedTopicSnapshots(budget,
                Map.of("a", new byte[0], "b", new byte[0])));
        assertThrows(IllegalArgumentException.class, () -> new BoundedTopicSnapshots(budget, Map.of("a/b", new byte[0])));
        assertThrows(IllegalArgumentException.class, () -> new BoundedTopicSnapshots(budget, Map.of("a", new byte[3])));
        try (var hub = new BoundedTopicSnapshots(budget, Map.of("a", new byte[0]))) {
            assertThrows(IllegalArgumentException.class, () -> hub.publish("a", -1, new byte[0]));
            assertThrows(IllegalArgumentException.class, () -> hub.publish("a", 0, new byte[3]));
            assertEquals(0, hub.snapshot("a").version());
            assertCode(TopicSnapshotException.Code.UNKNOWN_TOPIC, () -> hub.snapshot("missing"));
            assertCode(TopicSnapshotException.Code.UNKNOWN_TOPIC, () -> hub.publish("missing", 0, new byte[0]));
            assertCode(TopicSnapshotException.Code.UNKNOWN_TOPIC, () -> hub.subscribe("missing", value -> completed()));
        }
        assertCode(TopicSnapshotException.Code.VERSION_EXHAUSTED, () -> BoundedTopicSnapshots.nextVersion(Long.MAX_VALUE));
        assertEquals(Long.MAX_VALUE, BoundedTopicSnapshots.nextVersion(Long.MAX_VALUE - 1));
    }

    /** 不借用输入字节，不将同一可变字节数组泄漏给多个订阅者。 */
    @Test
    void snapshotsAreImmutableAndCasDoesNotNotifyOnConflict() {
        byte[] initial = {1};
        try (var hub = new BoundedTopicSnapshots(config(3), Map.of("status", initial))) {
            initial[0] = 9;
            List<TopicSnapshot> events = new ArrayList<>();
            var subscription = hub.subscribe("status", value -> { events.add(value); return completed(); });
            byte[] changed = {2};
            assertEquals(new BoundedTopicSnapshots.PublishResult(true, 1, 1, 0), hub.publish("status", 0, changed));
            changed[0] = 9;
            assertEquals(new BoundedTopicSnapshots.PublishResult(false, 1, 0, 0), hub.publish("status", 0, new byte[] {3}));
            assertEquals(List.of(0L, 1L), events.stream().map(TopicSnapshot::version).toList());
            assertArrayEquals(new byte[] {1}, events.getFirst().payload());
            assertArrayEquals(new byte[] {2}, hub.snapshot("status").payload());
            byte[] read = hub.snapshot("status").payload();
            read[0] = 8;
            assertNotSame(read, hub.snapshot("status").payload());
            assertArrayEquals(new byte[] {2}, hub.snapshot("status").payload());
            assertEquals("status", events.getFirst().topic());
            assertEquals(1, events.getFirst().payloadBytes());
            assertNull(subscription.closeReason());
        }
    }

    /** 先注册的初始快照尚未完成时，更新排在其后，不交错发送也不缺版本。 */
    @Test
    void initialSnapshotAndUpdatesAreAtomicallyOrdered() {
        try (var hub = hub(3)) {
            List<Long> seen = new ArrayList<>();
            List<CompletableFuture<Void>> actual = new ArrayList<>();
            var subscription = hub.subscribe("status", snapshot -> {
                seen.add(snapshot.version());
                var future = new CompletableFuture<Void>(); actual.add(future); return future;
            });
            hub.publish("status", 0, new byte[] {1});
            hub.publish("status", 1, new byte[] {2});
            assertEquals(List.of(0L), seen);
            actual.get(0).complete(null);
            assertEquals(List.of(0L, 1L), seen);
            actual.get(1).complete(null);
            assertEquals(List.of(0L, 1L, 2L), seen);
            subscription.close();
            assertFalse(subscription.drained().toCompletableFuture().isDone());
            actual.get(2).complete(null);
            assertTrue(subscription.drained().toCompletableFuture().isDone());
            assertEquals(0, hub.retainedSubscriptions());
        }
    }

    /** 慢消费者不静默漏更新；断开原因可见且真正发送结束前槽位不能反复复用。 */
    @Test
    void slowConsumerIsDisconnectedAndReconnectGetsCurrentSnapshot() {
        try (var hub = hub(1)) {
            var actual = new CompletableFuture<Void>();
            var subscription = hub.subscribe("status", snapshot -> actual);
            var published = hub.publish("status", 0, new byte[] {1});
            assertTrue(published.applied());
            assertEquals(0, published.acceptedSubscribers());
            assertEquals(1, published.disconnectedSubscribers());
            assertEquals(BoundedTopicSnapshots.CloseReason.SLOW_CONSUMER, subscription.closed().toCompletableFuture().join());
            assertCode(TopicSnapshotException.Code.SUBSCRIPTION_LIMIT, () -> hub.subscribe("status", value -> completed()));
            actual.complete(null);
            List<Long> versions = new ArrayList<>();
            var replacement = hub.subscribe("status", value -> { versions.add(value.version()); return completed(); });
            assertEquals(List.of(1L), versions);
            replacement.close();
        }
    }

    /** 公开观察Future的取消不会取消真实发送，更不能放掉容量。 */
    @Test
    void observerCancellationCannotReleaseInflightBudget() {
        try (var hub = hub(2)) {
            var actual = new CompletableFuture<Void>();
            var subscription = hub.subscribe("status", snapshot -> actual);
            subscription.closed().toCompletableFuture().cancel(true);
            subscription.drained().toCompletableFuture().cancel(true);
            hub.drained().toCompletableFuture().cancel(true);
            subscription.close();
            assertFalse(actual.isDone());
            assertEquals(1, hub.retainedSubscriptions());
            actual.complete(null);
            assertEquals(0, hub.retainedSubscriptions());
            assertEquals(BoundedTopicSnapshots.CloseReason.SUBSCRIBER_CLOSED, subscription.closed().toCompletableFuture().join());
            assertTrue(subscription.drained().toCompletableFuture().isDone());
        }
    }

    /** 源发送stage被取消只能隔离；连接关闭失败/取消仍不等于IO已终止。 */
    @Test
    void cancelledSourceNeedsActualTransportTermination() {
        for (boolean wrapped : new boolean[] {false, true}) {
        try (var hub = hub(2)) {
            var actual = new CompletableFuture<Void>();
            var subscription = hub.subscribe("status", snapshot -> actual);
            assertThrows(IllegalStateException.class, () -> subscription.releaseAfterTransportClosed(completed()));
            if (wrapped) {
                actual.completeExceptionally(new CompletionException(new java.util.concurrent.CancellationException()));
            } else {
                actual.cancel(true);
            }
            assertEquals(BoundedTopicSnapshots.CloseReason.DELIVERY_CANCELLED, subscription.closeReason());
            assertEquals(1, hub.retainedSubscriptions());
            var proof = new CompletableFuture<Void>();
            subscription.releaseAfterTransportClosed(proof);
            assertThrows(IllegalStateException.class, () -> subscription.releaseAfterTransportClosed(completed()));
            proof.cancel(true);
            assertEquals(1, hub.retainedSubscriptions());
            subscription.releaseAfterTransportClosed(CompletableFuture.failedFuture(new IllegalStateException("close failed")));
            assertEquals(1, hub.retainedSubscriptions());
            subscription.releaseAfterTransportClosed(completed());
            assertEquals(0, hub.retainedSubscriptions());
            assertTrue(subscription.drained().toCompletableFuture().isDone());
            subscription.releaseAfterTransportClosed(completed());
            assertEquals(0, hub.retainedSubscriptions());
        }
        }
    }

    /** 正常发送先完成、close立即排空时，随后真实连接关闭确认可安全重复。 */
    @Test
    void alreadyDrainedSubscriptionAcceptsRepeatedTransportConfirmation() {
        try (var hub = hub(2)) {
            var subscription = hub.subscribe("status", snapshot -> completed());
            assertThrows(IllegalStateException.class, () -> subscription.releaseAfterTransportClosed(completed()));
            subscription.close();
            assertTrue(subscription.drained().toCompletableFuture().isDone());
            assertEquals(0, hub.retainedSubscriptions());
            subscription.releaseAfterTransportClosed(completed());
            subscription.releaseAfterTransportClosed(completed());
            var replacement = hub.subscribe("status", snapshot -> completed());
            subscription.releaseAfterTransportClosed(completed());
            assertEquals(1, hub.retainedSubscriptions());
            replacement.close();
        }
    }

    /** 一个确认仍在途期间真实发送已结束；重复确认不占新预算，也不影响替代订阅。 */
    @Test
    void completedDeliveryMakesPendingTransportConfirmationHarmless() {
        try (var hub = hub(2)) {
            var actual = new CompletableFuture<Void>();
            var proof = new CompletableFuture<Void>();
            var subscription = hub.subscribe("status", snapshot -> actual);
            subscription.close();
            subscription.releaseAfterTransportClosed(proof);
            assertThrows(IllegalStateException.class, () -> subscription.releaseAfterTransportClosed(completed()));
            actual.complete(null);
            assertTrue(subscription.drained().toCompletableFuture().isDone());
            assertFalse(proof.isDone());
            subscription.releaseAfterTransportClosed(completed());
            var replacement = hub.subscribe("status", snapshot -> completed());
            proof.complete(null);
            assertEquals(1, hub.retainedSubscriptions());
            replacement.close();
        }
    }

    /** 同步抛错、返回null或异步失败均明确断开，其完成事实允许释放槽位。 */
    @Test
    void callbackFailureNeverMasqueradesAsSuccessfulDelivery() {
        try (var hub = hub(3)) {
            var thrown = hub.subscribe("status", value -> { throw new IllegalStateException("private payload"); });
            assertEquals(BoundedTopicSnapshots.CloseReason.DELIVERY_FAILED, thrown.closeReason());
            assertEquals(0, hub.retainedSubscriptions());
            var missing = hub.subscribe("status", value -> null);
            assertEquals(BoundedTopicSnapshots.CloseReason.DELIVERY_FAILED, missing.closeReason());
            var failed = hub.subscribe("status", value -> CompletableFuture.failedFuture(new IllegalArgumentException("failure")));
            assertEquals(BoundedTopicSnapshots.CloseReason.DELIVERY_FAILED, failed.closeReason());
            assertEquals(0, hub.retainedSubscriptions());
        }
    }

    /** 同步回调内重入发布必须线性化，数千次连续完成不递归发送。 */
    @Test
    void reentrantPublicationUsesIterativeOrderedDelivery() {
        try (var hub = hub(2)) {
            AtomicInteger inside = new AtomicInteger();
            AtomicInteger deliveries = new AtomicInteger();
            var subscription = hub.subscribe("status", value -> {
                assertEquals(1, inside.incrementAndGet());
                deliveries.incrementAndGet();
                if (value.version() < 5000) { hub.publish("status", value.version(), new byte[0]); }
                inside.decrementAndGet();
                return completed();
            });
            assertEquals(5001, deliveries.get());
            assertEquals(5000, hub.snapshot("status").version());
            subscription.close();
        }
    }

    /** 单主题简单预算。 */
    private static BoundedTopicSnapshots.Config config(final int pending) {
        return new BoundedTopicSnapshots.Config(2, 1, 1, pending, 32);
    }

    /** 固定初值。 */
    private static BoundedTopicSnapshots hub(final int pending) {
        return new BoundedTopicSnapshots(config(pending), Map.of("status", new byte[0]));
    }

    /** 已真实完成的测试发送。 */
    private static CompletableFuture<Void> completed() { return CompletableFuture.completedFuture(null); }

    /** 稳定错误而非异常敏感文案。 */
    private static void assertCode(final TopicSnapshotException.Code code, final Runnable action) {
        assertEquals(code, assertThrows(TopicSnapshotException.class, action::run).code());
    }
}
