import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'generation_default_scheme.dart';

/// 最终启动值与实际覆盖链；展示名称不参与蓝图引用。
class EffectiveRuntimeParameter {
  final RuntimeParameterDefinition<Object> parameter;
  final Object value;
  final String source;
  final List<String> sourceChain;
  final bool allowsOverride;
  const EffectiveRuntimeParameter(
      this.parameter, this.value, this.source, this.sourceChain,
      {this.allowsOverride = true});

  Map<String, dynamic> toJson() => {
        'value': value,
        'type': parameter.type,
        'unit': parameter.unit,
        'source': source,
        'sourceChain': sourceChain,
      };
}

class StartupConfiguration {
  final Map<String, EffectiveRuntimeParameter> values;
  final List<Diagnostic> diagnostics;
  StartupConfiguration(Map<String, EffectiveRuntimeParameter> values,
      Iterable<Diagnostic> diagnostics)
      : values = Map.unmodifiable(values),
        diagnostics = List.unmodifiable(diagnostics);
}

/// 项目默认、可选进程默认、职责及环境覆盖的启动解析规则。
/// 未取得任何provider或磁盘资源。
class StartupConfigurationResolver {
  const StartupConfigurationResolver();

  StartupConfiguration resolve(
    BlueprintDocument blueprint,
    String? serviceId,
    Iterable<RuntimeParameterDefinition<Object>> definitions, {
    required String prefix,
    required String diagnosticCode,
    Set<String>? selectedPaths,
    ({String? id, Set<String> paths})? deployment,
    ({String? id, Set<String> paths})? environment,
  }) {
    final diagnostics = <Diagnostic>[];
    final byPath = {for (final p in definitions) p.path: p};
    GenerationDefaultScheme? defaults;
    try {
      defaults = GenerationDefaultScheme.read(blueprint);
    } on FormatException {
      // 组合准入统一报告损坏的快照；其余字段仍可编辑及审查。
    }
    final project = <String, ConfigValue>{};
    final process = <String, ConfigValue>{};
    final specific = <String, ConfigValue>{};
    final environmentValues = <String, ConfigValue>{};
    void issue(String path, String message) => diagnostics.add(Diagnostic(
        code: diagnosticCode,
        severity: DiagnosticSeverity.error,
        path: 'configuration.$path',
        relatedIds: [if (serviceId != null) serviceId],
        explanation: message,
        blocking: true));
    for (final value in blueprint.configuration) {
      if (!value.path.startsWith(prefix)) continue;
      final isDeployment = value.scope == ScopeKind.deployment &&
          deployment?.paths.contains(value.path) == true;
      if (isDeployment &&
          (deployment!.id == null || value.scopeRef != deployment.id)) {
        continue;
      }
      final isEnvironment = value.scope == ScopeKind.environment &&
          environment?.paths.contains(value.path) == true;
      if (isEnvironment &&
          (environment!.id == null || value.scopeRef != environment.id)) {
        continue;
      }
      final isRole = serviceId != null &&
          value.scope == ScopeKind.role &&
          blueprint.architecture.roles.any((r) => r.id == value.scopeRef);
      if (isRole && value.scopeRef != serviceId) continue;
      final definition = byPath[value.path];
      if (definition == null) {
        issue(value.path, '未知运行参数，不能只写入蓝图而被运行时忽略。');
        continue;
      }
      final isProject = value.scope == ScopeKind.project &&
          (value.scopeRef == null || value.scopeRef == blueprint.project.id);
      if (!isProject && !isRole && !isDeployment && !isEnvironment) {
        issue(
            value.path,
            serviceId == null
                ? '${definition.label}只能应用到整个工程，不支持服务或数据域覆盖。'
                : '${definition.label}只能应用到项目或一个已存在的服务。');
        continue;
      }
      if (value.type != definition.type ||
          !definition.accepts(value.value) ||
          value.unit != definition.unit ||
          value.sensitive ||
          value.changeMode != 'startup') {
        issue(
            value.path, '${definition.label}需要${definition.valueDescription}。');
        continue;
      }
      final target = isProject
          ? project
          : isDeployment
              ? process
              : isEnvironment
                  ? environmentValues
                  : specific;
      if (target.containsKey(value.path)) {
        issue(value.path, '${definition.label}在同一配置位置重复声明，请保留唯一值。');
      } else {
        target[value.path] = value;
      }
    }
    final values = <String, EffectiveRuntimeParameter>{};
    for (final definition in definitions) {
      if (selectedPaths != null && !selectedPaths.contains(definition.path))
        continue;
      final global = project[definition.path];
      final placed = process[definition.path];
      final local = specific[definition.path];
      final inEnvironment = environmentValues[definition.path];
      if (global != null &&
          (placed != null || local != null || inEnvironment != null) &&
          !global.allowOverride) {
        issue(definition.path, switch ((placed != null, local != null)) {
          (true, _) => '${definition.label}的项目值禁止进程覆盖。',
          (false, true) => '${definition.label}的项目值禁止覆盖，请先显式允许服务覆盖。',
          _ => '${definition.label}的项目值禁止环境覆盖。',
        });
      }
      if (placed != null && (local != null || inEnvironment != null) &&
          !placed.allowOverride) {
        issue(definition.path, local != null
            ? '${definition.label}的进程值禁止职责覆盖。'
            : '${definition.label}的进程值禁止环境覆盖。');
      }
      if (local != null && inEnvironment != null && !local.allowOverride) {
        issue(definition.path, '${definition.label}的职责值禁止环境覆盖。');
      }
      final chosen = inEnvironment ?? local ?? placed ?? global;
      final inherited = defaults?.values[definition.path];
      final chain = [
        GenerationDefaultScheme.catalogSource,
        if (inherited?.source case final source?
            when source != GenerationDefaultScheme.catalogSource) source,
        if (global != null) 'project:${blueprint.project.id}:${global.source}',
        if (placed != null) 'deployment:${deployment!.id}:${placed.source}',
        if (local != null) 'role:$serviceId:${local.source}',
        if (inEnvironment != null)
          'environment:${environment!.id}:${inEnvironment.source}',
      ];
      values[definition.path] = EffectiveRuntimeParameter(
          definition,
          chosen?.value as Object? ?? inherited?.value ?? definition.defaultValue,
          chain.last,
          List.unmodifiable(chain),
          allowsOverride: global?.allowOverride != false &&
              placed?.allowOverride != false &&
              local?.allowOverride != false &&
              inEnvironment?.allowOverride != false);
    }
    return StartupConfiguration(values, diagnostics);
  }
}
