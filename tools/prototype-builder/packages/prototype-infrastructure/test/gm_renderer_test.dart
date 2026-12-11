import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

BlueprintDocument create() => const GmMaintenanceRequirementUseCase().apply(
    const BlueprintDocument(project: ProjectSpec(id: 'gm', name: 'GM')),
    GmMaintenanceSchema.parse('{}'));

/// 真源码闭包与安全写入集成验收。
void main() {
  test('source hashes, ownership and bound blueprint remain valid', () async {
    final writer = CaptureWriter();
    await RepositoryGenerationService(writer: writer).generate(
        repositoryRoot: Directory('../../../..').absolute.path,
        outputDirectory: Directory.systemTemp.path,
        blueprint: create(),
        catalog: builtInCatalog());
    final files = {for (final f in writer.project!.files) f.path: f.contents};
    final manifest = jsonDecode(files['reports/repository-source.json']!);
    for (final f in manifest['files']) {
      expect(sha256.convert(utf8.encode(files[f['outputPath']]!)).toString(),
          f['sha256']);
      expect(await File('../../../../${f['sourcePath']}').readAsString(),
          files[f['outputPath']]);
    }
    expect(files['pom.xml'], isNot(contains('<parent>')));
    expect(
        files['src/test/java/group/zn/zero/prototype/gm/GmContractTest.java'],
        contains('new GmMain('));
    expect(
        files['src/test/java/group/zn/zero/prototype/gm/GmContractTest.java'],
        isNot(contains('__COMPONENT_TYPE__')));
    expect(files.keys.any((p) => p.startsWith('vendor/zero-rpc')), isFalse);
    expect(
        GmMaintenancePlan.resolve(BlueprintDocument.fromJson(
                jsonDecode(files['blueprint.json']!)))
            .blockers,
        isEmpty);
    final ownership =
        jsonDecode(files['reports/file-ownership.json']!)['files'] as List;
    expect(ownership.map((f) => f['path']).toSet(),
        files.keys.where((p) => p != 'reports/file-ownership.json').toSet());
  });
  test('mixed design rejected before source and writer', () async {
    final writer = CaptureWriter();
    await expectLater(
        RepositoryGenerationService(writer: writer).generate(
            repositoryRoot: 'missing',
            outputDirectory: 'output',
            blueprint: const MonitorRequirementUseCase()
                .apply(create(), MonitorSchema.parse('{}')),
            catalog: builtInCatalog()),
        throwsA(isA<ProjectGenerationException>()));
    expect(writer.project, isNull);
  });
  test('edited generated file is preserved', () async {
    final output = await Directory.systemTemp.createTemp('gm-writer-');
    try {
      Future<void> generate() async {
        await RepositoryGenerationService().generate(
            repositoryRoot: Directory('../../../..').absolute.path,
            outputDirectory: output.path,
            blueprint: create(),
            catalog: builtInCatalog());
      }

      await generate();
      final file = File('${output.path}/gm-schema.json');
      await file.writeAsString('user edit');
      await expectLater(generate(), throwsA(isA<ProjectGenerationException>()));
      expect(await file.readAsString(), 'user edit');
    } finally {
      await output.delete(recursive: true);
    }
  });
}

/// 可观察写入边界。
class CaptureWriter implements ProjectWriterPort {
  GeneratedProject? project;
  @override
  Future<ProjectWriteReport> write(
      String outputDirectory, GeneratedProject project) async {
    this.project = project;
    return ProjectWriteReport(outputDirectory: outputDirectory);
  }
}
