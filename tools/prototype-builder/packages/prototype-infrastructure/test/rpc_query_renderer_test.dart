import 'dart:convert';
import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:prototype_infrastructure/src/rpc_query_renderer.dart';
import 'package:prototype_infrastructure/src/rpc_query_sources.dart';
import 'package:prototype_infrastructure/src/generated_diagnostic_logging.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

void main() {
  test('reviewed production closure and ownership are complete without Nacos',
      () async {
    final writer = _Writer();
    final b = const RpcQueryRequirementUseCase().apply(const BlueprintDocument(
        project: ProjectSpec(id: 'query', name: 'Query')));
    await RepositoryGenerationService(writer: writer).generate(
        repositoryRoot: Directory('../../../..').absolute.path,
        outputDirectory: '${Directory.systemTemp.path}/rpc-query-render-test',
        blueprint: b,
        catalog: builtInCatalog());
    final files = {for (final f in writer.project!.files) f.path: f.contents};
    expect(writer.project!.profileId, rpcQueryProfileId);
    expect(
        files.keys.any((p) => p.startsWith('vendor/zero-rpc-query/')), isTrue);
    expect(files.keys.any((p) => p.contains('vendor/zero-discovery')), isFalse);
    final dependencies = XmlDocument.parse(files['pom.xml']!)
        .rootElement
        .getElement('dependencies')!
        .findElements('dependency')
        .toList();
    expect(
        dependencies
            .where(
                (d) => d.getElement('artifactId')!.innerText == 'kafka-clients')
            .single
            .getElement('version')!
            .innerText,
        '4.2.0');
    final logging = dependencies
        .where((d) => d.getElement('groupId')!.innerText == 'org.slf4j')
        .toList();
    expect(logging.map((d) => d.getElement('artifactId')!.innerText),
        unorderedEquals(['slf4j-api', 'slf4j-simple']));
    for (final dependency in logging) {
      expect(dependency.getElement('version')!.innerText,
          diagnosticLoggingVersion);
      expect(dependency.getElement('scope')!.innerText, 'runtime');
    }
    expect(files['src/main/resources/simplelogger.properties'],
        contains('defaultLogLevel=warn'));
    expect(files['src/main/resources/simplelogger.properties'],
        contains('logFile=System.err'));
    expect(files['pom.xml'],
        isNot(contains('<artifactId>zero-rpc-query</artifactId>')));
    final report = jsonDecode(files['reports/rpc-implementation.json']!);
    expect(report['securityMaterials'], 'external-files-only');
    expect(report['quality'], generatedQualityManifest);
    expect(report['runtimeDependencies'], diagnosticLoggingDependencies);
    expect(report['diagnosticLogging']['defaultLevel'], 'warn');
    expect(report['diagnosticLogging']['traceId'],
        'not-provided-by-third-party-binding');
    expect(files['pom.xml'], contains('<id>quality</id>'));
    expect(files.keys, contains('config/checkstyle/zero-checkstyle.xml'));
    expect(files['src/main/java/group/zn/zero/prototype/RpcQueryMain.java'],
        contains('new EchoQueryService()'));
    expect(
        files.keys.any((p) =>
            p.contains('vendor/zero-ownership') ||
            p.contains('vendor/zero-data') ||
            p.contains('vendor/zero-game')),
        isFalse);
    final ownership =
        jsonDecode(files['reports/file-ownership.json']!)['files'] as List;
    expect(ownership.map((f) => f['path']).toSet(),
        files.keys.where((p) => p != 'reports/file-ownership.json').toSet());
    expect(jsonDecode(files['blueprint.json']!)['bindings'][0]['moduleId'],
        'zero-rpc-query');
  });
  test('weakened contract fails before source IO or writer', () async {
    final writer = _Writer();
    final b = const RpcQueryRequirementUseCase().apply(const BlueprintDocument(
        project: ProjectSpec(id: 'query', name: 'Query')));
    final json = jsonDecode(jsonEncode(b.toJson())) as Map<String, dynamic>;
    json['requirements']['nodes'][0]['attributes']['contract']['failurePolicy']
        ['security'] = 'none';
    await expectLater(
        RepositoryGenerationService(writer: writer).generate(
            repositoryRoot: 'missing',
            outputDirectory: 'output',
            blueprint: BlueprintDocument.fromJson(json),
            catalog: builtInCatalog()),
        throwsA(isA<ProjectGenerationException>()));
    expect(writer.project, isNull);
  });
  test(
      'RPC renderer rejects duplicate sources and conflicting Kafka coordinates',
      () async {
    final snapshot =
        await const RepositorySourceLoader(modules: rpcQueryRepositoryModules)
            .load(Directory('../../../..').absolute.path,
                selected: ['zero-rpc-query']);
    final b = const RpcQueryRequirementUseCase().apply(const BlueprintDocument(
        project: ProjectSpec(id: 'query', name: 'Query')));
    final catalog = builtInCatalog();
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: b, catalog: catalog));
    for (final bad in [
      RepositorySourceSnapshot(snapshot.modules,
          [...snapshot.files, snapshot.files.first], snapshot.manifest),
      RepositorySourceSnapshot([...snapshot.modules, snapshot.modules.first],
          snapshot.files, snapshot.manifest),
      RepositorySourceSnapshot([
        ...snapshot.modules,
        const RepositoryModule('conflict', [], externalDependencies: [
          RepositoryDependency(
              'org.apache.kafka', 'kafka-clients', '0', 'kafka.clients.version')
        ])
      ], snapshot.files, snapshot.manifest),
      for (final coordinate in [
        ['org.slf4j', 'slf4j-api'],
        ['org.slf4j', 'slf4j-simple'],
        ['ch.qos.logback', 'logback-classic'],
      ])
        RepositorySourceSnapshot([
          ...snapshot.modules,
          RepositoryModule('logging-conflict', [], externalDependencies: [
            RepositoryDependency(
                coordinate[0], coordinate[1], 'test', 'test.version')
          ])
        ], snapshot.files, snapshot.manifest),
    ]) {
      expect(() => RpcQueryProjectRenderer(bad).render(b, plan, catalog),
          throwsA(isA<ProjectGenerationException>()));
    }
  });

  test('RPC to TCP and back removes unused resources and protects user files',
      () async {
    final output = await Directory.systemTemp.createTemp('zero-rpc-switch-');
    addTearDown(() => output.delete(recursive: true));
    const empty =
        BlueprintDocument(project: ProjectSpec(id: 'switch', name: 'Switch'));
    final rpc = const RpcQueryRequirementUseCase().apply(empty);
    final tcp = const NetworkProbeRequirementUseCase().apply(empty, ['tcp']);
    final user = File('${output.path}/src/main/java/example/CustomQuery.java');
    await user.parent.create(recursive: true);
    await user.writeAsString('user extension');
    for (final b in [rpc, tcp, rpc]) {
      await RepositoryGenerationService().generate(
          repositoryRoot: Directory('../../../..').absolute.path,
          outputDirectory: output.path,
          blueprint: b,
          catalog: builtInCatalog());
      expect(
          await File(
                  '${output.path}/src/main/java/group/zn/zero/prototype/EchoQueryService.java')
              .exists(),
          identical(b, rpc));
      expect(
          await File(
                  '${output.path}/vendor/zero-rpc-query/src/main/java/group/zn/zero/rpc/query/QueryRuntime.java')
              .exists(),
          identical(b, rpc));
      final pom = await File('${output.path}/pom.xml').readAsString();
      expect(pom.contains('<artifactId>kafka-clients</artifactId>'),
          identical(b, rpc));
      expect(pom.contains('<artifactId>slf4j-simple</artifactId>'),
          identical(b, rpc));
      expect(
          await File(
                  '${output.path}/src/main/resources/simplelogger.properties')
              .exists(),
          identical(b, rpc));
      expect(await user.readAsString(), 'user extension');
    }
    final main = File(
        '${output.path}/src/main/java/group/zn/zero/prototype/EchoQueryService.java');
    final changed = '${await main.readAsString()}\n// user edit\n';
    await main.writeAsString(changed);
    await expectLater(
        RepositoryGenerationService().generate(
            repositoryRoot: Directory('../../../..').absolute.path,
            outputDirectory: output.path,
            blueprint: rpc,
            catalog: builtInCatalog()),
        throwsA(isA<Exception>()));
    expect(await main.readAsString(), changed);
    expect(await user.readAsString(), 'user extension');
  }, timeout: const Timeout(Duration(minutes: 3)));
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
