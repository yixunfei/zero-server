import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

void main() {
  _provenanceTest();
  _profileTests();
}

const _empty =
    BlueprintDocument(project: ProjectSpec(id: 'config', name: 'Config'));

/// 完整来源、摘要和所有权证据。
void _provenanceTest() {
  test('schema driven typed files, exact closure, hashes and ownership',
      () async {
    final writer = _Writer();
    await RepositoryGenerationService(writer: writer).generate(
        repositoryRoot: Directory('../../../..').absolute.path,
        outputDirectory: '${Directory.systemTemp.path}/config-csv-render-test',
        blueprint: const ConfigCsvRequirementUseCase()
            .apply(_empty, ConfigCsvSchema.parse(configCsvExample)),
        catalog: builtInCatalog());
    final files = {for (final f in writer.project!.files) f.path: f.contents};
    expect(writer.project!.profileId, configCsvProfileId);
    expect(files['pom.xml'], isNot(contains('<id>quality</id>')));
    expect(files.keys, isNot(contains('config/pmd/zero-pmd-ruleset.xml')));
    final report = jsonDecode(files['reports/config-manifest.json']!);
    expect(report['schemaSha256'],
        sha256.convert(utf8.encode(files['config-schema.json']!)).toString());
    final provenance = jsonDecode(files['reports/repository-source.json']!);
    for (final record in provenance['files'] as List) {
      expect(
          sha256.convert(utf8.encode(files[record['outputPath']]!)).toString(),
          record['sha256']);
      expect(await File('../../../../${record['sourcePath']}').readAsString(),
          files[record['outputPath']]);
    }
    expect(
        sha256.convert(utf8.encode(jsonEncode(provenance['files']))).toString(),
        provenance['snapshotSha256']);
    expect(
        report['modules'],
        unorderedEquals([
          'zero-core',
          'zero-log',
          'zero-monitor',
          'zero-hot-update',
          'zero-runtime',
          'zero-runtime-bootstrap'
        ]));
    final csv = XmlDocument.parse(files['pom.xml']!)
        .findAllElements('dependency')
        .singleWhere(
            (d) => d.getElement('artifactId')?.innerText == 'commons-csv');
    expect(csv.getElement('groupId')?.innerText, 'org.apache.commons');
    expect(csv.getElement('version')?.innerText, '1.14.1');
    expect(files.keys.any((p) => p.contains('vendor/zero-rpc')), isFalse);
    const path = 'src/main/java/group/zn/zero/prototype/config';
    expect(
        files['$path/ItemsRow.java'],
        contains(
            'record ItemsRow(long id, int kindId, String name, boolean enabled)'));
    expect(files['$path/ItemsRowCsv.java'],
        contains('ConfigCsvReadPolicy.startupProfile()'));
    final ownership =
        jsonDecode(files['reports/file-ownership.json']!)['files'] as List;
    expect(ownership.map((f) => f['path']).toSet(),
        files.keys.where((p) => p != 'reports/file-ownership.json').toSet());
    expect(
        ownership.every((f) =>
            (f['requirementRefs'] as List).contains(configCsvRequirementId)),
        isTrue);
    expect(jsonDecode(files['blueprint.json']!)['bindings'][0]['moduleId'],
        'zero-hot-update');
  });
}

/// 未支持策略及替代 schema 的输出行为。
void _profileTests() {
  test('invalid policy blocks before missing source read and writer', () async {
    final writer = _Writer();
    final b = const ConfigCsvRequirementUseCase()
        .apply(_empty, ConfigCsvSchema.parse(configCsvExample));
    final j = jsonDecode(jsonEncode(b.toJson())) as Map<String, dynamic>;
    j['architecture']['configSets'][0]['attributes']['unknown'] = 'unsupported';
    await expectLater(
        RepositoryGenerationService(writer: writer).generate(
            repositoryRoot: 'missing',
            outputDirectory: 'output',
            blueprint: BlueprintDocument.fromJson(j),
            catalog: builtInCatalog()),
        throwsA(isA<ProjectGenerationException>()));
    expect(writer.project, isNull);
  });
  test('different string primary and self reference produce different code',
      () async {
    final writer = _Writer();
    final schema = ConfigCsvSchema.parse(
        '{"tables":[{"name":"nodes","file":"nodes.csv","primary":"code","fields":[{"name":"code","type":"string","target":"config.nodes"},{"name":"weight","type":"int64"}]}]}');
    await RepositoryGenerationService(writer: writer).generate(
        repositoryRoot: Directory('../../../..').absolute.path,
        outputDirectory:
            '${Directory.systemTemp.path}/config-csv-render-alternative',
        blueprint: const ConfigCsvRequirementUseCase().apply(_empty, schema),
        catalog: builtInCatalog());
    final files = {for (final f in writer.project!.files) f.path: f.contents};
    expect(files.keys.any((p) => p.contains('ItemsRow')), isFalse);
    expect(files['src/main/java/group/zn/zero/prototype/config/NodesRow.java'],
        contains('record NodesRow(String code, long weight)'));
    expect(files['config/nodes.csv'], contains('"key","1"'));
  });
}

/// 捕获完整输出，验证失败时无写入调用。
class _Writer implements ProjectWriterPort {
  /// 最近一次写入候选；未调用时为空。
  GeneratedProject? project;
  @override
  Future<ProjectWriteReport> write(
      String outputDirectory, GeneratedProject project) async {
    this.project = project;
    return ProjectWriteReport(outputDirectory: outputDirectory);
  }
}
