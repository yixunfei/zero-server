part of 'architecture_starter.dart';

/// 一条消息路由：一个方向（source → target）、一条承载链路、一组消息族。
///
/// 链路只负责传输，因此一条链路只表达一个方向；同一消息族有多个端点对时
/// 会落到多条链路上，`MessageContract.linkRefs` 因此是列表。端点没有能力
/// 契约端口时链路仍然存在（传输路径是真实的），但不会产生装配边，由
/// `MESSAGE-07` 报告缺口。
class _MessageRoute {
  _MessageRoute({
    required this.linkId,
    required this.sourceRef,
    required this.targetRef,
    required this.sourcePortRef,
    required this.targetPortRef,
    required this.sourcePlacementRef,
    required this.targetPlacementRef,
  });

  final String linkId;
  final String sourceRef;
  final String targetRef;
  final String? sourcePortRef;
  final String? targetPortRef;
  final String? sourcePlacementRef;
  final String? targetPlacementRef;
  final List<String> messageIds = <String>[];
}

extension _MessageRouting on _StarterBuilder {
  /// 消息绑定的链路：路由派生后可能有多个（一个端点对一条）。
  List<String> _linkRefsFor(_CapabilityMessagePlan plan) =>
      _messageLinkRefs[plan.id] ?? <String>[plan.linkRef];

  /// 角色 → 契约端口。
  ///
  /// 端口来自需求节点：能力需求是 `capability.<能力>`，基线需求是
  /// `core.gameplay`、`identity.access`、`admin.operations`。同一角色有多个
  /// 端口时按 ID 排序，能力端口与基线端口同时存在时能力端口优先（先加入）。
  Map<String, List<String>> _rolePorts() {
    final ports = <String, List<String>>{};
    void add(String roleRef, String requirementId) {
      final port = 'port.$requirementId';
      final list = ports.putIfAbsent(roleRef, () => <String>[]);
      if (!list.contains(port)) list.add(port);
    }

    for (final capability in _capability.capabilities) {
      add(capability.roleId, 'capability.${capability.id}');
    }
    add(_spec.primaryRoleRef, 'core.gameplay');
    if (request.includeIdentity) add('role.auth', 'identity.access');
    if (request.includeOperations) add('role.admin', 'admin.operations');
    return ports;
  }

  /// 端点端口：消息 owner 侧优先使用声明该消息的能力端口。
  ///
  /// 一个角色可以有多个能力（例如区服目录同时拥有目录与状态），声明消息的
  /// 能力决定它用哪个端口；其余端点取该角色的首个端口，没有端口时返回空。
  String? _endpointPort(
    _CapabilityMessagePlan plan,
    String roleRef,
    Map<String, List<String>> ports,
  ) {
    final candidates = ports[roleRef];
    if (candidates == null || candidates.isEmpty) return null;
    if (roleRef == plan.ownerRef) {
      final own = 'port.capability.${plan.capability.id}';
      if (candidates.contains(own)) return own;
    }
    return candidates.first;
  }

  /// 为每条消息的每个端点对派生链路。
  ///
  /// 已有同向链路会被复用（例如管理面到账号的 `link.admin-account`）；没有
  /// 同向链路时按端点新建，避免把反向消息挂在一条方向相反的链路上。
  void _routeMessages() {
    final ports = _rolePorts();
    final routes =
        <(String, String, String?, String?, String?, String?), _MessageRoute>{};
    for (final plan in _capability.messages) {
      final linkRefs = <String>{};
      for (final producer in plan.producers) {
        for (final consumer in plan.consumers) {
          for (final pair in _messagePlacementPairs(producer, consumer)) {
            final route = producer == consumer
                ? _selfRoute(
                    plan,
                    producer,
                    pair.$1,
                    ports,
                    routes,
                  )
                : _directedRoute(
                    plan,
                    producer,
                    consumer,
                    pair.$1,
                    pair.$2,
                    ports,
                    routes,
                  );
            route.messageIds.add(plan.id);
            linkRefs.add(route.linkId);
          }
        }
      }
      // 没有可用端点对就保留为空，让组合校验指出缺少真实传输路径；
      // 不能把角色入口链路拿来冒充实际部署间的消息路由。
      _messageLinkRefs[plan.id] = linkRefs.toList()..sort();
    }
  }

  /// 有向路由：复用同向链路，或按端点新建一条传输链路。
  _MessageRoute _directedRoute(
    _CapabilityMessagePlan plan,
    String producer,
    String consumer,
    String? sourcePlacementRef,
    String? targetPlacementRef,
    Map<String, List<String>> ports,
    Map<(String, String, String?, String?, String?, String?), _MessageRoute>
        routes,
  ) {
    final persistedSourcePlacement =
        _routePlacementRef(producer, sourcePlacementRef);
    final persistedTargetPlacement =
        _routePlacementRef(consumer, targetPlacementRef);
    final sourcePort = _endpointPort(plan, producer, ports);
    final targetPort = _endpointPort(plan, consumer, ports);
    final key = (
      producer,
      consumer,
      sourcePort,
      targetPort,
      persistedSourcePlacement,
      persistedTargetPlacement,
    );
    final cached = routes[key];
    if (cached != null) return cached;
    final existing = _linkIdForEndpoints(
      producer,
      consumer,
      sourcePort,
      targetPort,
      persistedSourcePlacement,
      persistedTargetPlacement,
      routes,
    );
    final String linkId;
    if (existing != null) {
      linkId = existing;
    } else {
      linkId = _uniqueRouteLinkId(
        _placementRouteId(
          'link.${_shortRef(producer)}-${_shortRef(consumer)}',
          persistedSourcePlacement,
          persistedTargetPlacement,
        ),
        producer,
        consumer,
        sourcePort,
        targetPort,
        sourcePlacementRef,
        targetPlacementRef,
        routes,
      );
      _serverLink(
        linkId,
        '${_roleName(producer)} → ${_roleName(consumer)}',
        sourceRef: producer,
        targetRef: consumer,
        ownerRef: consumer,
        slot: _routeSlot(
          producer,
          consumer,
          sourcePlacementRef: sourcePlacementRef,
          targetPlacementRef: targetPlacementRef,
        ),
        sourcePlacementRef: persistedSourcePlacement,
        targetPlacementRef: persistedTargetPlacement,
      );
    }
    _recordLinkPorts(linkId, sourcePort, targetPort);
    final route = _MessageRoute(
      linkId: linkId,
      sourceRef: producer,
      targetRef: consumer,
      sourcePortRef: sourcePort,
      targetPortRef: targetPort,
      sourcePlacementRef: persistedSourcePlacement,
      targetPlacementRef: persistedTargetPlacement,
    );
    routes[key] = route;
    return route;
  }

  /// 自环路由：生产者与消费者是同一个角色，例如 Actor 自己读写快照。
  ///
  /// 这不是网络链路，而是执行域内的本地通道；单独建一条 `-local` 链路，
  /// 避免把本地消息挂到入口链路上假装它跨进程传输。
  _MessageRoute _selfRoute(
    _CapabilityMessagePlan plan,
    String roleRef,
    String? placementRef,
    Map<String, List<String>> ports,
    Map<(String, String, String?, String?, String?, String?), _MessageRoute>
        routes,
  ) {
    final persistedPlacement = _routePlacementRef(roleRef, placementRef);
    final port = _endpointPort(plan, roleRef, ports);
    final key = (
      roleRef,
      roleRef,
      port,
      port,
      persistedPlacement,
      persistedPlacement,
    );
    final cached = routes[key];
    if (cached != null) return cached;
    final linkId = _uniqueRouteLinkId(
      _placementRouteId('link.${_shortRef(roleRef)}-local', persistedPlacement,
          persistedPlacement),
      roleRef,
      roleRef,
      port,
      port,
      persistedPlacement,
      persistedPlacement,
      routes,
    );
    _serverLink(
      linkId,
      '${_roleName(roleRef)} 本地执行域',
      sourceRef: roleRef,
      targetRef: roleRef,
      ownerRef: roleRef,
      slot: ServerSlot(
        key: 'local-$roleRef',
        name: '同进程',
        position: ServerPosition.business,
        transport: '本地执行域',
        security: '进程内',
      ),
      sourcePlacementRef: persistedPlacement,
      targetPlacementRef: persistedPlacement,
    );
    _recordLinkPorts(linkId, port, port);
    final route = _MessageRoute(
      linkId: linkId,
      sourceRef: roleRef,
      targetRef: roleRef,
      sourcePortRef: port,
      targetPortRef: port,
      sourcePlacementRef: persistedPlacement,
      targetPlacementRef: persistedPlacement,
    );
    routes[key] = route;
    return route;
  }

  /// 已存在的同向链路；没有时返回空。
  String? _linkIdForEndpoints(
    String sourceRef,
    String targetRef,
    String? sourcePort,
    String? targetPort,
    String? sourcePlacementRef,
    String? targetPlacementRef,
    Map<(String, String, String?, String?, String?, String?), _MessageRoute>
        routes,
  ) {
    for (final entry in _linkEndpoints.entries) {
      if (entry.value.$1 == sourceRef && entry.value.$2 == targetRef) {
        final routed = routes.values
            .where((route) => route.linkId == entry.key)
            .firstOrNull;
        if (routed != null &&
            (routed.sourcePortRef != sourcePort ||
                routed.targetPortRef != targetPort)) {
          continue;
        }
        final ports = _linkPortPair(entry.key);
        if (ports != null &&
            (ports.$1 != sourcePort || ports.$2 != targetPort)) {
          continue;
        }
        // A predeclared relation without contract ports is not a message
        // route. Keep it separate when this message has resolved ports so a
        // later message cannot silently decorate the earlier relation.
        if (ports == null && (sourcePort != null || targetPort != null)) {
          continue;
        }
        final link = _links.where((item) => item.id == entry.key).firstOrNull;
        if (link?.attributes['sourcePlacementRef'] != sourcePlacementRef ||
            link?.attributes['targetPlacementRef'] != targetPlacementRef) {
          continue;
        }
        return entry.key;
      }
    }
    return null;
  }

  (String?, String?)? _linkPortPair(String linkId) {
    final cached = _linkPorts[linkId];
    if (cached != null) return cached;
    final link = _links.where((item) => item.id == linkId).firstOrNull;
    if (link == null) return null;
    final source = link.attributes['sourcePortRef']?.toString();
    final target = link.attributes['targetPortRef']?.toString();
    if (source == null && target == null) return null;
    return (source, target);
  }

  /// 路由链路 ID：端点不同却撞到已有 ID 时追加序号，绝不覆盖。
  String _uniqueRouteLinkId(
    String base,
    String sourceRef,
    String targetRef,
    String? sourcePort,
    String? targetPort,
    String? sourcePlacementRef,
    String? targetPlacementRef,
    Map<(String, String, String?, String?, String?, String?), _MessageRoute>
        routes,
  ) {
    var candidate = base;
    var suffix = 2;
    while (true) {
      final existing = _linkEndpoints[candidate];
      if (existing == null) {
        // 该 ID 可能已被其他类型的对象占用；`_object` 会静默去重，这里先避开。
        if (!_objectIds.contains(candidate)) return candidate;
      } else if (existing.$1 == sourceRef && existing.$2 == targetRef) {
        final routed = routes.values
            .where((route) => route.linkId == candidate)
            .firstOrNull;
        final ports = _linkPortPair(candidate);
        final routedPortsConflict = routed != null &&
            (routed.sourcePortRef != sourcePort ||
                routed.targetPortRef != targetPort);
        final declaredPortsConflict = (ports != null &&
                (ports.$1 != sourcePort || ports.$2 != targetPort)) ||
            (ports == null && (sourcePort != null || targetPort != null));
        final link = _links.where((item) => item.id == candidate).firstOrNull;
        final placementConflict =
            link?.attributes['sourcePlacementRef'] != sourcePlacementRef ||
                link?.attributes['targetPlacementRef'] != targetPlacementRef;
        if (!routedPortsConflict &&
            !declaredPortsConflict &&
            !placementConflict) return candidate;
      }
      candidate = '$base-${suffix++}';
    }
  }

  /// 只把同一作用区域中的生产放置与消费放置配对；不推导跨区笛卡尔积。
  List<(String?, String?)> _messagePlacementPairs(
    String producer,
    String consumer,
  ) {
    final sources = _placementObjectsForRole(producer);
    final targets = _placementObjectsForRole(consumer);
    if (sources.isEmpty && producer.startsWith('role.')) return const [];
    if (targets.isEmpty && consumer.startsWith('role.')) return const [];
    if (sources.isEmpty || targets.isEmpty) {
      return [
        for (final source
            in sources.isEmpty ? <BlueprintObject?>[null] : sources)
          for (final target
              in targets.isEmpty ? <BlueprintObject?>[null] : targets)
            (source?.id, target?.id),
      ];
    }
    final sourcesByScope = <String, List<BlueprintObject>>{};
    final targetsByScope = <String, List<BlueprintObject>>{};
    for (final placement in sources) {
      sourcesByScope
          .putIfAbsent(
            placement.attributes['scopeRef']?.toString() ?? '',
            () => <BlueprintObject>[],
          )
          .add(placement);
    }
    for (final placement in targets) {
      targetsByScope
          .putIfAbsent(
            placement.attributes['scopeRef']?.toString() ?? '',
            () => <BlueprintObject>[],
          )
          .add(placement);
    }
    final result = <(String?, String?)>[];
    for (final entry in sourcesByScope.entries) {
      final scopeTargets = targetsByScope[entry.key];
      if (scopeTargets == null) continue;
      // 同一作用域内按各自计划顺序一对一配对；多对多不展开成全组合。
      final pairCount = entry.value.length < scopeTargets.length
          ? entry.value.length
          : scopeTargets.length;
      for (var index = 0; index < pairCount; index++) {
        result.add((entry.value[index].id, scopeTargets[index].id));
      }
    }
    return result;
  }

  List<BlueprintObject> _placementObjectsForRole(String roleRef) => _placements
      .where((placement) =>
          placement.attributes['roleRef'] == roleRef &&
          placement.attributes['active'] != false)
      .toList(growable: false);

  String _placementRouteId(
    String base,
    String? sourcePlacementRef,
    String? targetPlacementRef,
  ) {
    if (sourcePlacementRef == null && targetPlacementRef == null) return base;
    final suffix = '${sourcePlacementRef?.replaceAll('.', '-') ?? 'external'}'
        '-to-${targetPlacementRef?.replaceAll('.', '-') ?? 'external'}';
    return '$base-$suffix';
  }

  /// 单区域单部署仍使用旧链路 ID 和属性，避免无意义的蓝图抖动。
  String? _routePlacementRef(String roleRef, String? placementRef) {
    if (placementRef == null) return null;
    if (_capacity.regionCount == 1 &&
        (_rolePlacementRefs[roleRef]?.length ?? 1) == 1) {
      return null;
    }
    return placementRef;
  }

  /// 路由链路的传输位置：同部署为本地执行域调用，否则用目标角色的部署。
  ServerSlot _routeSlot(
    String sourceRef,
    String targetRef, {
    String? sourcePlacementRef,
    String? targetPlacementRef,
  }) {
    String? deploymentForPlacement(String? placementRef) => placementRef == null
        ? null
        : _placements
            .where((item) => item.id == placementRef)
            .firstOrNull
            ?.attributes['deploymentRef']
            ?.toString();
    final sourceDeployment = deploymentForPlacement(sourcePlacementRef) ??
        _roleDeploymentRefs[sourceRef];
    final targetDeployment = deploymentForPlacement(targetPlacementRef) ??
        _roleDeploymentRefs[targetRef] ??
        _deploymentForRole(targetRef);
    String? scopeForPlacement(String? placementRef) => placementRef == null
        ? null
        : _placements
            .where((item) => item.id == placementRef)
            .firstOrNull
            ?.attributes['scopeRef']
            ?.toString();
    final sourceScope = scopeForPlacement(sourcePlacementRef);
    final targetScope = scopeForPlacement(targetPlacementRef);
    if (sourceDeployment != null &&
        sourceDeployment == targetDeployment &&
        (sourceScope == null ||
            targetScope == null ||
            sourceScope == targetScope)) {
      return const ServerSlot(
        key: 'local-route',
        name: '同进程',
        position: ServerPosition.business,
        transport: '同进程调用',
        security: '进程内',
      );
    }
    return _slotForDeployment(targetDeployment) ??
        const ServerSlot(
          key: 'local-route',
          name: '同进程',
          position: ServerPosition.business,
          transport: '同进程调用',
          security: '进程内',
        );
  }

  /// 该链路是否是“入口接入边界”。
  ///
  /// 入口角色（`role.gateway`/`role.api`）没有能力契约端口：客户端接入是外部
  /// 边界，不是内部能力之间的契约。链路本身真实存在、消息也真实绑定，但它
  /// 不构成装配边。这里把这一事实写成对象属性，避免下游把“缺端口”误读成
  /// 生成器漏了对象，也避免为了凑一条边去伪造入口契约。
  /// 入口接入边界的端点引用；不是入口链路时返回空。
  String? _ingressBoundaryRef(String? sourceRef, String? targetRef) {
    if (sourceRef == null || targetRef == null) return null;
    if (sourceRef == targetRef) return null;
    final entry = _spec.entryRoleRef;
    if (sourceRef == entry) return entry;
    if (targetRef == entry) return entry;
    return null;
  }

  /// 记录链路的契约端口。
  ///
  /// 只有两侧都有契约端口时才写入：装配边要求成对端口，半条边不是边。
  /// 同一链路被多个消息复用时只补空缺，不互相覆盖。
  void _recordLinkPorts(String linkId, String? sourcePort, String? targetPort) {
    final current = _linkPorts[linkId];
    final source = current?.$1 ?? sourcePort;
    final target = current?.$2 ?? targetPort;
    if (source == null || target == null) return;
    _linkPorts[linkId] = (source, target);
  }

  /// 把端口与承载消息写回链路对象。
  ///
  /// 链路创建时还不知道自己承载哪些消息，这里统一收口：`messageRefs` 来自
  /// 消息的 `linkRefs` 反向索引，端口来自端点契约。两者都只写一次，避免
  /// 两侧各自维护一份事实。
  void _decorateLinks() {
    for (var index = 0; index < _links.length; index++) {
      final link = _links[index];
      final messageRefs = _messageIdsForLink(link.id);
      final ports = _linkPorts[link.id];
      // 只有缺端口时才可能是“入口接入边界”：入口角色有契约端口时它就是普通内部边。
      final ingressRef = ports == null
          ? _ingressBoundaryRef(
              link.attributes['sourceRef']?.toString(),
              link.attributes['targetRef']?.toString(),
            )
          : null;
      if (messageRefs.isEmpty && ports == null && ingressRef == null) continue;
      final sourcePort = ports?.$1;
      final targetPort = ports?.$2;
      _links[index] = link.copyWith(
        attributes: Map<String, dynamic>.unmodifiable({
          ...link.attributes,
          if (messageRefs.isNotEmpty) 'messageRefs': messageRefs,
          if (sourcePort != null) 'sourcePortRef': sourcePort,
          if (targetPort != null) 'targetPortRef': targetPort,
          if (ingressRef != null) 'externalIngress': true,
          if (ingressRef != null) 'externalIngressRef': ingressRef,
        }),
      );
    }
  }

  /// 角色 ID 的短名：`role.globalActor` → `globalActor`。
  String _shortRef(String ref) {
    final index = ref.lastIndexOf('.');
    return index < 0 ? ref : ref.substring(index + 1);
  }
}
