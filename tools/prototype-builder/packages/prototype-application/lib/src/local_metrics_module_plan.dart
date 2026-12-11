import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'local_service_module_configuration.dart';
import 'service_configuration.dart';
import 'service_metric_observation_plan.dart';

/// One metric registry with an independent owner and retention budget.
class LocalMetricsModulePlan {
  static const diagnosticCode = 'MODULE-LOCAL-METRICS-01';

  final ModuleInstanceSpec spec;
  final Map<String, EffectiveServiceParameter> configuration;
  final ServiceMetricObservationPlan? observation;

  LocalMetricsModulePlan._(
      this.spec, Map<String, EffectiveServiceParameter> values, this.observation)
      : configuration = Map.unmodifiable(values);

  String propertyKey(String path) => '${spec.id}.$path';
  EffectiveServiceParameter get sampleCapacity =>
      configuration[LocalMetricsModule.capacityPath]!;

  Map<String, Object> toJson() => {
        'id': spec.id,
        'ownerRef': spec.ownerRef,
        'definitionRef': spec.definitionRef,
        'providerRef': spec.providerRef,
        'configuration': {
          LocalMetricsModule.capacityPath: {
            ...sampleCapacity.toJson(),
            'property': propertyKey(LocalMetricsModule.capacityPath),
            'phase': 'startup',
            'consumer': 'ServiceLocalMetricsRuntime',
          },
        },
      };

  static LocalMetricsModulePlan? resolve(
      BlueprintDocument blueprint,
      ModuleInstanceSpec spec,
      ServiceConfiguration? inherited,
      List<Diagnostic> diagnostics, {
      ServiceMetricObservationPlan? observation,
    }) {
    final values = resolveLocalServiceModuleConfiguration(
        blueprint, spec, inherited, LocalMetricsModule.fields,
        (field, message) => diagnostics.add(Diagnostic(
            code: diagnosticCode,
            path: 'architecture.moduleInstances.${spec.id}.$field',
            relatedIds: [spec.id, spec.ownerRef],
            severity: DiagnosticSeverity.error,
            explanation: message,
            blocking: true)),
        label: '本地指标',
        allowPorts: observation != null,
        portMessage: '本地指标注册表由当前职责借用。跨职责导出需要显式的独立契约。');
    return values == null ? null : LocalMetricsModulePlan._(spec, values, observation);
  }
}
