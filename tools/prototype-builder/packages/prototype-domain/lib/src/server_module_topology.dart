import 'models.dart';
import 'server_topology.dart';

/// 服务器上可归属的模块组件类别。
///
/// 这里的“模块”不是新的构建单元，而是蓝图中已经拥有部署归属的对象：
/// 角色/放置、数据域、任务、配置集和消息契约。链路只描述关系，不进入组件。
enum ServerModuleKind {
  role('角色与放置'),
  dataDomain('数据域'),
  task('任务'),
  configSet('配置集'),
  message('消息契约');

  const ServerModuleKind(this.label);

  /// 面向界面的类别名称。
  final String label;
}

/// 一台服务器上的一个模块组件。
///
/// 组件是只读投影，不持有新的业务事实：`objectRef` 指向蓝图对象，
/// `ownerRef`/`scopeRef` 沿用该对象的 owner 与作用域。消息契约会在生产者
/// 和消费者所在服务器各出现一次，用 [direction] 区分。
class ServerModuleComponent {
  /// 稳定组件 ID；同一对象、部署和方向只产生一个组件。
  final String id;

  /// 蓝图对象 ID。
  final String objectRef;

  /// 展示名称。
  final String name;

  /// 组件类别。
  final ServerModuleKind kind;

  /// 所在部署；空表示没有解析到部署，归入“未归属模块”。
  final String? deploymentRef;

  /// 来源对象的 owner；导入蓝图可能为空。
  final String? ownerRef;

  /// 来源对象的 scopeRef；导入蓝图可能为空。
  final String? scopeRef;

  /// 消息方向：`produce` / `consume`；其他组件为空。
  final String? direction;

  /// 供界面直接展示的补充事实。
  final String detail;

  const ServerModuleComponent({
    required this.id,
    required this.objectRef,
    required this.name,
    required this.kind,
    required this.deploymentRef,
    required this.ownerRef,
    required this.scopeRef,
    required this.direction,
    required this.detail,
  });

  /// 消息方向的界面名称；非消息组件返回空。
  String? get directionLabel => switch (direction) {
        'produce' => '产出',
        'consume' => '消费',
        _ => null,
      };

  /// 是否已经解析到一台已知服务器。
  bool get isAssigned => deploymentRef != null;
}

/// 按服务器分组的模块组件。
class ServerModuleGroup {
  /// 部署引用；空表示“未归属模块”。
  final String? deploymentRef;

  /// 服务器名称或“未归属模块”。
  final String name;

  /// 该组组件；有序、只读、可能为空。
  final List<ServerModuleComponent> components;

  ServerModuleGroup({
    required this.deploymentRef,
    required this.name,
    required List<ServerModuleComponent> components,
  }) : components = List.unmodifiable(components);

  /// 是否已经解析到一台已知服务器。
  bool get isAssigned => deploymentRef != null;
}

/// 跨服务器关系的类别。
///
/// 只有“两台不同服务器”之间的调用、消息路由、数据依赖和热更分发进入
/// 服务器间关系；客户端接入与外部集成属于边界，不在这里重复。
enum ServerRelationKind {
  call(
    '服务器调用',
    true,
    '有链路、有传输、有目标端口的跨服务器调用。',
  ),
  message(
    '消息路由',
    false,
    '消息生产者与消费者不在同一部署；可能复用调用链路，未绑定时不创建网络边。',
  ),
  dataDependency(
    '数据依赖',
    false,
    '数据 owner 在另一台服务器；这是访问依赖，不创建网络调用。',
  ),
  hotUpdate(
    '热更分发',
    false,
    '控制面把热更目标推到其他服务器；不是业务调用。',
  );

  const ServerRelationKind(this.label, this.isNetwork, this.description);

  /// 面向界面的类别名称。
  final String label;

  /// 是否属于实际网络调用。
  final bool isNetwork;

  /// 该类关系的边界说明。
  final String description;
}

/// 一条跨服务器关系。
///
/// 关系是蓝图事实的只读投影：调用来自链路，消息路由来自消息契约端点，
/// 数据依赖来自数据访问链路，热更分发来自带目标部署的任务。关系不合并
/// 不同类别，也不把逻辑依赖伪造成网络边。
class ServerRelation {
  /// 稳定关系 ID。
  final String id;

  /// 关系类别。
  final ServerRelationKind kind;

  /// 来源服务器。
  final String sourceDeploymentRef;

  /// 目标服务器。
  final String targetDeploymentRef;

  /// 来源链路、消息或任务的 owner；可能为空。
  final String? ownerRef;

  /// 来源对象的作用域；可能为空。
  final String? scopeRef;

  /// 调用关系的传输协议；消息路由取承载链路的第一条。
  final String? transport;

  /// 调用关系的验证方式。
  final String? security;

  /// 调用关系的目标端口。
  final int? targetPort;

  /// 承载该关系的链路；消息路由可能为空。
  final List<String> linkRefs;

  /// 该关系关联的消息契约。
  final List<String> messageRefs;

  /// 产生该关系的蓝图对象。
  final List<String> objectRefs;

  /// 供界面展示的边界说明。
  final String detail;

  ServerRelation({
    required this.id,
    required this.kind,
    required this.sourceDeploymentRef,
    required this.targetDeploymentRef,
    required this.ownerRef,
    required this.scopeRef,
    required this.transport,
    required this.security,
    required this.targetPort,
    required List<String> linkRefs,
    required List<String> messageRefs,
    required List<String> objectRefs,
    required this.detail,
  })  : linkRefs = List.unmodifiable(linkRefs),
        messageRefs = List.unmodifiable(messageRefs),
        objectRefs = List.unmodifiable(objectRefs);

  /// 是否属于实际网络调用；消息路由和数据依赖本身不创建网络边。
  bool get isNetwork => kind.isNetwork;
}

/// 按部署汇总服务器模块组件。
///
/// 返回顺序与 `architecture.deployments` 一致；未解析到部署的对象放在最后的
/// “未归属模块”组。没有组件的服务器也会保留，避免“没有模块”和“没有服务器”
/// 混为一谈。返回列表只读。
List<ServerModuleGroup> serverModuleGroups(ArchitectureBlueprint architecture) {
  final deployments = architecture.deployments;
  final deploymentIds = {for (final item in deployments) item.id};
  final components = <String?, List<ServerModuleComponent>>{
    for (final deployment in deployments)
      deployment.id: <ServerModuleComponent>[],
    null: <ServerModuleComponent>[],
  };
  final seen = <String>{};
  void add(ServerModuleComponent component) {
    if (!seen.add(component.id)) return;
    components[component.deploymentRef]!.add(component);
  }

  final roleDeployments = _roleDeployments(architecture, deploymentIds);
  final placementsByRole = <String, List<BlueprintObject>>{};
  for (final placement in architecture.placements) {
    final roleRef = _string(placement.attributes['roleRef']);
    if (roleRef == null) continue;
    placementsByRole.putIfAbsent(roleRef, () => []).add(placement);
  }
  for (final role in architecture.roles) {
    final placements = placementsByRole[role.id] ?? const <BlueprintObject>[];
    final scopesByDeployment = <String, List<String>>{};
    for (final placement in placements) {
      final deploymentRef = _string(placement.attributes['deploymentRef']);
      if (deploymentRef == null || !deploymentIds.contains(deploymentRef)) {
        continue;
      }
      final scope = _string(placement.attributes['scopeRef']) ??
          _string(placement.attributes['realmRef']);
      scopesByDeployment.putIfAbsent(deploymentRef, () => []).add(
            scope ?? '作用域未声明',
          );
    }
    // 放置一旦存在就是权威来源：放置引用全部失效时进入“未归属”，
    // 不能回落到角色兼容字段，否则会把一条坏放置悄悄画到另一台服务器。
    if (scopesByDeployment.isEmpty && placements.isEmpty) {
      final deploymentRef =
          _string(role.attributes['deploymentRef']) ?? _firstRef(role.refs);
      if (deploymentRef != null && deploymentIds.contains(deploymentRef)) {
        scopesByDeployment[deploymentRef] = <String>[];
      }
    }
    if (scopesByDeployment.isEmpty) {
      add(
        ServerModuleComponent(
          id: 'module:${ServerModuleKind.role.name}:${role.id}:unassigned:-',
          objectRef: role.id,
          name: role.name,
          kind: ServerModuleKind.role,
          deploymentRef: null,
          ownerRef: role.id,
          scopeRef: role.scopeRef,
          direction: null,
          detail: '没有解析到部署；悬空引用由 SERVER-04 报告',
        ),
      );
      continue;
    }
    for (final entry in scopesByDeployment.entries) {
      final scopes = entry.value;
      add(
        ServerModuleComponent(
          id: 'module:${ServerModuleKind.role.name}:${role.id}:${entry.key}:-',
          objectRef: role.id,
          name: role.name,
          kind: ServerModuleKind.role,
          deploymentRef: entry.key,
          ownerRef: role.id,
          scopeRef: role.scopeRef,
          direction: null,
          detail: scopes.isEmpty ? '角色声明的部署' : '放置作用域：${scopes.join('、')}',
        ),
      );
    }
  }

  for (final data in architecture.dataDomains) {
    final deploymentRefs = _moduleDeployments(
      data,
      roleDeployments: roleDeployments,
      deploymentIds: deploymentIds,
      deploymentRefsKey: 'deploymentRefs',
    ).toSet();
    if (deploymentRefs.isEmpty) {
      add(
        ServerModuleComponent(
          id: 'module:${ServerModuleKind.dataDomain.name}:${data.id}:unassigned:-',
          objectRef: data.id,
          name: data.name,
          kind: ServerModuleKind.dataDomain,
          deploymentRef: null,
          ownerRef: _string(data.attributes['ownerRef']),
          scopeRef: data.scopeRef,
          direction: null,
          detail: '没有解析到部署；数据归属仍由 OWNER-02/OWNER-04 核对',
        ),
      );
      continue;
    }
    final scope = _string(data.attributes['regionScope']) ?? 'global';
    final writeRegion = _string(data.attributes['writeRegion']);
    final store = _string(data.attributes['store']);
    final detail = [
      scope == 'regional' ? '区域数据' : '全局数据',
      if (writeRegion != null) '写入 $writeRegion',
      if (store != null) '存储 $store',
      if (deploymentRefs.length > 1) '分布在 ${deploymentRefs.length} 台服务器',
    ].join(' · ');
    for (final deploymentRef in deploymentRefs) {
      add(
        ServerModuleComponent(
          id: 'module:${ServerModuleKind.dataDomain.name}:${data.id}:$deploymentRef:-',
          objectRef: data.id,
          name: data.name,
          kind: ServerModuleKind.dataDomain,
          deploymentRef: deploymentRef,
          ownerRef: _string(data.attributes['ownerRef']),
          scopeRef: data.scopeRef,
          direction: null,
          detail: detail,
        ),
      );
    }
  }

  for (final configSet in architecture.configSets) {
    final deploymentRefs = _moduleDeployments(
      configSet,
      roleDeployments: roleDeployments,
      deploymentIds: deploymentIds,
      deploymentRefsKey: 'deploymentRefs',
    );
    final assigned = deploymentRefs.isNotEmpty;
    final targets = assigned ? deploymentRefs : [null];
    for (final deploymentRef in targets) {
      add(
        ServerModuleComponent(
          id: 'module:${ServerModuleKind.configSet.name}:${configSet.id}:${deploymentRef ?? 'unassigned'}:-',
          objectRef: configSet.id,
          name: configSet.name,
          kind: ServerModuleKind.configSet,
          deploymentRef: deploymentRef,
          ownerRef: _string(configSet.attributes['ownerRef']),
          scopeRef: configSet.scopeRef,
          direction: null,
          detail: assigned
              ? '发布 ${_string(configSet.attributes['publish']) ?? '未声明'} · '
                  '格式 ${_string(configSet.attributes['format']) ?? '未声明'}'
              : '没有解析到部署；配置集归属仍由对象引用核对',
        ),
      );
    }
  }

  for (final task in architecture.tasks) {
    final deploymentRefs = _moduleDeployments(
      task,
      roleDeployments: roleDeployments,
      deploymentIds: deploymentIds,
    );
    final assigned = deploymentRefs.isNotEmpty;
    final targets = assigned ? deploymentRefs : [null];
    final targetCount =
        _stringValues(task.attributes['targetDeploymentRefs']).length;
    final interval = task.attributes['intervalMs'];
    for (final deploymentRef in targets) {
      add(
        ServerModuleComponent(
          id: 'module:${ServerModuleKind.task.name}:${task.id}:${deploymentRef ?? 'unassigned'}:-',
          objectRef: task.id,
          name: task.name,
          kind: ServerModuleKind.task,
          deploymentRef: deploymentRef,
          ownerRef: _string(task.attributes['ownerRef']),
          scopeRef: task.scopeRef,
          direction: null,
          detail: assigned
              ? '${interval == null ? '周期未声明' : '每 ${interval}ms'}'
                  '${targetCount > 0 ? ' · 热更目标 $targetCount 台' : ''}'
              : '没有解析到部署；任务归属仍由对象引用核对',
        ),
      );
    }
  }

  for (final message in architecture.messageContracts) {
    final producers = _messageDeployments(
      message,
      deploymentKey: 'producerDeploymentRefs',
      roleKey: 'producers',
      roleDeployments: roleDeployments,
      deploymentIds: deploymentIds,
      architecture: architecture,
    );
    final consumers = _messageDeployments(
      message,
      deploymentKey: 'consumerDeploymentRefs',
      roleKey: 'consumers',
      roleDeployments: roleDeployments,
      deploymentIds: deploymentIds,
      architecture: architecture,
    );
    if (producers.isEmpty && consumers.isEmpty) {
      add(
        ServerModuleComponent(
          id: 'module:${ServerModuleKind.message.name}:${message.id}:unassigned:-',
          objectRef: message.id,
          name: message.name,
          kind: ServerModuleKind.message,
          deploymentRef: null,
          ownerRef: _string(message.attributes['ownerRef']),
          scopeRef: message.scopeRef,
          direction: null,
          detail: '没有解析到生产者/消费者部署；消息契约仍由 MESSAGE-07 核对',
        ),
      );
      continue;
    }
    final detail = '${_string(message.attributes['semantic']) ?? '语义未声明'} · '
        '${_string(message.attributes['delivery']) ?? '交付未声明'}';
    for (final deploymentRef in producers) {
      add(
        ServerModuleComponent(
          id: 'module:${ServerModuleKind.message.name}:${message.id}:$deploymentRef:produce',
          objectRef: message.id,
          name: message.name,
          kind: ServerModuleKind.message,
          deploymentRef: deploymentRef,
          ownerRef: _string(message.attributes['ownerRef']),
          scopeRef: message.scopeRef,
          direction: 'produce',
          detail: detail,
        ),
      );
    }
    for (final deploymentRef in consumers) {
      add(
        ServerModuleComponent(
          id: 'module:${ServerModuleKind.message.name}:${message.id}:$deploymentRef:consume',
          objectRef: message.id,
          name: message.name,
          kind: ServerModuleKind.message,
          deploymentRef: deploymentRef,
          ownerRef: _string(message.attributes['ownerRef']),
          scopeRef: message.scopeRef,
          direction: 'consume',
          detail: detail,
        ),
      );
    }
  }

  int kindOrder(ServerModuleKind kind) => ServerModuleKind.values.indexOf(kind);
  for (final list in components.values) {
    list.sort((a, b) {
      final byKind = kindOrder(a.kind).compareTo(kindOrder(b.kind));
      if (byKind != 0) return byKind;
      final byName = a.name.compareTo(b.name);
      if (byName != 0) return byName;
      return a.id.compareTo(b.id);
    });
  }

  final groups = <ServerModuleGroup>[
    for (final deployment in deployments)
      ServerModuleGroup(
        deploymentRef: deployment.id,
        name: deployment.name,
        components: components[deployment.id]!,
      ),
  ];
  final unassigned = components[null]!;
  if (unassigned.isNotEmpty) {
    groups.add(
      ServerModuleGroup(
        deploymentRef: null,
        name: '未归属模块',
        components: unassigned,
      ),
    );
  }
  return List.unmodifiable(groups);
}

/// 派生跨服务器关系。
///
/// 定义边界：
/// - 调用：`kind=server` 且两端部署不同，来自链路。
/// - 消息路由：消息契约的生产者/消费者部署不同；是否走网络由承载链路决定。
/// - 数据依赖：`kind=data` 且两端部署不同；只表示访问依赖，不表示网络调用。
/// - 热更分发：任务 owner 部署与 `targetDeploymentRefs` 中不同服务器之间。
///
/// 客户端接入、外部集成和同部署链路不进入本列表。返回列表只读、按来源
/// 服务器、目标服务器和关系类别排序。
List<ServerRelation> serverModuleRelations(
  ArchitectureBlueprint architecture,
) =>
    _ServerRelationProjection(architecture).build();

/// 从已有蓝图投影关系；各类关系共用部署过滤、去重和排序规则。
class _ServerRelationProjection {
  /// 只读的蓝图输入。
  final ArchitectureBlueprint architecture;

  /// 可进入关系结果的部署 ID。
  late final Set<String> deploymentIds = {
    for (final item in architecture.deployments) item.id,
  };

  /// 链路索引，用于读取关系归属与作用域。
  late final Map<String, BlueprintObject> linksById = {
    for (final link in architecture.links) link.id: link,
  };

  /// 由权威放置解析的角色部署集合。
  late final Map<String, Set<String>> roleDeployments =
      _roleDeployments(architecture, deploymentIds);

  /// 已展开到部署端点对的链路边。
  late final List<ServerTopologyEdge> edges = serverTopologyEdges(architecture);

  /// 以稳定 ID 去重的关系，保留投影插入顺序。
  final Map<String, ServerRelation> relations = {};

  _ServerRelationProjection(this.architecture);

  /// 投影所有关系并返回按部署和类别排序的只读列表，不修改蓝图。
  List<ServerRelation> build() {
    _addLinkRelations();
    for (final message in architecture.messageContracts) {
      _addMessageRelations(message);
    }
    _addHotUpdateRelations();
    return _sortedRelations();
  }

  void _add(ServerRelation relation) {
    if (relation.sourceDeploymentRef == relation.targetDeploymentRef) return;
    if (!deploymentIds.contains(relation.sourceDeploymentRef) ||
        !deploymentIds.contains(relation.targetDeploymentRef)) {
      return;
    }
    relations[relation.id] = relation;
  }

  void _addLinkRelations() {
    final edgeCounts = <String, int>{};
    for (final edge in edges) {
      edgeCounts[edge.linkRef] = (edgeCounts[edge.linkRef] ?? 0) + 1;
    }
    for (final edge in edges) {
      final source = edge.sourceDeploymentRef;
      final target = edge.targetDeploymentRef;
      if (source == null || target == null || source == target) continue;
      final link = linksById[edge.linkRef];
      final ownerRef = _string(link?.attributes['ownerRef']);
      final multiplicity = edgeCounts[edge.linkRef] ?? 1;
      if (edge.kind == 'server') {
        _add(
          ServerRelation(
            id: multiplicity > 1
                ? 'call:${edge.linkRef}:$source:$target'
                : 'call:${edge.linkRef}',
            kind: ServerRelationKind.call,
            sourceDeploymentRef: source,
            targetDeploymentRef: target,
            ownerRef: ownerRef,
            scopeRef: link?.scopeRef,
            transport: edge.transport,
            security: edge.security,
            targetPort: edge.targetPort,
            linkRefs: [edge.linkRef],
            messageRefs: edge.messageRefs,
            objectRefs: [edge.linkRef],
            detail: edge.messageRefs.isEmpty
                ? '无消息契约的服务器调用'
                : '承载 ${edge.messageRefs.length} 条消息契约',
          ),
        );
      } else if (edge.kind == 'data') {
        _add(
          ServerRelation(
            id: multiplicity > 1
                ? 'data:${edge.linkRef}:$source:$target'
                : 'data:${edge.linkRef}',
            kind: ServerRelationKind.dataDependency,
            sourceDeploymentRef: source,
            targetDeploymentRef: target,
            ownerRef: ownerRef,
            scopeRef: link?.scopeRef,
            transport: edge.transport,
            security: edge.security,
            targetPort: edge.targetPort,
            linkRefs: [edge.linkRef],
            messageRefs: const [],
            objectRefs: [edge.linkRef],
            detail: '数据 owner 在目标服务器；这是访问依赖，不是网络调用',
          ),
        );
      }
    }
  }

  void _addMessageRelations(BlueprintObject message) {
    final rawRoutes = message.attributes['linkRoutes'];
    final hasDeclaredRoutes = rawRoutes is List && rawRoutes.isNotEmpty;
    final pairs = <String, _MessageRelationPair>{};
    if (hasDeclaredRoutes) {
      _collectDeclaredMessageRoutes(message, pairs);
    } else {
      _collectFallbackMessageRoutes(message, pairs);
    }
    for (final pair in pairs.values) {
      _add(pair.toRelation(message));
    }
  }

  void _collectDeclaredMessageRoutes(
    BlueprintObject message,
    Map<String, _MessageRelationPair> pairs,
  ) {
    // 生成蓝图带有 linkRoutes 时，链路端点是消息关系的唯一来源。
    // 一个角色有多个放置时，只展开实际声明的生产者→消费者端点对，
    // 不把所有 producerDeploymentRefs 与 consumerDeploymentRefs 交叉配对。
    for (final route in _messageRouteEntries(message)) {
      final producers = roleDeployments[route.from] ?? const <String>{};
      final consumers = roleDeployments[route.to] ?? const <String>{};
      final sourcePlacement =
          _routePlacementDeployment(route.fromPlacementRef, route.from);
      final targetPlacement =
          _routePlacementDeployment(route.toPlacementRef, route.to);
      if ((route.fromPlacementRef != null && sourcePlacement == null) ||
          (route.toPlacementRef != null && targetPlacement == null)) continue;
      // 两端放置本身已经明确声明部署对；即使链路缺失也应保留这一条
      // 消息事实，随后显示为未绑定传输，不能补出其它部署组合。
      if (sourcePlacement != null && targetPlacement != null) {
        _collectPair(pairs, sourcePlacement, targetPlacement, const []);
      }
      final carrying = edges.where(
        (edge) =>
            edge.kind == 'server' &&
            edge.linkRef == route.linkRef &&
            edge.sourceRef == route.from &&
            edge.targetRef == route.to &&
            (sourcePlacement == null ||
                edge.sourceDeploymentRef == sourcePlacement) &&
            (targetPlacement == null ||
                edge.targetDeploymentRef == targetPlacement),
      );
      for (final edge in carrying) {
        final producer = edge.sourceDeploymentRef;
        final consumer = edge.targetDeploymentRef;
        if (producer == null ||
            consumer == null ||
            !producers.contains(producer) ||
            !consumers.contains(consumer)) continue;
        _collectPair(pairs, producer, consumer, [edge]);
      }
    }
  }

  /// 显式路由放置必须属于其角色；无效引用由领域校验报告，不推造替代部署。
  String? _routePlacementDeployment(String? placementRef, String roleRef) {
    if (placementRef == null) return null;
    final placement = architecture.placements
        .where(
          (item) =>
              item.id == placementRef &&
              item.kind == 'rolePlacement' &&
              item.attributes['roleRef'] == roleRef,
        )
        .firstOrNull;
    final deployment = _string(placement?.attributes['deploymentRef']);
    return deploymentIds.contains(deployment) ? deployment : null;
  }

  void _collectFallbackMessageRoutes(
    BlueprintObject message,
    Map<String, _MessageRelationPair> pairs,
  ) {
    // 旧蓝图只有 producers/consumers 与 linkRefs，无法恢复端点对应关系；
    // 保留原有部署交叉配对回退，并由校验层提示缺少 linkRoutes。
    final linkRefs = _stringValues(message.attributes['linkRefs']).toSet();
    final producers = _messageDeployments(
      message,
      deploymentKey: 'producerDeploymentRefs',
      roleKey: 'producers',
      roleDeployments: roleDeployments,
      deploymentIds: deploymentIds,
    );
    final consumers = _messageDeployments(
      message,
      deploymentKey: 'consumerDeploymentRefs',
      roleKey: 'consumers',
      roleDeployments: roleDeployments,
      deploymentIds: deploymentIds,
    );
    for (final producer in producers) {
      for (final consumer in consumers) {
        if (producer == consumer) continue;
        final carrying = edges.where(
          (edge) =>
              edge.kind == 'server' &&
              linkRefs.contains(edge.linkRef) &&
              edge.sourceDeploymentRef == producer &&
              edge.targetDeploymentRef == consumer,
        );
        _collectPair(pairs, producer, consumer, carrying);
      }
    }
  }

  void _collectPair(
    Map<String, _MessageRelationPair> pairs,
    String producer,
    String consumer,
    Iterable<ServerTopologyEdge> carrying,
  ) {
    if (producer == consumer) return;
    final pair = pairs.putIfAbsent(
      '$producer|$consumer',
      () => _MessageRelationPair(producer, consumer),
    );
    for (final edge in carrying) {
      pair.addEdge(edge);
    }
  }

  void _addHotUpdateRelations() {
    for (final task in architecture.tasks) {
      final targets = _stringValues(task.attributes['targetDeploymentRefs']);
      if (targets.isEmpty) continue;
      final owners = _moduleDeployments(
        task,
        roleDeployments: roleDeployments,
        deploymentIds: deploymentIds,
      );
      for (final owner in owners) {
        for (final target in targets) {
          if (target == owner) continue;
          _add(
            ServerRelation(
              id: owners.length == 1
                  ? 'hotUpdate:${task.id}:$target'
                  : 'hotUpdate:${task.id}:$owner:$target',
              kind: ServerRelationKind.hotUpdate,
              sourceDeploymentRef: owner,
              targetDeploymentRef: target,
              ownerRef: _string(task.attributes['ownerRef']),
              scopeRef: task.scopeRef,
              transport: null,
              security: null,
              targetPort: null,
              linkRefs: const [],
              messageRefs: const [],
              objectRefs: [task.id],
              detail: '控制面分发到目标服务器；不是业务调用',
            ),
          );
        }
      }
    }
  }

  List<ServerRelation> _sortedRelations() {
    final deploymentOrder = {
      for (var index = 0; index < architecture.deployments.length; index++)
        architecture.deployments[index].id: index,
    };
    int order(String ref) =>
        deploymentOrder[ref] ?? architecture.deployments.length;
    final result = relations.values.toList();
    result.sort((a, b) {
      final bySource = order(a.sourceDeploymentRef).compareTo(
        order(b.sourceDeploymentRef),
      );
      if (bySource != 0) return bySource;
      final byTarget = order(a.targetDeploymentRef).compareTo(
        order(b.targetDeploymentRef),
      );
      if (byTarget != 0) return byTarget;
      final byKind = a.kind.index.compareTo(b.kind.index);
      if (byKind != 0) return byKind;
      return a.id.compareTo(b.id);
    });
    return List.unmodifiable(result);
  }
}

/// 一条消息的部署端点对；汇总同一对端点上的承载链路而不改变路由。
class _MessageRelationPair {
  /// 生产者所在部署。
  final String producer;

  /// 消费者所在部署。
  final String consumer;

  /// 按链路与端点去重的承载边，保留首次插入顺序。
  final Map<String, ServerTopologyEdge> carrying = {};

  _MessageRelationPair(this.producer, this.consumer);

  /// 汇总已有承载边；仅修改本次投影，不修改蓝图。
  void addEdge(ServerTopologyEdge edge) {
    final key = [
      edge.linkRef,
      edge.sourceRef,
      edge.targetRef,
      edge.sourceDeploymentRef,
      edge.targetDeploymentRef,
    ].join('|');
    carrying[key] = edge;
  }

  /// 生成端点对的只读关系；无承载边时保留未绑定传输的消息事实。
  ServerRelation toRelation(BlueprintObject message) {
    final first = carrying.values.firstOrNull;
    final linkRefs =
        {for (final edge in carrying.values) edge.linkRef}.toList();
    return ServerRelation(
      id: 'message:${message.id}:$producer:$consumer',
      kind: ServerRelationKind.message,
      sourceDeploymentRef: producer,
      targetDeploymentRef: consumer,
      ownerRef: _string(message.attributes['ownerRef']),
      scopeRef: message.scopeRef,
      transport: first?.transport,
      security: first?.security,
      targetPort: first?.targetPort,
      linkRefs: linkRefs,
      messageRefs: [message.id],
      objectRefs: [message.id],
      detail: linkRefs.isEmpty
          ? '未绑定传输链路；消息契约本身不创建网络边'
          : '经 ${linkRefs.length} 条链路承载',
    );
  }
}

Map<String, Set<String>> _roleDeployments(
  ArchitectureBlueprint architecture,
  Set<String> deploymentIds,
) {
  final result = <String, Set<String>>{};
  final placedRoles = <String>{};
  for (final placement in architecture.placements) {
    final roleRef = _string(placement.attributes['roleRef']);
    if (roleRef != null) placedRoles.add(roleRef);
  }
  for (final role in architecture.roles) {
    if (placedRoles.contains(role.id)) continue;
    final deploymentRef =
        _string(role.attributes['deploymentRef']) ?? _firstRef(role.refs);
    if (deploymentRef != null && deploymentIds.contains(deploymentRef)) {
      result.putIfAbsent(role.id, () => <String>{}).add(deploymentRef);
    }
  }
  for (final placement in architecture.placements) {
    final roleRef = _string(placement.attributes['roleRef']);
    final deploymentRef = _string(placement.attributes['deploymentRef']);
    if (roleRef == null ||
        deploymentRef == null ||
        !deploymentIds.contains(deploymentRef)) {
      continue;
    }
    result.putIfAbsent(roleRef, () => <String>{}).add(deploymentRef);
  }
  return result;
}

List<String> _messageDeployments(
  BlueprintObject message, {
  required String deploymentKey,
  required String roleKey,
  required Map<String, Set<String>> roleDeployments,
  required Set<String> deploymentIds,
  ArchitectureBlueprint? architecture,
}) {
  final result = <String>[];
  void add(String? deploymentRef) {
    if (deploymentRef == null ||
        !deploymentIds.contains(deploymentRef) ||
        result.contains(deploymentRef)) {
      return;
    }
    result.add(deploymentRef);
  }

  final rawRoutes = message.attributes['linkRoutes'];
  if (architecture != null && rawRoutes is List && rawRoutes.isNotEmpty) {
    final producerSide = roleKey == 'producers';
    final edges = serverTopologyEdges(architecture);
    for (final route in _messageRouteEntries(message)) {
      final roleRef = producerSide ? route.from : route.to;
      final placementRef =
          producerSide ? route.fromPlacementRef : route.toPlacementRef;
      if (placementRef != null) {
        final placement = architecture.placements
            .where((item) =>
                item.kind == 'rolePlacement' &&
                item.id == placementRef &&
                item.attributes['roleRef'] == roleRef)
            .firstOrNull;
        add(_string(placement?.attributes['deploymentRef']));
        continue;
      }
      for (final edge in edges.where((edge) =>
          edge.linkRef == route.linkRef &&
          edge.sourceRef == route.from &&
          edge.targetRef == route.to)) {
        add(producerSide ? edge.sourceDeploymentRef : edge.targetDeploymentRef);
      }
    }
    return result;
  }
  for (final value in _stringValues(message.attributes[deploymentKey])) {
    add(value);
  }
  if (message.attributes.containsKey(deploymentKey)) return result;
  for (final roleRef in _stringValues(message.attributes[roleKey])) {
    for (final deploymentRef in roleDeployments[roleRef] ?? const <String>{}) {
      add(deploymentRef);
    }
  }
  return result;
}

List<String> _moduleDeployments(
  BlueprintObject module, {
  required Map<String, Set<String>> roleDeployments,
  required Set<String> deploymentIds,
  String? deploymentRefsKey,
}) {
  final result = <String>{};
  final explicit = <String>{
    for (final value in _stringValues(module.attributes[deploymentRefsKey]))
      if (deploymentIds.contains(value)) value,
  };
  final single = _string(module.attributes['deploymentRef']);
  if (single != null && deploymentIds.contains(single)) explicit.add(single);
  if (explicit.isNotEmpty) {
    result.addAll(explicit);
  } else {
    result.addAll(
      roleDeployments[_string(module.attributes['ownerRef'])] ?? const {},
    );
  }
  return result.toList()..sort();
}

String? _string(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

String? _firstRef(List<String> refs) => refs.isEmpty ? null : refs.first;

List<String> _stringValues(Object? value) {
  if (value is! List) return const [];
  return [
    for (final item in value)
      if (item != null && item.toString().trim().isNotEmpty)
        item.toString().trim(),
  ];
}

List<
    ({
      String from,
      String to,
      String linkRef,
      String? fromPlacementRef,
      String? toPlacementRef
    })> _messageRouteEntries(
  BlueprintObject message,
) {
  final rawRoutes = message.attributes['linkRoutes'];
  if (rawRoutes is! List) return const [];
  final routes = <({
    String from,
    String to,
    String linkRef,
    String? fromPlacementRef,
    String? toPlacementRef
  })>[];
  for (final raw in rawRoutes) {
    if (raw is! Map) continue;
    final from = _string(raw['from']);
    final to = _string(raw['to']);
    final linkRef = _string(raw['linkRef']);
    if (from == null || to == null || linkRef == null) continue;
    routes.add((
      from: from,
      to: to,
      linkRef: linkRef,
      fromPlacementRef: _string(raw['fromPlacementRef']),
      toPlacementRef: _string(raw['toPlacementRef'])
    ));
  }
  return routes;
}
