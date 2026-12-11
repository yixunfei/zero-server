import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

/// 角色各有两处放置，但消息只选择一对部署。
ArchitectureBlueprint _architecture(
    {bool local = false,
    bool missingLink = false,
    bool invalidPlacement = false,
    bool placementRefs = true}) {
  BlueprintObject placement(String role, String suffix) => BlueprintObject(
        id: 'placement.$role.$suffix',
        kind: 'rolePlacement',
        name: role,
        scope: ScopeKind.placement,
        attributes: {
          'roleRef': 'role.$role',
          'deploymentRef': 'deployment.$suffix'
        },
      );
  return ArchitectureBlueprint(
    deployments: const [
      BlueprintObject(
          id: 'deployment.a',
          kind: 'deployment',
          name: 'A',
          scope: ScopeKind.deployment),
      BlueprintObject(
          id: 'deployment.b',
          kind: 'deployment',
          name: 'B',
          scope: ScopeKind.deployment),
    ],
    roles: const [
      BlueprintObject(
          id: 'role.source',
          kind: 'role',
          name: 'Source',
          scope: ScopeKind.role),
      BlueprintObject(
          id: 'role.target',
          kind: 'role',
          name: 'Target',
          scope: ScopeKind.role),
    ],
    placements: [
      for (final role in ['source', 'target'])
        for (final suffix in ['a', 'b']) placement(role, suffix)
    ],
    links: [
      if (!missingLink)
        BlueprintObject(
            id: 'link.route',
            kind: 'link',
            name: 'Route',
            scope: ScopeKind.link,
            attributes: {
              'kind': 'server',
              'sourceRef': 'role.source',
              'targetRef': 'role.target',
              'sourceDeploymentRef': 'deployment.a',
              'targetDeploymentRef': local ? 'deployment.a' : 'deployment.b',
              'transport': local ? '同进程调用' : 'gRPC',
            })
    ],
    messageContracts: [
      BlueprintObject(
          id: 'message.route',
          kind: 'messageContract',
          name: 'Message',
          scope: ScopeKind.message,
          attributes: {
            'producers': ['role.source'],
            'consumers': ['role.target'],
            'producerDeploymentRefs': ['deployment.a', 'deployment.b'],
            'consumerDeploymentRefs': ['deployment.a', 'deployment.b'],
            'linkRefs': ['link.route'],
            'linkRoutes': [
              {
                'from': 'role.source',
                'to': 'role.target',
                'linkRef': 'link.route',
                if (placementRefs)
                  'fromPlacementRef': invalidPlacement
                      ? 'placement.missing'
                      : 'placement.source.a',
                if (placementRefs)
                  'toPlacementRef':
                      local ? 'placement.target.a' : 'placement.target.b'
              }
            ],
          })
    ],
  );
}

void main() {
  test('explicit message routes project only their actual deployment pair', () {
    final relations = serverModuleRelations(_architecture())
        .where((item) => item.kind == ServerRelationKind.message)
        .toList();
    expect(relations, hasLength(1));
    expect(relations.single.sourceDeploymentRef, 'deployment.a');
    expect(relations.single.targetDeploymentRef, 'deployment.b');
    expect(relations.single.linkRefs, ['link.route']);
  });

  test('local explicit messages do not invent cross-deployment relations', () {
    expect(
        serverModuleRelations(_architecture(local: true))
            .where((item) => item.kind == ServerRelationKind.message),
        isEmpty);
  });

  test(
      'valid placement pair remains visible when its transport link is missing',
      () {
    final relations = serverModuleRelations(_architecture(missingLink: true))
        .where((item) => item.kind == ServerRelationKind.message)
        .toList();
    expect(relations, hasLength(1));
    expect(relations.single.sourceDeploymentRef, 'deployment.a');
    expect(relations.single.targetDeploymentRef, 'deployment.b');
    expect(relations.single.linkRefs, isEmpty);
    expect(relations.single.detail, contains('未绑定传输链路'));
  });

  test('invalid route placement does not fall back to every role deployment',
      () {
    expect(
        serverModuleRelations(_architecture(invalidPlacement: true))
            .where((item) => item.kind == ServerRelationKind.message),
        isEmpty);
  });

  test('routes without placement refs require an actual carrying link', () {
    expect(
        serverModuleRelations(
                _architecture(missingLink: true, placementRefs: false))
            .where((item) => item.kind == ServerRelationKind.message),
        isEmpty);
  });

  test(
      'message modules follow routed placements instead of broad deployment summaries',
      () {
    for (final missingLink in [false, true]) {
      final components =
          serverModuleGroups(_architecture(missingLink: missingLink))
              .expand((group) => group.components)
              .where((item) => item.kind == ServerModuleKind.message)
              .toList();
      expect(
          components.map((item) => '${item.deploymentRef}:${item.direction}'),
          unorderedEquals(['deployment.a:produce', 'deployment.b:consume']));
    }
  });
}
