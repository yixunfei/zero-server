part of 'architecture_starter.dart';

/// 快速开局使用的服务器拓扑。
///
/// 拓扑描述“职责是否拆分、拆到什么程度”，不表示这些服务器已经有可运行的
/// provider。自定义拓扑的节点由用户显式增删。
enum ServerTopology {
  /// 所有逻辑职责合并在一个进程内。
  monolith(
    label: '单进程',
    description: '一个进程承载接入、登录和业务；原型默认，也适合商业单服或小规模部署。',
  ),

  /// 接入网关、登录与业务逻辑分离。
  gatewayLogic(
    label: '网关+逻辑',
    description: '接入、登录和业务分别部署；保留共享会话与内部服务调用。',
  ),

  /// 控制面与数据面分离，并预留一个中心部署位置。
  controlPlane(
    label: '控制面+数据面',
    description: '在网关和逻辑服之外预留中心部署；按所选业务功能分配中心职责，'
        '默认不承担目录、匹配或协调职责。',
  ),

  /// 用户自行决定服务器节点。
  custom(
    label: '自定义拆分',
    description: '手动增加服务器节点，并分别设置定位、传输和服务间验证方式。',
  );

  const ServerTopology({required this.label, required this.description});

  /// 用户可读名称。
  final String label;

  /// 拓扑的一句话说明。
  final String description;
}

/// 一个服务器节点在架构中的功能定位。
///
/// 定位不是玩法场景；同一玩法可以有不同的服务器拆分，同一服务器也可以
/// 承载多个逻辑职责。
enum ServerPosition {
  gateway(
    label: '接入网关',
    deploymentKey: 'gateway',
    executionModel: '事件循环',
    executionDomain: 'Net IO',
    responsibilities: ['连接接入', '连接代际', '准入与限流'],
  ),
  login(
    label: '登录与会话',
    deploymentKey: 'login',
    executionModel: '请求池',
    executionDomain: '业务 owner',
    responsibilities: ['身份验证', '会话生命周期', '撤销与踢旧'],
  ),
  center(
    label: '中心部署',
    deploymentKey: 'center',
    executionModel: '请求池',
    executionDomain: '业务 owner',
    responsibilities: [],
  ),
  business(
    label: '业务逻辑',
    deploymentKey: 'game',
    executionModel: '请求池',
    executionDomain: '业务 owner',
    responsibilities: ['业务命令', '状态推进', '幂等与结算'],
  ),
  support(
    label: '业务支撑',
    deploymentKey: 'social',
    executionModel: '请求池',
    executionDomain: '业务 owner',
    responsibilities: ['社交与经济', '跨玩法结果', '支撑数据'],
  ),
  worker(
    label: '后台任务',
    deploymentKey: 'worker',
    executionModel: '虚拟线程',
    executionDomain: '定时触发',
    responsibilities: ['定时任务', '批处理', '补偿'],
  ),
  management(
    label: 'GM 管理',
    deploymentKey: 'admin',
    executionModel: '虚拟线程',
    executionDomain: '管理',
    responsibilities: ['后台管理', '账号运营', '审批与审计'],
  ),
  observability(
    label: '观测运维',
    deploymentKey: 'observability',
    executionModel: '虚拟线程',
    executionDomain: '日志/监控',
    responsibilities: ['指标', '日志', '告警'],
  );

  const ServerPosition({
    required this.label,
    required this.deploymentKey,
    required this.executionModel,
    required this.executionDomain,
    required this.responsibilities,
  });

  /// 用户可读名称。
  final String label;

  /// 默认部署键；自定义节点的稳定 ID 仍由用户节点键决定。
  final String deploymentKey;

  /// 默认执行模型。
  final String executionModel;

  /// 默认执行域说明。
  final String executionDomain;

  /// 默认职责说明，只作为待确认起点。
  final List<String> responsibilities;

  /// 该定位的默认内部传输；自定义节点切换定位时用它恢复合理默认值。
  String get defaultTransport => switch (this) {
        ServerPosition.management ||
        ServerPosition.observability =>
          'HTTP/REST',
        ServerPosition.worker => '自定义 RPC',
        _ => 'gRPC',
      };

  /// 该定位的默认服务间验证方式。
  String get defaultSecurity => switch (this) {
        ServerPosition.management => '服务 Token',
        ServerPosition.observability => '网络隔离',
        _ => 'mTLS',
      };
}

/// 服务间调用的传输取值；快速开局的“内部传输”和内部监听共用同一份词表。
const serverInternalTransports = <String>[
  'gRPC',
  'HTTP/REST',
  '自定义 RPC',
  '同进程调用',
];

/// 快速开局中的一个服务器节点。
class ServerSlot {
  /// 稳定节点键；用于生成 `role.<key>`、`deployment.<key>` 和链路 ID。
  final String key;

  /// 用户可读名称。
  final String name;

  /// 功能定位。
  final ServerPosition position;

  /// 内部调用传输；取值来自 `COMM.CALL` 的候选。
  final String transport;

  /// 服务间验证方式；取值来自 `COMM.SECURITY` 的候选。
  final String security;

  /// 暴露方式：外部可达 / 仅内部 / 仅本机；空字符串表示按定位推算。
  final String exposure;

  /// 对外协议；空字符串表示跟随接入协议（管理面固定 HTTP/1.1）。
  final String externalProtocol;

  /// 对外端口；0 表示按接入端口与节点顺序推算。
  final int externalPort;

  /// 访问限制；空字符串表示按暴露方式取默认值。
  final String restriction;

  /// 服务器职能；空字符串表示按定位取默认值。
  final String logicRole;

  /// 是否参与热更；热更任务的目标只包含开启该项的服务器。
  final bool hotUpdate;

  /// 用户显式声明的额外内部监听；生成时与内部传输派生的默认监听合并。
  ///
  /// 同一台服务器可以同时通过 HTTP 和自定义 RPC 接受调用；链路各自声明
  /// 协议，端口由这里对应的监听决定。空列表表示只使用派生的默认监听。
  final List<ServerListener> internalListeners;

  /// 用户显式覆盖的副本数；0 表示按容量与可用性自动推算。
  final int replicas;

  /// 用户显式覆盖的单副本 CPU；0 表示使用定位默认值。
  final num cpu;

  /// 用户显式覆盖的单副本内存 MiB；0 表示使用定位默认值。
  final num memoryMiB;

  /// 用户显式覆盖的单实例在线容量；0 表示使用形态与定位的容量假设。
  final int capacityPerReplica;

  /// 是否为拓扑必需节点；必需节点不能在界面删除。
  final bool required;

  const ServerSlot({
    required this.key,
    required this.name,
    required this.position,
    this.transport = 'gRPC',
    this.security = 'mTLS',
    this.exposure = '',
    this.externalProtocol = '',
    this.externalPort = 0,
    this.restriction = '',
    this.logicRole = '',
    this.hotUpdate = true,
    this.internalListeners = const [],
    this.replicas = 0,
    this.cpu = 0,
    this.memoryMiB = 0,
    this.capacityPerReplica = 0,
    this.required = false,
  });

  ServerSlot copyWith({
    String? key,
    String? name,
    ServerPosition? position,
    String? transport,
    String? security,
    String? exposure,
    String? externalProtocol,
    int? externalPort,
    String? restriction,
    String? logicRole,
    bool? hotUpdate,
    List<ServerListener>? internalListeners,
    int? replicas,
    num? cpu,
    num? memoryMiB,
    int? capacityPerReplica,
    bool? required,
  }) =>
      ServerSlot(
        key: key ?? this.key,
        name: name ?? this.name,
        position: position ?? this.position,
        transport: transport ?? this.transport,
        security: security ?? this.security,
        exposure: exposure ?? this.exposure,
        externalProtocol: externalProtocol ?? this.externalProtocol,
        externalPort: externalPort ?? this.externalPort,
        restriction: restriction ?? this.restriction,
        logicRole: logicRole ?? this.logicRole,
        hotUpdate: hotUpdate ?? this.hotUpdate,
        internalListeners: internalListeners ?? this.internalListeners,
        replicas: replicas ?? this.replicas,
        cpu: cpu ?? this.cpu,
        memoryMiB: memoryMiB ?? this.memoryMiB,
        capacityPerReplica: capacityPerReplica ?? this.capacityPerReplica,
        required: required ?? this.required,
      );
}

/// 服务器暴露方式的默认值：入口进程对外、管理面仅本机、其余仅内部。
///
/// 默认值只是起点；用户可以在服务器配置里覆盖，覆盖结果会写进部署对象。
String defaultServerExposure({
  required String position,
  required bool entryProcess,
  required bool commercial,
}) {
  if (position == ServerPosition.management.name)
    return ServerExposure.loopback;
  if (position == ServerPosition.gateway.name) return ServerExposure.external;
  if (position == ServerPosition.business.name) {
    if (!commercial) return ServerExposure.loopback;
    return entryProcess ? ServerExposure.external : ServerExposure.internal;
  }
  return ServerExposure.internal;
}

/// 对外协议的默认值：管理面用 HTTP，其余跟随接入协议。
String defaultServerProtocol({
  required String position,
  required String transport,
}) =>
    position == ServerPosition.management.name ? 'HTTP/1.1' : transport;

/// 对外端口的默认值：入口用接入端口，管理面用接入端口 +1，其余按顺序分配。
int defaultServerPort({
  required String position,
  required bool entryProcess,
  required int clientPort,
  required int index,
}) {
  if (position == ServerPosition.management.name) return clientPort + 1;
  if (entryProcess) return clientPort;
  return 12000 + index * 10;
}

/// 访问限制的默认值：对外必须有限制，本机只能本机访问。
String defaultServerRestriction({
  required String exposure,
  required String security,
}) {
  if (exposure == ServerExposure.external) return ServerRestriction.tlsAuth;
  if (exposure == ServerExposure.loopback) return ServerRestriction.localOnly;
  return security;
}

extension _ServerTopologyBuilder on _StarterBuilder {
  List<ServerSlot> _resolveServerSlots() {
    if (!_commercial) {
      return const [
        ServerSlot(
          key: 'game',
          name: '本地单体进程',
          position: ServerPosition.business,
          transport: '同进程调用',
          security: '网络隔离',
          required: true,
        ),
      ];
    }
    if (request.topology == ServerTopology.custom) {
      final result = <ServerSlot>[];
      for (final slot in request.serverSlots) {
        if (slot.key.trim().isEmpty ||
            result.any((item) => item.key == slot.key)) {
          continue;
        }
        result.add(slot);
      }
      for (final key in _requiredServerKeys) {
        if (!result.any((slot) => slot.key == key)) {
          // 必需节点缺失不再静默补全：记录 PLACEMENT-01 并生成显式占位
          // 节点，让用户看到拓扑缺口，而不是让角色被挂到错误进程。
          _diagnostics.add(
            Diagnostic(
              code: 'PLACEMENT-01',
              severity: DiagnosticSeverity.error,
              path: 'architecture.deployments.deployment.$key',
              relatedIds: ['deployment.$key'],
              explanation: '自定义拓扑缺少必需节点 $key；已生成显式占位节点，'
                  '请在拓扑中补充该节点或调整形态/开关。',
              suggestions: const [
                '在自定义拓扑中添加该必需节点。',
                '或关闭对应功能后重新生成。',
              ],
              blocking: true,
            ),
          );
          result.insert(
            0,
            _defaultSlot(key).copyWith(name: '待补节点：$key'),
          );
        }
      }
      if (request.includeOperations &&
          !result.any((slot) => slot.key == 'admin')) {
        result.add(_defaultSlot('admin'));
      }
      if (request.includeObservability &&
          !result.any((slot) => slot.key == 'observability')) {
        result.add(_defaultSlot('observability'));
      }
      return result;
    }
    final keys = <String>{};
    if (request.topology == ServerTopology.monolith) {
      keys.add('game');
    } else {
      // 独立部署集合由形态声明，而不是从角色 deploymentKey 反推；
      // 否则“网关+逻辑”的持续世界会把社交/经济也拆成独立进程。
      keys.addAll(
        _spec.topologyDeploymentKeys.where(
          (key) => request.includeIdentity || key != 'login',
        ),
      );
      if (request.topology == ServerTopology.controlPlane) keys.add('center');
    }
    if (request.includeOperations) keys.add('admin');
    if (request.includeObservability &&
        request.topology != ServerTopology.monolith) {
      keys.add('observability');
    }
    return [
      for (final key in _orderedServerKeys(keys)) _defaultSlot(key),
    ];
  }

  Set<String> get _requiredServerKeys {
    if (!_commercial || request.topology == ServerTopology.monolith) {
      return const {'game'};
    }
    return {'gateway', if (request.includeIdentity) 'login', 'game'};
  }

  List<String> _orderedServerKeys(Iterable<String> keys) {
    const order = [
      'gateway',
      'login',
      'center',
      'game',
      'social',
      'worker',
      'admin',
      'observability',
    ];
    final remaining = keys.toSet();
    return [
      for (final key in order)
        if (remaining.remove(key)) key,
      ...remaining.toList()..sort(),
    ];
  }

  String _slotName(ServerSlot slot) =>
      slot.name.trim().isEmpty ? slot.key : slot.name.trim();

  ServerSlot _defaultSlot(String key) {
    final existing =
        request.serverSlots.where((slot) => slot.key == key).firstOrNull;
    if (existing != null) return existing;
    final position = _positionForDeployment(key);
    return ServerSlot(
      key: key,
      name: _deploymentName(key),
      position: position,
      transport: _monolith ? '同进程调用' : position.defaultTransport,
      security: _monolith ? '网络隔离' : position.defaultSecurity,
      required: _requiredServerKeys.contains(key),
    );
  }

  ServerPosition _positionForDeployment(String key) => switch (key) {
        'gateway' => ServerPosition.gateway,
        'login' => ServerPosition.login,
        'center' => ServerPosition.center,
        'admin' => ServerPosition.management,
        'observability' => ServerPosition.observability,
        'social' => ServerPosition.support,
        'worker' => ServerPosition.worker,
        _ => ServerPosition.business,
      };

  List<_RoleTemplate> _resolveRoleTemplates() {
    // 逻辑职责必须完整保留；自定义拓扑只改变部署归属，不删除需求或数据域
    // 仍然引用的职责。没有独立部署节点的职责回落到业务逻辑节点。
    // 身份与会话关闭时不再生成认证职责；其他职责仍按形态完整保留。
    final roles = [
      for (final role in _spec.roles)
        if (request.includeIdentity || role.id != 'role.auth') role,
    ];
    // 业务能力派生的角色先合并到同 ID 角色上：一个角色可以承载多个能力，
    // 但仍然是同一个状态 owner 和同一个放置，不重复累加资源。
    for (final capabilityRole in _capability.roles) {
      final index = roles.indexWhere((role) => role.id == capabilityRole.id);
      if (index >= 0) {
        roles[index] = roles[index].merge(
          capabilities: capabilityRole.capabilities,
          stateOwnerFor: capabilityRole.stateOwnerFor,
          responsibilities: capabilityRole.responsibilities,
          archetype: capabilityRole.archetype,
        );
      } else {
        roles.add(capabilityRole);
      }
    }
    // 自定义节点的职能选择必须能影响真实业务角色的部署归属。优先迁移
    // 当前形态的主角色；目录明确声明职能的角色也跟随对应节点，避免只
    // 生成一个空的 role.<node>，而原业务状态仍留在旧服务器。
    if (request.topology == ServerTopology.custom) {
      for (var index = 0; index < roles.length; index++) {
        final role = roles[index];
        final logicRoles = _roleLogicRoles(role);
        final matches = _activeSlots
            .where((slot) => logicRoles.contains(_slotLogicRole(slot)))
            .toList(growable: false);
        if (matches.length == 1) {
          roles[index] = role.relocateTo(matches.single.key);
        } else if (matches.length > 1) {
          _diagnostics.add(
            Diagnostic(
              code: 'PLACEMENT-06',
              severity: DiagnosticSeverity.error,
              path: 'architecture.roles.${role.id}.deploymentRef',
              relatedIds: [
                role.id,
                ...matches.map((slot) => 'deployment.${slot.key}')
              ],
              explanation: '角色 ${role.name} 对应的服务器职能出现在多个节点：'
                  '${matches.map(_slotName).join('、')}；无法唯一决定部署归属。',
              suggestions: const [
                '为每个节点指定不同职能，或合并重复节点后重新生成。',
              ],
              blocking: true,
            ),
          );
        }
      }
    }
    for (final slot in _activeSlots) {
      // 中心只是部署位置；没有角色落位时保持空白部署，由用户选择能力束。
      if (slot.key == 'center') continue;
      final slotLogicRole = _slotLogicRole(slot);
      if (roles.any(
        (role) =>
            role.deploymentKey == slot.key ||
            _roleLogicRoles(role).contains(slotLogicRole),
      )) {
        continue;
      }
      final role = _roleForSlot(slot);
      roles.add(role);
      _extraRoles.add(role);
    }
    // 审计角色独立承担审计写 owner，不与业务角色共享状态边界；
    // 无论是否启用管理面都生成，避免审计数据挂在业务角色下。
    if (!roles.any((role) => role.id == 'role.audit')) {
      roles.add(
        const _RoleTemplate(
          'role.audit',
          '审计与合规',
          'admin',
          '虚拟线程',
          '管理',
          capabilities: ['audit.write'],
          responsibilities: ['审计事件', '合规留痕', '回放与核对'],
        ),
      );
    }
    if (request.includeOperations &&
        !roles.any((role) => role.id == 'role.admin')) {
      final role = _roleForSlot(
        const ServerSlot(
          key: 'admin',
          name: 'GM 管理后台',
          position: ServerPosition.management,
          transport: 'HTTP/REST',
          security: '服务 Token',
        ),
      );
      roles.add(role);
      _extraRoles.add(role);
    }
    // 形态自带角色由数据域声明反推状态所有权：数据域 ownerRef 就是写 owner，
    // 不再依赖 role.ownerFor（需求 ID）冒充状态作用域。
    final ownedDomains = <String, List<String>>{};
    for (final data in _dataTemplates) {
      final owned = ownedDomains.putIfAbsent(data.ownerRef, () => <String>[]);
      // 同一数据域可能同时来自形态模板与能力模板；角色只声明一次。
      if (!owned.contains(data.id)) owned.add(data.id);
    }
    for (var index = 0; index < roles.length; index++) {
      final role = roles[index];
      final owned = ownedDomains[role.id];
      if (owned == null || owned.isEmpty) continue;
      // 能力已经声明了部分数据域时，不能跳过形态模板的其余数据域：否则
      // 同一角色会出现“数据域 ownerRef 指向它，但 stateOwnerFor 没有它”
      // 的半声明，反向核对（OWNER-04）会阻断。
      final missing = [
        for (final domain in owned)
          if (!role.stateOwnerFor.contains(domain)) domain,
      ];
      if (missing.isEmpty) continue;
      roles[index] = role.merge(
        stateOwnerFor: missing,
        stateOwnerMode: role.stateOwnerFor.isEmpty
            ? (role.id == _spec.primaryRoleRef &&
                    _spec.stateOwnerMode.contains('分片')
                ? 'shard'
                : 'active')
            : null,
      );
    }
    return roles;
  }

  _RoleTemplate _roleForSlot(ServerSlot slot) => _RoleTemplate(
        'role.${slot.key}',
        _slotName(slot),
        slot.key,
        slot.position.executionModel,
        slot.position.executionDomain,
        responsibilities: slot.position.responsibilities,
      );

  String _slotLogicRole(ServerSlot slot) => slot.logicRole.isEmpty
      ? ServerLogicRole.defaultForPosition(slot.position.name)
      : slot.logicRole;

  Set<String> _roleLogicRoles(_RoleTemplate role) {
    final result = <String>{
      for (final capability in role.capabilities)
        if (ServerLogicRole.forCapability(capability) case final value?) value,
    };
    if (role.id == 'role.match') result.add(ServerLogicRole.match);
    if (role.id == _spec.primaryRoleRef &&
        (request.archetype == GameArchetype.turnBasedRoom ||
            request.archetype == GameArchetype.realtimeArena)) {
      result.add(ServerLogicRole.battle);
    }
    return result;
  }

  List<_ExecDomainTemplate> _resolveExecutionDomains() {
    final domains = [
      for (final domain in _spec.executionDomains)
        if (request.includeIdentity || domain.ownerRef != 'role.auth') domain,
    ];
    for (final role in _extraRoles) {
      final domainId = 'execution.${role.deploymentKey}';
      if (domains.any((domain) => domain.id == domainId)) continue;
      domains.add(
        _ExecDomainTemplate(domainId, '${role.name}执行域', role.id),
      );
    }
    // 能力执行域带模型、分片键、mailbox、状态后端和 fencing；同一角色
    // 只保留一份，多能力合并不重复建执行域。
    for (final domain in _capability.executionDomains) {
      if (domains.any((item) => item.id == domain.id)) continue;
      domains.add(domain);
    }
    // 审计角色复用宿主部署的执行域，不再生成独立执行域对象。
    domains.removeWhere((domain) => domain.ownerRef == 'role.audit');
    return domains;
  }

  ServerSlot? _slotForRole(String roleRef) {
    final role =
        _roleTemplates.where((template) => template.id == roleRef).firstOrNull;
    if (role == null) return null;
    return _activeSlots
        .where((slot) => slot.key == role.deploymentKey)
        .firstOrNull;
  }

  /// 角色显示名；未知角色回落为 ID，避免编造名称。
  String _roleName(String roleRef) =>
      _roleTemplates.where((role) => role.id == roleRef).firstOrNull?.name ??
      roleRef;

  /// 按放置解析出的部署找 slot；用于能力链路的传输与安全默认值。
  ServerSlot? _slotForDeployment(String deploymentRef) {
    final key = deploymentRef.replaceFirst('deployment.', '');
    return _activeSlots.where((slot) => slot.key == key).firstOrNull;
  }

  bool _hasRoleTemplate(String roleRef) =>
      _roleTemplates.any((role) => role.id == roleRef);

  String _topologySelectionLabel() => switch (request.topology) {
        ServerTopology.monolith => '单进程合并',
        ServerTopology.gatewayLogic => '网关+逻辑',
        ServerTopology.controlPlane => '中心+实例',
        ServerTopology.custom => '按业务拆分',
      };
}
