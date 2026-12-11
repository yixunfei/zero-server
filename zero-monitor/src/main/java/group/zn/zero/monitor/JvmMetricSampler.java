package group.zn.zero.monitor;

import java.lang.management.ManagementFactory;
import java.lang.management.MemoryUsage;
import java.lang.management.GarbageCollectorMXBean;
import java.time.Clock;
import java.time.Instant;
import java.util.ArrayList;
import java.util.EnumMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import group.zn.zero.monitor.MonitorSnapshot.Probe;
import group.zn.zero.monitor.MonitorSnapshot.ProbeStatus;

/** 固定 JVM/进程同步采样器；不创建线程、不读取磁盘/网卡，实例可并发调用。 @author zn */
public final class JvmMetricSampler {
    /** 墙钟只用于样本时间；不用于 ready。 */
    private final Clock clock;
    /** 固定探针表；测试替身入口仅包内。 */
    private final Map<Probe, ProbeReader> readers;

    /** 创建本机 JVM 采样器；无资源启动或数据修改，线程安全。 */
    public JvmMetricSampler() {
        this(Clock.systemUTC(), Map.of(Probe.MEMORY, JvmMetricSampler::memory,
                Probe.THREAD, JvmMetricSampler::threads, Probe.GC, JvmMetricSampler::gc,
                Probe.CPU, JvmMetricSampler::cpu));
    }

    JvmMetricSampler(final Clock clock, final Map<Probe, ProbeReader> readers) {
        this.clock = Objects.requireNonNull(clock, "clock");
        this.readers = Map.copyOf(readers);
        if (this.readers.size() != Probe.values().length) {
            throw new IllegalArgumentException("all JVM probes are required");
        }
    }

    /**
     * 同步读取四组 bean，每组异常转成 FAILED 且丢弃该组部分值，不吞掉致命 Error。
     * @return 新不可变有序帧，非空；不改变已有帧，线程安全。
     * @throws Error JVM 致命错误原样上抛；不承诺 native bean 读取的硬超时。
     */
    public MonitorSnapshot sample() {
        List<MetricSample> samples = new ArrayList<>();
        Map<Probe, ProbeStatus> statuses = new EnumMap<>(Probe.class);
        Instant time = clock.instant();
        for (Probe probe : Probe.values()) {
            List<MetricSample> group = new ArrayList<>();
            try {
                ProbeStatus status = Objects.requireNonNull(readers.get(probe).read(group, time));
                for (MetricSample sample : group) { JvmMetrics.requireJvmSample(sample); }
                statuses.put(probe, status);
                if (status != ProbeStatus.FAILED) { samples.addAll(group); }
            } catch (Exception failure) {
                // 结果进入受控帧及失败计数，不将自由异常文本泄露到响应。
                statuses.put(probe, ProbeStatus.FAILED);
            }
        }
        return new MonitorSnapshot(clock.instant(), samples, statuses);
    }

    private static ProbeStatus memory(final List<MetricSample> out, final Instant time) {
        var memory = ManagementFactory.getMemoryMXBean();
        memoryArea(out, time, "heap", memory.getHeapMemoryUsage());
        memoryArea(out, time, "non_heap", memory.getNonHeapMemoryUsage());
        add(out, time, "zero_jvm_loaded_class_count", ManagementFactory.getClassLoadingMXBean().getLoadedClassCount());
        return ProbeStatus.SUCCESS;
    }

    private static void memoryArea(final List<MetricSample> out, final Instant time,
            final String area, final MemoryUsage memory) {
        out.add(new MetricSample("zero_jvm_memory_used_bytes", memory.getUsed(), Map.of("area", area), time));
        if (memory.getMax() >= 0) {
            out.add(new MetricSample("zero_jvm_memory_max_bytes", memory.getMax(), Map.of("area", area), time));
        }
    }

    private static ProbeStatus threads(final List<MetricSample> out, final Instant time) {
        var threads = ManagementFactory.getThreadMXBean();
        out.add(new MetricSample("zero_jvm_thread_count", threads.getThreadCount(), Map.of("state", "live"), time));
        out.add(new MetricSample("zero_jvm_thread_count", threads.getDaemonThreadCount(), Map.of("state", "daemon"), time));
        return ProbeStatus.SUCCESS;
    }

    private static ProbeStatus gc(final List<MetricSample> out, final Instant time) {
        return gc(out, time, ManagementFactory.getGarbageCollectorMXBeans());
    }

    static ProbeStatus gc(final List<MetricSample> out, final Instant time,
            final List<GarbageCollectorMXBean> beans) {
        if (beans.size() > 16) { throw new IllegalStateException("GC bean budget exceeded"); }
        if (beans.isEmpty()) { return ProbeStatus.UNSUPPORTED; }
        long count = 0;
        long millis = 0;
        boolean countsSupported = true;
        boolean timesSupported = true;
        for (var bean : beans) {
            long collections = bean.getCollectionCount();
            long elapsed = bean.getCollectionTime();
            countsSupported &= collections >= 0;
            timesSupported &= elapsed >= 0;
            if (collections >= 0) { count = Math.addExact(count, collections); }
            if (elapsed >= 0) { millis = Math.addExact(millis, elapsed); }
        }
        if (countsSupported) { add(out, time, "zero_jvm_gc_collection_total", count); }
        if (timesSupported) { add(out, time, "zero_jvm_gc_collection_seconds_total", millis / 1000.0); }
        return countsSupported && timesSupported ? ProbeStatus.SUCCESS : ProbeStatus.UNSUPPORTED;
    }

    private static ProbeStatus cpu(final List<MetricSample> out, final Instant time) {
        var bean = ManagementFactory.getOperatingSystemMXBean();
        if (!(bean instanceof com.sun.management.OperatingSystemMXBean extended)) { return ProbeStatus.UNSUPPORTED; }
        double load = extended.getProcessCpuLoad();
        if (load < 0) { return ProbeStatus.UNSUPPORTED; }
        add(out, time, "zero_process_cpu_load_ratio", load);
        return ProbeStatus.SUCCESS;
    }

    private static void add(final List<MetricSample> out, final Instant time, final String name, final double value) {
        out.add(new MetricSample(name, value, Map.of(), time));
    }

    /** 包内可控探针，不作为自由配置 SPI 暴露。 */
    @FunctionalInterface
    interface ProbeReader {
        /** 将当前组写入临时集合；异常时该集合整体丢弃。 */
        ProbeStatus read(List<MetricSample> out, Instant time) throws Exception;
    }
}
