import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const gameDeployment = BlueprintObject(
    id: 'deployment.game',
    kind: 'deployment',
    name: '游戏逻辑',
    scope: ScopeKind.deployment,
    attributes: {
      'exposure': ServerExposure.internal,
      'logicRole': ServerLogicRole.game,
      'logicRoles': [ServerLogicRole.game],
      'hotUpdate': true,
      'listeners': [
        {
          'kind': 'internal',
          'protocol': 'gRPC',
          'port': 10000,
          'exposure': ServerExposure.internal,
          'restriction': 'mTLS',
        },
      ],
    },
  );

  BlueprintDocument document({
    List<BlueprintObject> deployments = const [gameDeployment],
    List<BlueprintObject> roles = const [],
    List<BlueprintObject> dataDomains = const [],
    List<BlueprintObject> tasks = const [],
    List<BlueprintObject> links = const [],
    List<BlueprintObject> placements = const [],
    List<BlueprintObject> messageContracts = const [],
  }) =>
      BlueprintDocument(
        project: const ProjectSpec(id: 'demo', name: 'Demo'),
        architecture: ArchitectureBlueprint(
          deployments: deployments,
          roles: roles,
          dataDomains: dataDomains,
          tasks: tasks,
          links: links,
          placements: placements,
          messageContracts: messageContracts,
        ),
      );

  List<Diagnostic> validate(BlueprintDocument blueprint) =>
      const BlueprintValidator().validate(blueprint);

  List<String> codes(BlueprintDocument blueprint, String code) => [
        for (final diagnostic in validate(blueprint))
          if (diagnostic.code == code) diagnostic.explanation,
      ];

  test('flags an externally reachable server without a usable listener', () {
    final blueprint = document(
      deployments: const [
        BlueprintObject(
          id: 'deployment.gateway',
          kind: 'deployment',
          name: '网关',
          scope: ScopeKind.deployment,
          attributes: {
            'exposure': ServerExposure.external,
            'logicRole': ServerLogicRole.gateway,
            'logicRoles': [ServerLogicRole.gateway],
            'listeners': [],
          },
        ),
      ],
    );
    expect(codes(blueprint, 'SERVER-01'), hasLength(1));
    expect(
        validate(blueprint)
            .where((item) => item.code == 'SERVER-01')
            .single
            .blocking,
        isTrue);
  });

  test('role placement scope must refer to a region, not any existing object',
      () {
    final blueprint = document(
      roles: const [
        BlueprintObject(
          id: 'role.game',
          kind: 'role',
          name: '游戏逻辑',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.game'},
        ),
      ],
      placements: const [
        BlueprintObject(
          id: 'placement.game',
          kind: 'rolePlacement',
          name: '错误作用域',
          scope: ScopeKind.placement,
          attributes: {
            'roleRef': 'role.game',
            'deploymentRef': 'deployment.game',
            'scopeRef': 'deployment.game',
          },
        ),
      ],
    );
    final found = validate(blueprint)
        .where((diagnostic) => diagnostic.code == 'PLACEMENT-02')
        .toList(growable: false);

    expect(found, hasLength(1));
    expect(found.single.blocking, isTrue);
    expect(found.single.explanation, contains('scopeRef=deployment.game'));
  });

  test('flags an external listener without access restriction', () {
    final blueprint = document(
      deployments: const [
        BlueprintObject(
          id: 'deployment.gateway',
          kind: 'deployment',
          name: '网关',
          scope: ScopeKind.deployment,
          attributes: {
            'exposure': ServerExposure.external,
            'logicRole': ServerLogicRole.gateway,
            'logicRoles': [ServerLogicRole.gateway],
            'listeners': [
              {
                'kind': 'client',
                'protocol': 'WebSocket',
                'port': 8080,
                'exposure': ServerExposure.external,
                'restriction': ServerRestriction.none,
              },
            ],
          },
        ),
      ],
    );
    expect(codes(blueprint, 'SERVER-02'), hasLength(1));
  });

  test('flags two listeners sharing one port on the same server', () {
    final blueprint = document(
      deployments: const [
        BlueprintObject(
          id: 'deployment.game',
          kind: 'deployment',
          name: '游戏逻辑',
          scope: ScopeKind.deployment,
          attributes: {
            'exposure': ServerExposure.internal,
            'logicRole': ServerLogicRole.game,
            'logicRoles': [ServerLogicRole.game],
            'listeners': [
              {
                'kind': 'internal',
                'protocol': 'gRPC',
                'port': 10000,
                'exposure': ServerExposure.internal,
                'restriction': 'mTLS',
              },
              {
                'kind': 'admin',
                'protocol': 'HTTP/1.1',
                'port': 10000,
                'exposure': ServerExposure.loopback,
                'restriction': ServerRestriction.localOnly,
              },
            ],
          },
        ),
      ],
    );
    expect(codes(blueprint, 'SERVER-03'), hasLength(1));
  });

  test('flags same-kind listeners sharing one port on the same server', () {
    final blueprint = document(
      deployments: const [
        BlueprintObject(
          id: 'deployment.game',
          kind: 'deployment',
          name: '游戏逻辑',
          scope: ScopeKind.deployment,
          attributes: {
            'exposure': ServerExposure.internal,
            'logicRole': ServerLogicRole.game,
            'logicRoles': [ServerLogicRole.game],
            'listeners': [
              {
                'kind': 'internal',
                'protocol': 'gRPC',
                'port': 10000,
                'exposure': ServerExposure.internal,
                'restriction': 'mTLS',
              },
              {
                'kind': 'internal',
                'protocol': 'HTTP/REST',
                'port': 10000,
                'exposure': ServerExposure.internal,
                'restriction': 'mTLS',
              },
            ],
          },
        ),
      ],
    );
    final found = validate(blueprint)
        .where((item) => item.code == 'SERVER-03')
        .toList(growable: false);
    expect(found, hasLength(1));
    expect(found.single.blocking, isTrue);
    // 冲突说明必须指出两条监听，而不是只说“两个同类监听”。
    expect(found.single.explanation, contains('内部 gRPC:10000'));
    expect(found.single.explanation, contains('内部 HTTP/REST:10000'));
  });

  test('flags a module referencing a server that does not exist', () {
    final blueprint = document(
      dataDomains: const [
        BlueprintObject(
          id: 'data.room',
          kind: 'dataDomain',
          name: '房间状态',
          scope: ScopeKind.dataDomain,
          attributes: {
            'ownerRef': 'role.room',
            'deploymentRef': 'deployment.ghost',
          },
        ),
      ],
    );
    expect(codes(blueprint, 'SERVER-04'), hasLength(1));
  });

  test('flags a cross-process transport between endpoints on one server', () {
    final blueprint = document(
      roles: const [
        BlueprintObject(
          id: 'role.a',
          kind: 'role',
          name: 'A',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.game'},
        ),
        BlueprintObject(
          id: 'role.b',
          kind: 'role',
          name: 'B',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.game'},
        ),
      ],
      links: const [
        BlueprintObject(
          id: 'link.ab',
          kind: 'link',
          name: 'A 到 B',
          scope: ScopeKind.link,
          attributes: {
            'sourceRef': 'role.a',
            'targetRef': 'role.b',
            'sourceDeploymentRef': 'deployment.game',
            'targetDeploymentRef': 'deployment.game',
            'kind': 'server',
            'transport': 'gRPC',
            'security': 'mTLS',
          },
        ),
      ],
    );
    expect(codes(blueprint, 'SERVER-05'), hasLength(1));
  });

  test('reports a persistent data boundary that has no server endpoint', () {
    final blueprint = document(
      deployments: const [
        gameDeployment,
        BlueprintObject(
          id: 'deployment.data',
          kind: 'deployment',
          name: '数据',
          scope: ScopeKind.deployment,
        ),
      ],
      dataDomains: const [
        BlueprintObject(
          id: 'data.account',
          kind: 'dataDomain',
          name: '账号',
          scope: ScopeKind.dataDomain,
          attributes: {
            'ownerRef': 'role.auth',
            'store': 'PostgreSQL',
          },
        ),
      ],
    );
    final diagnostics = validate(blueprint)
        .where((item) => item.code == 'DATA-01')
        .toList(growable: false);
    expect(diagnostics, hasLength(1));
    expect(diagnostics.single.blocking, isFalse);
    expect(diagnostics.single.explanation, contains('数据服务端点'));
  });

  test('flags a hot update claiming all servers while skipping one', () {
    final blueprint = document(
      deployments: const [
        gameDeployment,
        BlueprintObject(
          id: 'deployment.observability',
          kind: 'deployment',
          name: '观测',
          scope: ScopeKind.deployment,
          attributes: {
            'exposure': ServerExposure.internal,
            'logicRole': ServerLogicRole.observability,
            'logicRoles': [ServerLogicRole.observability],
            'hotUpdate': false,
          },
        ),
      ],
      tasks: const [
        BlueprintObject(
          id: 'task.hot-update',
          kind: 'task',
          name: '热更',
          scope: ScopeKind.task,
          attributes: {
            'ownerRef': 'role.admin',
            'executionDomainRef': 'execution.admin',
            'targetScope': 'all',
            'targetDeploymentRefs': ['deployment.game'],
          },
        ),
      ],
    );
    final explanations = codes(blueprint, 'SERVER-06');
    expect(explanations, hasLength(1));
    expect(explanations.single, contains('未覆盖可热更服务器'));
    expect(explanations.single, contains('deployment.observability'));
  });

  test('flags a selected hot update target that opted out', () {
    final blueprint = document(
      deployments: const [
        gameDeployment,
        BlueprintObject(
          id: 'deployment.observability',
          kind: 'deployment',
          name: '观测',
          scope: ScopeKind.deployment,
          attributes: {
            'exposure': ServerExposure.internal,
            'logicRole': ServerLogicRole.observability,
            'logicRoles': [ServerLogicRole.observability],
            'hotUpdate': false,
          },
        ),
      ],
      tasks: const [
        BlueprintObject(
          id: 'task.hot-update',
          kind: 'task',
          name: '热更',
          scope: ScopeKind.task,
          attributes: {
            'ownerRef': 'role.admin',
            'executionDomainRef': 'execution.admin',
            'targetScope': 'selected',
            'targetDeploymentRefs': [
              'deployment.game',
              'deployment.observability',
            ],
          },
        ),
      ],
    );
    final explanations = codes(blueprint, 'SERVER-06');
    expect(explanations, hasLength(1));
    expect(explanations.single, contains('未开启热更'));
  });

  test('reports a topology without a game logic server as a gap', () {
    final blueprint = document(
      deployments: const [
        BlueprintObject(
          id: 'deployment.observability',
          kind: 'deployment',
          name: '观测',
          scope: ScopeKind.deployment,
          attributes: {
            'exposure': ServerExposure.internal,
            'logicRole': ServerLogicRole.observability,
            'logicRoles': [ServerLogicRole.observability],
          },
        ),
      ],
    );
    final found =
        validate(blueprint).where((item) => item.code == 'SERVER-07').toList();
    expect(found, hasLength(1));
    expect(found.single.blocking, isFalse);
  });

  test('reports a server link without transport as a gap', () {
    final blueprint = document(
      links: const [
        BlueprintObject(
          id: 'link.ab',
          kind: 'link',
          name: 'A 到 B',
          scope: ScopeKind.link,
          attributes: {
            'sourceRef': 'role.a',
            'targetRef': 'role.b',
            'kind': 'server',
          },
        ),
      ],
    );
    final found =
        validate(blueprint).where((item) => item.code == 'SERVER-08').toList();
    expect(found, hasLength(1));
    expect(found.single.blocking, isFalse);
  });

  test('reports a server without a declared logic role as a gap', () {
    final blueprint = document(
      deployments: const [
        BlueprintObject(
          id: 'deployment.gateway',
          kind: 'deployment',
          name: '网关',
          scope: ScopeKind.deployment,
          attributes: {
            'exposure': ServerExposure.loopback,
            'listeners': [],
          },
        ),
      ],
    );
    final found =
        validate(blueprint).where((item) => item.code == 'SERVER-09').toList();
    expect(found, hasLength(1));
    expect(found.single.blocking, isFalse);
  });

  test('reports an exposed server with no duties as a gap', () {
    final blueprint = document(
      deployments: const [
        BlueprintObject(
          id: 'deployment.gateway',
          kind: 'deployment',
          name: '空网关',
          scope: ScopeKind.deployment,
          attributes: {
            'exposure': ServerExposure.external,
            'logicRole': ServerLogicRole.gateway,
            'logicRoles': [ServerLogicRole.gateway],
            'emptyDeployment': true,
            'listeners': [
              {
                'kind': 'client',
                'protocol': 'WebSocket',
                'port': 8080,
                'exposure': ServerExposure.external,
                'restriction': ServerRestriction.tlsAuth,
              },
            ],
          },
        ),
      ],
    );
    final found =
        validate(blueprint).where((item) => item.code == 'SERVER-10').toList();
    expect(found, hasLength(1));
    expect(found.single.blocking, isFalse);
  });

  test('accepts a complete server configuration without server diagnostics',
      () {
    final blueprint = document(
      roles: const [
        BlueprintObject(
          id: 'role.gateway',
          kind: 'role',
          name: '网关',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.gateway'},
        ),
        BlueprintObject(
          id: 'role.game',
          kind: 'role',
          name: '游戏逻辑',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.game'},
        ),
      ],
      deployments: const [
        BlueprintObject(
          id: 'deployment.gateway',
          kind: 'deployment',
          name: '网关',
          scope: ScopeKind.deployment,
          attributes: {
            'exposure': ServerExposure.external,
            'logicRole': ServerLogicRole.gateway,
            'logicRoles': [ServerLogicRole.gateway],
            'hotUpdate': true,
            'listeners': [
              {
                'kind': 'client',
                'protocol': 'WebSocket',
                'port': 8080,
                'exposure': ServerExposure.external,
                'restriction': ServerRestriction.tlsAuth,
              },
            ],
          },
        ),
        gameDeployment,
      ],
      links: const [
        BlueprintObject(
          id: 'link.game',
          kind: 'link',
          name: '网关到游戏',
          scope: ScopeKind.link,
          attributes: {
            'sourceRef': 'role.gateway',
            'targetRef': 'role.game',
            'sourceDeploymentRef': 'deployment.gateway',
            'targetDeploymentRef': 'deployment.game',
            'kind': 'server',
            'transport': 'gRPC',
            'security': 'mTLS',
          },
        ),
      ],
    );
    final serverDiagnostics = validate(blueprint)
        .where((item) => item.code.startsWith('SERVER-'))
        .toList();
    expect(serverDiagnostics, isEmpty);
  });

  test('two links to one server can use different declared protocols', () {
    final blueprint = document(
      roles: const [
        BlueprintObject(
          id: 'role.gateway',
          kind: 'role',
          name: '网关',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.gateway'},
        ),
        BlueprintObject(
          id: 'role.center',
          kind: 'role',
          name: '中心',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.center'},
        ),
        BlueprintObject(
          id: 'role.game',
          kind: 'role',
          name: '游戏逻辑',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.game'},
        ),
      ],
      deployments: const [
        BlueprintObject(
          id: 'deployment.gateway',
          kind: 'deployment',
          name: '网关',
          scope: ScopeKind.deployment,
          attributes: {
            'exposure': ServerExposure.internal,
            'logicRole': ServerLogicRole.gateway,
            'logicRoles': [ServerLogicRole.gateway],
            'listeners': [],
          },
        ),
        BlueprintObject(
          id: 'deployment.center',
          kind: 'deployment',
          name: '中心',
          scope: ScopeKind.deployment,
          attributes: {
            'exposure': ServerExposure.internal,
            'logicRole': ServerLogicRole.center,
            'logicRoles': [ServerLogicRole.center],
            'listeners': [],
          },
        ),
        BlueprintObject(
          id: 'deployment.game',
          kind: 'deployment',
          name: '游戏逻辑',
          scope: ScopeKind.deployment,
          attributes: {
            'exposure': ServerExposure.internal,
            'logicRole': ServerLogicRole.game,
            'logicRoles': [ServerLogicRole.game],
            'listeners': [
              {
                'kind': 'internal',
                'protocol': 'gRPC',
                'port': 10020,
                'exposure': ServerExposure.internal,
                'restriction': 'mTLS',
              },
              {
                'kind': 'internal',
                'protocol': 'HTTP/REST',
                'port': 8080,
                'exposure': ServerExposure.internal,
                'restriction': 'mTLS',
              },
            ],
          },
        ),
      ],
      links: const [
        BlueprintObject(
          id: 'link.gateway-game',
          kind: 'link',
          name: '网关到游戏',
          scope: ScopeKind.link,
          attributes: {
            'sourceRef': 'role.gateway',
            'targetRef': 'role.game',
            'sourceDeploymentRef': 'deployment.gateway',
            'targetDeploymentRef': 'deployment.game',
            'kind': 'server',
            'transport': 'HTTP/REST',
            'security': 'mTLS',
            'targetPort': 8080,
          },
        ),
        BlueprintObject(
          id: 'link.center-game',
          kind: 'link',
          name: '中心到游戏',
          scope: ScopeKind.link,
          attributes: {
            'sourceRef': 'role.center',
            'targetRef': 'role.game',
            'sourceDeploymentRef': 'deployment.center',
            'targetDeploymentRef': 'deployment.game',
            'kind': 'server',
            'transport': 'gRPC',
            'security': 'mTLS',
            'targetPort': 10020,
          },
        ),
      ],
    );
    final serverDiagnostics = validate(blueprint)
        .where((item) => item.code.startsWith('SERVER-'))
        .toList();
    expect(serverDiagnostics, isEmpty);
  });

  test('flags duplicate internal protocols and a link port off the listener',
      () {
    final blueprint = document(
      roles: const [
        BlueprintObject(
          id: 'role.gateway',
          kind: 'role',
          name: '网关',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.gateway'},
        ),
        BlueprintObject(
          id: 'role.game',
          kind: 'role',
          name: '游戏逻辑',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.game'},
        ),
      ],
      deployments: const [
        BlueprintObject(
          id: 'deployment.gateway',
          kind: 'deployment',
          name: '网关',
          scope: ScopeKind.deployment,
          attributes: {
            'exposure': ServerExposure.internal,
            'logicRole': ServerLogicRole.gateway,
            'logicRoles': [ServerLogicRole.gateway],
            'listeners': [],
          },
        ),
        BlueprintObject(
          id: 'deployment.game',
          kind: 'deployment',
          name: '游戏逻辑',
          scope: ScopeKind.deployment,
          attributes: {
            'exposure': ServerExposure.internal,
            'logicRole': ServerLogicRole.game,
            'logicRoles': [ServerLogicRole.game],
            'listeners': [
              {
                'kind': 'internal',
                'protocol': 'HTTP/REST',
                'port': 7000,
                'exposure': ServerExposure.internal,
                'restriction': 'mTLS',
              },
              {
                'kind': 'internal',
                'protocol': 'HTTP/REST',
                'port': 7001,
                'exposure': ServerExposure.internal,
                'restriction': 'mTLS',
              },
            ],
          },
        ),
      ],
      links: const [
        BlueprintObject(
          id: 'link.game',
          kind: 'link',
          name: '网关到游戏',
          scope: ScopeKind.link,
          attributes: {
            'sourceRef': 'role.gateway',
            'targetRef': 'role.game',
            'sourceDeploymentRef': 'deployment.gateway',
            'targetDeploymentRef': 'deployment.game',
            'kind': 'server',
            'transport': 'HTTP/REST',
            'security': 'mTLS',
            'targetPort': 7001,
          },
        ),
      ],
    );
    expect(codes(blueprint, 'SERVER-11'), hasLength(1));
    expect(codes(blueprint, 'SERVER-12'), isEmpty);
    final portBluePrint = document(
      roles: blueprint.architecture.roles,
      deployments: [
        blueprint.architecture.deployments.first,
        BlueprintObject(
          id: 'deployment.game',
          kind: 'deployment',
          name: '游戏逻辑',
          scope: ScopeKind.deployment,
          attributes: {
            'exposure': ServerExposure.internal,
            'logicRole': ServerLogicRole.game,
            'logicRoles': const [ServerLogicRole.game],
            'listeners': const [
              {
                'kind': 'internal',
                'protocol': 'HTTP/REST',
                'port': 7000,
                'exposure': ServerExposure.internal,
                'restriction': 'mTLS',
              },
            ],
          },
        ),
      ],
      links: const [
        BlueprintObject(
          id: 'link.game',
          kind: 'link',
          name: '网关到游戏',
          scope: ScopeKind.link,
          attributes: {
            'sourceRef': 'role.gateway',
            'targetRef': 'role.game',
            'sourceDeploymentRef': 'deployment.gateway',
            'targetDeploymentRef': 'deployment.game',
            'kind': 'server',
            'transport': 'HTTP/REST',
            'security': 'mTLS',
            'targetPort': 7009,
          },
        ),
      ],
    );
    expect(codes(portBluePrint, 'SERVER-12'), hasLength(1));
  });

  test('flags a link whose protocol matches several listeners without a port',
      () {
    const gateway = BlueprintObject(
      id: 'deployment.gateway',
      kind: 'deployment',
      name: '网关',
      scope: ScopeKind.deployment,
      attributes: {
        'exposure': ServerExposure.internal,
        'logicRole': ServerLogicRole.gateway,
        'logicRoles': [ServerLogicRole.gateway],
        'listeners': [],
      },
    );
    const game = BlueprintObject(
      id: 'deployment.game',
      kind: 'deployment',
      name: '游戏逻辑',
      scope: ScopeKind.deployment,
      attributes: {
        'exposure': ServerExposure.internal,
        'logicRole': ServerLogicRole.game,
        'logicRoles': [ServerLogicRole.game],
        'listeners': [
          {
            'kind': 'internal',
            'protocol': 'HTTP/REST',
            'port': 7000,
            'exposure': ServerExposure.internal,
            'restriction': 'mTLS',
          },
          {
            'kind': 'internal',
            'protocol': 'HTTP/REST',
            'port': 7001,
            'exposure': ServerExposure.internal,
            'restriction': 'mTLS',
          },
        ],
      },
    );

    BlueprintDocument withPort(int? port) => document(
          deployments: const [gateway, game],
          links: [
            BlueprintObject(
              id: 'link.game',
              kind: 'link',
              name: '网关到游戏',
              scope: ScopeKind.link,
              attributes: {
                'sourceRef': 'role.gateway',
                'targetRef': 'role.game',
                'sourceDeploymentRef': 'deployment.gateway',
                'targetDeploymentRef': 'deployment.game',
                'kind': 'server',
                'transport': 'HTTP/REST',
                'security': 'mTLS',
                if (port != null) 'targetPort': port,
              },
            ),
          ],
        );

    // 协议对上两条监听、链路没写端口：连接位置不确定。
    expect(codes(withPort(null), 'SERVER-13'), hasLength(1));
    expect(codes(withPort(null), 'SERVER-12'), isEmpty);
    // 指定其中一条监听的端口即可消解。
    expect(codes(withPort(7001), 'SERVER-13'), isEmpty);
    // 指定了不在该协议监听里的端口同样不确定。
    expect(codes(withPort(7009), 'SERVER-13'), hasLength(1));
    // 服务器级仍提示“同协议多监听”，即使链路已各自指定端口。
    expect(codes(withPort(7001), 'SERVER-11'), hasLength(1));
  });

  test('flags a non-positive listener port instead of treating it as usable',
      () {
    final blueprint = document(
      deployments: const [
        BlueprintObject(
          id: 'deployment.game',
          kind: 'deployment',
          name: '游戏逻辑',
          scope: ScopeKind.deployment,
          attributes: {
            'exposure': ServerExposure.internal,
            'logicRole': ServerLogicRole.game,
            'logicRoles': [ServerLogicRole.game],
            'listeners': [
              {
                'kind': 'internal',
                'protocol': 'gRPC',
                'port': 0,
                'exposure': ServerExposure.internal,
                'restriction': 'mTLS',
              },
            ],
          },
        ),
      ],
    );
    final found = validate(blueprint)
        .where((item) => item.code == 'SERVER-15')
        .toList(growable: false);
    expect(found, hasLength(1));
    expect(found.single.blocking, isTrue);
  });

  test('flags message deployment refs that do not match role placements', () {
    final blueprint = document(
      deployments: const [
        BlueprintObject(
          id: 'deployment.game',
          kind: 'deployment',
          name: '游戏逻辑',
          scope: ScopeKind.deployment,
          attributes: {'listeners': const []},
        ),
        BlueprintObject(
          id: 'deployment.gateway',
          kind: 'deployment',
          name: '网关',
          scope: ScopeKind.deployment,
          attributes: {'listeners': const []},
        ),
      ],
      roles: const [
        BlueprintObject(
          id: 'role.game',
          kind: 'role',
          name: '游戏逻辑',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.game'},
        ),
        BlueprintObject(
          id: 'role.gateway',
          kind: 'role',
          name: '网关',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.gateway'},
        ),
      ],
      messageContracts: const [
        BlueprintObject(
          id: 'message.game-state',
          kind: 'messageContract',
          name: '游戏状态变化',
          scope: ScopeKind.message,
          attributes: {
            'producers': ['role.game'],
            'consumers': ['role.gateway'],
            'producerDeploymentRefs': ['deployment.gateway'],
            'consumerDeploymentRefs': ['deployment.gateway'],
          },
        ),
      ],
    );
    expect(codes(blueprint, 'SERVER-14'), hasLength(1));
  });

  test('accepts one role placed on multiple deployments', () {
    final blueprint = document(
      deployments: const [
        BlueprintObject(
          id: 'deployment.game',
          kind: 'deployment',
          name: '游戏逻辑',
          scope: ScopeKind.deployment,
          attributes: {'listeners': const []},
        ),
        BlueprintObject(
          id: 'deployment.worker',
          kind: 'deployment',
          name: '后台任务',
          scope: ScopeKind.deployment,
          attributes: {'listeners': const []},
        ),
      ],
      roles: const [
        BlueprintObject(
          id: 'role.game',
          kind: 'role',
          name: '游戏逻辑',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.game'},
        ),
      ],
      placements: const [
        BlueprintObject(
          id: 'placement.game',
          kind: 'rolePlacement',
          name: '游戏部署',
          scope: ScopeKind.placement,
          attributes: {
            'roleRef': 'role.game',
            'deploymentRef': 'deployment.game',
            'scopeRef': 'role.game',
            'active': false,
            'stateOwnerMode': 'passive',
          },
        ),
        BlueprintObject(
          id: 'placement.worker',
          kind: 'rolePlacement',
          name: '任务部署',
          scope: ScopeKind.placement,
          attributes: {
            'roleRef': 'role.game',
            'deploymentRef': 'deployment.worker',
            'scopeRef': 'role.game',
            'active': false,
            'stateOwnerMode': 'passive',
          },
        ),
      ],
      messageContracts: const [
        BlueprintObject(
          id: 'message.game-state',
          kind: 'messageContract',
          name: '游戏状态变化',
          scope: ScopeKind.message,
          attributes: {
            'producers': ['role.game'],
            'producerDeploymentRefs': [
              'deployment.game',
              'deployment.worker',
            ],
          },
        ),
      ],
    );
    expect(codes(blueprint, 'PLACEMENT-04'), isEmpty);
    expect(codes(blueprint, 'SERVER-14'), isEmpty);
  });

  test('flags a server link whose explicit endpoint deployment is unrelated',
      () {
    final blueprint = document(
      deployments: const [
        BlueprintObject(
          id: 'deployment.game',
          kind: 'deployment',
          name: '游戏逻辑',
          scope: ScopeKind.deployment,
          attributes: {'listeners': const []},
        ),
        BlueprintObject(
          id: 'deployment.gateway',
          kind: 'deployment',
          name: '网关',
          scope: ScopeKind.deployment,
          attributes: {'listeners': const []},
        ),
      ],
      roles: const [
        BlueprintObject(
          id: 'role.game',
          kind: 'role',
          name: '游戏逻辑',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.game'},
        ),
        BlueprintObject(
          id: 'role.gateway',
          kind: 'role',
          name: '网关',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.gateway'},
        ),
      ],
      links: const [
        BlueprintObject(
          id: 'link.bad-endpoint',
          kind: 'link',
          name: '错误链路',
          scope: ScopeKind.link,
          attributes: {
            'sourceRef': 'role.gateway',
            'targetRef': 'role.game',
            'sourceDeploymentRef': 'deployment.game',
            'targetDeploymentRef': 'deployment.gateway',
            'kind': 'server',
            'transport': 'gRPC',
            'security': 'mTLS',
          },
        ),
      ],
    );
    expect(codes(blueprint, 'SERVER-16'), hasLength(2));
  });
}
