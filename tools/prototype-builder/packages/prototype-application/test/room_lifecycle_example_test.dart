import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  test('adds a confirmed owner and complete requirement-to-acceptance loop',
      () {
    final original = BlueprintDocument(
      project: const ProjectSpec(id: 'room-demo', name: 'Room demo'),
    );
    final blueprint = const RoomLifecycleRequirementUseCase().addTo(original);
    final requirement = blueprint.requirements.nodes.single;
    final kinds =
        blueprint.requirements.acceptanceCases.map((item) => item.kind).toSet();
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );

    expect(
      requirement.attributes['verticalCapabilityRef'],
      roomLifecycleCapabilityId,
    );
    expect(requirement.decision, DecisionState.confirmed);
    expect(
      blueprint.architecture.allObjects.where(
        (object) => object.id == requirement.ownerRef,
      ),
      hasLength(1),
    );
    expect(
      kinds,
      containsAll({
        'positive',
        'invalid',
        'duplicate',
        'recovery',
        'unknownResult',
      }),
    );
    expect(
      plan.contracts.any(
        (contract) => contract.requirementRef == requirement.id,
      ),
      isTrue,
    );
    expect(plan.gaps, isNotEmpty);
    expect(plan.generation.generationAllowed, isFalse);
  });

  test('is idempotent and preserves colliding user identifiers', () {
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'room-demo', name: 'Room demo'),
      architecture: const ArchitectureBlueprint(
        roles: [
          BlueprintObject(
            id: 'role.room-owner',
            kind: 'role',
            name: 'Existing owner',
            scope: ScopeKind.role,
          ),
        ],
      ),
      requirements: const RequirementGraph(
        nodes: [
          RequirementNode(
            id: 'room.lifecycle',
            description: 'Existing unrelated requirement',
          ),
        ],
      ),
    );
    const useCase = RoomLifecycleRequirementUseCase();
    final first = useCase.addTo(blueprint);
    final second = useCase.addTo(first);

    expect(second, same(first));
    expect(first.requirements.nodes.map((node) => node.id), [
      'room.lifecycle',
      'room.lifecycle.2',
    ]);
    expect(
      first.architecture.roles.map((role) => role.id),
      ['role.room-owner', 'role.room-owner.2'],
    );
  });
}
