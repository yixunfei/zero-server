package group.zn.zero.monitor;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.EnumMap;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** 固定采样值域、未知值与失败组原子丢弃验证。 @author zn */
class JvmMetricSamplerTest {
    @Test
    void realJvmHasBoundedImmutableSchema() {
        var frame = new JvmMetricSampler().sample();
        assertTrue(frame.successful());
        assertEquals(11, frame.definitions().size());
        assertTrue(frame.samples().size() <= 10);
        assertThrows(UnsupportedOperationException.class, () -> frame.samples().clear());
        assertThrows(UnsupportedOperationException.class, () -> frame.probeStatuses().clear());
        assertTrue(frame.samples().stream().allMatch(s -> Double.isFinite(s.value()) && s.value() >= 0));
        assertFalse(frame.samples().stream().anyMatch(s -> s.labels().containsKey("collector")));
    }

    @Test
    void failureDiscardsPartialGroupAndUnsupportedIsNotZero() {
        var readers = readers();
        readers.put(MonitorSnapshot.Probe.MEMORY, (out, time) -> {
            out.add(new MetricSample("zero_jvm_loaded_class_count", 2, Map.of(), time));
            throw new IllegalStateException("private host canary");
        });
        readers.put(MonitorSnapshot.Probe.CPU, (out, time) -> MonitorSnapshot.ProbeStatus.UNSUPPORTED);
        var frame = new JvmMetricSampler(Clock.fixed(Instant.EPOCH, ZoneOffset.UTC), readers).sample();
        assertTrue(frame.failed());
        assertFalse(frame.successful());
        assertTrue(frame.samples().isEmpty());
        assertEquals(MonitorSnapshot.ProbeStatus.UNSUPPORTED, frame.probeStatuses().get(MonitorSnapshot.Probe.CPU));
        assertFalse(frame.toString().contains("canary"));
        readers.put(MonitorSnapshot.Probe.MEMORY, (out, time) -> MonitorSnapshot.ProbeStatus.SUCCESS);
        assertTrue(new JvmMetricSampler(Clock.systemUTC(), readers).sample().successful());
    }

    @Test
    void invalidValuesFailProbeAndFatalErrorIsNotSwallowed() {
        var readers = readers();
        readers.put(MonitorSnapshot.Probe.CPU, (out, time) -> {
            out.add(new MetricSample("zero_process_cpu_load_ratio", Double.NaN, Map.of(), time));
            return MonitorSnapshot.ProbeStatus.SUCCESS;
        });
        assertTrue(new JvmMetricSampler(Clock.systemUTC(), readers).sample().failed());
        readers.put(MonitorSnapshot.Probe.CPU, (out, time) -> { throw new AssertionError("fatal"); });
        assertThrows(AssertionError.class, () -> new JvmMetricSampler(Clock.systemUTC(), readers).sample());
    }

    @Test
    void snapshotRejectsDynamicLabelsAndDuplicates() {
        var statuses = new EnumMap<MonitorSnapshot.Probe, MonitorSnapshot.ProbeStatus>(MonitorSnapshot.Probe.class);
        for (var p : MonitorSnapshot.Probe.values()) { statuses.put(p, MonitorSnapshot.ProbeStatus.SUCCESS); }
        var value = new MetricSample("zero_jvm_loaded_class_count", 1, Map.of(), Instant.EPOCH);
        assertThrows(IllegalArgumentException.class, () -> new MonitorSnapshot(Instant.EPOCH, List.of(value, value), statuses));
        assertThrows(RuntimeException.class, () -> new MonitorSnapshot(Instant.EPOCH,
                List.of(new MetricSample("zero_jvm_thread_count", 1, Map.of("state", "arbitrary"), Instant.EPOCH)), statuses));
        statuses.put(MonitorSnapshot.Probe.MEMORY, MonitorSnapshot.ProbeStatus.FAILED);
        assertThrows(IllegalArgumentException.class, () -> new MonitorSnapshot(Instant.EPOCH, List.of(value), statuses));
    }

    private static EnumMap<MonitorSnapshot.Probe, JvmMetricSampler.ProbeReader> readers() {
        var result = new EnumMap<MonitorSnapshot.Probe, JvmMetricSampler.ProbeReader>(MonitorSnapshot.Probe.class);
        for (var probe : MonitorSnapshot.Probe.values()) {
            result.put(probe, (out, time) -> MonitorSnapshot.ProbeStatus.SUCCESS);
        }
        return result;
    }
}
