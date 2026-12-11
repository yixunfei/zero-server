import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'service_configuration.dart';

/// Resolves startup configuration for a process-local module borrowed by its owner.
Map<String, EffectiveServiceParameter>? resolveLocalServiceModuleConfiguration(
  BlueprintDocument blueprint,
  ModuleInstanceSpec spec,
  ServiceConfiguration? inherited,
  Map<String, ServiceRuntimeParameter> fields,
  void Function(String field, String message) reject, {
  required String label,
  required String portMessage,
  bool localRoleOnly = false,
  bool allowPorts = false,
}) {
  final graph = blueprint.architecture;
  var valid = true;
  void issue(String field, String message) {
    valid = false;
    reject(field, message);
  }

  if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion ||
      spec.id == blueprint.project.id ||
      graph.allObjects.any((object) => object.id == spec.id) ||
      graph.ports.any((port) => port.id == spec.id) ||
      graph.moduleInstances.where((module) => module.id == spec.id).length !=
          1) {
    issue('id', '${label}模块需要唯一稳定 ID 及 schema 2.0.0。');
  }
  final owners = graph.roles.where((role) => role.id == spec.ownerRef).toList();
  final owner = inherited != null && owners.length == 1
      ? ServiceDesign.read(owners.single)
      : null;
  if (owner == null || (localRoleOnly && owner.remote)) {
    final location = localRoleOnly ? '本地职责' : '服务';
    issue('ownerRef', '${label}模块需要唯一、已声明的$location。');
  }
  if (!allowPorts && spec.portRefs.isNotEmpty) issue('portRefs', portMessage);
  for (final entry in spec.configuration.entries) {
    final field = fields[entry.key];
    if (field == null || !field.accepts(entry.value)) {
      issue('configuration.${entry.key}',
          field == null ? '未知${label}模块参数。' : '需要${field.valueDescription}。');
    } else if (blueprint.configuration.any((value) =>
        value.path == entry.key &&
        !value.allowOverride &&
        (value.scope == ScopeKind.project ||
            (value.scope == ScopeKind.role &&
                value.scopeRef == spec.ownerRef)))) {
      issue('configuration.${entry.key}', '上级配置禁止覆盖。');
    }
  }
  if (!valid || inherited == null) return null;
  return {
    for (final key in fields.keys) key: inherited.values[key]!.forModule(spec)
  };
}
