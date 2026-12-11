package group.zn.zero.outbox.kafka;

import group.zn.zero.game.persistence.OutboxErrorCode;
import group.zn.zero.game.persistence.OutboxObserver;
import group.zn.zero.game.persistence.WalletChangedEvent;
import group.zn.zero.log.LogPipeline;
import group.zn.zero.log.LogLevel;
import group.zn.zero.log.LogOperation;
import group.zn.zero.log.LogResult;
import group.zn.zero.log.LogSource;
import group.zn.zero.log.LogType;
import group.zn.zero.log.SystemLoggerLogSink;
import group.zn.zero.log.ZeroLogRecord;
import group.zn.zero.monitor.InMemoryMetricRegistry;
import group.zn.zero.monitor.MetricDefinition;
import group.zn.zero.monitor.MetricSample;
import group.zn.zero.monitor.MetricType;
import java.time.Instant;
import java.util.EnumMap;
import java.util.List;
import java.util.Map;

/** 统一日志/指标桥；进程内计数重启归零，数据库状态指标由本地运维工具另行采样。 @author zn */
public final class KafkaOutboxDiagnostics implements OutboxObserver {
    /** 当前独立进程的有界诊断实例。 */
    public static final KafkaOutboxDiagnostics INSTANCE = new KafkaOutboxDiagnostics();
    /** 复用仓库统一日志安全管线。 */
    private final LogPipeline logs = new LogPipeline(List.of(), SystemLoggerLogSink.named("zero.outbox"));
    /** 使用固定 schema 与有界样本历史的指标注册表。 */
    private final InMemoryMetricRegistry registry = new InMemoryMetricRegistry();
    /** 固定低基数累计计数。 */
    private final Map<Signal, Long> totals = new EnumMap<>(Signal.class);
    /** 发布耗时累计秒数。 */
    private double publishSeconds;
    /** 最近一次 Kafka 客户端报告的最大分区 lag；尚未观测时为 -1。 */
    private double consumerLag = -1;

    private KafkaOutboxDiagnostics() {
        registry.register(new MetricDefinition("wallet_delivery_events_total", "Delivery boundary events", "events", List.of("signal"), MetricType.COUNTER));
        registry.register(new MetricDefinition("wallet_publish_seconds_total", "Accumulated publish duration", "seconds", List.of(), MetricType.COUNTER));
        registry.register(new MetricDefinition("wallet_consumer_lag_max", "Kafka maximum partition lag", "records", List.of()));
    }

    /** 只记录数值 lag，不使用 topic、group 或事件标识作为标签。 */
    synchronized void lag(double value) {
        consumerLag = value;
        registry.record(new MetricSample("wallet_consumer_lag_max", value, Map.of(), Instant.now()));
    }

    /** 线程安全记录；标签只有预定义 signal，日志不包含 sourceRef 或事件正文。 */
    @Override public synchronized void record(Signal signal, WalletChangedEvent event, long elapsedNanos, OutboxErrorCode error) {
        Instant now = Instant.now();
        long count = totals.merge(signal, 1L, Long::sum);
        registry.record(new MetricSample("wallet_delivery_events_total", count, Map.of("signal", signal.name()), now));
        if (signal == Signal.PUBLISHED || signal == Signal.RETRY || signal == Signal.DEAD || signal == Signal.LEASE_LOST) {
            publishSeconds += Math.max(0, elapsedNanos) / 1_000_000_000.0;
            registry.record(new MetricSample("wallet_publish_seconds_total", publishSeconds, Map.of(), now));
        }
        if (signal == Signal.CLAIM) return;
        logs.append(ZeroLogRecord.create(now, error == null ? LogLevel.INFO : LogLevel.WARN, LogType.RUNTIME,
                new LogSource("wallet-outbox", "local-worker", "zero-outbox-kafka"),
                new LogOperation(signal.name(), error == null ? LogResult.SUCCESS : LogResult.FAILURE, error),
                event == null ? "wallet-unparsed" : event.traceId(), signal.name(),
                Map.of("eventId", event == null ? "unparsed" : event.eventId(), "consumerId", "wallet-change-projection-v1")));
    }

    /** 返回当前进程 Prometheus 文本；不可变、无玩家/eventId 标签，线程安全。 */
    public synchronized String prometheus() {
        StringBuilder text = new StringBuilder("# TYPE wallet_delivery_events_total counter\n");
        for (Signal signal : Signal.values()) {
            text.append("wallet_delivery_events_total{signal=\"").append(signal.name()).append("\"} ")
                    .append(totals.getOrDefault(signal, 0L)).append('\n');
        }
        return text.append("# TYPE wallet_publish_seconds_total counter\nwallet_publish_seconds_total ")
                .append(publishSeconds).append('\n')
                .append("# TYPE wallet_consumer_lag_max gauge\nwallet_consumer_lag_max ").append(consumerLag).append('\n').toString();
    }
}
