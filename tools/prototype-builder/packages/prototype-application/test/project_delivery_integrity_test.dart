import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

/// 可控渲染器用于复现实现绑定和实际文件不一致的情况。
class _Renderer implements ProjectRendererPort {
  /// 待验证的输出。
  final GeneratedProject project;
  const _Renderer(this.project);

  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
          CatalogSnapshot catalog) =>
      project;
}

/// 确认失败发生在任何写入调用之前。
class _Writer implements ProjectWriterPort {
  /// 是否越过写入边界。
  bool called = false;

  @override
  Future<ProjectWriteReport> write(
      String outputDirectory, GeneratedProject project) async {
    called = true;
    return ProjectWriteReport(outputDirectory: outputDirectory);
  }
}

/// 已审查的房间绑定作为文件承诺的唯一来源。
BlueprintDocument _blueprint() => const RepositoryImplementationBinding().bind(
    const RoomLifecycleRequirementUseCase().addTo(const BlueprintDocument(
        project: ProjectSpec(id: 'delivery', name: 'Delivery'))),
    ArtifactSource(
        kind: SourceKind.local,
        id: 'repository.working-tree',
        version: 'test',
        digest: 'a' * 64,
        license: 'MIT',
        relativeRoot: 'vendor'));

/// 验证仅对实际声明文件要求非空，允许渲染器附加其它生成资产。
GeneratedProjectFile _file(String path,
        [String contents = '// implementation']) =>
    GeneratedProjectFile(path: path, contents: contents, sourceRef: 'test');

void main() {
  final blueprint = _blueprint();
  final catalog = builtInCatalog();
  final plan = const PrototypeComposer()
      .compose(CompositionInput(blueprint: blueprint, catalog: catalog));
  final promised = plan.bindings.single.generatedFiles.single;
  final cases =
      <String, ({String id, List<GeneratedProjectFile> files, String error})>{
    'wrong project': (
      id: 'another-project',
      files: [_file(promised)],
      error: '项目标识'
    ),
    'missing implementation': (
      id: 'delivery',
      files: [_file('README.md')],
      error: promised
    ),
    'empty implementation': (
      id: 'delivery',
      files: [_file(promised, '  ')],
      error: promised
    ),
    'duplicate path': (
      id: 'delivery',
      files: [_file(promised), _file(promised)],
      error: '重复'
    ),
  };
  for (final entry in cases.entries) {
    test('rejects ${entry.key} before writing', () async {
      final writer = _Writer();
      final useCase = GeneratePrototypeProjectUseCase(renderers: {
        roomLifecycleProfileId: _Renderer(GeneratedProject(
            projectId: entry.value.id,
            profileId: roomLifecycleProfileId,
            files: entry.value.files))
      }, writer: writer);
      await expectLater(
          useCase.generate(
              blueprint: blueprint,
              plan: plan,
              catalog: catalog,
              outputDirectory: 'unused'),
          throwsA(isA<ProjectGenerationException>().having(
              (error) => error.message,
              'diagnostic',
              contains(entry.value.error))));
      expect(writer.called, isFalse);
    });
  }
  test('complete bound project reaches the writer', () async {
    final writer = _Writer();
    await GeneratePrototypeProjectUseCase(renderers: {
      roomLifecycleProfileId: _Renderer(GeneratedProject(
          projectId: 'delivery',
          profileId: roomLifecycleProfileId,
          files: [_file(promised), _file('README.md')]))
    }, writer: writer)
        .generate(
            blueprint: blueprint,
            plan: plan,
            catalog: catalog,
            outputDirectory: 'unused');
    expect(writer.called, isTrue);
  });
}
