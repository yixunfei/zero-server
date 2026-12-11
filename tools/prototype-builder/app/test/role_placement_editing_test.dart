import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/role_placement_editing.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

void main() {
  test(
    'editing after a codec round trip preserves the preferred deployment',
    () {
      BlueprintObject placement(String key) => BlueprintObject(
        id: 'placement.$key',
        kind: 'rolePlacement',
        name: key,
        scope: ScopeKind.placement,
        attributes: {
          'roleRef': 'role.worker',
          'deploymentRef': 'deployment.$key',
        },
      );
      final document = BlueprintDocument(
        project: const ProjectSpec(id: 'stable-preference', name: '首选部署'),
        architecture: ArchitectureBlueprint(
          roles: const [
            BlueprintObject(
              id: 'role.worker',
              kind: 'role',
              name: '后台任务',
              scope: ScopeKind.role,
              attributes: {
                'placements': ['placement.z', 'placement.a'],
                'deploymentRef': 'deployment.z',
              },
            ),
          ],
          placements: [placement('z'), placement('a')],
        ),
      );
      const codec = BlueprintCodec();
      final reloaded = codec.decode(codec.encode(document)).architecture;
      expect(reloaded.placements.first.id, 'placement.a');
      final saved = RolePlacementEditing.replace(
        reloaded,
        reloaded.placements,
        {'role.worker'},
      );
      expect(saved.roles.single.attributes['deploymentRef'], 'deployment.z');
      expect(saved.roles.single.attributes['placements'], [
        'placement.z',
        'placement.a',
      ]);
    },
  );

  test(
    'legacy role without placement order keeps its preferred deployment',
    () {
      const role = BlueprintObject(
        id: 'role.worker',
        kind: 'role',
        name: '后台任务',
        scope: ScopeKind.role,
        attributes: {'deploymentRef': 'deployment.z'},
      );
      BlueprintObject placement(String key) => BlueprintObject(
        id: 'placement.$key',
        kind: 'rolePlacement',
        name: key,
        scope: ScopeKind.placement,
        attributes: {'roleRef': role.id, 'deploymentRef': 'deployment.$key'},
      );
      final placements = [placement('a'), placement('z')];
      final result = RolePlacementEditing.replace(
        ArchitectureBlueprint(roles: const [role], placements: placements),
        placements,
        {role.id},
      );
      expect(result.roles.single.attributes['deploymentRef'], 'deployment.z');
      expect(result.roles.single.attributes['placements'], [
        'placement.z',
        'placement.a',
      ]);
    },
  );

  test(
    'moving a generated placement updates both sides and instance groups',
    () {
      final blueprint = const ArchitectureStarterUseCase().apply(
        blueprint: const BlueprintDocument(
          project: ProjectSpec(id: 'move-role', name: '角色放置'),
        ),
        catalog: builtInCatalog(),
        request: const QuickStartRequest(
          archetype: GameArchetype.turnBasedRoom,
          scale: ArchitectureScale.singleRegion,
          topology: ServerTopology.gatewayLogic,
        ),
      );
      final source = blueprint.architecture;
      final placement = source.placements.first;
      final roleId = placement.attributes['roleRef'] as String;
      final previousDeployment = placement.attributes['deploymentRef'];
      final target =
          source.instanceGroups
                  .firstWhere(
                    (group) =>
                        group.attributes['deploymentRef'] != previousDeployment,
                  )
                  .attributes['deploymentRef']
              as String;
      final moved = placement.copyWith(
        refs: [roleId, target, placement.attributes['scopeRef'] as String],
        attributes: {...placement.attributes, 'deploymentRef': target},
      );
      final result = RolePlacementEditing.replace(
        source,
        [moved, ...source.placements.skip(1)],
        {roleId},
      );
      final role = result.roles.singleWhere((item) => item.id == roleId);
      expect(role.attributes['deploymentRef'], target);
      expect(role.refs, containsAll([target, placement.id]));
      expect(role.refs, isNot(contains(previousDeployment)));
      for (final host in [...result.deployments, ...result.instanceGroups]) {
        final deployment = host.kind == 'deployment'
            ? host.id
            : host.attributes['deploymentRef'];
        expect(
          ((host.attributes['roleRefs'] as List?) ?? []).contains(roleId),
          deployment == target,
          reason: host.id,
        );
        expect(
          host.refs.contains(roleId),
          deployment == target,
          reason: host.id,
        );
      }
      expect(
        source.placements.first.attributes['deploymentRef'],
        previousDeployment,
      );
    },
  );

  test('removing one of several placements keeps the remaining server', () {
    const role = BlueprintObject(
      id: 'role.worker',
      kind: 'role',
      name: '后台任务',
      scope: ScopeKind.role,
      refs: ['placement.a', 'placement.b', 'deployment.a', 'config.keep'],
      attributes: {
        'placements': ['placement.a', 'placement.b'],
        'deploymentRef': 'deployment.a',
      },
    );
    BlueprintObject placement(String key) => BlueprintObject(
      id: 'placement.$key',
      kind: 'rolePlacement',
      name: key,
      scope: ScopeKind.placement,
      attributes: {'roleRef': role.id, 'deploymentRef': 'deployment.$key'},
    );
    final remaining = placement('b');
    final source = ArchitectureBlueprint(
      roles: const [role],
      placements: [placement('a'), remaining],
    );
    final result = RolePlacementEditing.replace(source, [remaining], {role.id});
    expect(result.roles.single.attributes['deploymentRef'], 'deployment.b');
    expect(result.roles.single.attributes['placements'], ['placement.b']);
    expect(
      result.roles.single.refs,
      unorderedEquals(['placement.b', 'config.keep', 'deployment.b']),
    );
  });
}
