part of 'architecture_starter.dart';

/// 一台服务器的完整配置视图：暴露方式、监听、访问限制、职能和热更参与。
///
/// 配置视图只由快速开局输入和形态常量派生，不读取已生成对象；生成器在
/// 写部署、端点、链路和任务时共用同一份视图，避免四处各算一遍默认值。
class _ServerProfile {
  final ServerSlot slot;
  final String exposure;
  final String protocol;
  final int port;
  final String restriction;
  final String logicRole;
  final List<String> logicRoles;
  final List<ServerListener> listeners;
  final List<String> endpointRefs;

  const _ServerProfile({
    required this.slot,
    required this.exposure,
    required this.protocol,
    required this.port,
    required this.restriction,
    required this.logicRole,
    required this.logicRoles,
    required this.listeners,
    required this.endpointRefs,
  });

  String get deploymentRef => 'deployment.${slot.key}';

  bool get exposesExternal => exposure == ServerExposure.external;

  /// 该协议对应的内部监听端口；没有匹配协议时为空。
  ///
  /// 这里不做“回落到第一条内部监听”的处理：协议对不上就是没有可用端口，
  /// 宁可由 `SERVER-08` 报缺口，也不能把另一条监听的端口当成它的入站端口。
  int? portFor(String protocol) {
    for (final listener in listeners) {
      if (listener.kind == 'internal' &&
          listener.protocol == protocol &&
          listener.port > 0) {
        return listener.port;
      }
    }
    return null;
  }

  /// 管理监听端口；与管理面同进程时它与业务入口不同。
  int? get adminPort =>
      listeners.where((item) => item.kind == 'admin').firstOrNull?.port;

  Map<String, dynamic> toJson() => {
        'key': slot.key,
        'name': slot.name,
        'position': slot.position.name,
        'exposure': exposure,
        'protocol': protocol,
        'port': port,
        'restriction': restriction,
        'logicRole': logicRole,
        'logicRoles': logicRoles,
        'hotUpdate': slot.hotUpdate,
        'listeners': [for (final listener in listeners) listener.toJson()],
        'endpointRefs': endpointRefs,
      };
}

extension _ServerTopology on _StarterBuilder {
  Map<String, _ServerProfile> get _serverProfiles {
    final cached = _serverProfileCache;
    if (cached != null) return cached;
    final profiles = <String, _ServerProfile>{};
    for (var index = 0; index < _activeSlots.length; index++) {
      final slot = _activeSlots[index];
      profiles['deployment.${slot.key}'] = _profileFor(slot, index);
    }
    _serverProfileCache = profiles;
    return profiles;
  }

  _ServerProfile? _profileForDeployment(String? deploymentRef) =>
      deploymentRef == null ? null : _serverProfiles[deploymentRef];

  /// 生成部署时使用的配置视图。
  _ServerProfile _profileFor(ServerSlot slot, int index) {
    final deploymentRef = 'deployment.${slot.key}';
    final entry = _deploymentForRole(_spec.entryRoleRef) == deploymentRef;
    final admin = _adminDeploymentRef == deploymentRef;
    final exposure = slot.exposure.isNotEmpty
        ? slot.exposure
        : defaultServerExposure(
            position: slot.position.name,
            entryProcess: entry,
            commercial: _commercial,
          );
    final protocol = slot.externalProtocol.isNotEmpty
        ? slot.externalProtocol
        : defaultServerProtocol(
            position: slot.position.name,
            transport: _spec.transport,
          );
    final port = slot.externalPort > 0
        ? slot.externalPort
        : defaultServerPort(
            position: slot.position.name,
            entryProcess: entry,
            clientPort: _spec.clientPort,
            index: index,
          );
    final restriction = slot.restriction.isNotEmpty
        ? slot.restriction
        : defaultServerRestriction(
            exposure: exposure,
            security: slot.security,
          );
    final logicRole = slot.logicRole.isNotEmpty
        ? slot.logicRole
        : ServerLogicRole.defaultForPosition(slot.position.name);
    final listeners = <ServerListener>[];
    if (exposure != ServerExposure.internal) {
      listeners.add(
        ServerListener(
          kind: admin && !entry ? 'admin' : (entry ? 'client' : 'external'),
          protocol: protocol,
          port: port,
          exposure: exposure,
          restriction: restriction,
        ),
      );
    }
    // 管理端点与业务入口同进程时占用独立端口；仅内部的服务器也必须
    // 声明管理监听，端点不能借用内部 RPC 的监听或默认成公网可达。
    if (admin && (entry || exposure == ServerExposure.internal)) {
      final internalAdmin = exposure == ServerExposure.internal;
      listeners.add(
        ServerListener(
          kind: 'admin',
          protocol: 'HTTP/1.1',
          port: entry ? _spec.clientPort + 1 : port,
          exposure:
              internalAdmin ? ServerExposure.internal : ServerExposure.loopback,
          restriction:
              internalAdmin ? restriction : ServerRestriction.localOnly,
        ),
      );
    }
    // 用户声明的额外内部监听：同一服务器可以同时用 HTTP 和自定义 RPC
    // 接受调用。显式声明已覆盖默认传输协议时不再追加派生监听：派生监听
    // 只是“没有声明时的默认入口”，重复追加会让同一协议出现两条监听，
    // 并让端口解析取到派生值而不是用户声明值。协议自身重复仍由校验器报告。
    final declaredProtocols = {
      for (final listener in slot.internalListeners)
        if (listener.protocol.trim().isNotEmpty) listener.protocol.trim(),
    };
    if (!_monolith &&
        slot.transport != '同进程调用' &&
        !declaredProtocols.contains(slot.transport)) {
      listeners.add(
        ServerListener(
          kind: 'internal',
          protocol: slot.transport,
          port: 10000 + index * 10,
          exposure: ServerExposure.internal,
          restriction: slot.security,
        ),
      );
    }
    for (final listener in slot.internalListeners) {
      final protocol = listener.protocol.trim();
      if (protocol.isEmpty) continue;
      final restriction = listener.restriction.trim();
      listeners.add(
        ServerListener(
          kind: 'internal',
          protocol: protocol,
          port: listener.port,
          exposure: ServerExposure.internal,
          restriction: restriction.isEmpty
              ? (slot.security.isEmpty
                  ? ServerRestriction.networkIsolation
                  : slot.security)
              : restriction,
        ),
      );
    }
    final endpointRefs = <String>[
      if (entry) 'endpoint.client',
      if (admin) 'endpoint.admin',
      if (!entry && !admin && exposure != ServerExposure.internal)
        'endpoint.external.${slot.key}',
    ];
    return _ServerProfile(
      slot: slot,
      exposure: exposure,
      protocol: protocol,
      port: port,
      restriction: restriction,
      logicRole: logicRole,
      logicRoles: _logicRolesFor(slot, logicRole),
      listeners: listeners,
      endpointRefs: endpointRefs,
    );
  }

  /// 服务器职能：用户选择的职能 + 落在该部署上的能力带来的补充职能。
  List<String> _logicRolesFor(ServerSlot slot, String logicRole) {
    final roles = <String>{logicRole};
    final deploymentRef = 'deployment.${slot.key}';
    for (final role in _roleTemplates) {
      if (!(_rolePlacementRefs[role.id]?.contains(deploymentRef) ?? false)) {
        continue;
      }
      for (final capability in role.capabilities) {
        final label = ServerLogicRole.forCapability(capability);
        if (label != null) roles.add(label);
      }
    }
    final ordered = roles.toList();
    ordered.sort();
    return List.unmodifiable(ordered);
  }

  /// 管理端点所在的部署；没有管理端点时为空。
  String? get _adminDeploymentRef {
    if (!request.includeOperations && !_hasRoleTemplate('role.admin')) {
      return null;
    }
    return _deploymentForRole('role.admin');
  }

  List<String> get _hotUpdateTargets => [
        for (final profile in _serverProfiles.values)
          if (profile.slot.hotUpdate) profile.deploymentRef,
      ];

  /// 把服务器配置写回链路：两端部署、传输、验证、暴露与目标端口。
  ///
  /// 链路创建时只知道端点和 owner；这一步统一解析“这条边从哪台服务器到
  /// 哪台服务器、用什么协议、监听哪个端口、加了什么限制”，并区分外部
  /// 客户端接入、服务器间调用、数据访问和外部集成四类边。
  void _applyServerTopology() {
    for (var index = 0; index < _links.length; index++) {
      final link = _links[index];
      final sourceRef = link.attributes['sourceRef']?.toString() ?? '';
      final targetRef = link.attributes['targetRef']?.toString() ?? '';
      final kind = _linkKindFor(sourceRef, targetRef);
      final sourceDeployment = _linkDeploymentRef(
        sourceRef,
        kind: kind,
        placementRef: link.attributes['sourcePlacementRef']?.toString(),
      );
      final targetDeployment = _linkDeploymentRef(
        targetRef,
        kind: kind,
        placementRef: link.attributes['targetPlacementRef']?.toString(),
      );
      final topology = _linkTransportFor(
        kind: kind,
        sourceRef: sourceRef,
        targetRef: targetRef,
        sourceDeployment: sourceDeployment,
        targetDeployment: targetDeployment,
      );
      if (topology == null) continue;
      _links[index] = link.copyWith(
        attributes: Map<String, dynamic>.unmodifiable({
          ...link.attributes,
          'kind': kind,
          if (topology.sourceDeploymentRef != null)
            'sourceDeploymentRef': topology.sourceDeploymentRef,
          if (topology.targetDeploymentRef != null)
            'targetDeploymentRef': topology.targetDeploymentRef,
          'transport': topology.transport,
          if (topology.security != null && topology.security!.isNotEmpty)
            'security': topology.security,
          'exposure': topology.exposure,
          if (topology.targetPort != null && topology.targetPort! > 0)
            'targetPort': topology.targetPort,
          if (kind == 'client') 'externalClient': true,
          if (kind == 'integration') 'externalSystem': true,
        }),
      );
    }
  }

  String _linkKindFor(String sourceRef, String targetRef) {
    if (sourceRef.startsWith('data.') || targetRef.startsWith('data.')) {
      return 'data';
    }
    if (sourceRef.startsWith('integration.') ||
        targetRef.startsWith('integration.')) {
      return 'integration';
    }
    if (sourceRef.startsWith('endpoint.') ||
        targetRef.startsWith('endpoint.')) {
      return 'client';
    }
    return 'server';
  }

  /// 链路端点所属的部署；外部客户端和外部系统没有部署。
  String? _linkDeploymentRef(
    String ref, {
    required String kind,
    String? placementRef,
  }) {
    if (kind == 'integration') return null;
    if (placementRef != null) {
      return _placements
          .where((item) => item.id == placementRef)
          .firstOrNull
          ?.attributes['deploymentRef']
          ?.toString();
    }
    if (ref.startsWith('role.')) {
      return _roleDeploymentRefs[ref];
    }
    if (ref.startsWith('data.')) {
      final data = [..._spec.data, ..._capability.dataDomains]
          .where((item) => item.id == ref)
          .firstOrNull;
      final owner = data?.ownerRef ??
          _dataDomains
              .where((item) => item.id == ref)
              .firstOrNull
              ?.attributes['ownerRef']
              ?.toString();
      return owner == null ? null : _roleDeploymentRefs[owner];
    }
    if (ref.startsWith('endpoint.')) {
      if (ref == 'endpoint.client') {
        return _deploymentForRole(_spec.entryRoleRef);
      }
      if (ref == 'endpoint.admin') return _adminDeploymentRef;
      final key = ref.replaceFirst('endpoint.external.', '');
      return 'deployment.$key';
    }
    return null;
  }

  _LinkTopology? _linkTransportFor({
    required String kind,
    required String sourceRef,
    required String targetRef,
    required String? sourceDeployment,
    required String? targetDeployment,
  }) {
    switch (kind) {
      case 'data':
        final sameProcess =
            sourceDeployment != null && sourceDeployment == targetDeployment;
        return _LinkTopology(
          sourceDeploymentRef: sourceDeployment,
          targetDeploymentRef: targetDeployment,
          transport: sameProcess ? '同进程数据访问' : '远程数据访问',
          exposure: 'internal',
        );
      case 'integration':
        return const _LinkTopology(
          transport: '外部集成',
          exposure: 'outbound',
        );
      case 'client':
        final endpointRef =
            sourceRef.startsWith('endpoint.') ? sourceRef : targetRef;
        final endpoint =
            _endpoints.where((item) => item.id == endpointRef).firstOrNull;
        final profile = _profileForDeployment(
          endpoint?.attributes['deploymentRef']?.toString(),
        );
        final protocol = endpoint?.attributes['transport']?.toString() ??
            profile?.protocol ??
            '';
        final port = (endpoint?.attributes['bind'] is Map
                ? ((endpoint!.attributes['bind'] as Map)['port'] as num?)
                : null)
            ?.toInt();
        final exposure =
            endpoint?.attributes['exposure']?.toString() ?? 'public';
        return _LinkTopology(
          // 外部客户端没有部署：sourceDeploymentRef 留空，由 externalClient
          // 标记；loopback 管理入口才把端点所在部署写成来源。
          sourceDeploymentRef: sourceRef.startsWith('endpoint.')
              ? (exposure == 'public'
                  ? null
                  : endpoint?.attributes['deploymentRef']?.toString())
              : sourceDeployment,
          targetDeploymentRef: targetRef.startsWith('endpoint.')
              ? endpoint?.attributes['deploymentRef']?.toString()
              : targetDeployment,
          transport: protocol,
          security: exposure == 'loopback'
              ? ServerRestriction.localOnly
              : profile?.restriction,
          exposure: exposure,
          targetPort: port,
        );
      default:
        if (sourceDeployment != null && sourceDeployment == targetDeployment) {
          return _LinkTopology(
            sourceDeploymentRef: sourceDeployment,
            targetDeploymentRef: targetDeployment,
            transport: '同进程调用',
            security: '进程内调用',
            exposure: 'process',
          );
        }
        final profile = _profileForDeployment(targetDeployment);
        final transport = profile?.slot.transport ?? '未声明';
        return _LinkTopology(
          sourceDeploymentRef: sourceDeployment,
          targetDeploymentRef: targetDeployment,
          transport: transport,
          security: profile?.slot.security,
          exposure: 'internal',
          targetPort: profile?.portFor(transport),
        );
    }
  }
}

class _LinkTopology {
  final String? sourceDeploymentRef;
  final String? targetDeploymentRef;
  final String transport;
  final String? security;
  final String exposure;
  final int? targetPort;

  const _LinkTopology({
    this.sourceDeploymentRef,
    this.targetDeploymentRef,
    required this.transport,
    this.security,
    required this.exposure,
    this.targetPort,
  });
}
