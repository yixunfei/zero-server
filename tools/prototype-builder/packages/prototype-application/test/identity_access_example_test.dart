import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  test('adds a confirmed guest/session owner with the documented TTL', () {
    final original = BlueprintDocument(
      project: const ProjectSpec(id: 'identity-demo', name: 'Identity demo'),
    );
    final blueprint = const IdentityAccessRequirementUseCase().addTo(original);
    final requirement = blueprint.requirements.nodes.single;
    final owner = blueprint.architecture.allObjects.single;

    expect(requirement.decision, DecisionState.confirmed);
    expect(requirement.attributes['verticalCapabilityRef'],
        identityAccessCapabilityId);
    expect(
        requirement.constraintRefs, contains('constraint.identity.ttl=15min'));
    expect(requirement.ownerRef, owner.id);
    expect(owner.attributes['stateOwnerFor'], identityAccessCapabilityId);
    expect(
      blueprint.requirements.acceptanceCases.map((item) => item.kind),
      containsAll(
          {'positive', 'invalid', 'duplicate', 'recovery', 'unknownResult'}),
    );
  });

  test('is idempotent and does not overwrite a colliding user owner', () {
    final original = BlueprintDocument(
      project: const ProjectSpec(id: 'identity-demo', name: 'Identity demo'),
      architecture: const ArchitectureBlueprint(
        roles: [
          BlueprintObject(
            id: 'role.identity-owner',
            kind: 'role',
            name: 'Existing owner',
            scope: ScopeKind.role,
          ),
        ],
      ),
    );
    const useCase = IdentityAccessRequirementUseCase();
    final first = useCase.addTo(original);
    final second = useCase.addTo(first);

    expect(second, same(first));
    expect(first.architecture.roles.map((role) => role.id), [
      'role.identity-owner',
      'role.identity-owner.2',
    ]);
  });
}
