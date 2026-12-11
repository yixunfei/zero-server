part of 'architecture_starter.dart';

/// 一个游戏形态的架构数据表；builder 只消费此表，不按形态复制生成逻辑。
class _ArchetypeSpec {
  final String projectName;
  final String description;
  final String recipeId;
  final String primaryRoleRef;
  final String entryRoleRef;
  final String coreRequirement;
  final String realmModel;
  final String transport;
  final String connectionShape;
  final String serialization;
  final String internalFormat;
  final String sync;
  final String stateOwnerDomain;
  final String stateOwnerMode;
  final String scaleRole;
  final String scaleDimension;
  final List<String> coreRoles;
  final String acceptanceFocus;
  final int clientPort;
  final String clientEndpointName;
  final String protocolName;
  final String internalProtocolName;
  final String adminOwnerRef;
  final String biOwnerRef;
  final List<_RoleTemplate> roles;
  final List<_DataTemplate> data;
  final List<_ExecDomainTemplate> executionDomains;
  final List<_PoolTemplate> pools;
  final List<_TaskTemplate> tasks;
  final List<_LinkTemplate> links;
  final List<_ConfigSetTemplate> configSets;

  const _ArchetypeSpec({
    required this.projectName,
    required this.description,
    required this.recipeId,
    required this.primaryRoleRef,
    required this.entryRoleRef,
    required this.coreRequirement,
    required this.realmModel,
    required this.transport,
    required this.connectionShape,
    required this.serialization,
    required this.internalFormat,
    required this.sync,
    required this.stateOwnerDomain,
    required this.stateOwnerMode,
    required this.scaleRole,
    required this.scaleDimension,
    required this.coreRoles,
    required this.acceptanceFocus,
    required this.clientPort,
    required this.clientEndpointName,
    required this.protocolName,
    required this.internalProtocolName,
    required this.adminOwnerRef,
    required this.biOwnerRef,
    required this.roles,
    required this.data,
    required this.executionDomains,
    required this.pools,
    required this.tasks,
    this.links = const [],
    required this.configSets,
  });

  /// 非单体拓扑声明的独立部署键。
  ///
  /// 只有这些键会在“网关+逻辑/控制面”形态中拆成独立进程；其余角色
  /// 按其 `deploymentKey` 合并到已存在的部署，不再把每个角色的
  /// deploymentKey 都当成独立进程。后续形态可以覆盖此 getter 声明更多键。
  List<String> get topologyDeploymentKeys => const ['gateway', 'login', 'game'];
}

/// 形态中的逻辑职责与部署归属模板。
class _RoleTemplate {
  final String id;
  final String name;
  final String deploymentKey;
  final String executionModel;
  final String executionDomain;
  final String? ownerFor;
  final List<String> responsibilities;

  /// 角色承担的稳定业务能力键；能力决定职责，不从部署定位推断。
  final List<String> capabilities;

  /// 角色原型：statefulActor / coordinator / readModel / scheduler / adapter。
  final String archetype;

  /// 角色拥有的状态作用域（数据域或状态 scope）；只允许唯一活跃写 owner。
  final List<String> stateOwnerFor;

  /// 状态所有权模式：active / shard / lease / passive / stateless。
  final String stateOwnerMode;

  const _RoleTemplate(
    this.id,
    this.name,
    this.deploymentKey,
    this.executionModel,
    this.executionDomain, {
    this.ownerFor,
    this.responsibilities = const [],
    this.capabilities = const [],
    this.archetype = 'adapter',
    this.stateOwnerFor = const [],
    this.stateOwnerMode = 'active',
  });

  /// 合并同一角色来自多个能力的声明；不产生第二个角色对象。
  ///
  /// 形态角色只声明部署与执行默认值，不带业务原型；能力带来更具体的
  /// archetype 时以能力为准（`adapter` 是占位默认值）。
  _RoleTemplate merge({
    List<String> capabilities = const [],
    List<String> stateOwnerFor = const [],
    List<String> responsibilities = const [],
    String? stateOwnerMode,
    String? archetype,
  }) =>
      _RoleTemplate(
        id,
        name,
        deploymentKey,
        executionModel,
        executionDomain,
        ownerFor: ownerFor,
        responsibilities: [...this.responsibilities, ...responsibilities],
        capabilities: [...this.capabilities, ...capabilities],
        archetype: this.archetype == 'adapter'
            ? (archetype ?? this.archetype)
            : this.archetype,
        stateOwnerFor: [...this.stateOwnerFor, ...stateOwnerFor],
        stateOwnerMode: stateOwnerMode ?? this.stateOwnerMode,
      );

  /// 把既有业务角色迁移到用户显式指定的服务器节点；角色 ID、数据 owner
  /// 和状态边界保持不变，只有部署归属随拓扑改变。
  _RoleTemplate relocateTo(String deploymentKey) => _RoleTemplate(
        id,
        name,
        deploymentKey,
        executionModel,
        executionDomain,
        ownerFor: ownerFor,
        responsibilities: responsibilities,
        capabilities: capabilities,
        archetype: archetype,
        stateOwnerFor: stateOwnerFor,
        stateOwnerMode: stateOwnerMode,
      );
}

/// 形态中的数据域与候选存储策略模板。
class _DataTemplate {
  final String id;
  final String name;
  final String ownerRef;
  final String store;
  final String cache;
  final String write;
  final String recovery;
  final bool identityOnly;

  /// 数据区域作用域：`regional` 表示每个区域各自写入，`global` 表示只有
  /// 一个写区域（其余区域只能读或复制）。
  final String regionScope;

  const _DataTemplate(
    this.id,
    this.name,
    this.ownerRef,
    this.store,
    this.cache,
    this.write,
    this.recovery, {
    this.identityOnly = false,
    this.regionScope = 'global',
  });
}

/// 已按持久化开关解析的实际数据策略。
class _DataSelection {
  final String id;
  final String store;
  final String cache;
  final String write;
  final String recovery;

  const _DataSelection({
    required this.id,
    required this.store,
    required this.cache,
    required this.write,
    required this.recovery,
  });
}

/// 形态中的执行域模板。
class _ExecDomainTemplate {
  final String id;
  final String name;
  final String ownerRef;

  /// 执行模型：singleThreadMailbox / workerPool / eventLoop / scheduler /
  /// virtualThread。执行模型描述“怎么执行”，不定义业务语义。
  final String model;

  /// 分片键；为空表示不分片。
  final String? shardKey;

  /// mailbox 策略：persistent / memory。
  final String? mailbox;

  /// 状态后端：snapshotLog / eventLog / database / cache。
  final String? stateBacking;

  /// 背压策略。
  final String? backpressure;

  /// 隔离旧实例的方式。
  final String? fencing;

  const _ExecDomainTemplate(
    this.id,
    this.name,
    this.ownerRef, {
    this.model = 'workerPool',
    this.shardKey,
    this.mailbox,
    this.stateBacking,
    this.backpressure,
    this.fencing,
  });
}

/// 形态中的线程/资源池模板。
class _PoolTemplate {
  final String id;
  final String name;
  final String executionDomainRef;

  const _PoolTemplate(this.id, this.name, this.executionDomainRef);
}

/// 形态中的计划任务模板。
class _TaskTemplate {
  final String id;
  final String name;
  final String ownerRef;
  final String executionDomainRef;
  final int intervalMs;
  final bool commercialOnly;

  const _TaskTemplate(
    this.id,
    this.name,
    this.ownerRef,
    this.executionDomainRef,
    this.intervalMs, {
    this.commercialOnly = false,
  });
}

/// 形态中的额外通信链路模板。
class _LinkTemplate {
  final String id;
  final String name;
  final String sourceRef;
  final String targetRef;
  final String ownerRef;

  const _LinkTemplate(
    this.id,
    this.name,
    this.sourceRef,
    this.targetRef,
    this.ownerRef,
  );
}

/// 形态中的配置集模板。
class _ConfigSetTemplate {
  final String id;
  final String name;
  final String ownerRef;

  const _ConfigSetTemplate(this.id, this.name, this.ownerRef);
}

/// 验收案例模板；kind 使用生成门禁约定的五类场景。
class _AcceptanceSpec {
  final String kind;
  final String title;
  final List<String> steps;
  final List<String> assertions;

  const _AcceptanceSpec(this.kind, this.title, this.steps, this.assertions);
}

_ArchetypeSpec _specFor(GameArchetype archetype) => switch (archetype) {
      GameArchetype.turnBasedRoom => _roomSpec,
      GameArchetype.realtimeArena => _arenaSpec,
      GameArchetype.persistentWorld => _worldSpec,
      GameArchetype.asyncService => _asyncSpec,
    };

const _roomSpec = _ArchetypeSpec(
  projectName: '回合制房间原型',
  description: '两名玩家创建房间、准备并开始一局；服务端拒绝非法状态迁移，'
      '相同 commandId 不重复生效，断线后在同一进程内恢复房间快照。',
  recipeId: 'RECIPE-03',
  primaryRoleRef: 'role.room',
  entryRoleRef: 'role.gateway',
  coreRequirement: '提供双人房间的创建、加入、准备、开始、结算和结束流程；'
      '状态按房间串行修改，重复命令幂等，断线可恢复当前快照。',
  realmModel: '按局分配',
  transport: 'WebSocket',
  connectionShape: '玩家长连接',
  serialization: 'JSON',
  internalFormat: 'JSON',
  sync: '请求响应',
  stateOwnerDomain: 'data.room',
  stateOwnerMode: '房间 owner',
  scaleRole: 'role.room',
  scaleDimension: '按房间',
  coreRoles: ['网关', '认证', '大厅', '玩家', '匹配', '房间'],
  acceptanceFocus: '创建、加入、准备、开始、结算与结束',
  clientPort: 8080,
  clientEndpointName: '客户端长连接',
  protocolName: '客户端命令协议',
  internalProtocolName: '内部房间协议',
  adminOwnerRef: 'role.lobby',
  biOwnerRef: 'role.lobby',
  roles: [
    _RoleTemplate('role.gateway', '连接网关', 'gateway', '事件循环', 'Net IO',
        responsibilities: ['连接接入', '连接代际', '准入与限流']),
    _RoleTemplate('role.auth', '登录与会话', 'login', '请求池', '业务 owner',
        ownerFor: 'identity.access',
        responsibilities: ['身份验证', '会话生命周期', '撤销与踢旧']),
    _RoleTemplate('role.lobby', '大厅', 'game', '请求池', '业务 owner',
        responsibilities: ['在线目录', '房间列表', '进入与离开']),
    _RoleTemplate('role.match', '匹配', 'game', 'Actor mailbox', '业务 owner',
        responsibilities: ['匹配队列', '开局确认', '取消补偿']),
    _RoleTemplate('role.room', '房间状态', 'game', 'Actor mailbox', '业务 owner',
        ownerFor: 'core.gameplay',
        capabilities: const ['room.own'],
        responsibilities: ['房间生命周期', '命令幂等', '重连快照']),
    _RoleTemplate('role.player', '玩家档案', 'game', '请求池', '业务 owner',
        responsibilities: ['档案加载', '跨设备同步', '登出保存']),
  ],
  data: [
    _DataTemplate('data.room', '房间状态', 'role.room', 'Redis', '本地+Redis L2',
        '事件追加+快照', '快照',
        regionScope: 'regional'),
    _DataTemplate('data.session', '会话', 'role.auth', 'Redis', '本地+Redis L2',
        'cache-aside', '重建缓存',
        identityOnly: true, regionScope: 'regional'),
    _DataTemplate('data.account', '账号', 'role.auth', 'PostgreSQL',
        '本地+Redis L2', '事务提交', '备份恢复',
        identityOnly: true),
    _DataTemplate('data.player', '玩家档案', 'role.player', 'PostgreSQL',
        '本地+Redis L2', '事务提交', '备份恢复'),
    _DataTemplate(
        'data.audit', '审计事件', 'role.audit', '事件日志', '无缓存', '事件追加+快照', '重放'),
  ],
  executionDomains: [
    _ExecDomainTemplate('execution.net-io', '网络 IO 执行域', 'role.gateway'),
    _ExecDomainTemplate('execution.login', '登录执行域', 'role.auth'),
    _ExecDomainTemplate('execution.room', '房间执行域', 'role.room'),
    _ExecDomainTemplate('execution.data', '数据执行域', 'role.player'),
  ],
  pools: [
    _PoolTemplate('pool.net-io', '网络 IO 池', 'execution.net-io'),
    _PoolTemplate('pool.room', '房间执行池', 'execution.room'),
  ],
  tasks: [
    _TaskTemplate(
        'task.room-timeout', '房间超时推进', 'role.room', 'execution.room', 1000),
    _TaskTemplate(
        'task.settlement', '结算补偿任务', 'role.room', 'execution.room', 5000,
        commercialOnly: true),
  ],
  links: [
    _LinkTemplate(
        'link.match', '大厅到匹配', 'role.lobby', 'role.match', 'role.match'),
  ],
  configSets: [
    _ConfigSetTemplate('config.gameplay', '玩法配置', 'role.room'),
    _ConfigSetTemplate('config.operations', '运营配置', 'role.lobby'),
  ],
);

const _arenaSpec = _ArchetypeSpec(
  projectName: '实时对局原型',
  description: '玩家匹配后进入专用对局实例；服务端按固定 Tick 推进权威状态，'
      '输入带序列号和期限，超时或重复输入不改变已确认状态。',
  recipeId: 'RECIPE-05',
  primaryRoleRef: 'role.arena',
  entryRoleRef: 'role.gateway',
  coreRequirement: '提供实时权威对局的匹配、开局、输入处理、状态推进和结算；'
      '对局实例串行拥有状态，客户端预测只作为表现，服务端结果为准。',
  realmModel: '按局分配',
  transport: 'KCP',
  connectionShape: 'UDP 无连接+逻辑会话',
  serialization: 'Protobuf',
  internalFormat: 'Protobuf',
  sync: '状态快照',
  stateOwnerDomain: 'data.match',
  stateOwnerMode: '房间 owner',
  scaleRole: 'role.arena',
  scaleDimension: '按房间',
  coreRoles: ['网关', '认证', '玩家', '匹配', '场景'],
  acceptanceFocus: '匹配、开局、输入、Tick 推进与结算',
  clientPort: 9000,
  clientEndpointName: '客户端实时连接',
  protocolName: '实时对局协议',
  internalProtocolName: '内部对局协议',
  adminOwnerRef: 'role.player',
  biOwnerRef: 'role.player',
  roles: [
    _RoleTemplate('role.gateway', '连接网关', 'gateway', '事件循环', 'Net IO',
        responsibilities: ['UDP/KCP 接入', '会话映射', '输入限流']),
    _RoleTemplate('role.auth', '登录与会话', 'login', '请求池', '业务 owner',
        ownerFor: 'identity.access',
        responsibilities: ['身份验证', '对局接入凭据', '重连凭据']),
    _RoleTemplate('role.match', '匹配', 'game', 'Actor mailbox', '业务 owner',
        responsibilities: ['匹配队列', '实例分配', '取消补偿']),
    _RoleTemplate('role.arena', '对局实例', 'game', 'Actor mailbox', '业务 owner',
        ownerFor: 'core.gameplay',
        responsibilities: ['权威 Tick', '输入校验', '快照与结算']),
    _RoleTemplate('role.player', '玩家档案', 'game', '请求池', '业务 owner',
        responsibilities: ['档案加载', '战绩写入', '登录恢复']),
  ],
  data: [
    _DataTemplate('data.match', '对局状态', 'role.arena', 'Redis', '本地+Redis L2',
        '事件追加+快照', '快照',
        regionScope: 'regional'),
    _DataTemplate('data.session', '会话', 'role.auth', 'Redis', '本地+Redis L2',
        'cache-aside', '重建缓存',
        identityOnly: true, regionScope: 'regional'),
    _DataTemplate('data.account', '账号', 'role.auth', 'PostgreSQL',
        '本地+Redis L2', '事务提交', '备份恢复',
        identityOnly: true),
    _DataTemplate('data.player', '玩家档案', 'role.player', 'PostgreSQL',
        '本地+Redis L2', '事务提交', '备份恢复'),
    _DataTemplate(
        'data.audit', '对局审计', 'role.audit', '事件日志', '无缓存', '事件追加+快照', '重放'),
  ],
  executionDomains: [
    _ExecDomainTemplate('execution.net-io', '网络 IO 执行域', 'role.gateway'),
    _ExecDomainTemplate('execution.arena', '对局执行域', 'role.arena'),
    _ExecDomainTemplate('execution.login', '登录执行域', 'role.auth'),
  ],
  pools: [
    _PoolTemplate('pool.net-io', '网络 IO 池', 'execution.net-io'),
    _PoolTemplate('pool.arena', '对局执行池', 'execution.arena'),
  ],
  tasks: [
    _TaskTemplate(
        'task.arena-tick', '对局 Tick', 'role.arena', 'execution.arena', 33),
  ],
  links: [
    _LinkTemplate(
        'link.match', '匹配到对局', 'role.match', 'role.arena', 'role.match'),
  ],
  configSets: [
    _ConfigSetTemplate('config.gameplay', '对局规则配置', 'role.arena'),
  ],
);

const _worldSpec = _ArchetypeSpec(
  projectName: '持续世界原型',
  description: '玩家登录后进入常驻世界；场景和世界状态按 owner 串行修改，'
      '跨场景迁移冻结写入并校验版本，断线后可回到最近检查点。',
  recipeId: 'RECIPE-10',
  primaryRoleRef: 'role.world',
  entryRoleRef: 'role.gateway',
  coreRequirement: '提供常驻世界的登录、进入场景、移动、交互、存档和断线恢复；'
      '世界与场景状态由各自 owner 修改，跨 owner 操作通过消息完成。',
  realmModel: '大区大服+频道',
  transport: 'TCP',
  connectionShape: '玩家长连接',
  serialization: 'Protobuf',
  internalFormat: 'JSON',
  sync: '增量',
  stateOwnerDomain: 'data.world',
  stateOwnerMode: '分片 owner',
  scaleRole: 'role.world',
  scaleDimension: '按区服',
  coreRoles: ['网关', '认证', '区服目录', '玩家', '场景', '世界', '社交', '公会', '经济', '排行'],
  acceptanceFocus: '登录、进场景、移动、交互、存档与恢复',
  clientPort: 7000,
  clientEndpointName: '客户端长连接',
  protocolName: '客户端世界协议',
  internalProtocolName: '内部世界协议',
  adminOwnerRef: 'role.player',
  biOwnerRef: 'role.player',
  roles: [
    _RoleTemplate('role.gateway', '连接网关', 'gateway', '事件循环', 'Net IO',
        responsibilities: ['长连接接入', '连接代际', '流量控制']),
    _RoleTemplate('role.auth', '登录与会话', 'login', '请求池', '业务 owner',
        ownerFor: 'identity.access',
        responsibilities: ['身份验证', '会话与接入凭据', '重复登录']),
    _RoleTemplate('role.directory', '区服目录', 'game', '请求池', '业务 owner',
        responsibilities: ['区服目录', '场景路由', '实例健康']),
    _RoleTemplate('role.player', '玩家', 'game', 'Actor mailbox', '业务 owner',
        responsibilities: ['在线档案', '背包与货币', '存档']),
    _RoleTemplate('role.scene', '场景', 'game', 'Actor mailbox', '业务 owner',
        responsibilities: ['AOI', '实体移动', '场景迁移']),
    _RoleTemplate('role.world', '世界', 'game', 'Actor mailbox', '业务 owner',
        ownerFor: 'core.gameplay',
        responsibilities: ['世界状态', '分片 owner', '检查点']),
    _RoleTemplate('role.social', '社交', 'social', 'Actor mailbox', '业务 owner',
        responsibilities: ['好友', '公会', '聊天']),
    _RoleTemplate('role.match', '匹配', 'game', 'Actor mailbox', '业务 owner',
        responsibilities: ['副本匹配', '赛季对局', '跨服活动']),
    _RoleTemplate('role.economy', '经济', 'social', 'Actor mailbox', '业务 owner',
        responsibilities: ['货币', '交易', '奖励幂等']),
    _RoleTemplate('role.ranking', '排行', 'social', '请求池', '业务 owner',
        responsibilities: ['排行榜', '赛季重置', '只读索引']),
  ],
  data: [
    _DataTemplate('data.world', '世界状态', 'role.world', 'MongoDB', '本地+Redis L2',
        '事件追加+快照', '快照',
        regionScope: 'regional'),
    _DataTemplate('data.session', '会话', 'role.auth', 'Redis', '本地+Redis L2',
        'cache-aside', '重建缓存',
        identityOnly: true, regionScope: 'regional'),
    _DataTemplate('data.account', '账号', 'role.auth', 'PostgreSQL',
        '本地+Redis L2', '事务提交', '备份恢复',
        identityOnly: true),
    _DataTemplate('data.player', '玩家档案', 'role.player', 'PostgreSQL',
        '本地+Redis L2', '事务提交', '备份恢复'),
    _DataTemplate('data.inventory', '背包', 'role.player', 'MongoDB',
        '本地+Redis L2', '事件追加+快照', '备份恢复'),
    _DataTemplate('data.currency', '货币', 'role.economy', 'PostgreSQL',
        '本地+Redis L2', '事务提交', '备份恢复'),
    _DataTemplate('data.social', '社交关系', 'role.social', 'MongoDB',
        '本地+Redis L2', '事件追加+快照', '备份恢复'),
    _DataTemplate(
        'data.audit', '审计事件', 'role.audit', '事件日志', '无缓存', '事件追加+快照', '重放'),
  ],
  executionDomains: [
    _ExecDomainTemplate('execution.net-io', '网络 IO 执行域', 'role.gateway'),
    _ExecDomainTemplate('execution.world', '世界执行域', 'role.world'),
    _ExecDomainTemplate('execution.scene', '场景执行域', 'role.scene'),
    _ExecDomainTemplate('execution.social', '社交执行域', 'role.social'),
  ],
  pools: [
    _PoolTemplate('pool.net-io', '网络 IO 池', 'execution.net-io'),
    _PoolTemplate('pool.world', '世界执行池', 'execution.world'),
  ],
  tasks: [
    _TaskTemplate(
        'task.world-tick', '世界 Tick', 'role.world', 'execution.world', 100),
    _TaskTemplate(
        'task.settlement', '结算与对账', 'role.economy', 'execution.social', 5000,
        commercialOnly: true),
  ],
  links: [
    _LinkTemplate(
        'link.social', '世界到社交', 'role.world', 'role.social', 'role.social'),
    _LinkTemplate(
        'link.economy', '世界到经济', 'role.world', 'role.economy', 'role.economy'),
  ],
  configSets: [
    _ConfigSetTemplate('config.gameplay', '世界玩法配置', 'role.world'),
    _ConfigSetTemplate('config.economy', '经济配置', 'role.economy'),
  ],
);

const _asyncSpec = _ArchetypeSpec(
  projectName: '异步成长原型',
  description: '玩家通过 HTTP 命令获取离线收益、提交养成操作并领取奖励；'
      '每个命令有幂等键，服务端按可信时间计算，未知结果可查询。',
  recipeId: 'RECIPE-01',
  primaryRoleRef: 'role.player',
  entryRoleRef: 'role.api',
  coreRequirement: '提供离线收益计算、养成提交、奖励领取和跨设备存档；'
      '重复领取不重复发放，超时结果可按命令 ID 查询并按事实来源对账。',
  realmModel: '单逻辑世界',
  transport: 'HTTP/1.1',
  connectionShape: '短连接',
  serialization: 'JSON',
  internalFormat: 'JSON',
  sync: '请求响应',
  stateOwnerDomain: 'data.player',
  stateOwnerMode: '玩家 owner',
  scaleRole: 'role.player',
  scaleDimension: '按热点',
  coreRoles: ['认证', '玩家', '经济', '调度'],
  acceptanceFocus: '离线计算、提交、领取、重复请求与跨设备恢复',
  clientPort: 8080,
  clientEndpointName: '玩家 HTTP API',
  protocolName: '玩家 API 协议',
  internalProtocolName: '内部结算协议',
  adminOwnerRef: 'role.economy',
  biOwnerRef: 'role.economy',
  roles: [
    _RoleTemplate('role.auth', '登录与会话', 'login', '请求池', '业务 owner',
        ownerFor: 'identity.access', responsibilities: ['身份验证', '会话', '设备绑定']),
    _RoleTemplate('role.api', '无状态 API', 'game', '请求池', '业务 owner',
        responsibilities: ['HTTP 命令', '幂等键', '结果查询']),
    _RoleTemplate('role.player', '玩家进度', 'game', '请求池', '业务 owner',
        ownerFor: 'core.gameplay', responsibilities: ['离线收益', '养成状态', '跨设备存档']),
    _RoleTemplate('role.economy', '经济与奖励', 'game', '请求池', '业务 owner',
        responsibilities: ['奖励发放', '货币', '对账']),
    _RoleTemplate('role.scheduler', '调度', 'worker', '虚拟线程', '定时触发',
        responsibilities: ['离线结算', '补偿任务', '批处理']),
  ],
  data: [
    _DataTemplate('data.session', '会话', 'role.auth', 'Redis', '本地+Redis L2',
        'cache-aside', '重建缓存',
        identityOnly: true, regionScope: 'regional'),
    _DataTemplate('data.account', '账号', 'role.auth', 'PostgreSQL',
        '本地+Redis L2', '事务提交', '备份恢复',
        identityOnly: true),
    _DataTemplate('data.player', '玩家进度', 'role.player', 'PostgreSQL',
        '本地+Redis L2', '事务提交', '备份恢复'),
    _DataTemplate('data.inventory', '背包', 'role.player', 'MongoDB',
        '本地+Redis L2', '事件追加+快照', '备份恢复'),
    _DataTemplate('data.currency', '货币', 'role.economy', 'PostgreSQL',
        '本地+Redis L2', '事务提交', '备份恢复'),
    _DataTemplate('data.offline', '离线收益', 'role.player', 'PostgreSQL',
        '本地+Redis L2', '事务提交', '对账'),
    _DataTemplate(
        'data.audit', '审计事件', 'role.audit', '事件日志', '无缓存', '事件追加+快照', '重放'),
  ],
  executionDomains: [
    _ExecDomainTemplate('execution.net-io', 'HTTP IO 执行域', 'role.api'),
    _ExecDomainTemplate('execution.api', '业务执行域', 'role.player'),
    _ExecDomainTemplate('execution.worker', '定时执行域', 'role.scheduler'),
  ],
  pools: [
    _PoolTemplate('pool.net-io', 'HTTP IO 池', 'execution.net-io'),
    _PoolTemplate('pool.api', '业务执行池', 'execution.api'),
  ],
  tasks: [
    _TaskTemplate('task.offline-settlement', '离线结算', 'role.player',
        'execution.worker', 60000),
  ],
  configSets: [
    _ConfigSetTemplate('config.gameplay', '成长配置', 'role.player'),
    _ConfigSetTemplate('config.economy', '经济配置', 'role.economy'),
  ],
);
