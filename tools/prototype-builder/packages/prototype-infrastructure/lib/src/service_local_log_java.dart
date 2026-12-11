import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';

String serviceLocalLogRuntimeJava(List<LocalLogModulePlan> logs,
        {bool online = false, bool kafkaExport = false}) =>
    _runtime.replaceFirst('@OWNER_FILTER@', online ? '' : '.filter(spec -> !spec.remote())')
        .replaceFirst('@EXPORT_PARAMETER@', kafkaExport ? ', final ServiceKafkaLogExportRuntime exporters' : '')
        .replaceFirst('@EXPORT_ARGUMENT@', kafkaExport ? ', exporters.get(spec.id())' : '')
        .replaceFirst(
        '@SPECS@',
        logs
            .map((module) =>
                'new Spec(${jsonEncode(module.spec.id)}, ${jsonEncode(module.spec.ownerRef)}, '
                '${jsonEncode(module.propertyKey(LocalLogModule.capacityPath))})')
            .join(',\n        '));

String serviceLocalLogJava({bool kafkaExport = false}) => _log
    .replaceFirst('@EXPORT_FIELD@', kafkaExport ? '    private final ServiceKafkaLogPublisher exporter;\n' : '')
    .replaceFirst('@EXPORT_PARAMETER@', kafkaExport ? ', final ServiceKafkaLogPublisher exporter' : '')
    .replaceFirst('@EXPORT_SINK@', kafkaExport ? _exportSink : '        this.appender = new LogPipeline(List.of(), sink);')
    .replaceFirst('@EXPORT_SNAPSHOT@', kafkaExport ? _exportSnapshot : '');

const _log = r'''package group.zn.zero.prototype;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.log.InMemoryLogSink;
import group.zn.zero.log.LogAppender;
import group.zn.zero.log.LogErrorCode;
import group.zn.zero.log.LogPipeline;
import group.zn.zero.log.ZeroLogRecord;
import java.util.List;

/** Appends through the framework safety pipeline and exposes a read-only local history. @author zn */
public final class ServiceLocalLog implements LogAppender {
    private final String owner;
    private final String module;
    private final InMemoryLogSink sink;
    private final LogAppender appender;

@EXPORT_FIELD@    ServiceLocalLog(final String owner, final String module, final int capacity@EXPORT_PARAMETER@) {
        this.owner = owner;
        this.module = module;
        this.sink = new InMemoryLogSink(capacity);
@EXPORT_SINK@
    }

    @Override public void append(final ZeroLogRecord record) {
        if (record == null || !owner.equals(record.serviceName()) || !module.equals(record.module())) {
            throw ZeroException.of(LogErrorCode.INVALID_RECORD, "log source must identify its owning service and module", null);
        }
        appender.append(record);
    }

    /** Snapshot of sanitized records, oldest first. */
    public List<ZeroLogRecord> records() { return sink.records(); }

    /** Total number of records evicted by this instance. */
    public long droppedRecords() { return sink.droppedRecords(); }
@EXPORT_SNAPSHOT@}
''';

const _exportSink = r'''        this.exporter = exporter;
        this.appender = new LogPipeline(List.of(), exporter == null ? sink : record -> {
            sink.append(record);
            exporter.offer(record);
        });''';

const _exportSnapshot = r'''
    /** @return 出口计数的无 I/O 快照，未配置出口时为空。 */
    public java.util.Optional<ExportSnapshot> exportSnapshot() {
        return exporter == null ? java.util.Optional.empty() : java.util.Optional.of(exporter.snapshot());
    }

    /** 发布数仅包含 Broker 已确认记录，abandoned 包含关闭时结果未明的在途记录。 */
    public record ExportSnapshot(int queued, boolean inFlight, long published, long rejected,
                                 long failed, long abandoned, boolean closing) { }
''';

const _runtime = r'''package group.zn.zero.prototype;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

/** Prepares a safe local log pipeline for each selected module. @author zn */
final class ServiceLocalLogRuntime {
    private static final List<Spec> SPECS = List.of(
        @SPECS@);

    private record Spec(String id, String owner, String capacityKey) { }

    private ServiceLocalLogRuntime() { }

    static Map<String, Map<String, ServiceLocalLog>> prepare(final List<ServiceSpec> services, final ServiceSettings settings@EXPORT_PARAMETER@) {
        var selected = services.stream()@OWNER_FILTER@.map(ServiceSpec::id)
                .collect(Collectors.toUnmodifiableSet());
        var logs = new LinkedHashMap<String, Map<String, ServiceLocalLog>>();
        for (var spec : SPECS) {
            if (!selected.contains(spec.owner())) continue;
            var log = new ServiceLocalLog(spec.owner(), spec.id(), settings.number(spec.capacityKey())@EXPORT_ARGUMENT@);
            logs.computeIfAbsent(spec.owner(), ignored -> new LinkedHashMap<>()).put(spec.id(), log);
        }
        logs.replaceAll((owner, modules) -> Map.copyOf(modules));
        return Map.copyOf(logs);
    }
}
''';
