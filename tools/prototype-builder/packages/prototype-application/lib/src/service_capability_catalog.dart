/// 业务能力目录：用户按业务目标和行为约束选择能力，工具再派生角色、放置、
/// 执行域、数据 owner、消息契约、链路和验收。
///
/// 本文件只有数据和说明，不含生成逻辑；派生在
/// `architecture_capability_derivation.dart` 中完成。能力不绑定服务器定位：
/// 同一个能力可以放在中心、独立核心节点或边缘，变化的是放置和链路。
library;

/// 一个消息族的业务契约说明。
///
/// 语义、交付、顺序、幂等和重试 owner 属于消息，不属于链路；链路只负责
/// 传输、发现、连接池、TLS、限流和断路。
class ServiceCapabilityMessage {
  /// 消息族 ID，例如 `UserCommand`；生成对象 ID 为 `message.<id>`。
  final String id;

  /// 用户可读名称。
  final String name;

  /// 业务语义：command / event / query / broadcast / snapshot。
  final String semantic;

  /// 交付保证：at-least-once / at-most-once / exactly-once。
  final String delivery;

  /// 顺序键；为空表示不要求跨消息顺序。
  final String? orderingKey;

  /// 幂等键；为空表示消费端不做业务幂等。
  final String? idempotencyKey;

  /// 命令/查询的期限，超时进入未知结果。
  final int deadlineMs;

  /// 唯一重试 owner：producer / consumer / none。
  final String retryOwner;

  /// 是否声明死信与人工补偿。
  final bool dlq;

  /// 流程关系与技术细节：谁产生、谁消费、失败后会发生什么。
  final String detail;

  const ServiceCapabilityMessage({
    required this.id,
    required this.name,
    required this.semantic,
    required this.delivery,
    this.orderingKey,
    this.idempotencyKey,
    this.deadlineMs = 3000,
    this.retryOwner = 'producer',
    this.dlq = true,
    required this.detail,
  });
}

/// 一项业务能力：业务结果、适用场景、流程关系、技术细节和派生结果。
class ServiceCapability {
  /// 稳定能力键，例如 `global.userActor`。
  final String id;

  /// 界面分组：中心与全局、对局、协调、接入与治理。
  final String group;

  /// 用户可读名称。
  final String label;

  /// 一句话业务结果。
  final String summary;

  /// 适用场景：什么业务问题会需要它。
  final String scenario;

  /// 流程关系：从入口到状态 owner 的调用与消息顺序。
  final String flow;

  /// 技术细节；界面在选中该能力后展开，避免选项列表本身过长。
  final List<String> details;

  /// 未绑定运行时的部分；设计级能力不等于已实现运行时。
  final String runtimeGap;

  /// 派生角色 ID。
  final String roleId;

  /// 派生角色名称。
  final String roleName;

  /// 角色原型：statefulActor / coordinator / readModel / scheduler / adapter。
  final String archetype;

  /// 角色职责摘要。
  final List<String> responsibilities;

  /// 执行模型显示值；必须能匹配目录 `EXEC.MODEL` 候选。
  final String executionModel;

  /// 执行域显示值；必须能匹配目录 `EXEC.DOMAIN` 候选。
  final String executionDomainLabel;

  /// 执行模型键：singleThreadMailbox / workerPool / eventLoop / scheduler。
  final String executionModelKey;

  /// 分片键；为空表示不分片。
  final String shardKey;

  /// mailbox 策略：persistent / memory。
  final String mailbox;

  /// 状态后端：snapshotLog / eventLog / database / cache。
  final String stateBacking;

  /// 背压策略。
  final String backpressure;

  /// 隔离旧实例的方式。
  final String fencing;

  /// 派生数据域 ID；为空表示该能力不拥有状态。
  final String? dataId;

  /// 派生数据域名称。
  final String dataName;

  /// 状态所有权模式；必须能匹配目录 `ROLE.OWNER` 候选。
  final String stateOwnerMode;

  /// 持久化时的存储候选。
  final String store;

  /// 持久化时的缓存候选。
  final String cache;

  /// 持久化时的写入策略。
  final String write;

  /// 持久化时的恢复策略。
  final String recovery;

  /// 数据区域作用域：`regional` 表示每个区域各自写入，`global` 表示只有
  /// 一个写区域。没有数据域的能力忽略该字段。
  final String regionScope;

  /// 放置目标：center / game / login / gateway / admin / roomOwner。
  final String placement;

  /// 该能力产生的消息族。
  final List<ServiceCapabilityMessage> messages;

  /// 必须成立的不变量；进入验收断言。
  final List<String> assertions;

  /// 依赖不可用时的失败语义。
  final String failure;

  const ServiceCapability({
    required this.id,
    required this.group,
    required this.label,
    required this.summary,
    required this.scenario,
    required this.flow,
    required this.details,
    required this.runtimeGap,
    required this.roleId,
    required this.roleName,
    required this.archetype,
    required this.responsibilities,
    required this.executionModel,
    required this.executionDomainLabel,
    required this.executionModelKey,
    this.shardKey = '',
    this.mailbox = 'persistent',
    this.stateBacking = 'snapshotLog',
    this.backpressure = 'bounded',
    this.fencing = 'lease+epoch',
    this.dataId,
    this.dataName = '',
    this.stateOwnerMode = '分片 owner',
    this.store = 'Redis',
    this.cache = '本地+Redis L2',
    this.write = '事件追加+快照',
    this.recovery = '快照',
    this.regionScope = 'global',
    required this.placement,
    this.messages = const [],
    this.assertions = const [],
    required this.failure,
  });

  /// 该能力是否拥有状态；没有数据的适配器能力不生成数据域。
  bool get ownsState => dataId != null;
}

/// 角色束预设：界面先给业务组合，再允许逐个能力覆盖。
class ServiceCapabilityBundle {
  /// 稳定预设键。
  final String id;

  /// 用户可读名称。
  final String label;

  /// 适用业务与代价说明。
  final String description;

  /// 预设包含的能力键。
  final List<String> capabilityIds;

  const ServiceCapabilityBundle({
    required this.id,
    required this.label,
    required this.description,
    required this.capabilityIds,
  });
}

const _actorCommand = ServiceCapabilityMessage(
  id: 'UserCommand',
  name: '用户命令',
  semantic: 'command',
  delivery: 'at-least-once',
  orderingKey: 'userId',
  idempotencyKey: 'commandId',
  deadlineMs: 3000,
  retryOwner: 'producer',
  detail: '网关产生，Actor 消费；按 userId 有序，按 commandId 幂等；'
      '超时进入 unknownResult 后按幂等键查询，不自动重复。',
);

const _actorEvent = ServiceCapabilityMessage(
  id: 'UserEvent',
  name: '用户事件',
  semantic: 'event',
  delivery: 'at-least-once',
  orderingKey: 'userId',
  retryOwner: 'consumer',
  detail: 'Actor 通过 outbox 发出，下游消费端去重；失败进入死信并保留补偿入口。',
);

const _actorSnapshot = ServiceCapabilityMessage(
  id: 'ActorSnapshot',
  name: 'Actor 快照',
  semantic: 'snapshot',
  delivery: 'at-most-once',
  retryOwner: 'consumer',
  detail: '持久 mailbox 与快照+日志共同定义重启恢复边界；快照只由活跃 owner 写入。',
);

const _matchRequest = ServiceCapabilityMessage(
  id: 'MatchRequest',
  name: '匹配请求',
  semantic: 'command',
  delivery: 'at-least-once',
  orderingKey: 'playerId',
  idempotencyKey: 'ticketId',
  detail: '入口提交到匹配器；同一 ticket 重复提交返回同一队列位置，不重复入队。',
);

const _matchCancel = ServiceCapabilityMessage(
  id: 'MatchCancel',
  name: '取消匹配',
  semantic: 'command',
  delivery: 'at-least-once',
  idempotencyKey: 'ticketId',
  detail: '取消与匹配成功同时发生时，以队列记录的最终状态为准；只移除仍在排队的请求。',
);

const _matchFound = ServiceCapabilityMessage(
  id: 'MatchFound',
  name: '匹配成功',
  semantic: 'event',
  delivery: 'at-least-once',
  orderingKey: 'matchId',
  retryOwner: 'consumer',
  detail: '匹配结果广播给房间分配器；部分成功时报告已分配和待重试集合。',
);

const _roomCreate = ServiceCapabilityMessage(
  id: 'RoomCreate',
  name: '创建房间',
  semantic: 'command',
  delivery: 'at-least-once',
  idempotencyKey: 'matchId',
  detail: '分配器按 matchId 幂等创建房间；重复请求返回同一房间租约。',
);

const _roomLease = ServiceCapabilityMessage(
  id: 'RoomLease',
  name: '房间租约',
  semantic: 'command',
  delivery: 'at-least-once',
  orderingKey: 'roomId',
  idempotencyKey: 'leaseId',
  detail: '租约带 TTL 与 epoch；旧 epoch 的续约和写入被拦截。',
);

const _roomClose = ServiceCapabilityMessage(
  id: 'RoomClose',
  name: '关闭房间',
  semantic: 'command',
  delivery: 'at-least-once',
  orderingKey: 'roomId',
  idempotencyKey: 'roomId',
  detail: '关闭是幂等的；重复关闭返回已关闭状态，不重复释放资源。',
);

const _roomCommand = ServiceCapabilityMessage(
  id: 'RoomCommand',
  name: '房间命令',
  semantic: 'command',
  delivery: 'at-least-once',
  orderingKey: 'roomId',
  idempotencyKey: 'commandId',
  detail: '玩家操作按 roomId 串行；非法状态迁移返回稳定错误码，不做部分修改。',
);

const _roomSnapshot = ServiceCapabilityMessage(
  id: 'RoomSnapshot',
  name: '房间快照',
  semantic: 'snapshot',
  delivery: 'at-most-once',
  retryOwner: 'consumer',
  detail: '断线重连读取快照；快照只由房间写 owner 生成。',
);

const _register = ServiceCapabilityMessage(
  id: 'Register',
  name: '实例注册',
  semantic: 'command',
  delivery: 'at-least-once',
  idempotencyKey: 'instanceId',
  detail: '实例启动时注册自己；重复注册覆盖同一 instanceId 的过期时间但不产生第二个条目。',
);

const _heartbeat = ServiceCapabilityMessage(
  id: 'Heartbeat',
  name: '实例心跳',
  semantic: 'event',
  delivery: 'at-most-once',
  orderingKey: 'instanceId',
  retryOwner: 'none',
  dlq: false,
  detail: '心跳允许丢失；连续缺失到 TTL 才判定失联，避免抖动造成误摘除。',
);

const _leaseRenew = ServiceCapabilityMessage(
  id: 'LeaseRenew',
  name: '租约续约',
  semantic: 'command',
  delivery: 'at-least-once',
  orderingKey: 'leaseKey',
  idempotencyKey: 'leaseId',
  detail: '续约必须带 epoch；旧 epoch 续约返回拒绝，不延长 TTL。',
);

const _leaseGranted = ServiceCapabilityMessage(
  id: 'LeaseGranted',
  name: '租约授予',
  semantic: 'event',
  delivery: 'at-least-once',
  retryOwner: 'consumer',
  detail: '授予事件携带 epoch 和 TTL；消费端持久化后再开始对外服务。',
);

const _leaseRevoked = ServiceCapabilityMessage(
  id: 'LeaseRevoked',
  name: '租约吊销',
  semantic: 'event',
  delivery: 'at-least-once',
  retryOwner: 'consumer',
  detail: '吊销后旧 owner 必须停止写入；未能及时停止时由 fencing 拦截旧 epoch。',
);

const _allocate = ServiceCapabilityMessage(
  id: 'Allocate',
  name: '分配请求',
  semantic: 'command',
  delivery: 'at-least-once',
  idempotencyKey: 'allocationId',
  detail: '按 allocationId 幂等；重复分配返回同一 owner，不重复占用容量。',
);

const _release = ServiceCapabilityMessage(
  id: 'Release',
  name: '释放请求',
  semantic: 'command',
  delivery: 'at-least-once',
  idempotencyKey: 'allocationId',
  detail: '释放是幂等的；已释放的分配返回成功语义，不产生负数容量。',
);

const _allocationChanged = ServiceCapabilityMessage(
  id: 'AllocationChanged',
  name: '分配变更',
  semantic: 'event',
  delivery: 'at-least-once',
  retryOwner: 'consumer',
  detail: '变更事件通知持有方刷新视图；消费失败进入死信并保留人工对账入口。',
);

const _realmQuery = ServiceCapabilityMessage(
  id: 'RealmCatalogQuery',
  name: '区服目录查询',
  semantic: 'query',
  delivery: 'at-most-once',
  retryOwner: 'producer',
  deadlineMs: 1000,
  detail: '查询可缓存、可重试；返回附带 stale 标记，目录不可用时回落最近快照而不是空列表。',
);

const _realmChanged = ServiceCapabilityMessage(
  id: 'RealmCatalogChanged',
  name: '区服目录变更',
  semantic: 'event',
  delivery: 'at-least-once',
  retryOwner: 'consumer',
  detail: '生命周期、容量和渠道可见性变化都走同一条变更事件；读模型可重放重建。',
);

const _realmStatus = ServiceCapabilityMessage(
  id: 'RealmStatusReport',
  name: '区服状态上报',
  semantic: 'event',
  delivery: 'at-least-once',
  orderingKey: 'realmId',
  retryOwner: 'producer',
  detail: '实例按周期上报健康、容量和延迟；上报可以乱序，读模型按时间戳取最新。',
);

const _scoreChanged = ServiceCapabilityMessage(
  id: 'ScoreChanged',
  name: '积分变更',
  semantic: 'event',
  delivery: 'at-least-once',
  orderingKey: 'rankingKey',
  retryOwner: 'consumer',
  detail: '游戏服产生积分变更，排行读模型消费；重复事件由幂等键去重，读模型可重放重建。',
);

const _bossSpawn = ServiceCapabilityMessage(
  id: 'BossSpawn',
  name: '世界 Boss 刷新',
  semantic: 'event',
  delivery: 'at-least-once',
  orderingKey: 'worldId',
  idempotencyKey: 'spawnId',
  retryOwner: 'consumer',
  detail: '按 worldId 单写；同一 spawnId 重复刷新不产生第二个 Boss。',
);

const _bossDamage = ServiceCapabilityMessage(
  id: 'BossDamage',
  name: '世界 Boss 伤害',
  semantic: 'command',
  delivery: 'at-least-once',
  orderingKey: 'worldId',
  idempotencyKey: 'damageId',
  detail: '伤害结算进入单写 actor；重复 damageId 不重复扣血，超时进入未知结果查询。',
);

const _bossReset = ServiceCapabilityMessage(
  id: 'BossReset',
  name: '世界 Boss 重置',
  semantic: 'command',
  delivery: 'at-least-once',
  orderingKey: 'worldId',
  idempotencyKey: 'resetId',
  detail: '重置幂等；重置期间拒绝新伤害，避免结算与重置互相覆盖。',
);

const _sessionIssue = ServiceCapabilityMessage(
  id: 'SessionIssue',
  name: '会话签发',
  semantic: 'command',
  delivery: 'at-least-once',
  idempotencyKey: 'loginId',
  detail: '认证成功后签发不透明会话；同一 loginId 重复签发返回同一会话或明确的重复登录策略。',
);

const _sessionValidate = ServiceCapabilityMessage(
  id: 'SessionValidate',
  name: '会话验证',
  semantic: 'query',
  delivery: 'at-most-once',
  retryOwner: 'producer',
  detail: '网关按请求验证会话；撤销后立即失效，验证路径不泄露存储细节。',
);

const _adminCommand = ServiceCapabilityMessage(
  id: 'AdminCommand',
  name: '管理命令',
  semantic: 'command',
  delivery: 'at-least-once',
  idempotencyKey: 'operationId',
  detail: '管理命令带 RBAC、审批和 dry-run；玩家会话不能调用管理接口。',
);

const _auditEvent = ServiceCapabilityMessage(
  id: 'AuditEvent',
  name: '审计事件',
  semantic: 'event',
  delivery: 'at-least-once',
  orderingKey: 'operationId',
  retryOwner: 'consumer',
  detail: '审计写 owner 独立；审计不可用时高风险操作安全失败，而不是静默跳过。',
);

const _channelLookup = ServiceCapabilityMessage(
  id: 'ChannelLookup',
  name: '渠道映射查询',
  semantic: 'query',
  delivery: 'at-most-once',
  retryOwner: 'producer',
  detail: '登录服和网关按发行渠道查询账号映射及可见区服；游戏分线由 REALM.CHANNEL 单独设置。',
);

const _channelVisibility = ServiceCapabilityMessage(
  id: 'ChannelVisibilityChanged',
  name: '渠道可见性变更',
  semantic: 'event',
  delivery: 'at-least-once',
  retryOwner: 'consumer',
  detail: '发行渠道开关影响区服目录可见性；变更事件驱动目录读模型刷新。',
);

const _playerProfileLoad = ServiceCapabilityMessage(
  id: 'PlayerProfileLoad',
  name: '加载玩家档案',
  semantic: 'query',
  delivery: 'at-most-once',
  retryOwner: 'producer',
  deadlineMs: 1000,
  detail: '登录或进入场景时读取档案；允许缓存回源，返回版本和 stale 标记，不返回空档案冒充新玩家。',
);

const _playerProfileSave = ServiceCapabilityMessage(
  id: 'PlayerProfileSave',
  name: '保存玩家档案',
  semantic: 'command',
  delivery: 'at-least-once',
  orderingKey: 'playerId',
  idempotencyKey: 'saveId',
  detail: '按 playerId 串行保存；saveId 重复提交只生效一次，版本冲突返回稳定错误而不是覆盖。',
);

const _inventoryQuery = ServiceCapabilityMessage(
  id: 'InventoryQuery',
  name: '查询背包',
  semantic: 'query',
  delivery: 'at-most-once',
  retryOwner: 'producer',
  deadlineMs: 1000,
  detail: '读取玩家背包视图；视图可以缓存，事实来源仍是背包写 owner。',
);

const _inventoryGrant = ServiceCapabilityMessage(
  id: 'InventoryGrant',
  name: '发放/扣除物品',
  semantic: 'command',
  delivery: 'at-least-once',
  orderingKey: 'playerId',
  idempotencyKey: 'grantId',
  detail: '按 playerId 串行变更背包；grantId 重复提交不重复发货，容量不足返回稳定错误。',
);

const _inventoryChanged = ServiceCapabilityMessage(
  id: 'InventoryChanged',
  name: '背包变更',
  semantic: 'event',
  delivery: 'at-least-once',
  orderingKey: 'playerId',
  retryOwner: 'consumer',
  detail: '背包写 owner 发出变更事件，下游按 playerId 去重；失败进入死信并保留对账入口。',
);

const _walletQuery = ServiceCapabilityMessage(
  id: 'WalletQuery',
  name: '查询货币',
  semantic: 'query',
  delivery: 'at-most-once',
  retryOwner: 'producer',
  deadlineMs: 1000,
  detail: '查询货币余额和账本版本；缓存返回附带版本与 stale 标记。',
);

const _walletGrant = ServiceCapabilityMessage(
  id: 'WalletGrant',
  name: '货币入账/扣减',
  semantic: 'command',
  delivery: 'at-least-once',
  orderingKey: 'playerId',
  idempotencyKey: 'transactionId',
  detail: '按 playerId 串行记账；transactionId 重复提交只生效一次，余额不足返回稳定错误。',
);

const _walletChanged = ServiceCapabilityMessage(
  id: 'WalletChanged',
  name: '货币变更',
  semantic: 'event',
  delivery: 'at-least-once',
  orderingKey: 'playerId',
  retryOwner: 'consumer',
  detail: '账本写 owner 发出变更事件；下游按 transactionId 去重，不把余额缓存当事实来源。',
);

const _mailSend = ServiceCapabilityMessage(
  id: 'MailSend',
  name: '发送邮件',
  semantic: 'command',
  delivery: 'at-least-once',
  orderingKey: 'playerId',
  idempotencyKey: 'mailId',
  detail: '按 playerId 投递邮件；mailId 重复提交不重复投递，附件发放与邮件写入同一业务结果。',
);

const _mailQuery = ServiceCapabilityMessage(
  id: 'MailQuery',
  name: '查询邮件',
  semantic: 'query',
  delivery: 'at-most-once',
  retryOwner: 'producer',
  deadlineMs: 1000,
  detail: '读取邮件列表和附件状态；读模型可以缓存，领取状态以邮件写 owner 为准。',
);

const _mailDelivered = ServiceCapabilityMessage(
  id: 'MailDelivered',
  name: '邮件已投递',
  semantic: 'event',
  delivery: 'at-least-once',
  orderingKey: 'playerId',
  retryOwner: 'consumer',
  detail: '邮件写 owner 通知入口刷新；通知丢失可查询补偿，不重复发放附件。',
);

const _chatSend = ServiceCapabilityMessage(
  id: 'ChatSend',
  name: '发送聊天',
  semantic: 'command',
  delivery: 'at-least-once',
  orderingKey: 'channelId',
  idempotencyKey: 'messageId',
  detail: '同一聊天会话按顺序写入消息；用 messageId 去重，写入前检查屏蔽、禁言和发送频率。',
);

const _chatHistoryQuery = ServiceCapabilityMessage(
  id: 'ChatHistoryQuery',
  name: '查询聊天历史',
  semantic: 'query',
  delivery: 'at-most-once',
  retryOwner: 'producer',
  deadlineMs: 1000,
  detail: '按聊天会话和时间范围读取历史；只返回当前玩家有权查看的消息。',
);

const _chatMessage = ServiceCapabilityMessage(
  id: 'ChatMessage',
  name: '聊天消息',
  semantic: 'event',
  delivery: 'at-least-once',
  orderingKey: 'channelId',
  retryOwner: 'consumer',
  detail: '聊天写 owner 广播消息；下游按 channelId 保持顺序，重复 messageId 不重复展示。',
);

const _friendRequest = ServiceCapabilityMessage(
  id: 'FriendRequest',
  name: '好友/公会请求',
  semantic: 'command',
  delivery: 'at-least-once',
  orderingKey: 'playerId',
  idempotencyKey: 'requestId',
  detail: '按 playerId 串行处理关系变更；requestId 重复提交只生效一次，双方关系一致更新。',
);

const _friendQuery = ServiceCapabilityMessage(
  id: 'FriendQuery',
  name: '查询社交关系',
  semantic: 'query',
  delivery: 'at-most-once',
  retryOwner: 'producer',
  deadlineMs: 1000,
  detail: '查询好友、公会和黑名单；跨区关系按目录可见性返回，不泄露不可见身份。',
);

const _friendChanged = ServiceCapabilityMessage(
  id: 'FriendChanged',
  name: '社交关系变更',
  semantic: 'event',
  delivery: 'at-least-once',
  orderingKey: 'playerId',
  retryOwner: 'consumer',
  detail: '关系写 owner 发出变更事件；下游按 playerId 去重，双方视图最终一致。',
);

const _questAccept = ServiceCapabilityMessage(
  id: 'QuestAccept',
  name: '接取任务',
  semantic: 'command',
  delivery: 'at-least-once',
  orderingKey: 'playerId',
  idempotencyKey: 'questId',
  detail: '按 playerId 串行接取任务；重复接取返回当前进度，不重复创建任务实例。',
);

const _questProgress = ServiceCapabilityMessage(
  id: 'QuestProgress',
  name: '任务进度',
  semantic: 'event',
  delivery: 'at-least-once',
  orderingKey: 'playerId',
  retryOwner: 'consumer',
  detail: '玩法事件推进任务进度；按 playerId 去重，重复进度不重复计数。',
);

const _questClaim = ServiceCapabilityMessage(
  id: 'QuestClaim',
  name: '领取任务奖励',
  semantic: 'command',
  delivery: 'at-least-once',
  orderingKey: 'playerId',
  idempotencyKey: 'claimId',
  detail: '按 playerId 串行领取；claimId 重复提交不重复发奖，未完成或已领取返回稳定错误。',
);

const _checkoutStart = ServiceCapabilityMessage(
  id: 'CheckoutStart',
  name: '创建支付订单',
  semantic: 'command',
  delivery: 'at-least-once',
  orderingKey: 'orderId',
  idempotencyKey: 'checkoutId',
  detail: '按 orderId 创建订单；checkoutId 重复提交返回同一订单，不重复占用商品或优惠。',
);

const _paymentCallback = ServiceCapabilityMessage(
  id: 'PaymentCallback',
  name: '支付回调',
  semantic: 'event',
  delivery: 'at-least-once',
  orderingKey: 'orderId',
  idempotencyKey: 'paymentId',
  retryOwner: 'consumer',
  detail: '外部支付网关回调必须验签；paymentId 去重，订单状态迁移与发货在同一幂等结果内。',
);

const _orderQuery = ServiceCapabilityMessage(
  id: 'OrderQuery',
  name: '查询订单',
  semantic: 'query',
  delivery: 'at-most-once',
  retryOwner: 'producer',
  deadlineMs: 1000,
  detail: '按 orderId 查询订单和支付状态；未知结果返回处理中，不把未确认当成功或失败。',
);

/// 全部可选业务能力。
const serviceCapabilities = <ServiceCapability>[
  ServiceCapability(
    id: 'global.userActor',
    group: '中心与全局',
    label: '全局用户 Actor',
    summary: '按 userId 串行处理跨场景的用户交互，状态由单一 Actor 拥有。',
    scenario: '玩家在多个场景或服务之间共享状态：背包、任务、邮件、跨服活动；'
        '需要“同一用户的操作天然有序”，而不是靠分布式锁。',
    flow: '网关 → 入口校验 → 全局 Actor（userId 分片、单线程 mailbox）→ '
        '持久状态/事件 → 下游场景或读模型。',
    details: [
      '单线程指每个分片一条执行通道，不是单进程；多个分片可分布到多个实例。',
      '命令按 userId 有序、按 commandId 幂等；超时进入 unknownResult 后按幂等键查询。',
      'mailbox 默认持久；重启后先重放未确认命令，再恢复快照，旧实例写入由 epoch 拦截。',
      'shardCount=1 时容量和可用性都受限，工具会给出显式警告。',
      'Actor 线程内不做阻塞 IO；副作用通过事件和 outbox 发出。',
    ],
    runtimeGap: '运行时 Actor、mailbox 持久化和 fencing 未实现；当前只有设计对象和验收。',
    roleId: 'role.globalActor',
    roleName: '全局用户 Actor',
    archetype: 'statefulActor',
    responsibilities: ['按用户串行命令', '状态快照与重放', '幂等与未知结果'],
    executionModel: 'Actor mailbox',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'singleThreadMailbox',
    shardKey: 'userId',
    dataId: 'data.actorState',
    dataName: '全局 Actor 状态',
    stateOwnerMode: '分片 owner',
    store: 'MongoDB',
    write: '事件追加+快照',
    placement: 'center',
    regionScope: 'regional',
    messages: [_actorCommand, _actorEvent, _actorSnapshot],
    assertions: [
      '同一 userId 的命令按提交顺序处理，跨 userId 不要求顺序。',
      '重复 commandId 只生效一次；超时命令可查询已记录结果。',
      '旧 epoch 实例的写入被拒绝，不会覆盖新 owner 的状态。',
    ],
    failure: 'Actor 不可用时停止该分片的新命令；已有命令按 mailbox 重放，未知结果可查询。',
  ),
  ServiceCapability(
    id: 'match.queue',
    group: '对局',
    label: '匹配队列',
    summary: '维护等待队列与匹配策略，产出匹配结果，不拥有房间内部状态。',
    scenario: '需要把多个玩家按模式、段位或区域组合成一局；匹配可以等待、取消和跨区。',
    flow: '玩家请求 → 匹配器入队 → 匹配策略成局 → MatchFound → 房间分配器 → 房间。',
    details: [
      '队列是匹配器的状态；匹配策略变化不改变房间状态 owner。',
      '取消与匹配成功同时发生时，以队列记录的最终状态为准；只移除仍在排队的请求。',
      '队列持久化语义显式声明：内存队列重启丢队列，持久队列需要外部存储。',
      '匹配结果广播报告部分成功：已分配和待重试集合分别可见。',
    ],
    runtimeGap: '匹配器、队列存储和跨区匹配未实现。',
    roleId: 'role.matchmaker',
    roleName: '匹配器',
    archetype: 'coordinator',
    responsibilities: ['等待队列', '匹配策略', '超时与取消'],
    executionModel: 'Actor mailbox',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'eventLoop',
    shardKey: 'queueId',
    dataId: 'data.matchQueue',
    dataName: '匹配队列',
    stateOwnerMode: '分片 owner',
    store: 'Redis',
    cache: '本地',
    write: '事件追加+快照',
    placement: 'center',
    regionScope: 'regional',
    messages: [_matchRequest, _matchCancel, _matchFound],
    assertions: [
      '同一 ticket 重复提交只占一个队列位置。',
      '取消只移除仍在排队的请求；已经匹配成功时，返回对应的对局状态。',
      '匹配失败或超时可重试，不产生重复对局。',
    ],
    failure: '匹配器不可用时停止新匹配；已有对局不受影响，队列恢复语义按持久化选择声明。',
  ),
  ServiceCapability(
    id: 'room.allocate',
    group: '对局',
    label: '房间分配',
    summary: '按匹配结果为房间分配实例和租约，不拥有房间内部状态。',
    scenario: '对局实例需要被分配、回收和重新分配；要避免同一房间被两个实例同时持有。',
    flow: '匹配结果 → 分配器选择实例 → 房间租约（TTL+epoch）→ 房间 owner 接受租约。',
    details: [
      '分配器只拥有分配记录和租约，房间状态由房间 owner 持有。',
      '租约带 TTL 和 epoch；旧 epoch 续约与写入都会被拦截。',
      '分配幂等键是 allocationId；重复请求返回同一 owner。',
      '中心失联时停止新分配，已有房间按租约继续到 TTL 到期。',
    ],
    runtimeGap: '租约存储、分配器和实例健康探测未实现。',
    roleId: 'role.roomAllocator',
    roleName: '房间分配器',
    archetype: 'coordinator',
    responsibilities: ['实例选择', '房间租约', '容量与回收'],
    executionModel: '请求池',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'workerPool',
    dataId: 'data.roomAllocation',
    dataName: '房间分配与租约',
    stateOwnerMode: '租约 owner',
    store: 'Redis',
    cache: '本地+Redis L2',
    write: 'cache-aside',
    recovery: '租约重建',
    placement: 'center',
    regionScope: 'regional',
    messages: [_roomCreate, _roomLease, _roomClose],
    assertions: [
      '同一房间同一时刻只有一个有效租约持有者。',
      '旧 epoch 的续约被拒绝，不延长 TTL。',
      '重复分配请求返回同一房间，不重复占用容量。',
    ],
    failure: '分配器不可用时停止新房间分配；已有租约继续到 TTL，到期后按策略回收或人工恢复。',
  ),
  ServiceCapability(
    id: 'room.own',
    group: '对局',
    label: '房间状态',
    summary: '由单一 owner 串行修改房间状态，产出快照用于重连与恢复。',
    scenario: '房间内命令需要串行、状态迁移需要被拒绝非法顺序；断线要能恢复。',
    flow: '房间命令 → 房间 owner（roomId 串行）→ 状态迁移 → 快照/事件 → 重连读取。',
    details: [
      '房间状态默认归游戏服；放到中心必须显式选择，并接受容量与网络跳数代价。',
      '命令按 roomId 有序、按 commandId 幂等；非法迁移返回稳定错误码。',
      '快照只由写 owner 生成；读副本和缓存不能成为隐式写 owner。',
      '房间关闭幂等，重复关闭不重复释放资源。',
    ],
    runtimeGap: '房间 actor、快照存储与重连协议未实现。',
    roleId: 'role.roomState',
    roleName: '房间状态 owner',
    archetype: 'statefulActor',
    responsibilities: ['房间状态迁移', '命令幂等', '快照与重连'],
    executionModel: 'Actor mailbox',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'singleThreadMailbox',
    shardKey: 'roomId',
    dataId: 'data.roomState',
    dataName: '房间状态',
    stateOwnerMode: '房间 owner',
    store: 'Redis',
    write: '事件追加+快照',
    placement: 'roomOwner',
    regionScope: 'regional',
    messages: [_roomCommand, _roomSnapshot],
    assertions: [
      '同一房间的命令按顺序处理，非法状态迁移不产生部分修改。',
      '快照与写 owner 一致，读副本不可写。',
      '重复关闭返回已关闭状态，资源只释放一次。',
    ],
    failure: '房间 owner 不可用时该房间拒绝新命令；恢复后按快照和事件回到最近检查点。',
  ),
  ServiceCapability(
    id: 'coord.registry',
    group: '协调',
    label: '实例注册表',
    summary: '维护实例注册与健康视图，为路由和分配提供候选集合。',
    scenario: '多实例部署需要知道谁在线、谁健康、谁还能接新流量。',
    flow: '实例启动 → Register → 周期 Heartbeat → 健康视图 → 路由/分配读取。',
    details: [
      '心跳允许丢失；连续缺失到 TTL 才判定失联，避免抖动误摘除。',
      '注册按 instanceId 幂等，重复注册不产生第二个条目。',
      '健康视图是读模型；路由和分配只读它，不直接改注册表。',
    ],
    runtimeGap: '注册中心适配器和健康探测未实现。',
    roleId: 'role.registry',
    roleName: '实例注册表',
    archetype: 'coordinator',
    responsibilities: ['实例注册', '心跳与 TTL', '健康视图'],
    executionModel: 'Actor mailbox',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'workerPool',
    dataId: 'data.instanceRegistry',
    dataName: '实例注册表',
    stateOwnerMode: '单 owner',
    store: 'Redis',
    cache: '本地',
    write: 'cache-aside',
    recovery: '重建缓存',
    placement: 'center',
    regionScope: 'regional',
    messages: [_register, _heartbeat],
    assertions: [
      '同一 instanceId 只有一条注册记录。',
      '心跳丢失不立即摘除，达到 TTL 才判定失联。',
      '注册表不可用时路由回落最近快照并标记 stale。',
    ],
    failure: '注册表不可用时停止新实例注册；已有路由继续使用最近快照并标记 stale。',
  ),
  ServiceCapability(
    id: 'coord.lease',
    group: '协调',
    label: '租约',
    summary: '授予和吊销写权限租约，用 epoch 隔离旧持有者。',
    scenario: '同一状态只能有一个活跃写者：房间、场景、分片、主备切换。',
    flow: '持有者申请 → 授予（TTL+epoch）→ 续约 → 过期或吊销 → 旧 epoch 写入被拦截。',
    details: [
      '租约不保存业务状态，只保存持有者、TTL 和 epoch。',
      '续约必须带当前 epoch；旧 epoch 续约被拒绝。',
      '吊销后旧 owner 必须停止写入；fencing 是最后一道防线。',
    ],
    runtimeGap: '租约存储、时钟偏斜处理和 fencing 拦截未实现。',
    roleId: 'role.lease',
    roleName: '租约服务',
    archetype: 'coordinator',
    responsibilities: ['租约授予', '续约与过期', 'epoch 隔离'],
    executionModel: 'Actor mailbox',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'workerPool',
    dataId: 'data.lease',
    dataName: '租约',
    stateOwnerMode: '租约 owner',
    store: 'Redis',
    cache: '无缓存',
    write: 'cache-aside',
    recovery: '租约重建',
    placement: 'center',
    regionScope: 'regional',
    messages: [_leaseRenew, _leaseGranted, _leaseRevoked],
    assertions: [
      '同一 leaseKey 只有一个有效 epoch。',
      '旧 epoch 续约被拒绝，不延长 TTL。',
      '租约过期后新持有者获得更高 epoch，旧写入被拦截。',
    ],
    failure: '租约服务不可用时停止新授予；已有租约继续到 TTL，到期后不自动续期。',
  ),
  ServiceCapability(
    id: 'coord.allocation',
    group: '协调',
    label: '容量分配',
    summary: '按配额和亲和性分配槽位，记录分配结果供路由和回收使用。',
    scenario: '有限实例或席位需要被分给玩家、公会或对局，并避免超卖。',
    flow: '请求 → 分配器检查配额 → 分配记录 → AllocationChanged → 持有方刷新。',
    details: [
      '分配幂等键是 allocationId；重复分配返回同一 owner。',
      '释放幂等，已释放的分配返回成功语义，不产生负数容量。',
      '分配记录是事实来源；视图和缓存可以重建。',
    ],
    runtimeGap: '配额模型、分配器和回收任务未实现。',
    roleId: 'role.allocation',
    roleName: '容量分配器',
    archetype: 'coordinator',
    responsibilities: ['配额检查', '分配与释放', '回收与对账'],
    executionModel: '请求池',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'workerPool',
    dataId: 'data.allocation',
    dataName: '容量分配',
    stateOwnerMode: '单 owner',
    store: 'MongoDB',
    cache: '本地',
    write: '事务提交',
    recovery: '备份恢复',
    placement: 'center',
    regionScope: 'regional',
    messages: [_allocate, _release, _allocationChanged],
    assertions: [
      '同一 allocationId 只占用一份容量。',
      '重复释放不产生负数容量。',
      '分配记录与视图不一致时以分配记录为准并可重建视图。',
    ],
    failure: '分配器不可用时停止新分配；已有分配保留，恢复后按记录对账。',
  ),
  ServiceCapability(
    id: 'realm.catalog',
    group: '接入与治理',
    label: '区服目录',
    summary: '提供区服列表、生命周期、容量和渠道可见性的读模型。',
    scenario: '登录后需要选服；运营需要上下架区服、标注维护和容量。',
    flow: '目录 owner 维护事实 → 变更事件 → 目录读模型 → 登录/网关查询（带 stale 标记）。',
    details: [
      '目录是读模型，事实来源是区服生命周期与容量记录。',
      '默认由登录内嵌；独立目录或控制面目录必须成为唯一写 owner。',
      '查询失败回落最近快照并标记 stale，不返回空列表冒充“没有区服”。',
      '发行渠道决定玩家可见的区服；游戏分线由 REALM.CHANNEL 单独设置。',
    ],
    runtimeGap: '区服生命周期、容量采集和目录缓存未实现。',
    roleId: 'role.directory',
    roleName: '区服目录',
    archetype: 'readModel',
    responsibilities: ['区服列表', '生命周期与健康', '渠道可见性'],
    executionModel: '请求池',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'workerPool',
    dataId: 'data.realmCatalog',
    dataName: '区服目录',
    stateOwnerMode: '单 owner',
    store: 'PostgreSQL',
    cache: '本地',
    write: '事务提交',
    recovery: '重建缓存',
    placement: 'login',
    messages: [_realmQuery, _realmChanged],
    assertions: [
      '目录默认由登录内嵌时仍只有一个写 owner。',
      '查询失败返回 stale 标记和最近快照。',
      '区服下架后新登录不可见，已有会话按策略保留到 TTL。',
    ],
    failure: '目录不可用时登录回落到最近快照并标记 stale；新选服请求按策略拒绝。',
  ),
  ServiceCapability(
    id: 'realm.status',
    group: '接入与治理',
    label: '区服状态上报',
    summary: '采集实例健康、容量和区域延迟，作为目录与推荐的数据来源。',
    scenario: '需要按容量推荐区服、展示延迟和维护状态。',
    flow: '实例周期上报 → 状态读模型 → 目录/推荐读取（过期标记）。',
    details: [
      '上报可以乱序，读模型按时间戳取最新。',
      '状态是派生数据，不参与业务事实判定。',
      '推荐失败回落到完整列表并标记原因。',
    ],
    runtimeGap: '指标采集、延迟探测和推荐策略未实现。',
    roleId: 'role.directory',
    roleName: '区服目录与状态',
    archetype: 'readModel',
    responsibilities: ['健康与容量', '区域延迟', '推荐数据'],
    executionModel: '请求池',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'workerPool',
    dataId: 'data.realmStatus',
    dataName: '区服状态',
    stateOwnerMode: '单 owner',
    store: 'Redis',
    cache: '本地',
    write: 'cache-aside',
    recovery: '重建缓存',
    placement: 'login',
    messages: [_realmStatus],
    assertions: [
      '乱序上报按时间戳取最新。',
      '容量数据过期时推荐回落到完整列表并标注 stale。',
    ],
    failure: '上报中断时保留最近状态并标记 stale，不阻塞登录。',
  ),
  ServiceCapability(
    id: 'ranking.read',
    group: '中心与全局',
    label: '排行读模型',
    summary: '消费积分变更，维护可重放重建的排行榜读模型。',
    scenario: '需要全服或跨服排行、赛季重置和只读查询。',
    flow: '游戏服产生 ScoreChanged → 排行读模型消费 → 查询接口 → 赛季重置重放。',
    details: [
      '排行不是玩家事实来源；事实来源是游戏服积分记录。',
      '最终一致，允许延迟；查询可以返回版本或更新时间。',
      '读模型可重放重建，重建期间查询返回旧版本而不是空榜。',
      '排行角色不拥有写状态，读模型存储是派生的。',
    ],
    runtimeGap: '排行榜存储、赛季重置和重建流程未实现。',
    roleId: 'role.ranking',
    roleName: '排行读模型',
    archetype: 'readModel',
    responsibilities: ['积分消费', '排行查询', '赛季重建'],
    executionModel: '请求池',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'workerPool',
    dataId: 'data.ranking',
    dataName: '排行读模型',
    stateOwnerMode: '共享不可变快照',
    store: 'Redis',
    cache: '本地',
    write: 'cache-aside',
    recovery: '重放',
    placement: 'center',
    messages: [_scoreChanged],
    assertions: [
      '排行不作为玩家事实来源，积分以游戏服记录为准。',
      '重复事件按幂等键去重，不重复加分。',
      '重放重建后榜单一一致，重建期间查询返回旧版本。',
    ],
    failure: '排行不可用时查询返回最近版本并标记延迟；不影响游戏内积分。',
  ),
  ServiceCapability(
    id: 'worldBoss.state',
    group: '中心与全局',
    label: '世界 Boss',
    summary: '以单写 actor/调度器维护世界 Boss 刷新、伤害和重置。',
    scenario: '全服世界 Boss、跨场景伤害汇总、定时刷新与赛季重置。',
    flow: '定时器/玩家伤害 → 世界 Boss actor（worldId 串行）→ 状态与广播 → 结算。',
    details: [
      '按 worldId 单写；一个世界同一时刻只有一个活跃 owner。',
      '刷新、伤害、重置都带幂等键，重复请求不重复生效。',
      '重置期间拒绝新伤害，避免结算与重置互相覆盖。',
      '可放在中心或独立部署；放置变化不改变业务契约。',
    ],
    runtimeGap: '世界 Boss 状态机、定时刷新和结算未实现。',
    roleId: 'role.worldBoss',
    roleName: '世界 Boss',
    archetype: 'scheduler',
    responsibilities: ['刷新与重置', '伤害结算', '世界广播'],
    executionModel: 'Actor mailbox',
    executionDomainLabel: '定时触发',
    executionModelKey: 'scheduler',
    shardKey: 'worldId',
    dataId: 'data.worldBoss',
    dataName: '世界 Boss 状态',
    stateOwnerMode: '分片 owner',
    store: 'MongoDB',
    write: '事件追加+快照',
    placement: 'center',
    messages: [_bossSpawn, _bossDamage, _bossReset],
    assertions: [
      '同一 worldId 只有一个活跃写 owner。',
      '重复伤害不重复扣血；超时伤害可查询结果。',
      '重置期间拒绝新伤害，重置幂等。',
    ],
    failure: 'Boss actor 不可用时该世界停止刷新与伤害；已有状态按快照恢复。',
  ),
  ServiceCapability(
    id: 'session.issue',
    group: '接入与治理',
    label: '会话签发',
    summary: '认证成功后签发可撤销的会话，区分访问与刷新语义。',
    scenario: '登录成功需要拿到不透明会话，并能被撤销、轮换和按区服策略处理重复登录。',
    flow: '凭据校验 → 账号映射 → 签发会话 → 网关绑定连接 → 受保护命令验证。',
    details: [
      '会话是不透明的，客户端不解析内容；撤销立即生效。',
      '重复登录按区服策略处理，旧连接关闭不影响新连接。',
      '会话数据 owner 是认证角色；管理面通过独立链路运营，不共享玩家会话。',
    ],
    runtimeGap: '会话存储、轮换和撤销传播未实现。',
    roleId: 'role.auth',
    roleName: '登录与会话',
    archetype: 'adapter',
    responsibilities: ['身份验证', '会话签发与撤销', '重复登录策略'],
    executionModel: '请求池',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'workerPool',
    dataId: 'data.session',
    dataName: '会话',
    stateOwnerMode: '单 owner',
    store: 'Redis',
    cache: '本地+Redis L2',
    write: 'cache-aside',
    recovery: '重建缓存',
    placement: 'login',
    regionScope: 'regional',
    messages: [_sessionIssue, _sessionValidate],
    assertions: [
      '撤销后的会话立即失效。',
      '重复登录只保留策略允许的连接。',
      '会话标识对客户端不透明，不泄露存储细节。',
    ],
    failure: '会话存储不可用时拒绝新登录；已有会话按验证方式决定是否继续。',
  ),
  ServiceCapability(
    id: 'admin.accountOps',
    group: '接入与治理',
    label: '管理账号运营',
    summary: '独立管理面执行账号与会话运营，带 RBAC、审批、dry-run 和审计。',
    scenario: '运营需要处理封禁、补偿、会话强制下线；高风险操作需要审批留痕。',
    flow: '管理入口 → RBAC/审批 → 管理命令 → 账号/会话操作 → 审计事件。',
    details: [
      '管理面与玩家会话分离；玩家 Token 不能调用管理接口。',
      '高风险操作必须审批并可 dry-run；审计不可用时安全失败。',
      '管理链路到账号、会话和审计分别是独立业务链路，不是自环。',
    ],
    runtimeGap: 'RBAC、审批流、dry-run 和审计存储未实现。',
    roleId: 'role.admin',
    roleName: 'GM 管理',
    archetype: 'adapter',
    responsibilities: ['账号运营', '审批与 dry-run', '管理审计'],
    executionModel: '虚拟线程',
    executionDomainLabel: '管理',
    executionModelKey: 'workerPool',
    placement: 'admin',
    messages: [_adminCommand, _auditEvent],
    assertions: [
      '无权限或缺少审批的管理操作被拒绝，业务状态不变。',
      '每次管理操作都有操作者、目标和审批来源的审计记录。',
      '玩家会话不能调用管理接口。',
    ],
    failure: '审批或审计不可用时高风险操作被拒绝或进入隔离状态，恢复后可查询结果。',
  ),
  ServiceCapability(
    id: 'channel.adapter',
    group: '接入与治理',
    label: '发行渠道适配',
    summary: '把发行渠道的账号映射和区服可见性接入登录/网关。',
    scenario: '同一游戏在多个发行渠道上线，需要区分包体、账号体系和可见区服。',
    flow: '渠道包体 → 渠道适配器（登录/网关内嵌）→ 渠道账号映射 → 区服可见性 → 目录过滤。',
    details: [
      '此处管理发行渠道；游戏分线由 REALM.CHANNEL 单独设置。',
      '适配器默认内嵌登录/网关；独立适配器是高级选项。',
      '渠道映射是数据域，目录可见性是派生过滤，不写回区服事实。',
      '多渠道要求账号多身份，单渠道可以只保留默认映射。',
    ],
    runtimeGap: '渠道 SDK、账号映射和包体识别未实现。',
    roleId: 'role.channel',
    roleName: '发行渠道适配',
    archetype: 'adapter',
    responsibilities: ['渠道识别', '账号映射', '区服可见性'],
    executionModel: '请求池',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'workerPool',
    dataId: 'data.channelMap',
    dataName: '渠道映射',
    stateOwnerMode: '单 owner',
    store: 'PostgreSQL',
    cache: '本地',
    write: '事务提交',
    recovery: '备份恢复',
    placement: 'gateway',
    messages: [_channelLookup, _channelVisibility],
    assertions: [
      '同一渠道账号只映射到一个游戏账号。',
      '调整发行渠道不会改变游戏分线设置。',
      '目录过滤不修改区服事实数据。',
    ],
    failure: '渠道服务不可用时拒绝该渠道登录；其他渠道不受影响。',
  ),
  ServiceCapability(
    id: 'audit.write',
    group: '接入与治理',
    label: '审计写入',
    summary: '独立写 owner 记录管理与高风险业务审计，可重放核对。',
    scenario: '管理操作、封禁补偿、审批和敏感配置变更都需要可追溯。',
    flow: '业务/管理动作 → AuditEvent → 审计写 owner → 追加日志 → 重放与核对。',
    details: [
      '审计 owner 独立于业务角色，避免业务进程故障丢审计。',
      '审计事件至少一次，消费端去重；保留重放和对账入口。',
      '审计不可用时高风险操作安全失败，不静默跳过。',
    ],
    runtimeGap: '审计存储、重放与对账工具未实现。',
    roleId: 'role.audit',
    roleName: '审计与合规',
    archetype: 'adapter',
    responsibilities: ['审计事件', '合规留痕', '回放与核对'],
    executionModel: '虚拟线程',
    executionDomainLabel: '管理',
    executionModelKey: 'workerPool',
    dataId: 'data.audit',
    dataName: '审计事件',
    stateOwnerMode: '单 owner',
    store: '事件日志',
    cache: '无缓存',
    write: '事件追加+快照',
    recovery: '重放',
    placement: 'admin',
    messages: [_auditEvent],
    assertions: [
      '审计记录包含操作者、目标和审批来源。',
      '审计不可用时高风险操作安全失败。',
      '重放审计日志可以重建管理操作视图。',
    ],
    failure: '审计不可用时高风险操作被拒绝；恢复后按日志补齐。',
  ),
  ServiceCapability(
    id: 'player.profile',
    group: '业务模块',
    label: '玩家档案',
    summary: '维护玩家基础资料、版本和跨设备读取，不把档案塞进会话或场景。',
    scenario: '登录、建角、改名、跨设备同步和资料读取需要稳定 owner；资料变更不能依赖场景进程。',
    flow: '登录/入口 → 档案查询或保存 → 玩家档案 owner（playerId 串行）→ 版本化存储 → 返回快照。',
    details: [
      '档案是玩家事实来源；会话只保存身份，不复制档案。',
      '按 playerId 串行保存，保存 id 幂等；版本冲突返回稳定错误而不是覆盖。',
      '查询允许缓存，返回版本和 stale 标记；缓存不能成为写 owner。',
    ],
    runtimeGap: '玩家档案存储、版本冲突处理和跨设备同步未实现。',
    roleId: 'role.player',
    roleName: '玩家档案',
    archetype: 'statefulActor',
    responsibilities: ['档案加载', '资料保存', '版本与跨设备同步'],
    executionModel: 'Actor mailbox',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'singleThreadMailbox',
    shardKey: 'playerId',
    dataId: 'data.playerProfile',
    dataName: '玩家档案',
    store: 'PostgreSQL',
    write: '事务提交',
    recovery: '备份恢复',
    regionScope: 'regional',
    placement: 'game',
    messages: [_playerProfileLoad, _playerProfileSave],
    assertions: [
      '同一 playerId 的保存按提交顺序处理，版本冲突不覆盖新版本。',
      '重复 saveId 只生效一次，返回原结果。',
      '会话失效不影响已持久化的玩家档案。',
    ],
    failure: '档案存储不可用时拒绝新保存；已有会话可读取最近快照并标记 stale。',
  ),
  ServiceCapability(
    id: 'economy.inventory',
    group: '业务模块',
    label: '背包与物品',
    summary: '由单一 owner 管理物品实例、堆叠和容量，发放与扣除都带幂等键。',
    scenario: '任务奖励、商店购买、邮件附件和交易都需要一个可对账的背包事实来源。',
    flow: '入口 → 背包命令（playerId 串行）→ 物品变更 → InventoryChanged → 下游刷新。',
    details: [
      '背包是物品事实来源；缓存和读模型只做查询加速。',
      '发放/扣除按 grantId 幂等；容量不足、物品不存在返回稳定错误。',
      '变更事件至少一次，消费端按 playerId 去重；失败进入死信和对账。',
    ],
    runtimeGap: '背包物品模型、容量规则和发放对账未实现。',
    roleId: 'role.economy',
    roleName: '经济与资产',
    archetype: 'statefulActor',
    responsibilities: ['背包物品', '容量规则', '发放与扣除幂等'],
    executionModel: 'Actor mailbox',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'singleThreadMailbox',
    shardKey: 'playerId',
    dataId: 'data.inventory',
    dataName: '背包',
    store: 'MongoDB',
    write: '事件追加+快照',
    recovery: '备份恢复',
    regionScope: 'regional',
    placement: 'game',
    messages: [_inventoryQuery, _inventoryGrant, _inventoryChanged],
    assertions: [
      '同一 grantId 只改变一次背包。',
      '容量不足时不产生部分发放。',
      '背包读模型可以重建，事实以背包 owner 为准。',
    ],
    failure: '背包 owner 不可用时停止新发放与扣除；已有物品查询回落到最近快照并标记 stale。',
  ),
  ServiceCapability(
    id: 'economy.wallet',
    group: '业务模块',
    label: '货币账本',
    summary: '维护货币余额和不可变账本，所有入账/扣减都可按 transactionId 对账。',
    scenario: '充值、奖励、消费、退款和补偿需要可审计的货币事实来源。',
    flow: '入口 → 货币命令（playerId 串行）→ 事务记账 → WalletChanged → 读模型刷新。',
    details: [
      '账本是事实来源，余额是派生视图；不允许缓存直接改余额。',
      '入账/扣减按 transactionId 幂等；余额不足返回稳定错误。',
      '变更事件随事务写入 outbox；外部投递和消费端去重尚未绑定。',
    ],
    runtimeGap: '已提供固定账号钱包配方的 Mongo 副本集事务；outbox 外部投递、充值/退款对账与任意拓扑装配仍未实现。',
    roleId: 'role.economy',
    roleName: '经济与资产',
    archetype: 'statefulActor',
    responsibilities: ['货币账本', '余额视图', '充值与退款对账'],
    executionModel: 'Actor mailbox',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'singleThreadMailbox',
    shardKey: 'playerId',
    dataId: 'data.wallet',
    dataName: '货币账本',
    store: 'MongoDB',
    write: '事务提交',
    recovery: '备份恢复',
    regionScope: 'regional',
    placement: 'game',
    messages: [_walletQuery, _walletGrant, _walletChanged],
    assertions: [
      '同一 transactionId 只改变一次余额。',
      '余额不足时不产生负余额或部分扣减。',
      '账本可以重放对账，余额视图不能反向覆盖账本。',
    ],
    failure: '账本不可用时拒绝新交易；余额查询失败返回错误，不猜测余额。',
  ),
  ServiceCapability(
    id: 'mail.box',
    group: '业务模块',
    label: '邮件',
    summary: '系统邮件、附件和领取状态由独立 owner 管理，附件发放与邮件写入同一结果。',
    scenario: '补偿、活动奖励、交易结果和离线通知需要可追溯的邮件箱。',
    flow: '业务/运营 → MailSend（mailId 幂等）→ 邮件 owner → 附件发放 → MailDelivered。',
    details: [
      '邮件和附件领取状态是事实来源；入口只缓存未读数。',
      '同一 mailId 不重复投递；附件发放与邮件状态在同一幂等结果内。',
      '邮件可跨区，但写 owner 只在一个区域激活；其他区域读副本。',
    ],
    runtimeGap: '邮件存储、附件发放和过期清理未实现。',
    roleId: 'role.mail',
    roleName: '邮件',
    archetype: 'statefulActor',
    responsibilities: ['邮件投递', '附件领取', '过期与清理'],
    executionModel: 'Actor mailbox',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'singleThreadMailbox',
    shardKey: 'playerId',
    dataId: 'data.mail',
    dataName: '邮件',
    store: 'MongoDB',
    write: '事件追加+快照',
    recovery: '备份恢复',
    regionScope: 'global',
    placement: 'game',
    messages: [_mailSend, _mailQuery, _mailDelivered],
    assertions: [
      '同一 mailId 只投递一次。',
      '附件只领取一次，重复领取返回已领取状态。',
      '邮件写 owner 只有一个活跃区域，其他区域不静默写入。',
    ],
    failure: '邮件 owner 不可用时停止新投递；已有邮件保留并可查询，附件领取幂等。',
  ),
  ServiceCapability(
    id: 'chat.channel',
    group: '业务模块',
    label: '聊天',
    summary: '同一聊天会话按顺序保存消息，支持屏蔽、禁言、发送限频和历史查询。',
    scenario: '世界、公会、队伍和私聊需要独立于场景生命周期的消息通道。',
    flow: '入口 → 聊天命令（channelId 串行）→ 权限/频率校验 → ChatMessage 广播 → 历史查询。',
    details: [
      '按聊天会话标识 channelId 串行处理消息；用 messageId 去重，重复发送只展示一次。',
      '屏蔽、禁言和频率限制在写入前校验，不能只靠客户端。',
      '历史查询只返回当前玩家有权限看到的窗口。',
    ],
    runtimeGap: '聊天会话、消息存储、访问权限和发送限频尚未实现。',
    roleId: 'role.chat',
    roleName: '聊天',
    archetype: 'statefulActor',
    responsibilities: ['聊天消息', '权限与频率限制', '历史查询'],
    executionModel: 'Actor mailbox',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'singleThreadMailbox',
    shardKey: 'channelId',
    dataId: 'data.chat',
    dataName: '聊天消息',
    store: 'Redis',
    write: '事件追加+快照',
    recovery: '重建缓存',
    regionScope: 'regional',
    placement: 'game',
    messages: [_chatSend, _chatHistoryQuery, _chatMessage],
    assertions: [
      '同一 channelId 的消息按提交顺序展示。',
      '重复 messageId 不重复展示或计数。',
      '无权限或被禁言的发送被拒绝，不产生部分写入。',
    ],
    failure: '负责该聊天会话的服务不可用时停止接收新消息；历史查询返回最近快照，并提示数据可能不是最新的。',
  ),
  ServiceCapability(
    id: 'social.graph',
    group: '业务模块',
    label: '好友与公会',
    summary: '维护好友、黑名单和公会关系，关系变更双方一致并可跨区查询。',
    scenario: '好友邀请、公会加入/退出、举报屏蔽和跨区社交需要独立关系图。',
    flow: '入口 → 关系命令（playerId 串行）→ 双方关系更新 → FriendChanged → 视图刷新。',
    details: [
      '关系图是事实来源；在线目录只提供在线状态。',
      '请求按 requestId 幂等；双方关系要么都更新，要么都不更新。',
      '跨区查询按目录可见性过滤，不泄露不可见身份。',
    ],
    runtimeGap: '关系图、公会成员和跨区可见性未实现。',
    roleId: 'role.social',
    roleName: '好友与公会',
    archetype: 'statefulActor',
    responsibilities: ['好友与黑名单', '公会成员', '跨区可见性'],
    executionModel: 'Actor mailbox',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'singleThreadMailbox',
    shardKey: 'playerId',
    dataId: 'data.socialGraph',
    dataName: '社交关系图',
    store: 'MongoDB',
    write: '事件追加+快照',
    recovery: '备份恢复',
    regionScope: 'global',
    placement: 'game',
    messages: [_friendRequest, _friendQuery, _friendChanged],
    assertions: [
      '同一 requestId 只改变一次关系。',
      '好友/公会关系双方视图最终一致。',
      '被屏蔽或不可见的身份不出现在查询结果。',
    ],
    failure: '关系 owner 不可用时停止新邀请和公会变更；已有关系查询返回最近快照。',
  ),
  ServiceCapability(
    id: 'quest.progress',
    group: '业务模块',
    label: '任务与成就',
    summary: '按玩家串行推进任务、成就和领取状态，玩法事件可重复投递而不重复计数。',
    scenario: '主线、日常、成就和活动任务需要独立于玩法场景的进度事实来源。',
    flow: '玩法事件/入口 → 任务 owner（playerId 串行）→ 进度更新 → 领取校验 → 奖励发放。',
    details: [
      '任务进度是玩家事实来源；玩法场景只上报事件，不直接改任务。',
      '进度事件按 playerId 去重；领取按 claimId 幂等。',
      '未完成、已领取和过期任务返回稳定状态，不静默重置。',
    ],
    runtimeGap: '任务定义、进度推进、成就和领取校验未实现。',
    roleId: 'role.player',
    roleName: '任务与成就',
    archetype: 'statefulActor',
    responsibilities: ['任务进度', '成就计数', '领取校验'],
    executionModel: 'Actor mailbox',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'singleThreadMailbox',
    shardKey: 'playerId',
    dataId: 'data.progress',
    dataName: '任务与成就进度',
    store: 'PostgreSQL',
    write: '事务提交',
    recovery: '备份恢复',
    regionScope: 'regional',
    placement: 'game',
    messages: [_questAccept, _questProgress, _questClaim],
    assertions: [
      '同一 questId 不重复创建任务实例。',
      '重复进度事件不重复计数。',
      '同一 claimId 只发放一次奖励。',
    ],
    failure: '任务 owner 不可用时停止进度推进和领取；已有进度可查询，恢复后按幂等键补齐。',
  ),
  ServiceCapability(
    id: 'commerce.checkout',
    group: '业务模块',
    label: '商店结算',
    summary: '创建订单、接收支付回调并驱动发货；订单状态和支付结果可对账。',
    scenario: '内购、网页支付、礼包和退款需要订单 owner 与外部支付网关边界。',
    flow:
        '商店入口 → CheckoutStart → 订单 owner → 支付网关 → PaymentCallback 验签 → 发货/对账。',
    details: [
      '订单是支付事实来源；支付网关是外部 provider，不把回调当可信业务结果。',
      'checkoutId 和 paymentId 都幂等；回调必须验签，未知结果查询订单。',
      '发货与订单状态在同一幂等结果内，失败进入补偿而不是重复发货。',
    ],
    runtimeGap: '订单状态机、支付回调验签、发货与退款对账未实现。',
    roleId: 'role.commerce',
    roleName: '商店结算',
    archetype: 'statefulActor',
    responsibilities: ['订单状态机', '支付回调验签', '发货与退款对账'],
    executionModel: 'Actor mailbox',
    executionDomainLabel: '业务 owner',
    executionModelKey: 'singleThreadMailbox',
    shardKey: 'orderId',
    dataId: 'data.order',
    dataName: '订单',
    store: 'PostgreSQL',
    write: '事务提交',
    recovery: '备份恢复',
    regionScope: 'global',
    placement: 'game',
    messages: [_checkoutStart, _paymentCallback, _orderQuery],
    assertions: [
      '同一 checkoutId 只创建一个订单。',
      '同一 paymentId 只发货一次。',
      '未验签或金额不符的回调被拒绝，订单状态不变。',
    ],
    failure: '支付网关不可用时订单保持待支付；回调恢复后按 orderId 对账，不重复发货。',
  ),
];

/// 角色束预设；界面用它们做业务起点，能力本身仍可单独覆盖。
const serviceCapabilityBundles = <ServiceCapabilityBundle>[
  ServiceCapabilityBundle(
    id: 'blank',
    label: '空白中心',
    description: '中心只作为部署位置存在，不承担目录、匹配或协调职责。',
    capabilityIds: [],
  ),
  ServiceCapabilityBundle(
    id: 'globalActor',
    label: '全局 Actor',
    description: '按 userId 串行处理跨场景用户交互；引入持久 mailbox、状态快照和 fencing。',
    capabilityIds: ['global.userActor'],
  ),
  ServiceCapabilityBundle(
    id: 'matchmaking',
    label: '匹配与房间分配',
    description: '匹配器拥有队列，分配器拥有租约；房间状态默认仍在游戏服。',
    capabilityIds: ['match.queue', 'room.allocate'],
  ),
  ServiceCapabilityBundle(
    id: 'coordination',
    label: '协调',
    description: '注册、租约和容量分配；中心失联时已有业务继续到 TTL。',
    capabilityIds: ['coord.registry', 'coord.lease', 'coord.allocation'],
  ),
  ServiceCapabilityBundle(
    id: 'globalInfo',
    label: '全局信息',
    description: '按需启用排行查询和世界 Boss 状态管理；后者由单个 Actor 负责写入。',
    capabilityIds: ['ranking.read', 'worldBoss.state'],
  ),
  ServiceCapabilityBundle(
    id: 'mixed',
    label: '混合',
    description: '全局 Actor + 匹配/分配 + 注册 + 排行；适合中心同时承担多种职责。',
    capabilityIds: [
      'global.userActor',
      'match.queue',
      'room.allocate',
      'coord.registry',
      'ranking.read',
    ],
  ),
  ServiceCapabilityBundle(
    id: 'playerCore',
    label: '玩家核心',
    description: '玩家档案、背包、货币和任务进度；常驻玩家数据由玩家/经济 owner 串行维护。',
    capabilityIds: [
      'player.profile',
      'economy.inventory',
      'economy.wallet',
      'quest.progress',
    ],
  ),
  ServiceCapabilityBundle(
    id: 'socialCommerce',
    label: '社交与商业化',
    description: '邮件、聊天、好友/公会和商店结算；关系与订单各自拥有事实来源。',
    capabilityIds: [
      'mail.box',
      'chat.channel',
      'social.graph',
      'commerce.checkout',
    ],
  ),
];

/// 按 ID 查找能力；未知能力返回 null，由调用方保留为 gap。
ServiceCapability? serviceCapabilityById(String id) {
  for (final capability in serviceCapabilities) {
    if (capability.id == id) return capability;
  }
  return null;
}

/// 能力分组顺序；界面按此顺序展示。
const serviceCapabilityGroups = <String>[
  '中心与全局',
  '对局',
  '协调',
  '业务模块',
  '接入与治理',
];
