import 'package:prototype_domain/prototype_domain.dart';

/// 进程以稳定 ID 选择一个运行环境。部署节点仍独立决定监听冲突范围。
class ServiceProcessEnvironment {
  const ServiceProcessEnvironment._();

  static BlueprintObject? target(
      ArchitectureBlueprint architecture, Object? id) {
    if (id is! String || id.isEmpty) return null;
    final environment =
        architecture.environments.where((item) => item.id == id).singleOrNull;
    if (environment == null ||
        environment.kind != 'environment' ||
        environment.scope != ScopeKind.environment ||
        environment.scopeRef != null ||
        environment.refs.isNotEmpty ||
        environment.attributes.isNotEmpty ||
        architecture.allObjects.where((item) => item.id == id).length != 1) {
      return null;
    }
    return environment;
  }

  static BlueprintObject? forProcess(
    ArchitectureBlueprint architecture,
    BlueprintObject process,
  ) =>
      isSimpleServiceProcess(process)
          ? target(
              architecture, process.attributes[serviceProcessEnvironmentField])
          : null;

  static BlueprintDocument assign(
    BlueprintDocument blueprint,
    String processId,
    String? environmentId, {
    required BlueprintDocument base,
  }) {
    if (!identical(blueprint, base)) {
      throw const FormatException('设计已变化，请重新选择运行环境。');
    }
    if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion) {
      throw const FormatException('请先接受 schema 2.0.0 升级。');
    }
    final architecture = blueprint.architecture;
    final process = architecture.deployments
        .where((item) => item.id == processId)
        .singleOrNull;
    if (process == null ||
        !isSimpleServiceProcess(process) ||
        architecture.allObjects.where((item) => item.id == processId).length !=
            1) {
      throw const FormatException('请选择唯一的运行进程。');
    }
    if (environmentId != null && target(architecture, environmentId) == null) {
      throw const FormatException('请选择唯一且配置已接通的运行环境。');
    }
    final attributes = {...process.attributes};
    if (environmentId == null) {
      if (!attributes.containsKey(serviceProcessEnvironmentField))
        return blueprint;
      attributes.remove(serviceProcessEnvironmentField);
    } else {
      if (attributes[serviceProcessEnvironmentField] == environmentId)
        return blueprint;
      attributes[serviceProcessEnvironmentField] = environmentId;
    }
    final json = blueprint.toJson();
    (json['architecture'] as Map)['deployments'] = [
      for (final existing in architecture.deployments)
        (existing.id == processId
                ? process.copyWith(attributes: attributes)
                : existing)
            .toJson(),
    ];
    return BlueprintDocument.fromJson(json);
  }
}
