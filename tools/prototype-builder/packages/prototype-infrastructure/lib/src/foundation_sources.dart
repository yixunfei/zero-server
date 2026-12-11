import 'repository_source_snapshot.dart';

/// 配置和监控共用的已审查模块声明；源码存在不表示取得运行时资源。
const foundationCore = RepositoryModule('zero-core', []);
const foundationMonitor = RepositoryModule('zero-monitor', ['zero-core']);
const foundationLog =
    RepositoryModule('zero-log', ['zero-core', 'zero-monitor']);
const foundationConfig = RepositoryModule('zero-hot-update', [
  'zero-core',
  'zero-log'
], externalDependencies: [
  RepositoryDependency(
      'org.apache.commons', 'commons-csv', '1.14.1', 'commons.csv.version'),
]);
const foundationRuntime = RepositoryModule('zero-runtime', ['zero-core']);
const foundationBootstrap =
    RepositoryModule('zero-runtime-bootstrap', ['zero-runtime']);
