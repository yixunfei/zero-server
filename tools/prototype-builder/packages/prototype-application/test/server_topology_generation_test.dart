import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const starter = ArchitectureStarterUseCase();
  final catalog = builtInCatalog();

  BlueprintDocument generate({
    ServerTopology topology = ServerTopology.gatewayLogic,
    List<ServerSlot> serverSlots = const [],
    bool includeObservability = true,
    bool includeOperations = true,
    bool includeHotUpdate = true,
  }) =>
      starter.apply(
        blueprint: const BlueprintDocument(
          project: ProjectSpec(id: 'server-topology', name: '服务器拓扑'),
        ),
        catalog: catalog,
        request: QuickStartRequest(
          archetype: GameArchetype.turnBasedRoom,
          scale: ArchitectureScale.singleRegion,
          includeIdentity: true,
          includePersistence: true,
          includeObservability: includeObservability,
          includeOperations: includeOperations,
          includeHotUpdate: includeHotUpdate,
          topology: topology,
          serverSlots: serverSlots,
        ),
      );

  BlueprintObject deployment(BlueprintDocument blueprint, String id) =>
      blueprint.architecture.deployments.firstWhere((item) => item.id == id);

  Map<String, dynamic> attributes(BlueprintDocument blueprint, String id) =>
      deployment(blueprint, id).attributes;

  List<Map<String, dynamic>> listeners(
          BlueprintDocument blueprint, String id) =>
      [
        for (final value in (attributes(blueprint, id)['listeners'] as List))
          Map<String, dynamic>.from(value as Map),
      ];

  test('publishes exposure, listeners, module servers and a link matrix', () {
    final blueprint = generate();
    final gateway = attributes(blueprint, 'deployment.gateway');
    expect(gateway['exposure'], ServerExposure.external);
    expect(gateway['externalProtocol'], 'WebSocket');
    expect(gateway['externalPort'], 8080);
    expect(gateway['restriction'], ServerRestriction.tlsAuth);
    expect(gateway['logicRole'], ServerLogicRole.gateway);
    expect(gateway['endpointRefs'], ['endpoint.client']);
    final gatewayListeners = listeners(blueprint, 'deployment.gateway');
    expect(
      gatewayListeners.map((item) => '${item['kind']}:${item['port']}'),
      containsAll(['client:8080', 'internal:10000']),
    );

    final game = attributes(blueprint, 'deployment.game');
    expect(game['exposure'], ServerExposure.internal);
    expect(game['logicRole'], ServerLogicRole.game);
    expect(game['hotUpdate'], isTrue);
    expect(
      listeners(blueprint, 'deployment.game').map((item) => item['kind']),
      ['internal'],
    );

    final admin = attributes(blueprint, 'deployment.admin');
    expect(admin['exposure'], ServerExposure.loopback);
    expect(admin['externalPort'], 8081);
    expect(admin['restriction'], ServerRestriction.localOnly);
    expect(
      listeners(blueprint, 'deployment.admin')
          .map((item) => '${item['kind']}:${item['port']}'),
      containsAll(['admin:8081', 'internal:10030']),
    );

    // 模块显式指向服务器：数据、配置、任务都不再靠角色链反推。
    for (final data in blueprint.architecture.dataDomains) {
      expect(data.attributes['deploymentRef'], isNotNull, reason: data.id);
    }
    expect(
      blueprint.architecture.dataDomains
          .firstWhere((item) => item.id == 'data.room')
          .attributes['deploymentRef'],
      'deployment.game',
    );
    expect(
      blueprint.architecture.configSets
          .firstWhere((item) => item.id == 'config.gameplay')
          .attributes['deploymentRef'],
      'deployment.game',
    );
    expect(
      blueprint.architecture.tasks
          .firstWhere((item) => item.id == 'task.room-timeout')
          .attributes['deploymentRef'],
      'deployment.game',
    );

    final hotUpdate = blueprint.architecture.tasks
        .firstWhere((item) => item.id == 'task.hot-update');
    expect(hotUpdate.attributes['targetScope'], 'all');
    expect(
      hotUpdate.attributes['targetDeploymentRefs'],
      [
        for (final item in blueprint.architecture.deployments) item.id,
      ],
    );

    // 每个消息契约都能回答“跨哪些服务器”，不需要读链路再猜。
    for (final message in blueprint.architecture.messageContracts) {
      expect(message.attributes['producerDeploymentRefs'], isNotEmpty,
          reason: message.id);
      expect(message.attributes['consumerDeploymentRefs'], isNotEmpty,
          reason: message.id);
    }

    Map<String, dynamic> link(String id) => blueprint.architecture.links
        .firstWhere((item) => item.id == id)
        .attributes;
    final client = link('link.client');
    expect(client['kind'], 'client');
    expect(client['exposure'], 'public');
    expect(client['externalClient'], isTrue);
    expect(client['targetDeploymentRef'], 'deployment.gateway');
    expect(client['transport'], 'WebSocket');
    expect(client.containsKey('sourceDeploymentRef'), isFalse);

    final gatewayToGame = link('link.game');
    expect(gatewayToGame['kind'], 'server');
    expect(gatewayToGame['sourceDeploymentRef'], 'deployment.gateway');
    expect(gatewayToGame['targetDeploymentRef'], 'deployment.game');
    expect(gatewayToGame['transport'], 'gRPC');
    expect(gatewayToGame['security'], 'mTLS');
    expect(gatewayToGame['targetPort'], 10020);

    // 同一部署内的角色链路是进程内调用，不会被写成跨进程 RPC。
    expect(link('link.match')['transport'], '同进程调用');
    expect(link('link.match')['exposure'], 'process');
    // 数据访问与外部集成不进入服务器连接矩阵。
    expect(link('link.auth-session')['kind'], 'data');
    expect(link('link.bi')['kind'], 'integration');
    expect(link('link.bi')['transport'], '外部集成');

    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    expect(
      plan.diagnostics.where(
        (item) => item.code.startsWith('SERVER-') && item.blocking,
      ),
      isEmpty,
    );
    expect(plan.blocking, isFalse);
  });

  test('admin endpoint follows its dedicated listener when co-located', () {
    final blueprint = generate(topology: ServerTopology.monolith);
    final endpoint = blueprint.architecture.endpoints
        .firstWhere((item) => item.id == 'endpoint.admin');
    final bind = endpoint.attributes['bind'] as Map;
    expect(bind['transport'], 'HTTP/1.1');
    expect(bind['port'], 8081);
    expect(endpoint.attributes['exposure'], 'loopback');
    expect(endpoint.attributes['restriction'], ServerRestriction.localOnly);

    final adminLink = blueprint.architecture.links
        .firstWhere((item) => item.id == 'link.admin');
    expect(adminLink.attributes['transport'], 'HTTP/1.1');
    expect(adminLink.attributes['exposure'], 'loopback');
    expect(adminLink.attributes['security'], ServerRestriction.localOnly);
  });

  test('keeps an explicitly invalid internal port for SERVER-15 validation',
      () {
    final blueprint = generate(
      serverSlots: const [
        ServerSlot(
          key: 'game',
          name: '世界进程',
          position: ServerPosition.business,
          transport: 'gRPC',
          security: ServerRestriction.mtls,
          internalListeners: [
            ServerListener(
              kind: 'internal',
              protocol: 'gRPC',
              port: 0,
              exposure: ServerExposure.internal,
              restriction: ServerRestriction.mtls,
            ),
          ],
        ),
      ],
    );
    final gameListeners = listeners(blueprint, 'deployment.game');
    expect(
      gameListeners
          .where(
            (item) => item['kind'] == 'internal' && item['protocol'] == 'gRPC',
          )
          .map((item) => item['port']),
      [0],
    );
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    expect(
      plan.diagnostics.where(
        (item) => item.code == 'SERVER-15' && item.blocking,
      ),
      isNotEmpty,
    );
  });

  test('internal admin uses its own listener and protocol boundary', () {
    final blueprint = generate(
      serverSlots: const [
        ServerSlot(
          key: 'admin',
          name: '内部管理',
          position: ServerPosition.management,
          exposure: ServerExposure.internal,
          restriction: ServerRestriction.mtls,
        ),
      ],
    );
    final endpoint = blueprint.architecture.endpoints
        .singleWhere((item) => item.id == 'endpoint.admin');
    final listener = listeners(blueprint, 'deployment.admin')
        .singleWhere((item) => item['kind'] == 'admin');
    expect(endpoint.attributes['exposure'], 'internal');
    expect(listener['exposure'], ServerExposure.internal);
    expect(listener['protocol'], 'HTTP/1.1');
    expect((endpoint.attributes['bind'] as Map)['port'], listener['port']);
    final protocols = {
      for (final protocol in blueprint.architecture.protocols)
        protocol.id: protocol,
    };
    expect(protocols['protocol.admin']!.refs, ['link.admin']);
    expect(protocols['protocol.admin']!.attributes['format'], 'JSON');
    final links = {
      for (final link in blueprint.architecture.links) link.id: link
    };
    expect(links['link.admin']!.attributes['protocolRef'], 'protocol.admin');
    for (final ref in protocols['protocol.internal']!.refs) {
      expect(links[ref]!.attributes['kind'], 'server', reason: ref);
    }
    for (final selection in blueprint.selections.where(
      (item) => const {'COMM.CALL', 'COMM.SECURITY', 'COMM.DISCOVERY'}
          .contains(item.optionId),
    )) {
      expect(links[selection.scopeRef]!.attributes['kind'], 'server');
    }
    final diagnostics = const PrototypeComposer()
        .compose(
          CompositionInput(blueprint: blueprint, catalog: catalog),
        )
        .diagnostics;
    expect(diagnostics.where((item) => item.blocking), isEmpty);
  });

  test('hot update covers only servers that participate', () {
    final blueprint = generate(
      serverSlots: const [
        ServerSlot(
            key: 'observability',
            name: '观测',
            position: ServerPosition.observability,
            hotUpdate: false),
      ],
    );
    final hotUpdate = blueprint.architecture.tasks
        .firstWhere((item) => item.id == 'task.hot-update');
    expect(hotUpdate.attributes['targetScope'], 'selected');
    expect(
      hotUpdate.attributes['targetDeploymentRefs'],
      isNot(contains('deployment.observability')),
    );
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    expect(plan.blocking, isFalse);
  });

  test('blocks an external server that drops its access restriction', () {
    final blueprint = generate(
      serverSlots: const [
        ServerSlot(
          key: 'gateway',
          name: '接入网关',
          position: ServerPosition.gateway,
          restriction: ServerRestriction.none,
        ),
      ],
    );
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    final blocking = plan.diagnostics
        .where((item) => item.code == 'SERVER-02' && item.blocking)
        .toList();
    expect(blocking, isNotEmpty);
    expect(plan.blocking, isTrue);
  });

  test('explicit slot edits win while missing topology nodes get defaults', () {
    final blueprint = generate(
      serverSlots: const [
        ServerSlot(
          key: 'gateway',
          name: '本机网关',
          position: ServerPosition.gateway,
          exposure: ServerExposure.loopback,
          restriction: ServerRestriction.localOnly,
        ),
      ],
    );
    final gateway = attributes(blueprint, 'deployment.gateway');
    expect(gateway['exposure'], ServerExposure.loopback);
    expect(gateway['restriction'], ServerRestriction.localOnly);
    final gatewayListener = listeners(blueprint, 'deployment.gateway')
        .firstWhere((item) => item['kind'] == 'client');
    expect(gatewayListener['exposure'], ServerExposure.loopback);
    // 没有显式提供的登录/业务节点仍按拓扑默认值生成，并保持游戏逻辑标记。
    expect(
      attributes(blueprint, 'deployment.login')['exposure'],
      ServerExposure.internal,
    );
    expect(
      attributes(blueprint, 'deployment.game')['logicRoles'],
      contains(ServerLogicRole.game),
    );
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    expect(
      plan.diagnostics.where(
        (item) => item.code.startsWith('SERVER-') && item.blocking,
      ),
      isEmpty,
    );
  });

  test('an externally reachable battle server gets its own endpoint', () {
    final blueprint = generate(
      topology: ServerTopology.custom,
      includeObservability: false,
      includeOperations: false,
      serverSlots: const [
        ServerSlot(
          key: 'gateway',
          name: '接入网关',
          position: ServerPosition.gateway,
          required: true,
        ),
        ServerSlot(
          key: 'login',
          name: '登录',
          position: ServerPosition.login,
          required: true,
        ),
        ServerSlot(
          key: 'game',
          name: '游戏逻辑',
          position: ServerPosition.business,
          required: true,
        ),
        ServerSlot(
          key: 'battle',
          name: '战斗服',
          position: ServerPosition.business,
          transport: 'KCP',
          exposure: ServerExposure.external,
          externalProtocol: 'KCP',
          externalPort: 12050,
          restriction: ServerRestriction.tlsAuth,
          logicRole: ServerLogicRole.battle,
        ),
      ],
    );
    final battle = attributes(blueprint, 'deployment.battle');
    expect(battle['exposure'], ServerExposure.external);
    expect(battle['externalPort'], 12050);
    expect(battle['logicRoles'], contains(ServerLogicRole.battle));
    final roomRole = blueprint.architecture.roles
        .firstWhere((item) => item.id == 'role.room');
    expect(roomRole.attributes['deploymentRef'], 'deployment.battle');
    expect(battle['roleRefs'], contains('role.room'));
    expect(
      blueprint.architecture.dataDomains
          .firstWhere((item) => item.id == 'data.room')
          .attributes['deploymentRef'],
      'deployment.battle',
    );
    expect(
      blueprint.architecture.roles.any((item) => item.id == 'role.battle'),
      isFalse,
      reason: '已有房间角色承担该节点职能，不应再生成空的同名角色。',
    );
    expect(
      blueprint.architecture.endpoints.any(
        (item) => item.id == 'endpoint.external.battle',
      ),
      isTrue,
    );
    final endpoint = blueprint.architecture.endpoints
        .firstWhere((item) => item.id == 'endpoint.external.battle');
    expect((endpoint.attributes['bind'] as Map)['port'], 12050);
    expect(endpoint.attributes['exposure'], 'public');

    // 入口到战斗服是服务器间调用，走战斗服的内部监听而不是外部端口。
    final link = blueprint.architecture.links
        .firstWhere((item) => item.id == 'link.game');
    expect(link.attributes['targetDeploymentRef'], 'deployment.battle');
    expect(link.attributes['transport'], 'KCP');
    expect(link.attributes['targetPort'], 10030);
  });

  test('merges declared internal listeners and ports links by protocol', () {
    final blueprint = generate(
      serverSlots: const [
        ServerSlot(
          key: 'game',
          name: '游戏逻辑',
          position: ServerPosition.business,
          transport: '自定义 RPC',
          internalListeners: [
            ServerListener(
              kind: 'internal',
              protocol: 'HTTP/REST',
              port: 8080,
              exposure: ServerExposure.internal,
              restriction: 'mTLS',
            ),
          ],
        ),
      ],
    );
    final declared = listeners(blueprint, 'deployment.game')
        .map((item) => '${item['kind']}:${item['protocol']}:${item['port']}')
        .toList();
    expect(
      declared,
      containsAll(['internal:自定义 RPC:10020', 'internal:HTTP/REST:8080']),
    );
    // 链路按目标服务器的传输协议取端口，不会落到另一条监听上。
    final gatewayToGame = blueprint.architecture.links
        .firstWhere((item) => item.id == 'link.game')
        .attributes;
    expect(gatewayToGame['transport'], '自定义 RPC');
    expect(gatewayToGame['targetPort'], 10020);
  });

  test('declared listener for the default transport replaces the derived one',
      () {
    final blueprint = generate(
      serverSlots: const [
        ServerSlot(
          key: 'login',
          name: '登录与会话',
          position: ServerPosition.login,
          transport: 'gRPC',
          internalListeners: [
            ServerListener(
              kind: 'internal',
              protocol: 'gRPC',
              port: 12011,
              exposure: ServerExposure.internal,
              restriction: 'mTLS',
            ),
          ],
        ),
      ],
    );
    final internal = listeners(blueprint, 'deployment.login')
        .where((item) => item['kind'] == 'internal')
        .map((item) => '${item['protocol']}:${item['port']}')
        .toList();
    expect(internal, ['gRPC:12011']);
    final gatewayToLogin = blueprint.architecture.links
        .firstWhere((item) => item.id == 'link.login')
        .attributes;
    expect(gatewayToLogin['transport'], 'gRPC');
    expect(gatewayToLogin['targetPort'], 12011);
  });

  test('does not borrow a port from an unrelated listener', () {
    final blueprint = generate(
      topology: ServerTopology.custom,
      includeObservability: false,
      includeOperations: false,
      serverSlots: const [
        ServerSlot(
          key: 'gateway',
          name: '接入网关',
          position: ServerPosition.gateway,
          required: true,
        ),
        ServerSlot(
          key: 'login',
          name: '登录',
          position: ServerPosition.login,
          required: true,
        ),
        ServerSlot(
          key: 'game',
          name: '游戏逻辑',
          position: ServerPosition.business,
          required: true,
          // 该节点声明自己不接受远程调用，却保留一条 HTTP 内部监听：
          // 跨部署链路不能把这条监听的端口当成它的入站端口。
          transport: '同进程调用',
          internalListeners: [
            ServerListener(
              kind: 'internal',
              protocol: 'HTTP/REST',
              port: 7000,
              exposure: ServerExposure.internal,
              restriction: 'mTLS',
            ),
          ],
        ),
      ],
    );
    final gatewayToGame = blueprint.architecture.links
        .firstWhere((item) => item.id == 'link.game')
        .attributes;
    expect(gatewayToGame['transport'], '同进程调用');
    expect(gatewayToGame.containsKey('targetPort'), isFalse);

    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    // 跨部署声明同进程调用本身是错误，如实报错而不是编一个端口继续。
    expect(
      plan.diagnostics.where(
        (item) => item.code == 'SERVER-05' && item.blocking,
      ),
      isNotEmpty,
    );
  });
}
