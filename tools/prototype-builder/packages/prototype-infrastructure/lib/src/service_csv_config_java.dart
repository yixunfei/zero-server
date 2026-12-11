import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';

import 'config_csv_java.dart';
import 'config_live_java.dart' show configViewJava;
import 'service_csv_reload_java.dart';
import 'service_nacos_csv_snapshot_java.dart';
import 'service_container_addresses.dart';

/// Reuses the existing typed schema, loader and reference validation templates.
Map<String, String> serviceCsvConfigFiles(
    ConfigCsvSchema schema, List<CsvConfigModulePlan> modules,
    {ServiceContainerSettings? containers}) {
  const java = 'src/main/java/group/zn/zero/prototype/config';
  final hash = sha256.convert(utf8.encode(schema.toText())).toString();
  final reload = modules.any((module) => module.reload);
  final nacos = modules.any((module) => module.nacosSource != null);
  final runtime = _runtime.replaceFirst('@LOAD@', nacos ? _sourceAwareLoad : _fileLoad);
  return {
    'config-schema.json': schema.toText(),
    '$java/GameConfig.java': configCsvAggregate(schema, hash, configuredPolicy: true),
    '$java/ConfigReferences.java': configCsvReferences,
    if (reload) ...{
      '$java/ConfigView.java': configViewJava,
      'src/main/java/group/zn/zero/prototype/ServiceCsvReload.java': serviceCsvReloadJava,
      'src/main/java/group/zn/zero/prototype/ServiceCsvReloadRuntime.java': nacos
          ? serviceCsvReloadRuntimeJava.replaceFirst(
              '() -> GameConfig.loadOnManagedIo(source.directory(), source.policy())', 'source.loader()')
          : serviceCsvReloadRuntimeJava,
    },
    if (nacos)
      'src/main/java/group/zn/zero/prototype/ServiceNacosCsvSnapshotSource.java':
          serviceNacosCsvSnapshotSourceJava(schema),
    for (final table in schema.tables) ...{
      '$java/${table.rowClass}.java': configCsvRecord(table),
      '$java/${table.rowClass}Csv.java':
          configCsvTableLoader(table, schema, configuredPolicy: true),
    },
    'src/main/java/group/zn/zero/prototype/ServiceCsvConfigRuntime.java':
        runtime
            .replaceAll('@RELOAD_RECORDS@', reload ? (nacos ? _sourceAwareRecords : _reloadRecords) : '')
            .replaceAll('@RELOAD_COMPONENTS@', reload
                ? ', boolean reload, String drainKey${nacos ? ', ServiceNacosCsvSnapshotSource.Selection nacos' : ''}'
                : '')
            .replaceAll('@RESULT_TYPE@', reload ? 'Prepared' : 'Map<String, Map<String, GameConfig>>')
            .replaceAll('@SELECTED@', reload ? '' : 'filter(spec -> !spec.remote()).')
            .replaceAll('@RELOAD_SOURCES@', reload ? 'var sources = new LinkedHashMap<String, Source>();\n        ' : '')
            .replaceAll('@SKIP_STARTUP@', reload ? 'if (!spec.reload() && remote.contains(spec.owner())) continue;\n            ' : '')
            .replaceAll('@REMOTE@', reload ? 'var remote = services.stream().filter(ServiceSpec::remote).map(ServiceSpec::id).collect(Collectors.toUnmodifiableSet());\n        ' : '')
            .replaceAll('@SOURCE@', reload ? '\n                if (spec.reload()) sources.put(spec.id(), new Source(spec.owner(), directory, policy, settings.number(spec.drainKey()), snapshot));' : '')
            .replaceAll('@RETURN@', reload ? 'new Prepared(Map.copyOf(snapshots), Map.copyOf(sources))' : 'Map.copyOf(snapshots)')
            .replaceFirst(
            '@SPECS@',
            modules
                .map((module) =>
                    'new Spec(${jsonEncode(module.spec.id)}, ${jsonEncode(module.spec.ownerRef)}, '
                    '${jsonEncode(module.materialKey)}, '
                    '${jsonEncode(module.propertyKey(CsvConfigModule.maxFileBytes))}, '
                    '${jsonEncode(module.propertyKey(CsvConfigModule.maxRows))}, '
                    '${jsonEncode(module.propertyKey(CsvConfigModule.maxCellBytes))}'
                    '${reload ? ', ${module.reload}, ${jsonEncode(module.propertyKey(CsvConfigModule.drainMillis))}' : ''}'
                    '${nacos ? ', ${_selectedNacos(module, containers)}' : ''})')
                .join(',\n        ')),
  };
}

String _selectedNacos(CsvConfigModulePlan module, ServiceContainerSettings? containers) {
  final source = module.nacosSource;
  if (source == null) return 'null';
  final selection = source.selection;
  final local = containers?.resources[source.backend.id];
  String? address;
  if (local != null) {
    final port = Uri.parse(selection.endpoint).port;
    final index = port - local.port;
    address = 'http://${local.serviceName(source.backend.id, index)}:${local.containerPort}';
  }
  final resolved = containerAddressExpression(selection.endpoint, address);
  final target = [selection.namespaceId, selection.groupName, selection.dataId]
      .map(jsonEncode).join(', ');
  return 'new ServiceNacosCsvSnapshotSource.Selection($resolved, $target, ${selection.timeoutMillis})';
}

const _reloadRecords = r'''    record Source(String owner, Path directory, ConfigCsvReadPolicy policy, int drainMillis, GameConfig initial) { }
    record Prepared(Map<String, Map<String, GameConfig>> snapshots, Map<String, Source> sources) { }
''';

const _sourceAwareRecords = r'''    record Source(String owner, int drainMillis, GameConfig initial, java.util.function.Supplier<GameConfig> loader) { }
    record Prepared(Map<String, Map<String, GameConfig>> snapshots, Map<String, Source> sources) { }
''';

const _fileLoad = r'''var directory = Path.of(settings.text(spec.materialKey()));
                if (!directory.isAbsolute()) throw new IllegalArgumentException();
                var policy = new ConfigCsvReadPolicy(settings.number(spec.bytesKey()), settings.number(spec.rowsKey()),
                        32, settings.number(spec.cellKey()), true);
                snapshot = GameConfig.load(directory, policy);@SOURCE@''';

const _sourceAwareLoad = r'''var policy = new ConfigCsvReadPolicy(settings.number(spec.bytesKey()), settings.number(spec.rowsKey()),
                        32, settings.number(spec.cellKey()), true);
                if (spec.nacos() != null) {
                    var remoteSource = new ServiceNacosCsvSnapshotSource(spec.nacos(), settings.text(spec.materialKey()), policy);
                    snapshot = remoteSource.loadAtStartup();
                    sources.put(spec.id(), new Source(spec.owner(), settings.number(spec.drainKey()),
                            snapshot, remoteSource::loadForRefresh));
                } else {
                    var directory = Path.of(settings.text(spec.materialKey()));
                    if (!directory.isAbsolute()) throw new IllegalArgumentException();
                    snapshot = GameConfig.load(directory, policy);
                    if (spec.reload()) sources.put(spec.id(), new Source(spec.owner(), settings.number(spec.drainKey()),
                            snapshot, () -> GameConfig.loadOnManagedIo(directory, policy)));
                }''';

const _runtime = r'''package group.zn.zero.prototype;

import group.zn.zero.hotupdate.config.ConfigCsvReadPolicy;
import group.zn.zero.prototype.config.GameConfig;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

/** Loads and validates every selected CSV package before any business factory. @author zn */
final class ServiceCsvConfigRuntime {
    private static final List<Spec> SPECS = List.of(
        @SPECS@);

    private record Spec(String id, String owner, String materialKey, String bytesKey, String rowsKey, String cellKey@RELOAD_COMPONENTS@) { }
@RELOAD_RECORDS@
    private ServiceCsvConfigRuntime() { }

    static @RESULT_TYPE@ prepare(final List<ServiceSpec> services, final ServiceSettings settings) {
        var selected = services.stream().@SELECTED@map(ServiceSpec::id)
                .collect(Collectors.toUnmodifiableSet());
        @REMOTE@@RELOAD_SOURCES@var snapshots = new LinkedHashMap<String, Map<String, GameConfig>>();
        for (var spec : SPECS) {
            if (!selected.contains(spec.owner())) continue;
            @SKIP_STARTUP@GameConfig snapshot;
            try {
                @LOAD@
            } catch (RuntimeException failure) {
                throw new IllegalArgumentException("invalid CSV startup configuration for " + spec.id());
            }
            snapshots.computeIfAbsent(spec.owner(), ignored -> new LinkedHashMap<>()).put(spec.id(), snapshot);
        }
        snapshots.replaceAll((owner, modules) -> Map.copyOf(modules));
        return @RETURN@;
    }
}
''';
