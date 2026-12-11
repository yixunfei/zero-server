package group.zn.zero.social.chat;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.social.ReceiptStatus;
import group.zn.zero.social.SocialError;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 聊天语义、有限资源与真实锁外权限交汇；不以网络模拟声称端到端聊天完成。 */
class ChatChannelServiceTest {
    private static final ChatAccess ALLOW = (subject, channel, action) -> true;

    @Test void windowGapAndOriginalReceiptSurviveEviction() {
        try (var service = service(limits(2, 4, 8, 16, 8, 16, 20), ALLOW)) {
            var first = service.send("alice", "main", "m1", "one");
            service.send("bob", "main", "m2", "two");
            service.send("alice", "main", "m3", "three");
            ChatHistory history = service.history("bob", "main", 0, 2);
            assertEquals(2, history.firstSequence());
            assertEquals(3, history.lastSequence());
            assertTrue(history.historyGap());
            assertEquals(List.of("two", "three"), history.messages().stream().map(ChatMessage::text).toList());
            assertFalse(service.history("bob", "main", 1, 1).historyGap());
            assertThrows(UnsupportedOperationException.class, () -> history.messages().clear());
            assertSame(first, service.send("alice", "main", "m1", "one"));
            assertEquals(first, service.receipt("alice", "main", service.epoch(), "m1").message().orElseThrow());
            error(SocialError.SOCIAL_IDEMPOTENCY_CONFLICT, () -> service.send("alice", "main", "m1", "changed"));
            assertEquals(3, service.history("alice", "main", 0, 2).lastSequence());
        }
    }

    @Test void utf8ControlAndMalformedInputAreRejectedBeforeMutation() {
        ChatLimits limits = new ChatLimits(1, 3, 2, 2, 4, 8, 8, 5, 5, 10, 1000, 2);
        try (var service = service(limits, ALLOW)) {
            service.send("a", "main", "one", "éé");
            service.send("a", "main", "two", "😀");
            for (String text : List.of("ééa", "😀a", "\uD800", "\uDC00", "a\nb", "   ", "abcde")) {
                error(SocialError.SOCIAL_INVALID_INPUT, () -> service.send("a", "main", "bad", text));
            }
            error(SocialError.SOCIAL_INVALID_INPUT, () -> service.send("a", "main", "bad", null));
            for (String id : List.of("", " space", "a/b", ".lead", "x".repeat(129))) {
                error(SocialError.SOCIAL_INVALID_INPUT, () -> service.send(id, "main", "bad", "ok"));
            }
            assertEquals(2, service.history("a", "main", 0, 2).lastSequence());
            assertEquals(ReceiptStatus.NOT_RECORDED, service.receipt("a", "main", service.epoch(), "bad").status());
        }
    }

    @Test void windowByteEvictionAndGlobalBudgetsDoNotMutateOtherChannels() {
        ChatLimits limits = new ChatLimits(2, 3, 2, 3, 4, 6, 7, 10, 10, 20, 1000, 2);
        try (var service = new ChatChannelService(limits, Set.of("a", "b"), ALLOW)) {
            service.send("u", "a", "a1", "1234");
            service.send("u", "b", "b1", "123");
            error(SocialError.SOCIAL_CAPACITY, () -> service.send("u", "b", "b2", "12"));
            assertEquals(1, service.history("u", "b", 0, 2).lastSequence());
            service.send("u", "a", "a2", "abcd");
            assertEquals(2, service.history("u", "a", 0, 2).firstSequence());
            assertTrue(service.history("u", "a", 0, 2).historyGap());
        }
        ChatLimits counts = new ChatLimits(2, 3, 2, 2, 4, 8, 16, 10, 10, 20, 1000, 2);
        try (var service = new ChatChannelService(counts, Set.of("a", "b"), ALLOW)) {
            service.send("u", "a", "1", "a");
            service.send("u", "b", "2", "b");
            error(SocialError.SOCIAL_CAPACITY, () -> service.send("u", "a", "3", "c"));
            assertEquals(1, service.history("u", "a", 0, 2).messages().size());
        }
    }

    @Test void receiptCapacityIsIndependentOfSlidingWindowAndSubject() {
        ChatLimits limits = new ChatLimits(2, 3, 1, 2, 8, 8, 16, 2, 3, 20, 1000, 1);
        try (var service = new ChatChannelService(limits, Set.of("a", "b"), ALLOW)) {
            var original = service.send("alice", "a", "same", "a");
            service.send("bob", "a", "same", "b");
            error(SocialError.SOCIAL_CAPACITY, () -> service.send("alice", "a", "new", "c"));
            service.send("bob", "b", "third", "c");
            error(SocialError.SOCIAL_CAPACITY, () -> service.send("alice", "b", "last", "d"));
            assertEquals(original, service.send("alice", "a", "same", "a"));
            assertEquals(ReceiptStatus.UNKNOWN_EPOCH, service.receipt("alice", "a", "old-epoch", "same").status());
            assertEquals(ReceiptStatus.NOT_RECORDED, service.receipt("alice", "a", service.epoch(), "third").status());
        }
    }

    @Test void rateIsAcrossChannelsAndRetriesDoNotSpendQuota() {
        AtomicLong clock = new AtomicLong();
        ChatLimits limits = new ChatLimits(2, 1, 2, 4, 8, 16, 32, 10, 10, 1, 100, 2);
        try (var service = new ChatChannelService(limits, Set.of("a", "b"), ALLOW, clock::get)) {
            service.send("u", "a", "one", "a");
            assertEquals(1, service.send("u", "a", "one", "a").sequence());
            error(SocialError.SOCIAL_RATE_LIMIT, () -> service.send("u", "b", "two", "b"));
            clock.set(99_000_000);
            error(SocialError.SOCIAL_RATE_LIMIT, () -> service.send("u", "b", "two", "b"));
            clock.set(100_000_000);
            assertEquals(1, service.send("u", "b", "two", "b").sequence());
            error(SocialError.SOCIAL_CAPACITY, () -> service.send("other", "a", "three", "c"));
        }
    }

    @Test void aclAndTickerFailuresReleaseOnlyTheirOwnReservation() {
        AtomicInteger allowed = new AtomicInteger();
        ChatAccess policy = (subject, channel, action) -> {
            if (action == ChatAccess.Action.READ) return true;
            int call = allowed.incrementAndGet();
            if (call == 1) return false;
            if (call == 2) throw new IllegalStateException("policy unavailable");
            return true;
        };
        try (var service = service(limits(1, 1, 8, 8, 1, 1, 20), policy)) {
            error(SocialError.SOCIAL_FORBIDDEN, () -> service.send("a", "main", "one", "a"));
            assertThrows(IllegalStateException.class, () -> service.send("a", "main", "one", "a"));
            assertEquals(0, service.inFlightCount());
            assertEquals(1, service.send("a", "main", "one", "a").sequence());
        }
        AtomicBoolean failed = new AtomicBoolean();
        try (var service = new ChatChannelService(limits(1, 1, 8, 8, 1, 1, 20), Set.of("main"), ALLOW, () -> {
            if (!failed.getAndSet(true)) throw new IllegalStateException("clock failure");
            return 0;
        })) {
            assertThrows(IllegalStateException.class, () -> service.send("a", "main", "one", "a"));
            assertEquals(1, service.send("a", "main", "one", "a").sequence());
        }
    }

    @Test void realPermissionInFlightHasReceiptAndCloseWaitsForActualExit() throws Exception {
        CountDownLatch entered = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        AtomicBoolean first = new AtomicBoolean(true);
        ChatAccess policy = (subject, channel, action) -> {
            if (action == ChatAccess.Action.SEND && first.getAndSet(false)) {
                entered.countDown();
                await(release);
            }
            return true;
        };
        var executor = Executors.newSingleThreadExecutor();
        var service = service(limits(1, 1, 8, 8, 1, 1, 20), policy);
        try {
            var pending = executor.submit(() -> service.send("a", "main", "one", "a"));
            assertTrue(entered.await(2, TimeUnit.SECONDS));
            assertEquals(ReceiptStatus.IN_PROGRESS, service.receipt("a", "main", service.epoch(), "one").status());
            error(SocialError.SOCIAL_IN_PROGRESS, () -> service.send("a", "main", "one", "a"));
            error(SocialError.SOCIAL_IDEMPOTENCY_CONFLICT, () -> service.send("a", "main", "one", "b"));
            error(SocialError.SOCIAL_CAPACITY, () -> service.send("b", "main", "two", "b"));
            var observer = service.drained().toCompletableFuture();
            observer.cancel(false);
            service.close();
            assertEquals(1, service.inFlightCount());
            assertFalse(service.drained().toCompletableFuture().isDone());
            assertEquals(ReceiptStatus.IN_PROGRESS, service.receipt("a", "main", service.epoch(), "one").status());
            release.countDown();
            var failure = assertThrows(java.util.concurrent.ExecutionException.class, () -> pending.get(2, TimeUnit.SECONDS));
            assertEquals(SocialError.SOCIAL_CLOSED.code(), ((ZeroException) failure.getCause()).code());
            service.drained().toCompletableFuture().get(2, TimeUnit.SECONDS);
            assertEquals(0, service.inFlightCount());
            assertEquals(ReceiptStatus.NOT_RECORDED, service.receipt("a", "main", service.epoch(), "one").status());
            assertTrue(service.history("a", "main", 0, 1).messages().isEmpty());
        } finally {
            release.countDown(); service.close(); executor.shutdownNow();
            assertTrue(executor.awaitTermination(2, TimeUnit.SECONDS));
        }
    }

    @Test void cancellingCallerWaitDoesNotHideLaterCommittedMessage() throws Exception {
        CountDownLatch entered = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        CountDownLatch finished = new CountDownLatch(1);
        AtomicBoolean first = new AtomicBoolean(true);
        var executor = Executors.newSingleThreadExecutor();
        try (var service = service(ChatLimits.defaults(), (subject, channel, action) -> {
            if (action == ChatAccess.Action.SEND && first.getAndSet(false)) { entered.countDown(); await(release); }
            return true;
        })) {
            try {
                var waiting = executor.submit(() -> {
                    try { return service.send("a", "main", "one", "message"); }
                    finally { finished.countDown(); }
                });
                assertTrue(entered.await(2, TimeUnit.SECONDS));
                assertTrue(waiting.cancel(false));
                assertEquals(ReceiptStatus.IN_PROGRESS, service.receipt("a", "main", service.epoch(), "one").status());
                assertEquals(1, service.inFlightCount());
                release.countDown();
                assertTrue(finished.await(2, TimeUnit.SECONDS));
                assertEquals(ReceiptStatus.COMMITTED, service.receipt("a", "main", service.epoch(), "one").status());
                assertEquals(1, service.history("a", "main", 0, 1).lastSequence());
                assertEquals(0, service.inFlightCount());
            } finally { release.countDown(); }
        } finally { release.countDown(); executor.shutdownNow(); assertTrue(executor.awaitTermination(2, TimeUnit.SECONDS)); }
    }

    @Test void concurrentIndependentSendsAreOrderedAndReceiptsPreserved() throws Exception {
        try (var service = service(ChatLimits.defaults(), ALLOW)) {
            var executor = Executors.newFixedThreadPool(4);
            try {
                List<java.util.concurrent.Callable<ChatMessage>> tasks = new java.util.ArrayList<>();
                for (int i = 0; i < 16; i++) {
                    String id = "op" + i;
                    tasks.add(() -> service.send("alice", "main", id, id));
                }
                for (var future : executor.invokeAll(tasks)) assertTrue(future.get(2, TimeUnit.SECONDS).sequence() > 0);
                ChatHistory history = service.history("alice", "main", 0, 100);
                assertEquals(16, history.messages().size());
                for (int i = 0; i < 16; i++) assertEquals(i + 1, history.messages().get(i).sequence());
                var original = service.send("alice", "main", "op0", "op0");
                assertEquals(original, service.receipt("alice", "main", service.epoch(), "op0").message().orElseThrow());
            } finally { executor.shutdownNow(); assertTrue(executor.awaitTermination(2, TimeUnit.SECONDS)); }
        }
    }

    @Test void defaultsConfigurationQueriesAndClosureAreExplicit() {
        assertEquals(1000, ChatLimits.defaults().rateWindowMillis());
        assertThrows(IllegalArgumentException.class, () -> limits(0, 1, 8, 8, 1, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> limits(2, 1, 8, 8, 1, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> limits(1, 1, 8, 4, 1, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> limits(1, 1, 8, 8, 2, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> new ChatLimits(1, 1, 1, 1, 65_537, 65_537, 65_537, 1, 1, 1, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> new ChatLimits(1, 1, 1, 1, 8, 8, 8, 1, 1, 1, 3_600_001, 1));
        var selected = new HashSet<>(Set.of("main"));
        try (var service = new ChatChannelService(limits(1, 1, 8, 8, 1, 1, 20), selected, ALLOW)) {
            selected.clear();
            assertTrue(service.history("a", "main", 0, 1).messages().isEmpty());
            error(SocialError.SOCIAL_UNKNOWN_CHANNEL, () -> service.send("a", "unknown", "op", "text"));
            error(SocialError.SOCIAL_VERSION_CONFLICT, () -> service.history("a", "main", 1, 1));
            error(SocialError.SOCIAL_INVALID_INPUT, () -> service.history("a", "main", -1, 1));
            error(SocialError.SOCIAL_INVALID_INPUT, () -> service.history("a", "main", 0, 0));
            error(SocialError.SOCIAL_INVALID_INPUT, () -> service.history("a", "main", 0, 2));
            service.send("a", "main", "op", "text");
            service.close(); service.close();
            assertTrue(service.drained().toCompletableFuture().isDone());
            assertEquals(ReceiptStatus.COMMITTED, service.receipt("a", "main", service.epoch(), "op").status());
            error(SocialError.SOCIAL_CLOSED, () -> service.send("a", "main", "op2", "new"));
        }
        assertThrows(IllegalArgumentException.class, () -> new ChatChannelService(limits(1, 1, 8, 8, 1, 1, 20), Set.of("a", "b"), ALLOW));
        try (var first = service(ChatLimits.defaults(), ALLOW); var second = service(ChatLimits.defaults(), ALLOW)) {
            assertNotEquals(first.epoch(), second.epoch());
        }
    }

    private static ChatChannelService service(final ChatLimits limits, final ChatAccess access) {
        return new ChatChannelService(limits, Set.of("main"), access, () -> 0);
    }
    private static ChatLimits limits(final int perMessages, final int totalMessages, final int perBytes,
            final int totalBytes, final int perReceipts, final int totalReceipts, final int rate) {
        return new ChatLimits(1, 3, perMessages, totalMessages, Math.min(8, perBytes), perBytes, totalBytes,
                perReceipts, totalReceipts, rate, 1000, perMessages);
    }
    private static void error(final SocialError error, final org.junit.jupiter.api.function.Executable operation) {
        assertEquals(error.code(), assertThrows(ZeroException.class, operation).code());
    }
    private static void await(final CountDownLatch latch) {
        try { if (!latch.await(2, TimeUnit.SECONDS)) throw new AssertionError("permission probe timed out"); }
        catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new AssertionError(failure); }
    }
}
