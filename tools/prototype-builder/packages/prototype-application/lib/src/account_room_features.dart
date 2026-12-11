/// 基础账号/房间组合，不创建配置加载或监控资源。
const accountRoomCoreProfileId = 'account-room-core-v1';

/// 只追加启动 CSV 房间规则的组合。
const accountRoomConfigProfileId = 'account-room-config-v1';

/// 只追加本机 JVM 监控的组合。
const accountRoomMonitorProfileId = 'account-room-monitor-v1';

/// 同时追加启动配置与本机 JVM 监控的组合。
const accountRoomConfigMonitorProfileId = 'account-room-config-monitor-v1';

/// 已审查组合的交付标识；不表示任意能力都可混装。
const accountRoomCompositionProfileIds = {
  accountRoomCoreProfileId,
  accountRoomConfigProfileId,
  accountRoomMonitorProfileId,
  accountRoomConfigMonitorProfileId,
};

/// 两项独立能力的不可变选择；应用、来源与生成共用，不持有 IO 或运行资源。
class AccountRoomFeatures {
  /// 是否从启动 CSV 读取房间规则。
  final bool config;

  /// 是否创建游戏进程的 JVM 监控与接入计数。
  final bool monitoring;

  /// 保存已明确选择的能力；纯计算、线程间无共享可变状态。
  const AccountRoomFeatures({required this.config, required this.monitoring});

  /// 交付预览读取已审查标识；未知标识抛出 ArgumentError，不猜测默认组合。
  factory AccountRoomFeatures.fromProfile(String profileId) =>
      switch (profileId) {
        accountRoomCoreProfileId =>
          const AccountRoomFeatures(config: false, monitoring: false),
        accountRoomConfigProfileId =>
          const AccountRoomFeatures(config: true, monitoring: false),
        accountRoomMonitorProfileId =>
          const AccountRoomFeatures(config: false, monitoring: true),
        accountRoomConfigMonitorProfileId =>
          const AccountRoomFeatures(config: true, monitoring: true),
        _ => throw ArgumentError.value(profileId, 'profileId', '未知账号/房间组合'),
      };

  /// 从能力集合确定唯一交付标识；不从标识反推或忽略蓝图内容。
  String get profileId => monitoring
      ? (config
          ? accountRoomConfigMonitorProfileId
          : accountRoomMonitorProfileId)
      : (config ? accountRoomConfigProfileId : accountRoomCoreProfileId);
}
