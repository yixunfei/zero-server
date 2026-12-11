package group.zn.zero.monitor;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;

/**
 * Prometheus 文本导出契约测试。
 *
 * @author zn
 */
class PrometheusExporterTest {
    /** 新帧入口连续输出 family、不带 timestamp，并在响应/项数预算越界时失败。 */
    @Test
    void currentFrameHasContiguousFamiliesAndBoundedOutput() {
        var first = new MetricDefinition("first", "first help", "count", List.of());
        var second = new MetricDefinition("second", "second help", "count", List.of());
        var exporter = new PrometheusExporter();
        String output = exporter.exportCurrent(List.of(first, second), List.of(
                new MetricSample("second", 2, Map.of(), Instant.EPOCH),
                new MetricSample("first", 1, Map.of(), Instant.EPOCH)));
        assertEquals("# HELP first first help\n# TYPE first gauge\nfirst 1.0\n"
                + "# HELP second second help\n# TYPE second gauge\nsecond 2.0\n", output);
        assertThrows(ZeroException.class, () -> exporter.exportCurrent(
                java.util.Collections.nCopies(65, first), List.of()));
        assertThrows(ZeroException.class, () -> exporter.exportCurrent(List.of(first),
                java.util.Collections.nCopies(65, new MetricSample("first", 1, Map.of(), Instant.EPOCH))));
        var large = new MetricDefinition("large", "字".repeat(22000), "count", List.of());
        assertThrows(ZeroException.class, () -> exporter.exportCurrent(List.of(large), List.of()));
    }

    /** 指标类型由定义决定，名称后缀不影响导出语义。 */
    @Test void explicitMetricTypeOverridesNameConvention() {
        var registry = new InMemoryMetricRegistry();
        registry.register(new MetricDefinition("requests", "requests", "count", List.of(), MetricType.COUNTER));
        registry.register(new MetricDefinition("queue_total", "current queue", "count", List.of(), MetricType.GAUGE));
        String output = new PrometheusExporter().export(registry);
        assertTrue(output.contains("# TYPE requests counter"));
        assertTrue(output.contains("# TYPE queue_total gauge"));
    }

    /**
     * 验证 exporter 按定义 schema 而非样本 Map 顺序输出并正确转义。
     */
    @Test
    void exporterShouldUseDefinitionOrderAndEscapeValues() {
        InMemoryMetricRegistry registry = new InMemoryMetricRegistry();
        registry.register(new MetricDefinition(
                "zero_request_total",
                "request \\ count",
                "count",
                List.of("module", "result"), group.zn.zero.monitor.MetricType.COUNTER));
        LinkedHashMap<String, String> labels = new LinkedHashMap<>();
        labels.put("result", "ok\\done");
        labels.put("module", "gateway\"edge");
        registry.record(new MetricSample(
                "zero_request_total",
                1D,
                labels,
                Instant.parse("2026-08-04T00:00:00Z")));

        String text = new PrometheusExporter().export(registry);

        assertEquals(
                "# HELP zero_request_total request \\\\ count\n"
                        + "# TYPE zero_request_total counter\n"
                        + "zero_request_total{module=\"gateway\\\"edge\",result=\"ok\\\\done\"} "
                        + "1.0 1785801600000\n",
                text);
    }

    /**
     * 验证 Prometheus 非有限数使用规范文本表示。
     */
    @Test
    void exporterShouldFormatNonFiniteValues() {
        InMemoryMetricRegistry registry = new InMemoryMetricRegistry();
        registry.register(new MetricDefinition("zero_value", "value", "ratio", List.of("kind")));
        Instant now = Instant.parse("2026-08-04T00:00:00Z");
        registry.record(new MetricSample("zero_value", Double.NaN, Map.of("kind", "nan"), now));
        registry.record(new MetricSample("zero_value", Double.POSITIVE_INFINITY, Map.of("kind", "positive"), now));
        registry.record(new MetricSample("zero_value", Double.NEGATIVE_INFINITY, Map.of("kind", "negative"), now));

        String text = new PrometheusExporter().export(registry);

        assertTrue(text.contains("zero_value{kind=\"nan\"} NaN "));
        assertTrue(text.contains("zero_value{kind=\"positive\"} +Inf "));
        assertTrue(text.contains("zero_value{kind=\"negative\"} -Inf "));
    }

    /** Each scrape must expose one current value per metric and label set. */
    @Test
    void exporterShouldExposeOnlyLatestValuePerSeries() {
        InMemoryMetricRegistry registry = new InMemoryMetricRegistry();
        registry.register(new MetricDefinition("zero_value", "value", "count", List.of("scope")));
        registry.record(new MetricSample("zero_value", 1, Map.of("scope", "a"), Instant.EPOCH));
        registry.record(new MetricSample("zero_value", 2, Map.of("scope", "a"), Instant.EPOCH.plusSeconds(1)));
        registry.record(new MetricSample("zero_value", 3, Map.of("scope", "a"), Instant.EPOCH));
        registry.record(new MetricSample("zero_value", 4, Map.of("scope", "b"), Instant.EPOCH));
        registry.record(new MetricSample("zero_value", 5, Map.of("scope", "a"), Instant.EPOCH.plusSeconds(1)));

        String text = new PrometheusExporter().export(registry);

        assertEquals(2, text.lines().filter(line -> line.startsWith("zero_value{")).count());
        assertTrue(text.contains("zero_value{scope=\"a\"} 5.0 1000\n"));
        assertTrue(text.contains("zero_value{scope=\"b\"} 4.0 0\n"));
        assertEquals(5, registry.samples().size());
    }

    /**
     * 验证 exporter 不会静默跳过任意注册表提供的未注册样本。
     */
    @Test
    void exporterShouldRejectUnregisteredSamples() {
        MetricRegistry registry = fixedRegistry(
                List.of(),
                List.of(new MetricSample(
                        "missing_metric", 1D, Map.of(), Instant.parse("2026-08-04T00:00:00Z"))));

        assertErrorCode(MonitorErrorCode.METRIC_NOT_REGISTERED, () -> new PrometheusExporter().export(registry));
    }

    /**
     * 验证 exporter 不会静默输出与定义 schema 不一致的样本。
     */
    @Test
    void exporterShouldRejectMismatchedSamples() {
        MetricDefinition definition = new MetricDefinition(
                "zero_request_total", "request", "count", List.of("module"), group.zn.zero.monitor.MetricType.COUNTER);
        MetricSample sample = new MetricSample(
                "zero_request_total",
                1D,
                Map.of("result", "success"),
                Instant.parse("2026-08-04T00:00:00Z"));

        assertErrorCode(
                MonitorErrorCode.METRIC_LABEL_SCHEMA_MISMATCH,
                () -> new PrometheusExporter().export(fixedRegistry(List.of(definition), List.of(sample))));
    }

    /** Historical samples must still be valid even when a newer value wins selection. */
    @Test
    void exporterShouldRejectInvalidOlderTimestamp() {
        InMemoryMetricRegistry registry = new InMemoryMetricRegistry();
        registry.register(new MetricDefinition("zero_value", "value", "count", List.of()));
        registry.record(new MetricSample("zero_value", 1, Map.of(), Instant.MIN));
        registry.record(new MetricSample("zero_value", 2, Map.of(), Instant.EPOCH));

        assertErrorCode(MonitorErrorCode.METRIC_SAMPLE_INVALID,
                () -> new PrometheusExporter().export(registry));
    }

    private MetricRegistry fixedRegistry(
            final List<MetricDefinition> definitions,
            final List<MetricSample> samples) {
        return new MetricRegistry() {
            @Override
            public void register(final MetricDefinition definition) {
                throw new UnsupportedOperationException("read only");
            }

            @Override
            public void record(final MetricSample sample) {
                throw new UnsupportedOperationException("read only");
            }

            @Override
            public List<MetricDefinition> definitions() {
                return definitions;
            }

            @Override
            public List<MetricSample> samples() {
                return samples;
            }
        };
    }

    private void assertErrorCode(final MonitorErrorCode expected, final Runnable action) {
        ZeroException exception = assertThrows(ZeroException.class, action::run);
        assertEquals(expected, exception.errorCode());
    }
}
