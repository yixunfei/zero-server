import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

/// 记录副作用，确保失败在渲染和写入之前发生。
class _Output implements ProjectRendererPort, ProjectWriterPort {
  bool rendered = false;
  bool written = false;

  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    rendered = true;
    return GeneratedProject(
        projectId: blueprint.project.id,
        profileId: roomLifecycleProfileId,
        files: const [
          GeneratedProjectFile(
              path: 'README.md', contents: 'test', sourceRef: 'test'),
        ]);
  }

  @override
  Future<ProjectWriteReport> write(
      String directory, GeneratedProject project) async {
    written = true;
    return ProjectWriteReport(outputDirectory: directory);
  }
}

/// 创建含已有结构和内存诊断的蓝图，检验追加操作保真。
BlueprintDocument _existing() => const BlueprintDocument(
      project: ProjectSpec(id: 'boundary', name: 'Boundary'),
      architecture: ArchitectureBlueprint(
        components: [
          BlueprintObject(
              id: 'component.keep',
              kind: 'component',
              name: 'Keep',
              scope: ScopeKind.component)
        ],
        placements: [
          BlueprintObject(
              id: 'placement.keep',
              kind: 'rolePlacement',
              name: 'Keep',
              scope: ScopeKind.role)
        ],
        messageContracts: [
          BlueprintObject(
              id: 'message.keep',
              kind: 'messageContract',
              name: 'Keep',
              scope: ScopeKind.link)
        ],
        diagnostics: [
          Diagnostic(
              code: 'TEST-BLOCK',
              severity: DiagnosticSeverity.error,
              path: 'architecture',
              explanation: 'keep blocking',
              blocking: true)
        ],
      ),
    );

void main() {
  for (final example in <String, BlueprintDocument Function(BlueprintDocument)>{
    'room': const RoomLifecycleRequirementUseCase().addTo,
    'identity': const IdentityAccessRequirementUseCase().addTo,
  }.entries) {
    test('${example.key} preserves all existing architecture collections', () {
      final input = _existing();
      final result = example.value(input);
      final expected = Map<String, dynamic>.from(input.architecture.toJson())
        ..remove('roles');
      final actual = Map<String, dynamic>.from(result.architecture.toJson())
        ..remove('roles');
      expect(actual, expected);
      expect(result.architecture.diagnostics, input.architecture.diagnostics);
    });
  }

  test('blocking architecture never renders or writes a runtime project',
      () async {
    final blueprint =
        const RoomLifecycleRequirementUseCase().addTo(_existing());
    final catalog = builtInCatalog();
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: blueprint, catalog: catalog));
    expect(plan.blocking, isTrue);
    expect(
        const GenerationReadinessUseCase()
            .check(blueprint: blueprint, plan: plan)
            .ready,
        isFalse);
    final output = _Output();
    await expectLater(
        GeneratePrototypeProjectUseCase(
                renderers: {roomLifecycleProfileId: output}, writer: output)
            .generate(
                blueprint: blueprint,
                plan: plan,
                catalog: catalog,
                outputDirectory: 'unused'),
        throwsA(isA<ProjectGenerationException>()));
    expect(output.rendered, isFalse);
    expect(output.written, isFalse);
  });

  test('a stale valid plan cannot authorize a changed invalid blueprint',
      () async {
    final original = const RoomLifecycleRequirementUseCase().addTo(
        const BlueprintDocument(
            project: ProjectSpec(id: 'stale', name: 'Stale')));
    final catalog = builtInCatalog();
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: original, catalog: catalog));
    final changed = BlueprintDocument(
        project: original.project,
        requirements: original.requirements,
        architecture: ArchitectureBlueprint(
          roles: original.architecture.roles,
          endpoints: const [
            BlueprintObject(
                id: 'endpoint.broken',
                kind: 'endpoint',
                name: 'Broken',
                scope: ScopeKind.endpoint,
                refs: ['missing'])
          ],
        ));
    final output = _Output();
    await expectLater(
        GeneratePrototypeProjectUseCase(
                renderers: {roomLifecycleProfileId: output}, writer: output)
            .generate(
                blueprint: changed,
                plan: plan,
                catalog: catalog,
                outputDirectory: 'unused'),
        throwsA(isA<ProjectGenerationException>()));
    expect(output.rendered, isFalse);
    expect(output.written, isFalse);
  });

  test('supported examples have no structural blockers', () {
    final room = const RoomLifecycleRequirementUseCase().addTo(
        const BlueprintDocument(
            project: ProjectSpec(id: 'valid', name: 'Valid')));
    for (final blueprint in [
      room,
      const IdentityAccessRequirementUseCase().addTo(room)
    ]) {
      final plan = const PrototypeComposer().compose(
          CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
      expect(plan.diagnostics.where((item) => item.blocking), isEmpty);
      expect(
          const GenerationReadinessUseCase()
              .check(blueprint: blueprint, plan: plan)
              .ready,
          isTrue);
    }
  });
}
