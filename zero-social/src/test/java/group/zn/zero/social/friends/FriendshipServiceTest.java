package group.zn.zero.social.friends;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.social.ReceiptStatus;
import group.zn.zero.social.SocialError;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 双边关系、墓碑、收据和真实并发检查；无需房间或网络依赖。 */
class FriendshipServiceTest {
    private static final FriendshipAccess ALLOW = (subject, target, action) -> true;

    @Test void canonicalPairAndBothIndexesCommitTogetherWithTombstones() {
        try (var service = service(FriendshipLimits.defaults(), ALLOW)) {
            var request = service.request("z", "a", 0, "request");
            assertEquals("a", request.first());
            assertEquals("z", request.second());
            assertEquals("z", request.requester());
            assertEquals(request, one(service, "a"));
            assertEquals(request, one(service, "z"));
            error(SocialError.SOCIAL_RELATION_STATE, () -> service.accept("z", "a", 1, "self-accept"));
            error(SocialError.SOCIAL_RELATION_STATE, () -> service.request("a", "z", 1, "reverse"));
            var accepted = service.accept("a", "z", 1, "accept");
            assertEquals(Friendship.State.ACCEPTED, accepted.state());
            assertEquals(accepted, one(service, "z"));
            var removed = service.remove("z", "a", 2, "remove");
            assertEquals(Friendship.State.REMOVED, removed.state());
            assertEquals(3, removed.version());
            assertEquals(removed, one(service, "a"));
            assertEquals(accepted, service.accept("a", "z", 1, "accept"));
            assertEquals(removed, one(service, "z"));
            error(SocialError.SOCIAL_VERSION_CONFLICT, () -> service.accept("a", "z", 1, "old-new-key"));
            error(SocialError.SOCIAL_VERSION_CONFLICT, () -> service.request("z", "a", 0, "new"));
            var renewed = service.request("a", "z", 3, "renew");
            assertEquals(4, renewed.version());
            assertEquals("a", renewed.requester());
            var cancelled = service.remove("a", "z", 4, "cancel");
            assertEquals(Friendship.State.REMOVED, cancelled.state());
        }
    }

    @Test void permissionsIntentAndEpochQueriesCannotReadOthersReceipts() {
        FriendshipAccess acl = (subject, target, action) -> !subject.equals("blocked") && !target.equals("unknown");
        try (var service = service(FriendshipLimits.defaults(), acl)) {
            error(SocialError.SOCIAL_FORBIDDEN, () -> service.request("blocked", "a", 0, "op"));
            error(SocialError.SOCIAL_FORBIDDEN, () -> service.request("a", "unknown", 0, "op"));
            var original = service.request("a", "b", 0, "op");
            error(SocialError.SOCIAL_IDEMPOTENCY_CONFLICT, () -> service.request("a", "c", 0, "op"));
            error(SocialError.SOCIAL_IDEMPOTENCY_CONFLICT, () -> service.remove("a", "b", 1, "op"));
            error(SocialError.SOCIAL_IDEMPOTENCY_CONFLICT, () -> service.request("a", "b", 1, "op"));
            assertEquals(original, service.receipt("a", service.epoch(), "op").relationship().orElseThrow());
            assertEquals(ReceiptStatus.NOT_RECORDED, service.receipt("b", service.epoch(), "op").status());
            assertEquals(ReceiptStatus.UNKNOWN_EPOCH, service.receipt("a", "previous", "op").status());
            error(SocialError.SOCIAL_FORBIDDEN, () -> service.list("blocked", "", 1));
            error(SocialError.SOCIAL_FORBIDDEN, () -> service.receipt("blocked", service.epoch(), "op"));
        }
    }

    @Test void invalidInputsAndTransitionsDoNotLeaveReservations() {
        try (var service = service(FriendshipLimits.defaults(), ALLOW)) {
            error(SocialError.SOCIAL_INVALID_INPUT, () -> service.request("a", "a", 0, "op"));
            error(SocialError.SOCIAL_INVALID_INPUT, () -> service.request("a", "b", -1, "op"));
            error(SocialError.SOCIAL_INVALID_INPUT, () -> service.request("a", "b", Long.MAX_VALUE, "op"));
            error(SocialError.SOCIAL_INVALID_INPUT, () -> service.request("a", "bad/target", 0, "op"));
            error(SocialError.SOCIAL_RELATION_STATE, () -> service.accept("a", "b", 0, "op"));
            error(SocialError.SOCIAL_RELATION_STATE, () -> service.remove("a", "b", 0, "op"));
            assertEquals(0, service.inFlightCount());
            assertEquals(ReceiptStatus.NOT_RECORDED, service.receipt("a", service.epoch(), "op").status());
            service.request("a", "b", 0, "op");
            error(SocialError.SOCIAL_RELATION_STATE, () -> service.remove("b", "a", 1, "reject-other"));
            service.remove("a", "b", 1, "cancel");
            error(SocialError.SOCIAL_RELATION_STATE, () -> service.remove("a", "b", 2, "again"));
            error(SocialError.SOCIAL_INVALID_INPUT, () -> service.list("a", null, 1));
            error(SocialError.SOCIAL_INVALID_INPUT, () -> service.list("a", "bad/cursor", 1));
            error(SocialError.SOCIAL_INVALID_INPUT, () -> service.list("a", "", 0));
            error(SocialError.SOCIAL_INVALID_INPUT, () -> service.list("a", "", 101));
        }
    }

    @Test void subjectPairAndTombstoneBudgetsNeverEvictRelations() {
        try (var service = service(limits(3, 2, 2, 2, 2, 10, 20), ALLOW)) {
            service.request("a", "b", 0, "ab");
            service.request("a", "c", 0, "ac");
            error(SocialError.SOCIAL_CAPACITY, () -> service.request("b", "c", 0, "bc"));
            service.remove("a", "b", 1, "remove");
            error(SocialError.SOCIAL_CAPACITY, () -> service.request("b", "c", 0, "bc"));
            assertEquals(2, service.list("a", "", 2).relationships().size());
            assertTrue(service.list("b", "", 2).relationships().stream().anyMatch(value -> value.state() == Friendship.State.REMOVED));
        }
        try (var service = service(limits(2, 4, 2, 2, 2, 10, 20), ALLOW)) {
            service.request("a", "b", 0, "ab");
            error(SocialError.SOCIAL_CAPACITY, () -> service.request("a", "c", 0, "ac"));
        }
        try (var service = service(limits(4, 4, 1, 1, 1, 10, 20), ALLOW)) {
            service.request("a", "b", 0, "ab");
            error(SocialError.SOCIAL_CAPACITY, () -> service.request("c", "b", 0, "cb"));
            error(SocialError.SOCIAL_CAPACITY, () -> service.request("a", "c", 0, "ac"));
        }
    }

    @Test void pendingAndFriendBudgetsAreSymmetricAndReleasedOnTransition() {
        try (var service = service(limits(5, 10, 4, 1, 1, 20, 40), ALLOW)) {
            service.request("a", "b", 0, "ab");
            error(SocialError.SOCIAL_CAPACITY, () -> service.request("c", "b", 0, "cb"));
            service.accept("b", "a", 1, "accept-ab");
            service.request("c", "b", 0, "cb");
            error(SocialError.SOCIAL_CAPACITY, () -> service.accept("b", "c", 1, "accept-cb"));
            assertEquals(Friendship.State.PENDING, one(service, "c").state());
            service.remove("a", "b", 2, "remove-ab");
            service.accept("b", "c", 1, "accept-cb");
            assertEquals(Friendship.State.ACCEPTED, one(service, "c").state());
        }
    }

    @Test void receiptCapacityAndFailureReleaseHaveNoSilentEviction() {
        FriendshipLimits limits = limits(4, 4, 2, 2, 2, 1, 2);
        try (var service = service(limits, ALLOW)) {
            service.request("a", "b", 0, "one");
            error(SocialError.SOCIAL_CAPACITY, () -> service.remove("a", "b", 1, "two"));
            service.accept("b", "a", 1, "accept");
            error(SocialError.SOCIAL_CAPACITY, () -> service.request("c", "d", 0, "new"));
            assertEquals(Friendship.State.PENDING, service.request("a", "b", 0, "one").state());
        }
        AtomicBoolean fail = new AtomicBoolean(true);
        try (var service = service(limits, (subject, target, action) -> {
            if (fail.getAndSet(false)) throw new IllegalStateException("permission unavailable");
            return true;
        })) {
            assertThrows(IllegalStateException.class, () -> service.request("a", "b", 0, "one"));
            assertEquals(0, service.inFlightCount());
            assertEquals(1, service.request("a", "b", 0, "one").version());
        }
    }

    @Test void paginationIsSortedImmutableAndIncludesTombstones() {
        try (var service = service(FriendshipLimits.defaults(), ALLOW)) {
            assertTrue(service.list("alone", "", 10).relationships().isEmpty());
            service.request("a", "d", 0, "ad");
            service.request("a", "b", 0, "ab");
            service.request("a", "c", 0, "ac");
            service.remove("a", "b", 1, "delete");
            var first = service.list("a", "", 2);
            assertEquals(List.of("b", "c"), first.relationships().stream().map(Friendship::second).toList());
            assertEquals("c", first.nextCursor());
            assertThrows(UnsupportedOperationException.class, () -> first.relationships().clear());
            var last = service.list("a", first.nextCursor(), 2);
            assertEquals("d", last.relationships().getFirst().second());
            assertEquals("", last.nextCursor());
            assertTrue(service.list("a", "z", 2).relationships().isEmpty());
        }
    }

    @Test void inFlightPermissionIsQueryableAndClosePreventsLateCommit() throws Exception {
        CountDownLatch entered = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        FriendshipAccess acl = (subject, target, action) -> {
            if (action == FriendshipAccess.Action.REQUEST) { entered.countDown(); await(release); }
            return true;
        };
        var executor = Executors.newSingleThreadExecutor();
        var service = service(limits(2, 1, 1, 1, 1, 1, 1), acl);
        try {
            var running = executor.submit(() -> service.request("a", "b", 0, "one"));
            assertTrue(entered.await(2, TimeUnit.SECONDS));
            assertEquals(ReceiptStatus.IN_PROGRESS, service.receipt("a", service.epoch(), "one").status());
            error(SocialError.SOCIAL_IN_PROGRESS, () -> service.request("a", "b", 0, "one"));
            error(SocialError.SOCIAL_IDEMPOTENCY_CONFLICT, () -> service.request("a", "c", 0, "one"));
            error(SocialError.SOCIAL_CAPACITY, () -> service.request("b", "a", 0, "two"));
            service.close();
            service.drained().toCompletableFuture().cancel(false);
            assertFalse(service.drained().toCompletableFuture().isDone());
            assertEquals(1, service.inFlightCount());
            release.countDown();
            var failure = assertThrows(java.util.concurrent.ExecutionException.class, () -> running.get(2, TimeUnit.SECONDS));
            assertEquals(SocialError.SOCIAL_CLOSED.code(), ((ZeroException) failure.getCause()).code());
            service.drained().toCompletableFuture().get(2, TimeUnit.SECONDS);
            assertEquals(ReceiptStatus.NOT_RECORDED, service.receipt("a", service.epoch(), "one").status());
            assertTrue(service.list("a", "", 1).relationships().isEmpty());
        } finally {
            release.countDown(); service.close(); executor.shutdownNow();
            assertTrue(executor.awaitTermination(2, TimeUnit.SECONDS));
        }
    }

    @Test void cancelledCallerStillFindsActualCommittedReceipt() throws Exception {
        CountDownLatch entered = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        CountDownLatch finished = new CountDownLatch(1);
        var executor = Executors.newSingleThreadExecutor();
        try (var service = service(FriendshipLimits.defaults(), (subject, target, action) -> {
            if (action == FriendshipAccess.Action.REQUEST) { entered.countDown(); await(release); }
            return true;
        })) {
            try {
                var waiting = executor.submit(() -> {
                    try { return service.request("a", "b", 0, "one"); }
                    finally { finished.countDown(); }
                });
                assertTrue(entered.await(2, TimeUnit.SECONDS));
                assertTrue(waiting.cancel(false));
                assertEquals(ReceiptStatus.IN_PROGRESS, service.receipt("a", service.epoch(), "one").status());
                assertEquals(1, service.inFlightCount());
                release.countDown();
                assertTrue(finished.await(2, TimeUnit.SECONDS));
                assertEquals(ReceiptStatus.COMMITTED, service.receipt("a", service.epoch(), "one").status());
                assertEquals(one(service, "a"), one(service, "b"));
                assertEquals(0, service.inFlightCount());
            } finally { release.countDown(); }
        } finally { release.countDown(); executor.shutdownNow(); assertTrue(executor.awaitTermination(2, TimeUnit.SECONDS)); }
    }

    @Test void concurrentAcceptAndCancelCannotSplitPairOrIndexes() throws Exception {
        try (var service = service(FriendshipLimits.defaults(), ALLOW)) {
            service.request("a", "b", 0, "request");
            CountDownLatch start = new CountDownLatch(1);
            var executor = Executors.newFixedThreadPool(2);
            try {
                var accept = executor.submit(() -> compete(start, () -> service.accept("b", "a", 1, "accept")));
                var cancel = executor.submit(() -> compete(start, () -> service.remove("a", "b", 1, "cancel")));
                start.countDown();
                boolean accepted = accept.get(2, TimeUnit.SECONDS);
                boolean cancelled = cancel.get(2, TimeUnit.SECONDS);
                assertNotEquals(accepted, cancelled);
                assertEquals(one(service, "a"), one(service, "b"));
                assertEquals(2, one(service, "a").version());
                assertEquals(accepted ? Friendship.State.ACCEPTED : Friendship.State.REMOVED, one(service, "a").state());
            } finally { start.countDown(); executor.shutdownNow(); assertTrue(executor.awaitTermination(2, TimeUnit.SECONDS)); }
        }
    }

    @Test void configurationsAndClosedQueriesHaveExplicitContracts() {
        assertEquals(1024, FriendshipLimits.defaults().maxSubjects());
        assertThrows(IllegalArgumentException.class, () -> limits(1, 1, 1, 1, 1, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> limits(2, 0, 1, 1, 1, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> limits(2, 1, 2, 1, 1, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> limits(2, 1, 1, 2, 1, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> limits(2, 1, 1, 1, 2, 1, 1));
        assertThrows(IllegalArgumentException.class, () -> limits(2, 1, 1, 1, 1, 2, 1));
        assertThrows(IllegalArgumentException.class, () -> new FriendshipLimits(2, 1, 1, 1, 1, 1, 1, 2));
        try (var service = service(FriendshipLimits.defaults(), ALLOW); var another = service(FriendshipLimits.defaults(), ALLOW)) {
            assertNotEquals(service.epoch(), another.epoch());
            var original = service.request("a", "b", 0, "op");
            service.close(); service.close();
            assertTrue(service.drained().toCompletableFuture().isDone());
            assertEquals(original, service.receipt("a", service.epoch(), "op").relationship().orElseThrow());
            assertEquals(original, one(service, "b"));
            error(SocialError.SOCIAL_CLOSED, () -> service.accept("b", "a", 1, "accept"));
        }
    }

    private static boolean compete(final CountDownLatch start, final java.util.concurrent.Callable<Friendship> action) throws Exception {
        await(start);
        try { action.call(); return true; }
        catch (ZeroException failure) { assertEquals(SocialError.SOCIAL_VERSION_CONFLICT.code(), failure.code()); return false; }
    }
    private static Friendship one(final FriendshipService service, final String subject) {
        return service.list(subject, "", 1).relationships().getFirst();
    }
    private static FriendshipService service(final FriendshipLimits limits, final FriendshipAccess access) {
        return new FriendshipService(limits, access);
    }
    private static FriendshipLimits limits(final int subjects, final int pairs, final int perSubject,
            final int pending, final int friends, final int receipts, final int totalReceipts) {
        return new FriendshipLimits(subjects, pairs, perSubject, pending, friends, receipts, totalReceipts, perSubject);
    }
    private static void error(final SocialError error, final org.junit.jupiter.api.function.Executable operation) {
        assertEquals(error.code(), assertThrows(ZeroException.class, operation).code());
    }
    private static void await(final CountDownLatch latch) {
        try { if (!latch.await(2, TimeUnit.SECONDS)) throw new AssertionError("permission probe timed out"); }
        catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new AssertionError(failure); }
    }
}
