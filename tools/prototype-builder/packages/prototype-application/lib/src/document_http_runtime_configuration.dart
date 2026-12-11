import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'startup_configuration.dart';

/// 唯一HTTP入口没有虚构服务ID；使用同一解析器的项目级模式。
class DocumentHttpRuntimeConfiguration {
  final StartupConfiguration configuration;
  DocumentHttpRuntimeConfiguration(this.configuration);
  Map<String, EffectiveRuntimeParameter> get values => configuration.values;
  List<Diagnostic> get diagnostics => configuration.diagnostics;
  bool get valid => !diagnostics.any((d) => d.blocking);

  factory DocumentHttpRuntimeConfiguration.resolve(
      BlueprintDocument blueprint) {
    final resolved = const StartupConfigurationResolver().resolve(
        blueprint, null, documentHttpRuntimeParameters,
        prefix: 'runtime.documentHttp.', diagnosticCode: 'HTTP-CONFIG-01');
    return DocumentHttpRuntimeConfiguration(
        StartupConfiguration(resolved.values, [
      ...resolved.diagnostics,
      if ((resolved.values['runtime.documentHttp.transportTimeoutMillis']!.value
              as int) <
          (resolved.values['runtime.documentHttp.executionTimeoutMillis']!.value
              as int))
        const Diagnostic(
            code: 'HTTP-CONFIG-02',
            severity: DiagnosticSeverity.error,
            path: 'configuration.runtime.documentHttp.transportTimeoutMillis',
            explanation: 'HTTP输入与响应阶段期限不能小于文档执行响应期限。',
            blocking: true),
    ]));
  }

  String toProperties() {
    if (!valid) throw StateError('invalid HTTP runtime configuration');
    return '${[
      for (final p in documentHttpRuntimeParameters)
        '${p.path}=${values[p.path]!.value}'
    ].join('\n')}\n';
  }

  /// 计划保存最终数字和来源，不能将未知/冲突值伪装成有效默认。
  List<ConfigValue> toConfigValues(String projectId) {
    if (!valid) throw StateError('invalid HTTP runtime configuration');
    return [
      for (final p in documentHttpRuntimeParameters)
        ConfigValue(
            path: p.path,
            type: p.type,
            value: values[p.path]!.value,
            unit: p.unit,
            scope: ScopeKind.project,
            scopeRef: projectId,
            source: values[p.path]!.source,
            sourceChain: values[p.path]!.sourceChain,
            allowOverride: false),
    ];
  }
}
