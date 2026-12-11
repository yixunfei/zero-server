package group.zn.zero.boss;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertTimeoutPreemptively;
import group.zn.zero.core.error.ZeroException;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.AbstractList;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;

/** 真实参考规则、原子提交和精确有界资源测试，不含网络或完整反作弊声明。 @author zn */
class WorldBossServiceTest {
    private static final BossGrant GRANT = new BossGrant("auth-v1", 10, 16, 10000);
    private static final BossDefinition BOSS = new BossDefinition("world", QuotaActionValidator.RULE_VERSION, 10000);

    @Test void derivesDamageFromTrustedAttributesAndReplaysBeforeCurrentVersion() {
        var clock = new TestClock(); var calls = new AtomicInteger();
        try (var service = service(BossLimits.defaults(), clock, (subject, boss) -> GRANT, (context, evidence) -> {
            calls.incrementAndGet(); return QuotaActionValidator.defaults().validate(context, evidence);
        })) {
            var first = service.issue("alice", "world"); clock.advance(100);
            var input = submission(first, "first", evidence(100));
            var committed = service.submit("alice", input);
            assertEquals(BossReceipt.Outcome.COMMITTED, committed.outcome());
            assertEquals(100, committed.damage()); assertEquals(9900, committed.hp()); assertEquals(1, committed.version());
            var other = service.issue("bob", "world"); clock.advance(100);
            assertEquals(2, service.submit("bob", submission(other, "second", evidence(100))).version());
            assertEquals(committed, service.submit("alice", input)); assertEquals(2, calls.get());
            assertCode(BossErrorCode.ATTEMPT_CONSUMED, () -> service.submit("alice", submission(first, "changed-key", evidence(100))));
            assertCode(BossErrorCode.IDEMPOTENCY_CONFLICT, () -> service.submit("alice", submission(first, "first", evidence(101))));
            assertEquals(9800, service.snapshot("alice", "world").hp());
            assertEquals(BossSubmissionStatus.Status.NOT_RECORDED, service.querySubmission("bob", first.epoch(), "first").status());
            service.close();
            assertEquals(committed, service.submit("alice", input));
            assertEquals(committed, service.querySubmission("alice", first.epoch(), "first").receipt());
        }
    }

    @Test void permissionAndAttributeChangesRejectWithoutMutation() {
        var grant = new AtomicReference<>(GRANT); var clock = new TestClock();
        try (var service = service(BossLimits.defaults(), clock, (subject, boss) -> grant.get(), QuotaActionValidator.defaults())) {
            var permit = service.issue("alice", "world"); clock.advance(100);
            assertCode(BossErrorCode.FORBIDDEN, () -> service.submit("bob", submission(permit, "foreign", evidence(100))));
            grant.set(new BossGrant("auth-v2", 999, 16, 10000));
            assertRejected(service.submit("alice", submission(permit, "changed-auth", evidence(100))), BossErrorCode.AUTHORIZATION_CHANGED);
            grant.set(null);
            assertRejected(service.submit("alice", submission(permit, "revoked", evidence(100))), BossErrorCode.FORBIDDEN);
            assertCode(BossErrorCode.FORBIDDEN, () -> service.snapshot("alice", "world"));
            grant.set(GRANT); assertEquals(10000, service.snapshot("alice", "world").hp());
            assertEquals(1, service.usage().openAttempts());
        }
    }

    @Test void evidenceIsCopiedAfterBoundsAndClientTimeCannotReplaceServerTime() {
        var mutable = new ArrayList<>(List.of(new BossAction(1, "strike", 100)));
        var evidence = new BossEvidence(mutable); mutable.clear(); assertEquals(1, evidence.actions().size());
        assertThrows(UnsupportedOperationException.class, () -> evidence.actions().clear());
        assertCode(BossErrorCode.INVALID_EVIDENCE, () -> new BossEvidence(new AbstractList<>() {
            @Override public BossAction get(final int index) { throw new AssertionError("oversize must reject before copy"); }
            @Override public int size() { return 4097; }
        }));
        assertCode(BossErrorCode.INVALID_EVIDENCE, () -> new BossEvidence(List.of()));
        assertCode(BossErrorCode.INVALID_EVIDENCE, () -> new BossAction(-1, "strike", 0));
        assertCode(BossErrorCode.INVALID_EVIDENCE, () -> new BossAction(1, "strike", -1));
        var clock = new TestClock();
        try (var service = service(BossLimits.defaults(), clock, (subject, boss) -> GRANT, QuotaActionValidator.defaults())) {
            var permit = service.issue("alice", "world");
            assertRejected(service.submit("alice", submission(permit, "early", evidence(20000))), BossErrorCode.TOO_EARLY);
            clock.advance(100);
            assertRejected(service.submit("alice", submission(permit, "future", evidence(20000))), BossErrorCode.INVALID_EVIDENCE);
            assertRejected(service.submit("alice", submission(permit, "unknown-action", new BossEvidence(List.of(new BossAction(1, "damage", 100))))), BossErrorCode.INVALID_EVIDENCE);
            assertRejected(service.submit("alice", submission(permit, "wrong-sequence", new BossEvidence(List.of(new BossAction(2, "strike", 100))))), BossErrorCode.INVALID_EVIDENCE);
            assertEquals(10000, service.snapshot("alice", "world").hp());
        }
    }

    @Test void validatesServerActionQuotaIntervalsAndClampsFinalBossHp() {
        var clock = new TestClock();
        var grant = new BossGrant("auth", 10, 1, 10000);
        try (var service = service(BossLimits.defaults(), clock, (subject, boss) -> grant, QuotaActionValidator.defaults())) {
            var permit = service.issue("alice", "world"); clock.advance(1000);
            assertRejected(service.submit("alice", submission(permit, "cost", new BossEvidence(List.of(new BossAction(1, "heavy", 300))))), BossErrorCode.INVALID_EVIDENCE);
            assertRejected(service.submit("alice", submission(permit, "interval", new BossEvidence(List.of(new BossAction(1, "strike", 99))))), BossErrorCode.INVALID_EVIDENCE);
        }
        try (var service = new WorldBossService(BossLimits.defaults(), List.of(new BossDefinition("world", QuotaActionValidator.RULE_VERSION, 50)),
                (subject, boss) -> GRANT, QuotaActionValidator.defaults(), clock)) {
            var permit = service.issue("alice", "world"); clock.advance(100);
            var result = service.submit("alice", submission(permit, "kill", evidence(100)));
            assertEquals(50, result.damage()); assertEquals(0, result.hp());
            assertCode(BossErrorCode.BOSS_DEFEATED, () -> service.issue("bob", "world"));
        }
    }

    @Test void inProgressExistsDuringAuthorizationAndDifferentKeyCannotValidateSamePermit() throws Exception {
        var clock = new TestClock(); var gate = new CountDownLatch(1); var entered = new CountDownLatch(1);
        var checking = new AtomicReference<>(false); var validators = new AtomicInteger();
        try (var service = service(BossLimits.defaults(), clock, (subject, boss) -> {
            if (checking.get()) { entered.countDown(); await(gate); }
            return GRANT;
        }, (context, evidence) -> { validators.incrementAndGet(); return new BossEffect(100); })) {
            var permit = service.issue("alice", "world"); clock.advance(100); checking.set(true);
            var input = submission(permit, "held", evidence(100)); var executor = Executors.newSingleThreadExecutor();
            try {
                var result = executor.submit(() -> service.submit("alice", input));
                assertTrue(entered.await(3, TimeUnit.SECONDS));
                assertTimeoutPreemptively(Duration.ofSeconds(1), () -> assertEquals(BossSubmissionStatus.Status.IN_PROGRESS,
                        service.querySubmission("alice", permit.epoch(), "held").status()));
                assertCode(BossErrorCode.IN_PROGRESS, () -> service.submit("alice", input));
                assertCode(BossErrorCode.ATTEMPT_IN_PROGRESS, () -> service.submit("alice", submission(permit, "other", evidence(100))));
                assertEquals(0, validators.get()); assertEquals(1, service.usage().inflight());
                gate.countDown(); assertEquals(BossReceipt.Outcome.COMMITTED, result.get(3, TimeUnit.SECONDS).outcome());
                assertEquals(1, validators.get()); assertEquals(0, service.usage().inflight());
            } finally { gate.countDown(); executor.shutdownNow(); assertTrue(executor.awaitTermination(3, TimeUnit.SECONDS)); }
        }
    }

    @Test void concurrentDifferentPermitsHaveOneCasCommitAndRetainOtherRejection() throws Exception {
        var clock = new TestClock(); var entered = new CountDownLatch(2); var release = new CountDownLatch(1);
        try (var service = service(BossLimits.defaults(), clock, (subject, boss) -> GRANT, (context, evidence) -> {
            entered.countDown(); await(release); return new BossEffect(100);
        })) {
            var alice = service.issue("alice", "world"); var bob = service.issue("bob", "world"); clock.advance(100);
            var executor = Executors.newFixedThreadPool(2);
            try {
                var first = executor.submit(() -> service.submit("alice", submission(alice, "a", evidence(100))));
                var second = executor.submit(() -> service.submit("bob", submission(bob, "b", evidence(100))));
                assertTrue(entered.await(3, TimeUnit.SECONDS)); release.countDown();
                var results = List.of(first.get(3, TimeUnit.SECONDS), second.get(3, TimeUnit.SECONDS));
                assertEquals(1, results.stream().filter(r -> r.outcome() == BossReceipt.Outcome.COMMITTED).count());
                assertEquals(1, results.stream().filter(r -> r.rejection() == BossErrorCode.VERSION_CONFLICT).count());
                assertEquals(9900, service.snapshot("alice", "world").hp()); assertEquals(1, service.usage().openAttempts());
                assertEquals(2, service.usage().receipts()); assertEquals(0, service.usage().inflight());
            } finally { release.countDown(); executor.shutdownNow(); assertTrue(executor.awaitTermination(3, TimeUnit.SECONDS)); }
        }
    }

    @Test void cancellationAndCloseKeepAdmittedResponsibilityAndIndependentDrainView() throws Exception {
        var clock = new TestClock(); var entered = new CountDownLatch(1); var release = new CountDownLatch(1); var done = new CountDownLatch(1);
        var interrupted = new AtomicInteger();
        try (var service = service(BossLimits.defaults(), clock, (subject, boss) -> GRANT, (context, evidence) -> {
            entered.countDown(); boolean waiting = true;
            while (waiting) {
                try { waiting = !release.await(3, TimeUnit.SECONDS); if (waiting) throw new AssertionError("fixture release deadline"); }
                catch (InterruptedException ignored) { interrupted.incrementAndGet(); }
            }
            return new BossEffect(100);
        })) {
            var permit = service.issue("alice", "world"); clock.advance(100); var executor = Executors.newSingleThreadExecutor();
            try {
                var result = executor.submit(() -> { try { return service.submit("alice", submission(permit, "cancelled-wait", evidence(100))); } finally { done.countDown(); } });
                assertTrue(entered.await(3, TimeUnit.SECONDS)); assertTrue(result.cancel(true));
                service.close(); service.close(); assertEquals(1, service.usage().inflight());
                assertCode(BossErrorCode.CLOSED, () -> service.issue("bob", "world"));
                assertFalse(service.drained().toCompletableFuture().isDone());
                assertTrue(service.drained().toCompletableFuture().cancel(false));
                assertEquals(BossSubmissionStatus.Status.IN_PROGRESS, service.querySubmission("alice", permit.epoch(), "cancelled-wait").status());
                release.countDown(); assertTrue(done.await(3, TimeUnit.SECONDS)); service.drained().toCompletableFuture().get(3, TimeUnit.SECONDS);
                assertEquals(BossSubmissionStatus.Status.COMMITTED, service.querySubmission("alice", permit.epoch(), "cancelled-wait").status());
                assertEquals(0, service.usage().inflight()); assertTrue(interrupted.get() >= 1);
            } finally { release.countDown(); executor.shutdownNow(); assertTrue(executor.awaitTermination(3, TimeUnit.SECONDS)); }
        }
    }

    @Test void issueAuthorizationOccupiesCapacityAndCloseWaitsForRealCallback() throws Exception {
        var clock = new TestClock(); var entered = new CountDownLatch(1); var release = new CountDownLatch(1);
        var limits = new BossLimits(1, 4, 4, 2, 4, 4, 1, 4, 1000, 1, 25);
        try (var service = service(limits, clock, (subject, boss) -> { entered.countDown(); await(release); return GRANT; }, QuotaActionValidator.defaults())) {
            var executor = Executors.newSingleThreadExecutor();
            try {
                var pending = executor.submit(() -> service.issue("alice", "world")); assertTrue(entered.await(3, TimeUnit.SECONDS));
                assertCode(BossErrorCode.CAPACITY, () -> service.issue("bob", "world"));
                service.close(); assertFalse(service.drained().toCompletableFuture().isDone());
                release.countDown(); assertEquals("alice", pending.get(3, TimeUnit.SECONDS).subject());
                service.drained().toCompletableFuture().get(3, TimeUnit.SECONDS); assertEquals(0, service.usage().inflight());
            } finally { release.countDown(); executor.shutdownNow(); assertTrue(executor.awaitTermination(3, TimeUnit.SECONDS)); }
        }
    }

    @Test void clockReversalOverflowAndExactExpiryAreConservative() {
        var clock = new TestClock();
        try (var service = service(BossLimits.defaults(), clock, (subject, boss) -> GRANT, QuotaActionValidator.defaults())) {
            var permit = service.issue("alice", "world"); clock.set(permit.issuedAtMillis() - 1);
            assertRejected(service.submit("alice", submission(permit, "backwards", evidence(100))), BossErrorCode.CLOCK_UNSAFE);
            assertEquals(0, service.usage().inflight()); clock.set(permit.expiresAtMillis());
            assertRejected(service.submit("alice", submission(permit, "at-expiry", evidence(100))), BossErrorCode.ATTEMPT_EXPIRED);
            var fresh = service.issue("alice", "world"); assertNotEquals(permit.attemptId(), fresh.attemptId());
            assertEquals(1, service.usage().openAttempts()); assertEquals(10000, service.snapshot("alice", "world").hp());
        }
        clock.set(Long.MAX_VALUE - 10);
        try (var service = service(BossLimits.defaults(), clock, (subject, boss) -> GRANT, QuotaActionValidator.defaults())) {
            assertCode(BossErrorCode.CLOCK_UNSAFE, () -> service.issue("alice", "world"));
            assertEquals(0, service.usage().inflight()); assertEquals(0, service.usage().subjects());
        }
    }

    @Test void noRecordInNewEpochIsUnknownAndLostResponseCanBeQueried() {
        var clock = new TestClock();
        try (var first = service(BossLimits.defaults(), clock, (subject, boss) -> GRANT, QuotaActionValidator.defaults());
             var restarted = service(BossLimits.defaults(), clock, (subject, boss) -> GRANT, QuotaActionValidator.defaults())) {
            var permit = first.issue("alice", "world"); clock.advance(100); var input = submission(permit, "lost-response", evidence(100));
            first.submit("alice", input); // 故意丢弃响应，依赖原epoch/key查询，不能改键补偿。
            assertEquals(BossSubmissionStatus.Status.COMMITTED, first.querySubmission("alice", permit.epoch(), "lost-response").status());
            assertEquals(BossSubmissionStatus.Status.UNKNOWN_EPOCH, restarted.querySubmission("alice", permit.epoch(), "lost-response").status());
            assertCode(BossErrorCode.UNKNOWN_EPOCH, () -> restarted.submit("alice", input));
            assertEquals(BossSubmissionStatus.Status.NOT_RECORDED, restarted.querySubmission("alice", restarted.epoch(), "lost-response").status());
        }
    }

    @Test void badValidatorsCannotMutateHpOrLeakInflightAndFatalErrorLeavesRejection() {
        var validators = List.<BossResultValidator>of((c, e) -> null, (c, e) -> new BossEffect(-1),
                (c, e) -> new BossEffect(10001), (c, e) -> { throw new IllegalStateException("private details"); });
        for (BossResultValidator validator : validators) {
            var clock = new TestClock();
            try (var service = service(BossLimits.defaults(), clock, (subject, boss) -> GRANT, validator)) {
                var permit = service.issue("alice", "world"); clock.advance(100);
                var rejected = service.submit("alice", submission(permit, "bad", evidence(100)));
                assertEquals(BossReceipt.Outcome.REJECTED, rejected.outcome()); assertEquals(10000, rejected.hp());
                assertEquals(0, rejected.version()); assertEquals(0, service.usage().inflight());
                assertEquals(1, service.usage().openAttempts());
            }
        }
        var clock = new TestClock();
        try (var service = service(BossLimits.defaults(), clock, (subject, boss) -> GRANT, (c, e) -> { throw new AssertionError("bad validator"); })) {
            var permit = service.issue("alice", "world"); clock.advance(100);
            assertThrows(AssertionError.class, () -> service.submit("alice", submission(permit, "fatal", evidence(100))));
            assertEquals(BossSubmissionStatus.Status.REJECTED, service.querySubmission("alice", permit.epoch(), "fatal").status());
            service.close(); assertTrue(service.drained().toCompletableFuture().isDone());
        }
    }

    @Test void receiptAndAttemptCapacityDoNotEvictOrPermitExtraApplication() {
        var clock = new TestClock(); var limits = new BossLimits(1, 2, 1, 1, 1, 1, 1, 4, 1000, 10, 25);
        try (var service = service(limits, clock, (subject, boss) -> GRANT, QuotaActionValidator.defaults())) {
            var permit = service.issue("alice", "world");
            assertCode(BossErrorCode.RATE_LIMITED, () -> service.issue("alice", "world"));
            assertCode(BossErrorCode.CAPACITY, () -> service.issue("bob", "world")); assertEquals(1, service.usage().subjects());
            clock.advance(100); var input = submission(permit, "reject", new BossEvidence(List.of(new BossAction(1, "unknown", 100))));
            var receipt = service.submit("alice", input); assertRejected(receipt, BossErrorCode.INVALID_EVIDENCE);
            assertCode(BossErrorCode.CAPACITY, () -> service.submit("alice", submission(permit, "next", evidence(100))));
            assertEquals(receipt, service.submit("alice", input)); assertEquals(1, service.usage().receipts());
            assertEquals(10000, service.snapshot("alice", "world").hp());
        }
    }

    @Test void validatesBudgetsAndRejectsAuthorizationSourceFailureWithoutResourceLeak() {
        assertThrows(IllegalArgumentException.class, () -> new BossLimits(0, 1, 1, 1, 1, 1, 1, 1, 100, 1, 25));
        assertThrows(IllegalArgumentException.class, () -> new BossLimits(1, 1, 1, 2, 1, 1, 1, 1, 100, 1, 25));
        assertThrows(IllegalArgumentException.class, () -> new BossLimits(1, 1, 1, 1, 1, 1, 1, 1, 100, 1, 100));
        assertThrows(IllegalArgumentException.class, () -> new WorldBossService(BossLimits.defaults(), List.of(BOSS, BOSS), (s, b) -> GRANT, QuotaActionValidator.defaults(), new TestClock()));
        try (var service = service(BossLimits.defaults(), new TestClock(), (subject, boss) -> { throw new IllegalStateException("external authorization failed"); }, QuotaActionValidator.defaults())) {
            assertCode(BossErrorCode.AUTHORIZATION_FAILED, () -> service.issue("alice", "world"));
            assertEquals(0, service.usage().subjects()); assertEquals(0, service.usage().inflight());
            assertCode(BossErrorCode.BOSS_NOT_FOUND, () -> service.issue("alice", "missing"));
            assertCode(BossErrorCode.INVALID_REQUEST, () -> service.issue("bad\nidentity", "world"));
        }
    }

    @Test void lateValidatorCannotCommitAfterExactExpiryAndSameReceiptRemainsQueryable() throws Exception {
        var clock = new TestClock(); var entered = new CountDownLatch(1); var release = new CountDownLatch(1);
        try (var service = service(BossLimits.defaults(), clock, (s, b) -> GRANT, (c, e) -> {
            entered.countDown(); await(release); return new BossEffect(100);
        })) {
            var permit = service.issue("alice", "world"); clock.advance(100);
            var input = submission(permit, "late", evidence(100)); var executor = Executors.newSingleThreadExecutor();
            try {
                var pending = executor.submit(() -> service.submit("alice", input)); assertTrue(entered.await(3, TimeUnit.SECONDS));
                clock.set(permit.expiresAtMillis()); service.close();
                assertFalse(service.drained().toCompletableFuture().isDone()); release.countDown();
                var result = pending.get(3, TimeUnit.SECONDS); assertRejected(result, BossErrorCode.ATTEMPT_EXPIRED);
                assertEquals(10000, result.hp()); assertEquals(0, result.version()); assertEquals(0, service.usage().inflight());
                assertEquals(result, service.submit("alice", input));
                assertEquals(result, service.querySubmission("alice", permit.epoch(), "late").receipt());
                service.drained().toCompletableFuture().get(3, TimeUnit.SECONDS);
            } finally { release.countDown(); executor.shutdownNow(); assertTrue(executor.awaitTermination(3, TimeUnit.SECONDS)); }
        }
    }

    @Test void submitAuthorizationFailureProducesTerminalReceiptAndDoesNotCallValidator() {
        var clock = new TestClock(); var fail = new AtomicReference<>(false); var calls = new AtomicInteger();
        try (var service = service(BossLimits.defaults(), clock, (s, b) -> {
            if (fail.get()) throw new IllegalStateException("private policy failure"); return GRANT;
        }, (c, e) -> { calls.incrementAndGet(); return new BossEffect(100); })) {
            var permit = service.issue("alice", "world"); clock.advance(100); fail.set(true);
            var input = submission(permit, "policy-failed", evidence(100));
            var result = service.submit("alice", input); assertRejected(result, BossErrorCode.AUTHORIZATION_FAILED);
            assertEquals(0, calls.get()); assertEquals(0, service.usage().inflight()); assertEquals(0, result.version());
            assertEquals(result, service.querySubmission("alice", permit.epoch(), input.operationId()).receipt());
            assertEquals(result, service.submit("alice", input));
        }
    }

    @Test void boundedEvidenceCopyDoesNotTrustCollectionIteratorOrToArrayAndServiceCanLowerLimit() {
        var one = new BossAction(1, "strike", 100);
        var bounded = new BossEvidence(new AbstractList<>() {
            @Override public BossAction get(final int index) { assertEquals(0, index); return one; }
            @Override public int size() { return 1; }
            @Override public Object[] toArray() { throw new AssertionError("external allocation is not bounded"); }
            @Override public java.util.Iterator<BossAction> iterator() { throw new AssertionError("external iteration is not bounded"); }
        });
        assertEquals(List.of(one), bounded.actions());
        var limits = new BossLimits(1, 1, 1, 1, 4, 4, 1, 1, 1000, 10, 25); var clock = new TestClock();
        try (var service = service(limits, clock, (s, b) -> GRANT, QuotaActionValidator.defaults())) {
            var permit = service.issue("alice", "world"); clock.advance(200);
            var two = new BossEvidence(List.of(one, new BossAction(2, "strike", 200)));
            assertCode(BossErrorCode.INVALID_EVIDENCE, () -> service.submit("alice", submission(permit, "oversize", two)));
            assertEquals(0, service.usage().receipts()); assertEquals(0, service.usage().inflight());
            assertEquals(1, service.usage().openAttempts());
        }
    }

    @Test void validatorMayBeReplacedButCannotExceedRemainingHp() {
        var clock = new TestClock();
        try (var service = new WorldBossService(BossLimits.defaults(), List.of(new BossDefinition("world", "custom-rule", 50)),
                (s, b) -> GRANT, (c, e) -> new BossEffect(51), clock)) {
            var permit = service.issue("alice", "world"); clock.advance(100);
            var result = service.submit("alice", submission(permit, "bad-remaining-hp", evidence(100)));
            assertRejected(result, BossErrorCode.INVALID_EFFECT); assertEquals(50, result.hp()); assertEquals(0, result.version());
        }
        try (var service = new WorldBossService(BossLimits.defaults(), List.of(new BossDefinition("world", "custom-rule", 50)),
                (s, b) -> GRANT, (c, e) -> new BossEffect(7), clock)) {
            var permit = service.issue("alice", "world"); clock.advance(100);
            var result = service.submit("alice", submission(permit, "custom", evidence(100)));
            assertEquals(BossReceipt.Outcome.COMMITTED, result.outcome()); assertEquals(43, result.hp()); assertEquals(7, result.damage());
        }
    }

    private static WorldBossService service(final BossLimits limits, final Clock clock, final BossAccessPolicy access, final BossResultValidator validator) {
        return new WorldBossService(limits, List.of(BOSS), access, validator, clock);
    }
    private static BossEvidence evidence(final long elapsed) { return new BossEvidence(List.of(new BossAction(1, "strike", elapsed))); }
    private static BossSubmission submission(final BossPermit permit, final String id, final BossEvidence evidence) {
        return new BossSubmission(permit.epoch(), permit.attemptId(), id, permit.bossVersion(), evidence);
    }
    private static void assertRejected(final BossReceipt receipt, final BossErrorCode expected) {
        assertEquals(BossReceipt.Outcome.REJECTED, receipt.outcome()); assertEquals(expected, receipt.rejection()); assertEquals(0, receipt.damage());
    }
    private static void assertCode(final BossErrorCode expected, final Runnable operation) {
        assertEquals(expected, assertThrows(ZeroException.class, operation::run).errorCode());
    }
    private static void await(final CountDownLatch latch) {
        try { if (!latch.await(3, TimeUnit.SECONDS)) throw new AssertionError("fixture gate deadline"); }
        catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new IllegalStateException("fixture interrupted", failure); }
    }
    /** 只供测试显式控制可信服务器时钟，不等待真实墙钟。 @author zn */
    private static final class TestClock extends Clock {
        private final AtomicLong now = new AtomicLong(1000);
        void advance(final long millis) { now.addAndGet(millis); }
        void set(final long millis) { now.set(millis); }
        @Override public ZoneId getZone() { return ZoneOffset.UTC; }
        @Override public Clock withZone(final ZoneId zone) { return this; }
        @Override public Instant instant() { return Instant.ofEpochMilli(millis()); }
        @Override public long millis() { return now.get(); }
    }
}
