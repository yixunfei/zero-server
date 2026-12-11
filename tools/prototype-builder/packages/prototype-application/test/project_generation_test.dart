import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

class _RecordingRenderer implements ProjectRendererPort {
  final String profileId;
  bool called = false;

  _RecordingRenderer(this.profileId);

  @override
  GeneratedProject render(
    BlueprintDocument blueprint,
    CompositionPlan plan,
    CatalogSnapshot catalog,
  ) {
    called = true;
    return GeneratedProject(
      projectId: blueprint.project.id,
      profileId: profileId,
      files: const [
        GeneratedProjectFile(
            path: 'README.md', contents: 'generated', sourceRef: 'test'),
      ],
    );
  }
}

class _RecordingWriter implements ProjectWriterPort {
  bool called = false;

  @override
  Future<ProjectWriteReport> write(
    String outputDirectory,
    GeneratedProject project,
  ) async {
    called = true;
    return ProjectWriteReport(outputDirectory: outputDirectory, created: [
      for (final file in project.files) file.path,
    ]);
  }
}

BlueprintDocument _identityBlueprint({bool ordinaryRequirement = false}) {
  final base = BlueprintDocument(
    project: const ProjectSpec(id: 'identity-generation', name: 'Identity'),
    requirements: ordinaryRequirement
        ? const RequirementGraph(
            nodes: [
              RequirementNode(id: 'ordinary', description: 'uncovered need'),
            ],
          )
        : const RequirementGraph(),
  );
  final withRoom = const RoomLifecycleRequirementUseCase().addTo(base);
  return const IdentityAccessRequirementUseCase().addTo(withRoom);
}

void main() {
  test('selects the identity renderer only for the paired profile', () async {
    final blueprint = _identityBlueprint();
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );
    final room = _RecordingRenderer(roomLifecycleProfileId);
    final identity = _RecordingRenderer(identityRoomProfileId);
    final report = await GeneratePrototypeProjectUseCase(
      renderers: {
        roomLifecycleProfileId: room,
        identityRoomProfileId: identity
      },
      writer: _RecordingWriter(),
    ).generate(
      blueprint: blueprint,
      plan: plan,
      catalog: builtInCatalog(),
      outputDirectory: 'test-output',
    );

    expect(report.created, ['README.md']);
    expect(identity.called, isTrue);
    expect(room.called, isFalse);
  });

  test('refuses to silently ignore an ordinary uncovered requirement',
      () async {
    final blueprint = _identityBlueprint(ordinaryRequirement: true);
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );
    final room = _RecordingRenderer(roomLifecycleProfileId);
    final identity = _RecordingRenderer(identityRoomProfileId);
    final writer = _RecordingWriter();
    final generator = GeneratePrototypeProjectUseCase(
      renderers: {
        roomLifecycleProfileId: room,
        identityRoomProfileId: identity,
      },
      writer: writer,
    );

    await expectLater(
      generator.generate(
        blueprint: blueprint,
        plan: plan,
        catalog: builtInCatalog(),
        outputDirectory: 'test-output',
      ),
      throwsA(
        predicate<ProjectGenerationException>(
          (error) =>
              error.readiness?.ready == false &&
              error.readiness!.blockers.any((issue) =>
                  issue.area == GenerationReadinessArea.requirementCoverage &&
                  issue.requirementId == 'ordinary') &&
              error.readiness!.blockers.any((issue) =>
                  issue.diagnostic?.path.contains('ordinary') == true) &&
              error.message == error.readiness!.blockers.first.message,
        ),
      ),
    );
    expect(room.called, isFalse);
    expect(identity.called, isFalse);
    expect(writer.called, isFalse);
  });

  test('requires a registered identity renderer', () async {
    final blueprint = _identityBlueprint();
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );
    await expectLater(
      GeneratePrototypeProjectUseCase(
        renderers: {
          roomLifecycleProfileId: _RecordingRenderer(roomLifecycleProfileId)
        },
        writer: _RecordingWriter(),
      ).generate(
        blueprint: blueprint,
        plan: plan,
        catalog: builtInCatalog(),
        outputDirectory: 'test-output',
      ),
      throwsA(
        predicate<ProjectGenerationException>(
          (error) => error.message.contains('尚未提供所选功能的代码生成器'),
        ),
      ),
    );
  });
}
