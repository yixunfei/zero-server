import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'service_process_environment.dart';

/// 进程与所属环境提供网络启动值，每个网络职责独立持有运行预算。
class ServiceProcessNetworkBudget {
  static const maxConnections = 'runtime.network.maxConnections';
  static const paths = {
    maxConnections,
    'runtime.network.maxInflight',
    'runtime.network.drainMillis',
  };
  static final parameters = Map<String, ServiceRuntimeParameter>.unmodifiable({
    for (final parameter in serviceRuntimeParameters)
      if (paths.contains(parameter.path)) parameter.path: parameter,
  });

  static bool isDeclaration(ConfigValue value,
          {ScopeKind scope = ScopeKind.deployment}) =>
      value.scope == scope && paths.contains(value.path);

  static bool isEnvironmentDeclaration(ConfigValue value) =>
      isDeclaration(value, scope: ScopeKind.environment);

  /// 只有唯一、显式且一致的职责放置才能消费进程覆盖。
  static String? processFor(ArchitectureBlueprint architecture, String roleId) =>
      processOfRole(architecture, roleId)?.id;

  static BlueprintObject? processOfRole(
      ArchitectureBlueprint architecture, String roleId) {
    final process = architecture.deployments
        .where((item) => deploymentReferencesRole(item, roleId))
        .singleOrNull;
    if (process == null ||
        !isSimpleServiceProcess(process) ||
        architecture.allObjects.where((item) => item.id == process.id).length !=
            1) {
      return null;
    }
    final refs = process.attributes['roleRefs'];
    if (refs is! List ||
        !refs.contains(roleId) ||
        refs.toSet().length != refs.length ||
        !refs.every((id) => id is String) ||
        (process.refs.isNotEmpty &&
            (process.refs.length != refs.length ||
                !process.refs.toSet().containsAll(refs)))) {
      return null;
    }
    return process;
  }

  static String? environmentFor(ArchitectureBlueprint architecture, String roleId) {
    final process = processOfRole(architecture, roleId);
    if (process == null) return null;
    return ServiceProcessEnvironment.forProcess(architecture, process)?.id;
  }

  /// 返回会消费此配置目标的网络职责，顺序沿用蓝图。
  static List<BlueprintObject> consumers(
      BlueprintDocument blueprint, String targetId,
      {ScopeKind scope = ScopeKind.deployment}) {
    final architecture = blueprint.architecture;
    if (scope == ScopeKind.environment) {
      if (ServiceProcessEnvironment.target(architecture, targetId) == null) {
        return [];
      }
      return [
        for (final role in architecture.roles)
          if (role.attributes['runtimeLocation'] == ServiceRuntimeLocation.server.name &&
              environmentFor(architecture, role.id) == targetId)
            role,
      ];
    }
    final process = architecture.deployments
        .where((item) => item.id == targetId)
        .singleOrNull;
    final refs = process?.attributes['roleRefs'];
    if (refs is! List) return [];
    final ids = refs.whereType<String>().toSet();
    return [
      for (final role in architecture.roles)
        if (ids.contains(role.id) &&
            role.attributes['runtimeLocation'] ==
                ServiceRuntimeLocation.server.name &&
            processFor(architecture, role.id) == targetId)
          role,
    ];
  }

  /// 原子替换预算。空映射清除声明，也可用于修复已失效的作用域引用。
  static BlueprintDocument apply(
    BlueprintDocument blueprint,
    String targetId,
    Map<String, ({int value, bool allowOverride})> values, {
    required BlueprintDocument base,
    ScopeKind scope = ScopeKind.deployment,
  }) {
    if (!identical(blueprint, base)) {
      throw const FormatException('设计已变化，请重新打开网络预算。');
    }
    if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion) {
      throw const FormatException('请先接受 schema 2.0.0 升级。');
    }
    if (scope != ScopeKind.deployment && scope != ScopeKind.environment) {
      throw const FormatException('网络预算编辑仅支持进程和环境作用域。');
    }
    if (values.isNotEmpty && consumers(blueprint, targetId, scope: scope).isEmpty) {
      throw const FormatException('请选择至少包含一个已明确放置的网络职责的配置目标。');
    }
    final existing = blueprint.configuration
        .where((value) => isDeclaration(value, scope: scope) && value.scopeRef == targetId)
        .toList();
    final replacement = <ConfigValue>[];
    for (final entry in values.entries) {
      final parameter = parameters[entry.key];
      if (parameter == null) throw const FormatException('未知网络预算字段。');
      if (!parameter.accepts(entry.value.value)) {
        throw FormatException(
            '${parameter.label}需要${parameter.valueDescription}。');
      }
      final previous =
          existing.where((item) => item.path == entry.key).singleOrNull;
      if (previous != null &&
          previous.value == entry.value.value &&
          previous.type == parameter.type &&
          previous.unit == parameter.unit &&
          !previous.sensitive &&
          previous.changeMode == 'startup' &&
          previous.allowOverride == entry.value.allowOverride) {
        replacement.add(previous);
        continue;
      }
      replacement.add(ConfigValue(
        path: parameter.path,
        type: parameter.type,
        value: entry.value.value,
        unit: parameter.unit,
        source: scope == ScopeKind.environment
            ? 'service.environment-network-budget'
            : 'service.process-network-budget',
        scope: scope,
        scopeRef: targetId,
        allowOverride: entry.value.allowOverride,
      ));
    }
    if (existing.length == replacement.length &&
        replacement.every(existing.contains)) {
      return blueprint;
    }
    return BlueprintDocument.fromJson({
      ...blueprint.toJson(),
      'configuration': [
        for (final value in blueprint.configuration)
          if (!existing.contains(value)) value.toJson(),
        for (final value in replacement) value.toJson(),
      ],
    });
  }
}
