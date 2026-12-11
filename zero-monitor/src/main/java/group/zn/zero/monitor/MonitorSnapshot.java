package group.zn.zero.monitor;

import java.time.Instant;
import java.util.Collections;
import java.util.EnumMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/**
 * 一次完整 JVM 采样尝试的不可变帧；不含异常文本、主机信息或凭据。
 * @param completedAt 采样完成时间，仅供诊断；新鲜度由 service 单调时钟管理。
 * @param samples 有序不可变 JVM 样本，失败探针不得含旧样本，可能为空。
 * @param probeStatuses 固定四探针的不可变有序结果；线程安全。
 * @author zn
 */
public record MonitorSnapshot(Instant completedAt, List<MetricSample> samples,
        Map<Probe, ProbeStatus> probeStatuses) {
    /** 固定探针组；不使用动态 bean 名作为标签。 */
    public enum Probe { MEMORY, THREAD, GC, CPU }

    /** 受控探针结果；不支持不是探针异常。 */
    public enum ProbeStatus { SUCCESS, UNSUPPORTED, FAILED }

    /**
     * 防御复制并校验固定 schema；不修改调用方集合，构造后线程安全。
     * @throws IllegalArgumentException 探针不完整或存在重复序列。
     * @throws NullPointerException 参数或集合项为空。
     * @throws group.zn.zero.core.error.ZeroException 样本超出固定指标/标签值域。
     */
    public MonitorSnapshot {
        Objects.requireNonNull(completedAt, "completedAt");
        samples = List.copyOf(samples);
        EnumMap<Probe, ProbeStatus> states = new EnumMap<>(Probe.class);
        states.putAll(probeStatuses);
        if (states.size() != Probe.values().length || states.containsValue(null) || samples.size() > 10) {
            throw new IllegalArgumentException("incomplete or excessive monitor snapshot");
        }
        var keys = new HashSet<Object>();
        for (MetricSample sample : samples) {
            JvmMetrics.requireJvmSample(sample);
            if (states.get(JvmMetrics.probeOf(sample)) == ProbeStatus.FAILED) {
                throw new IllegalArgumentException("failed probe contains samples");
            }
            if (!keys.add(List.of(sample.name(), sample.labels()))) {
                throw new IllegalArgumentException("duplicate monitor series");
            }
        }
        probeStatuses = Collections.unmodifiableMap(states);
    }

    /** 返回固定有序不可变定义；非空且线程安全，无数据变更。 */
    public List<MetricDefinition> definitions() { return JvmMetrics.DEFINITIONS; }

    /** 返回本帧是否有实际异常；线程安全，不改变状态。 */
    public boolean failed() { return probeStatuses.containsValue(ProbeStatus.FAILED); }

    /** 返回必需探针成功且无异常的状态；不含生命周期/新鲜度判定，线程安全。 */
    public boolean successful() {
        return !failed() && probeStatuses.get(Probe.MEMORY) == ProbeStatus.SUCCESS
                && probeStatuses.get(Probe.THREAD) == ProbeStatus.SUCCESS;
    }
}
