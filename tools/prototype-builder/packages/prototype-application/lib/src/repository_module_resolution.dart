import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_dependency.dart';
import 'service_configuration.dart';

typedef ResolvedRepositoryModule<T> = ({
  BlueprintObject backend,
  ArchitecturePortLink link,
  T target,
  Map<String, EffectiveServiceParameter> configuration,
});

/// Shared validation for a service's repository and its explicit provider port.
ResolvedRepositoryModule<T>? resolveRepositoryModule<T extends Object>(
  BlueprintDocument blueprint,
  ModuleInstanceSpec spec,
  ServiceConfiguration? inherited,
  List<Diagnostic> diagnostics, {
  required String diagnosticCode,
  required ArchitectureDependency dependency,
  required PortResourceBinding binding,
  required Map<String, ServiceRuntimeParameter> fields,
  required T? Function(BlueprintObject?) readTarget,
  required String invalidTargetMessage,
}) {
  final graph = blueprint.architecture;
  final start = diagnostics.length;
  final label = '${dependency.label} Repository 模块';
  void reject(String field, String message, [List<String> ids = const []]) =>
      diagnostics.add(Diagnostic(
          code: diagnosticCode,
          path: 'architecture.moduleInstances.${spec.id}.$field',
          relatedIds: [spec.id, spec.ownerRef, ...ids],
          severity: DiagnosticSeverity.error,
          explanation: message,
          blocking: true));

  if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion ||
      spec.id == blueprint.project.id ||
      graph.moduleInstances.where((module) => module.id == spec.id).length !=
          1 ||
      graph.allObjects.any((object) => object.id == spec.id) ||
      graph.ports.any((port) => port.id == spec.id)) {
    reject('id', '${label}需要唯一稳定 ID 及 schema 2.0.0。');
  }
  if (inherited == null ||
      graph.roles.where((role) => role.id == spec.ownerRef).length != 1) {
    reject('ownerRef', '${label}需要唯一的有效服务 owner。');
  }
  for (final entry in spec.configuration.entries) {
    final field = fields[entry.key];
    if (field == null || !field.accepts(entry.value)) {
      reject('configuration.${entry.key}',
          field == null ? '未知 ${label}参数。' : '需要${field.valueDescription}。');
    } else if (blueprint.configuration.any((value) =>
        value.path == entry.key &&
        !value.allowOverride &&
        (value.scope == ScopeKind.project ||
            (value.scope == ScopeKind.role &&
                value.scopeRef == spec.ownerRef)))) {
      reject('configuration.${entry.key}', '上级配置禁止覆盖。');
    }
  }
  if (start != diagnostics.length || inherited == null) return null;

  final ports = {for (final port in graph.ports) port.id: port};
  final links = graph.links
      .map(ArchitecturePortLink.read)
      .whereType<ArchitecturePortLink>()
      .where((link) =>
          link.resourceBinding == binding &&
          ports[link.sourcePortRef]?.ownerRef == spec.id)
      .toList();
  if (links.length != 1) {
    reject('portRefs', '${label}需要一条显式后端关系。',
        links.map((link) => link.object.id).toList());
    return null;
  }
  final link = links.single;
  final backends = graph.components
      .where((object) => object.id == ports[link.targetPortRef]?.ownerRef)
      .toList();
  final backend = backends.length == 1 ? backends.single : null;
  final target = readTarget(backend);
  if (backend == null ||
      backend.kind != 'component' ||
      ArchitectureDependency.read(backend) != dependency ||
      backend.attributes['runtime'] != 'external' ||
      target == null ||
      !spec.portRefs.contains(link.sourcePortRef) ||
      validateArchitecturePorts(blueprint).any((issue) =>
          issue.blocking && issue.relatedIds.contains(link.object.id))) {
    reject('portRefs', invalidTargetMessage,
        [link.object.id, if (backend != null) backend.id]);
    return null;
  }
  return (
    backend: backend,
    link: link,
    target: target,
    configuration: {
      for (final key in fields.keys)
        key: inherited.values[key]!.forModule(spec),
    }
  );
}
