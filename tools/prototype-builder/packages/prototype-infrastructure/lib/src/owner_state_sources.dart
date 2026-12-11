import 'repository_source_snapshot.dart';
import 'rpc_query_sources.dart';

/// 精确 owner 组合的可审查生产源码；静态组合不选取 Nacos 闭包。
const ownerStateRepositoryModules = [
  ...rpcQueryRepositoryModules,
  ...ownershipRepositoryModules,
  RepositoryModule('zero-ownership-prototype', [
    'zero-ownership-rpc',
    'zero-ownership-postgresql',
    'zero-rpc-kafka',
    'zero-runtime-bootstrap'
  ]),
  ...discoveryRepositoryModules,
  RepositoryModule('zero-rpc-discovery', ['zero-rpc', 'zero-discovery']),
  RepositoryModule('zero-ownership-nacos', [
    'zero-ownership-prototype',
    'zero-rpc-discovery',
    'zero-discovery-nacos'
  ]),
];
