import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_component_catalog.dart';
import 'identity_access_example.dart';
import 'room_lifecycle_example.dart';
import 'service_capability_catalog.dart';
import 'use_cases.dart';

part 'architecture_capability_derivation.dart';
part 'architecture_component_derivation.dart';
part 'architecture_data_derivation.dart';
part 'architecture_message_routing.dart';
part 'architecture_server_topology.dart';
part 'architecture_starter_capacity.dart';
part 'architecture_starter_specs.dart';
part 'architecture_starter_topology.dart';

/// 快速开局的游戏形态。
///
/// 形态只决定架构草案的起点，不构成需求边界；生成后的对象、选择和
/// 需求都可以继续修改。
enum GameArchetype {
  turnBasedRoom(
    label: '回合制房间',
    description: '卡牌、棋牌、战棋；按局分配，房间串行 owner，断线后同进程恢复快照。',
    sampleProjectName: '回合制房间原型',
    sampleDescription: '两名玩家创建房间、准备并开始一局；服务端拒绝非法状态迁移，'
        '相同 commandId 不重复生效，断线后在同一进程内恢复房间快照。',
    recipeId: 'RECIPE-03',
  ),
  realtimeArena(
    label: '实时对局',
    description: 'MOBA、动作、竞速；专用对局实例，服务端权威 Tick，快照与输入校验。',
    sampleProjectName: '实时对局原型',
    sampleDescription: '玩家匹配后进入专用对局实例；服务端按固定 Tick 推进权威状态，'
        '输入带序列号和期限，超时或重复输入不改变已确认状态。',
    recipeId: 'RECIPE-05',
  ),
  persistentWorld(
    label: '持续世界',
    description: 'MMO、RPG、开放世界；网关、玩家、场景、世界、社交与经济职责常驻。',
    sampleProjectName: '持续世界原型',
    sampleDescription: '玩家登录后进入常驻世界；场景和世界状态按 owner 串行修改，'
        '跨场景迁移冻结写入并校验版本，断线后可回到最近检查点。',
    recipeId: 'RECIPE-10',
  ),
  asyncService(
    label: '异步 / 放置',
    description: '离线成长、SLG、异步对战；HTTP 命令、持久事实来源和定时结算。',
    sampleProjectName: '异步成长原型',
    sampleDescription: '玩家通过 HTTP 命令获取离线收益、提交养成操作并领取奖励；'
        '每个命令有幂等键，服务端按可信时间计算，未知结果可查询。',
    recipeId: 'RECIPE-01',
  );

  const GameArchetype({
    required this.label,
    required this.description,
    required this.sampleProjectName,
    required this.sampleDescription,
    required this.recipeId,
  });

  /// 用户可读名称。
  final String label;

  /// 形态的一句话说明。
  final String description;

  /// 未命名项目使用的示例名称。
  final String sampleProjectName;

  /// 未填写原始需求时使用的示例描述。
  final String sampleDescription;

  /// 对应场景配方。
  final String recipeId;
}

/// 快速开局的规模基线。
enum ArchitectureScale {
  prototype(
    label: '原型验证',
    description: '单进程、内存状态，先验证核心玩法与接口。',
    commercial: false,
  ),
  singleRegion(
    label: '单区商业',
    description: '拆分接入、登录与游戏，加入持久化、观测、备份和基础安全。',
    commercial: true,
  ),
  multiRegion(
    label: '多区商业',
    description: '在单区商业基线上加入区域隔离、数据分布和容量边界。',
    commercial: true,
  );

  const ArchitectureScale({
    required this.label,
    required this.description,
    required this.commercial,
  });

  /// 用户可读名称。
  final String label;

  /// 规模说明。
  final String description;

  /// 是否使用商业基线。
  final bool commercial;

  /// 是否多区域。
  bool get isMultiRegion => this == ArchitectureScale.multiRegion;

  /// 快速开局未填写目标容量时使用的设计峰值 CCU。
  int get defaultPeakCcu => switch (this) {
        ArchitectureScale.prototype => 200,
        ArchitectureScale.singleRegion => 5000,
        ArchitectureScale.multiRegion => 20000,
      };

  /// 规模对应的默认可用性档位。
  AvailabilityTier get defaultAvailability => switch (this) {
        ArchitectureScale.prototype => AvailabilityTier.single,
        ArchitectureScale.singleRegion => AvailabilityTier.standard,
        ArchitectureScale.multiRegion => AvailabilityTier.multiAz,
      };

  /// 规模对应的默认部署目标。
  DeploymentTarget get defaultDeploymentTarget => switch (this) {
        ArchitectureScale.prototype => DeploymentTarget.localProcess,
        ArchitectureScale.singleRegion => DeploymentTarget.compose,
        ArchitectureScale.multiRegion => DeploymentTarget.kubernetes,
      };
}

/// 房间状态的写 owner 放在哪里。
///
/// 房间状态默认归游戏服；放到中心必须由用户显式选择，并接受容量与故障代价。
enum RoomStateOwner {
  game(label: '游戏服', description: '房间状态随对局实例部署，断线恢复走本地快照。'),
  center(label: '中心', description: '房间状态放在中心；容量、网络跳数和中心故障都会影响对局。');

  const RoomStateOwner({required this.label, required this.description});

  /// 用户可读名称。
  final String label;

  /// 放置代价说明。
  final String description;
}

/// 一次快速开局的输入。
class QuickStartRequest {
  /// 游戏形态。
  final GameArchetype archetype;

  /// 规模基线。
  final ArchitectureScale scale;

  /// 是否生成身份与会话设计。
  final bool includeIdentity;

  /// 是否使用持久化事实来源。
  final bool includePersistence;

  /// 是否生成观测与告警设计。
  final bool includeObservability;

  /// 是否生成管理与第三方集成入口。
  final bool includeOperations;

  /// 是否生成热更设计。
  final bool includeHotUpdate;

  /// 服务器拆分方式；原型规模始终按单体处理。
  final ServerTopology topology;

  /// 自定义拆分时的服务器节点；未填写时使用拓扑默认节点。
  final List<ServerSlot> serverSlots;

  /// 设计峰值 CCU；为空时按规模默认值。
  final int? peakConcurrentPlayers;

  /// 容量余量百分比；用于把峰值放大为设计容量。
  final int headroomPercent;

  /// 可用性档位；为空时按规模默认值。
  final AvailabilityTier? availability;

  /// 部署目标；为空时按规模默认值。
  final DeploymentTarget? deploymentTarget;

  /// 可选项目名称；为空时保留当前名称或使用形态示例名。
  final String? projectName;

  /// 可选原始需求描述；为空时保留当前描述或使用形态示例。
  final String? description;

  /// 业务能力选择；为空时由身份/管理面开关派生最小默认能力。
  ///
  /// 能力值来自 [serviceCapabilities] 的稳定 ID；未知值保留为 gap。
  final List<String> capabilities;

  /// 角色的可选多部署放置计划。
  ///
  /// 键为角色 ID，值为部署键或完整部署引用。列表顺序决定兼容字段
  /// `deploymentRef` 的首项；未声明的角色继续使用形态和拓扑推导的单部署。
  final Map<String, List<String>> rolePlacementPlans;

  /// 通用组件选择；为空时按持久化、观测、运营和能力消息派生推荐组件。
  ///
  /// 组件值来自 [architectureComponents] 的稳定 ID；未知值保留为 gap。
  final List<String> components;

  /// 未显式选择组件时是否按基线自动推荐。
  ///
  /// `false` 且 [components] 为空表示用户显式选择“不生成组件”；这会保留
  /// 数据/消息/集成的组件缺口，而不是把默认组件偷偷加回来。
  final bool deriveDefaultComponents;

  /// 房间状态的写 owner；默认游戏服，中心是显式高级选择。
  final RoomStateOwner roomStateOwner;

  /// 全局 Actor 分片数；0 表示按规模默认值（原型 1、单区 4、多区 8）。
  final int actorShardCount;

  /// 全局 Actor mailbox 是否持久；默认统一持久，原型运行时映射到内存队列。
  final bool persistentActorMailbox;

  const QuickStartRequest({
    required this.archetype,
    required this.scale,
    this.includeIdentity = true,
    this.includePersistence = false,
    this.includeObservability = false,
    this.includeOperations = false,
    this.includeHotUpdate = false,
    this.topology = ServerTopology.gatewayLogic,
    this.serverSlots = const [],
    this.peakConcurrentPlayers,
    this.headroomPercent = 30,
    this.availability,
    this.deploymentTarget,
    this.projectName,
    this.description,
    this.capabilities = const [],
    this.rolePlacementPlans = const {},
    this.components = const [],
    this.deriveDefaultComponents = true,
    this.roomStateOwner = RoomStateOwner.game,
    this.actorShardCount = 0,
    this.persistentActorMailbox = true,
  });

  QuickStartRequest copyWith({
    GameArchetype? archetype,
    ArchitectureScale? scale,
    bool? includeIdentity,
    bool? includePersistence,
    bool? includeObservability,
    bool? includeOperations,
    bool? includeHotUpdate,
    ServerTopology? topology,
    List<ServerSlot>? serverSlots,
    int? peakConcurrentPlayers,
    int? headroomPercent,
    AvailabilityTier? availability,
    DeploymentTarget? deploymentTarget,
    String? projectName,
    String? description,
    List<String>? capabilities,
    Map<String, List<String>>? rolePlacementPlans,
    List<String>? components,
    bool? deriveDefaultComponents,
    RoomStateOwner? roomStateOwner,
    int? actorShardCount,
    bool? persistentActorMailbox,
  }) =>
      QuickStartRequest(
        archetype: archetype ?? this.archetype,
        scale: scale ?? this.scale,
        includeIdentity: includeIdentity ?? this.includeIdentity,
        includePersistence: includePersistence ?? this.includePersistence,
        includeObservability: includeObservability ?? this.includeObservability,
        includeOperations: includeOperations ?? this.includeOperations,
        includeHotUpdate: includeHotUpdate ?? this.includeHotUpdate,
        topology: topology ?? this.topology,
        serverSlots: serverSlots ?? this.serverSlots,
        peakConcurrentPlayers:
            peakConcurrentPlayers ?? this.peakConcurrentPlayers,
        headroomPercent: headroomPercent ?? this.headroomPercent,
        availability: availability ?? this.availability,
        deploymentTarget: deploymentTarget ?? this.deploymentTarget,
        projectName: projectName ?? this.projectName,
        description: description ?? this.description,
        capabilities: capabilities ?? this.capabilities,
        rolePlacementPlans: rolePlacementPlans ?? this.rolePlacementPlans,
        components: components ?? this.components,
        deriveDefaultComponents:
            deriveDefaultComponents ?? this.deriveDefaultComponents,
        roomStateOwner: roomStateOwner ?? this.roomStateOwner,
        actorShardCount: actorShardCount ?? this.actorShardCount,
        persistentActorMailbox:
            persistentActorMailbox ?? this.persistentActorMailbox,
      );
}

/// 从游戏形态、规模和基线生成可逐项修改的架构草案。
///
/// 生成结果是“待确认”的设计建议，并显式记录 `quickStart` 来源和目录版本；
/// 它不新增生成 profile，也不改变生成就绪度门禁。
class ArchitectureStarterUseCase {
  /// 用于写入带来源的场景参考。
  final ScenarioPresetUseCase scenarioPreset;

  const ArchitectureStarterUseCase({
    this.scenarioPreset = const ScenarioPresetUseCase(),
  });

  /// 按 [request] 预览生成时会出现的角色，供部署选择使用。
  ///
  /// 返回不可变、按生成顺序排列的 ID/名称列表；所有形态均至少包含一个角色。
  /// 与完整生成共用角色派生规则，只计算模板，不创建蓝图对象、不读写外部状态，
  /// 不修改输入；各次调用独立，可安全并发使用。
  List<({String id, String name})> previewRoles({
    required QuickStartRequest request,
  }) {
    final builder = _StarterBuilder(
      base: const BlueprintDocument(
        project: ProjectSpec(id: 'role-preview', name: ''),
      ),
      catalog: const CatalogSnapshot(version: '', categories: [], options: []),
      request: request,
      scenarioPreset: scenarioPreset,
    );
    return List.unmodifiable([
      for (final role in builder._roleTemplates) (id: role.id, name: role.name),
    ]);
  }

  /// 同步、纯计算；不写盘、不读取时钟，不修改输入。
  ///
  /// 用例返回完整替换后的草案；调用方负责在已有需求/架构/配置/来源时先取得
  /// 用户确认，本用例不会静默合并两套结构。
  BlueprintDocument apply({
    required BlueprintDocument blueprint,
    required CatalogSnapshot catalog,
    required QuickStartRequest request,
  }) =>
      _StarterBuilder(
        base: blueprint,
        catalog: catalog,
        request: request,
        scenarioPreset: scenarioPreset,
      ).build();
}

/// 把形态 spec 展开为可编辑蓝图；所有对象和选择默认保持待确认。
class _StarterBuilder {
  _StarterBuilder({
    required this.base,
    required this.catalog,
    required this.request,
    required this.scenarioPreset,
  });

  final BlueprintDocument base;
  final CatalogSnapshot catalog;
  final QuickStartRequest request;
  final ScenarioPresetUseCase scenarioPreset;

  late final _ArchetypeSpec _spec = _specFor(request.archetype);

  final _regions = <BlueprintObject>[];
  final _roles = <BlueprintObject>[];
  final _deployments = <BlueprintObject>[];
  final _instanceGroups = <BlueprintObject>[];
  final _endpoints = <BlueprintObject>[];
  final _links = <BlueprintObject>[];
  final _protocols = <BlueprintObject>[];
  final _dataDomains = <BlueprintObject>[];
  final _configSets = <BlueprintObject>[];
  final _executionDomains = <BlueprintObject>[];
  final _pools = <BlueprintObject>[];
  final _tasks = <BlueprintObject>[];
  final _integrations = <BlueprintObject>[];
  final _environments = <BlueprintObject>[];

  final _extraRoles = <_RoleTemplate>[];
  final _placements = <BlueprintObject>[];
  final _messageContracts = <BlueprintObject>[];
  final _components = <BlueprintObject>[];
  final _linkIds = <String>{};
  final _linkSlots = <String, ServerSlot>{};
  final _linkEndpoints = <String, (String, String)>{};
  final _linkPorts = <String, (String?, String?)>{};
  final _messageLinkRefs = <String, List<String>>{};
  final _internalLinkIds = <String>[];
  final _dataSelections = <_DataSelection>[];
  final _selections = <Selection>[];
  final _configuration = <ConfigValue>[];
  final _requirements = <RequirementNode>[];
  final _acceptances = <AcceptanceCase>[];
  final _objectIds = <String>{};
  final _selectionKeys = <String>{};
  final _configKeys = <String>{};
  final _diagnostics = <Diagnostic>[];
  final _capabilityEndpointGaps = <String>{};
  Map<String, _ServerProfile>? _serverProfileCache;

  late final List<ServerSlot> _activeSlots = _resolveServerSlots();
  late final _CapabilityPlan _capability = _resolveCapabilityPlan();
  late final List<String> _componentIds = _resolveComponentIds();
  late final List<_RoleTemplate> _roleTemplates = _resolveRoleTemplates();

  /// 显式角色放置解析；缺失部署目标时记录 PLACEMENT-01，绝不静默回落到
  /// 业务进程。解析在生成部署和角色之前完成，保证部署 roleRefs、实例组与
  /// 角色 placement 来自同一份事实。
  late final Map<String, List<String>> _rolePlacementRefs =
      _resolvePlacements();
  late final Map<String, String> _roleDeploymentRefs = {
    for (final entry in _rolePlacementRefs.entries)
      if (entry.value.isNotEmpty) entry.key: entry.value.first,
  };
  late final List<_ExecDomainTemplate> _allExecutionDomains =
      _resolveExecutionDomains();
  late final _CapacityPlan _capacity = _CapacityPlan(
    archetype: request.archetype,
    scale: _scale,
    regionCount: _scale.isMultiRegion ? 2 : 1,
    monolith: _monolith,
    peakCcu: request.peakConcurrentPlayers,
    headroomPercent: request.headroomPercent,
    availability: request.availability,
    target: request.deploymentTarget,
  );

  ArchitectureScale get _scale => request.scale;
  bool get _commercial => _scale.commercial;
  bool get _persistent => request.includePersistence;
  bool get _monolith =>
      !_commercial || request.topology == ServerTopology.monolith;
  String get _projectId => base.project.id;
  String get _environmentId =>
      _commercial ? 'environment.production' : 'environment.local';

  /// 全局 Actor 分片数；0 表示按规模默认值（原型 1、单区 4、多区 8）。
  int get _actorShardCount => request.actorShardCount > 0
      ? request.actorShardCount
      : switch (_scale) {
          ArchitectureScale.prototype => 1,
          ArchitectureScale.singleRegion => 4,
          ArchitectureScale.multiRegion => 8,
        };

  String get _projectName {
    final requested = request.projectName?.trim();
    final sampleNames = GameArchetype.values
        .map((archetype) => archetype.sampleProjectName)
        .toSet();
    if (requested != null &&
        requested.isNotEmpty &&
        requested != '新的游戏原型' &&
        !sampleNames.contains(requested)) {
      return requested;
    }
    final current = base.project.name.trim();
    if (current.isEmpty || current == '新的游戏原型') {
      return _spec.projectName;
    }
    return base.project.name;
  }

  String get _description {
    final requested = request.description?.trim();
    if (requested != null && requested.isNotEmpty) return requested;
    final current = base.requirements.rawDescription.trim();
    if (current.isNotEmpty) return current;
    return _spec.description;
  }

  BlueprintDocument build() {
    _buildRegion();
    _buildDeployments();
    _buildComponents();
    _buildRoles();
    _buildPlacements();
    _buildInstanceGroups();
    _buildEndpoints();
    _buildIntegrations();
    _buildLinks();
    _buildProtocols();
    // 消息合同必须在路由之后生成：linkRefs/linkRoutes 来自实际端点对，
    // 不能在路由尚未建立时退回到单条入口链路。
    _buildMessageContracts();
    _buildData();
    _linkComponentReferences();
    _buildConfigSets();
    _buildExecutionDomains();
    _buildPools();
    _buildTasks();
    _buildEnvironment();
    _buildRequirements();
    _buildSelections();
    _buildConfiguration();

    var document = _document();
    if (catalog.recipes.any((recipe) => recipe.id == _spec.recipeId)) {
      document = scenarioPreset.apply(
        blueprint: document,
        catalog: catalog,
        recipeId: _spec.recipeId,
      );
    }
    return _withQuickStartExtension(document);
  }

  void _buildRegion() {
    _object(
      'realm.primary',
      'realm',
      _commercial ? '主区服' : '本地原型区服',
      ScopeKind.realm,
      target: _regions,
      attributes: {
        'model': _spec.realmModel,
        'region': _scale.isMultiRegion ? 'multi-region' : 'single-region',
        'status': 'draft',
      },
    );
    if (_scale.isMultiRegion) {
      _object(
        'realm.secondary',
        'realm',
        '第二区域',
        ScopeKind.realm,
        target: _regions,
        attributes: {
          'model': _spec.realmModel,
          'region': 'secondary',
          'status': 'draft',
        },
      );
    }
  }

  void _buildDeployments() {
    for (var index = 0; index < _activeSlots.length; index++) {
      final slot = _activeSlots[index];
      final roles = _roleTemplates
          .where((role) =>
              _rolePlacementRefs[role.id]?.contains('deployment.${slot.key}') ??
              false)
          .map((role) => role.id)
          .toList(growable: false);
      final profile = _profileFor(slot, index);
      _deployment(
        'deployment.${slot.key}',
        _slotName(slot),
        replicas: _capacity.replicasFor(slot),
        budget: _capacity.budgetFor(slot),
        roleRefs: roles,
        serverPosition: slot.position.name,
        internalTransport: slot.transport,
        serviceSecurity: slot.security,
        exposure: profile.exposure,
        externalProtocol: profile.protocol,
        externalPort: profile.port,
        restriction: profile.restriction,
        logicRole: profile.logicRole,
        logicRoles: profile.logicRoles,
        hotUpdate: slot.hotUpdate,
        listeners: [
          for (final listener in profile.listeners) listener.toJson()
        ],
        endpointRefs: profile.endpointRefs,
        capacityPerReplica: _capacity.capacityPerReplica(slot),
        replicaBasis: _capacity.replicaBasis(slot),
        zoneSpread: _capacity.availability.zoneSpread &&
            _capacity.replicasFor(slot) > 1,
        regionRefs: _capacity.regionRefs,
        availabilityTier: _capacity.availability.name,
        emptyDeployment: roles.isEmpty,
      );
    }
  }

  String _deploymentName(String key) => switch (key) {
        'gateway' => '接入网关',
        'login' => '登录与会话',
        'center' => '中心协调',
        'game' => switch (request.archetype) {
            GameArchetype.turnBasedRoom => '游戏逻辑',
            GameArchetype.realtimeArena => '对局实例',
            GameArchetype.persistentWorld => '世界与场景',
            GameArchetype.asyncService => '无状态 API',
          },
        'social' => '社交与经济',
        'worker' => '定时与批处理',
        'admin' => 'GM 管理后台',
        'observability' => '观测与运维',
        _ => key,
      };

  void _buildRoles() {
    for (final role in _roleTemplates) {
      final slot = _slotForRole(role.id);
      _role(
        role.id,
        role.name,
        deploymentRef: _roleDeploymentRefs[role.id]!,
        placementRefs: _rolePlacementRefs[role.id]!,
        executionModel: role.executionModel,
        executionDomain: role.executionDomain,
        ownerFor: role.ownerFor,
        responsibilities: role.responsibilities,
        capabilities: role.capabilities,
        archetype: role.archetype,
        stateOwnerFor: role.stateOwnerFor,
        stateOwnerMode:
            role.stateOwnerFor.isEmpty ? 'stateless' : role.stateOwnerMode,
        serverPosition: slot?.position.name,
      );
    }
  }

  void _buildInstanceGroups() {
    for (final slot in _activeSlots) {
      final roles = _roleTemplates
          .where((role) =>
              _rolePlacementRefs[role.id]?.contains('deployment.${slot.key}') ??
              false)
          .map((role) => role.id)
          .toList(growable: false);
      if (roles.isEmpty) continue;
      _instanceGroup(
        'instanceGroup.${slot.key}',
        '${_slotName(slot)}实例组',
        deploymentRef: 'deployment.${slot.key}',
        roleRefs: roles,
        count: _capacity.replicasFor(slot),
        regionRefs: _capacity.regionRefs,
      );
    }
  }

  void _buildEndpoints() {
    final entryDeployment = _deploymentForRole(_spec.entryRoleRef);
    final entryProfile = _profileForDeployment(entryDeployment);
    _endpoint(
      'endpoint.client',
      _spec.clientEndpointName,
      port: entryProfile?.port ?? _spec.clientPort,
      transport: entryProfile?.protocol ?? _spec.transport,
      deploymentRef: entryDeployment,
      exposure: _endpointExposure(entryProfile?.exposure),
      restriction: entryProfile?.restriction,
    );
    final adminDeployment = _adminDeploymentRef;
    if (adminDeployment != null) {
      final adminProfile = _profileForDeployment(adminDeployment);
      // 管理面与业务入口共进程时，profile.protocol/exposure 描述的是
      // 客户端监听；管理端点必须从独立的 admin 监听读取真实协议和访问范围。
      final adminListener = adminProfile?.listeners
          .where((listener) => listener.kind == 'admin')
          .firstOrNull;
      _endpoint(
        'endpoint.admin',
        '管理 HTTP',
        port: adminListener?.port ??
            adminProfile?.adminPort ??
            adminProfile?.port ??
            _spec.clientPort + 1,
        transport: adminListener?.protocol ?? 'HTTP/1.1',
        deploymentRef: adminDeployment,
        exposure: _endpointExposure(
          adminListener?.exposure ?? adminProfile?.exposure,
        ),
        restriction: adminListener?.restriction ?? adminProfile?.restriction,
      );
    }
    // 非入口、非管理面的服务器也可以显式对外；此时必须有独立的外部入口，
    // 不能借用客户端的 endpoint.client，否则两台服务器共享一个端点事实。
    for (var index = 0; index < _activeSlots.length; index++) {
      final slot = _activeSlots[index];
      final profile = _profileFor(slot, index);
      if (profile.exposure != ServerExposure.external) continue;
      if (profile.deploymentRef == entryDeployment ||
          profile.deploymentRef == adminDeployment) {
        continue;
      }
      _endpoint(
        'endpoint.external.${slot.key}',
        '${_slotName(slot)}外部入口',
        port: profile.port,
        transport: profile.protocol,
        deploymentRef: profile.deploymentRef,
        exposure: 'public',
        restriction: profile.restriction,
      );
    }
  }

  /// 暴露方式到端点暴露字段的映射；端点字段沿用既有 public/loopback 语义。
  String _endpointExposure(String? exposure) => switch (exposure) {
        ServerExposure.external => 'public',
        ServerExposure.loopback => 'loopback',
        ServerExposure.internal => 'internal',
        _ => 'public',
      };

  void _buildIntegrations() {
    if (request.includeOperations || _hasRoleTemplate('role.admin')) {
      _integration(
        'integration.admin',
        'GM 管理接口',
        ownerRef:
            _hasRoleTemplate('role.admin') ? 'role.admin' : _spec.adminOwnerRef,
      );
    }
    if (request.includeObservability) {
      _integration(
        'integration.bi',
        'BI 事件出口',
        ownerRef: _spec.biOwnerRef,
        direction: 'outbound',
      );
    }
    if (_capability.capabilities.any(
      (capability) => capability.id == 'commerce.checkout',
    )) {
      _integration(
        'integration.payment',
        '支付网关回调',
        ownerRef: _hasRoleTemplate('role.commerce')
            ? 'role.commerce'
            : _spec.primaryRoleRef,
        componentRef: _componentIds.contains('component.paymentGateway')
            ? 'component.paymentGateway'
            : null,
        requiresComponent: true,
      );
    }
  }

  void _buildProtocols() {
    _protocol(
      'protocol.client',
      _spec.protocolName,
      linkRefs: const ['link.client'],
      format: _spec.serialization,
      sync: _spec.sync,
    );
    _protocol(
      'protocol.internal',
      _spec.internalProtocolName,
      linkRefs: List.unmodifiable(_internalLinkIds),
      format: _spec.internalFormat,
      sync: '请求响应',
    );
    if (_adminDeploymentRef != null) {
      _protocol(
        'protocol.admin',
        '管理接口协议',
        linkRefs: const ['link.admin'],
        format: 'JSON',
        sync: '请求响应',
      );
    }
  }

  void _buildLinks() {
    _link(
      'link.client',
      '客户端接入',
      sourceRef: 'endpoint.client',
      targetRef: _spec.entryRoleRef,
      ownerRef: _spec.entryRoleRef,
      protocolRef: 'protocol.client',
    );
    if (_hasRoleTemplate('role.auth')) {
      _serverLink(
        'link.login',
        '登录与准入',
        sourceRef: _spec.entryRoleRef,
        targetRef: 'role.auth',
        ownerRef: 'role.auth',
        slot: _slotForRole('role.auth'),
      );
    }
    _serverLink(
      'link.game',
      '接入到核心职责',
      sourceRef: _spec.entryRoleRef,
      targetRef: _spec.primaryRoleRef,
      ownerRef: _spec.primaryRoleRef,
      slot: _slotForRole(_spec.primaryRoleRef),
    );
    // 身份开启时认证职责必须能写账号/会话数据；链路显式表达写路径，
    // 不再让数据 owner 关系停留在隐式约定。数据域在 _buildData 阶段创建，
    // 这里只依赖形态模板声明，避免依赖构建顺序。
    if (_hasRoleTemplate('role.auth')) {
      _serverLink(
        'link.auth-account',
        '认证到账号数据',
        sourceRef: 'role.auth',
        targetRef: 'data.account',
        ownerRef: 'role.auth',
        slot: _slotForRole('role.auth'),
      );
      _serverLink(
        'link.auth-session',
        '认证到会话数据',
        sourceRef: 'role.auth',
        targetRef: 'data.session',
        ownerRef: 'role.auth',
        slot: _slotForRole('role.auth'),
      );
    }
    _link(
      'link.data',
      '核心职责到数据',
      sourceRef: _spec.primaryRoleRef,
      targetRef: _spec.stateOwnerDomain,
      ownerRef: _spec.primaryRoleRef,
    );
    for (final link in _spec.links) {
      _serverLink(
        link.id,
        link.name,
        sourceRef: link.sourceRef,
        targetRef: link.targetRef,
        ownerRef: link.ownerRef,
        slot: _slotForRole(link.targetRef),
      );
    }
    // 中心只是部署位置；没有显式角色落位时不生成中心链路。
    if (_hasRoleTemplate('role.admin')) {
      final adminSlot = _slotForRole('role.admin');
      _serverLink(
        'link.admin',
        'GM 管理入口',
        sourceRef: 'endpoint.admin',
        targetRef: 'role.admin',
        ownerRef: 'role.admin',
        slot: adminSlot,
        protocolRef: 'protocol.admin',
      );
      // 管理面到业务对象的链路独立建模；玩家会话不经过这些链路。
      if (_hasRoleTemplate('role.auth')) {
        _serverLink(
          'link.admin-account',
          '管理到账号运营',
          sourceRef: 'role.admin',
          targetRef: 'role.auth',
          ownerRef: 'role.admin',
          slot: adminSlot,
        );
        _serverLink(
          'link.admin-session',
          '管理到会话运营',
          sourceRef: 'role.admin',
          targetRef: 'data.session',
          ownerRef: 'role.admin',
          slot: adminSlot,
        );
      }
      _serverLink(
        'link.admin-audit',
        '管理到审计',
        sourceRef: 'role.admin',
        targetRef: 'role.audit',
        ownerRef: 'role.audit',
        slot: adminSlot,
      );
    }
    if (_hasRoleTemplate('role.observability')) {
      _serverLink(
        'link.observability',
        '业务到观测',
        sourceRef: _spec.primaryRoleRef,
        targetRef: 'role.observability',
        ownerRef: 'role.observability',
        slot: _slotForRole('role.observability'),
      );
    }
    // 能力角色需要显式链路承载消息；已有链路（登录/管理/观测/形态链路）
    // 优先复用，不重复造链路。链路只负责传输，语义在消息契约上。
    for (final entry in _capability.linkIds.entries) {
      if (_linkIds.contains(entry.value)) continue;
      final roleId = entry.key;
      final deploymentRef = _roleDeploymentRefs[roleId];
      if (deploymentRef == null) continue;
      final sameProcess =
          _roleDeploymentRefs[_spec.entryRoleRef] == deploymentRef;
      // 同部署角色之间的链路是进程内调用，不能标注成跨进程 gRPC；
      // 链路只描述传输，语义仍在消息契约上。
      final slot = sameProcess
          ? ServerSlot(
              key: 'local-$roleId',
              name: '同进程',
              position: ServerPosition.business,
              transport: '同进程调用',
              security: '网络隔离',
            )
          : _slotForDeployment(deploymentRef);
      _serverLink(
        entry.value,
        '接入到${_roleName(roleId)}',
        sourceRef: _spec.entryRoleRef,
        targetRef: roleId,
        ownerRef: roleId,
        slot: slot,
      );
    }
    for (final role in _extraRoles) {
      if (role.id == 'role.admin' ||
          role.id == 'role.center' ||
          role.id == 'role.audit' ||
          role.id == 'role.observability') {
        continue;
      }
      _serverLink(
        'link.${role.id.split('.').last}',
        '接入到${role.name}',
        sourceRef: _spec.entryRoleRef,
        targetRef: role.id,
        ownerRef: role.id,
        slot: _slotForRole(role.id),
      );
    }
    if (request.includeObservability) {
      _link(
        'link.bi',
        '业务事件到 BI',
        sourceRef: _spec.biOwnerRef,
        targetRef: 'integration.bi',
        ownerRef: _spec.biOwnerRef,
      );
    }
    // 最后按消息端点派生传输链路，并把契约端口与承载消息写回链路。
    _routeMessages();
    _decorateLinks();
    // 统一解析链路两端的服务器、协议、端口与验证方式；放在最后执行，
    // 保证消息路由新建的链路也拿到同一份服务器配置。
    _applyServerTopology();
  }

  void _serverLink(
    String id,
    String name, {
    required String sourceRef,
    required String targetRef,
    required String ownerRef,
    required ServerSlot? slot,
    String? protocolRef,
    String? sourcePlacementRef,
    String? targetPlacementRef,
  }) {
    final isServerLink =
        sourceRef.startsWith('role.') && targetRef.startsWith('role.');
    _link(
      id,
      name,
      sourceRef: sourceRef,
      targetRef: targetRef,
      ownerRef: ownerRef,
      protocolRef: protocolRef ?? (isServerLink ? 'protocol.internal' : null),
      sourcePlacementRef: sourcePlacementRef,
      targetPlacementRef: targetPlacementRef,
    );
    if (isServerLink) {
      _internalLinkIds.add(id);
      if (slot != null) _linkSlots[id] = slot;
    }
  }

  void _buildConfigSets() {
    for (final configSet in _spec.configSets) {
      _configSet(
        configSet.id,
        configSet.name,
        ownerRef: configSet.ownerRef,
        deploymentRef: _roleDeploymentRefs[configSet.ownerRef],
      );
    }
  }

  void _buildExecutionDomains() {
    for (final domain in _allExecutionDomains) {
      _executionDomain(
        domain.id,
        domain.name,
        ownerRef: domain.ownerRef,
        model: domain.model,
        shardKey: domain.shardKey,
        mailbox: domain.mailbox,
        stateBacking: domain.stateBacking,
        backpressure: domain.backpressure,
        fencing: domain.fencing,
      );
    }
  }

  void _buildPools() {
    for (final pool in _spec.pools) {
      _pool(pool.id, pool.name, executionDomainRef: pool.executionDomainRef);
    }
  }

  void _buildTasks() {
    final tasks = [
      for (final task in _spec.tasks)
        if (!task.commercialOnly || _commercial) task,
    ];
    for (final task in tasks) {
      _task(
        task.id,
        task.name,
        ownerRef: task.ownerRef,
        executionDomainRef: task.executionDomainRef,
        intervalMs: task.intervalMs,
        deploymentRef: _roleDeploymentRefs[task.ownerRef],
      );
    }
    if (request.includeHotUpdate) {
      final primaryTask = tasks.firstOrNull;
      final hotUpdateOwner =
          _hasRoleTemplate('role.admin') ? 'role.admin' : _spec.adminOwnerRef;
      final targets = _hotUpdateTargets;
      final allDeployments = [
        for (final profile in _serverProfiles.values) profile.deploymentRef,
      ];
      _task(
        'task.hot-update',
        '热更发布任务',
        ownerRef: hotUpdateOwner,
        executionDomainRef:
            primaryTask?.executionDomainRef ?? _allExecutionDomains.first.id,
        intervalMs: 60000,
        deploymentRef: _roleDeploymentRefs[hotUpdateOwner],
        targetScope: targets.length == allDeployments.length &&
                allDeployments.every(targets.contains)
            ? 'all'
            : 'selected',
        targetDeploymentRefs: targets,
      );
    }
  }

  void _buildEnvironment() {
    _environment(
      _environmentId,
      _commercial ? '生产环境' : '本地环境',
      mode: _commercial ? _capacity.target.catalogValue : '本地进程',
      limits: _capacity.environmentLimits(_activeSlots),
      regionCount: _capacity.regionCount,
      availabilityTier: _capacity.availability.name,
      deploymentTarget: _capacity.target.name,
    );
  }

  void _buildRequirements() {
    _requirement(
      id: 'core.gameplay',
      description: _spec.coreRequirement,
      ownerRef: _spec.primaryRoleRef,
      capability: request.archetype == GameArchetype.turnBasedRoom
          ? roomLifecycleCapabilityId
          : null,
      stateRef: 'state.${request.archetype.name}.lifecycle',
      constraints: [
        'constraint.${request.archetype.name}.acceptance=${_spec.acceptanceFocus}',
        if (_commercial)
          'constraint.${request.archetype.name}.durability=review-required',
      ],
      acceptance: _coreAcceptance,
    );
    if (request.includeIdentity) {
      _requirement(
        id: 'identity.access',
        description: _commercial
            ? '提供账号、OIDC 与本地 guest 的可组合身份接入；会话可撤销、可轮换，'
                '重复登录按区服策略处理。'
            : '提供本地 guest 身份和进程内会话；会话过期、撤销和重复使用均可观察。',
        ownerRef: 'role.auth',
        capability: request.archetype == GameArchetype.turnBasedRoom
            ? identityAccessCapabilityId
            : null,
        stateRef: 'state.identity.session',
        constraints: [
          'constraint.identity.session=ttl+revocation',
          if (_commercial) 'constraint.identity.provider=account+oidc',
        ],
        acceptance: _identityAcceptance,
      );
    }
    if (request.includeOperations) {
      _requirement(
        id: 'admin.operations',
        description: '提供独立 GM 后台入口、账号管理功能、RBAC、审批、dry-run 与审计；'
            '后台操作与玩家登录会话分离，高风险操作必须留下可追溯记录。',
        ownerRef: 'role.admin',
        capability: 'CAP.ADMIN_OPERATIONS',
        stateRef: 'state.admin.operation',
        constraints: [
          'constraint.admin.audit=required',
          'constraint.admin.authorization=rbac+approval',
          'constraint.admin.account=gm-operation',
        ],
        acceptance: _adminAcceptance,
      );
    }
    // 业务能力需求：每条能力一个需求节点 + 四类验收；断言来自能力不变量。
    _requirements.addAll(_capability.requirements);
    _acceptances.addAll(_capability.acceptances);
  }

  void _requirement({
    required String id,
    required String description,
    required String ownerRef,
    required String? capability,
    required String stateRef,
    required List<String> constraints,
    required List<_AcceptanceSpec> acceptance,
  }) {
    final acceptanceCases = [
      for (final item in acceptance)
        AcceptanceCase(
          id: '$id.acceptance.${item.kind}',
          requirementRef: id,
          title: item.title,
          kind: item.kind,
          steps: item.steps,
          assertions: item.assertions,
        ),
    ];
    _requirements.add(
      RequirementNode(
        id: id,
        description: description,
        decision: DecisionState.pending,
        ownerRef: ownerRef,
        stateRefs: [stateRef],
        constraintRefs: constraints,
        acceptanceRefs: [for (final item in acceptanceCases) item.id],
        attributes: {
          if (capability != null) 'verticalCapabilityRef': capability,
          'quickStartArchetype': request.archetype.name,
          'reviewStatus': 'draft',
        },
      ),
    );
    _acceptances.addAll(acceptanceCases);
  }

  List<_AcceptanceSpec> get _coreAcceptance => [
        _AcceptanceSpec(
          'positive',
          '${request.archetype.label}主流程成功',
          ['按正常流程进入${_spec.acceptanceFocus}', '提交最终操作'],
          ['状态按合法顺序变化', '响应包含可核对的结果或快照'],
        ),
        _AcceptanceSpec(
          'invalid',
          '拒绝非法状态或非法输入',
          ['在错误阶段提交操作', '提交越权或畸形参数'],
          ['返回稳定错误码', '状态不发生部分修改'],
        ),
        _AcceptanceSpec(
          'duplicate',
          '重复请求不重复生效',
          ['提交一次成功命令', '使用同一幂等键再次提交'],
          ['返回原结果或明确的幂等响应', '业务副作用只发生一次'],
        ),
        _AcceptanceSpec(
          'recovery',
          '断线或进程内恢复',
          ['保存恢复所需标识', '断开后重新连接', '查询当前状态'],
          ['恢复结果与断线前一致', '不可恢复时返回明确原因'],
        ),
        _AcceptanceSpec(
          'unknownResult',
          '结果未知时可查询',
          ['提交命令但不等待原响应', '按命令 ID 查询结果'],
          ['不会自动重试产生二次副作用', '返回已记录结果或未知状态'],
        ),
      ];

  List<_AcceptanceSpec> get _adminAcceptance => [
        _AcceptanceSpec(
          'positive',
          'GM 账号运营成功并留下审计',
          ['管理员通过受控入口提交账号操作', '完成审批后执行'],
          ['操作结果可核对', '审计记录包含操作者、目标和审批来源'],
        ),
        _AcceptanceSpec(
          'invalid',
          '拒绝无权限或缺少审批的操作',
          ['使用无权限管理员提交操作', '跳过审批直接执行'],
          ['返回稳定权限错误', '业务状态和账号数据不发生变化'],
        ),
        _AcceptanceSpec(
          'duplicate',
          '重复 GM 命令不重复生效',
          ['提交一次成功命令', '使用同一幂等键再次提交'],
          ['返回原结果或明确的幂等响应', '账号资产只变化一次'],
        ),
        _AcceptanceSpec(
          'recovery',
          '审批或审计不可用时安全失败',
          ['停止审计出口', '提交高风险账号操作'],
          ['操作被拒绝或进入明确隔离状态', '恢复后仍可查询处理结果'],
        ),
        _AcceptanceSpec(
          'unknownResult',
          'GM 操作结果未知可查询',
          ['提交操作但不等待响应', '按操作 ID 查询结果'],
          ['不会自动重复执行', '返回已记录结果或未知状态'],
        ),
      ];

  List<_AcceptanceSpec> get _identityAcceptance => [
        _AcceptanceSpec(
          'positive',
          '身份建立与有效会话',
          ['使用 guest 或账号完成认证', '携带会话访问受保护命令'],
          ['返回不透明会话标识', '受保护命令能解析出正确身份'],
        ),
        _AcceptanceSpec(
          'invalid',
          '拒绝伪造或过期会话',
          ['使用伪造 token 调用命令', '等待会话过期后再次调用'],
          ['返回稳定认证错误', '不泄露会话存储细节'],
        ),
        _AcceptanceSpec(
          'duplicate',
          '重复登录按策略处理',
          ['同一身份建立第二个连接', '再次建立第三个连接'],
          ['只保留策略允许的连接', '旧连接关闭不影响新连接'],
        ),
        _AcceptanceSpec(
          'recovery',
          '会话恢复与撤销',
          ['撤销当前会话', '使用撤销后的 token 调用命令'],
          ['撤销立即生效', '恢复只返回仍然有效的状态'],
        ),
        _AcceptanceSpec(
          'unknownResult',
          '认证结果未知可查询',
          ['认证超时', '按 requestId 查询认证状态'],
          ['不重复创建身份', '返回明确的成功或失败结果'],
        ),
      ];

  void _buildSelections() {
    _select('ROLE.CORE', _projectId, [
      for (final role in _spec.coreRoles)
        if (request.includeIdentity || role != '认证') role,
      if (_hasRoleTemplate('role.admin')) 'GM',
    ]);
    _select('ROLE.TOPOLOGY', _projectId, [_topologySelectionLabel()]);
    if (_components.isNotEmpty) {
      _select('COMPONENT.CATALOG', _projectId, [
        for (final component in _components) component.name,
      ]);
    }
    // 能力选择是业务输入；角色、放置、执行域、数据、消息和验收都由它派生。
    if (_capability.capabilities.isNotEmpty) {
      _select('ROLE.CAPABILITY', _projectId, [
        for (final capability in _capability.capabilities) capability.label,
      ]);
    }
    // 发行渠道是独立语义：包体、平台、账号映射与区服可见性；
    // 不写 REALM.CHANNEL（游戏内频道/分线）。
    if (_capability.capabilities.any((item) => item.id == 'channel.adapter')) {
      _select('DIST.CHANNEL', _projectId, [
        _commercial ? '多渠道发行' : '单渠道发行',
      ]);
      _select('DIST.CHANNEL.VISIBILITY', _projectId, const ['按渠道包体', '按区域']);
      _select('DIST.CHANNEL.ACCOUNT', _projectId, [
        _commercial ? '多身份映射' : '单身份映射',
      ]);
    }
    _select('ROLE.DEPLOYMENT', 'deployment.game', [
      _monolith ? '同 JVM 多职责' : '每角色进程',
    ]);
    // 中心职责由业务能力选择派生；不再因 role.center 存在而固定
    // ROLE.COORDINATION=中心只维护目录。
    _select('PROTO.GEN', _projectId, ['构建期生成']);
    _select('PROTO.GEN.TARGET', _projectId, ['Java']);
    _select('ERR.REPRESENTATION', _projectId, ['typed Result', '统一 envelope']);
    _select('ERR.CODE', _projectId, ['稳定 code', '可重试标志', '未知结果标志']);
    _select('BUILD.SYSTEM', _projectId, ['Maven']);
    _select('BUILD.MODULE', _projectId, [
      _commercial ? '多模块契约/业务/适配/启动' : '单模块分包',
    ]);
    _select('TEST.LEVEL', _projectId, [
      '单元',
      '协议契约',
      '集成',
      if (_commercial) '场景',
    ]);
    _select('TEST.CLIENT', _projectId, ['CLI', '脚本']);
    if (_commercial) {
      _select('BUILD.REPRODUCIBILITY', _projectId, ['Wrapper', '依赖锁定']);
      _select('BUILD.QUALITY', _projectId, [
        'JUnit',
        'Checkstyle',
        'SpotBugs',
        'JaCoCo',
      ]);
    }

    _select('REALM.MODEL', 'realm.primary', [_spec.realmModel]);
    _select('REALM.REGION', 'realm.primary', [
      _scale.isMultiRegion ? '按地理区域' : (_commercial ? '主写+只读区域' : '单区域'),
    ]);
    if (_scale.isMultiRegion) {
      _select('REALM.REGION.ISOLATION', 'realm.primary', ['按延迟', '合规隔离']);
    }

    if (request.includeIdentity) {
      _select('AUTH.SOURCE', _projectId, [
        if (_commercial) '账号密码',
        if (_commercial) 'OIDC',
        if (!_commercial) 'guest',
      ]);
      _select('AUTH.ACCOUNT', _projectId, [
        _commercial ? '多身份账户' : '单身份账户',
      ]);
      _select('AUTH.STEP', _projectId, const [
        '凭据验证',
        '账号映射',
        '风险挑战',
        '区服列表',
        '选服',
        '接入票据',
        '连接绑定',
      ]);
      _select('AUTH.SERVER', _deploymentForRole('role.auth'), [
        _monolith || !_commercial ? '同进程' : '独立 Login',
      ]);
      _select('AUTH.SESSION', 'data.session', [
        _persistent ? 'Redis opaque' : '内存 opaque',
      ]);
      _select('AUTH.GATEWAY', 'endpoint.client', [
        _spec.transport == 'HTTP/1.1'
            ? 'L7 HTTP'
            : (_monolith ? '直连逻辑' : (_commercial ? '游戏长连接网关' : '直连逻辑')),
      ]);
      _select('AUTH.TICKET', 'endpoint.client', ['一次性接入票据']);
      if (_commercial) {
        _select('AUTH.ADMISSION', 'endpoint.client', ['IP 限流', '账号限流', '登录队列']);
        _select('AUTH.REPEAT', 'realm.primary', ['踢旧连接']);
      }
      if (!_monolith) {
        _select('AUTH.BALANCE', 'link.login', ['最少连接']);
      }
      _select('BIZ.RECONNECT', 'realm.primary', [
        '快照',
        if (request.archetype == GameArchetype.persistentWorld) '世界迁移',
        if (request.archetype == GameArchetype.turnBasedRoom) '房间席位保留',
      ]);
    }

    _select('NET.TRANSPORT', 'endpoint.client', [_spec.transport]);
    _select('NET.FRAMEWORK', 'endpoint.client', ['Netty']);
    _select('NET.IO', 'endpoint.client', [
      _spec.transport == 'HTTP/1.1' ? '虚拟线程' : 'NIO Selector',
    ]);
    _select('CONN.SHAPE', 'endpoint.client', [_spec.connectionShape]);
    if (_commercial) {
      _select('NET.SECURITY', 'endpoint.client', [
        if (_spec.transport == 'KCP') 'UDP 握手票据',
        if (_spec.transport == 'KCP') '消息 MAC',
        if (_spec.transport != 'KCP') 'TLS/WSS',
        'Origin/Host 校验',
      ]);
      if (_spec.connectionShape != '短连接') {
        _select('CONN.HEARTBEAT', 'endpoint.client', ['应用 ping', '空闲超时']);
      }
    }

    for (final linkId in _internalLinkIds) {
      final slot = _linkSlots[linkId];
      final sameProcess = slot?.transport == '同进程调用';
      _select('COMM.CALL', linkId, [
        slot?.transport ?? (_commercial ? 'gRPC' : '同进程调用'),
      ]);
      // 承载消息契约的链路不再固定 request-response；语义由消息拥有。
      if (_messageIdsForLink(linkId).isEmpty) {
        _select('COMM.SEMANTIC', linkId, ['request-response']);
      }
      if (_commercial) {
        if (!sameProcess) {
          _select('COMM.SECURITY', linkId, [slot?.security ?? 'mTLS']);
          _select('COMM.DISCOVERY', linkId, ['静态', '注册中心']);
        }
      }
    }
    // 消息契约拥有语义、交付和治理；作用域是 message，不是 link。
    for (final plan in _capability.messages) {
      _select('COMM.MESSAGE.SEMANTIC', plan.id, [plan.message.semantic]);
      _select('COMM.MESSAGE.DELIVERY', plan.id, [plan.message.delivery]);
      _select('COMM.MESSAGE.GOVERNANCE', plan.id, [
        '超时',
        if (plan.message.dlq) '死信',
        if (plan.message.idempotencyKey != null) '去重',
        if (plan.message.semantic == 'broadcast') '部分成功',
      ]);
    }
    if (request.includeIdentity) {
      _select('CONN.STICKY', 'link.game', ['owner 路由']);
    }
    if (_commercial) {
      for (final linkId in _internalLinkIds) {
        final slot = _linkSlots[linkId];
        if (slot?.transport == '同进程调用') continue;
        _select('COMM.GOVERNANCE', linkId, ['超时', '断路', '舱壁', '限流']);
      }
    }
    _select('PROTO.SERIALIZATION', 'link.client', [_spec.serialization]);
    _select('PROTO.SYNC', 'link.client', [_spec.sync]);
    _select('PROTO.ERROR', 'link.client', [
      '统一 envelope',
      '稳定错误码',
      '未知提交标记',
    ]);

    for (final data in _dataSelections) {
      _select('DATA.STORE', data.id, [data.store]);
      _select('DATA.CACHE', data.id, [data.cache]);
      _select('DATA.WRITE', data.id, [data.write]);
      if (_persistent && data.recovery != '无') {
        _select('DATA.RECOVERY', data.id, [data.recovery]);
      }
      if (_commercial) {
        _select('DATA.DISTRIBUTION', data.id, [
          '按区服',
          if (_scale.isMultiRegion) '读写分离',
        ]);
        _select('DATA.CONSISTENCY', data.id, ['单 owner', '幂等键', '补偿']);
      }
    }
    _select('ROLE.OWNER', _spec.stateOwnerDomain, [_spec.stateOwnerMode]);
    // 能力数据域的状态所有权单独选择：读模型、租约和分片不能共用语义。
    for (final capability in _capability.capabilities) {
      if (capability.dataId == null) continue;
      _select('ROLE.OWNER', capability.dataId!, [capability.stateOwnerMode]);
    }
    final primarySlot = _slotForRole(_spec.scaleRole);
    final primaryBasis = primarySlot == null
        ? 'availability'
        : _capacity.replicaBasis(primarySlot);
    _select('ROLE.SCALE', _spec.scaleRole, [
      if (!_commercial || _monolith)
        '静态实例'
      else if (primaryBasis == 'capacity')
        '自动扩容'
      else if (_capacity.availability == AvailabilityTier.single)
        '静态实例'
      else
        '手动扩容',
    ]);
    if (_commercial) {
      _select('ROLE.SCALE.DIMENSION', _spec.scaleRole, [_spec.scaleDimension]);
    }

    for (final role in _roleTemplates) {
      _select('EXEC.MODEL', role.id, [role.executionModel]);
      _select('EXEC.DOMAIN', role.id, [role.executionDomain]);
    }
    _select('EXEC.POOL', 'deployment.game', ['固定大小池']);
    for (final deployment in _deployments) {
      _select('LOG.BACKEND', deployment.id, ['Logback']);
    }

    if (request.includeObservability) {
      _select('OBS.METRIC', 'deployment.game', ['Prometheus/Micrometer']);
      _select('OBS.METRIC.SCOPE', 'deployment.game', [
        '运行时/JVM',
        '业务/玩法',
        '队列/池/数据',
      ]);
      _select('OBS.TRACE', 'deployment.game', ['手动 span']);
      _select('OBS.TRACE.EXPORT', 'deployment.game', [
        'OTLP',
        '跨 RPC/DB/MQ 关联',
      ]);
      _select('OBS.HEALTH', 'deployment.game', [
        'liveness',
        'readiness',
        'startup',
      ]);
      _select('OBS.ALERT', _environmentId, ['错误率', '延迟', '积压']);
      if (_commercial) {
        _select('OBS.SLO', _environmentId, const [
          '延迟',
          '成功率',
          '在线人数',
          '结算时限',
          '数据保存目标',
        ]);
      }
    }
    if (_commercial) {
      _select('DEPLOY.MODE', _environmentId, [_capacity.target.catalogValue]);
      _select('DEPLOY.STRATEGY', _environmentId, [
        _monolith ||
                _capacity.availability == AvailabilityTier.single ||
                _capacity.target == DeploymentTarget.localProcess
            ? '一次性替换'
            : '滚动更新',
      ]);
      _select('SCHED.CLOCK', _environmentId, ['monotonic', '业务日历']);
      _select('EXT.SECRET', _environmentId, ['密钥服务', '证书文件']);
    }
    if (_spec.tasks.isNotEmpty) {
      _select('SCHED.LOCAL', _spec.tasks.first.id, ['fixed-rate']);
      _select('SCHED.OVERLAP', _spec.tasks.first.id, ['禁止重叠']);
    }
    if (_hasRoleTemplate('role.admin')) {
      final adminSeparate = _activeSlots.any((slot) => slot.key == 'admin');
      _select('EXT.GM', 'endpoint.admin', [
        adminSeparate ? '独立 GM' : '同进程管理端点',
      ]);
      _select('EXT.GM.CONTROL', 'endpoint.admin', [
        'RBAC',
        'IP 白名单',
        '审批流',
        'dry-run',
      ]);
    }
    if (request.includeHotUpdate) {
      _select('HOT.SCOPE', _environmentId, ['数值配置', '运行参数']);
      _select('HOT.METHOD', 'task.hot-update', ['快照切换']);
      _select('HOT.DISTRIBUTE', 'task.hot-update', ['中心发布', '节点确认']);
      _select('HOT.APPLY', 'task.hot-update', ['下一局', '逐服灰度']);
      _select('HOT.FAIL', 'task.hot-update', ['保旧', '回滚']);
      _select('HOT.AUDIT', 'task.hot-update', [
        '权限',
        '审批',
        'dry-run',
        '摘要',
      ]);
    }
    _select('CFG.SOURCE', 'config.gameplay', ['CSV']);
    _select('CFG.CSV', 'config.gameplay', ['多行头（字段/类型/可见性/说明）']);
    _select('CFG.LOAD', 'config.gameplay', ['启动全量']);
    _select('CFG.PUBLISH', 'config.gameplay', ['配置包原子']);
  }

  void _buildConfiguration() {
    final maxReplicas = _activeSlots
        .map(_capacity.replicasFor)
        .fold(1, (current, value) => value > current ? value : current);
    _config('server.port', 'int', _spec.clientPort, ScopeKind.project);
    if (_monolith ||
        _activeSlots.any(
          (slot) => slot.position == ServerPosition.gateway,
        )) {
      _config(
        'gateway.maxConnections',
        'int',
        _capacity.gatewayConnectionBudget,
        ScopeKind.endpoint,
      );
    }
    _config('server.commandTimeoutMs', 'int', 3000, ScopeKind.project);
    _config(
      'deployment.replicas',
      'int',
      _commercial ? _capacity.availability.minReplicas : 1,
      ScopeKind.deployment,
    );
    _config(
      'deployment.maxReplicas',
      'int',
      maxReplicas,
      ScopeKind.deployment,
    );
    if (_commercial) {
      _config(
        'budgets.sizing.ccu',
        'int',
        _capacity.peakCcu,
        ScopeKind.project,
      );
      _config(
        'budgets.sizing.headroomPercent',
        'int',
        _capacity.headroomPercent,
        ScopeKind.project,
      );
      _config(
        'budgets.sizing.designCcu',
        'int',
        _capacity.designCcu,
        ScopeKind.project,
      );
      _config(
        'budgets.sizing.regionalCcu',
        'int',
        _capacity.regionalCcu,
        ScopeKind.environment,
      );
      _config(
        'budgets.sizing.peakConnections',
        'int',
        _capacity.peakConnections,
        ScopeKind.environment,
      );
      _config(
        'serviceObjectives.availability',
        'string',
        _capacity.availability.availabilityTarget,
        ScopeKind.environment,
      );
    }
    if (request.includeIdentity) {
      // 值属于哪个数据域必须显式：同一作用域可有多个数据域，
      // 没有 scopeRef 的“数据域级”值无法判断覆盖对象。
      _config(
        'auth.sessions[].ttl',
        'duration',
        '15m',
        ScopeKind.dataDomain,
        scopeRef: 'data.session',
      );
      _config('auth.login.rateLimitPerMinute', 'int', 60, ScopeKind.endpoint);
    }
    if (request.archetype == GameArchetype.turnBasedRoom) {
      _config(
        'room.maxPlayers',
        'int',
        2,
        ScopeKind.dataDomain,
        scopeRef: 'data.room',
      );
    }
    if (request.includeOperations) {
      _config('admin.api.rateLimitPerMinute', 'int', 30, ScopeKind.endpoint);
      _config('admin.audit.required', 'bool', true, ScopeKind.endpoint);
      _config(
        'admin.approval.requiredForAccountOps',
        'bool',
        true,
        ScopeKind.endpoint,
      );
    }
    if (request.includeObservability) {
      _config(
        'observability.metrics.enabled',
        'bool',
        true,
        ScopeKind.deployment,
      );
      _config(
        'observability.alerts.enabled',
        'bool',
        true,
        ScopeKind.environment,
      );
    }
    if (request.includePersistence) {
      _config(
        'backup.schedule',
        'string',
        switch (_capacity.availability) {
          AvailabilityTier.single => 'daily',
          AvailabilityTier.standard => 'hourly',
          AvailabilityTier.multiAz => '15m',
        },
        ScopeKind.dataDomain,
      );
      if (_commercial) {
        _config(
          'recovery.rpoMinutes',
          'int',
          _capacity.availability.rpoMinutes,
          ScopeKind.environment,
        );
        _config(
          'recovery.rtoMinutes',
          'int',
          _capacity.availability.rtoMinutes,
          ScopeKind.environment,
        );
      }
    }
  }

  BlueprintDocument _document() => BlueprintDocument(
        schema: base.schema,
        // 顶层结构包含 placements/messageContracts/components，必须写入 1.2.0；
        // 旧 1.0.0/1.1.0 蓝图重新生成后升级，而不是继续声明旧结构。
        schemaVersion: '1.2.0',
        catalogVersion: catalog.version,
        project: ProjectSpec(
          id: _projectId,
          name: _projectName,
          description: _description,
          coordinates: {
            ...base.project.coordinates,
            'archetype': request.archetype.name,
            'scale': _scale.name,
            'starter': 'quick-start-v1',
            'peakCcu': _capacity.peakCcu,
            'availability': _capacity.availability.name,
            'deploymentTarget': _capacity.target.name,
          },
          status: base.project.status,
        ),
        requirements: RequirementGraph(
          rawDescription: _description,
          nodes: List.unmodifiable(_requirements),
          edges: const [],
          acceptanceCases: List.unmodifiable(_acceptances),
          openQuestionRefs: const [],
        ),
        architecture: ArchitectureBlueprint(
          regions: List.unmodifiable(_regions),
          roles: List.unmodifiable(_roles),
          deployments: List.unmodifiable(_deployments),
          placements: List.unmodifiable(_placements),
          messageContracts: List.unmodifiable(_messageContracts),
          components: List.unmodifiable(_components),
          instanceGroups: List.unmodifiable(_instanceGroups),
          endpoints: List.unmodifiable(_endpoints),
          links: List.unmodifiable(_links),
          protocols: List.unmodifiable(_protocols),
          dataDomains: List.unmodifiable(_dataDomains),
          configSets: List.unmodifiable(_configSets),
          executionDomains: List.unmodifiable(_executionDomains),
          pools: List.unmodifiable(_pools),
          tasks: List.unmodifiable(_tasks),
          integrations: List.unmodifiable(_integrations),
          environments: List.unmodifiable(_environments),
          diagnostics: List.unmodifiable(_diagnostics),
        ),
        selections: List.unmodifiable(_selections),
        configuration: List.unmodifiable(_configuration),
        contracts: const [],
        bindings: const [],
        artifacts: const [],
        repositories: const [],
        decisions: const [
          '快速开局是待审阅的设计草案；对象、选择和需求默认保持“待确认”。',
        ],
        openQuestions: [
          for (final gap in _capability.runtimeGaps) 'runtime-gap: $gap',
        ],
        extensions: const {},
      );

  BlueprintDocument _withQuickStartExtension(BlueprintDocument document) =>
      BlueprintDocument(
        schema: document.schema,
        schemaVersion: document.schemaVersion,
        catalogVersion: document.catalogVersion,
        project: document.project,
        requirements: document.requirements,
        architecture: document.architecture,
        selections: document.selections,
        configuration: document.configuration,
        contracts: document.contracts,
        bindings: document.bindings,
        artifacts: document.artifacts,
        repositories: document.repositories,
        decisions: document.decisions,
        openQuestions: document.openQuestions,
        extensions: {
          ...document.extensions,
          'quickStart': {
            'schema': 'zero.prototype.quick-start',
            // 2.0.0：能力选择、房间状态 owner、Actor 分片与 mailbox 语义。
            // 旧 1.1.0 不保证可导入；迁移说明见 docs/migrations/。
            'version': '2.0.0',
            'archetype': request.archetype.name,
            'scale': _scale.name,
            'includeIdentity': request.includeIdentity,
            'includePersistence': request.includePersistence,
            'includeObservability': request.includeObservability,
            'includeOperations': request.includeOperations,
            'includeHotUpdate': request.includeHotUpdate,
            'capabilities': [
              for (final capability in _capability.capabilities) capability.id,
            ],
            'components': [
              for (final component in _components) component.id,
            ],
            'roomStateOwner': request.roomStateOwner.name,
            'actorShardCount': _actorShardCount,
            'persistentActorMailbox': request.persistentActorMailbox,
            'placementCount': _placements.length,
            'messageContracts': [
              for (final message in _messageContracts) message.id,
            ],
            'topology': request.topology.name,
            'peakConcurrentPlayers': _capacity.peakCcu,
            'headroomPercent': _capacity.headroomPercent,
            'designCcu': _capacity.designCcu,
            'regionalCcu': _capacity.regionalCcu,
            'regionCount': _capacity.regionCount,
            'availability': _capacity.availability.name,
            'deploymentTarget': _capacity.target.name,
            'capacityBasis': 'design-assumption',
            'serverSlots': [
              for (final profile in _serverProfiles.values)
                {
                  'key': profile.slot.key,
                  'name': _slotName(profile.slot),
                  'position': profile.slot.position.name,
                  'transport': profile.slot.transport,
                  'security': profile.slot.security,
                  'exposure': profile.exposure,
                  'externalProtocol': profile.protocol,
                  'externalPort': profile.port,
                  'restriction': profile.restriction,
                  'logicRole': profile.logicRole,
                  'logicRoles': profile.logicRoles,
                  'hotUpdate': profile.slot.hotUpdate,
                  'listeners': [
                    for (final listener in profile.listeners) listener.toJson(),
                  ],
                  'required': profile.slot.required,
                  if (profile.slot.replicas > 0)
                    'replicas': profile.slot.replicas,
                  if (profile.slot.cpu > 0) 'cpu': profile.slot.cpu,
                  if (profile.slot.memoryMiB > 0)
                    'memoryMiB': profile.slot.memoryMiB,
                  if (profile.slot.capacityPerReplica > 0)
                    'capacityPerReplica': profile.slot.capacityPerReplica,
                },
            ],
            'hotUpdateTargets': _hotUpdateTargets,
            'catalogVersion': catalog.version,
          },
        },
      );

  /// 解析每个角色的部署目标和可选多部署放置计划。
  ///
  /// 规则：单体形态全部落到 `deployment.game`；非单体形态只接受当前
  /// 拓扑中真实存在的部署节点；缺失目标记录 `PLACEMENT-01` 诊断并落到
  /// 显式占位部署 `deployment.missing.<key>`，绝不静默回落到业务进程。
  /// 审计角色优先落位管理部署；管理部署缺失时落位主业务部署。
  Map<String, List<String>> _resolvePlacements() {
    final result = <String, List<String>>{};
    final slotKeys = {for (final slot in _activeSlots) slot.key};
    for (final role in _roleTemplates) {
      var key = role.deploymentKey;
      if (role.id == 'role.audit' && !slotKeys.contains('admin')) {
        key = 'game';
      }
      if (_monolith) {
        result[role.id] = const ['deployment.game'];
        continue;
      }
      final requested = request.rolePlacementPlans[role.id];
      if (requested != null && requested.isNotEmpty) {
        final refs = <String>[];
        for (final value in requested) {
          final trimmed = value.trim();
          if (trimmed.isEmpty) continue;
          final ref = trimmed.startsWith('deployment.')
              ? trimmed
              : 'deployment.$trimmed';
          final slotKey = ref.replaceFirst('deployment.', '');
          if (!slotKeys.contains(slotKey)) {
            _diagnostics.add(
              Diagnostic(
                code: 'PLACEMENT-01',
                severity: DiagnosticSeverity.error,
                path: 'quickStart.rolePlacementPlans.${role.id}',
                relatedIds: [role.id, ref],
                explanation: '角色 ${role.name} 的放置计划引用了不存在的部署 $ref。',
                suggestions: const ['改用当前拓扑中的部署，或先补充该部署节点。'],
                blocking: true,
              ),
            );
            continue;
          }
          if (!refs.contains(ref)) refs.add(ref);
        }
        if (refs.isNotEmpty) {
          result[role.id] = List.unmodifiable(refs);
          continue;
        }
      }
      if (slotKeys.contains(key)) {
        result[role.id] = ['deployment.$key'];
        continue;
      }
      // 形态声明的角色在该形态未拆分其 deploymentKey 时，按形态设计合并
      // 到主业务进程；这是形态自身的部署集合声明，不属于静默回落。
      // 拓扑/额外角色（来自 _extraRoles）的部署键由 slot 直接派生，
      // slot 存在即部署存在，不会走到这里。
      result[role.id] = const ['deployment.game'];
    }
    return result;
  }

  String _deploymentForRole(String roleRef) =>
      _roleDeploymentRefs[roleRef] ?? 'deployment.game';

  void _object(
    String id,
    String kind,
    String name,
    ScopeKind scope, {
    required List<BlueprintObject> target,
    String? scopeRef,
    List<String> refs = const [],
    Map<String, dynamic> attributes = const {},
  }) {
    if (!_objectIds.add(id)) return;
    target.add(
      BlueprintObject(
        id: id,
        kind: kind,
        name: name,
        scope: scope,
        scopeRef: scopeRef,
        refs: List.unmodifiable(refs),
        attributes: Map.unmodifiable(attributes),
        status: const ObjectStatus(
          decision: DecisionState.pending,
          tool: ToolCapabilityState.editable,
          implementation: ImplementationState.absent,
          verification: VerificationState.generatable,
        ),
      ),
    );
  }

  void _role(
    String id,
    String name, {
    required String deploymentRef,
    required String executionModel,
    required String executionDomain,
    String? ownerFor,
    List<String> responsibilities = const [],
    List<String> capabilities = const [],
    String archetype = 'adapter',
    List<String> stateOwnerFor = const [],
    String stateOwnerMode = 'stateless',
    String? serverPosition,
    List<String>? placementRefs,
  }) {
    // placements 引用顶层放置对象；deploymentRef 保留为首个放置的兼容字段。
    final placements = _placementIdsFor(
      id,
      deploymentRef,
      deploymentRefs: placementRefs,
    );
    final executionDomainRefs = _allExecutionDomains
        .where((domain) => domain.ownerRef == id)
        .map((domain) => domain.id)
        .toList(growable: false);
    _object(
      id,
      'role',
      name,
      ScopeKind.role,
      target: _roles,
      scopeRef: 'realm.primary',
      refs: [deploymentRef, ...placements],
      attributes: {
        'deploymentRef': deploymentRef,
        'placements': placements,
        'executionDomainRefs': executionDomainRefs,
        'capabilities': capabilities,
        'archetype': archetype,
        'executionModel': executionModel,
        'executionDomain': executionDomain,
        'responsibilities': responsibilities,
        if (serverPosition != null) 'serverPosition': serverPosition,
        'stateOwnerMode': stateOwnerMode,
        if (stateOwnerFor.isNotEmpty) 'stateOwnerFor': stateOwnerFor,
        if (ownerFor != null) 'requirementOwnerRef': ownerFor,
      },
    );
  }

  void _deployment(
    String id,
    String name, {
    int replicas = 1,
    Map<String, num> budget = const {},
    List<String> roleRefs = const [],
    String? serverPosition,
    String? internalTransport,
    String? serviceSecurity,
    String? exposure,
    String? externalProtocol,
    int? externalPort,
    String? restriction,
    String? logicRole,
    List<String> logicRoles = const [],
    bool hotUpdate = true,
    List<Map<String, dynamic>> listeners = const [],
    List<String> endpointRefs = const [],
    int capacityPerReplica = 0,
    String? replicaBasis,
    bool zoneSpread = false,
    List<String> regionRefs = const [],
    String? availabilityTier,
    bool emptyDeployment = false,
    bool missingPlacement = false,
  }) {
    _object(
      id,
      'deployment',
      name,
      ScopeKind.deployment,
      target: _deployments,
      scopeRef: 'realm.primary',
      refs: roleRefs,
      attributes: {
        'replicas': replicas,
        'roleRefs': roleRefs,
        if (budget.isNotEmpty) 'resourceBudget': budget,
        if (serverPosition != null) 'serverPosition': serverPosition,
        if (internalTransport != null) 'internalTransport': internalTransport,
        if (serviceSecurity != null) 'serviceSecurity': serviceSecurity,
        if (exposure != null) 'exposure': exposure,
        if (externalProtocol != null && externalProtocol.isNotEmpty)
          'externalProtocol': externalProtocol,
        if (externalPort != null && externalPort > 0)
          'externalPort': externalPort,
        if (restriction != null && restriction.isNotEmpty)
          'restriction': restriction,
        if (logicRole != null && logicRole.isNotEmpty) 'logicRole': logicRole,
        if (logicRoles.isNotEmpty) 'logicRoles': logicRoles,
        'hotUpdate': hotUpdate,
        if (listeners.isNotEmpty) 'listeners': listeners,
        if (endpointRefs.isNotEmpty) 'endpointRefs': endpointRefs,
        if (capacityPerReplica > 0) 'capacityPerReplica': capacityPerReplica,
        if (capacityPerReplica > 0) 'capacityBasis': 'design-assumption',
        if (replicaBasis != null) 'replicaBasis': replicaBasis,
        'zoneSpread': zoneSpread,
        if (regionRefs.isNotEmpty) 'regionRefs': regionRefs,
        if (availabilityTier != null) 'availabilityTier': availabilityTier,
        if (replicas > 1) 'disruptionBudget': {'maxUnavailable': 1},
        // 部署不携带职责证明：空白部署显式标记，等待用户选择角色束；
        // 缺失占位部署显式标记，禁止被误认为正常业务进程。
        if (emptyDeployment) 'emptyDeployment': true,
        if (missingPlacement) 'missingPlacement': true,
      },
    );
  }

  void _instanceGroup(
    String id,
    String name, {
    required String deploymentRef,
    List<String> roleRefs = const [],
    int count = 1,
    List<String> regionRefs = const [],
  }) {
    _object(
      id,
      'instanceGroup',
      name,
      ScopeKind.instanceGroup,
      target: _instanceGroups,
      scopeRef: deploymentRef,
      refs: [deploymentRef, ...roleRefs],
      attributes: {
        'count': count,
        'deploymentRef': deploymentRef,
        if (regionRefs.isNotEmpty) 'regionRefs': regionRefs,
        if (regionRefs.length > 1) 'budgetScope': 'per-region',
      },
    );
  }

  void _endpoint(
    String id,
    String name, {
    required int port,
    required String transport,
    required String deploymentRef,
    String exposure = 'public',
    String? restriction,
  }) {
    _object(
      id,
      'endpoint',
      name,
      ScopeKind.endpoint,
      target: _endpoints,
      scopeRef: deploymentRef,
      refs: [deploymentRef],
      attributes: {
        'bind': {
          'address': exposure == 'loopback' ? '127.0.0.1' : '0.0.0.0',
          'port': port,
          'transport': transport,
        },
        'transport': transport,
        'exposure': exposure,
        'deploymentRef': deploymentRef,
        if (restriction != null && restriction.isNotEmpty)
          'restriction': restriction,
      },
    );
  }

  void _protocol(
    String id,
    String name, {
    required List<String> linkRefs,
    required String format,
    required String sync,
  }) {
    _object(
      id,
      'protocol',
      name,
      ScopeKind.link,
      target: _protocols,
      scopeRef: linkRefs.first,
      refs: linkRefs,
      attributes: {'format': format, 'sync': sync, 'version': '1'},
    );
  }

  void _link(
    String id,
    String name, {
    required String sourceRef,
    required String targetRef,
    required String ownerRef,
    String? protocolRef,
    String semantic = 'request-response',
    String? sourcePlacementRef,
    String? targetPlacementRef,
  }) {
    _object(
      id,
      'link',
      name,
      ScopeKind.link,
      target: _links,
      scopeRef: 'realm.primary',
      refs: [
        sourceRef,
        targetRef,
        if (protocolRef != null) protocolRef,
        if (sourcePlacementRef != null) sourcePlacementRef,
        if (targetPlacementRef != null) targetPlacementRef,
      ],
      attributes: {
        'sourceRef': sourceRef,
        'targetRef': targetRef,
        if (sourcePlacementRef != null)
          'sourcePlacementRef': sourcePlacementRef,
        if (targetPlacementRef != null)
          'targetPlacementRef': targetPlacementRef,
        'ownerRef': ownerRef,
        'semantic': semantic,
        'timeoutMs': 3000,
        'failurePolicy': {
          'timeout': 'unknownResult',
          'failure': 'stableError',
        },
        if (protocolRef != null) 'protocolRef': protocolRef,
      },
    );
    _linkIds.add(id);
    _linkEndpoints[id] = (sourceRef, targetRef);
  }

  void _data(
    String id,
    String name, {
    required String ownerRef,
    required String store,
    required String cache,
    required String write,
    required String recovery,
    String regionScope = 'global',
    String? deploymentRef,
    List<String> deploymentRefs = const [],
    String? componentRef,
    String? writeOwner,
    String writeMode = 'active',
  }) {
    final regional = regionScope == 'regional';
    final multiRegion = _capacity.regionCount > 1;
    // 区域作用域决定写 owner：区域数据每区自写，全局数据只有一个写区域，
    // 其他区域只能读副本；多区域部署必须把复制策略写出来，不能默认猜。
    //
    // `regions` 是“这份数据出现的区域”，两种作用域都要覆盖实际区域：全局
    // 数据只在主区列出会让同一对象的 `regions` 与 `replication`（只读副本）
    // 互相矛盾，也让“写区域必须被覆盖”的核对失去意义。
    final regions = _capacity.regionRefs;
    _object(
      id,
      'dataDomain',
      name,
      ScopeKind.dataDomain,
      target: _dataDomains,
      scopeRef: 'realm.primary',
      refs: [ownerRef, ...regions, if (componentRef != null) componentRef],
      attributes: {
        'ownerRef': ownerRef,
        'store': store,
        'cache': cache,
        'write': write,
        'recovery': recovery,
        'regionScope': regionScope,
        'regions': regions,
        'writeRegion': regional ? 'per-region' : 'realm.primary',
        'writeMode': writeMode,
        if (writeOwner != null) 'writeOwner': writeOwner,
        if (deploymentRef != null) 'deploymentRef': deploymentRef,
        if (deploymentRefs.isNotEmpty) 'deploymentRefs': deploymentRefs,
        if (componentRef != null) 'componentRef': componentRef,
        if (deploymentRef != null)
          'deploymentScope': deploymentRefs.length > 1 ? 'multiple' : 'single',
        if (multiRegion) 'replication': regional ? '独立写入（不跨区复制）' : '主区写入+只读副本',
      },
    );
  }

  void _configSet(
    String id,
    String name, {
    required String ownerRef,
    String? deploymentRef,
  }) {
    _object(
      id,
      'configSet',
      name,
      ScopeKind.configSet,
      target: _configSets,
      scopeRef: 'realm.primary',
      refs: [ownerRef],
      attributes: {
        'ownerRef': ownerRef,
        'source': 'CSV',
        'format': '多行头',
        'publish': '配置包原子',
        if (deploymentRef != null) 'deploymentRef': deploymentRef,
        if (deploymentRef != null) 'distribution': 'owner',
      },
    );
  }

  void _executionDomain(
    String id,
    String name, {
    required String ownerRef,
    String model = 'workerPool',
    String? shardKey,
    String? mailbox,
    String? stateBacking,
    String? backpressure,
    String? fencing,
  }) {
    _object(
      id,
      'executionDomain',
      name,
      ScopeKind.executionDomain,
      target: _executionDomains,
      scopeRef: ownerRef,
      refs: [ownerRef],
      attributes: {
        'ownerRef': ownerRef,
        'model': model,
        'concurrency': 1,
        'queueCapacity': 1024,
        if (shardKey != null) 'shardKey': shardKey,
        if (mailbox != null) 'mailbox': mailbox,
        if (stateBacking != null) 'stateBacking': stateBacking,
        if (backpressure != null) 'backpressure': backpressure,
        if (fencing != null) 'fencing': fencing,
      },
    );
  }

  void _pool(String id, String name, {required String executionDomainRef}) {
    _object(
      id,
      'pool',
      name,
      ScopeKind.executionDomain,
      target: _pools,
      scopeRef: executionDomainRef,
      refs: [executionDomainRef],
      attributes: {'size': 1, 'queueCapacity': 1024},
    );
  }

  void _task(
    String id,
    String name, {
    required String ownerRef,
    required String executionDomainRef,
    required int intervalMs,
    String? deploymentRef,
    String? targetScope,
    List<String> targetDeploymentRefs = const [],
  }) {
    _object(
      id,
      'task',
      name,
      ScopeKind.task,
      target: _tasks,
      scopeRef: executionDomainRef,
      refs: [ownerRef, executionDomainRef, ...targetDeploymentRefs],
      attributes: {
        'ownerRef': ownerRef,
        'executionDomainRef': executionDomainRef,
        'schedule': 'fixed-rate',
        'intervalMs': intervalMs,
        'overlap': '禁止重叠',
        if (deploymentRef != null) 'deploymentRef': deploymentRef,
        if (targetScope != null) 'targetScope': targetScope,
        if (targetDeploymentRefs.isNotEmpty)
          'targetDeploymentRefs': targetDeploymentRefs,
      },
    );
  }

  void _integration(
    String id,
    String name, {
    required String ownerRef,
    String direction = 'inbound',
    String? componentRef,
    bool requiresComponent = false,
  }) {
    _object(
      id,
      'integration',
      name,
      ScopeKind.link,
      target: _integrations,
      scopeRef: 'realm.primary',
      refs: [ownerRef, if (componentRef != null) componentRef],
      attributes: {
        'ownerRef': ownerRef,
        'direction': direction,
        'protocol': 'HTTPS',
        'secretRef': 'secret.$id',
        if (componentRef != null) 'componentRef': componentRef,
        if (requiresComponent) 'requiresComponent': true,
      },
    );
  }

  void _environment(
    String id,
    String name, {
    required String mode,
    required Map<String, num> limits,
    required int regionCount,
    required String availabilityTier,
    required String deploymentTarget,
  }) {
    _object(
      id,
      'environment',
      name,
      ScopeKind.environment,
      target: _environments,
      attributes: {
        'mode': mode,
        'resourceBudgetLimits': limits,
        'secretSource': '密钥服务',
        'regionCount': regionCount,
        'availabilityTier': availabilityTier,
        'deploymentTarget': deploymentTarget,
        'budgetScope': regionCount > 1 ? 'per-region' : 'environment',
      },
    );
  }

  void _select(String optionId, String scopeRef, List<String> matches) {
    final option = catalog.option(optionId);
    if (option == null) return;
    if (scopeRef != _projectId && !_objectIds.contains(scopeRef)) return;
    final key = '$optionId:${option.scope.name}:$scopeRef';
    if (!_selectionKeys.add(key)) return;
    final selected = <String>[];
    for (final match in matches) {
      for (final candidate in option.candidates) {
        if (candidate == match || candidate.contains(match)) {
          if (!selected.contains(candidate)) selected.add(candidate);
          break;
        }
      }
    }
    if (selected.isEmpty && option.defaultCandidate != null) {
      selected.add(option.defaultCandidate!);
    }
    if (selected.isEmpty) return;
    final single = option.relation == SelectionRelation.single ||
        option.relation == SelectionRelation.value;
    final values = single ? [selected.first] : _orderedValues(option, selected);
    _selections.add(
      Selection(
        id: 'selection.$optionId.$scopeRef',
        optionId: option.id,
        relation: option.relation,
        scope: option.scope,
        scopeRef: scopeRef,
        values: List.unmodifiable(values),
        reason: '快速开局：${request.archetype.label} / ${_scale.label}',
        source: 'quick-start:${request.archetype.name}',
        ruleRefs: const [],
        status: const ObjectStatus(
          decision: DecisionState.pending,
          tool: ToolCapabilityState.plannable,
          implementation: ImplementationState.absent,
          verification: VerificationState.generatable,
        ),
      ),
    );
  }

  List<String> _orderedValues(CatalogOption option, List<String> selected) {
    final ordered = [
      for (final candidate in option.candidates)
        if (selected.contains(candidate)) candidate,
    ];
    ordered.addAll(
      selected.where((value) => !option.candidates.contains(value)),
    );
    return ordered;
  }

  void _config(
    String path,
    String type,
    Object? value,
    ScopeKind scope, {
    String changeMode = 'startup',
    bool allowOverride = true,
    String? scopeRef,
  }) {
    final key = '${scope.name}:${scopeRef ?? ''}:$path';
    if (!_configKeys.add(key)) return;
    // 区域级配置在多区域部署下必须写明覆盖对象：没有 scopeRef 的值是全局
    // 默认值，写入后无法区分“主区默认”与“所有区域默认”。
    final effectiveScopeRef = scopeRef ??
        (scope == ScopeKind.realm && _capacity.regionCount > 1
            ? 'realm.primary'
            : null);
    _configuration.add(
      ConfigValue(
        path: path,
        type: type,
        value: value,
        source: 'quick-start:${request.archetype.name}',
        sourceChain: [
          'catalog:${catalog.version}',
          'quick-start:${request.archetype.name}',
        ],
        scope: scope,
        scopeRef: effectiveScopeRef,
        sensitive: false,
        changeMode: changeMode,
        allowOverride: allowOverride,
      ),
    );
  }
}
