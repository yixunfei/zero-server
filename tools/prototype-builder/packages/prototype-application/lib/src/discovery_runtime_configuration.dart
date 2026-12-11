import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'startup_configuration.dart';

/// 项目默认与服务覆盖共用启动解析；调用方必须确认该服务实际装配发现客户端。
class DiscoveryRuntimeConfiguration {
  final StartupConfiguration configuration;
  DiscoveryRuntimeConfiguration(this.configuration);
  Map<String, EffectiveRuntimeParameter> get values => configuration.values;
  List<Diagnostic> get diagnostics => configuration.diagnostics;
  bool get valid => !diagnostics.any((d) => d.blocking);

  factory DiscoveryRuntimeConfiguration.resolve(
      BlueprintDocument blueprint, String serviceId) {
    final resolved = const StartupConfigurationResolver().resolve(
        blueprint, serviceId, discoveryRuntimeParameters,
        prefix: 'runtime.discovery.', diagnosticCode: 'DISCOVERY-CONFIG-01');
    return DiscoveryRuntimeConfiguration(StartupConfiguration(resolved.values, [
      ...resolved.diagnostics,
      if (!blueprint.architecture.roles.any((r) => r.id == serviceId))
        Diagnostic(
            code: 'DISCOVERY-CONFIG-02',
            severity: DiagnosticSeverity.error,
            path: 'architecture.roles.$serviceId',
            relatedIds: [serviceId],
            explanation: '发现参数没有已存在的服务承担，不能推测应用位置。',
            blocking: true),
    ]));
  }

  /// 完整classpath快照，Java在创建SDK和其他provider前严格读取。
  String toProperties() {
    if (!valid) throw StateError('invalid discovery runtime configuration');
    return '${[
      for (final p in discoveryRuntimeParameters)
        '${p.path}=${values[p.path]!.value}'
    ].join('\n')}\n';
  }

  Map<String, num> applyToContractBudget(Map<String, num> defaults) => {
        ...defaults,
        if (valid) ...{
          'discoveryRequestTimeoutMillis':
              values['runtime.discovery.requestTimeoutMillis']!.value as int,
          'discoveryNotificationCapacity':
              values['runtime.discovery.notificationCapacity']!.value as int,
          'discoveryRequestRetries': 0,
        },
      };

  Map<String, dynamic> toJson() => {
        for (final entry in values.entries) entry.key: entry.value.toJson(),
      };
}
