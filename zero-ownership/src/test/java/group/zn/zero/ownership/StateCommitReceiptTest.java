package group.zn.zero.ownership;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.time.Clock;
import java.time.Duration;
import org.junit.jupiter.api.Test;

/** 历史收据只能证明已提交，缺失/归档不能证明未执行。 @author zn */
class StateCommitReceiptTest {
    /** 无owner也可查询历史；后续更新不会把当前状态冒充旧请求结果。 */
    @Test void queryDoesNotSubmitOrAcquireAndPreservesHistoricalResult() {
        var owners = new InMemoryOwnershipStore();
        var states = new InMemoryFencedStateStore<String>(owners);
        var resource = new OwnershipResource("data", "one", 1);
        var key = new StateCommitKey(resource, "001");
        assertTrue(states.findReceipt(key).isEmpty());
        assertTrue(states.read(resource).isEmpty());
        var lease = owners.acquire(resource, new ProcessIncarnation("node", "boot"), Duration.ofMinutes(1));
        states.commit(new StateCommitRequest<>(resource, lease, StateVersion.initial(), "001", "first"));
        states.commit(new StateCommitRequest<>(resource, lease, new StateVersion(1), "002", "second"));
        owners.release(lease);
        var receipt = states.findReceipt(key).orElseThrow();
        assertEquals(key, receipt.key());
        assertEquals(0, receipt.expectedVersion().value());
        assertEquals(1, receipt.result().version().value());
        assertEquals("first", receipt.result().value());
        assertEquals("second", states.read(resource).orElseThrow().value());
        assertTrue(states.findReceipt(new StateCommitKey(new OwnershipResource("data", "one", 2), "001")).isEmpty());
        assertTrue(states.findReceipt(new StateCommitKey(new OwnershipResource("data", "other", 1), "001")).isEmpty());
        assertTrue(owners.current(resource, java.time.Instant.now()).isEmpty());
    }

    /** 显式归档后只能说本地未观察到；查询不释放容量或挪动归档水位。 */
    @Test void archivedOrMissingReceiptDoesNotPermitReexecution() {
        var owners = new InMemoryOwnershipStore();
        var states = new InMemoryFencedStateStore<String>(owners, Clock.systemUTC(), 1);
        var resource = new OwnershipResource("data", "one", 1);
        var lease = owners.acquire(resource, new ProcessIncarnation("node", "boot"), Duration.ofMinutes(1));
        var request = new StateCommitRequest<>(resource, lease, StateVersion.initial(), "001", "value");
        states.commit(request);
        assertFalse(states.findReceipt(new StateCommitKey(resource, "001")).isEmpty());
        assertThrows(OwnershipException.class, () -> states.commit(new StateCommitRequest<>(resource, lease,
                new StateVersion(1), "002", "next")));
        assertEquals(1, states.acknowledgeRequestsThrough(lease, "001"));
        assertTrue(states.findReceipt(new StateCommitKey(resource, "001")).isEmpty());
        assertThrows(OwnershipException.class, () -> states.commit(request));
        assertEquals(1, states.read(resource).orElseThrow().version().value());
    }

    /** 非法键资源前拒绝；过载和关闭是失败而不是未观察到。 */
    @Test void querySharesCapacityAndValidatesKey() throws Exception {
        var owners = new InMemoryOwnershipStore();
        var states = new InMemoryFencedStateStore<String>(owners);
        var resource = new OwnershipResource("data", "one", 1);
        var key = new StateCommitKey(resource, "id");
        assertThrows(IllegalArgumentException.class, () -> new StateCommitKey(resource, " "));
        assertThrows(IllegalArgumentException.class, () -> new StateCommitKey(resource, "x".repeat(513)));
        assertThrows(NullPointerException.class, () -> new StateCommitKey(null, "id"));
        try (var capacity = new CapacityBudget(1, 0)) {
            var bounded = new CapacityBoundStateStore<>(states, capacity, Duration.ZERO);
            try (var held = capacity.acquire(Duration.ZERO)) {
                assertThrows(CapacityRejectedException.class, () -> bounded.findReceipt(key));
                assertEquals(1, capacity.activeCount());
            }
            assertTrue(bounded.findReceipt(key).isEmpty());
            assertEquals(0, capacity.activeCount());
            assertTrue(capacity.awaitDrained(Duration.ZERO));
            assertThrows(CapacityRejectedException.class, () -> bounded.findReceipt(key));
        }
    }
}
