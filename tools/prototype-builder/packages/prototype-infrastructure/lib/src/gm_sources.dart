import 'repository_source_snapshot.dart';
import 'foundation_sources.dart';

/// 本机 GM 组合根所需的完整 Java 源码闭包；不包含 Kafka、数据库或部署插件。
const gmMaintenanceRepositoryModules = [
  foundationCore,
  RepositoryModule('zero-protocol', ['zero-core']),
  ...networkRuntimeRepositoryModules,
  foundationMonitor,
  foundationLog,
  RepositoryModule('zero-gm', ['zero-core', 'zero-log']),
  RepositoryModule('zero-gm-rest', [
    'zero-gm',
    'zero-net'
  ], externalDependencies: [
    RepositoryDependency(
        'com.google.code.gson', 'gson', '2.13.2', 'gson.version'),
  ]),
];
