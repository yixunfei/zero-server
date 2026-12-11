import 'service_runtime_parameters.dart';

/// Service-owned diagnostic history fed through the framework log pipeline.
class LocalLogModule {
  static const definitionRef = 'observability.log';
  static const providerRef = 'zero-log.in-memory-pipeline';
  static const moduleId = 'zero-log';
  static const prefix = 'runtime.observability.log.';
  static const capacityPath = '${prefix}recordCapacity';

  static const fields = <String, ServiceRuntimeParameter>{
    capacityPath: ServiceRuntimeParameter(capacityPath, '日志记录保留容量',
        '历史达到上限时淘汰最早的记录。', '条', 128, 1, 1024, 'localLog'),
  };

  static bool matches(String definition, String provider) =>
      definition == definitionRef && provider == providerRef;
}
