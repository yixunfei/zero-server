import 'service_runtime_parameters.dart';

/// UTF-8 properties startup snapshot with per-module read budgets.
class StartupConfigModule {
  static const definitionRef = 'configuration.properties';
  static const providerRef = 'zero-core.properties-snapshot';
  static const moduleId = 'zero-core';
  static const prefix = 'runtime.configuration.properties.';

  static const fields = <String, ServiceRuntimeParameter>{
    '${prefix}maxFileBytes': ServiceRuntimeParameter(
        '${prefix}maxFileBytes', '配置文件大小上限', '约束实际读取的 UTF-8 文件字节数。',
        '字节', 65536, 1, 1048576, 'startupConfig'),
    '${prefix}maxEntries': ServiceRuntimeParameter(
        '${prefix}maxEntries', '配置条目上限', '约束发布到该职责快照中的配置键数量。',
        '条', 256, 1, 4096, 'startupConfig'),
  };

  static bool matches(String definition, String provider) =>
      definition == definitionRef && provider == providerRef;
}
