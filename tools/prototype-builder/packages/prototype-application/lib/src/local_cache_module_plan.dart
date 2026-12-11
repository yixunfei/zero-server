import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'service_configuration.dart';

/// 实际装配入口。每个实例使用自己的启动键及有效值来源。
class LocalCacheModulePlan {
  final ModuleInstanceSpec spec;
  final Map<String, EffectiveServiceParameter> configuration;

  LocalCacheModulePlan(this.spec, Map<String, EffectiveServiceParameter> values)
      : configuration = Map.unmodifiable(values);

  String propertyKey(String path) => '${spec.id}.$path';

  Map<String, dynamic> toJson() => {
        'id': spec.id,
        'name': spec.name,
        'definitionRef': spec.definitionRef,
        'providerRef': spec.providerRef,
        'ownerRef': spec.ownerRef,
        'portRefs': spec.portRefs,
        'configuration': {
          for (final entry in configuration.entries)
            entry.key: {
              ...entry.value.toJson(),
              'property': propertyKey(entry.key),
              'phase': LocalCacheModule.phase,
              'consumer': LocalCacheModule.consumer,
            },
        },
      };

  static LocalCacheModulePlan? resolve(
    BlueprintDocument blueprint,
    ModuleInstanceSpec spec,
    ServiceConfiguration? ownerConfiguration,
    List<Diagnostic> diagnostics,
  ) {
    final start = diagnostics.length;
    void issue(String field, String message) => diagnostics.add(Diagnostic(
          code: 'MODULE-CACHE-01',
          severity: DiagnosticSeverity.error,
          path: 'architecture.moduleInstances.${spec.id}.$field',
          relatedIds: [spec.id, spec.ownerRef],
          explanation: message,
          blocking: true,
        ));
    if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion) {
      issue('id', '模块实例需要 schema 2.0.0。');
    }
    if (!ModuleInstanceSpec.isValidId(spec.id) ||
        spec.name.trim().isEmpty ||
        spec.id == blueprint.project.id ||
        blueprint.architecture.allObjects
            .any((object) => object.id == spec.id) ||
        blueprint.architecture.ports.any((port) => port.id == spec.id) ||
        blueprint.architecture.moduleInstances
                .where((m) => m.id == spec.id)
                .length !=
            1) {
      issue('id', '模块需要非空名称和不与其他对象冲突的稳定标识。');
    }
    if (ownerConfiguration == null ||
        blueprint.architecture.roles
                .where((role) => role.id == spec.ownerRef)
                .length !=
            1) {
      issue('ownerRef', '模块需要唯一、已声明职责的服务作为 owner。');
    }
    if (spec.definitionRef != LocalCacheModule.definitionRef ||
        spec.providerRef != LocalCacheModule.providerRef) {
      issue('providerRef', '所选模块类型或 provider 尚未接入运行装配。');
    }
    for (final entry in spec.configuration.entries) {
      final field = LocalCacheModule.fields[entry.key];
      if (field == null || !field.accepts(entry.value)) {
        issue('configuration.${entry.key}',
            field == null ? '未知模块启动参数。' : '需要${field.valueDescription}。');
      } else if (blueprint.configuration.any((value) =>
          value.path == entry.key &&
          !value.allowOverride &&
          (value.scope == ScopeKind.project ||
              (value.scope == ScopeKind.role &&
                  value.scopeRef == spec.ownerRef)))) {
        issue('configuration.${entry.key}', '上级配置禁止覆盖。');
      }
    }
    if (start != diagnostics.length || ownerConfiguration == null) return null;
    return LocalCacheModulePlan(spec, {
      for (final field in LocalCacheModule.fields.values)
        field.path: ownerConfiguration.values[field.path]!.forModule(spec),
    });
  }
}

/// 将设计端口关系解析到一个已装配的缓存实例。资源仍由原职责持有。
class LocalCacheAccessPlan {
  static const diagnosticCode = 'ARCH-CACHE-ACCESS-01';
  final ArchitecturePortLink link;
  final LocalCacheModulePlan module;

  const LocalCacheAccessPlan._(this.link, this.module);

  String get id => link.object.id;
  String get owner => module.spec.ownerRef;

  Map<String, Object> toJson() => {
        'id': id,
        'sourcePortRef': link.sourcePortRef,
        'targetPortRef': link.targetPortRef,
        'ownerRef': owner,
        'targetModuleRef': module.spec.id,
        'binding': PortResourceBinding.localCache.name,
        'providerRef': module.spec.providerRef,
        'consumer': 'ServiceResources.localCacheForLink',
        'properties':
            module.configuration.keys.map(module.propertyKey).toList(),
      };

  static Iterable<LocalCacheAccessPlan> resolve(
    BlueprintDocument blueprint,
    List<LocalCacheModulePlan> modules,
    List<Diagnostic> diagnostics,
  ) sync* {
    final graph = blueprint.architecture;
    final candidates = graph.links.where((object) =>
        ArchitecturePortLink.isDeclared(object) &&
        object.attributes.containsKey(PortResourceBinding.field));
    if (candidates.isEmpty ||
        blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion) return;
    final invalid = {
      for (final issue in validateArchitecturePorts(blueprint))
        if (issue.relatedIds.isNotEmpty) issue.relatedIds.first,
    };
    final ports = {for (final port in graph.ports) port.id: port};
    final caches = {for (final module in modules) module.spec.id: module};
    for (final object in candidates) {
      final link = ArchitecturePortLink.read(object);
      if (link == null ||
          link.resourceBinding != PortResourceBinding.localCache ||
          invalid.contains(object.id) ||
          invalid.contains(link.sourcePortRef) ||
          invalid.contains(link.targetPortRef)) continue;
      final source = ports[link.sourcePortRef]!;
      final target = ports[link.targetPortRef]!;
      final module = caches[target.ownerRef];
      if (module != null &&
          !invalid.contains(module.spec.id) &&
          source.ownerRef == module.spec.ownerRef) {
        yield LocalCacheAccessPlan._(link, module);
      } else {
        diagnostics.add(Diagnostic(
          code: diagnosticCode,
          path: 'architecture.links.${object.id}.${PortResourceBinding.field}',
          relatedIds: [
            object.id,
            source.id,
            target.id,
            source.ownerRef,
            target.ownerRef
          ],
          severity: DiagnosticSeverity.error,
          explanation: module == null
              ? '本地缓存借用需要由已装配的缓存实例提供端口。'
              : '本地缓存借用需要职责自身的消费端口及归属该职责的有效缓存提供端口。',
          blocking: true,
        ));
      }
    }
  }
}
