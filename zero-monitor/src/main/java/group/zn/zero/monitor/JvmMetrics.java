package group.zn.zero.monitor;

import java.util.List;
import java.util.Map;

/** 固定 JVM profile 的指标定义与标签值域；不复用全系统 registry。 @author zn */
final class JvmMetrics {
    /** 固定有序定义；不可变且可跨线程共享。 */
    static final List<MetricDefinition> DEFINITIONS = List.of(
            gauge("zero_jvm_memory_used_bytes", "JVM used memory", "bytes", "area"),
            gauge("zero_jvm_memory_max_bytes", "JVM maximum memory when known", "bytes", "area"),
            gauge("zero_jvm_thread_count", "JVM thread count", "threads", "state"),
            gauge("zero_jvm_loaded_class_count", "Currently loaded classes", "classes"),
            counter("zero_jvm_gc_collection_total", "Aggregated JVM GC collections", "count"),
            counter("zero_jvm_gc_collection_seconds_total", "Aggregated JVM GC duration", "seconds"),
            gauge("zero_process_cpu_load_ratio", "Process CPU load when supported", "ratio"),
            gauge("zero_monitor_probe_status", "Probe success 1 unsupported 0 failure -1", "state", "probe"),
            gauge("zero_monitor_ready", "Monitor readiness", "state"),
            gauge("zero_monitor_sample_age_seconds", "Age of last completed sampling attempt", "seconds"),
            counter("zero_monitor_sampling_failures_total", "Failed sampling attempts", "count"));

    private JvmMetrics() { }

    /** 返回固定样本的探针 owner；仅用于帧一致性校验。 */
    static MonitorSnapshot.Probe probeOf(final MetricSample sample) {
        return switch (sample.name()) {
            case "zero_jvm_thread_count" -> MonitorSnapshot.Probe.THREAD;
            case "zero_jvm_gc_collection_total", "zero_jvm_gc_collection_seconds_total" -> MonitorSnapshot.Probe.GC;
            case "zero_process_cpu_load_ratio" -> MonitorSnapshot.Probe.CPU;
            default -> MonitorSnapshot.Probe.MEMORY;
        };
    }

    private static MetricDefinition gauge(final String name, final String help, final String unit,
            final String... labels) {
        return new MetricDefinition(name, help, unit, List.of(labels));
    }

    private static MetricDefinition counter(final String name, final String help, final String unit) {
        return new MetricDefinition(name, help, unit, List.of(), MetricType.COUNTER);
    }

    static void requireJvmSample(final MetricSample sample) {
        MetricDefinition definition = DEFINITIONS.stream().limit(7)
                .filter(d -> d.name().equals(sample.name())).findFirst()
                .orElseThrow(() -> MetricContract.failure(MonitorErrorCode.METRIC_SAMPLE_INVALID,
                        "unexpected JVM sample", null));
        MetricContract.requireMatchingSchema(definition, sample);
        Map<String, String> labels = sample.labels();
        boolean valid = switch (sample.name()) {
            case "zero_jvm_memory_used_bytes", "zero_jvm_memory_max_bytes" ->
                    List.of("heap", "non_heap").contains(labels.get("area"));
            case "zero_jvm_thread_count" -> List.of("live", "daemon").contains(labels.get("state"));
            default -> labels.isEmpty();
        };
        if (!valid || !Double.isFinite(sample.value()) || sample.value() < 0
                || (sample.name().equals("zero_process_cpu_load_ratio") && sample.value() > 1)) {
            throw MetricContract.failure(MonitorErrorCode.METRIC_SAMPLE_INVALID, "invalid JVM sample", null);
        }
    }
}
