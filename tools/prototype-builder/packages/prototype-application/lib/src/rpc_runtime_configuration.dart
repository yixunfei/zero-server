import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'startup_configuration.dart';

/// RPC参数的实际调用方传入服务ID；不把profile名称当配置作用域。
class RpcRuntimeConfiguration {
  final StartupConfiguration configuration;
  RpcRuntimeConfiguration(this.configuration);
  Map<String, EffectiveRuntimeParameter> get values => configuration.values;
  List<Diagnostic> get diagnostics => configuration.diagnostics;
  bool get valid => !diagnostics.any((d) => d.blocking);

  factory RpcRuntimeConfiguration.resolve(
      BlueprintDocument blueprint, String serviceId) {
    final base = const StartupConfigurationResolver().resolve(
        blueprint, serviceId, rpcRuntimeParameters,
        prefix: 'runtime.rpc.', diagnosticCode: 'RPC-CONFIG-01');
    final resolved = StartupConfiguration(base.values, [
      ...base.diagnostics,
      for (final suffix in ['startupTimeoutMillis', 'deliveryTimeoutMillis'])
        if ((base.values['runtime.rpc.connection.$suffix']!.value as int) <
            (base.values['runtime.rpc.connection.brokerRequestTimeoutMillis']!
                .value as int))
          Diagnostic(
              code: 'RPC-CONFIG-05',
              severity: DiagnosticSeverity.error,
              path: 'configuration.runtime.rpc.connection.$suffix',
              relatedIds: [serviceId],
              explanation:
                  '${base.values['runtime.rpc.connection.$suffix']!.parameter.label}不能小于消息服务单次请求上限。',
              blocking: true),
      if ((base.values['runtime.rpc.retry.maxBackoffMillis']!.value as int) <
          (base.values['runtime.rpc.retry.initialBackoffMillis']!.value as int))
        Diagnostic(
            code: 'RPC-CONFIG-04',
            severity: DiagnosticSeverity.error,
            path: 'configuration.runtime.rpc.retry.maxBackoffMillis',
            relatedIds: [serviceId],
            explanation: '重试等待上限不能小于首次重试等待；请调整这两个值。',
            blocking: true),
    ]);
    if (blueprint.architecture.roles.any((r) => r.id == serviceId)) {
      return RpcRuntimeConfiguration(resolved);
    }
    return RpcRuntimeConfiguration(StartupConfiguration(resolved.values, [
      ...resolved.diagnostics,
      Diagnostic(
          code: 'RPC-CONFIG-02',
          severity: DiagnosticSeverity.error,
          path: 'architecture.roles.$serviceId',
          relatedIds: [serviceId],
          explanation: '远程调用参数没有已存在的服务承担，不能推测作用对象。',
          blocking: true),
    ]));
  }

  /// 完整有效快照供Java严格读取；秘密与自由文本永远不进入此文件。
  String toProperties() {
    if (!valid) throw StateError('invalid RPC runtime configuration');
    return '${[
      for (final p in rpcRuntimeParameters) '${p.path}=${values[p.path]!.value}'
    ].join('\n')}\n';
  }

  /// 既有契约保留稳定预算标识，但计划中的运行数字必须来自有效快照。
  /// 网络组合的handlerInflight属于网络执行器，不能被RPC额度覆盖。
  /// 无效设计移除不可确认的运行预算，诊断由调用方同时加入计划。
  Map<String, num> applyToContractBudget(Map<String, num> defaults) {
    final budget = Map<String, num>.of(defaults);
    final hasNetworkHandler = defaults.containsKey('rpcPending');
    final runtimeAliases = {
      'deadlineMs',
      'pending',
      'rpcPending',
      if (!hasNetworkHandler) 'handlerInflight',
    };
    if (!valid) {
      for (final key in runtimeAliases) {
        budget.remove(key);
      }
      return budget;
    }
    int number(String key) => values['runtime.rpc.$key']!.value as int;
    for (final key in runtimeAliases) {
      if (budget.containsKey(key)) {
        budget[key] = key == 'deadlineMs'
            ? number('requestTimeoutMillis')
            : number('maxInflight');
      }
    }
    budget.addAll({
      'rpcRequestTimeoutMillis': number('requestTimeoutMillis'),
      'rpcCallerInflight': number('maxInflight'),
      'rpcProviderInflight': number('maxInflight'),
      'rpcDrainMillis': number('drainMillis'),
      'rpcCloseMillis': number('closeMillis'),
      for (final p in rpcConnectionParameters)
        p.path: values[p.path]!.value as int,
      if (values['runtime.rpc.retry.enabled']!.value == true) ...{
        'rpcRetryMaxAttempts': number('retry.maxAttempts'),
        'rpcRetryAttemptTimeoutMillis': number('retry.attemptTimeoutMillis'),
        'rpcRetryInitialBackoffMillis': number('retry.initialBackoffMillis'),
        'rpcRetryMaxBackoffMillis': number('retry.maxBackoffMillis'),
        'rpcRetryJitterPercent': number('retry.jitterPercent'),
      },
      if (values['runtime.rpc.trace.enabled']!.value == true) ...{
        'traceSamplePerMille': number('trace.samplePerMille'),
        'traceActiveInflight': number('trace.maxInflight'),
        'traceExportInflight': number('trace.maxInflight'),
        'traceRetainedSpans': number('trace.retainedSpans'),
      },
    });
    return budget;
  }

  /// 固定需求契约保留默认单次语义，实际装配必须报告显式策略。
  Map<String, String> applyToFailurePolicy(Map<String, String> defaults) => {
        ...defaults,
        if (valid && values['runtime.rpc.retry.enabled']!.value == true) ...{
          'timeout': 'total-deadline-bounded-safe-retry',
          'recovery': 'explicit-idempotent-transient-retry',
          'unknownResult': 'attempt-summary-preserves-unknown-outcomes',
        },
      };

  Map<String, dynamic> toJson() => {
        for (final entry in values.entries) entry.key: entry.value.toJson(),
      };
}

/// 当前只消费RPC启动参数的组合根使用此完整准入，防止静默忽略其他配置。
/// 可组合服务可直接使用解析器，并由各能力共同检查配置消费情况。
List<Diagnostic> rpcOnlyConfigurationDiagnostics(
        BlueprintDocument blueprint, String serviceId) =>
    List.unmodifiable([
      for (final value in blueprint.configuration)
        if (!value.path.startsWith('runtime.rpc.'))
          Diagnostic(
              code: 'RPC-CONFIG-03',
              severity: DiagnosticSeverity.error,
              path: 'configuration.${value.path}',
              relatedIds: [serviceId],
              explanation: '当前远程调用组合没有消费这项配置；请移除或选择实际支持该配置的能力。',
              blocking: true),
      ...RpcRuntimeConfiguration.resolve(blueprint, serviceId).diagnostics,
    ]);
