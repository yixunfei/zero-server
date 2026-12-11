import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

void main() {
  final catalog = builtInCatalog();
  final room = const RoomLifecycleRequirementUseCase().addTo(
      const BlueprintDocument(
          project: ProjectSpec(id: 'admission', name: 'Admission')));
  final guest = const IdentityAccessRequirementUseCase().addTo(room);
  GeneratedProject render(BlueprintDocument blueprint,
      {required bool identity}) {
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: blueprint, catalog: catalog));
    final ProjectRendererPort renderer = identity
        ? const IdentityRoomProjectRenderer()
        : const FirstBatchProjectRenderer();
    return renderer.render(blueprint, plan, catalog);
  }

  for (final entry in {'room': room, 'guest': guest}.entries) {
    test(
        '${entry.key} delivers a real WS admission contract with its own identity boundary',
        () {
      final project = render(entry.value, identity: entry.key == 'guest');
      expect(project.files.map((file) => file.path).toSet().length,
          project.files.length);
      final testFile = project.files.singleWhere((file) =>
          file.path ==
          'src/test/java/group/zn/zero/prototype/RoomAdmissionTest.java');
      expect(testFile.owner, FileOwner.generated);
      expect(testFile.contents, contains('WebSocket.Listener'));
      expect(
          testFile.contents, contains('IDENTITY = ${entry.key == 'guest'};'));
      expect(testFile.contents, isNot(contains('@IDENTITY@')));
      expect(testFile.contents, isNot(contains('@OWNER_NAME@')));
      if (entry.key == 'guest') expect(testFile.requirementRefs, hasLength(2));
    });
  }
  test('room and guest retain the same frozen state owner', () {
    final roomOwner = render(room, identity: false)
        .files
        .singleWhere((file) => file.path.endsWith('/RoomOwner.java'));
    final guestOwner = render(guest, identity: true)
        .files
        .singleWhere((file) => file.path.endsWith('/RoomOwner.java'));
    expect(guestOwner.contents, roomOwner.contents);
  });
}
