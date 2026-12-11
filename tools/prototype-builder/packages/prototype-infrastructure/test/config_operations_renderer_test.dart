import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

void main() {
  test('fixed source union has one main and rejects conflicting inputs',
      () async {
    final snapshot =
        await const RepositorySourceLoader(modules: configOperationsModules)
            .load(Directory('../../../..').absolute.path, selected: [
      'zero-gm-rest',
      'zero-hot-update',
      'zero-monitor',
      'zero-runtime-bootstrap'
    ]);
    final b = const ConfigOperationsRequirementUseCase().apply(
        const BlueprintDocument(
            project: ProjectSpec(id: 'config', name: 'Config')),
        ConfigCsvSchema.parse(configCsvExample),
        LocalOperationsSchema.parse('{}'));
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: b, catalog: builtInCatalog()));
    final project = ConfigOperationsProjectRenderer(snapshot)
        .render(b, plan, builtInCatalog());
    expect(
        project.files
            .where((f) => f.contents.contains('public static void main(')),
        hasLength(1));
    expect(
        project.files.map((f) => f.path).toSet().length, project.files.length);
    expect(project.files.singleWhere((f) => f.path == 'pom.xml').contents,
        contains('<artifactId>ops.config-local-v1</artifactId>'));
    for (final testFile in project.files.where((f) =>
        f.path.endsWith('/ConfigLiveContractTest.java') ||
        f.path.endsWith('/ConfigAuditContractTest.java'))) {
      expect(testFile.contents,
          contains('newDirectoryStream(Path.of("config"), "*.csv")'));
    }
    expect(
        project.files
            .singleWhere((f) =>
                f.path ==
                'src/test/java/group/zn/zero/prototype/gm/GmContractTest.java')
            .contents,
        contains('new GmComponent('));
    for (final source in project.files
        .where((f) => f.path.startsWith('src/') && f.path.endsWith('.java'))) {
      expect(source.contents,
          isNot(contains(RegExp(r'^import .+\.\*;$', multiLine: true))),
          reason: source.path);
    }
    expect(project.files.singleWhere((f) => f.path == 'pom.xml').contents,
        contains('<include>group/zn/zero/prototype/**/*.class</include>'));
    expect(
        project.files
            .where((f) => f.path == 'config/checkstyle/zero-checkstyle.xml'),
        hasLength(1));
    expect(
        project.files.where((f) => f.path == 'config/pmd/zero-pmd-ruleset.xml'),
        hasLength(1));
    expect(project.files.singleWhere((f) => f.path == 'pom.xml').contents,
        contains('<id>quality</id>'));
    expect(project.files.singleWhere((f) => f.path == 'pom.xml').contents,
        contains('<failThreshold>High</failThreshold>'));
    final manifest = jsonDecode(project.files
        .singleWhere((f) => f.path == 'reports/config-ops-manifest.json')
        .contents);
    expect(manifest['quality'], generatedQualityManifest);
    expect(
        manifest['configSchemaSha256'],
        sha256
            .convert(
                utf8.encode(ConfigCsvSchema.parse(configCsvExample).toText()))
            .toString());
    for (final bad in [
      RepositorySourceSnapshot(snapshot.modules,
          [...snapshot.files, snapshot.files.first], snapshot.manifest),
      RepositorySourceSnapshot([...snapshot.modules, snapshot.modules.first],
          snapshot.files, snapshot.manifest),
      RepositorySourceSnapshot([
        ...snapshot.modules,
        const RepositoryModule('conflict', [], externalDependencies: [
          RepositoryDependency(
              'org.apache.commons', 'commons-csv', '0', 'commons.csv.version')
        ])
      ], snapshot.files, snapshot.manifest),
    ]) {
      expect(
          () => ConfigOperationsProjectRenderer(bad)
              .render(b, plan, builtInCatalog()),
          throwsA(isA<ProjectGenerationException>()));
    }
  });
}
