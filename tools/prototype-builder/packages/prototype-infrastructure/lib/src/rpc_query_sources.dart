import 'repository_source_snapshot.dart';
import 'foundation_sources.dart';

/// RPC 只读 profile 的生产源码闭包；不复制 Nacos 或测试依赖。
const rpcQueryRepositoryModules = [
  foundationMonitor,
  foundationLog,
  RepositoryModule('zero-core', []),
  RepositoryModule('zero-actor', ['zero-core']),
  RepositoryModule('zero-protocol', ['zero-core']),
  RepositoryModule('zero-security', ['zero-core']),
  ...kafkaRpcRepositoryModules,
  RepositoryModule('zero-runtime', ['zero-core']),
  RepositoryModule('zero-runtime-bootstrap', ['zero-runtime']),
  RepositoryModule('zero-rpc-query',
      ['zero-rpc-kafka', 'zero-runtime-bootstrap', 'zero-log']),
];
