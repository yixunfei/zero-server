part of 'architecture_starter.dart';

/// 由业务能力派生出的消息契约计划。
///
/// 消息契约拥有语义、交付、顺序、幂等、deadline、重试 owner、死信和
/// schema；链路只负责传输。计划阶段就固定这些值，生成阶段不再猜。
class _CapabilityMessagePlan {
  final ServiceCapability capability;
  final ServiceCapabilityMessage message;
  final String id;
  final String ownerRef;
  final List<String> producers;
  final List<String> consumers;
  final String linkRef;
  final String retryOwnerRef;
  final String retryOwnerMode;

  const _CapabilityMessagePlan({
    required this.capability,
    required this.message,
    required this.id,
    required this.ownerRef,
    required this.producers,
    required this.consumers,
    required this.linkRef,
    required this.retryOwnerRef,
    required this.retryOwnerMode,
  });
}

/// 一次快速开局的能力派生结果。
///
/// 派生只产出设计对象，不产出运行时；未实现部分记录为 `runtimeGaps`。
class _CapabilityPlan {
  final List<ServiceCapability> capabilities;
  final List<_RoleTemplate> roles;
  final List<_DataTemplate> dataDomains;
  final List<_ExecDomainTemplate> executionDomains;
  final List<_CapabilityMessagePlan> messages;
  final Map<String, String> linkIds;
  final List<RequirementNode> requirements;
  final List<AcceptanceCase> acceptances;
  final List<String> runtimeGaps;

  const _CapabilityPlan({
    required this.capabilities,
    required this.roles,
    required this.dataDomains,
    required this.executionDomains,
    required this.messages,
    required this.linkIds,
    required this.requirements,
    required this.acceptances,
    required this.runtimeGaps,
  });

  bool get isEmpty => capabilities.isEmpty;

  /// 能力角色 ID 集合；用于判断消息生产者/消费者是否存在。
  Set<String> get roleIds => {for (final role in roles) role.id};
}

extension _CapabilityComposition on _StarterBuilder {
  /// 解析用户选择的能力，或从旧开关派生默认能力。
  ///
  /// 旧字段（身份、管理面）只派生与自身直接相关的能力；不会因为拓扑里有
  /// 中心节点就默认加入匹配、排行或全局 Actor。
  List<String> _requestedCapabilityIds() {
    if (request.capabilities.isNotEmpty) {
      return [for (final id in request.capabilities) id.trim()]
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList(growable: false);
    }
    return [
      if (request.includeIdentity) 'session.issue',
      if (request.includeOperations) ...['admin.accountOps', 'audit.write'],
    ];
  }

  _CapabilityPlan _resolveCapabilityPlan() {
    final requested = _requestedCapabilityIds();
    final selected = <ServiceCapability>[];
    final runtimeGaps = <String>[];
    for (final id in requested) {
      final capability = serviceCapabilityById(id);
      if (capability == null) {
        // 未知能力保留为 gap，不删除也不替换成相近角色。
        runtimeGaps.add(id);
        _diagnostics.add(
          Diagnostic(
            code: 'CAPABILITY-00',
            severity: DiagnosticSeverity.gap,
            path: 'quickStart.capabilities.$id',
            relatedIds: [id],
            explanation: '业务目录尚未收录 $id，无法确定对应角色；该需求已保留在待实现清单中。',
            suggestions: const ['在业务目录中补充该功能定义，或移除这项选择。'],
            blocking: false,
          ),
        );
        continue;
      }
      selected.add(capability);
    }
    final rolesById = <String, _RoleTemplate>{};
    final dataById = <String, _DataTemplate>{};
    final execById = <String, _ExecDomainTemplate>{};
    final linkIds = <String, String>{};
    for (final capability in selected) {
      final deploymentKey = _capabilityDeploymentKey(capability);
      final role = _RoleTemplate(
        capability.roleId,
        capability.roleName,
        deploymentKey,
        capability.executionModel,
        capability.executionDomainLabel,
        responsibilities: capability.responsibilities,
        capabilities: [capability.id],
        archetype: capability.archetype,
        stateOwnerFor: [if (capability.dataId != null) capability.dataId!],
        stateOwnerMode: _capabilityOwnerMode(capability),
      );
      final existing = rolesById[role.id];
      rolesById[role.id] = existing == null
          ? role
          : existing.merge(
              capabilities: role.capabilities,
              stateOwnerFor: role.stateOwnerFor,
              responsibilities: role.responsibilities,
            );
      if (capability.dataId != null) {
        dataById.putIfAbsent(
          capability.dataId!,
          () => _DataTemplate(
            capability.dataId!,
            capability.dataName,
            capability.roleId,
            capability.store,
            capability.cache,
            capability.write,
            capability.recovery,
            regionScope: capability.regionScope,
          ),
        );
      }
      final execId = 'execution.${capability.roleId.split('.').last}';
      execById.putIfAbsent(
        execId,
        () => _ExecDomainTemplate(
          execId,
          '${capability.roleName}执行域',
          capability.roleId,
          model: capability.executionModelKey,
          shardKey: capability.shardKey.isEmpty ? null : capability.shardKey,
          mailbox: capability.mailbox,
          stateBacking: capability.stateBacking,
          backpressure: capability.backpressure,
          fencing: capability.fencing,
        ),
      );
      linkIds.putIfAbsent(
          capability.roleId, () => _capabilityLinkId(capability));
      runtimeGaps.add(capability.runtimeGap);
    }

    if (selected.any((capability) => capability.id == 'global.userActor') &&
        _actorShardCount == 1) {
      // shardCount=1 不是错误，但容量和可用性都受限，必须显式提示。
      _diagnostics.add(
        const Diagnostic(
          code: 'CAPABILITY-02',
          severity: DiagnosticSeverity.warning,
          path: 'quickStart.capabilities.global.userActor',
          relatedIds: ['role.globalActor', 'execution.globalActor'],
          explanation: '全局 Actor 只有一个分片：同一用户顺序成立，但所有用户共享'
              '一条执行通道，容量和可用性都受单实例限制。',
          suggestions: ['提高分片数，或确认单分片容量可以覆盖设计峰值。'],
          blocking: false,
        ),
      );
    }
    final knownRoles = <String>{
      for (final role in _spec.roles)
        if (request.includeIdentity || role.id != 'role.auth') role.id,
      if (selected.any((capability) => capability.id == 'commerce.checkout'))
        'integration.payment',
      ...rolesById.keys,
      'role.audit',
      if (request.includeOperations) 'role.admin',
      for (final slot in _activeSlots) 'role.${slot.key}',
    };
    // 一个消息族只保留一个契约。多个能力声明同一族时（例如 admin.accountOps 与
    // audit.write 都声明 AuditEvent），归属状态 owner 的声明胜出，无数据域的
    // 能力只贡献生产者/消费者；否则同一族会出现两个 owner 和两条互相矛盾的链路。
    final declarations = <String,
        List<
            ({
              ServiceCapability capability,
              ServiceCapabilityMessage message
            })>>{};
    for (final capability in selected) {
      for (final message in capability.messages) {
        declarations
            .putIfAbsent('message.${message.id}', () => [])
            .add((capability: capability, message: message));
      }
    }
    final messages = <_CapabilityMessagePlan>[];
    for (final entry in declarations.entries) {
      final declaring = entry.value;
      final owner = declaring.firstWhere(
        (item) => item.capability.dataId != null,
        orElse: () => declaring.first,
      );
      final producers = <String>{};
      final consumers = <String>{};
      var resolved = true;
      for (final item in declaring) {
        final endpoints = _capabilityMessageEndpoints(
          item.message,
          item.capability,
          item.capability.roleId,
          knownRoles,
        );
        if (endpoints == null) {
          resolved = false;
          break;
        }
        producers.addAll(endpoints.$1);
        consumers.addAll(endpoints.$2);
      }
      // 任一端口无法解析时，整条消息都保留为缺口：只生成半条契约会把
      // “匹配成功但无人分配房间”伪装成已闭合的消息链。
      if (!resolved) continue;
      final ownerEndpoints = _capabilityMessageEndpoints(
        owner.message,
        owner.capability,
        owner.capability.roleId,
        knownRoles,
      );
      if (ownerEndpoints == null) continue;
      final retryOwnerRef = switch (owner.message.retryOwner) {
        'consumer' => ownerEndpoints.$2.first,
        // none 是显式“无人重试”，不能写一个角色冒充唯一重试 owner。
        'none' => 'none',
        _ => ownerEndpoints.$1.first,
      };
      messages.add(
        _CapabilityMessagePlan(
          capability: owner.capability,
          message: owner.message,
          id: entry.key,
          ownerRef: owner.capability.roleId,
          producers: producers.toList(growable: false),
          consumers: consumers.toList(growable: false),
          linkRef: linkIds[owner.capability.roleId]!,
          retryOwnerRef: retryOwnerRef,
          retryOwnerMode: owner.message.retryOwner,
        ),
      );
    }
    messages.sort((a, b) => a.id.compareTo(b.id));

    final requirements = <RequirementNode>[];
    final acceptances = <AcceptanceCase>[];
    for (final capability in selected) {
      final requirementId = 'capability.${capability.id}';
      final cases = _capabilityAcceptance(capability, requirementId);
      acceptances.addAll(cases);
      requirements.add(
        RequirementNode(
          id: requirementId,
          description: capability.summary,
          decision: DecisionState.pending,
          ownerRef: capability.roleId,
          stateRefs: ['state.${capability.id}'],
          constraintRefs: [
            'constraint.${capability.id}.owner=unique',
            'constraint.${capability.id}.failure=declared',
          ],
          acceptanceRefs: [for (final item in cases) item.id],
          attributes: {
            'capabilityRef': capability.id,
            'archetype': capability.archetype,
            'runtimeGap': capability.runtimeGap,
            'quickStartArchetype': request.archetype.name,
            'reviewStatus': 'draft',
          },
        ),
      );
    }

    return _CapabilityPlan(
      capabilities: List.unmodifiable(selected),
      roles: List.unmodifiable(rolesById.values),
      dataDomains: List.unmodifiable(dataById.values),
      executionDomains: List.unmodifiable(execById.values),
      messages: List.unmodifiable(messages),
      linkIds: Map.unmodifiable(linkIds),
      requirements: List.unmodifiable(requirements),
      acceptances: List.unmodifiable(acceptances),
      runtimeGaps: List.unmodifiable(runtimeGaps.toSet()),
    );
  }

  /// 能力放置：部署位置由用户拓扑决定；缺少中心/管理节点时按共同部署处理，
  /// 并记录可见 gap，而不是静默把职责挂到业务进程。
  String _capabilityDeploymentKey(ServiceCapability capability) {
    final slots = {for (final slot in _activeSlots) slot.key};
    String coLocated(String preferred, String reason) {
      if (slots.contains(preferred)) return preferred;
      _diagnostics.add(
        Diagnostic(
          code: 'CAPABILITY-01',
          severity: DiagnosticSeverity.gap,
          path: 'quickStart.capabilities.${capability.id}',
          relatedIds: [capability.id, capability.roleId],
          explanation: '“${capability.label}”需要 $reason 部署位置，但当前拓扑没有'
              '该节点；已按共同部署放在主业务进程，容量与故障域需要重新评估。',
          suggestions: [
            if (preferred == 'center') '选择“控制面+数据面”拓扑，或加入中心节点。',
            if (preferred == 'admin') '开启 GM 管理面，或加入管理节点。',
            '或接受与业务进程共同部署，并复核容量与故障语义。',
          ],
          blocking: false,
        ),
      );
      return 'game';
    }

    return switch (capability.placement) {
      'center' => coLocated('center', '中心'),
      'admin' => coLocated('admin', '管理'),
      'login' => slots.contains('login') ? 'login' : 'game',
      'gateway' => slots.contains('gateway') ? 'gateway' : 'game',
      'roomOwner' => request.roomStateOwner == RoomStateOwner.center
          ? coLocated('center', '中心（房间状态由用户显式放到中心）')
          : 'game',
      _ => 'game',
    };
  }

  String _capabilityOwnerMode(ServiceCapability capability) =>
      capability.dataId == null
          ? 'stateless'
          : switch (capability.stateOwnerMode) {
              '租约 owner' => 'lease',
              '分片 owner' => 'shard',
              '房间 owner' => 'active',
              '共享不可变快照' => 'readModel',
              _ => 'active',
            };

  /// 能力链路：入口到角色；认证沿用既有登录链路，避免重复链路。
  String _capabilityLinkId(ServiceCapability capability) =>
      capability.roleId == 'role.auth'
          ? 'link.login'
          : 'link.${capability.roleId.split('.').last}';

  /// 消息端点由消息语义决定，不由链路方向推断。
  ///
  /// 端点角色必须来自本次选择实际派生的角色；缺失时返回 null 并记录
  /// `CAPABILITY-03`，绝不回落到入口/主业务角色。回退会把“能力未选”伪装成
  /// 一条已闭合的消息链，正是本方法要消除的静默替换。
  (List<String>, List<String>)? _capabilityMessageEndpoints(
    ServiceCapabilityMessage message,
    ServiceCapability capability,
    String ownerRef,
    Set<String> knownRoles,
  ) {
    final entry = _spec.entryRoleRef;
    final primary = _spec.primaryRoleRef;
    final owner = ownerRef;
    String? role(String id) {
      if (knownRoles.contains(id)) return id;
      _addCapabilityEndpointGap(capability, message, id);
      return null;
    }

    (List<String>, List<String>)? pair(String producer, String consumer) {
      final resolvedProducer = role(producer);
      final resolvedConsumer = role(consumer);
      if (resolvedProducer == null || resolvedConsumer == null) return null;
      // 生产者与消费者可以是同一角色（例如 Actor 读写自己的快照），
      // 这是合法的进程内消息，不是缺失端点。
      return (<String>[resolvedProducer], <String>[resolvedConsumer]);
    }

    return switch (message.id) {
      'UserCommand' => pair(entry, owner),
      'UserEvent' => pair(owner, primary),
      // 快照只由 owner 自己产生并读取，用于重启恢复；不再转给业务主角色。
      'ActorSnapshot' => (<String>[owner], <String>[owner]),
      'MatchRequest' || 'MatchCancel' => pair(entry, owner),
      'MatchFound' => pair(owner, 'role.roomAllocator'),
      'RoomCreate' ||
      'RoomLease' ||
      'RoomClose' =>
        pair(owner, 'role.roomState'),
      'RoomCommand' => pair(entry, owner),
      'RoomSnapshot' => pair(owner, entry),
      'Register' || 'Heartbeat' => pair(primary, owner),
      'LeaseRenew' => pair(primary, owner),
      'LeaseGranted' || 'LeaseRevoked' => pair(owner, primary),
      'Allocate' || 'Release' => pair(primary, owner),
      'AllocationChanged' => pair(owner, primary),
      'RealmCatalogQuery' => pair(entry, owner),
      'RealmCatalogChanged' => pair(owner, entry),
      'RealmStatusReport' => pair(primary, owner),
      'ScoreChanged' => pair(primary, owner),
      'BossSpawn' || 'BossReset' => pair(owner, primary),
      'BossDamage' => pair(entry, owner),
      'SessionIssue' => pair(owner, entry),
      'SessionValidate' => pair(entry, owner),
      'AdminCommand' => pair(owner, 'role.auth'),
      // 审计事件由业务/管理产生，由独立审计写 owner 消费。
      'AuditEvent' => owner == 'role.audit'
          ? pair(primary, owner)
          : pair(owner, 'role.audit'),
      'ChannelLookup' => pair(entry, owner),
      'ChannelVisibilityChanged' => pair(owner, entry),
      'PlayerProfileLoad' || 'PlayerProfileSave' => pair(entry, owner),
      'InventoryQuery' ||
      'InventoryGrant' ||
      'WalletQuery' ||
      'WalletGrant' ||
      'MailSend' ||
      'MailQuery' ||
      'ChatSend' ||
      'ChatHistoryQuery' ||
      'FriendRequest' ||
      'FriendQuery' ||
      'QuestAccept' ||
      'QuestClaim' ||
      'CheckoutStart' ||
      'OrderQuery' =>
        pair(entry, owner),
      'InventoryChanged' || 'WalletChanged' => pair(owner, primary),
      'MailDelivered' || 'ChatMessage' || 'FriendChanged' => pair(owner, entry),
      'QuestProgress' => pair(primary, owner),
      'PaymentCallback' => pair('integration.payment', owner),
      _ => pair(entry, owner),
    };
  }

  /// 记录一次能力消息端点缺口；同一能力/消息/缺失角色只报一次。
  void _addCapabilityEndpointGap(
    ServiceCapability capability,
    ServiceCapabilityMessage message,
    String missingRole,
  ) {
    final key = '${capability.id}|${message.id}|$missingRole';
    if (!_capabilityEndpointGaps.add(key)) return;
    _diagnostics.add(
      Diagnostic(
        code: 'CAPABILITY-03',
        severity: DiagnosticSeverity.gap,
        path: 'quickStart.capabilities.${capability.id}',
        relatedIds: [capability.id, message.id, missingRole],
        explanation: '“${capability.label}”中的消息“${message.name}”需要端点 '
            '$missingRole，但当前选择没有派生该角色；消息契约保留为缺口，'
            '不投给相近角色。',
        suggestions: const [
          '选择提供该端点的业务功能，或调整消息的生产者和消费者。',
          '不要把缺失端点静默替换成入口或主业务角色。',
        ],
        blocking: false,
      ),
    );
  }

  /// 生成顶层角色放置。
  ///
  /// 一个角色可以有多个放置（按区域/分片）；每个放置声明部署、副本、状态
  /// 所有权模式、epoch 和是否活跃。角色上的 `placements` 只保存这些对象的
  /// ID，放置本身是权威表达。
  void _buildPlacements() {
    final ownedData = <String, _DataTemplate>{
      for (final data in _dataTemplates) data.id: data,
    };
    for (final role in _roleTemplates) {
      final deploymentRefs = _rolePlacementRefs[role.id] ?? const <String>[];
      final roleDomains = [
        for (final id in role.stateOwnerFor)
          if (ownedData[id] != null) ownedData[id]!,
      ];
      final writableDomains = [
        for (final data in roleDomains)
          if (!_isReadOnlyData(data)) data,
      ];
      // 纯全局状态的写 owner 只能在一个写区域激活；其他区域保留放置，
      // 但标记为 passive，避免“每个区域都有一个活跃写者”的假闭合。
      final allGlobal = writableDomains.isNotEmpty &&
          writableDomains.every((data) => data.regionScope == 'global');
      final writeRegion = _capacity.regionRefs.firstOrNull;
      final execution = _allExecutionDomains
          .where((domain) => domain.ownerRef == role.id)
          .firstOrNull;
      for (var deploymentIndex = 0;
          deploymentIndex < deploymentRefs.length;
          deploymentIndex++) {
        final deploymentRef = deploymentRefs[deploymentIndex];
        final slotKey = deploymentRef.replaceFirst('deployment.', '');
        final slot =
            _activeSlots.where((item) => item.key == slotKey).firstOrNull;
        final replicas = slot == null ? 1 : _capacity.replicasFor(slot);
        for (final realm in _capacity.regionRefs) {
          // 全局数据只有首个部署的主区域拥有写权；其它放置保留为只读/备份。
          final active =
              !allGlobal || (deploymentIndex == 0 && realm == writeRegion);
          // 放置级范围是混合全局/区域数据的权威边界：所有承载该角色
          // 状态的放置都可以读取；区域数据由各区域的活跃放置写入，
          // 全局数据只由声明写区域的活跃放置写入。
          final writeDataRefs = [
            for (final data in writableDomains)
              if (active &&
                  (data.regionScope == 'regional' ||
                      (deploymentIndex == 0 && realm == writeRegion)))
                data.id,
          ];
          _object(
            _placementId(role.id, deploymentRef, realm),
            'rolePlacement',
            '${role.name} · ${_deploymentName(slotKey)}',
            ScopeKind.placement,
            target: _placements,
            scopeRef: realm,
            refs: [role.id, deploymentRef, realm],
            attributes: {
              'roleRef': role.id,
              'deploymentRef': deploymentRef,
              'scopeRef': realm,
              'replicas': replicas,
              'stateOwnerMode': role.stateOwnerFor.isEmpty
                  ? 'stateless'
                  : role.stateOwnerMode,
              'epoch': 1,
              'active': active,
              if (role.stateOwnerMode == 'shard' && execution?.shardKey != null)
                'shardKey': execution!.shardKey!,
              if (role.stateOwnerMode == 'lease')
                'leaseKey': role.stateOwnerFor.firstOrNull ?? role.id,
              'failureSemantics': _placementFailureSemantics(
                role.stateOwnerFor.isEmpty ? 'stateless' : role.stateOwnerMode,
              ),
              if (role.archetype != 'adapter') 'archetype': role.archetype,
              if (role.stateOwnerFor.isNotEmpty)
                'stateOwnerFor': role.stateOwnerFor,
              if (roleDomains.isNotEmpty) ...{
                'writeDataRefs': writeDataRefs,
                'readDataRefs': [for (final data in roleDomains) data.id],
              },
              if (role.capabilities.contains('global.userActor')) ...{
                'shardCount': _actorShardCount,
                'mailbox':
                    request.persistentActorMailbox ? 'persistent' : 'memory',
              },
            },
          );
        }
      }
    }
  }

  /// 放置 ID：`placement.<role>.<deployment>.<scope>`；稳定且可读。
  String _placementId(String roleRef, String deploymentRef, String scopeRef) =>
      'placement.$roleRef.$deploymentRef.$scopeRef';

  /// 放置的失败语义：状态所有权模式决定“谁可以写、失联后发生什么”。
  String _placementFailureSemantics(String stateOwnerMode) =>
      switch (stateOwnerMode) {
        'lease' => '租约到期前旧 owner 继续写入；到期后新 owner 取得更高 epoch，旧写入被拦截。',
        'shard' => '分片 owner 失联时该分片拒绝新命令；恢复后按快照与日志回到检查点，旧 epoch 写入被拦截。',
        'readModel' => '读模型可重放重建；重建期间返回旧版本而不是空结果。',
        'stateless' => '无本地状态；实例失联由路由摘除并重试，不产生状态分歧。',
        _ => '写 owner 失联时该作用域拒绝新写入；恢复后按快照或日志恢复，旧 epoch 被拦截。',
      };

  /// 角色承载的放置 ID 列表；角色属性只引用，不复制放置字段。
  ///
  /// 区域列表来自容量模型（与部署 `regionRefs` 同一来源），不在这里再写一份，
  /// 否则区域数变化时放置与部署会静默分叉。
  List<String> _placementIdsFor(
    String roleRef,
    String deploymentRef, {
    List<String>? deploymentRefs,
  }) {
    final refs = deploymentRefs ?? <String>[deploymentRef];
    return [
      for (final ref in refs)
        for (final realm in _capacity.regionRefs)
          _placementId(roleRef, ref, realm),
    ];
  }

  /// 生成消息契约对象。
  ///
  /// 语义、交付、顺序、幂等、deadline、重试 owner、死信和 schema 写在消息上；
  /// 链路只承载传输，并通过 `messageRefs` 反向引用。
  void _buildMessageContracts() {
    List<String> deploymentsOf(Iterable<String> refs) {
      final result = <String>[];
      for (final ref in refs) {
        final deployment = _roleDeploymentRefs[ref];
        if (deployment != null && !result.contains(deployment)) {
          result.add(deployment);
        }
      }
      return result;
    }

    for (final plan in _capability.messages) {
      final message = plan.message;
      final linkRefs = _linkRefsFor(plan);
      // 一条消息可能有多个端点对，每个端点对由一条同向链路承载。
      // 只存 linkRefs 无法回答“哪条链路对应哪一对生产者/消费者”，
      // 因此把实际路由也写成显式对象，供校验和生成器共用。
      final linkRoutes = <Map<String, String>>[
        for (final linkRef in linkRefs)
          if (_linkEndpoints[linkRef] != null)
            {
              'from': _linkEndpoints[linkRef]!.$1,
              'to': _linkEndpoints[linkRef]!.$2,
              'linkRef': linkRef,
              if (_links
                      .where((item) => item.id == linkRef)
                      .firstOrNull
                      ?.attributes['sourcePlacementRef']
                  case final value?)
                'fromPlacementRef': value.toString(),
              if (_links
                      .where((item) => item.id == linkRef)
                      .firstOrNull
                      ?.attributes['targetPlacementRef']
                  case final value?)
                'toPlacementRef': value.toString(),
            },
      ];
      _object(
        plan.id,
        'messageContract',
        message.name,
        ScopeKind.message,
        target: _messageContracts,
        scopeRef: plan.ownerRef,
        refs: [
          plan.ownerRef,
          ...plan.producers,
          ...plan.consumers,
          ...linkRefs,
        ],
        attributes: {
          'ownerRef': plan.ownerRef,
          'capabilityRef': plan.capability.id,
          'producers': plan.producers,
          'consumers': plan.consumers,
          // 消息跨哪些服务器：生产者和消费者所在部署，按首次出现排序。
          // 这是展示与部署核对用的派生引用，不改变消息语义。
          'producerDeploymentRefs': deploymentsOf(plan.producers),
          'consumerDeploymentRefs': deploymentsOf(plan.consumers),
          'semantic': message.semantic,
          'delivery': message.delivery,
          if (message.orderingKey != null) 'orderingKey': message.orderingKey,
          if (message.idempotencyKey != null)
            'idempotencyKey': message.idempotencyKey,
          'deadlineMs': message.deadlineMs,
          'retryOwner': plan.retryOwnerRef,
          'retryOwnerMode': plan.retryOwnerMode,
          'dlq': message.dlq,
          // schema 仍指向内部协议；消息族由 fragment 区分，避免所有消息
          // 共用同一个“看起来已绑定”的引用。
          'schemaRef': 'protocol.internal#${plan.id}@1',
          if ((message.dlq || message.semantic == 'event') &&
              _componentIds.contains('component.kafka'))
            'brokerComponentRef': 'component.kafka',
          'linkRefs': linkRefs,
          if (linkRoutes.isNotEmpty) 'linkRoutes': linkRoutes,
          'unknownResult': message.semantic == 'command',
          'detail': message.detail,
        },
      );
    }
  }

  /// 某条链路承载的消息族 ID。
  ///
  /// 路由派生后以 `_messageLinkRefs` 为准（一条链路只有一个方向）；路由尚未
  /// 建立时回落到计划里的入口链路。
  List<String> _messageIdsForLink(String linkRef) {
    if (_messageLinkRefs.isEmpty) {
      return [
        for (final plan in _capability.messages)
          if (plan.linkRef == linkRef) plan.id,
      ];
    }
    final ids = <String>[
      for (final entry in _messageLinkRefs.entries)
        if (entry.value.contains(linkRef)) entry.key,
    ]..sort();
    return ids;
  }

  /// 能力验收：正向、重复、依赖失联、未知结果四类；断言来自能力不变量。
  List<AcceptanceCase> _capabilityAcceptance(
    ServiceCapability capability,
    String requirementId,
  ) {
    String id(String kind) => '$requirementId.acceptance.$kind';
    final hasIdempotency =
        capability.messages.any((message) => message.idempotencyKey != null);
    return [
      AcceptanceCase(
        id: id('positive'),
        requirementRef: requirementId,
        title: '${capability.label}主流程成功',
        kind: 'positive',
        steps: ['按流程发起${capability.label}请求', '确认状态与响应'],
        assertions: [capability.summary, ...capability.assertions],
      ),
      AcceptanceCase(
        id: id('duplicate'),
        requirementRef: requirementId,
        title: '${capability.label}重复请求不重复生效',
        kind: 'duplicate',
        steps: ['提交一次成功请求', '使用同一幂等键再次提交'],
        assertions: [
          if (hasIdempotency) '重复请求只产生一次业务副作用',
          '重复请求返回原结果或明确的幂等响应',
        ],
      ),
      AcceptanceCase(
        id: id('recovery'),
        requirementRef: requirementId,
        title: '${capability.label}依赖失联后安全降级',
        kind: 'recovery',
        steps: ['停止依赖并观察', '恢复后查询状态'],
        assertions: [capability.failure, '恢复后结果可查询或可重放'],
      ),
      AcceptanceCase(
        id: id('unknownResult'),
        requirementRef: requirementId,
        title: '${capability.label}结果未知可查询',
        kind: 'unknownResult',
        steps: ['提交请求但不等待响应', '按幂等键查询结果'],
        assertions: ['不自动重试产生二次副作用', '返回已记录结果或未知状态'],
      ),
    ];
  }
}
