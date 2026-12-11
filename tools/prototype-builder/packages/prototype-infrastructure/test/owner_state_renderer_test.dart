import 'dart:convert';
import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

BlueprintDocument _blueprint(bool nacos) =>
    const OwnerStateRequirementUseCase().apply(
        const BlueprintDocument(
            project: ProjectSpec(id: 'owned-state', name: 'Owned state')),
        nacos: nacos);

void main() {
  final root = Directory('../../../..').absolute.path;
  for (final nacos in [false, true]) {
    test('owned state $nacos has complete source closure, quality and binding',
        () async {
      final writer = _Writer();
      await RepositoryGenerationService(writer: writer).generate(
          repositoryRoot: root,
          outputDirectory: '${Directory.systemTemp.path}/owner-render-test',
          blueprint: _blueprint(nacos),
          catalog: builtInCatalog());
      final files = {for (final f in writer.project!.files) f.path: f.contents};
      expect(writer.project!.profileId,
          nacos ? ownerStateNacosProfileId : ownerStateStaticProfileId);
      expect(
          files.keys
              .any((p) => p.startsWith('vendor/zero-ownership-postgresql/')),
          isTrue);
      expect(files.keys.any((p) => p.startsWith('vendor/zero-ownership-rpc/')),
          isTrue);
      expect(
          files.keys.any((p) => p.startsWith('vendor/zero-discovery-nacos/')),
          nacos);
      expect(files.keys.any((p) => p.startsWith('vendor/zero-rpc-query/')),
          isFalse);
      expect(
          files.containsKey('src/main/resources/discovery-runtime.properties'),
          nacos);
      expect(files.containsKey('reports/discovery-runtime-configuration.json'),
          nacos);
      expect(files['pom.xml'], contains('<id>quality</id>'));
      expect(files['pom.xml'], contains('<artifactId>postgresql</artifactId>'));
      expect(files['pom.xml'], isNot(contains('<artifactId>zero-ownership')));
      final logging = files['src/main/resources/simplelogger.properties']!;
      expect(
          logging, contains('org.slf4j.simpleLogger.defaultLogLevel=info\n'));
      expect(logging,
          contains('org.slf4j.simpleLogger.log.org.apache.kafka=warn\n'));
      expect('org.slf4j.simpleLogger.log.org.apache.kafka='.allMatches(logging),
          hasLength(1));
      expect(
          jsonDecode(files['reports/ownership-implementation.json']!)[
              'securityMaterials'],
          'external-files-only');
      final ownership =
          jsonDecode(files['reports/file-ownership.json']!)['files'] as List;
      expect(ownership.map((f) => f['path']).toSet(),
          files.keys.where((p) => p != 'reports/file-ownership.json').toSet());
      final imported = BlueprintDocument.fromJson(
          jsonDecode(files['blueprint.json']!) as Map<String, dynamic>);
      expect(OwnerStatePlan.resolve(imported).blockers, isEmpty);
      expect(imported.bindings.single.moduleId, 'zero-ownership-prototype');
      final changedBinding =
          jsonDecode(jsonEncode(imported.toJson())) as Map<String, dynamic>;
      changedBinding['bindings'][0]
          ['generatedFiles'] = ['src/main/java/Injected.java'];
      expect(
          OwnerStatePlan.resolve(BlueprintDocument.fromJson(changedBinding))
              .blockers,
          isNotEmpty);
      final changedSource =
          jsonDecode(jsonEncode(imported.toJson())) as Map<String, dynamic>;
      changedSource['artifacts'][0]['digest'] = '0' * 64;
      await expectLater(
          RepositoryGenerationService(writer: _Writer()).generate(
              repositoryRoot: root,
              outputDirectory:
                  '${Directory.systemTemp.path}/owner-tampered-source',
              blueprint: BlueprintDocument.fromJson(changedSource),
              catalog: builtInCatalog()),
          throwsA(isA<ProjectGenerationException>()));
      final second = _Writer();
      await RepositoryGenerationService(writer: second).generate(
          repositoryRoot: root,
          outputDirectory: '${Directory.systemTemp.path}/owner-render-test',
          blueprint: imported,
          catalog: builtInCatalog());
      expect(
          {for (final f in second.project!.files) f.path: f.contents}, files);
    });
  }

  test('发现非默认值实际装配且受管，非法与未选配置在来源IO前拒绝', () async {
    final source = _blueprint(true);
    BlueprintDocument configured(int capacity, {bool nacos = true}) =>
        BlueprintDocument.fromJson({
          ...(nacos ? source : _blueprint(false)).toJson(),
          'configuration': [
            for (final entry in {
              'requestTimeoutMillis': 1237,
              'notificationCapacity': capacity
            }.entries)
              ConfigValue(
                      path: 'runtime.discovery.${entry.key}',
                      type: 'int',
                      value: entry.value,
                      unit: entry.key == 'requestTimeoutMillis' ? '毫秒' : '个',
                      source: 'user',
                      scope: ScopeKind.project)
                  .toJson(),
          ],
        });
    final writer = _Writer();
    await RepositoryGenerationService(writer: writer).generate(
        repositoryRoot: root,
        outputDirectory: '${Directory.systemTemp.path}/discovery-config-render',
        blueprint: configured(7),
        catalog: builtInCatalog());
    final files = {for (final f in writer.project!.files) f.path: f.contents};
    expect(files['src/main/resources/discovery-runtime.properties'],
        'runtime.discovery.requestTimeoutMillis=1237\nruntime.discovery.notificationCapacity=7\n');
    final report =
        jsonDecode(files['reports/discovery-runtime-configuration.json']!)
            as Map;
    expect(report['runtime.discovery.notificationCapacity']['value'], 7);
    expect(report['runtime.discovery.requestTimeoutMillis']['source'],
        contains('project:owned-state:user'));
    expect(
        files['src/main/java/group/zn/zero/prototype/OwnerStateMain.java'],
        contains(
            'NacosDiscoveryTuning.loadResource("/discovery-runtime.properties")'));
    for (final invalid in [configured(0), configured(7, nacos: false)]) {
      final never = _Writer();
      await expectLater(
          RepositoryGenerationService(writer: never).generate(
              repositoryRoot: 'missing',
              outputDirectory: 'unused',
              blueprint: invalid,
              catalog: builtInCatalog()),
          throwsA(isA<ProjectGenerationException>()));
      expect(never.project, isNull);
    }
  });

  test('weakened contract and extra settings fail before any IO', () async {
    for (final change in ['fence', 'unknown', 'acceptance', 'binding']) {
      final json = jsonDecode(jsonEncode(_blueprint(false).toJson()))
          as Map<String, dynamic>;
      final node = json['requirements']['nodes'][0];
      if (change == 'fence')
        node['attributes']['contract']['failurePolicy']['storage'] = 'none';
      if (change == 'unknown') node['attributes']['unknown'] = true;
      if (change == 'acceptance') json['requirements']['acceptanceCases'] = [];
      if (change == 'binding') json['extensions'] = {'unexpected': true};
      final writer = _Writer();
      await expectLater(
          RepositoryGenerationService(writer: writer).generate(
              repositoryRoot: 'missing',
              outputDirectory: 'output',
              blueprint: BlueprintDocument.fromJson(json),
              catalog: builtInCatalog()),
          throwsA(isA<ProjectGenerationException>()));
      expect(writer.project, isNull);
    }
  });

  test(
      'regeneration preserves new user files and rejects modified managed files',
      () async {
    final output = await Directory.systemTemp.createTemp('owner-regeneration-');
    addTearDown(() => output.delete(recursive: true));
    final service = RepositoryGenerationService();
    await service.generate(
        repositoryRoot: root,
        outputDirectory: output.path,
        blueprint: _blueprint(false),
        catalog: builtInCatalog());
    final imported = BlueprintDocument.fromJson(
        jsonDecode(await File('${output.path}/blueprint.json').readAsString())
            as Map<String, dynamic>);
    final custom = File(
        '${output.path}/src/main/java/group/zn/zero/prototype/CustomState.java');
    await custom.writeAsString('// user business extension\n');
    await service.generate(
        repositoryRoot: root,
        outputDirectory: output.path,
        blueprint: imported,
        catalog: builtInCatalog());
    expect(await custom.readAsString(), '// user business extension\n');
    final managed = File(
        '${output.path}/src/main/java/group/zn/zero/prototype/OwnerStateMain.java');
    await managed.writeAsString('// user changed managed source\n');
    await expectLater(
        service.generate(
            repositoryRoot: root,
            outputDirectory: output.path,
            blueprint: imported,
            catalog: builtInCatalog()),
        throwsA(isA<ProjectGenerationException>()));
    expect(await managed.readAsString(), '// user changed managed source\n');
  });
}

class _Writer implements ProjectWriterPort {
  GeneratedProject? project;
  @override
  Future<ProjectWriteReport> write(
      String outputDirectory, GeneratedProject project) async {
    this.project = project;
    return ProjectWriteReport(outputDirectory: outputDirectory);
  }
}
