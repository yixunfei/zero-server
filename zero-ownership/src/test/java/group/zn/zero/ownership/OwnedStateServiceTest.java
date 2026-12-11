package group.zn.zero.ownership;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.time.Duration;
import java.util.Optional;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;
import org.junit.jupiter.api.Test;

/** 验证原子状态/原响应、并发胜者和未知结果；测试执行器仅用于制造真实争用。 @author zn */
class OwnedStateServiceTest {
    private static final OwnedStateService.Limits LIMITS = new OwnedStateService.Limits(64, 64, 64);
    private static final OwnershipResource RESOURCE = new OwnershipResource("service-state", "data.one", 1);
    private static final ProcessIncarnation PROCESS = new ProcessIncarnation("service.one", "boot.one");

    /** 查询历史响应不执行业务、不要求活租约；身份/意图冲突不泄露原响应。 */
    @Test void originalResponseSurvivesLaterStateAndLeaseRelease() {
        var fixture = new Fixture(); var intent = intent("one", 0); var calls = new AtomicInteger();
        var result = fixture.service.execute(fixture.lease, intent, (request, current) -> {
            calls.incrementAndGet(); assertTrue(current.isEmpty()); return new OwnedStateService.Change("first", "original");
        }, () -> 1);
        assertTrue(result.committed()); assertEquals("original", result.payload());
        var replay = fixture.service.execute(fixture.lease, intent, (request, current) -> {
            throw new AssertionError("replay must not run business");
        }, () -> 1);
        assertTrue(replay.replayed()); assertEquals(1, calls.get());
        fixture.service.execute(fixture.lease, intent("two", 1), (request, current) -> {
            assertEquals("first", current.orElseThrow()); return new OwnedStateService.Change("second", "new reply");
        }, () -> 1);
        fixture.owners.release(fixture.lease);
        assertEquals("original", fixture.service.lookup(intent).orElseThrow().payload());
        assertEquals(1, fixture.service.lookup(intent).orElseThrow().newVersion().value());
        assertTrue(fixture.service.lookup(intent("missing", 0)).isEmpty());
        for (var changed : new OwnedStateService.Intent[]{
                new OwnedStateService.Intent("other", "write", "one", StateVersion.initial(), "input"),
                new OwnedStateService.Intent("subject", "other", "one", StateVersion.initial(), "input"),
                new OwnedStateService.Intent("subject", "write", "one", StateVersion.initial(), "changed"),
                intent("one", 1)}) {
            assertEquals(OwnershipErrorCode.REQUEST_CONFLICT,
                    assertThrows(OwnershipException.class, () -> fixture.service.lookup(changed)).errorCode());
        }
    }

    /** 两个并发计算只有一个提交，败者只查询胜者原响应，不再次计算或提交。 */
    @Test void concurrentSameIntentReturnsOnePersistedResponse() throws Exception {
        var fixture = new Fixture(); var entered = new CountDownLatch(2); var release = new CountDownLatch(1);
        var calls = new AtomicInteger(); var executor = Executors.newFixedThreadPool(2);
        OwnedStateService.Mutation mutation = (request, current) -> {
            int attempt = calls.incrementAndGet(); entered.countDown(); await(release);
            return new OwnedStateService.Change("state", "candidate-" + attempt);
        };
        try {
            var first = executor.submit(() -> fixture.service.execute(fixture.lease, intent("one", 0), mutation, () -> 1));
            var second = executor.submit(() -> fixture.service.execute(fixture.lease, intent("one", 0), mutation, () -> 1));
            assertTrue(entered.await(3, TimeUnit.SECONDS)); release.countDown();
            var left = first.get(3, TimeUnit.SECONDS); var right = second.get(3, TimeUnit.SECONDS);
            assertEquals(left.payload(), right.payload()); assertTrue(left.committed() != right.committed());
            assertEquals(2, calls.get()); assertEquals(1, fixture.states.read(RESOURCE).orElseThrow().version().value());
        } finally {
            release.countDown(); executor.shutdownNow(); assertTrue(executor.awaitTermination(3, TimeUnit.SECONDS));
        }
    }

    /** 回包前期限耗尽仍可能已提交；lookup不隐式重发。 */
    @Test void deadlineAfterCommitRetainsQueryableResult() {
        var fixture = new Fixture(); var remaining = new AtomicLong(1); var commits = new AtomicInteger();
        var store = new StoreView(fixture.states) {
            @Override public CommitResult<OwnedStateService.CommittedState> commit(
                    final StateCommitRequest<OwnedStateService.CommittedState> request) {
                commits.incrementAndGet(); var result = super.commit(request); remaining.set(0); return result;
            }
        };
        var service = fixture.service(store);
        assertEquals(OwnershipErrorCode.DEADLINE_EXCEEDED, assertThrows(OwnershipException.class,
                () -> service.execute(fixture.lease, intent("one", 0), (request, current) ->
                        new OwnedStateService.Change("saved", "receipt"), remaining::get)).errorCode());
        assertEquals("receipt", service.lookup(intent("one", 0)).orElseThrow().payload()); assertEquals(1, commits.get());
    }

    /** 计算后过期、失租、业务拒绝或超限均不提交；不自动接管或截断数据。 */
    @Test void failuresBeforeCommitDoNotWrite() {
        var fixture = new Fixture(); var remaining = new AtomicLong(1);
        assertEquals(OwnershipErrorCode.DEADLINE_EXCEEDED, assertThrows(OwnershipException.class, () ->
                fixture.service.execute(fixture.lease, intent("one", 0), (request, current) -> {
                    remaining.set(0); return new OwnedStateService.Change("state", "reply");
                }, remaining::get)).errorCode());
        assertThrows(IllegalArgumentException.class, () -> fixture.service.execute(fixture.lease, intent("one", 0),
                (request, current) -> new OwnedStateService.Change("界".repeat(22), "reply"), () -> 1));
        assertThrows(UnsupportedOperationException.class, () -> fixture.service.execute(fixture.lease, intent("one", 0),
                (request, current) -> { throw new UnsupportedOperationException("business rejection"); }, () -> 1));
        assertTrue(fixture.service.lookup(intent("one", 0)).isEmpty());
        assertEquals(OwnershipErrorCode.STALE_FENCE, assertThrows(OwnershipException.class, () ->
                fixture.service.execute(fixture.lease, intent("one", 0), (request, current) -> {
                    fixture.owners.release(fixture.lease);
                    fixture.owners.acquire(RESOURCE, new ProcessIncarnation("other", "boot"), Duration.ofMinutes(1));
                    return new OwnedStateService.Change("state", "reply");
                }, () -> 1)).errorCode());
        assertTrue(fixture.states.read(RESOURCE).isEmpty());
    }

    /** 收据初查和当前状态读取间提交完成时，核对原结果，不重复业务或误报CAS失败。 */
    @Test void receiptRaceDuringReadDoesNotRerunMutation() {
        var fixture = new Fixture(); var calls = new AtomicInteger();
        var store = new StoreView(fixture.states) {
            @Override public Optional<StateSnapshot<OwnedStateService.CommittedState>> read(final OwnershipResource resource) {
                fixture.service.execute(fixture.lease, intent("one", 0), (request, current) -> {
                    calls.incrementAndGet(); return new OwnedStateService.Change("state", "winner");
                }, () -> 1);
                return super.read(resource);
            }
        };
        var result = fixture.service(store).execute(fixture.lease, intent("one", 0), (request, current) -> {
            throw new AssertionError("receipt winner already computed");
        }, () -> 1);
        assertTrue(result.replayed()); assertEquals("winner", result.payload()); assertEquals(1, calls.get());
    }

    /** 输入严格UTF-8和预算先于provider，存储故障不能变成未观察到。 */
    @Test void invalidInputAndProviderFailuresRemainExplicit() {
        var fixture = new Fixture(); var store = new StoreView(fixture.states) {
            @Override public Optional<StateCommitReceipt<OwnedStateService.CommittedState>> findReceipt(final StateCommitKey key) {
                throw new OwnershipException(OwnershipErrorCode.STORAGE_UNAVAILABLE, "provider failure");
            }
        };
        var service = fixture.service(store);
        assertThrows(IllegalArgumentException.class, () -> service.lookup(new OwnedStateService.Intent(
                "subject", "write", "one", StateVersion.initial(), "x".repeat(65))));
        assertThrows(IllegalArgumentException.class, () -> service.lookup(new OwnedStateService.Intent(
                "subject", "write", "one", StateVersion.initial(), "\uD800")));
        assertThrows(IllegalArgumentException.class, () -> new OwnedStateService.Intent(
                "subject", "write", "\uD800", StateVersion.initial(), ""));
        assertThrows(IllegalArgumentException.class, () -> new OwnedStateService.Limits(0, 64, 64));
        assertEquals(OwnershipErrorCode.STORAGE_UNAVAILABLE,
                assertThrows(OwnershipException.class, () -> service.lookup(intent("one", 0))).errorCode());
        assertFalse(fixture.states.read(RESOURCE).isPresent());
    }

    private static OwnedStateService.Intent intent(final String id, final long version) {
        return new OwnedStateService.Intent("subject", "write", id, new StateVersion(version), "input");
    }
    private static void await(final CountDownLatch latch) {
        try { assertTrue(latch.await(3, TimeUnit.SECONDS)); }
        catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new AssertionError(failure); }
    }
    /** 每项测试独立资源；无真实外部依赖。 */
    private static final class Fixture {
        private final InMemoryOwnershipStore owners = new InMemoryOwnershipStore();
        private final InMemoryFencedStateStore<OwnedStateService.CommittedState> states = new InMemoryFencedStateStore<>(owners);
        private final OwnershipLease lease = owners.acquire(RESOURCE, PROCESS, Duration.ofMinutes(1));
        private final OwnedStateService service = service(states);
        private OwnedStateService service(final FencedStateStore<OwnedStateService.CommittedState> store) {
            return new OwnedStateService(RESOURCE, PROCESS, owners, store, LIMITS);
        }
    }
    /** 只在精确边界插入故障，其他方法复用真实内存CAS/收据语义。 */
    private static class StoreView implements FencedStateStore<OwnedStateService.CommittedState> {
        private final FencedStateStore<OwnedStateService.CommittedState> delegate;
        StoreView(final FencedStateStore<OwnedStateService.CommittedState> delegate) { this.delegate = delegate; }
        @Override public Optional<StateSnapshot<OwnedStateService.CommittedState>> read(final OwnershipResource resource) {
            return delegate.read(resource);
        }
        @Override public Optional<StateCommitReceipt<OwnedStateService.CommittedState>> findReceipt(final StateCommitKey key) {
            return delegate.findReceipt(key);
        }
        @Override public CommitResult<OwnedStateService.CommittedState> commit(final StateCommitRequest<OwnedStateService.CommittedState> request) {
            return delegate.commit(request);
        }
    }
}
