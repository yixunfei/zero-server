package group.zn.zero.monitor;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicReference;
import java.util.stream.IntStream;
import org.junit.jupiter.api.Test;

/** 附加快照的隔离、预算、恢复和并发计数契约。 @author zn */
class AdditionalMetricsTest {
    /** 固定测试定义。 */
    private static final MetricDefinition EXTRA = new MetricDefinition(
            "zero_game_connections", "Admitted connections", "count", List.of());
    /** JVM 原始帧。 */
    private static final List<MetricSample> JVM = List.of(
            new MetricSample("zero_jvm_loaded_class_count", 7, Map.of(), Instant.EPOCH));
    /** 无状态导出器。 */
    private final PrometheusExporter exporter = new PrometheusExporter();

    @Test
    void disabledPreservesOriginalAndDoesNotSample() {
        var extras = new AdditionalMetrics(List.of(), () -> { throw new AssertionError("must not sample"); });
        assertEquals(exporter.exportCurrent(JvmMetrics.DEFINITIONS, JVM), export(extras));
    }

    @Test
    void freezesDefinitionsAndRejectsReservedNamesAndBudgets() {
        var definitions = new ArrayList<>(List.of(EXTRA));
        var extras = new AdditionalMetrics(definitions, () -> List.of(sample(3)));
        definitions.clear();
        assertTrue(export(extras).contains("zero_game_connections 3.0"));
        for (String name : List.of("zero_jvm_loaded_class_count", "zero_monitor_additional_metrics_up",
                "zero_monitor_additional_metrics_failures_total")) {
            assertThrows(ZeroException.class, () -> new AdditionalMetrics(
                    List.of(new MetricDefinition(name, "reserved", "count", List.of())), List::of));
        }
        assertThrows(ZeroException.class, () -> new AdditionalMetrics(List.of(EXTRA, EXTRA), List::of));
        assertThrows(ZeroException.class, () -> new AdditionalMetrics(Collections.singletonList(null), List::of));
        assertThrows(ZeroException.class, () -> new AdditionalMetrics(
                IntStream.range(0, 64).mapToObj(i -> new MetricDefinition("extra_" + i, "x", "count", List.of()))
                        .toList(), List::of));
    }

    @Test
    void invalidSnapshotsRetainJvmAndRecoverWithoutLeakingFailures() {
        var current = new AtomicReference<List<MetricSample>>(List.of(sample(2)));
        var extras = new AdditionalMetrics(List.of(EXTRA), current::get);
        assertTrue(export(extras).contains("zero_monitor_additional_metrics_up 1.0"));
        var invalid = new ArrayList<List<MetricSample>>();
        invalid.add(null);
        invalid.add(Collections.singletonList(null));
        invalid.add(JVM);
        invalid.add(List.of(new MetricSample("zero_monitor_additional_metrics_up", 1, Map.of(), Instant.EPOCH)));
        invalid.add(Collections.nCopies(62, sample(1)));
        for (int i = 0; i < invalid.size(); i++) {
            current.set(invalid.get(i));
            String output = export(extras);
            assertTrue(output.contains("zero_jvm_loaded_class_count 7.0"));
            assertTrue(output.contains("zero_monitor_additional_metrics_up 0.0"));
            assertTrue(output.contains("zero_monitor_additional_metrics_failures_total " + (i + 1) + ".0"));
            assertFalse(output.contains("zero_game_connections"));
        }
        current.set(List.of(sample(4)));
        assertTrue(export(extras).contains("zero_game_connections 4.0"));
        assertTrue(export(extras).contains("zero_monitor_additional_metrics_up 1.0"));
        assertTrue(export(extras).contains("zero_monitor_additional_metrics_failures_total 5.0"));
    }

    @Test
    void combinedTextBudgetFallsBackAndMaximumSampleBudgetSucceeds() {
        var oversized = new MetricDefinition("extra_bytes", "x".repeat(65536), "count", List.of());
        var extras = new AdditionalMetrics(List.of(oversized), List::of);
        assertTrue(export(extras).contains("zero_monitor_additional_metrics_up 0.0"));
        var bounded = new AdditionalMetrics(List.of(EXTRA), () -> Collections.nCopies(61, sample(1)));
        assertTrue(export(bounded).contains("zero_monitor_additional_metrics_up 1.0"));
    }

    @Test
    void concurrentFailuresCountEveryScrapeAndDoNotMaskJvmOrFatalErrors() throws Exception {
        var extras = new AdditionalMetrics(List.of(EXTRA), () -> { throw new IllegalStateException("secret-canary"); });
        try (var threads = Executors.newFixedThreadPool(4)) {
            var results = IntStream.range(0, 32).mapToObj(i -> threads.submit(() -> export(extras))).toList();
            for (var result : results) {
                String text = result.get();
                assertFalse(text.contains("secret-canary"));
                assertTrue(text.contains("zero_monitor_additional_metrics_up 0.0"));
            }
        }
        assertTrue(export(extras).contains("zero_monitor_additional_metrics_failures_total 33.0"));
        assertThrows(ZeroException.class, () -> extras.export(exporter, List.of(sample(1)), Instant.EPOCH));
        var fatal = new AdditionalMetrics(List.of(EXTRA), () -> { throw new AssertionError("fatal"); });
        assertThrows(AssertionError.class, () -> export(fatal));
    }

    private String export(final AdditionalMetrics extras) { return extras.export(exporter, JVM, Instant.EPOCH); }

    private static MetricSample sample(final int value) {
        return new MetricSample(EXTRA.name(), value, Map.of(), Instant.EPOCH);
    }
}
