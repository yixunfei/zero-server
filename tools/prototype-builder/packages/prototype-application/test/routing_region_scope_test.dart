import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

/// 消息路由、区域作用域与配置作用域的派生测试。
///
/// 测试只断言设计级契约：链路有方向、端口成对、区域写 owner 明确；
/// 运行时（Actor、跨区复制、区域会话）仍是 gap。
void main() {
  const starter = ArchitectureStarterUseCase();
  final catalog = builtInCatalog();

  BlueprintDocument apply(QuickStartRequest request) => starter.apply(
        blueprint: const BlueprintDocument(
          project: ProjectSpec(id: 'routing', name: 'Routing'),
        ),
        catalog: catalog,
        request: request,
      );

  CompositionPlan compose(BlueprintDocument blueprint) =>
      const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: catalog),
      );

  BlueprintObject objectById(BlueprintDocument blueprint, String id) =>
      blueprint.architecture.allObjects.singleWhere((item) => item.id == id);

  test('messages follow their producer and consumer direction', () {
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

    final event = objectById(blueprint, 'message.UserEvent');
    final eventLinks = (event.attributes['linkRefs'] as List).cast<String>();
    expect(eventLinks, ['link.globalActor-world']);
    final eventLink = objectById(blueprint, eventLinks.single);
    expect(eventLink.attributes['sourceRef'], 'role.globalActor');
    expect(eventLink.attributes['targetRef'], 'role.world');
    expect(eventLink.attributes['sourcePortRef'],
        'port.capability.global.userActor');
    expect(eventLink.attributes['targetPortRef'], 'port.core.gameplay');
    expect(eventLink.attributes['messageRefs'], ['message.UserEvent']);

    // 入口关系本身没有契约端口；带有消费者端口的消息会另建消息链路，
    // 不会反向装饰这条关系。
    final entryLink = objectById(blueprint, 'link.globalActor');
    expect(entryLink.attributes.containsKey('messageRefs'), isFalse);
    expect(entryLink.attributes.containsKey('sourcePortRef'), isFalse);
    expect(entryLink.attributes.containsKey('targetPortRef'), isFalse);
    final command = objectById(blueprint, 'message.UserCommand');
    final commandLinks =
        (command.attributes['linkRefs'] as List).cast<String>();
    expect(commandLinks, ['link.gateway-globalActor']);
    final commandLink = objectById(blueprint, commandLinks.single);
    expect(commandLink.attributes['sourceRef'], 'role.gateway');
    expect(commandLink.attributes['targetRef'], 'role.globalActor');
    expect(commandLink.attributes.containsKey('sourcePortRef'), isFalse);
    expect(commandLink.attributes.containsKey('targetPortRef'), isFalse);
  });

  test('local messages stay on a local link instead of a network link', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includePersistence: true,
        capabilities: ['global.userActor'],
      ),
    );

    final snapshot = objectById(blueprint, 'message.ActorSnapshot');
    final linkRefs = (snapshot.attributes['linkRefs'] as List).cast<String>();
    expect(linkRefs, ['link.globalActor-local']);
    final link = objectById(blueprint, linkRefs.single);
    expect(link.attributes['sourceRef'], 'role.globalActor');
    expect(link.attributes['targetRef'], 'role.globalActor');
    expect(
        link.attributes['sourcePortRef'], 'port.capability.global.userActor');
    expect(
        link.attributes['targetPortRef'], 'port.capability.global.userActor');
  });

  test('predeclared links stay separate when messages need contract ports', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        includeOperations: true,
        includePersistence: true,
        capabilities: ['admin.accountOps'],
      ),
    );

    final admin = objectById(blueprint, 'message.AdminCommand');
    final linkRefs = (admin.attributes['linkRefs'] as List).cast<String>();
    expect(linkRefs, ['link.admin-auth']);
    final link = objectById(blueprint, 'link.admin-auth');
    expect(link.attributes['messageRefs'], ['message.AdminCommand']);
    expect(
      link.attributes['sourcePortRef'],
      'port.capability.admin.accountOps',
    );
    // 本次只选了管理能力：认证侧端口来自身份基线需求，而不是未选的能力端口。
    expect(link.attributes['targetPortRef'], 'port.identity.access');
    final relation = objectById(blueprint, 'link.admin-account');
    expect(relation.attributes.containsKey('messageRefs'), isFalse);
    expect(relation.attributes.containsKey('sourcePortRef'), isFalse);
    expect(relation.attributes.containsKey('targetPortRef'), isFalse);
  });

  test('messages sharing role endpoints keep their capability ports separate',
      () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includePersistence: true,
        capabilities: ['economy.inventory', 'economy.wallet'],
      ),
    );

    final inventory = objectById(blueprint, 'message.InventoryChanged');
    final wallet = objectById(blueprint, 'message.WalletChanged');
    final inventoryLinkRefs =
        (inventory.attributes['linkRefs'] as List).cast<String>();
    final walletLinkRefs =
        (wallet.attributes['linkRefs'] as List).cast<String>();
    expect(inventoryLinkRefs, hasLength(1));
    expect(walletLinkRefs, hasLength(1));
    expect(inventoryLinkRefs.single, isNot(walletLinkRefs.single));

    final inventoryLink = objectById(blueprint, inventoryLinkRefs.single);
    final walletLink = objectById(blueprint, walletLinkRefs.single);
    expect(inventoryLink.attributes['sourceRef'], 'role.economy');
    expect(walletLink.attributes['sourceRef'], 'role.economy');
    expect(inventoryLink.attributes['targetRef'], 'role.world');
    expect(walletLink.attributes['targetRef'], 'role.world');
    expect(
      inventoryLink.attributes['sourcePortRef'],
      'port.capability.economy.inventory',
    );
    expect(
      walletLink.attributes['sourcePortRef'],
      'port.capability.economy.wallet',
    );
    expect(inventoryLink.attributes['messageRefs'], [inventory.id]);
    expect(walletLink.attributes['messageRefs'], [wallet.id]);
  });

  test('assembly edges connect real contract ports for internal flows', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['global.userActor', 'ranking.read'],
      ),
    );
    final plan = compose(blueprint);

    expect(plan.assembly.links, isNotEmpty);
    final portIds = plan.assembly.ports.map((port) => port.id).toSet();
    for (final edge in plan.assembly.links) {
      expect(portIds, contains(edge.sourcePortRef));
      expect(portIds, contains(edge.targetPortRef));
      expect(edge.messageRefs, isNotEmpty);
    }
    // 只有入口方向的消息仍是缺口，且缺口指出缺端口的角色。
    final gaps = plan.diagnostics
        .where((item) => item.code == 'MESSAGE-07')
        .toList(growable: false);
    expect(gaps, isNotEmpty);
    expect(gaps.first.explanation, contains('role.gateway'));
    expect(plan.blocking, isFalse);
  });

  test('regional data declares per-region write, global data one writer', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.multiRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['global.userActor'],
      ),
    );

    final session = objectById(blueprint, 'data.session');
    expect(session.attributes['regionScope'], 'regional');
    expect(session.attributes['regions'], ['realm.primary', 'realm.secondary']);
    expect(session.attributes['writeRegion'], 'per-region');
    expect(session.attributes['replication'], contains('独立写入'));

    final account = objectById(blueprint, 'data.account');
    expect(account.attributes['regionScope'], 'global');
    // 全局数据的区域覆盖是“这份数据出现的区域”，不是“唯一写区域”：
    // 只写主区会让同一对象的 regions 与 replication 互相矛盾。
    expect(account.attributes['regions'], ['realm.primary', 'realm.secondary']);
    expect(account.attributes['writeRegion'], 'realm.primary');
    expect(account.attributes['replication'], contains('只读副本'));

    expect(
        compose(blueprint)
            .diagnostics
            .where((item) => item.code == 'REGION-02'),
        isEmpty);
  });

  test('single-region data covers the only region in both scopes', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includePersistence: true,
      ),
    );
    for (final id in ['data.session', 'data.account']) {
      final domain = objectById(blueprint, id);
      expect(domain.attributes['regions'], ['realm.primary'], reason: id);
      expect(
        compose(blueprint).diagnostics.where(
              (item) => item.code == 'REGION-01' && item.path.endsWith(id),
            ),
        isEmpty,
        reason: id,
      );
    }
  });

  test('data-domain configuration names the domain it covers', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includePersistence: true,
      ),
    );

    final values = {
      for (final value in blueprint.configuration) value.path: value,
    };
    expect(values['auth.sessions[].ttl']!.scopeRef, 'data.session');
    expect(values['room.maxPlayers']!.scopeRef, 'data.room');
    expect(
      compose(blueprint).diagnostics.where((item) => item.code == 'CONFIG-01'),
      isEmpty,
    );
  });

  test('multi-deployment role plans drive placements and message routes', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.multiRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        capabilities: ['economy.inventory'],
        rolePlacementPlans: {
          'role.economy': ['game', 'center'],
          'role.world': ['game', 'center'],
        },
      ),
    );

    final economy = objectById(blueprint, 'role.economy');
    final placements =
        (economy.attributes['placements'] as List).cast<String>();
    expect(placements, hasLength(4));
    expect(
      economy.attributes['deploymentRef'],
      'deployment.game',
      reason: 'legacy field remains the first placement',
    );
    for (final deployment in ['deployment.game', 'deployment.center']) {
      final object = objectById(blueprint, deployment);
      expect((object.attributes['roleRefs'] as List), contains('role.economy'));
    }

    final message = objectById(blueprint, 'message.InventoryChanged');
    final routes =
        (message.attributes['linkRoutes'] as List).cast<Map<String, dynamic>>();
    expect(routes, hasLength(4));
    expect(
      routes.every(
        (route) =>
            route['fromPlacementRef'] is String &&
            route['toPlacementRef'] is String,
      ),
      isTrue,
    );
    expect(
      routes
          .map((route) =>
              '${route['fromPlacementRef']} -> ${route['toPlacementRef']}')
          .toSet(),
      hasLength(4),
    );
  });

  test('stale inline placements and unknown regions are reported', () {
    final diagnostics = const BlueprintValidator().validate(
      BlueprintDocument(
        project: const ProjectSpec(id: 'scope', name: 'Scope'),
        architecture: const ArchitectureBlueprint(
          roles: [
            BlueprintObject(
              id: 'role.worker',
              kind: 'role',
              name: 'Worker',
              scope: ScopeKind.role,
              attributes: {
                'deploymentRef': 'deployment.game',
                'placements': [
                  'placement.role.ghost.deployment.game.realm.primary'
                ],
              },
            ),
          ],
          deployments: [
            BlueprintObject(
              id: 'deployment.game',
              kind: 'deployment',
              name: 'Game',
              scope: ScopeKind.deployment,
              attributes: {
                'roleRefs': ['role.worker'],
              },
            ),
          ],
          dataDomains: [
            BlueprintObject(
              id: 'data.state',
              kind: 'dataDomain',
              name: 'State',
              scope: ScopeKind.dataDomain,
              attributes: {
                'ownerRef': 'role.worker',
                'regionScope': 'regional',
                'regions': ['realm.mars'],
                'writeRegion': 'per-region',
              },
            ),
          ],
          environments: [
            BlueprintObject(
              id: 'environment.production',
              kind: 'environment',
              name: 'Production',
              scope: ScopeKind.environment,
              attributes: {'regionCount': 2},
            ),
          ],
        ),
        configuration: const [
          ConfigValue(
            path: 'data.state.ttl',
            type: 'duration',
            value: '5m',
            source: 'test',
            scope: ScopeKind.dataDomain,
            scopeRef: 'data.ghost',
          ),
        ],
      ),
    );

    expect(
      diagnostics.where((item) => item.code == 'PLACEMENT-07').single.path,
      'architecture.roles.role.worker.placements',
    );
    expect(
      diagnostics.where((item) => item.code == 'REGION-01').single.blocking,
      isTrue,
    );
    expect(
      diagnostics.where((item) => item.code == 'CONFIG-01').single.relatedIds,
      contains('data.ghost'),
    );
  });
}
