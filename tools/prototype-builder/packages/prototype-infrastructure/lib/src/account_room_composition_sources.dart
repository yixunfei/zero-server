import 'repository_source_snapshot.dart';

/// 账号/房间组合共用闭包：房间、认证、PostgreSQL/Redis/Mongo、监控与受管执行域。
///
/// `zero-monitor` 与 `zero-log` 已在 `mongoGameRepositoryModules` 中；
/// 监控与 GameConfig 的受管加载重载均引用 runtime bootstrap 类型。
const accountRoomMonitorModules = [
  ...mongoGameRepositoryModules,
  RepositoryModule('zero-runtime', ['zero-core']),
  RepositoryModule('zero-runtime-bootstrap', ['zero-runtime']),
];

/// 含启动 CSV 配置的组合闭包：追加 zero-hot-update 及其 CSV 依赖。
const accountRoomConfigMonitorModules = [
  ...accountRoomMonitorModules,
  RepositoryModule('zero-hot-update', [
    'zero-core',
    'zero-log'
  ], externalDependencies: [
    RepositoryDependency(
        'org.apache.commons', 'commons-csv', '1.14.1', 'commons.csv.version'),
  ]),
];

/// 组合实际选入快照的模块；只选真正生成代码引用的入口。
List<String> accountRoomCompositionSelection(
        {required bool config, bool monitoring = true}) =>
    [
      'zero-room',
      'zero-auth-redis',
      'zero-data-postgresql',
      'zero-game-persistence',
      'zero-data-mongo',
      if (monitoring) 'zero-monitor',
      if (config || monitoring) 'zero-runtime-bootstrap',
      if (config) 'zero-hot-update',
    ];
