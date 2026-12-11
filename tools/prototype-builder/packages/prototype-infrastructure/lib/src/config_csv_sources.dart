import 'foundation_sources.dart';

/// CSV 启动读取闭包；monitor 仅为 log 的源码依赖，不启动采样或 HTTP。
const configCsvRepositoryModules = [
  foundationCore,
  foundationMonitor,
  foundationLog,
  foundationConfig,
  foundationRuntime,
  foundationBootstrap,
];
