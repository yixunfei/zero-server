import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

const _empty =
    BlueprintDocument(project: ProjectSpec(id: 'monitor', name: 'Monitor'));
BlueprintDocument _create(String schema) => const MonitorRequirementUseCase()
    .apply(_empty, MonitorSchema.parse(schema));

/// 真源码闭包、摘要、固定资产和安全writer准入。
void main() {
  test('complete source provenance, ownership and different schema assets',
      () async {
    final variants = <Map<String, String>>[];
    for (final schema in [
      '{}',
      '{"sampleIntervalMillis":2500,"heapWarningRatio":0.9,"alertHoldSeconds":5}'
    ]) {
      final writer = _Writer();
      await RepositoryGenerationService(writer: writer).generate(
          repositoryRoot: Directory('../../../..').absolute.path,
          outputDirectory: '${Directory.systemTemp.path}/monitor-render',
          blueprint: _create(schema),
          catalog: builtInCatalog());
      final files = {for (final f in writer.project!.files) f.path: f.contents};
      variants.add(files);
      final manifest = jsonDecode(files['reports/monitor-manifest.json']!);
      expect(
          manifest['modules'],
          unorderedEquals([
            'zero-core',
            'zero-monitor',
            'zero-runtime',
            'zero-runtime-bootstrap'
          ]));
      expect(
          manifest['schemaSha256'],
          sha256
              .convert(utf8.encode(files['monitor-schema.json']!))
              .toString());
      final source = jsonDecode(files['reports/repository-source.json']!);
      for (final f in source['files']) {
        expect(sha256.convert(utf8.encode(files[f['outputPath']]!)).toString(),
            f['sha256']);
        expect(await File('../../../../${f['sourcePath']}').readAsString(),
            files[f['outputPath']]);
      }
      final ownership =
          jsonDecode(files['reports/file-ownership.json']!)['files'] as List;
      expect(ownership.map((f) => f['path']).toSet(),
          files.keys.where((p) => p != 'reports/file-ownership.json').toSet());
      expect(
          ownership.every((f) =>
              (f['requirementRefs'] as List).single == monitorRequirementId),
          isTrue);
      expect(files['pom.xml'], isNot(contains('<parent>')));
      expect(
          files.keys.any((p) =>
              p.startsWith('vendor/zero-log') ||
              p.startsWith('vendor/zero-rpc')),
          isFalse);
      final dashboard = jsonDecode(files['observability/dashboard.json']!);
      expect(dashboard['panels'].length, 6);
      expect(
          (dashboard['panels'] as List).every((p) =>
              p['datasource']['uid'] == r'${DS_PROMETHEUS}' &&
              p['targets'][0]['expr'].contains('job="zero-monitor-jvm-local"')),
          isTrue);
      final bound =
          BlueprintDocument.fromJson(jsonDecode(files['blueprint.json']!));
      expect(MonitorPlan.resolve(bound).blockers, isEmpty);
    }
    expect(variants[0]['observability/rules.yml'],
        isNot(variants[1]['observability/rules.yml']));
    expect(
        variants[1]
            ['src/main/java/group/zn/zero/prototype/monitor/MonitorMain.java'],
        contains('Duration.ofMillis(2500)'));
  });
  test('unknown/mixed designs rejected before source read and writer',
      () async {
    final j =
        jsonDecode(jsonEncode(_create('{}').toJson())) as Map<String, dynamic>;
    j['architecture']['components'][0]['attributes']['schema']['unknown'] =
        true;
    for (final b in [
      BlueprintDocument.fromJson(j),
      const RpcQueryRequirementUseCase().apply(_create('{}'))
    ]) {
      final writer = _Writer();
      await expectLater(
          RepositoryGenerationService(writer: writer).generate(
              repositoryRoot: 'missing',
              outputDirectory: 'output',
              blueprint: b,
              catalog: builtInCatalog()),
          throwsA(isA<ProjectGenerationException>()));
      expect(writer.project, isNull);
    }
  });
  test('safe writer refuses edited generated content', () async {
    final output = await Directory.systemTemp.createTemp('monitor-writer-');
    try {
      final service = RepositoryGenerationService();
      Future<void> generate() async {
        await service.generate(
            repositoryRoot: Directory('../../../..').absolute.path,
            outputDirectory: output.path,
            blueprint: _create('{}'),
            catalog: builtInCatalog());
      }

      await generate();
      final target = File('${output.path}/monitor-schema.json');
      await target.writeAsString('user-owned-change');
      await expectLater(generate(), throwsA(isA<ProjectGenerationException>()));
      expect(await target.readAsString(), 'user-owned-change');
    } finally {
      await output.delete(recursive: true);
    }
  });
}

/// 捕获写入请求以证明写前阻断。
class _Writer implements ProjectWriterPort {
  /// 最近一次候选，未调用时为空。
  GeneratedProject? project;
  @override
  Future<ProjectWriteReport> write(
      String outputDirectory, GeneratedProject project) async {
    this.project = project;
    return ProjectWriteReport(outputDirectory: outputDirectory);
  }
}
