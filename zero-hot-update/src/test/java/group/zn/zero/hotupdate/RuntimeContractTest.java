package group.zn.zero.hotupdate;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.hotupdate.cglib.CglibPatchRequest;
import group.zn.zero.hotupdate.cglib.CglibPatchResult;
import group.zn.zero.hotupdate.cglib.ManagedCglibPatchService;
import group.zn.zero.hotupdate.cluster.ClusterConfigNode;
import group.zn.zero.hotupdate.cluster.ClusterConfigPublication;
import group.zn.zero.hotupdate.cluster.ClusterConfigStatus;
import group.zn.zero.hotupdate.cluster.DefaultClusterConfigCoordinator;
import group.zn.zero.hotupdate.config.RemoteConfigFailurePolicy;
import group.zn.zero.hotupdate.config.RemoteConfigKey;
import group.zn.zero.hotupdate.config.RemoteConfigManager;
import group.zn.zero.hotupdate.config.RemoteConfigProvider;
import group.zn.zero.hotupdate.config.RemoteConfigRequest;
import group.zn.zero.hotupdate.config.RemoteConfigSnapshot;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;

/**
 * 远程配置、集群补偿与代码修复边界测试。
 *
 * @author zn
 */
class RuntimeContractTest {

    /** 补偿失败仍尝试其余节点，但不能在 catch 中重复执行整个补偿序列。 */
    @Test
    void rollbackFailureIsNotRetriedImplicitly() {
        var calls = new java.util.ArrayList<String>();
        var node = new ClusterConfigNode() {
            @Override public String nodeId() { return "node"; }
            @Override public boolean prepare(final String id, final RemoteConfigSnapshot snapshot) { return false; }
            @Override public boolean apply(final String id) { throw new AssertionError("prepare rejected"); }
            @Override public void rollback(final String id) {
                calls.add(id); throw new IllegalStateException("rollback failed");
            }
        };
        var coordinator = new DefaultClusterConfigCoordinator(List.of(node));
        var publication = new ClusterConfigPublication("rollback-failure", snapshot("v1"), "test",
                Duration.ofSeconds(1), Instant.now());
        org.junit.jupiter.api.Assertions.assertThrows(IllegalStateException.class, () -> coordinator.publish(publication));
        assertEquals(List.of("rollback-failure"), calls);
        assertEquals(ClusterConfigStatus.DUPLICATE, coordinator.publish(publication).status());
    }

    /** prepare 异常和补偿异常不得阻止其他已尝试节点释放暂存状态。 */
    @Test
    void prepareExceptionCompensatesEveryAttemptedNode() {
        var compensated = new java.util.ArrayList<String>();
        var nodes = java.util.stream.IntStream.range(0, 3).mapToObj(index -> new ClusterConfigNode() {
            @Override public String nodeId() { return "node-" + index; }
            @Override public boolean prepare(final String id, final RemoteConfigSnapshot snapshot) {
                if (index == 2) throw new IllegalStateException("prepare failed");
                return true;
            }
            @Override public boolean apply(final String id) { throw new AssertionError("prepare failed"); }
            @Override public void rollback(final String id) {
                compensated.add(nodeId());
                if (index == 1) throw new IllegalArgumentException("rollback failed");
            }
        }).map(node -> (ClusterConfigNode) node).toList();
        var coordinator = new DefaultClusterConfigCoordinator(nodes);
        var publication = new ClusterConfigPublication("prepare-failure", snapshot("v1"), "test",
                Duration.ofSeconds(1), Instant.now());
        var failure = org.junit.jupiter.api.Assertions.assertThrows(IllegalStateException.class,
                () -> coordinator.publish(publication));
        assertEquals(List.of("node-2", "node-1", "node-0"), compensated);
        assertEquals(1, failure.getSuppressed().length);
        assertEquals(ClusterConfigStatus.DUPLICATE, coordinator.publish(publication).status());
    }

    /** 验证 KEEP_LAST 和集群 apply 失败后的补偿边界。 */
    @Test
    void remoteConfigKeepsLastAndClusterRollsBack() {
        RemoteConfigSnapshot snapshot = snapshot("v1");
        RemoteConfigProvider provider = new RemoteConfigProvider() {
            @Override
            public java.util.concurrent.CompletionStage<RemoteConfigSnapshot> fetch(final RemoteConfigRequest request) {
                return CompletableFuture.completedFuture(snapshot);
            }

            @Override
            public AutoCloseable subscribe(final RemoteConfigKey key,
                    final group.zn.zero.hotupdate.config.RemoteConfigListener listener) {
                return () -> { };
            }

            @Override
            public void close() { }
        };
        RemoteConfigManager manager = new RemoteConfigManager(provider, RemoteConfigFailurePolicy.KEEP_LAST);
        assertEquals(snapshot, manager.refresh(new RemoteConfigRequest(snapshot.key(), Duration.ofSeconds(1)))
                .toCompletableFuture().join());

        AtomicBoolean firstApplied = new AtomicBoolean();
        AtomicBoolean firstRolledBack = new AtomicBoolean();
        AtomicBoolean secondRolledBack = new AtomicBoolean();
        ClusterConfigNode first = node("first", true, firstApplied, firstRolledBack);
        ClusterConfigNode second = node("second", false, new AtomicBoolean(), secondRolledBack);
        var result = new DefaultClusterConfigCoordinator(List.of(first, second)).publish(
                new ClusterConfigPublication("op-1", snapshot, "operator", Duration.ofSeconds(1), Instant.now()));
        assertEquals(ClusterConfigStatus.APPLY_FAILED, result.status());
        assertTrue(firstApplied.get());
        assertTrue(firstRolledBack.get());
        assertTrue(secondRolledBack.get());
    }

    /** 验证字段结构变更被 CGLIB 修复服务拒绝且不调用引擎。 */
    @Test
    void cglibRejectsStructuralChanges() {
        var request = new CglibPatchRequest(
                new HotUpdateRequest("code", HotUpdateLevel.SEAMLESS, "v1", "op", "trace", Instant.now()),
                "com.example.Service", "run", new byte[] {1}, new byte[] {2}, true);
        var service = new ManagedCglibPatchService(
                new AssertionErrorEngine(), candidate -> true, audit -> { });
        assertEquals(CglibPatchResult.Status.STRUCTURAL_CHANGE_REJECTED, service.apply(request).status());
    }

    /** 验证引擎异常会尝试使用备份恢复并写入失败审计。 */
    @Test
    void cglibFailureRestoresFromBackupAndAudits() {
        AtomicReference<byte[]> restoredOriginal = new AtomicReference<>();
        AtomicReference<CglibPatchResult.Status> audited = new AtomicReference<>();
        CglibPatchRequest request = new CglibPatchRequest(
                new HotUpdateRequest("code", HotUpdateLevel.SEAMLESS, "v2", "op", "trace", Instant.now()),
                "com.example.Service", "run", new byte[] {1}, new byte[] {2}, false);
        ManagedCglibPatchService service = new ManagedCglibPatchService(
                new group.zn.zero.hotupdate.cglib.CglibPatchEngine() {
                    @Override
                    public CglibPatchResult apply(final CglibPatchRequest candidate) {
                        throw new IllegalStateException("engine failure");
                    }

                    @Override
                    public void restore(final CglibPatchRequest candidate) {
                        restoredOriginal.set(candidate.originalClass());
                    }
                },
                candidate -> true,
                audit -> audited.set(audit.status()));

        assertEquals(CglibPatchResult.Status.FAILED, service.apply(request).status());
        assertArrayEquals(new byte[] {1}, restoredOriginal.get());
        assertEquals(CglibPatchResult.Status.FAILED, audited.get());
    }

    private static RemoteConfigSnapshot snapshot(final String version) {
        return new RemoteConfigSnapshot(
                new RemoteConfigKey("default", "game", "config"), version, "checksum-" + version,
                Map.of("feature.enabled", "true"), Instant.now());
    }

    private static ClusterConfigNode node(
            final String id,
            final boolean apply,
            final AtomicBoolean applied,
            final AtomicBoolean rolledBack) {
        return new ClusterConfigNode() {
            @Override public String nodeId() { return id; }
            @Override public boolean prepare(final String operationId, final RemoteConfigSnapshot snapshot) { return true; }
            @Override public boolean apply(final String operationId) {
                applied.set(apply);
                return apply;
            }
            @Override public void rollback(final String operationId) { rolledBack.set(true); }
        };
    }

    private static final class AssertionErrorEngine implements group.zn.zero.hotupdate.cglib.CglibPatchEngine {
        @Override public CglibPatchResult apply(final CglibPatchRequest request) {
            throw new AssertionError("engine must not be called");
        }
        @Override public void restore(final CglibPatchRequest request) {
            throw new AssertionError("engine must not be called");
        }
    }
}
