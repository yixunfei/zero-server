/// 玩法的主要执行位置；与服务器进程数和是否联网相互独立。
enum GameplayLocation {
  local('用户本地', '主要玩法在用户设备执行，在线能力按需由远端提供。'),
  server('服务器', '主要玩法由服务器执行并维护权威状态。'),
  none('没有游戏玩法', '提供数据、通知等业务接口，无需游戏房间。');

  const GameplayLocation(this.label, this.description);
  final String label;
  final String description;
}

/// 状态总体边界；具体数据域仍需独立指定状态负责人。
enum StateBoundary {
  local('本地持有', '状态仅在用户设备持有。'),
  remote('远端权威', '服务器持有权威状态，客户端可保存可丢弃的副本。'),
  split('按数据分别归属', '本地玩法状态与远端权威状态分别管理。');

  const StateBoundary(this.label, this.description);
  final String label;
  final String description;
}

/// 部署描述进程及物理边界，不推导玩法、房间或网络需求。
enum ServerDeployment {
  none('不需要服务器', '仅运行本地模块或演示，不生成远端服务。'),
  singleProcess('一个服务进程', '服务职责放在同一进程；可以部署在一台服务器。'),
  singleMachine('一台机器上的多个进程', '职责拆成多个进程，仍部署在同一台机器。'),
  multipleNodes('多台机器', '跨节点部署；需审查通信、状态归属与失败策略。');

  const ServerDeployment(this.label, this.description);
  final String label;
  final String description;
}

/// 用户可独立选择的在线辅助能力。这里只定义需求，不能据此声称已接通。
enum OnlineCapability {
  chat('聊天', '频道消息；频道与游戏房间相互独立。'),
  statePush('状态推送', '订阅权威状态，断线后重新同步快照。'),
  friends('好友关系', '按用户身份管理最小关系数据。'),
  ranking('排行', '查询排行榜，更新须经过服务端规则。'),
  worldBoss('世界 Boss 验证', '本地战斗、远端验证结果和维护权威状态，无需玩家彼此可见。'),
  userData('用户数据', '按身份和权限访问用户数据，不默认启用外部数据库。');

  const OnlineCapability(this.label, this.description);
  final String label;
  final String description;
}

/// 需求阶段的独立运行维度，持久化于 extensions.runtimeBoundary。
///
/// 旧蓝图未声明时保持“尚未指定”，不从房间、profile 或单进程猜测。
/// 值为设计输入；实际运行能力由共享准入与装配结果判断。
class RuntimeBoundary {
  static const extensionKey = 'runtimeBoundary';
  final GameplayLocation gameplay;
  final StateBoundary state;
  final bool networkRequired;
  final bool playersMutuallyVisible;
  final bool roomRequired;
  final ServerDeployment deployment;
  final Set<OnlineCapability> onlineCapabilities;

  RuntimeBoundary({
    required this.gameplay,
    required this.state,
    required this.networkRequired,
    required this.playersMutuallyVisible,
    required this.roomRequired,
    required this.deployment,
    Iterable<OnlineCapability> onlineCapabilities = const [],
  }) : onlineCapabilities = Set.unmodifiable(onlineCapabilities);

  factory RuntimeBoundary.localOnline() => RuntimeBoundary(
        gameplay: GameplayLocation.local,
        state: StateBoundary.split,
        networkRequired: true,
        playersMutuallyVisible: false,
        roomRequired: false,
        deployment: ServerDeployment.singleProcess,
      );

  factory RuntimeBoundary.offline() => RuntimeBoundary(
        gameplay: GameplayLocation.local,
        state: StateBoundary.local,
        networkRequired: false,
        playersMutuallyVisible: false,
        roomRequired: false,
        deployment: ServerDeployment.none,
      );

  /// 简单在线服务起点，主要玩法由调用方另行决定。
  factory RuntimeBoundary.serverOnly() =>
      RuntimeBoundary.localOnline().copyWith(
        gameplay: GameplayLocation.none,
        state: StateBoundary.remote,
      );

  RuntimeBoundary copyWith({
    GameplayLocation? gameplay,
    StateBoundary? state,
    bool? networkRequired,
    bool? playersMutuallyVisible,
    bool? roomRequired,
    ServerDeployment? deployment,
    Iterable<OnlineCapability>? onlineCapabilities,
  }) =>
      RuntimeBoundary(
        gameplay: gameplay ?? this.gameplay,
        state: state ?? this.state,
        networkRequired: networkRequired ?? this.networkRequired,
        playersMutuallyVisible:
            playersMutuallyVisible ?? this.playersMutuallyVisible,
        roomRequired: roomRequired ?? this.roomRequired,
        deployment: deployment ?? this.deployment,
        onlineCapabilities: onlineCapabilities ?? this.onlineCapabilities,
      );

  Map<String, dynamic> toJson() => {
        'gameplay': gameplay.name,
        'state': state.name,
        'networkRequired': networkRequired,
        'playersMutuallyVisible': playersMutuallyVisible,
        'roomRequired': roomRequired,
        'deployment': deployment.name,
        'onlineCapabilities': [
          for (final capability in OnlineCapability.values)
            if (onlineCapabilities.contains(capability)) capability.name,
        ],
      };

  static RuntimeBoundary? read(Map<String, dynamic> extensions) {
    if (!extensions.containsKey(extensionKey)) return null;
    final input = extensions[extensionKey];
    if (input is! Map) throw const FormatException('运行边界必须是对象。');
    const keys = {
      'gameplay',
      'state',
      'networkRequired',
      'playersMutuallyVisible',
      'roomRequired',
      'deployment',
      'onlineCapabilities',
    };
    if (input.keys.any((key) => !keys.contains(key)) ||
        keys.any((key) => !input.containsKey(key))) {
      throw const FormatException('运行边界字段不完整或包含未知字段，请检查设计版本。');
    }
    final capabilities = input['onlineCapabilities'];
    if (capabilities is! List ||
        capabilities.toSet().length != capabilities.length) {
      throw const FormatException('在线能力必须是无重复的列表。');
    }
    return RuntimeBoundary(
      gameplay: _enum(GameplayLocation.values, input['gameplay'], '玩法执行位置'),
      state: _enum(StateBoundary.values, input['state'], '状态归属'),
      networkRequired: _bool(input, 'networkRequired'),
      playersMutuallyVisible: _bool(input, 'playersMutuallyVisible'),
      roomRequired: _bool(input, 'roomRequired'),
      deployment: _enum(ServerDeployment.values, input['deployment'], '服务器部署'),
      onlineCapabilities: capabilities.map(
        (value) => _enum(OnlineCapability.values, value, '在线能力'),
      ),
    );
  }

  static T _enum<T extends Enum>(List<T> values, Object? input, String label) {
    for (final value in values) {
      if (value.name == input) return value;
    }
    // 不回显未知值，导入内容可能包含秘密或任意用户载荷。
    throw FormatException('$label 缺失或未知，请检查设计版本。');
  }

  static bool _bool(Map input, String field) {
    final value = input[field];
    if (value is bool) return value;
    throw const FormatException('运行边界开关必须明确为是或否。');
  }
}
