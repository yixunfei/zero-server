import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  test('commercial room role becomes an independent, typed TCP service', () {
    final source = const ArchitectureStarterUseCase().apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'room-planning', name: '房间规划'),
      ),
      catalog: builtInCatalog(),
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        description: '先验证独立的大厅服务',
      ),
    );
    final before = source.toJson();
    const useCase = QuickStartRuntimeDraft();
    expect(useCase.sourceRoles(source).map((role) => role.id),
        containsAll(['role.lobby', 'role.room']));
    expect(
      () => useCase.create(
        source,
        roleId: 'role.lobby',
        newProjectId: source.project.id,
      ),
      throwsA(isA<ProjectGenerationException>()),
    );
    expect(
      () => useCase.create(
        source,
        roleId: 'role.missing',
        newProjectId: 'new-runtime',
      ),
      throwsA(isA<ProjectGenerationException>()),
    );
    final draft = useCase.create(
      source,
      roleId: 'role.lobby',
      newProjectId: 'new-runtime',
    );
    expect(source.toJson(), before);
    expect(draft.project.id, 'new-runtime');
    expect(draft.requirements.rawDescription, '先验证独立的大厅服务');
    expect(draft.requirements.nodes, isEmpty);
    expect(draft.selections, isEmpty);
    expect(RuntimeBoundary.read(draft.extensions)?.roomRequired, isFalse);
    expect(useCase.sourceRoles(draft), isEmpty);

    final plan = ServiceAssemblyPlan.resolve(draft);
    expect(plan.valid, isTrue,
        reason: '${plan.diagnostics.map((d) => d.explanation)}');
    expect(plan.services.single.id, 'role.lobby');
    expect(plan.services.single.name, '大厅');
    expect(plan.processFor('role.lobby'), 'process.main');
    expect(plan.endpoints['role.lobby']?.single.attributes['bind'],
        {'transport': 'tcp', 'address': '127.0.0.1', 'port': 0});
    expect(plan.requiredModules, contains('zero-net'));
    expect(plan.requiredModules, isNot(contains('zero-room')));
    expect(plan.requiredModules, isNot(contains('zero-rpc-kafka')));
  });
}
