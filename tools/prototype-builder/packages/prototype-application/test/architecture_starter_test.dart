import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const starter = ArchitectureStarterUseCase();
  final catalog = builtInCatalog();

  test('creates a complete, internally referenced commercial room blueprint',
      () {
    final blueprint = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'room-demo', name: '新的游戏原型'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includePersistence: true,
        includeObservability: true,
        includeOperations: true,
        includeHotUpdate: true,
      ),
    );

    expect(blueprint.project.name, '回合制房间原型');
    expect(blueprint.architecture.regions, isNotEmpty);
    expect(blueprint.architecture.roles.length, greaterThanOrEqualTo(5));
    expect(blueprint.architecture.deployments.length, greaterThanOrEqualTo(3));
    expect(blueprint.architecture.endpoints, isNotEmpty);
    expect(blueprint.architecture.links, isNotEmpty);
    expect(blueprint.architecture.protocols, isNotEmpty);
    expect(blueprint.architecture.dataDomains.length, greaterThanOrEqualTo(4));
    expect(blueprint.architecture.executionDomains, isNotEmpty);
    expect(blueprint.architecture.pools, isNotEmpty);
    expect(blueprint.architecture.tasks, isNotEmpty);
    expect(blueprint.architecture.integrations, isNotEmpty);
    expect(blueprint.architecture.environments, isNotEmpty);
    // 3 个形态需求 + 会话、管理账号、审计 3 个能力需求（默认由旧开关派生）。
    expect(blueprint.requirements.nodes, hasLength(6));
    expect(blueprint.requirements.acceptanceCases, hasLength(27));
    expect(
      blueprint.architecture.roles.any(
        (role) =>
            role.id == 'role.admin' &&
            role.attributes['serverPosition'] == 'management',
      ),
      isTrue,
    );
    expect(
      blueprint.architecture.links.any((link) => link.id == 'link.admin'),
      isTrue,
    );
    expect(
      blueprint.selections.any(
        (selection) =>
            selection.optionId == 'EXEC.DOMAIN' &&
            selection.scopeRef == 'role.admin' &&
            selection.values.contains('管理'),
      ),
      isTrue,
    );
    expect(
      blueprint.selections.any(
        (selection) =>
            selection.optionId == 'HOT.METHOD' &&
            selection.values.contains('快照切换'),
      ),
      isTrue,
    );
    expect(
      blueprint.selections
          .where((selection) => selection.optionId == 'COMM.SECURITY')
          .map((selection) => selection.scopeRef),
      containsAll([
        'link.login',
        'link.game',
        'link.admin-account',
        'link.admin-audit',
      ]),
    );
    expect(
      blueprint.selections.any(
        (selection) =>
            selection.optionId == 'COMM.SECURITY' &&
            selection.scopeRef == 'link.admin',
      ),
      isFalse,
    );
    expect(
      blueprint.selections
          .where((selection) => selection.optionId == 'ROLE.TOPOLOGY')
          .single
          .values,
      ['网关+逻辑'],
    );
    expect(blueprint.selections, isNotEmpty);
    expect(blueprint.configuration, isNotEmpty);
    expect(blueprint.extensions['quickStart'], isA<Map>());
    expect(
      blueprint.extensions['scenarioSuggestions'],
      isA<List<dynamic>>().having((items) => items, 'items', isNotEmpty),
    );

    final objectIds =
        blueprint.architecture.allObjects.map((object) => object.id).toList();
    expect(objectIds.toSet(), hasLength(objectIds.length));
    for (final protocol in blueprint.architecture.protocols) {
      expect(blueprint.architecture.links, isNot(contains(protocol)));
    }
    for (final integration in blueprint.architecture.integrations) {
      expect(blueprint.architecture.links, isNot(contains(integration)));
    }
    for (final pool in blueprint.architecture.pools) {
      expect(blueprint.architecture.executionDomains, isNot(contains(pool)));
    }

    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    // 形态模板与能力都会给同一角色带来数据域；角色必须一次声明完整，
    // 否则数据域 ownerRef 会指向一个没有声明它的角色（OWNER-04）。
    final auth = blueprint.architecture.roles
        .firstWhere((role) => role.id == 'role.auth');
    expect(
      (auth.attributes['stateOwnerFor'] as List).cast<String>(),
      containsAll(['data.session', 'data.account']),
    );
    expect(
      plan.diagnostics.where((item) => item.code == 'OWNER-04'),
      isEmpty,
    );
    final referenceCodes = plan.diagnostics
        .where((item) => item.blocking)
        .where((item) => const {
              'RULE-01',
              'RULE-02',
              'RULE-06',
              'RULE-14',
            }.contains(item.code))
        .toList();
    expect(referenceCodes, isEmpty, reason: '$referenceCodes');
    expect(plan.blocking, isFalse);
    expect(plan.resolvedSelections, isNotEmpty);
    expect(plan.resolvedConfiguration, isNotEmpty);
    expect(
      blueprint.requirements.nodes.every(
        (node) => node.decision == DecisionState.pending,
      ),
      isTrue,
    );
  });

  test('keeps every archetype and scale structurally valid', () {
    for (final archetype in GameArchetype.values) {
      for (final scale in ArchitectureScale.values) {
        final blueprint = starter.apply(
          blueprint: const BlueprintDocument(
            project: ProjectSpec(id: 'matrix', name: 'Matrix'),
          ),
          catalog: catalog,
          request: QuickStartRequest(
            archetype: archetype,
            scale: scale,
            includeIdentity: true,
            includePersistence: scale.commercial,
            includeObservability: scale.commercial,
            includeOperations: scale.commercial,
            includeHotUpdate: scale.commercial,
          ),
        );
        final plan = const PrototypeComposer().compose(
          CompositionInput(blueprint: blueprint, catalog: catalog),
        );
        final blockingStructural = plan.diagnostics.where(
          (item) =>
              item.blocking &&
              const {
                'RULE-01',
                'RULE-02',
                'RULE-06',
                'RULE-14',
              }.contains(item.code),
        );
        expect(
          blockingStructural,
          isEmpty,
          reason: '$archetype / $scale: '
              '${blockingStructural.map((item) => '${item.code} ${item.path} ${item.explanation}').join(' | ')}',
        );
        expect(
          plan.blocking,
          isFalse,
          reason: '$archetype / $scale: '
              '${plan.diagnostics.where((item) => item.blocking).map((item) => '${item.code} ${item.path} ${item.explanation}').join(' | ')}',
        );
        expect(blueprint.requirements.nodes, isNotEmpty);
        expect(
            blueprint.requirements.nodes.first.decision, DecisionState.pending);
        expect(plan.resolvedSelections, isNotEmpty);
      }
    }
  });

  test('keeps the archetype, scale and availability matrix valid', () {
    for (final archetype in GameArchetype.values) {
      for (final scale in ArchitectureScale.values) {
        for (final availability in AvailabilityTier.values) {
          final blueprint = starter.apply(
            blueprint: const BlueprintDocument(
              project: ProjectSpec(id: 'availability-matrix', name: 'Matrix'),
            ),
            catalog: catalog,
            request: QuickStartRequest(
              archetype: archetype,
              scale: scale,
              includeIdentity: true,
              includePersistence: scale.commercial,
              includeObservability: scale.commercial,
              includeOperations: scale.commercial,
              includeHotUpdate: scale.commercial,
              availability: availability,
              topology: scale.commercial
                  ? ServerTopology.gatewayLogic
                  : ServerTopology.monolith,
            ),
          );
          final plan = const PrototypeComposer().compose(
            CompositionInput(blueprint: blueprint, catalog: catalog),
          );
          final blocking = plan.diagnostics.where((item) => item.blocking);
          expect(
            blocking,
            isEmpty,
            reason: '$archetype / $scale / $availability: '
                '${blocking.map((item) => '${item.code} ${item.path} ${item.explanation}').join(' | ')}',
          );
        }
      }
    }
  });

  test('preserves an existing project name and description', () {
    final blueprint = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'custom', name: '我的游戏'),
        requirements: RequirementGraph(rawDescription: '玩家可以交易装备。'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.prototype,
      ),
    );

    expect(blueprint.project.name, '我的游戏');
    expect(blueprint.project.description, '玩家可以交易装备。');
    expect(blueprint.requirements.rawDescription, '玩家可以交易装备。');
  });

  test('prototype scale keeps the single-process memory baseline', () {
    final blueprint = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'prototype', name: 'Prototype'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.prototype,
        includeIdentity: true,
      ),
    );

    expect(blueprint.architecture.deployments, hasLength(1));
    final roomStore = blueprint.selections.where(
      (selection) =>
          selection.optionId == 'DATA.STORE' &&
          selection.scopeRef == 'data.room',
    );
    expect(roomStore.single.values, contains('内存'));
    expect(
      blueprint.selections.any(
        (selection) =>
            selection.optionId == 'AUTH.SERVER' &&
            selection.values.contains('同进程'),
      ),
      isTrue,
    );
  });

  test('custom topology adds server positions and per-link verification', () {
    final blueprint = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'custom-topology', name: 'Custom'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includePersistence: true,
        includeObservability: true,
        includeOperations: true,
        topology: ServerTopology.custom,
        serverSlots: [
          ServerSlot(
            key: 'gateway',
            name: '边缘接入',
            position: ServerPosition.gateway,
            required: true,
          ),
          ServerSlot(
            key: 'login',
            name: '账号入口',
            position: ServerPosition.login,
            required: true,
          ),
          ServerSlot(
            key: 'game',
            name: '世界进程',
            position: ServerPosition.business,
            required: true,
          ),
          ServerSlot(
            key: 'center',
            name: '跨服中心',
            position: ServerPosition.center,
          ),
          ServerSlot(
            key: 'admin',
            name: '运营后台',
            position: ServerPosition.management,
            transport: 'HTTP/REST',
            security: '服务 Token',
          ),
        ],
      ),
    );

    expect(
      blueprint.architecture.deployments.map((item) => item.id),
      containsAll([
        'deployment.gateway',
        'deployment.login',
        'deployment.game',
        'deployment.center',
        'deployment.admin',
      ]),
    );
    // 中心只是部署位置；没有显式角色落位时不会生成 role.center/link.center。
    expect(
      blueprint.architecture.roles.any((role) => role.id == 'role.center'),
      isFalse,
    );
    expect(
      blueprint.architecture.links.any((link) => link.id == 'link.center'),
      isFalse,
    );
    expect(
      blueprint.architecture.roles.map((item) => item.id),
      contains('role.admin'),
    );
    expect(
      blueprint.architecture.links.map((item) => item.id),
      contains('link.admin'),
    );
    final center = blueprint.architecture.deployments.singleWhere(
      (deployment) => deployment.id == 'deployment.center',
    );
    expect(center.attributes['emptyDeployment'], isTrue);
    final adminAuditSecurity = blueprint.selections.singleWhere(
      (selection) =>
          selection.optionId == 'COMM.SECURITY' &&
          selection.scopeRef == 'link.admin-audit',
    );
    expect(adminAuditSecurity.values, ['服务 Token']);
    final adminLink = blueprint.architecture.links.singleWhere(
      (link) => link.id == 'link.admin',
    );
    expect(adminLink.attributes['protocolRef'], 'protocol.admin');
    final adminProtocol = blueprint.architecture.protocols.singleWhere(
      (protocol) => protocol.id == 'protocol.admin',
    );
    expect(adminProtocol.refs, ['link.admin']);

    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    expect(
      plan.diagnostics.where((item) => item.blocking),
      isEmpty,
      reason: plan.diagnostics
          .where((item) => item.blocking)
          .map((item) => '${item.code} ${item.path} ${item.explanation}')
          .join('\n'),
    );
  });

  test('derives replicas, budgets and environment limits from capacity', () {
    final blueprint = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'capacity', name: 'Capacity'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includePersistence: true,
        includeObservability: true,
        includeOperations: true,
        peakConcurrentPlayers: 5000,
        headroomPercent: 30,
        availability: AvailabilityTier.standard,
        deploymentTarget: DeploymentTarget.compose,
      ),
    );

    final deployments = {
      for (final deployment in blueprint.architecture.deployments)
        deployment.id: deployment,
    };
    final game = deployments['deployment.game']!;
    expect(game.attributes['replicas'], 4);
    expect(game.attributes['replicaBasis'], 'capacity');
    expect(game.attributes['capacityPerReplica'], 2000);
    expect(game.attributes['zoneSpread'], isFalse);
    expect(game.attributes['regionRefs'], ['realm.primary']);
    expect(deployments.containsKey('deployment.observability'), isTrue);
    expect(
      blueprint.architecture.links
          .any((link) => link.id == 'link.observability'),
      isTrue,
    );

    final groups = {
      for (final group in blueprint.architecture.instanceGroups)
        group.id: group.attributes['count'],
    };
    expect(groups['instanceGroup.game'], game.attributes['replicas']);

    final environment = blueprint.architecture.environments.single;
    expect(environment.attributes['mode'], 'Compose');
    expect(environment.attributes['regionCount'], 1);
    final limits = environment.attributes['resourceBudgetLimits'] as Map;
    var cpuBudget = 0.0;
    for (final deployment in blueprint.architecture.deployments) {
      final replicas = deployment.attributes['replicas'] as num;
      final budget = deployment.attributes['resourceBudget'] as Map;
      cpuBudget += replicas * (budget['cpu'] as num);
    }
    expect((limits['cpu'] as num) >= cpuBudget, isTrue);

    expect(
      blueprint.selections.any(
        (selection) =>
            selection.optionId == 'DEPLOY.MODE' &&
            selection.values.contains('Compose'),
      ),
      isTrue,
    );
    expect(
      blueprint.selections.any((selection) => selection.optionId == 'OBS.SLO'),
      isTrue,
    );
    expect(
      blueprint.configuration.any(
        (value) => value.path == 'budgets.sizing.ccu' && value.value == 5000,
      ),
      isTrue,
    );
    expect(
      blueprint.configuration.any(
        (value) =>
            value.path == 'serviceObjectives.availability' &&
            value.value == '99.9',
      ),
      isTrue,
    );
    expect(
      blueprint.configuration.any(
        (value) => value.path == 'backup.schedule' && value.value == 'hourly',
      ),
      isTrue,
    );
    expect(
      blueprint.configuration.any(
        (value) => value.path == 'recovery.rpoMinutes' && value.value == 60,
      ),
      isTrue,
    );
  });

  test('supports a commercial single-process deployment', () {
    final blueprint = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'monolith', name: 'Monolith'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includePersistence: true,
        includeObservability: true,
        includeOperations: true,
        topology: ServerTopology.monolith,
        peakConcurrentPlayers: 5000,
        availability: AvailabilityTier.standard,
      ),
    );

    expect(
      blueprint.architecture.deployments.map((item) => item.id),
      containsAll(['deployment.game', 'deployment.admin']),
    );
    final deployment = blueprint.architecture.deployments.singleWhere(
      (item) => item.id == 'deployment.game',
    );
    expect(deployment.attributes['replicas'], 1);
    expect(deployment.attributes['replicaBasis'], 'monolith-single');
    expect(deployment.attributes['zoneSpread'], isFalse);
    expect(deployment.attributes['resourceBudget'], {
      'cpu': 16,
      'memoryMiB': 32768,
    });
    expect(
      blueprint.selections
          .singleWhere((selection) => selection.optionId == 'ROLE.TOPOLOGY')
          .values,
      ['单进程合并'],
    );
    expect(
      blueprint.selections
          .singleWhere((selection) => selection.optionId == 'ROLE.DEPLOYMENT')
          .values,
      ['同 JVM 多职责'],
    );
    expect(
      blueprint.selections
          .where((selection) => selection.scopeRef == 'link.game')
          .any((selection) => selection.values.contains('同进程调用')),
      isTrue,
    );
    expect(
      blueprint.selections.any(
        (selection) =>
            selection.optionId == 'COMM.SECURITY' &&
            selection.scopeRef == 'link.game',
      ),
      isFalse,
    );
    expect(
      blueprint.architecture.deployments.any(
        (item) => item.id == 'deployment.observability',
      ),
      isFalse,
    );
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    expect(
      plan.diagnostics.where((item) => item.blocking),
      isEmpty,
      reason: plan.diagnostics
          .where((item) => item.blocking)
          .map((item) => '${item.code} ${item.path} ${item.explanation}')
          .join('\n'),
    );
  });

  test('removes login structure when identity is disabled', () {
    final blueprint = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'anonymous', name: 'Anonymous'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: false,
        includePersistence: true,
        includeObservability: false,
        includeOperations: false,
        topology: ServerTopology.gatewayLogic,
      ),
    );

    expect(
      blueprint.architecture.roles.any((role) => role.id == 'role.auth'),
      isFalse,
    );
    expect(
      blueprint.architecture.deployments.any(
        (deployment) => deployment.id == 'deployment.login',
      ),
      isFalse,
    );
    expect(
      blueprint.architecture.links.any((link) => link.id == 'link.login'),
      isFalse,
    );
    expect(
      blueprint.architecture.executionDomains.any(
        (domain) => domain.id == 'execution.login',
      ),
      isFalse,
    );
    expect(
      blueprint.selections.any(
        (selection) => selection.optionId.startsWith('AUTH.'),
      ),
      isFalse,
    );
    expect(blueprint.requirements.nodes, hasLength(1));
  });

  test('custom slot overrides reach deployment, instance group and budget', () {
    final blueprint = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'overrides', name: 'Overrides'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includePersistence: true,
        includeObservability: true,
        includeOperations: false,
        topology: ServerTopology.custom,
        serverSlots: [
          ServerSlot(
            key: 'gateway',
            name: '边缘接入',
            position: ServerPosition.gateway,
            required: true,
          ),
          ServerSlot(
            key: 'login',
            name: '账号入口',
            position: ServerPosition.login,
            required: true,
          ),
          ServerSlot(
            key: 'game',
            name: '房间进程',
            position: ServerPosition.business,
            required: true,
          ),
          ServerSlot(
            key: 'custom1',
            name: '活动服',
            position: ServerPosition.business,
            replicas: 5,
            cpu: 3.5,
            memoryMiB: 2048,
            capacityPerReplica: 1200,
          ),
        ],
      ),
    );

    final deployment = blueprint.architecture.deployments.singleWhere(
      (item) => item.id == 'deployment.custom1',
    );
    expect(deployment.attributes['replicas'], 5);
    expect(deployment.attributes['replicaBasis'], 'user-override');
    expect(deployment.attributes['capacityPerReplica'], 1200);
    expect(deployment.attributes['resourceBudget'], {
      'cpu': 3.5,
      'memoryMiB': 2048,
    });
    final group = blueprint.architecture.instanceGroups.singleWhere(
      (item) => item.id == 'instanceGroup.custom1',
    );
    expect(group.attributes['count'], 5);
    final environment = blueprint.architecture.environments.single;
    final limits = environment.attributes['resourceBudgetLimits'] as Map;
    expect((limits['cpu'] as num) >= 5 * 3.5, isTrue);
  });

  test('custom capacity override drives the replica count', () {
    final blueprint = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'capacity-override', name: 'Capacity'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includePersistence: true,
        includeObservability: false,
        includeOperations: false,
        topology: ServerTopology.custom,
        serverSlots: [
          ServerSlot(
            key: 'gateway',
            name: '边缘接入',
            position: ServerPosition.gateway,
            required: true,
          ),
          ServerSlot(
            key: 'login',
            name: '账号入口',
            position: ServerPosition.login,
            required: true,
          ),
          ServerSlot(
            key: 'game',
            name: '房间进程',
            position: ServerPosition.business,
            required: true,
          ),
          ServerSlot(
            key: 'custom1',
            name: '活动服',
            position: ServerPosition.business,
            capacityPerReplica: 1000,
          ),
        ],
      ),
    );

    final deployment = blueprint.architecture.deployments.singleWhere(
      (item) => item.id == 'deployment.custom1',
    );
    expect(deployment.attributes['replicas'], 7);
    expect(deployment.attributes['replicaBasis'], 'capacity');
    expect(deployment.attributes['capacityPerReplica'], 1000);
  });

  test('control plane keeps the center deployment without implicit roles', () {
    final blueprint = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'empty-center', name: 'Empty Center'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includePersistence: true,
        includeOperations: true,
        topology: ServerTopology.controlPlane,
      ),
    );

    final deployments = {
      for (final deployment in blueprint.architecture.deployments)
        deployment.id: deployment,
    };
    expect(deployments, contains('deployment.center'));
    expect(
      deployments['deployment.center']!.attributes['emptyDeployment'],
      isTrue,
    );
    expect(
      deployments['deployment.center']!.attributes['roleRefs'],
      isEmpty,
    );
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
        (selection) => selection.optionId == 'ROLE.COORDINATION',
      ),
      isFalse,
    );
    expect(
      blueprint.selections.any(
        (selection) =>
            selection.optionId == 'ROLE.CORE' &&
            selection.values.any((value) => value.contains('中心协调')),
      ),
      isFalse,
    );
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    expect(
      plan.diagnostics.where((item) => item.blocking),
      isEmpty,
      reason: plan.diagnostics
          .where((item) => item.blocking)
          .map((item) => '${item.code} ${item.path} ${item.explanation}')
          .join('\n'),
    );
  });

  test('custom center slot stays a blank deployment without implicit duties',
      () {
    final blueprint = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'blank-center', name: 'Blank Center'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includePersistence: true,
        includeOperations: true,
        topology: ServerTopology.custom,
        serverSlots: [
          ServerSlot(
            key: 'gateway',
            name: '边缘接入',
            position: ServerPosition.gateway,
            required: true,
          ),
          ServerSlot(
            key: 'login',
            name: '账号入口',
            position: ServerPosition.login,
            required: true,
          ),
          ServerSlot(
            key: 'game',
            name: '房间进程',
            position: ServerPosition.business,
            required: true,
          ),
          ServerSlot(
            key: 'center',
            name: '预留中心',
            position: ServerPosition.center,
          ),
          ServerSlot(
            key: 'admin',
            name: '运营后台',
            position: ServerPosition.management,
            transport: 'HTTP/REST',
            security: '服务 Token',
          ),
        ],
      ),
    );

    final center = blueprint.architecture.deployments.singleWhere(
      (deployment) => deployment.id == 'deployment.center',
    );
    expect(center.attributes['emptyDeployment'], isTrue);
    expect(center.attributes['roleRefs'], isEmpty);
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
        (selection) => selection.optionId == 'ROLE.COORDINATION',
      ),
      isFalse,
    );
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    expect(
      plan.diagnostics.where((item) => item.blocking),
      isEmpty,
      reason: plan.diagnostics
          .where((item) => item.blocking)
          .map((item) => '${item.code} ${item.path} ${item.explanation}')
          .join('\n'),
    );
  });

  test('missing role deployment is diagnosed instead of falling back to game',
      () {
    final blueprint = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'missing-login', name: 'Missing Login'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includeOperations: true,
        topology: ServerTopology.custom,
        serverSlots: [
          ServerSlot(
            key: 'gateway',
            name: '边缘接入',
            position: ServerPosition.gateway,
            required: true,
          ),
          ServerSlot(
            key: 'game',
            name: '房间进程',
            position: ServerPosition.business,
            required: true,
          ),
        ],
      ),
    );

    // 缺失的必需 login 节点不再静默补全，而是生成显式占位部署并诊断。
    final auth = blueprint.architecture.roles.singleWhere(
      (role) => role.id == 'role.auth',
    );
    expect(auth.attributes['deploymentRef'], 'deployment.login');
    final login = blueprint.architecture.deployments.singleWhere(
      (deployment) => deployment.id == 'deployment.login',
    );
    expect(login.name, '待补节点：login');
    expect(
      blueprint.architecture.diagnostics.any(
        (diagnostic) =>
            diagnostic.code == 'PLACEMENT-01' &&
            diagnostic.relatedIds.contains('deployment.login'),
      ),
      isTrue,
    );
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    expect(
      plan.diagnostics.any(
        (diagnostic) =>
            diagnostic.code == 'PLACEMENT-01' && diagnostic.blocking,
      ),
      isTrue,
    );
    final game = blueprint.architecture.deployments.singleWhere(
      (deployment) => deployment.id == 'deployment.game',
    );
    expect(
      (game.attributes['roleRefs'] as List).contains('role.auth'),
      isFalse,
    );
  });

  test('gatewayLogic persistent world keeps social inside the game process',
      () {
    final blueprint = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'world-gateway', name: 'World Gateway'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includeOperations: true,
        topology: ServerTopology.gatewayLogic,
      ),
    );

    final deploymentIds = blueprint.architecture.deployments
        .map((deployment) => deployment.id)
        .toList();
    expect(deploymentIds, isNot(contains('deployment.social')));
    expect(deploymentIds, isNot(contains('deployment.worker')));
    final game = blueprint.architecture.deployments.singleWhere(
      (deployment) => deployment.id == 'deployment.game',
    );
    expect(
      game.attributes['roleRefs'],
      containsAll(['role.world', 'role.social', 'role.economy']),
    );
    final social = blueprint.architecture.roles.singleWhere(
      (role) => role.id == 'role.social',
    );
    expect(social.attributes['deploymentRef'], 'deployment.game');
  });

  test('admin links reach account, session and audit instead of a self loop',
      () {
    final blueprint = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'admin-links', name: 'Admin Links'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includePersistence: true,
        includeOperations: true,
        topology: ServerTopology.gatewayLogic,
      ),
    );

    final links = {
      for (final link in blueprint.architecture.links) link.id: link,
    };
    expect(links, contains('link.admin'));
    expect(links, contains('link.admin-account'));
    expect(links, contains('link.admin-session'));
    expect(links, contains('link.admin-audit'));
    expect(
      links['link.admin-account']!.attributes['targetRef'],
      'role.auth',
    );
    expect(
      links['link.admin-audit']!.attributes['targetRef'],
      'role.audit',
    );
    // 预声明的管理关系与带契约端口的消息路由分开，避免消息端口反向装饰
    // 一条原本没有契约端口的架构关系。
    final adminCommand = blueprint.architecture.messageContracts
        .singleWhere((message) => message.id == 'message.AdminCommand');
    final adminCommandLinks =
        (adminCommand.attributes['linkRefs'] as List).cast<String>();
    expect(adminCommandLinks, ['link.admin-auth']);
    expect(
      links['link.admin-account']!.attributes.containsKey('messageRefs'),
      isFalse,
    );
    expect(
      links['link.admin-auth']!.attributes['messageRefs'],
      ['message.AdminCommand'],
    );
    expect(
      blueprint.architecture.roles.any((role) => role.id == 'role.audit'),
      isTrue,
    );
    final audit = blueprint.architecture.dataDomains.singleWhere(
      (data) => data.id == 'data.audit',
    );
    expect(audit.attributes['ownerRef'], 'role.audit');
    expect(
      links.values.any(
        (link) =>
            link.attributes['sourceRef'] == 'role.admin' &&
            link.attributes['targetRef'] == 'role.admin',
      ),
      isFalse,
    );
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    expect(
      plan.diagnostics.where((item) => item.blocking),
      isEmpty,
      reason: plan.diagnostics
          .where((item) => item.blocking)
          .map((item) => '${item.code} ${item.path} ${item.explanation}')
          .join('\n'),
    );
  });

  test('disabling operations removes the admin residue', () {
    final blueprint = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'no-admin', name: 'No Admin'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includeOperations: false,
        topology: ServerTopology.gatewayLogic,
      ),
    );

    expect(
      blueprint.architecture.roles.any((role) => role.id == 'role.admin'),
      isFalse,
    );
    expect(
      blueprint.architecture.deployments.any(
        (deployment) => deployment.id == 'deployment.admin',
      ),
      isFalse,
    );
    expect(
      blueprint.architecture.links.any(
        (link) => link.id.startsWith('link.admin'),
      ),
      isFalse,
    );
    expect(
      blueprint.architecture.endpoints.any(
        (endpoint) => endpoint.id == 'endpoint.admin',
      ),
      isFalse,
    );
    expect(
      blueprint.architecture.integrations.any(
        (integration) => integration.id == 'integration.admin',
      ),
      isFalse,
    );
    expect(
      blueprint.selections.any(
        (selection) => selection.optionId.startsWith('EXT.GM'),
      ),
      isFalse,
    );
    expect(
      blueprint.selections.any(
        (selection) => selection.scopeRef.startsWith('link.admin'),
      ),
      isFalse,
    );
  });

  test('bi integration is modeled as an outbound export', () {
    final blueprint = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'bi-export', name: 'BI Export'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includeObservability: true,
        topology: ServerTopology.gatewayLogic,
      ),
    );

    final bi = blueprint.architecture.integrations.singleWhere(
      (integration) => integration.id == 'integration.bi',
    );
    expect(bi.attributes['direction'], 'outbound');
  });

  test('role objects carry placement, capabilities and execution refs', () {
    final blueprint = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'role-attrs', name: 'Role Attrs'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includePersistence: true,
        includeOperations: true,
      ),
    );

    final room = blueprint.architecture.roles.singleWhere(
      (role) => role.id == 'role.room',
    );
    final placementIds = room.attributes['placements'] as List;
    expect(placementIds, hasLength(1));
    final placement = blueprint.architecture.placements.singleWhere(
      (object) => object.id == placementIds.single,
    );
    expect(placement.kind, 'rolePlacement');
    expect(placement.scope, ScopeKind.placement);
    expect(placement.attributes['roleRef'], 'role.room');
    expect(
      placement.attributes['deploymentRef'],
      room.attributes['deploymentRef'],
    );
    expect(placement.attributes['scopeRef'], 'realm.primary');
    expect(placement.attributes['stateOwnerMode'], 'active');
    expect(placement.attributes['epoch'], 1);
    expect(placement.attributes['active'], isTrue);
    expect(room.attributes['capabilities'], isA<List<dynamic>>());
    expect(
      (room.attributes['capabilities'] as List),
      contains('room.own'),
    );
    expect(room.attributes['executionDomainRefs'], isA<List<dynamic>>());
    expect(
      (room.attributes['executionDomainRefs'] as List),
      contains('execution.room'),
    );
  });

  test('multi-region capacity is split per region and exposes region scope',
      () {
    final blueprint = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'multi', name: 'Multi'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.multiRegion,
        includeIdentity: true,
        includePersistence: true,
        includeObservability: true,
        includeOperations: true,
        peakConcurrentPlayers: 20000,
        availability: AvailabilityTier.multiAz,
      ),
    );

    final game = blueprint.architecture.deployments.singleWhere(
      (deployment) => deployment.id == 'deployment.game',
    );
    expect(game.attributes['replicas'], 4);
    expect(game.attributes['zoneSpread'], isTrue);
    expect(game.attributes['regionRefs'], ['realm.primary', 'realm.secondary']);
    final environment = blueprint.architecture.environments.single;
    expect(environment.attributes['regionCount'], 2);
    expect(environment.attributes['budgetScope'], 'per-region');
    expect(
      blueprint.selections
          .singleWhere((selection) => selection.optionId == 'DEPLOY.MODE')
          .values,
      ['Kubernetes'],
    );
    expect(
      blueprint.configuration.any(
        (value) =>
            value.path == 'budgets.sizing.regionalCcu' && value.value == 13000,
      ),
      isTrue,
    );
  });
}
