import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

void main() {
  test('configured TTL changes executable source and contract together', () {
    final base = const IdentityAccessRequirementUseCase().addTo(
        const RoomLifecycleRequirementUseCase().addTo(const BlueprintDocument(
            project: ProjectSpec(id: 'ttl', name: 'TTL'))));
    final blueprint = BlueprintDocument(
        project: base.project,
        requirements: base.requirements,
        architecture: base.architecture,
        configuration: const [
          ConfigValue(
              path: 'auth.sessions[].ttl',
              type: 'duration',
              value: '3min',
              source: 'user',
              scope: ScopeKind.project)
        ]);
    final catalog = builtInCatalog();
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: blueprint, catalog: catalog));
    final files = {
      for (final file in const IdentityRoomProjectRenderer()
          .render(blueprint, plan, catalog)
          .files)
        file.path: file.contents
    };
    expect(files['src/main/java/group/zn/zero/prototype/SessionService.java'],
        contains('180000L'));
    expect(
        jsonDecode(files['contracts/identity-access.json']!)['token']
            ['ttlMillis'],
        180000);
  });

  test('renders the identity-room profile with TTL and requirement provenance',
      () {
    final withRoom = const RoomLifecycleRequirementUseCase().addTo(
      BlueprintDocument(
        project: const ProjectSpec(id: 'identity-render', name: 'Identity'),
      ),
    );
    final blueprint = const IdentityAccessRequirementUseCase().addTo(withRoom);
    final catalog = builtInCatalog();
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    final project = const IdentityRoomProjectRenderer().render(
      blueprint,
      plan,
      catalog,
    );
    final files = {for (final file in project.files) file.path: file};
    final identityRequirementId = blueprint.requirements.nodes
        .singleWhere(
          (node) =>
              node.attributes['verticalCapabilityRef'] ==
              identityAccessCapabilityId,
        )
        .id;
    final roomRequirementId = blueprint.requirements.nodes
        .singleWhere(
          (node) =>
              node.attributes['verticalCapabilityRef'] ==
              roomLifecycleCapabilityId,
        )
        .id;
    final identityContract = jsonDecode(
      files['contracts/identity-access.json']!.contents,
    ) as Map<String, dynamic>;
    final ownership = jsonDecode(
      files['reports/file-ownership.json']!.contents,
    ) as Map<String, dynamic>;

    expect(project.profileId, identityRoomProfileId);
    expect(identityContract['token']['ttlMillis'], 900000);
    expect(
      identityContract['token']['generation'],
      'starts-at-1-and-increments-on-revocation',
    );
    expect(files['contracts/identity-access.json']!.requirementRefs,
        [identityRequirementId]);
    expect(files['contracts/room-lifecycle.json']!.requirementRefs,
        [roomRequirementId]);
    expect(
      files['src/main/java/group/zn/zero/prototype/Room.java']!
          .contents
          .contains('revokePlayer'),
      isTrue,
    );
    expect(
      (ownership['files'] as List).every(
        (file) => (file['requirementRefs'] as List).isNotEmpty,
      ),
      isTrue,
    );
    expect(plan.generation.generationAllowed, isFalse);
    expect(files['reports/gaps.json']!.contents, isNotEmpty);
  });
}
