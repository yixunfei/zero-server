import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

/// 能力 → 角色 → 放置 → 执行域 → 数据 → 消息 → 链路 → 验收的派生测试。
///
/// 测试只断言设计级契约；运行时（Actor、匹配、租约、排行）仍是 gap。
void main() {
  const starter = ArchitectureStarterUseCase();
  final catalog = builtInCatalog();

  BlueprintDocument apply(QuickStartRequest request) => starter.apply(
        blueprint: const BlueprintDocument(
          project: ProjectSpec(id: 'capability', name: 'Capability'),
        ),
        catalog: catalog,
        request: request,
      );

  List<Diagnostic> blocking(BlueprintDocument blueprint) =>
      const PrototypeComposer()
          .compose(CompositionInput(blueprint: blueprint, catalog: catalog))
          .diagnostics
          .where((item) => item.blocking)
          .toList();

  List<Diagnostic> diagnostics(BlueprintDocument blueprint) =>
      const PrototypeComposer()
          .compose(CompositionInput(blueprint: blueprint, catalog: catalog))
          .diagnostics;

  test('blank center stays a deployment without derived duties', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: false,
        includePersistence: true,
      ),
    );

    final center = blueprint.architecture.deployments.singleWhere(
      (deployment) => deployment.id == 'deployment.center',
    );
    expect(center.attributes['emptyDeployment'], isTrue);
    expect(
      blueprint.architecture.roles.any((role) => role.id == 'role.center'),
      isFalse,
    );
    expect(
      blueprint.architecture.links.any((link) => link.id == 'link.center'),
      isFalse,
    );
    expect(
      blueprint.selections.any(
        (selection) =>
            selection.optionId == 'ROLE.COORDINATION' ||
            selection.optionId == 'ROLE.CAPABILITY',
      ),
      isFalse,
    );
    expect(blocking(blueprint), isEmpty);
  });

  test('capability and archetype ownership merge into one declaration', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['session.issue'],
      ),
    );

    final auth = blueprint.architecture.roles.singleWhere(
      (role) => role.id == 'role.auth',
    );
    // 能力带来 data.session，形态模板还带来 data.account；两者都属于同一
    // 写 owner，必须一次声明完整。
    expect(
      (auth.attributes['stateOwnerFor'] as List).cast<String>(),
      containsAll(['data.session', 'data.account']),
    );
    expect(blocking(blueprint), isEmpty);
  });

  test('global actor derives execution, placement, data and messages', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['global.userActor'],
        actorShardCount: 4,
      ),
    );

    final actor = blueprint.architecture.roles.singleWhere(
      (role) => role.id == 'role.globalActor',
    );
    expect(actor.attributes['archetype'], 'statefulActor');
    expect(actor.attributes['stateOwnerFor'], ['data.actorState']);
    final placement = blueprint.architecture.placements.singleWhere(
      (object) =>
          object.kind == 'rolePlacement' &&
          object.attributes['roleRef'] == 'role.globalActor',
    );
    expect(placement.attributes['deploymentRef'], 'deployment.center');
    expect(placement.attributes['stateOwnerMode'], 'shard');
    expect(placement.attributes['shardCount'], 4);
    expect(placement.attributes['mailbox'], 'persistent');
    expect(
      placement.attributes['failureSemantics'],
      contains('拒绝新命令'),
    );

    final execution = blueprint.architecture.executionDomains.singleWhere(
      (domain) => domain.id == 'execution.globalActor',
    );
    expect(execution.attributes['model'], 'singleThreadMailbox');
    expect(execution.attributes['shardKey'], 'userId');
    expect(execution.attributes['mailbox'], 'persistent');
    expect(execution.attributes['stateBacking'], 'snapshotLog');
    expect(execution.attributes['fencing'], 'lease+epoch');

    final state = blueprint.architecture.dataDomains.singleWhere(
      (domain) => domain.id == 'data.actorState',
    );
    expect(state.attributes['ownerRef'], 'role.globalActor');

    final command = blueprint.architecture.messageContracts.singleWhere(
      (message) => message.id == 'message.UserCommand',
    );
    expect(command.scope, ScopeKind.message);
    expect(command.attributes['orderingKey'], 'userId');
    expect(command.attributes['idempotencyKey'], 'commandId');
    expect(command.attributes['semantic'], 'command');
    expect(command.attributes['retryOwner'], 'role.gateway');
    expect(command.attributes['linkRefs'], ['link.gateway-globalActor']);

    // 一条链路只承载一个方向：入口命令、Actor 事件和本地快照分别落到
    // 入口链路、Actor→业务链路和 Actor 本地执行域上。
    final link = blueprint.architecture.links.singleWhere(
      (item) => item.id == 'link.gateway-globalActor',
    );
    expect(link.attributes['messageRefs'], ['message.UserCommand']);
    final event = blueprint.architecture.messageContracts.singleWhere(
      (message) => message.id == 'message.UserEvent',
    );
    expect(event.attributes['linkRefs'], ['link.globalActor-world']);
    final snapshotLink = blueprint.architecture.links.singleWhere(
      (item) => item.id == 'link.globalActor-local',
    );
    expect(snapshotLink.attributes['sourceRef'], 'role.globalActor');
    expect(snapshotLink.attributes['targetRef'], 'role.globalActor');
    expect(snapshotLink.attributes['messageRefs'], ['message.ActorSnapshot']);
    // 契约在消息上，不在链路上：承载消息的链路不再固定 request-response。
    expect(
      blueprint.selections.any(
        (selection) =>
            selection.optionId == 'COMM.SEMANTIC' &&
            selection.scopeRef == 'link.gateway-globalActor',
      ),
      isFalse,
    );
    expect(
      blueprint.selections
          .where((selection) => selection.optionId == 'COMM.MESSAGE.SEMANTIC')
          .map((selection) => selection.scope),
      everyElement(ScopeKind.message),
    );
    expect(
      blueprint.selections
          .where((selection) => selection.optionId == 'COMM.MESSAGE.DELIVERY')
          .map((selection) => selection.scopeRef),
      contains('message.UserEvent'),
    );

    final requirement = blueprint.requirements.nodes.singleWhere(
      (node) => node.id == 'capability.global.userActor',
    );
    expect(requirement.ownerRef, 'role.globalActor');
    expect(requirement.acceptanceRefs, hasLength(4));
    expect(
      blueprint.selections.any(
        (selection) =>
            selection.optionId == 'ROLE.OWNER' &&
            selection.scopeRef == 'data.actorState' &&
            selection.values.contains('分片 owner'),
      ),
      isTrue,
    );
    expect(
      blueprint.requirements.acceptanceCases
          .where((item) => item.requirementRef == requirement.id)
          .expand((item) => item.assertions)
          .join(' '),
      contains('commandId'),
    );
    expect(blocking(blueprint), isEmpty);
  });

  test('the same capability keeps its contract when placed outside center', () {
    final centered = apply(
      const QuickStartRequest(
        archetype: GameArchetype.asyncService,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['global.userActor'],
      ),
    );
    final colocated = apply(
      const QuickStartRequest(
        archetype: GameArchetype.asyncService,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.gatewayLogic,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['global.userActor'],
      ),
    );

    String contract(BlueprintDocument blueprint) {
      final message = blueprint.architecture.messageContracts.singleWhere(
        (item) => item.id == 'message.UserCommand',
      );
      return [
        message.attributes['semantic'],
        message.attributes['delivery'],
        message.attributes['orderingKey'],
        message.attributes['idempotencyKey'],
        message.attributes['deadlineMs'],
      ].join('|');
    }

    expect(contract(colocated), contract(centered));
    final colocatedRole = colocated.architecture.roles.singleWhere(
      (role) => role.id == 'role.globalActor',
    );
    final colocatedPlacement = colocated.architecture.placements.singleWhere(
      (object) =>
          object.kind == 'rolePlacement' &&
          object.attributes['roleRef'] == 'role.globalActor',
    );
    expect(colocatedRole.attributes['deploymentRef'], 'deployment.game');
    expect(colocatedPlacement.attributes['deploymentRef'], 'deployment.game');
    // 没有中心节点时能力按共同部署处理，并留下可见 gap，而不是静默吞掉。
    expect(colocated.architecture.diagnostics.map((item) => item.code),
        contains('CAPABILITY-01'));
    expect(
      colocated.openQuestions.where((item) => item.startsWith('runtime-gap:')),
      isNotEmpty,
    );
    expect(blocking(colocated), isEmpty);
  });

  test('matchmaking bundle splits queue, allocation and room ownership', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.realtimeArena,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['match.queue', 'room.allocate'],
      ),
    );

    final roleIds = blueprint.architecture.roles.map((role) => role.id).toSet();
    expect(roleIds, containsAll(['role.matchmaker', 'role.roomAllocator']));
    // 房间状态默认归游戏服：没有 room.own 能力就不生成中心房间状态。
    expect(roleIds, isNot(contains('role.roomState')));
    expect(
      blueprint.architecture.dataDomains.any(
        (domain) => domain.id == 'data.roomState',
      ),
      isFalse,
    );
    expect(
      blueprint.architecture.dataDomains
          .singleWhere((domain) => domain.id == 'data.matchQueue')
          .attributes['ownerRef'],
      'role.matchmaker',
    );
    final allocation = blueprint.architecture.placements.singleWhere(
      (item) =>
          item.kind == 'rolePlacement' &&
          item.attributes['roleRef'] == 'role.roomAllocator',
    );
    expect(allocation.attributes['stateOwnerMode'], 'lease');
    final found = blueprint.architecture.messageContracts.singleWhere(
      (item) => item.id == 'message.MatchFound',
    );
    expect(found.attributes['producers'], ['role.matchmaker']);
    expect(found.attributes['consumers'], ['role.roomAllocator']);
    expect(blocking(blueprint), isEmpty);
  });

  test('match result without room allocation stays a visible gap', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.realtimeArena,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['match.queue'],
      ),
    );

    expect(
      blueprint.architecture.roles.any(
        (role) => role.id == 'role.roomAllocator',
      ),
      isFalse,
    );
    // 没有房间分配能力时，MatchFound 不能被静默投给入口或主业务角色。
    expect(
      blueprint.architecture.messageContracts.any(
        (message) => message.id == 'message.MatchFound',
      ),
      isFalse,
    );
    final gap = blueprint.architecture.diagnostics.singleWhere(
      (item) => item.code == 'CAPABILITY-03',
    );
    expect(gap.explanation, contains('role.roomAllocator'));
    expect(
      blueprint.architecture.messageContracts.any((message) {
        final consumers = message.attributes['consumers'];
        return consumers is List && consumers.contains('role.arena');
      }),
      isFalse,
    );
    expect(blocking(blueprint), isEmpty);
  });

  test('heartbeat keeps none as an explicit retry mode', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['coord.registry'],
      ),
    );
    final heartbeat = blueprint.architecture.messageContracts.singleWhere(
      (message) => message.id == 'message.Heartbeat',
    );
    expect(heartbeat.attributes['retryOwner'], 'none');
    expect(heartbeat.attributes['retryOwnerMode'], 'none');
    expect(blocking(blueprint), isEmpty);
  });

  test('message contracts carry the resolved producer-to-consumer route', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['global.userActor'],
      ),
    );
    final command = blueprint.architecture.messageContracts.singleWhere(
      (message) => message.id == 'message.UserCommand',
    );
    final routes =
        (command.attributes['linkRoutes'] as List).cast<Map<String, dynamic>>();
    expect(routes, isNotEmpty);
    expect(routes.first['from'], 'role.gateway');
    expect(routes.first['to'], 'role.globalActor');
    expect(
      (command.attributes['linkRefs'] as List),
      contains(routes.first['linkRef']),
    );
    expect(blocking(blueprint), isEmpty);
  });

  test('generated message routes survive a blueprint round trip', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['global.userActor'],
      ),
    );
    final decoded = const BlueprintCodec().decode(
      const BlueprintCodec().encode(blueprint),
    );
    final command = decoded.architecture.messageContracts.singleWhere(
      (message) => message.id == 'message.UserCommand',
    );
    final routes =
        (command.attributes['linkRoutes'] as List).cast<Map<String, dynamic>>();
    expect(routes, isNotEmpty);
    expect(routes.first['from'], 'role.gateway');
    expect(routes.first['to'], 'role.globalActor');
  });

  test('room state moves to center only when the user says so', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['room.own'],
        roomStateOwner: RoomStateOwner.center,
      ),
    );

    final room = blueprint.architecture.roles.singleWhere(
      (role) => role.id == 'role.roomState',
    );
    expect(room.attributes['deploymentRef'], 'deployment.center');
    final placement = blueprint.architecture.placements.singleWhere(
      (item) =>
          item.kind == 'rolePlacement' &&
          item.attributes['roleRef'] == 'role.roomState',
    );
    expect(placement.attributes['deploymentRef'], 'deployment.center');
    expect(placement.attributes['stateOwnerMode'], 'active');
    expect(blocking(blueprint), isEmpty);
  });

  test('coordination bundle is optional and keeps leases independent', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        includePersistence: true,
        capabilities: [
          'coord.registry',
          'coord.lease',
          'coord.allocation',
        ],
      ),
    );

    final roleIds = blueprint.architecture.roles.map((role) => role.id).toSet();
    expect(roleIds,
        containsAll(['role.registry', 'role.lease', 'role.allocation']));
    final dataIds =
        blueprint.architecture.dataDomains.map((domain) => domain.id).toSet();
    expect(
      dataIds,
      containsAll(['data.instanceRegistry', 'data.lease', 'data.allocation']),
    );
    // 协调能力存在也不产生“中心只维护目录”的固定选择。
    expect(
      blueprint.selections.any(
        (selection) => selection.optionId == 'ROLE.COORDINATION',
      ),
      isFalse,
    );
    final lease = blueprint.architecture.executionDomains.singleWhere(
      (domain) => domain.id == 'execution.lease',
    );
    expect(lease.attributes['fencing'], 'lease+epoch');
    final revoked = blueprint.architecture.messageContracts.singleWhere(
      (item) => item.id == 'message.LeaseRevoked',
    );
    expect(revoked.attributes['delivery'], 'at-least-once');
    expect(revoked.attributes['dlq'], isTrue);
    expect(blocking(blueprint), isEmpty);
  });

  test('ranking and world boss are global info, not default center duties', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.gatewayLogic,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['ranking.read', 'worldBoss.state'],
      ),
    );

    final ranking = blueprint.architecture.roles.singleWhere(
      (role) => role.id == 'role.ranking',
    );
    expect(ranking.attributes['archetype'], 'readModel');
    expect(ranking.attributes['stateOwnerFor'], ['data.ranking']);
    final score = blueprint.architecture.messageContracts.singleWhere(
      (item) => item.id == 'message.ScoreChanged',
    );
    expect(score.attributes['consumers'], ['role.ranking']);

    final boss = blueprint.architecture.roles.singleWhere(
      (role) => role.id == 'role.worldBoss',
    );
    expect(boss.attributes['archetype'], 'scheduler');
    final bossPlacement = blueprint.architecture.placements.singleWhere(
      (item) =>
          item.kind == 'rolePlacement' &&
          item.attributes['roleRef'] == 'role.worldBoss',
    );
    expect(bossPlacement.attributes['stateOwnerMode'], 'shard');
    final bossMessages = blueprint.architecture.messageContracts
        .where((item) => item.attributes['ownerRef'] == 'role.worldBoss')
        .map((item) => item.id);
    expect(
      bossMessages,
      containsAll([
        'message.BossSpawn',
        'message.BossDamage',
        'message.BossReset',
      ]),
    );
    expect(blocking(blueprint), isEmpty);
  });

  test('global world boss only activates in the declared write region', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.multiRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['worldBoss.state'],
      ),
    );
    final placements = blueprint.architecture.placements
        .where(
          (item) =>
              item.kind == 'rolePlacement' &&
              item.attributes['roleRef'] == 'role.worldBoss',
        )
        .toList(growable: false);
    expect(
      placements
          .singleWhere(
            (item) => item.attributes['scopeRef'] == 'realm.primary',
          )
          .attributes['active'],
      isTrue,
    );
    expect(
      placements
          .singleWhere(
            (item) => item.attributes['scopeRef'] == 'realm.secondary',
          )
          .attributes['active'],
      isFalse,
    );
    expect(
      diagnostics(blueprint).where(
        (item) =>
            item.code == 'OWNER-06' && item.path.contains('data.worldBoss'),
      ),
      isEmpty,
    );
  });

  test(
      'mixed global and regional auth data keeps placement write scope explicit',
      () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.multiRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['session.issue'],
      ),
    );
    final authPlacements = blueprint.architecture.placements
        .where((item) => item.attributes['roleRef'] == 'role.auth')
        .toList(growable: false);
    expect(authPlacements, isNotEmpty);
    final primary = authPlacements.singleWhere(
      (item) => item.attributes['scopeRef'] == 'realm.primary',
    );
    final secondary = authPlacements.singleWhere(
      (item) => item.attributes['scopeRef'] == 'realm.secondary',
    );
    expect(primary.attributes['writeDataRefs'], contains('data.account'));
    expect(primary.attributes['writeDataRefs'], contains('data.session'));
    expect(
        secondary.attributes['writeDataRefs'], isNot(contains('data.account')));
    expect(secondary.attributes['writeDataRefs'], contains('data.session'));
    expect(primary.attributes['readDataRefs'],
        containsAll(['data.account', 'data.session']));
    expect(secondary.attributes['readDataRefs'],
        containsAll(['data.account', 'data.session']));
    expect(
      diagnostics(blueprint).where(
        (item) => item.code == 'OWNER-06' && item.path.contains('data.account'),
      ),
      isEmpty,
    );
  });

  test('unknown capability stays a visible gap instead of a substitute role',
      () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.prototype,
        capabilities: ['custom.socialDungeon'],
      ),
    );

    expect(
      blueprint.architecture.roles.any(
        (role) => role.id == 'role.custom',
      ),
      isFalse,
    );
    expect(
      blueprint.architecture.diagnostics.map((item) => item.code),
      contains('CAPABILITY-00'),
    );
    expect(
      blueprint.requirements.nodes.any(
        (node) => node.id.contains('custom.socialDungeon'),
      ),
      isFalse,
    );
  });

  test('channel adapter stays in the gateway and keeps issuer channels apart',
      () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.gatewayLogic,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['channel.adapter'],
      ),
    );

    final channel = blueprint.architecture.roles.singleWhere(
      (role) => role.id == 'role.channel',
    );
    expect(channel.attributes['deploymentRef'], 'deployment.gateway');
    final mapping = blueprint.architecture.dataDomains.singleWhere(
      (domain) => domain.id == 'data.channelMap',
    );
    expect(mapping.attributes['ownerRef'], 'role.channel');
    // 同部署内的能力链路是进程内调用，不是跨进程 gRPC。
    expect(
      blueprint.selections
          .singleWhere(
            (selection) =>
                selection.optionId == 'COMM.CALL' &&
                selection.scopeRef == 'link.channel',
          )
          .values,
      ['同进程调用'],
    );
    // 发行渠道不触碰游戏内频道目录项。
    expect(
      blueprint.selections.any(
        (selection) => selection.optionId.startsWith('REALM.CHANNEL'),
      ),
      isFalse,
    );
    // 发行渠道独立成族：渠道模式、可见性和账号映射都要有选择。
    expect(
      blueprint.selections
          .singleWhere((selection) => selection.optionId == 'DIST.CHANNEL')
          .values,
      ['多渠道发行'],
    );
    expect(
      blueprint.selections
          .singleWhere(
            (selection) => selection.optionId == 'DIST.CHANNEL.ACCOUNT',
          )
          .values,
      ['多身份映射'],
    );
    expect(blocking(blueprint), isEmpty);
  });

  test('capability labels resolve to the ROLE.CAPABILITY selection', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['global.userActor', 'coord.lease'],
      ),
    );

    final selection = blueprint.selections.singleWhere(
      (item) => item.optionId == 'ROLE.CAPABILITY',
    );
    expect(selection.values, ['全局用户 Actor', '租约']);
    expect(selection.scope, ScopeKind.project);
  });

  test('capability catalog covers every declared capability invariant', () {
    expect(serviceCapabilities, isNotEmpty);
    for (final capability in serviceCapabilities) {
      expect(capability.id, isNotEmpty);
      expect(capability.scenario, isNotEmpty);
      expect(capability.flow, isNotEmpty);
      expect(capability.details, isNotEmpty);
      expect(capability.assertions, isNotEmpty);
      expect(capability.runtimeGap, isNotEmpty);
      expect(capability.messages, isNotEmpty);
      expect(serviceCapabilityById(capability.id), capability);
      expect(
        catalog.option('ROLE.CAPABILITY')!.candidates,
        contains(capability.label),
        reason: capability.id,
      );
    }
    for (final bundle in serviceCapabilityBundles) {
      for (final id in bundle.capabilityIds) {
        expect(serviceCapabilityById(id), isNotNull, reason: '$bundle / $id');
      }
    }
  });
}
