import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const starter = ArchitectureStarterUseCase();
  final catalog = builtInCatalog();

  BlueprintDocument starterBlueprint() => starter.apply(
        blueprint: const BlueprintDocument(
          project: ProjectSpec(id: 'module-projection', name: '模块投影'),
        ),
        catalog: catalog,
        request: const QuickStartRequest(
          archetype: GameArchetype.turnBasedRoom,
          scale: ArchitectureScale.singleRegion,
          topology: ServerTopology.controlPlane,
          includeIdentity: true,
          includePersistence: true,
          includeObservability: true,
          includeOperations: true,
          includeHotUpdate: true,
        ),
      );

  test('generated blueprint projects components onto every deployment', () {
    final architecture = starterBlueprint().architecture;
    final groups = serverModuleGroups(architecture);
    expect(
      groups.where((group) => group.isAssigned).length,
      architecture.deployments.length,
    );
    final components = [
      for (final group in groups)
        for (final component in group.components) component,
    ];
    expect(
      components.any((component) => component.kind == ServerModuleKind.role),
      isTrue,
    );
    expect(
      components.any(
        (component) => component.kind == ServerModuleKind.dataDomain,
      ),
      isTrue,
    );
    expect(
      components
          .any((component) => component.kind == ServerModuleKind.configSet),
      isTrue,
    );
    expect(
      components.any((component) => component.kind == ServerModuleKind.task),
      isTrue,
    );
    expect(
      components.any((component) => component.kind == ServerModuleKind.message),
      isTrue,
    );
    expect(
      components
          .where((component) => component.kind == ServerModuleKind.message)
          .every((component) => component.direction != null),
      isTrue,
    );
  });

  test('generated blueprint distinguishes calls, messages, data and hot update',
      () {
    final relations = serverModuleRelations(starterBlueprint().architecture);
    expect(
      relations.any((relation) => relation.kind == ServerRelationKind.call),
      isTrue,
    );
    expect(
      relations.any((relation) => relation.kind == ServerRelationKind.message),
      isTrue,
    );
    expect(
      relations.any(
        (relation) => relation.kind == ServerRelationKind.dataDependency,
      ),
      isTrue,
    );
    expect(
      relations
          .any((relation) => relation.kind == ServerRelationKind.hotUpdate),
      isTrue,
    );
    expect(
      relations.every(
        (relation) =>
            relation.sourceDeploymentRef != relation.targetDeploymentRef,
      ),
      isTrue,
    );
    expect(
      relations.where((relation) => relation.isNetwork).every(
            (relation) => relation.kind == ServerRelationKind.call,
          ),
      isTrue,
    );
    expect(
      relations
          .where((relation) => relation.kind == ServerRelationKind.message)
          .any((relation) => relation.linkRefs.isEmpty),
      isFalse,
    );
  });
}
