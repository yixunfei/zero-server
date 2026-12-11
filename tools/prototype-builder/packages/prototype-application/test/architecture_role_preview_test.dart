import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

/// 角色预览与完整生成的同源性，以及放置的数据访问边界回归。
void main() {
  const starter = ArchitectureStarterUseCase();
  final catalog = builtInCatalog();

  BlueprintDocument generate(QuickStartRequest request) => starter.apply(
        blueprint: const BlueprintDocument(
          project: ProjectSpec(id: 'role-preview-test', name: '角色预览测试'),
        ),
        catalog: catalog,
        request: request,
      );

  void expectMatchingRoles(QuickStartRequest request) {
    final preview = starter.previewRoles(request: request);
    final blueprint = generate(request);
    expect(
      preview,
      [
        for (final role in blueprint.architecture.roles)
          (id: role.id, name: role.name),
      ],
      reason: '${request.archetype.name}/${request.scale.name}/'
          '${request.topology.name}',
    );
    expect(preview.map((role) => role.id).toSet(), hasLength(preview.length));
    for (final placement in blueprint.architecture.placements) {
      expect(placement.scopeRef, placement.attributes['scopeRef']);
      expect(
        blueprint.architecture.regions.map((region) => region.id),
        contains(placement.scopeRef),
      );
    }
  }

  for (final archetype in GameArchetype.values) {
    test('${archetype.name} previews actual roles across scale and topology',
        () {
      for (final scale in ArchitectureScale.values) {
        for (final topology in ServerTopology.values) {
          for (final enabled in [false, true]) {
            expectMatchingRoles(
              QuickStartRequest(
                archetype: archetype,
                scale: scale,
                topology: topology,
                includeIdentity: enabled,
                includeOperations: enabled,
                includeObservability: enabled,
                includePersistence: enabled,
                includeHotUpdate: enabled,
              ),
            );
          }
        }
      }
    });

    test('${archetype.name} previews selected functions and extra node roles',
        () {
      final request = QuickStartRequest(
        archetype: archetype,
        scale: ArchitectureScale.multiRegion,
        topology: ServerTopology.custom,
        includeIdentity: false,
        includeOperations: true,
        includeObservability: true,
        capabilities: [for (final item in serviceCapabilities) item.id],
        serverSlots: const [
          ServerSlot(
            key: 'gateway',
            name: '接入节点',
            position: ServerPosition.gateway,
          ),
          ServerSlot(
            key: 'game',
            name: '业务节点',
            position: ServerPosition.business,
          ),
          ServerSlot(
            key: 'center',
            name: '中心节点',
            position: ServerPosition.center,
          ),
          ServerSlot(
            key: 'analysis',
            name: '分析任务',
            position: ServerPosition.worker,
            logicRole: 'custom-analysis',
          ),
        ],
      );
      expectMatchingRoles(request);
      expect(
        starter.previewRoles(request: request),
        contains((id: 'role.analysis', name: '分析任务')),
      );
    });
  }

  test('role preview returns an immutable snapshot without changing input', () {
    final plans = <String, List<String>>{
      'role.room': ['game'],
    };
    final request = QuickStartRequest(
      archetype: GameArchetype.turnBasedRoom,
      scale: ArchitectureScale.singleRegion,
      rolePlacementPlans: plans,
    );
    final roles = starter.previewRoles(request: request);
    expect(() => roles.clear(), throwsUnsupportedError);
    expect(plans, {
      'role.room': ['game'],
    });
    expect(starter.previewRoles(request: request), roles);
  });

  test('read-only snapshots never acquire placement write access', () {
    final blueprint = generate(
      const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.multiRegion,
        topology: ServerTopology.controlPlane,
        capabilities: ['ranking.read'],
        rolePlacementPlans: {
          'role.ranking': ['center', 'game'],
        },
      ),
    );
    final data = blueprint.architecture.dataDomains
        .singleWhere((item) => item.id == 'data.ranking');
    expect(data.attributes['writeOwner'], isNull);
    final placements = blueprint.architecture.placements.where(
      (item) => item.attributes['roleRef'] == 'role.ranking',
    );
    expect(placements, hasLength(4));
    for (final placement in placements) {
      expect(placement.attributes['writeDataRefs'], isEmpty);
      expect(placement.attributes['readDataRefs'], ['data.ranking']);
      expect(placement.attributes['active'], isTrue);
    }
  });

  test('placement writes agree with data ownership for every selected function',
      () {
    for (final archetype in GameArchetype.values) {
      final blueprint = generate(
        QuickStartRequest(
          archetype: archetype,
          scale: ArchitectureScale.multiRegion,
          topology: ServerTopology.controlPlane,
          capabilities: [for (final item in serviceCapabilities) item.id],
        ),
      );
      final domains = {
        for (final data in blueprint.architecture.dataDomains) data.id: data,
      };
      for (final placement in blueprint.architecture.placements) {
        final writes = placement.attributes['writeDataRefs'] as List? ?? [];
        final reads = placement.attributes['readDataRefs'] as List? ?? [];
        for (final id in writes) {
          final data = domains[id]!;
          expect(reads, contains(id));
          expect(
              data.attributes['writeOwner'], placement.attributes['roleRef']);
          if (data.attributes['regionScope'] == 'global') {
            expect(placement.scopeRef, data.attributes['writeRegion'],
                reason: '${archetype.name}: ${placement.id} writes $id');
          }
        }
      }
    }
  });

  test('selected inventory replaces the default data owner and region together',
      () {
    final blueprint = generate(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.multiRegion,
        capabilities: ['economy.inventory'],
      ),
    );
    final data = blueprint.architecture.dataDomains
        .singleWhere((item) => item.id == 'data.inventory');
    expect(data.attributes['ownerRef'], 'role.economy');
    expect(data.attributes['regionScope'], 'regional');
    final owners = blueprint.architecture.roles.where(
      (role) => (role.attributes['stateOwnerFor'] as List? ?? [])
          .contains('data.inventory'),
    );
    expect(owners.map((role) => role.id), ['role.economy']);
    final writers = blueprint.architecture.placements.where(
      (placement) => (placement.attributes['writeDataRefs'] as List? ?? [])
          .contains('data.inventory'),
    );
    expect(writers.map((placement) => placement.scopeRef).toSet(),
        {'realm.primary', 'realm.secondary'});
    expect(writers.map((placement) => placement.attributes['roleRef']).toSet(),
        {'role.economy'});
  });
}
