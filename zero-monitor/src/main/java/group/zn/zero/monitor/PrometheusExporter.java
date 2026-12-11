package group.zn.zero.monitor;

import group.zn.zero.core.error.ZeroException;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/**
 * Prometheus 文本格式导出器。
 *
 * <p>该导出器只把当前注册表快照转换为文本，不启动 HTTP 服务。
 *
 * @author zn
 */
public final class PrometheusExporter {

    /**
     * 导出 Prometheus 文本。
     *
     * @param registry 指标注册表；不可为空。
     * @return Prometheus 文本；不可为空；按定义和序列首次出现顺序输出各序列的最新样本。
     * @throws NullPointerException 当注册表为空时抛出。
     * @throws ZeroException 当快照包含冲突定义、未注册样本或 schema 不一致样本时抛出。
     */
    public String export(final MetricRegistry registry) {
        MetricRegistry current = Objects.requireNonNull(registry, "registry");
        return export(current.definitions(), current.samples(), true);
    }

    /**
     * 导出当前帧，不附显式 timestamp；family 的 HELP/TYPE 与样本连续输出。
     * @param definitions 不可为空的定义快照，最多64项；本方法不修改输入。
     * @param samples 当前样本快照，最多64项；调用方负责原子获取和新鲜度。
     * @return 有序文本，UTF-8最多64KiB，线程安全；无外部IO或状态修改。
     * @throws group.zn.zero.core.error.ZeroException schema非法或超预算。
     * @throws NullPointerException 输入为空。
     */
    public String exportCurrent(final List<MetricDefinition> definitions, final List<MetricSample> samples) {
        if (definitions.size() > 64 || samples.size() > 64) {
            throw MetricContract.failure(MonitorErrorCode.EXPORT_FAILED, "monitor series budget exceeded", null);
        }
        String result = export(List.copyOf(definitions), List.copyOf(samples), false);
        if (result.getBytes(java.nio.charset.StandardCharsets.UTF_8).length > 65536) {
            throw MetricContract.failure(MonitorErrorCode.EXPORT_FAILED, "monitor response budget exceeded", null);
        }
        return result;
    }

    private String export(final List<MetricDefinition> definitions, final List<MetricSample> samples,
            final boolean timestamps) {
        StringBuilder builder = new StringBuilder();
        Map<String, MetricDefinition> defined = new LinkedHashMap<>();
        Map<SeriesKey, MetricSample> latest = new LinkedHashMap<>();
        for (MetricDefinition definition : definitions) {
            if (definition == null) {
                throw MetricContract.failure(
                        MonitorErrorCode.METRIC_DEFINITION_INVALID,
                        "registry returned null definition",
                        null);
            }
            MetricDefinition existing = defined.putIfAbsent(definition.name(), definition);
            if (existing != null) {
                if (!existing.equals(definition)) {
                    throw MetricContract.failure(
                            MonitorErrorCode.METRIC_DEFINITION_CONFLICT,
                            "registry snapshot contains conflicting definitions",
                            null);
                }
                continue;
            }
        }
        for (MetricSample sample : samples) {
            if (sample == null) {
                throw MetricContract.failure(
                        MonitorErrorCode.METRIC_SAMPLE_INVALID,
                        "registry returned null sample",
                        null);
            }
            MetricDefinition definition = defined.get(sample.name());
            if (definition == null) {
                throw MetricContract.failure(
                        MonitorErrorCode.METRIC_NOT_REGISTERED,
                        "registry snapshot contains unregistered sample",
                        null);
            }
            MetricContract.requireMatchingSchema(definition, sample);
            epochMillis(sample);
            SeriesKey key = new SeriesKey(sample.name(), sample.labels());
            MetricSample previous = latest.get(key);
            if (previous == null || !sample.time().isBefore(previous.time())) {
                latest.put(key, sample);
            }
        }
        for (MetricDefinition definition : defined.values()) {
            appendDefinition(builder, definition);
            for (MetricSample sample : latest.values()) {
                if (sample.name().equals(definition.name())) { appendSample(builder, definition, sample, timestamps); }
            }
        }
        return builder.toString();
    }

    private void appendDefinition(final StringBuilder builder, final MetricDefinition definition) {
        builder.append("# HELP ").append(definition.name()).append(' ');
        appendEscapedHelp(builder, definition.description());
        builder.append('\n')
                .append("# TYPE ")
                .append(definition.name())
                .append(' ')
                .append(typeOf(definition))
                .append('\n');
    }

    private void appendSample(
            final StringBuilder builder,
            final MetricDefinition definition,
            final MetricSample sample, final boolean timestamps) {
        builder.append(sample.name());
        appendLabels(builder, definition.labelNames(), sample.labels());
        builder.append(' ').append(formatValue(sample.value()));
        if (timestamps) { builder.append(' ').append(epochMillis(sample)); }
        builder.append('\n');
    }

    private long epochMillis(final MetricSample sample) {
        try {
            return sample.time().toEpochMilli();
        } catch (ArithmeticException exception) {
            throw MetricContract.failure(
                    MonitorErrorCode.METRIC_SAMPLE_INVALID,
                    "sample timestamp is outside epoch millisecond range",
                    exception);
        }
    }

    private String typeOf(final MetricDefinition definition) {
        return switch (definition.type()) {
            case COUNTER -> "counter";
            case GAUGE -> "gauge";
        };
    }

    private void appendLabels(
            final StringBuilder builder,
            final List<String> labelNames,
            final Map<String, String> labels) {
        if (labelNames.isEmpty()) {
            return;
        }
        builder.append('{');
        for (int index = 0; index < labelNames.size(); index++) {
            if (index > 0) {
                builder.append(',');
            }
            String labelName = labelNames.get(index);
            builder.append(labelName).append("=\"");
            appendEscapedLabel(builder, labels.get(labelName));
            builder.append('"');
        }
        builder.append('}');
    }

    private String formatValue(final double value) {
        if (Double.isNaN(value)) {
            return "NaN";
        }
        if (value == Double.POSITIVE_INFINITY) {
            return "+Inf";
        }
        if (value == Double.NEGATIVE_INFINITY) {
            return "-Inf";
        }
        return Double.toString(value);
    }

    private void appendEscapedHelp(final StringBuilder builder, final String value) {
        MetricTextEscaper.append(builder, value, false);
    }

    private void appendEscapedLabel(final StringBuilder builder, final String value) {
        MetricTextEscaper.append(builder, value, true);
    }

    private record SeriesKey(String name, Map<String, String> labels) {
    }
}
