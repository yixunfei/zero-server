import 'service_runtime_parameters.dart';

/// Bounded, service-owned in-memory metrics history.
class LocalMetricsModule {
  static const definitionRef = 'observability.metrics';
  static const providerRef = 'zero-monitor.in-memory-registry';
  static const moduleId = 'zero-monitor';
  static const prefix = 'runtime.observability.metrics.';
  static const capacityPath = '${prefix}sampleCapacity';

  static const fields = <String, ServiceRuntimeParameter>{
    capacityPath: ServiceRuntimeParameter(capacityPath, '指标样本保留容量',
        '历史达到上限时淘汰最早的样本。', '条', 256, 1, 4096, 'localMetrics'),
  };

  static bool matches(String definition, String provider) =>
      definition == definitionRef && provider == providerRef;
}
