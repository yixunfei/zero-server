package group.zn.zero.monitor;

import java.time.Instant;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Supplier;

/** 有界只读附加指标；失败不丢失 JVM 帧，也不伪装为业务就绪。 @author zn */
final class AdditionalMetrics {
    /** 固定诊断定义，不允许业务覆盖。 */
    private static final List<MetricDefinition> STATUS = List.of(
            new MetricDefinition("zero_monitor_additional_metrics_up", "Additional snapshot is valid", "state", List.of()),
            new MetricDefinition("zero_monitor_additional_metrics_failures_total", "Failed additional scrapes", "count",
                    List.of(), MetricType.COUNTER));
    /** 构造时冻结的附加定义；不保留调用方可变列表。 */
    private final List<MetricDefinition> definitions;
    /** 只读、线程安全、不得 IO/阻塞的快照提供方。 */
    private final Supplier<List<MetricSample>> sampler;
    /** 附加采样失败累计次数，进程内并发安全。 */
    private final AtomicLong failures = new AtomicLong();
    /** JVM 与附加状态的固定定义。 */
    private final List<MetricDefinition> baseline;
    /** 合并后的不可变定义。 */
    private final List<MetricDefinition> combined;

    /** 冻结定义并拒绝重名/超预算；不调用采样方、不启动线程。 */
    AdditionalMetrics(final List<MetricDefinition> definitions, final Supplier<List<MetricSample>> sampler) {
        this.sampler = Objects.requireNonNull(sampler, "additional sampler");
        Objects.requireNonNull(definitions, "additional definitions");
        List<MetricDefinition> base = new ArrayList<>(JvmMetrics.DEFINITIONS);
        base.addAll(STATUS);
        if (definitions.size() + base.size() > 64) {
            throw MetricContract.failure(MonitorErrorCode.METRIC_DEFINITION_INVALID,
                    "additional definitions exceed shared monitor budget", null);
        }
        var names = new HashSet<String>();
        for (var definition : base) { names.add(definition.name()); }
        for (var definition : definitions) {
            if (definition == null || !names.add(definition.name())) {
                throw MetricContract.failure(MonitorErrorCode.METRIC_DEFINITION_CONFLICT,
                        "additional definition is null or conflicts with reserved name", null);
            }
        }
        this.definitions = List.copyOf(definitions);
        baseline = List.copyOf(base);
        base.addAll(this.definitions);
        combined = List.copyOf(base);
    }

    /** 导出一个完整当前帧；附加失败只增加诊断，不吞掉 JVM 自身导出错误。 */
    String export(final PrometheusExporter exporter, final List<MetricSample> jvm, final Instant time) {
        String original = exporter.exportCurrent(JvmMetrics.DEFINITIONS, jvm);
        if (definitions.isEmpty()) { return original; }
        try {
            var current = Objects.requireNonNull(sampler.get(), "additional snapshot");
            if (current.size() + jvm.size() + STATUS.size() > 64) {
                throw MetricContract.failure(MonitorErrorCode.EXPORT_FAILED,
                        "additional samples exceed shared monitor budget", null);
            }
            var extra = List.copyOf(current);
            // 单独核对来源，禁止附加样本冒充 JVM 或内部诊断序列。
            exporter.exportCurrent(definitions, extra);
            List<MetricSample> all = new ArrayList<>(jvm);
            all.addAll(extra);
            all.addAll(status(1, time));
            return exporter.exportCurrent(combined, all);
        } catch (RuntimeException failure) {
            failures.incrementAndGet();
            List<MetricSample> retained = new ArrayList<>(jvm);
            retained.addAll(status(0, time));
            return exporter.exportCurrent(baseline, retained);
        }
    }

    private List<MetricSample> status(final int up, final Instant time) {
        return List.of(new MetricSample(STATUS.getFirst().name(), up, Map.of(), time),
                new MetricSample(STATUS.get(1).name(), failures.get(), Map.of(), time));
    }
}
