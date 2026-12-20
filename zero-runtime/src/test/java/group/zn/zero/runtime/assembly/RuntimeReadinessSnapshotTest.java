package group.zn.zero.runtime.assembly;

import static org.junit.jupiter.api.Assertions.assertEquals;

import group.zn.zero.runtime.api.ComponentId;
import group.zn.zero.runtime.api.ComponentKey;
import group.zn.zero.runtime.health.HealthPhase;
import group.zn.zero.runtime.health.HealthResult;
import group.zn.zero.runtime.health.HealthStatus;
import group.zn.zero.runtime.spi.ComponentContribution;
import group.zn.zero.runtime.spi.ComponentDescriptor;
import group.zn.zero.runtime.spi.RuntimeProviders;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;

/** 读取健康只获取内存快照，不执行探测；未运行的 runtime 不报告就绪。 */
class RuntimeReadinessSnapshotTest {
    /** 启动探针结果可在停止后查阅，动态读取器只在采样到运行状态时调用。 */
    @Test
    void runtimeSeparatesStartupRecordsFromLiveSources() {
        var key = ComponentKey.single("test.health", String.class);
        var reads = new AtomicInteger();
        var provider = RuntimeProviders.create(ComponentDescriptor.builder(ComponentId.of("app.health"))
                .provide(key).health(HealthPhase.STARTUP).health(HealthPhase.READINESS).build(),
                context -> ComponentContribution.builder().bind(key, "test")
                        .healthProbe(HealthPhase.STARTUP,
                                request -> CompletableFuture.completedFuture(HealthResult.healthy("started")))
                        .healthSnapshot(HealthPhase.READINESS, () -> {
                            reads.incrementAndGet();
                            return HealthResult.healthy("ready");
                        }).build());
        try (var runtime = RuntimeComposition.builder(RuntimeProfile.local())
                .install(RuntimeModule.of("app.health", List.of(provider), key)).build()) {
            assertEquals(List.of("not-checked", "runtime-not-running"), runtime.healthSnapshot().components()
                    .stream().map(item -> item.result().code()).toList());
            assertEquals(0, reads.get());
            runtime.start();
            assertEquals(List.of("started", "ready"), runtime.healthSnapshot().components()
                    .stream().map(item -> item.result().code()).toList());
            assertEquals(1, reads.get());
            runtime.stop();
            assertEquals(List.of("started", "runtime-not-running"), runtime.healthSnapshot().components()
                    .stream().map(item -> item.result().code()).toList());
            assertEquals(1, reads.get());
        }
    }

    /** 动态状态、停止状态和源异常均可由中立门面安全读取。 */
    @Test
    void readinessFollowsCachedStateAndNeverReportsClosedRuntimeReady() {
        var key = ComponentKey.single("test.health", String.class);
        var result = new AtomicReference<>(HealthResult.healthy("ready"));
        var provider = RuntimeProviders.create(ComponentDescriptor.builder(ComponentId.of("app.health"))
                .provide(key).health(HealthPhase.READINESS).build(), context -> ComponentContribution.builder()
                .bind(key, "test").healthSnapshot(HealthPhase.READINESS, result::get).build());
        try (var runtime = RuntimeComposition.builder(RuntimeProfile.local())
                .install(RuntimeModule.of("app.health", List.of(provider), key)).build()) {
            assertEquals(HealthStatus.UNKNOWN, runtime.healthSnapshot().components().getFirst().result().status());
            runtime.start();
            assertEquals(HealthStatus.HEALTHY, runtime.healthSnapshot().components().getFirst().result().status());
            result.set(new HealthResult(HealthStatus.UNHEALTHY, "remote-io-failed"));
            assertEquals(HealthStatus.UNHEALTHY, runtime.healthSnapshot().components().getFirst().result().status());
            result.set(null);
            assertEquals("health-snapshot-failed", runtime.healthSnapshot().components().getFirst().result().code());
            runtime.stop();
            result.set(HealthResult.healthy("ready"));
            assertEquals(HealthStatus.UNKNOWN, runtime.healthSnapshot().components().getFirst().result().status());
        }
    }
}
