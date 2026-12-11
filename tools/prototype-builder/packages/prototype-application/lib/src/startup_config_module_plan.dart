import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'local_service_module_configuration.dart';
import 'service_configuration.dart';

/// An immutable configuration file snapshot owned by a selected service.
class StartupConfigModulePlan {
  static const diagnosticCode = 'MODULE-STARTUP-CONFIG-01';

  final ModuleInstanceSpec spec;
  final Map<String, EffectiveServiceParameter> configuration;

  StartupConfigModulePlan._(this.spec, Map<String, EffectiveServiceParameter> values)
      : configuration = Map.unmodifiable(values);

  String propertyKey(String path) => '${spec.id}.$path';
  String get materialKey => '${spec.id}.config.propertiesFile';

  Map<String, Object> toJson() => {
        'id': spec.id,
        'ownerRef': spec.ownerRef,
        'definitionRef': spec.definitionRef,
        'providerRef': spec.providerRef,
        'materialKey': materialKey,
        'configuration': {
          for (final entry in configuration.entries)
            entry.key: {
              ...entry.value.toJson(),
              'property': propertyKey(entry.key),
              'phase': 'startup',
              'consumer': 'ServiceStartupConfigRuntime',
            },
        },
      };

  static StartupConfigModulePlan? resolve(BlueprintDocument blueprint,
      ModuleInstanceSpec spec, ServiceConfiguration? inherited, List<Diagnostic> diagnostics) {
    final values = resolveLocalServiceModuleConfiguration(
        blueprint, spec, inherited, StartupConfigModule.fields,
        (field, message) => diagnostics.add(Diagnostic(code: diagnosticCode,
            path: 'architecture.moduleInstances.${spec.id}.$field', relatedIds: [spec.id, spec.ownerRef],
            severity: DiagnosticSeverity.error, explanation: message, blocking: true)),
        label: '启动配置', portMessage: '启动配置通过当前职责借用。端口关系需要单独的运行契约。');
    return values == null ? null : StartupConfigModulePlan._(spec, values);
  }
}
