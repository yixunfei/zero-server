import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

ArchitectureBlueprint _architecture() => const ArchitectureBlueprint(
      deployments: [
        BlueprintObject(
          id: 'deployment.gateway',
          kind: 'deployment',
          name: '接入网关',
          scope: ScopeKind.deployment,
        ),
        BlueprintObject(
          id: 'deployment.game',
          kind: 'deployment',
          name: '游戏逻辑',
          scope: ScopeKind.deployment,
        ),
        BlueprintObject(
          id: 'deployment.admin',
          kind: 'deployment',
          name: 'GM 管理',
          scope: ScopeKind.deployment,
        ),
      ],
      roles: [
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
          name: '房间',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.game'},
        ),
        BlueprintObject(
          id: 'role.admin',
          kind: 'role',
          name: '管理',
          scope: ScopeKind.role,
          attributes: {'deploymentRef': 'deployment.admin'},
        ),
        BlueprintObject(
          id: 'role.audit',
          kind: 'role',
          name: '审计',
          scope: ScopeKind.role,
        ),
      ],
      placements: [
        BlueprintObject(
          id: 'placement.game.realm',
          kind: 'placement',
          name: '房间主区放置',
          scope: ScopeKind.placement,
          attributes: {
            'roleRef': 'role.game',
            'deploymentRef': 'deployment.game',
            'scopeRef': 'realm.primary',
          },
        ),
        BlueprintObject(
          id: 'placement.game.secondary',
          kind: 'placement',
          name: '房间备区放置',
          scope: ScopeKind.placement,
          attributes: {
            'roleRef': 'role.game',
            'deploymentRef': 'deployment.game',
            'scopeRef': 'realm.secondary',
          },
        ),
      ],
      dataDomains: [
        BlueprintObject(
          id: 'data.room',
          kind: 'dataDomain',
          name: '房间状态',
          scope: ScopeKind.dataDomain,
          attributes: {
            'ownerRef': 'role.game',
            'deploymentRef': 'deployment.game',
            'deploymentRefs': ['deployment.game'],
            'regionScope': 'regional',
            'writeRegion': 'per-region',
            'store': 'PostgreSQL',
          },
        ),
        BlueprintObject(
          id: 'data.audit',
          kind: 'dataDomain',
          name: '审计记录',
          scope: ScopeKind.dataDomain,
          attributes: {
            'ownerRef': 'role.admin',
            'deploymentRef': 'deployment.admin',
            'deploymentRefs': ['deployment.admin'],
            'regionScope': 'global',
            'store': 'PostgreSQL',
          },
        ),
      ],
      configSets: [
        BlueprintObject(
          id: 'config.room',
          kind: 'configSet',
          name: '房间配置',
          scope: ScopeKind.configSet,
          attributes: {
            'ownerRef': 'role.game',
            'deploymentRef': 'deployment.game',
            'publish': '配置包原子',
            'format': '多行头',
          },
        ),
      ],
      tasks: [
        BlueprintObject(
          id: 'task.hot-update',
          kind: 'task',
          name: '热更发布任务',
          scope: ScopeKind.task,
          attributes: {
            'ownerRef': 'role.admin',
            'deploymentRef': 'deployment.admin',
            'intervalMs': 60000,
            'targetDeploymentRefs': [
              'deployment.game',
              'deployment.admin',
            ],
          },
        ),
      ],
      messageContracts: [
        BlueprintObject(
          id: 'message.roomUpdates',
          kind: 'messageContract',
          name: '房间状态更新',
          scope: ScopeKind.message,
          attributes: {
            'ownerRef': 'role.game',
            'producers': ['role.game'],
            'consumers': ['role.gateway'],
            'producerDeploymentRefs': ['deployment.game'],
            'consumerDeploymentRefs': ['deployment.gateway'],
            'linkRefs': ['link.message'],
            'semantic': 'event',
            'delivery': 'at-least-once',
          },
        ),
        BlueprintObject(
          id: 'message.local',
          kind: 'messageContract',
          name: '本地快照',
          scope: ScopeKind.message,
          attributes: {
            'ownerRef': 'role.game',
            'producers': ['role.game'],
            'consumers': ['role.game'],
            'producerDeploymentRefs': ['deployment.game'],
            'consumerDeploymentRefs': ['deployment.game'],
            'semantic': 'event',
            'delivery': 'at-most-once',
          },
        ),
        BlueprintObject(
          id: 'message.unbound',
          kind: 'messageContract',
          name: '未绑定消息',
          scope: ScopeKind.message,
          attributes: {
            'ownerRef': 'role.gateway',
            'producers': ['role.gateway'],
            'consumers': ['role.admin'],
            'semantic': 'command',
            'delivery': 'at-least-once',
          },
        ),
      ],
      links: [
        BlueprintObject(
          id: 'link.client',
          kind: 'link',
          name: '客户端接入',
          scope: ScopeKind.link,
          attributes: {
            'sourceRef': 'endpoint.client',
            'targetRef': 'role.gateway',
            'transport': 'WebSocket',
          },
        ),
        BlueprintObject(
          id: 'link.call',
          kind: 'link',
          name: '网关到房间',
          scope: ScopeKind.link,
          attributes: {
            'sourceRef': 'role.gateway',
            'targetRef': 'role.game',
            'ownerRef': 'role.game',
            'transport': 'gRPC',
            'security': 'mTLS',
            'targetPort': 10010,
          },
        ),
        BlueprintObject(
          id: 'link.message',
          kind: 'link',
          name: '房间到网关',
          scope: ScopeKind.link,
          attributes: {
            'sourceRef': 'role.game',
            'targetRef': 'role.gateway',
            'ownerRef': 'role.game',
            'transport': 'Kafka',
          },
        ),
        BlueprintObject(
          id: 'link.data',
          kind: 'link',
          name: '房间到审计数据',
          scope: ScopeKind.link,
          attributes: {
            'sourceRef': 'role.game',
            'targetRef': 'data.audit',
            'ownerRef': 'role.game',
            'transport': '同进程数据访问',
          },
        ),
        BlueprintObject(
          id: 'link.integration',
          kind: 'link',
          name: '业务到 BI',
          scope: ScopeKind.link,
          attributes: {
            'sourceRef': 'role.game',
            'targetRef': 'integration.bi',
          },
        ),
      ],
      integrations: [
        BlueprintObject(
          id: 'integration.bi',
          kind: 'integration',
          name: 'BI 事件出口',
          scope: ScopeKind.link,
        ),
      ],
    );

void main() {
  group('server module groups', () {
    test('groups every deployment and keeps unassigned objects explicit', () {
      final groups = serverModuleGroups(_architecture());
      expect(groups.map((group) => group.name), [
        '接入网关',
        '游戏逻辑',
        'GM 管理',
        '未归属模块',
      ]);
      expect(groups.every((group) => group.isAssigned), isFalse);
      expect(groups.last.isAssigned, isFalse);
      expect(
        groups.last.components.map((component) => component.objectRef),
        ['role.audit'],
      );
      expect(groups.last.components.single.detail, contains('SERVER-04'));
    });

    test('role placements remain one component per deployment', () {
      final game = serverModuleGroups(_architecture())
          .firstWhere((group) => group.deploymentRef == 'deployment.game');
      final role = game.components.firstWhere(
        (component) => component.objectRef == 'role.game',
      );
      expect(role.kind, ServerModuleKind.role);
      expect(role.detail, contains('realm.primary'));
      expect(role.detail, contains('realm.secondary'));
      expect(
        game.components
            .where((component) => component.objectRef == 'role.game')
            .length,
        1,
      );
    });

    test('data, config, task and message components land on their deployments',
        () {
      final groups = serverModuleGroups(_architecture());
      final game = groups.firstWhere(
        (group) => group.deploymentRef == 'deployment.game',
      );
      final admin = groups.firstWhere(
        (group) => group.deploymentRef == 'deployment.admin',
      );
      expect(
        game.components.map((component) => component.objectRef),
        containsAll([
          'data.room',
          'config.room',
          'message.roomUpdates',
          'message.local',
        ]),
      );
      expect(
        admin.components.map((component) => component.objectRef),
        containsAll(['data.audit', 'task.hot-update', 'message.unbound']),
      );
      final roomUpdates = game.components.firstWhere(
        (component) =>
            component.objectRef == 'message.roomUpdates' &&
            component.direction == 'produce',
      );
      expect(roomUpdates.directionLabel, '产出');
      final consumed = groups
          .firstWhere((group) => group.deploymentRef == 'deployment.gateway')
          .components
          .firstWhere(
            (component) =>
                component.objectRef == 'message.roomUpdates' &&
                component.direction == 'consume',
          );
      expect(consumed.directionLabel, '消费');
      expect(
        game.components
            .where((component) => component.objectRef == 'message.local')
            .length,
        2,
      );
    });

    test('invalid placements do not fall back to the role deployment', () {
      const architecture = ArchitectureBlueprint(
        deployments: [
          BlueprintObject(
            id: 'deployment.game',
            kind: 'deployment',
            name: '游戏逻辑',
            scope: ScopeKind.deployment,
          ),
        ],
        roles: [
          BlueprintObject(
            id: 'role.room',
            kind: 'role',
            name: '房间',
            scope: ScopeKind.role,
            attributes: {'deploymentRef': 'deployment.game'},
          ),
        ],
        placements: [
          BlueprintObject(
            id: 'placement.bad',
            kind: 'placement',
            name: '坏放置',
            scope: ScopeKind.placement,
            attributes: {
              'roleRef': 'role.room',
              'deploymentRef': 'deployment.missing',
            },
          ),
        ],
      );
      final groups = serverModuleGroups(architecture);
      expect(groups.first.components, isEmpty);
      expect(groups.last.name, '未归属模块');
      expect(groups.last.components.single.objectRef, 'role.room');
    });

    test('projects a multi-deployment role and owned modules to every server',
        () {
      const architecture = ArchitectureBlueprint(
        deployments: [
          BlueprintObject(
            id: 'deployment.game-a',
            kind: 'deployment',
            name: '游戏 A',
            scope: ScopeKind.deployment,
          ),
          BlueprintObject(
            id: 'deployment.game-b',
            kind: 'deployment',
            name: '游戏 B',
            scope: ScopeKind.deployment,
          ),
          BlueprintObject(
            id: 'deployment.gateway',
            kind: 'deployment',
            name: '网关',
            scope: ScopeKind.deployment,
          ),
        ],
        roles: [
          BlueprintObject(
            id: 'role.game',
            kind: 'role',
            name: '游戏逻辑',
            scope: ScopeKind.role,
            attributes: {'deploymentRef': 'deployment.game-a'},
          ),
          BlueprintObject(
            id: 'role.gateway',
            kind: 'role',
            name: '网关',
            scope: ScopeKind.role,
            attributes: {'deploymentRef': 'deployment.gateway'},
          ),
        ],
        placements: [
          BlueprintObject(
            id: 'placement.game-a',
            kind: 'rolePlacement',
            name: '部署 A',
            scope: ScopeKind.placement,
            attributes: {
              'roleRef': 'role.game',
              'deploymentRef': 'deployment.game-a',
              'scopeRef': 'realm.a',
              'active': false,
              'stateOwnerMode': 'passive',
            },
          ),
          BlueprintObject(
            id: 'placement.game-b',
            kind: 'rolePlacement',
            name: '部署 B',
            scope: ScopeKind.placement,
            attributes: {
              'roleRef': 'role.game',
              'deploymentRef': 'deployment.game-b',
              'scopeRef': 'realm.b',
              'active': false,
              'stateOwnerMode': 'passive',
            },
          ),
        ],
        dataDomains: [
          BlueprintObject(
            id: 'data.game',
            kind: 'dataDomain',
            name: '游戏状态',
            scope: ScopeKind.dataDomain,
            attributes: {'ownerRef': 'role.game'},
          ),
        ],
        configSets: [
          BlueprintObject(
            id: 'config.game',
            kind: 'configSet',
            name: '游戏配置',
            scope: ScopeKind.configSet,
            attributes: {'ownerRef': 'role.game'},
          ),
        ],
        tasks: [
          BlueprintObject(
            id: 'task.game',
            kind: 'task',
            name: '游戏任务',
            scope: ScopeKind.task,
            attributes: {'ownerRef': 'role.game'},
          ),
        ],
        messageContracts: [
          BlueprintObject(
            id: 'message.game',
            kind: 'messageContract',
            name: '游戏事件',
            scope: ScopeKind.message,
            attributes: {
              'producers': ['role.game'],
              'consumers': ['role.gateway'],
              'linkRefs': [],
            },
          ),
        ],
      );
      final groups = serverModuleGroups(architecture);
      for (final deployment in ['deployment.game-a', 'deployment.game-b']) {
        final components = groups
            .firstWhere((group) => group.deploymentRef == deployment)
            .components;
        expect(components.any((item) => item.objectRef == 'role.game'), isTrue);
        expect(components.any((item) => item.objectRef == 'data.game'), isTrue);
        expect(
            components.any((item) => item.objectRef == 'config.game'), isTrue);
        expect(components.any((item) => item.objectRef == 'task.game'), isTrue);
        expect(
          components.any(
            (item) =>
                item.objectRef == 'message.game' && item.direction == 'produce',
          ),
          isTrue,
        );
      }
      final routes = serverModuleRelations(architecture)
          .where((item) => item.kind == ServerRelationKind.message)
          .toList();
      expect(
        routes.map((item) => item.sourceDeploymentRef).toSet(),
        {'deployment.game-a', 'deployment.game-b'},
      );
    });

    test('component IDs are unique and stable', () {
      final groups = serverModuleGroups(_architecture());
      final ids = [
        for (final group in groups)
          for (final component in group.components) component.id,
      ];
      expect(ids.toSet().length, ids.length);
      expect(
        ids,
        contains('module:role:role.game:deployment.game:-'),
      );
      expect(
        ids,
        contains(
          'module:message:message.roomUpdates:deployment.game:produce',
        ),
      );
    });

    test('empty blueprint yields no groups', () {
      expect(serverModuleGroups(const ArchitectureBlueprint()), isEmpty);
    });
  });

  group('server module relations', () {
    test(
        'calls, message routes, data dependencies and hot updates are distinct',
        () {
      final relations = serverModuleRelations(_architecture());
      expect(
        relations.map((relation) => relation.id),
        [
          'call:link.call',
          'message:message.unbound:deployment.gateway:deployment.admin',
          'call:link.message',
          'message:message.roomUpdates:deployment.game:deployment.gateway',
          'data:link.data',
          'hotUpdate:task.hot-update:deployment.game',
        ],
      );
      final call = relations.firstWhere((item) => item.id == 'call:link.call');
      expect(call.kind, ServerRelationKind.call);
      expect(call.isNetwork, isTrue);
      expect(call.sourceDeploymentRef, 'deployment.gateway');
      expect(call.targetDeploymentRef, 'deployment.game');
      expect(call.transport, 'gRPC');
      expect(call.security, 'mTLS');
      expect(call.targetPort, 10010);

      final message = relations.firstWhere(
        (item) =>
            item.id ==
            'message:message.roomUpdates:deployment.game:deployment.gateway',
      );
      expect(message.isNetwork, isFalse);
      expect(message.linkRefs, ['link.message']);
      expect(message.detail, contains('1 条链路'));
    });

    test('explicit message routes do not create deployment cross products', () {
      const architecture = ArchitectureBlueprint(
        deployments: [
          BlueprintObject(
            id: 'deployment.producer-a',
            kind: 'deployment',
            name: '生产者 A',
            scope: ScopeKind.deployment,
          ),
          BlueprintObject(
            id: 'deployment.producer-b',
            kind: 'deployment',
            name: '生产者 B',
            scope: ScopeKind.deployment,
          ),
          BlueprintObject(
            id: 'deployment.consumer-a',
            kind: 'deployment',
            name: '消费者 A',
            scope: ScopeKind.deployment,
          ),
          BlueprintObject(
            id: 'deployment.consumer-b',
            kind: 'deployment',
            name: '消费者 B',
            scope: ScopeKind.deployment,
          ),
        ],
        roles: [
          BlueprintObject(
            id: 'role.producer',
            kind: 'role',
            name: '生产者',
            scope: ScopeKind.role,
          ),
          BlueprintObject(
            id: 'role.consumer-a',
            kind: 'role',
            name: '目标消费者',
            scope: ScopeKind.role,
          ),
          BlueprintObject(
            id: 'role.consumer-b',
            kind: 'role',
            name: '未绑定消费者',
            scope: ScopeKind.role,
          ),
        ],
        placements: [
          BlueprintObject(
            id: 'placement.producer-a',
            kind: 'rolePlacement',
            name: '生产者 A 放置',
            scope: ScopeKind.placement,
            attributes: {
              'roleRef': 'role.producer',
              'deploymentRef': 'deployment.producer-a',
            },
          ),
          BlueprintObject(
            id: 'placement.producer-b',
            kind: 'rolePlacement',
            name: '生产者 B 放置',
            scope: ScopeKind.placement,
            attributes: {
              'roleRef': 'role.producer',
              'deploymentRef': 'deployment.producer-b',
            },
          ),
          BlueprintObject(
            id: 'placement.consumer-a',
            kind: 'rolePlacement',
            name: '目标消费者放置',
            scope: ScopeKind.placement,
            attributes: {
              'roleRef': 'role.consumer-a',
              'deploymentRef': 'deployment.consumer-a',
            },
          ),
          BlueprintObject(
            id: 'placement.consumer-b',
            kind: 'rolePlacement',
            name: '未绑定消费者放置',
            scope: ScopeKind.placement,
            attributes: {
              'roleRef': 'role.consumer-b',
              'deploymentRef': 'deployment.consumer-b',
            },
          ),
        ],
        messageContracts: [
          BlueprintObject(
            id: 'message.routed',
            kind: 'messageContract',
            name: '定向消息',
            scope: ScopeKind.message,
            attributes: {
              'producers': ['role.producer'],
              'consumers': ['role.consumer-a', 'role.consumer-b'],
              'producerDeploymentRefs': [
                'deployment.producer-a',
                'deployment.producer-b',
              ],
              'consumerDeploymentRefs': [
                'deployment.consumer-a',
                'deployment.consumer-b',
              ],
              'linkRefs': ['link.routed'],
              'linkRoutes': [
                {
                  'from': 'role.producer',
                  'to': 'role.consumer-a',
                  'linkRef': 'link.routed',
                },
              ],
            },
          ),
        ],
        links: [
          BlueprintObject(
            id: 'link.routed',
            kind: 'link',
            name: '生产者到目标消费者',
            scope: ScopeKind.link,
            attributes: {
              'sourceRef': 'role.producer',
              'targetRef': 'role.consumer-a',
              'kind': 'server',
              'transport': 'Kafka',
            },
          ),
        ],
      );

      final relations = serverModuleRelations(architecture)
          .where((item) => item.kind == ServerRelationKind.message)
          .toList();
      expect(
        relations.map((item) => item.id),
        unorderedEquals([
          'message:message.routed:deployment.producer-a:deployment.consumer-a',
          'message:message.routed:deployment.producer-b:deployment.consumer-a',
        ]),
      );
      expect(
        relations.every(
            (item) => item.targetDeploymentRef != 'deployment.consumer-b'),
        isTrue,
      );
      expect(
        relations.every(
          (item) =>
              item.linkRefs.length == 1 &&
              item.linkRefs.single == 'link.routed',
        ),
        isTrue,
      );
    });

    test('message without a carrying link is visible as an unbound route', () {
      final relation = serverModuleRelations(_architecture()).firstWhere(
        (item) =>
            item.id ==
            'message:message.unbound:deployment.gateway:deployment.admin',
      );
      expect(relation.linkRefs, isEmpty);
      expect(relation.detail, contains('未绑定传输链路'));
    });

    test('message linkRefs bind a route without reverse messageRefs', () {
      final architecture = _architecture();
      final link = architecture.links.singleWhere(
        (item) => item.id == 'link.message',
      );
      expect(link.attributes.containsKey('messageRefs'), isFalse);

      final relation = serverModuleRelations(architecture).singleWhere(
        (item) =>
            item.id ==
            'message:message.roomUpdates:deployment.game:deployment.gateway',
      );
      expect(relation.linkRefs, ['link.message']);
      expect(relation.detail, contains('1 条链路'));
    });

    test(
        'same-deployment messages and client/integration edges are not server relations',
        () {
      final relations = serverModuleRelations(_architecture());
      expect(
        relations.where((item) => item.messageRefs.contains('message.local')),
        isEmpty,
      );
      expect(
        relations.where(
          (item) =>
              item.linkRefs.contains('link.client') ||
              item.linkRefs.contains('link.integration'),
        ),
        isEmpty,
      );
      expect(
        relations.where(
          (item) => item.sourceDeploymentRef == item.targetDeploymentRef,
        ),
        isEmpty,
      );
    });

    test('hot update skips the owner deployment and keeps control-plane kind',
        () {
      final relation = serverModuleRelations(_architecture()).singleWhere(
        (item) => item.kind == ServerRelationKind.hotUpdate,
      );
      expect(relation.sourceDeploymentRef, 'deployment.admin');
      expect(relation.targetDeploymentRef, 'deployment.game');
      expect(relation.isNetwork, isFalse);
      expect(relation.detail, contains('不是业务调用'));
    });

    test('empty blueprint yields no relations', () {
      expect(serverModuleRelations(const ArchitectureBlueprint()), isEmpty);
    });
  });
}
