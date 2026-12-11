import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'local_service_module_configuration.dart';
import 'service_configuration.dart';

/// 一个本地职责拥有的 Actor 执行域预算，不取得执行器或调度器。
class LocalActorModulePlan {
  static const diagnosticCode = 'MODULE-LOCAL-ACTOR-01';

  final ModuleInstanceSpec spec;
  final Map<String, EffectiveServiceParameter> configuration;

  LocalActorModulePlan._(
      this.spec, Map<String, EffectiveServiceParameter> values)
      : configuration = Map.unmodifiable(values);

  String propertyKey(String path) => '${spec.id}.$path';

  Map<String, Object> toJson() => {
        'id': spec.id,
        'ownerRef': spec.ownerRef,
        'definitionRef': spec.definitionRef,
        'providerRef': spec.providerRef,
        'configuration': {
          for (final entry in configuration.entries)
            entry.key: {
              ...entry.value.toJson(),
              'property': propertyKey(entry.key),
              'phase': 'startup',
              'consumer': 'ServiceLocalActorRuntime',
            },
        },
      };

  static LocalActorModulePlan? resolve(
      BlueprintDocument blueprint,
      ModuleInstanceSpec spec,
      ServiceConfiguration? inherited,
      List<Diagnostic> diagnostics) {
    void reject(String field, String message) => diagnostics.add(Diagnostic(
        code: diagnosticCode,
        path: 'architecture.moduleInstances.${spec.id}.$field',
        relatedIds: [spec.id, spec.ownerRef],
        severity: DiagnosticSeverity.error,
        explanation: message,
        blocking: true));

    final values = resolveLocalServiceModuleConfiguration(
        blueprint, spec, inherited, LocalActorModule.fields, reject,
        label: '本地 Actor', portMessage: '本地 Actor 执行域通过当前职责借用。端口关系需要单独的运行契约。');
    if (values == null) return null;
    const lane = '${LocalActorModule.prefix}maxPendingPerLane';
    const total = '${LocalActorModule.prefix}maxPendingTotal';
    if ((values[lane]!.value as int) > (values[total]!.value as int)) {
      reject('configuration.$lane', '单 Lane 未完成上限需要小于或等于执行域未完成上限。');
      return null;
    }
    return LocalActorModulePlan._(spec, values);
  }
}
