import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  test('account requirement selects the explicit two-process profile', () {
    final blueprint = const AccountAccessRequirementUseCase().addTo(
        const RoomLifecycleRequirementUseCase().addTo(const BlueprintDocument(
            project: ProjectSpec(id: 'accounts', name: 'Accounts'))));
    final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
    final readiness = const GenerationReadinessUseCase()
        .check(blueprint: blueprint, plan: plan);
    expect(readiness.blockers.map((item) => item.message), isEmpty);
    expect(readiness.profileId, accountRoomProfileId);
    expect(blueprint.requirements.acceptanceCases.length, 10);
  });

  test('account example cannot silently replace existing guest semantics', () {
    final guest = const IdentityAccessRequirementUseCase().addTo(
        const BlueprintDocument(
            project: ProjectSpec(id: 'guest', name: 'Guest')));
    expect(() => const AccountAccessRequirementUseCase().addTo(guest),
        throwsA(isA<ProjectGenerationException>()));
  });
}
