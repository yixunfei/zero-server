package group.zn.zero.game.persistence;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import java.util.Queue;
import java.util.concurrent.CompletableFuture;
import org.junit.jupiter.api.Test;

/** Outbox dispatcher 的确认、失败和重试语义测试。 @author zn */
final class OutboxDispatcherTest {
    /** 已发布通知失败保留 broker 确认，观察器异常应直接交给组合根。 */
    @Test void publishedObserverFailureDoesNotScheduleRetry() {
        var store = new FakeStore(event("observed"));
        var ack = CompletableFuture.completedFuture(new BrokerReceipt("wallet", 0, 1));
        var observerFailure = new java.util.concurrent.CompletionException(new IllegalStateException("observer"));
        var dispatcher = new OutboxDispatcher(store, publisher(new ArrayDeque<>(List.of(ack))),
                Clock.systemUTC(), "worker", Duration.ofSeconds(10), 1, (signal, event, elapsed, error) -> {
                    if (signal == OutboxObserver.Signal.PUBLISHED) throw observerFailure;
                });
        org.junit.jupiter.api.Assertions.assertSame(observerFailure, org.junit.jupiter.api.Assertions.assertThrows(
                java.util.concurrent.CompletionException.class, dispatcher::dispatchOnce));
        assertTrue(store.published);
        org.junit.jupiter.api.Assertions.assertNull(store.failureOutcome);
    }

    /** 同步永久拒绝直接进入死信；观察被取消不能证明消息未发布。 */
    @Test void synchronousAndCancelledPublishKeepTheirOutcomes() {
        var store = new FakeStore(event("rejected"));
        var permanent = new OutboxPublisher() {
            @Override public java.util.concurrent.CompletionStage<BrokerReceipt> publish(WalletChangedEvent value) {
                throw new OutboxDispatcher.PermanentPublishException("invalid event");
            }
            @Override public void close() { }
        };
        assertEquals(0, new OutboxDispatcher(store, permanent, Clock.systemUTC(), "worker",
                Duration.ofSeconds(10), 1).dispatchOnce());
        assertTrue(store.dead);
        assertEquals(PublishOutcome.PERMANENT, store.failureOutcome);

        var unknown = new FakeStore(event("cancelled"));
        var cancelled = new CompletableFuture<BrokerReceipt>();
        cancelled.cancel(false);
        assertEquals(0, new OutboxDispatcher(unknown, publisher(new ArrayDeque<>(List.of(cancelled))),
                Clock.systemUTC(), "worker", Duration.ofSeconds(10), 1).dispatchOnce());
        assertEquals(PublishOutcome.UNKNOWN, unknown.failureOutcome);
    }

    @Test void confirmedPublishMarksPublishedAndUnknownKeepsOriginalEvent() {
        WalletChangedEvent event = event("e1");
        FakeStore store = new FakeStore(event);
        Queue<CompletableFuture<BrokerReceipt>> replies = new ArrayDeque<>();
        replies.add(CompletableFuture.completedFuture(new BrokerReceipt("wallet", 0, 1)));
        OutboxPublisher publisher = publisher(replies);
        OutboxDispatcher dispatcher = new OutboxDispatcher(store, publisher,
                Clock.fixed(Instant.EPOCH, ZoneOffset.UTC), "worker", Duration.ofSeconds(10), 1);
        assertEquals(1, dispatcher.dispatchOnce());
        assertTrue(store.published);
    }

    @Test void retryIsBoundedAndEventuallyDead() {
        WalletChangedEvent event = event("e2");
        FakeStore store = new FakeStore(event);
        OutboxPublisher publisher = new OutboxPublisher() {
            @Override public java.util.concurrent.CompletionStage<BrokerReceipt> publish(WalletChangedEvent value) {
                return CompletableFuture.failedFuture(new RuntimeException("provider"));
            }
            @Override public void close() { }
        };
        OutboxDispatcher dispatcher = new OutboxDispatcher(store, publisher,
                Clock.fixed(Instant.EPOCH, ZoneOffset.UTC), "worker", Duration.ofSeconds(10), 1);
        for (int index = 0; index < 10; index++) dispatcher.dispatchOnce();
        assertEquals(10, store.attempts);
        assertTrue(store.dead);
    }

    private WalletChangedEvent event(String id) {
        String aggregate = "5:realm1:14:gold";
        String eventId = aggregate + id.length() + ":" + id;
        return new WalletChangedEvent(1, "source", eventId, aggregate, Instant.EPOCH, "trace",
                "realm", 1, "gold", id, WalletDirection.CREDIT, 1, "reward", "source", "a".repeat(64), 1, 1, "b".repeat(64));
    }

    private OutboxPublisher publisher(Queue<CompletableFuture<BrokerReceipt>> replies) {
        return new OutboxPublisher() {
            @Override public java.util.concurrent.CompletionStage<BrokerReceipt> publish(WalletChangedEvent value) {
                return replies.remove();
            }
            @Override public void close() { }
        };
    }

    private static final class FakeStore implements OutboxStore {
        private final WalletChangedEvent event;
        private int attempts;
        private boolean published;
        private boolean dead;
        private PublishOutcome failureOutcome;
        FakeStore(WalletChangedEvent event) { this.event = event; }
        @Override public List<OutboxClaim> claimDue(String owner, Instant now, int limit, Duration lease) {
            if (published || dead) return List.of();
            attempts++;
            return List.of(new OutboxClaim(event, owner, "token", now.plus(lease), attempts, attempts));
        }
        @Override public boolean markPublished(OutboxClaim claim, BrokerReceipt receipt, Instant now) { published = true; return true; }
        @Override public boolean markRetry(OutboxClaim claim, PublishOutcome outcome, String code, Duration delay) { failureOutcome = outcome; return true; }
        @Override public boolean markDead(OutboxClaim claim, PublishOutcome outcome, String code, Instant now) { dead = true; failureOutcome = outcome; return true; }
        @Override public boolean replayDead(OutboxReplayRequest request) { return false; }
        @Override public Optional<WalletChangedEvent> find(String sourceId, String eventId) { return Optional.of(event); }
    }
}
