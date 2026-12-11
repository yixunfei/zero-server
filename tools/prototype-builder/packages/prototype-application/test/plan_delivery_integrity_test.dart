import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

/// 资料包可以保留阻塞设计，但不能省略已承诺的交付资料。
void main() {
  for (final defect in [
    'missing',
    'empty',
    'duplicate',
    'replacement',
    'source',
    'requirements'
  ]) {
    test('rejects plan-only ' + defect + ' before writer', () async {
      final writer = _Writer();
      await expectLater(
        GeneratePlanOnlyProjectUseCase(
          renderer: _Renderer(defect),
          writer: writer,
        ).generate(
          blueprint: const BlueprintDocument(
            project: ProjectSpec(id: 'plan', name: 'Plan'),
          ),
          catalog: builtInCatalog(),
          outputDirectory: 'not-written',
        ),
        throwsA(isA<ProjectGenerationException>()),
      );
      expect(writer.called, isFalse);
    });
  }
}

/// 模拟只损坏一种承诺资料的 renderer，避免依赖磁盘或基础设施实现。
class _Renderer implements ProjectRendererPort {
  /// 待注入的缺陷。
  final String defect;

  const _Renderer(this.defect);

  /// 不执行 I/O；从本次计划复制资料并注入交付缺陷。
  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    final files = [
      for (final file in plan.generation.files)
        GeneratedProjectFile(
          path: file.path,
          contents: defect == 'empty' ? '  ' : '{}',
          owner: file.owner,
          sourceRef: defect == 'source' ? 'wrong-source' : file.sourceRef!,
          requirementRefs:
              defect == 'requirements' ? ['unknown'] : file.requirementRefs,
        ),
    ];
    if (defect == 'missing') files.removeLast();
    if (defect == 'duplicate') files.add(files.first);
    if (defect == 'replacement') {
      files.removeLast();
      files.add(const GeneratedProjectFile(
          path: 'unexpected.json', contents: '{}', sourceRef: 'unexpected'));
    }
    return GeneratedProject(
        projectId: blueprint.project.id,
        profileId: planOnlyProfileId,
        files: files);
  }
}

/// 只记录应用边界是否允许写盘。
class _Writer implements ProjectWriterPort {
  /// 缺陷路径必须保持 false。
  bool called = false;

  /// 记录调用，不访问文件系统；异步结果与真实 writer 同形。
  @override
  Future<ProjectWriteReport> write(
      String outputDirectory, GeneratedProject project) async {
    called = true;
    return ProjectWriteReport(outputDirectory: outputDirectory);
  }
}
