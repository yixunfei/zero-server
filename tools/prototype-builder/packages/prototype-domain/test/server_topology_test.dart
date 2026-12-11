import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  group('server vocabulary', () {
    test('exposure, restriction and logic roles keep the agreed values', () {
      expect(
        ServerExposure.values,
        [
          ServerExposure.external,
          ServerExposure.internal,
          ServerExposure.loopback
        ],
      );
      expect(ServerExposure.isValid(ServerExposure.external), isTrue);
      expect(ServerExposure.isValid('公网'), isFalse);
      expect(ServerRestriction.isRestrictive(ServerRestriction.none), isFalse);
      expect(ServerRestriction.isRestrictive(''), isFalse);
      expect(
          ServerRestriction.isRestrictive(ServerRestriction.tlsAuth), isTrue);
      expect(
          ServerLogicRole.defaultForPosition('business'), ServerLogicRole.game);
      expect(ServerLogicRole.isGameLogic(ServerLogicRole.game), isTrue);
      expect(
          ServerLogicRole.forCapability('match.queue'), ServerLogicRole.match);
      expect(ServerLogicRole.forCapability('room.own'), ServerLogicRole.battle);
      expect(ServerLogicRole.forCapability('unknown.capability'), isNull);
    });

    test('listener round trips protocol, port, exposure and restriction', () {
      const listener = ServerListener(
        kind: 'client',
        protocol: 'WebSocket',
        port: 8080,
        exposure: ServerExposure.external,
        restriction: ServerRestriction.tlsAuth,
      );
      final decoded = ServerListener.fromJson(listener.toJson());
      expect(decoded.toJson(), listener.toJson());
    });
  });

  group('server topology edges', () {
    final architecture = ArchitectureBlueprint(
      deployments: const [
        BlueprintObject(
          id: 'deployment.gateway',
          kind: 'deployment',
          name: '接入网关',
          scope: ScopeKind.deployment,
          attributes: {
            'logicRole': ServerLogicRole.gateway,
            'logicRoles': [ServerLogicRole.gateway],
          },
        ),
        BlueprintObject(
          id: 'deployment.game',
          kind: 'deployment',
          name: '游戏逻辑',
          scope: ScopeKind.deployment,
          attributes: {
            'logicRole': ServerLogicRole.game,
            'logicRoles': [ServerLogicRole.game],
          },
        ),
      ],
      roles: const [
        BlueprintObject(
          id: 'role.gateway',
          kind: 'role',
          name: '网关',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.gateway'},
        ),
        BlueprintObject(
          id: 'role.room',
          kind: 'role',
          name: '房间',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.game'},
        ),
      ],
      dataDomains: const [
        BlueprintObject(
          id: 'data.room',
          kind: 'dataDomain',
          name: '房间状态',
          scope: ScopeKind.dataDomain,
          attributes: {
            'ownerRef': 'role.room',
            'deploymentRef': 'deployment.game',
          },
        ),
      ],
      endpoints: const [
        BlueprintObject(
          id: 'endpoint.client',
          kind: 'endpoint',
          name: '客户端入口',
          scope: ScopeKind.endpoint,
          attributes: {'deploymentRef': 'deployment.gateway'},
        ),
      ],
      links: const [
        BlueprintObject(
          id: 'link.client',
          kind: 'link',
          name: '客户端接入',
          scope: ScopeKind.link,
          attributes: {
            'sourceRef': 'endpoint.client',
            'targetRef': 'role.gateway',
            'transport': 'WebSocket',
            'exposure': 'public',
          },
        ),
        BlueprintObject(
          id: 'link.game',
          kind: 'link',
          name: '网关到房间',
          scope: ScopeKind.link,
          attributes: {
            'sourceRef': 'role.gateway',
            'targetRef': 'role.room',
            'transport': 'gRPC',
            'security': 'mTLS',
          },
        ),
        BlueprintObject(
          id: 'link.data',
          kind: 'link',
          name: '房间到数据',
          scope: ScopeKind.link,
          attributes: {
            'sourceRef': 'role.room',
            'targetRef': 'data.room',
            'transport': '同进程数据访问',
          },
        ),
      ],
    );

    test('derives deployment refs and edge kinds without generator metadata',
        () {
      final edges = serverTopologyEdges(architecture);
      expect(edges.map((edge) => edge.linkRef),
          ['link.client', 'link.data', 'link.game']);
      final client = edges.firstWhere((edge) => edge.linkRef == 'link.client');
      expect(client.kind, 'client');
      expect(client.sourceDeploymentRef, isNull);
      expect(client.targetDeploymentRef, 'deployment.gateway');
      expect(client.isServerEdge, isTrue);
      final data = edges.firstWhere((edge) => edge.linkRef == 'link.data');
      expect(data.kind, 'data');
      expect(data.sourceDeploymentRef, 'deployment.game');
      expect(data.targetDeploymentRef, 'deployment.game');
      expect(data.isServerEdge, isFalse);
      final game = edges.firstWhere((edge) => edge.linkRef == 'link.game');
      expect(game.sourceDeploymentRef, 'deployment.gateway');
      expect(game.targetDeploymentRef, 'deployment.game');
      expect(game.transport, 'gRPC');
    });

    test('keeps every deployment of a multi-deployment data domain', () {
      final multi = ArchitectureBlueprint(
        deployments: const [
          BlueprintObject(
            id: 'deployment.game',
            kind: 'deployment',
            name: '游戏',
            scope: ScopeKind.deployment,
          ),
          BlueprintObject(
            id: 'deployment.backup',
            kind: 'deployment',
            name: '备区',
            scope: ScopeKind.deployment,
          ),
        ],
        roles: const [
          BlueprintObject(
            id: 'role.room',
            kind: 'role',
            name: '房间',
            scope: ScopeKind.role,
            attributes: {'deploymentRef': 'deployment.game'},
          ),
        ],
        dataDomains: const [
          BlueprintObject(
            id: 'data.room',
            kind: 'dataDomain',
            name: '房间状态',
            scope: ScopeKind.dataDomain,
            attributes: {
              'ownerRef': 'role.room',
              'deploymentRefs': ['deployment.game', 'deployment.backup'],
            },
          ),
        ],
        links: const [
          BlueprintObject(
            id: 'link.room-data',
            kind: 'link',
            name: '房间到数据',
            scope: ScopeKind.link,
            attributes: {
              'sourceRef': 'role.room',
              'targetRef': 'data.room',
              'kind': 'data',
            },
          ),
        ],
      );
      final edges = serverTopologyEdges(multi)
          .where((edge) => edge.linkRef == 'link.room-data')
          .toList(growable: false);
      expect(edges, hasLength(2));
      expect(
        edges.map((edge) => edge.targetDeploymentRef),
        containsAll(['deployment.game', 'deployment.backup']),
      );
    });

    test('role placements override the legacy deployment in link projection', () {
      final placed = ArchitectureBlueprint(
        deployments: const [
          BlueprintObject(
            id: 'deployment.old',
            kind: 'deployment',
            name: '旧部署',
            scope: ScopeKind.deployment,
          ),
          BlueprintObject(
            id: 'deployment.actual',
            kind: 'deployment',
            name: '实际部署',
            scope: ScopeKind.deployment,
          ),
        ],
        roles: const [
          BlueprintObject(
            id: 'role.room',
            kind: 'role',
            name: '房间',
            scope: ScopeKind.role,
            attributes: {'deploymentRef': 'deployment.old'},
          ),
        ],
        placements: const [
          BlueprintObject(
            id: 'placement.room',
            kind: 'rolePlacement',
            name: '实际放置',
            scope: ScopeKind.placement,
            attributes: {
              'roleRef': 'role.room',
              'deploymentRef': 'deployment.actual',
              'scopeRef': 'realm.primary',
            },
          ),
        ],
        links: const [
          BlueprintObject(
            id: 'link.room',
            kind: 'link',
            name: '到房间',
            scope: ScopeKind.link,
            attributes: {
              'sourceRef': 'role.room',
              'targetRef': 'role.room',
              'kind': 'server',
            },
          ),
        ],
      );
      final edge = serverTopologyEdges(placed).single;
      expect(edge.sourceDeploymentRef, 'deployment.actual');
      expect(edge.targetDeploymentRef, 'deployment.actual');
    });

    test('finds game logic servers by logic role, not by position label', () {
      expect(
        gameLogicDeployments(architecture).map((item) => item.id),
        ['deployment.game'],
      );
      final withoutRole = ArchitectureBlueprint(
        deployments: [
          architecture.deployments.first.copyWith(attributes: const {}),
        ],
      );
      expect(gameLogicDeployments(withoutRole), isEmpty);
    });

    test('reads listeners from deployment attributes and tolerates absence',
        () {
      final deployment = architecture.deployments.first.copyWith(
        attributes: const {
          'listeners': [
            {
              'kind': 'client',
              'protocol': 'WebSocket',
              'port': 8080,
              'exposure': '外部可达',
              'restriction': 'TLS+鉴权',
            },
          ],
        },
      );
      expect(serverListeners(deployment).single.port, 8080);
      expect(
        serverListeners(architecture.deployments.last),
        isEmpty,
      );
    });
  });
}
