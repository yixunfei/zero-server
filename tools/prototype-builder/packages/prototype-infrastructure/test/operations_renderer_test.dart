import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

BlueprintDocument create() => const LocalOperationsRequirementUseCase().apply(
      const BlueprintDocument(project: ProjectSpec(id: 'ops', name: '运维')),
      LocalOperationsSchema.parse('{}'),
    );

void main() {
  test('renderer emits one root and deduplicated source modules', () async {
    final snapshot = await const RepositorySourceLoader(
            modules: localOperationsRepositoryModules)
        .load(Directory('../../../..').absolute.path, selected: [
      'zero-gm-rest',
      'zero-monitor',
      'zero-runtime-bootstrap'
    ]);
    final blueprint = const RepositoryImplementationBinding().bind(
        create(),
        ArtifactSource(
          kind: SourceKind.local,
          id: 'repository.working-tree',
          version: 'test',
          digest: 'a' * 64,
          license: 'MIT',
          relativeRoot: 'vendor',
          metadata: const {'manifest': 'reports/repository-source.json'},
        ));
    final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
    final project = const LocalOperationsProjectRendererProxy()
        .render(blueprint, plan, builtInCatalog(), snapshot);
    expect(project.profileId, localOperationsProfileId);
    final manifest = jsonDecode(project.files
        .singleWhere((f) => f.path == 'reports/ops-manifest.json')
        .contents);
    final schema = project.files
        .singleWhere((f) => f.path == 'local-operations-schema.json');
    expect(manifest['schemaSha256'],
        sha256.convert(utf8.encode(schema.contents)).toString());
    expect(manifest['contract'], localOperationsContract);
    expect(manifest['quality'], generatedQualityManifest);
    final pom = project.files.singleWhere((f) => f.path == 'pom.xml').contents;
    expect(pom, contains('<id>quality</id>'));
    expect(pom, contains('<id>discard-previous-coverage</id>'));
    expect(
        pom,
        contains(
            '<excludeDefaultDirectories>true</excludeDefaultDirectories>'));
    expect(
        pom,
        contains(
            '-javaagent:target/zero-jacoco-agent.jar=destfile=target/jacoco.exec'));
    expect(pom, contains('<id>require-current-coverage</id>'));
    expect(pom, isNot(contains('<goal>prepare-agent</goal>')));
    expect(pom, contains('generated-spotbugs'));
    expect(pom, contains('<failThreshold>High</failThreshold>'));
    expect(
        pom, contains('<include>group/zn/zero/prototype/**/*.class</include>'));
    final bundle = XmlDocument.parse(pom).findAllElements('rule').singleWhere(
        (rule) => rule.getElement('element')?.innerText == 'BUNDLE');
    expect(bundle.getElement('limits'), isNotNull);
    expect(
        pom,
        contains(
            '<includeTestSourceDirectory>true</includeTestSourceDirectory>'));
    expect(pom, contains('<includeTests>true</includeTests>'));
    expect(
        pom, isNot(contains('<include>group.zn.zero.prototype.*</include>')));
    for (final path in [
      'config/checkstyle/zero-checkstyle.xml',
      'config/pmd/zero-pmd-ruleset.xml'
    ]) {
      expect(project.files.where((f) => f.path == path), hasLength(1));
      expect(
          jsonDecode(project.files
              .singleWhere((f) => f.path == 'reports/file-ownership.json')
              .contents)['files'],
          contains(predicate((dynamic value) => value['path'] == path)));
    }
    expect((manifest['capabilities'] as Map).keys,
        unorderedEquals(['ops.local.gm', 'ops.local.monitor']));
    expect(
        project.files.map((f) => f.path).toSet().length, project.files.length);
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
    final duplicate = RepositorySourceSnapshot(snapshot.modules,
        [...snapshot.files, snapshot.files.first], snapshot.manifest);
    expect(
        () => LocalOperationsProjectRenderer(duplicate)
            .render(blueprint, plan, builtInCatalog()),
        throwsA(isA<ProjectGenerationException>()));
    expect(
        project.files.where((f) =>
            f.path ==
            'src/main/java/group/zn/zero/prototype/ops/LocalOperationsMain.java'),
        hasLength(1));
    expect(
        project.files
            .where((f) => f.contents.contains('public static void main(')),
        hasLength(1));
    expect(
        jsonDecode(project.files
            .singleWhere((f) => f.path == 'reports/ops-manifest.json')
            .contents)['profile'],
        localOperationsProfileId);
  });
}

/// Test-only adapter keeps the production renderer constructor unchanged.
class LocalOperationsProjectRendererProxy {
  const LocalOperationsProjectRendererProxy();
  GeneratedProject render(BlueprintDocument b, CompositionPlan p,
          CatalogSnapshot c, RepositorySourceSnapshot s) =>
      LocalOperationsProjectRenderer(s).render(b, p, c);
}
