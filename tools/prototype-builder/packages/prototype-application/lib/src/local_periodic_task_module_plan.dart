import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'local_service_module_configuration.dart';
import 'service_configuration.dart';

/// 一个职责可显式绑定的本地维护任务。
class LocalPeriodicTaskModulePlan {
  static const diagnosticCode = 'MODULE-LOCAL-PERIODIC-TASK-01';

  final ModuleInstanceSpec spec;
  final Map<String, EffectiveServiceParameter> configuration;
  bool get quartz => spec.providerRef == LocalPeriodicTaskModule.quartzProviderRef;

  LocalPeriodicTaskModulePlan._(
      this.spec, Map<String, EffectiveServiceParameter> values)
      : configuration = Map.unmodifiable(values);

  String propertyKey(String path) => '${spec.id}.$path';

  Map<String, Object> toJson() => {
        'id': spec.id,
        'ownerRef': spec.ownerRef,
        'definitionRef': spec.definitionRef,
        'providerRef': spec.providerRef,
        if (quartz) ...{
          'schedule': 'UTC',
          'store': 'RAMJobStore',
          'misfire': 'skip',
        },
        'configuration': {
          for (final entry in configuration.entries)
            entry.key: {
              ...entry.value.toJson(),
              'property': propertyKey(entry.key),
              'phase': 'startup',
              'consumer': quartz ? 'ServiceQuartzTask' : 'ServiceLocalPeriodicTaskRuntime',
            },
        },
      };

  static LocalPeriodicTaskModulePlan? resolve(
      BlueprintDocument blueprint,
      ModuleInstanceSpec spec,
      ServiceConfiguration? inherited,
      List<Diagnostic> diagnostics) {
    final quartz = spec.providerRef == LocalPeriodicTaskModule.quartzProviderRef;
    void reject(String field, String message) => diagnostics.add(Diagnostic(
        code: diagnosticCode,
        path: 'architecture.moduleInstances.${spec.id}.$field',
        relatedIds: [spec.id, spec.ownerRef],
        severity: DiagnosticSeverity.error,
        explanation: message,
        blocking: true));
    final values = resolveLocalServiceModuleConfiguration(
        blueprint,
        spec,
        inherited,
        quartz ? LocalPeriodicTaskModule.quartzFields : LocalPeriodicTaskModule.fields,
        reject,
        label: quartz ? 'Quartz 调度' : '周期维护任务',
        localRoleOnly: !quartz,
        portMessage: '周期维护动作通过当前职责绑定。端口关系需要单独的运行契约。');
    if (values == null) return null;
    if (quartz && ['hour', 'minute', 'second'].every((unit) =>
        values['${LocalPeriodicTaskModule.quartzPrefix}$unit']!.value == -1)) {
      reject('configuration', 'Quartz 调度至少需要固定一个 UTC 时间字段。');
      return null;
    }
    return LocalPeriodicTaskModulePlan._(spec, values);
  }
}
