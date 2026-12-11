import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'local_service_module_configuration.dart';
import 'service_configuration.dart';
import 'service_log_export_plan.dart';

/// A bounded local diagnostic history owned by one service.
class LocalLogModulePlan {
  static const diagnosticCode = 'MODULE-LOCAL-LOG-01';

  final ModuleInstanceSpec spec;
  final Map<String, EffectiveServiceParameter> configuration;
  final ServiceLogExportPlan? logExport;

  LocalLogModulePlan._(
      this.spec, Map<String, EffectiveServiceParameter> values, this.logExport)
      : configuration = Map.unmodifiable(values);

  String propertyKey(String path) => '${spec.id}.$path';
  EffectiveServiceParameter get recordCapacity =>
      configuration[LocalLogModule.capacityPath]!;

  Map<String, Object> toJson() => {
        'id': spec.id,
        'ownerRef': spec.ownerRef,
        'definitionRef': spec.definitionRef,
        'providerRef': spec.providerRef,
        'configuration': {
          LocalLogModule.capacityPath: {
            ...recordCapacity.toJson(),
            'property': propertyKey(LocalLogModule.capacityPath),
            'phase': 'startup',
            'consumer': 'ServiceLocalLogRuntime',
          },
        },
      };

  static LocalLogModulePlan? resolve(
      BlueprintDocument blueprint,
      ModuleInstanceSpec spec,
      ServiceConfiguration? inherited,
      List<Diagnostic> diagnostics, {
      ServiceLogExportPlan? logExport,
    }) {
    final values = resolveLocalServiceModuleConfiguration(
        blueprint, spec, inherited, LocalLogModule.fields,
        (field, message) => diagnostics.add(Diagnostic(
            code: diagnosticCode,
            path: 'architecture.moduleInstances.${spec.id}.$field',
            relatedIds: [spec.id, spec.ownerRef],
            severity: DiagnosticSeverity.error,
            explanation: message,
            blocking: true)),
        label: '本地日志',
        allowPorts: logExport != null,
        portMessage: '本地日志由当前职责借用。跨职责传输需要显式的独立契约。');
    return values == null ? null : LocalLogModulePlan._(spec, values, logExport);
  }
}
