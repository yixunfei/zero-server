import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_dependency.dart';
import 'local_service_module_configuration.dart';
import 'service_configuration.dart';

typedef NacosCsvSnapshotPlan = ({
  ArchitecturePortLink link,
  BlueprintObject backend,
  NacosCsvSnapshotSelection selection,
});

/// An immutable snapshot of an explicitly declared CSV schema, borrowed by its owner.
class CsvConfigModulePlan {
  static const diagnosticCode = 'MODULE-CSV-CONFIG-01';

  final ModuleInstanceSpec spec;
  final Map<String, EffectiveServiceParameter> configuration;
  final NacosCsvSnapshotPlan? nacosSource;

  CsvConfigModulePlan._(
      this.spec, Map<String, EffectiveServiceParameter> values, this.nacosSource)
      : configuration = Map.unmodifiable(values);

  String propertyKey(String path) => '${spec.id}.$path';
  String get materialKey => nacosSource == null
      ? '${spec.id}.config.csvDirectory'
      : '${spec.id}.config.nacosTokenFile';
  bool get reload => spec.providerRef == CsvConfigModule.reloadProviderRef;

  Map<String, Object> toJson() => {
        'id': spec.id,
        'ownerRef': spec.ownerRef,
        'definitionRef': spec.definitionRef,
        'providerRef': spec.providerRef,
        'materialKey': materialKey,
        if (nacosSource case final source?)
          'nacosSource': {
            ...source.selection.toJson(),
            'backendRef': source.backend.id,
            'linkRef': source.link.object.id,
            'configurationSource': 'architecture.links.${source.link.object.id}.attributes.resourceBinding.snapshot',
            'runtimeConsumer': 'ServiceNacosCsvSnapshotSource',
          },
        if (reload) 'reload': {
          'scope': 'owner',
          'publish': 'atomicPackage',
          'maxInFlight': 1,
          'revision': 'processLocal',
        },
        'configuration': {
          for (final entry in configuration.entries)
            entry.key: {
              ...entry.value.toJson(),
              'property': propertyKey(entry.key),
              'phase': 'startup',
              'consumer': reload && entry.key == CsvConfigModule.drainMillis
                  ? 'ServiceCsvReloadRuntime'
                  : 'ServiceCsvConfigRuntime',
            },
        },
      };

  static CsvConfigModulePlan? resolve(
      BlueprintDocument blueprint,
      ModuleInstanceSpec spec,
      ServiceConfiguration? inherited,
      List<Diagnostic> diagnostics) {
    final reload = spec.providerRef == CsvConfigModule.reloadProviderRef;
    void reject(String field, String message) => diagnostics.add(Diagnostic(
            code: diagnosticCode,
            path: 'architecture.moduleInstances.${spec.id}.$field',
            relatedIds: [spec.id, spec.ownerRef],
            severity: DiagnosticSeverity.error,
            explanation: message,
            blocking: true));
    final values = resolveLocalServiceModuleConfiguration(
        blueprint, spec, inherited,
        reload ? CsvConfigModule.reloadFields : CsvConfigModule.fields, reject,
        label: reload ? 'CSV 热重载' : 'CSV 启动表',
        localRoleOnly: !reload,
        allowPorts: reload,
        portMessage: 'CSV 启动快照由当前职责借用。共享与传输需要显式的独立契约。');
    if (values == null) return null;
    if (spec.portRefs.isEmpty) return CsvConfigModulePlan._(spec, values, null);
    final source = _nacosSource(blueprint, spec);
    if (source == null) {
      reject('portRefs', 'CSV 热重载需要唯一的消费端口及明确的外部 Nacos 配置来源。');
      return null;
    }
    return CsvConfigModulePlan._(spec, values, source);
  }

  static NacosCsvSnapshotPlan? _nacosSource(BlueprintDocument blueprint, ModuleInstanceSpec spec) {
    if (spec.portRefs.length != 1) return null;
    final architecture = blueprint.architecture;
    final sourceId = spec.portRefs.single;
    final source = architecture.ports.where((port) => port.id == sourceId).singleOrNull;
    if (source?.ownerRef != spec.id || source?.direction != PortDirection.consume) return null;
    final link = architecture.links.map(ArchitecturePortLink.read).whereType<ArchitecturePortLink>()
        .where((link) => link.sourcePortRef == sourceId && link.nacosCsvSnapshot != null).singleOrNull;
    if (link == null || validateArchitecturePorts(blueprint).any((issue) =>
        issue.blocking && issue.relatedIds.contains(link.object.id))) return null;
    final target = architecture.ports.where((port) => port.id == link.targetPortRef).singleOrNull;
    final backend = architecture.components.where((node) => node.id == target?.ownerRef).singleOrNull;
    if (backend == null || backend.attributes['runtime'] != 'external' ||
        ArchitectureDependency.read(backend) != ArchitectureDependency.nacos) return null;
    return (link: link, backend: backend, selection: link.nacosCsvSnapshot!);
  }
}
