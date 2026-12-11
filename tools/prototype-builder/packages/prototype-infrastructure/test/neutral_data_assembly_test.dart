import 'dart:convert';
import 'dart:io';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

/// 通用数据provider与HTTP选择的真实文件切换，不依赖外部服务。
void main() {
  test(
      'Mongo and memory, in-process and HTTP switch without business closure or lost user files',
      () async {
    final output =
        await Directory.systemTemp.createTemp('zero-neutral-data-switch-');
    addTearDown(() => output.delete(recursive: true));
    final user = File('${output.path}/src/main/java/example/UserWorkflow.java');
    await user.parent.create(recursive: true);
    await user.writeAsString('user-owned');
    for (final selection in [
      ('mongo', false),
      ('mongo', true),
      ('json', false),
      ('json', true),
      ('mongo', false)
    ]) {
      final provider = selection.$1;
      final http = selection.$2;
      final blueprint = BlueprintDocument(
          project: const ProjectSpec(id: 'switch-data', name: 'Switch Data'),
          architecture: ArchitectureBlueprint(regions: const [
            BlueprintObject(
                id: 'region.local',
                kind: 'region',
                name: 'Local',
                scope: ScopeKind.realm)
          ], components: const [
            BlueprintObject(
                id: 'store',
                kind: 'component',
                name: 'Store',
                scope: ScopeKind.component)
          ], dataDomains: [
            BlueprintObject(
                id: 'data.players',
                kind: 'dataDomain',
                name: 'Players',
                scope: ScopeKind.dataDomain,
                attributes: {
                  'store': provider,
                  'implementationRef': 'zero-data-$provider',
                  'generationMode': 'runtime',
                  'componentRef': 'store',
                  'regionScope': 'global',
                  'regions': ['region.local'],
                  'writeRegion': 'region.local',
                  if (http) 'httpApiRef': 'zero-data-json-http',
                  if (http) 'httpAuthentication': 'service-bearer'
                })
          ]));
      await RepositoryGenerationService().generate(
          repositoryRoot: Directory('../../../..').absolute.path,
          outputDirectory: output.path,
          blueprint: blueprint,
          catalog: builtInCatalog());
      final source = jsonDecode(
          await File('${output.path}/reports/repository-source.json')
              .readAsString());
      final modules = (source['modules'] as List).map((m) => m['id']).toSet();
      expect(
          modules.any((m) =>
              m.startsWith('zero-game') ||
              m == 'zero-player' ||
              m == 'zero-room'),
          isFalse);
      expect(modules.contains('zero-data-mongo'), provider == 'mongo');
      expect(modules.contains('zero-net'), http);
      expect(modules.contains('zero-runtime-bootstrap'), http);
      expect(
          source['modules'].any((m) =>
              m.containsKey('excludedSourceSubtrees') ||
              m.containsKey('excludedDependencies')),
          isFalse);
      final deps = (source['externalDependencies'] as List)
          .map((d) => '${d['groupId']}:${d['artifactId']}')
          .toList();
      expect(deps.toSet().length, deps.length);
      expect(
          await File(
                  '${output.path}/src/main/java/group/zn/zero/prototype/DocumentHttpServer.java')
              .exists(),
          http);
      expect(
          await File(
                  '${output.path}/src/test/java/group/zn/zero/prototype/MongoDataContractTest.java')
              .exists(),
          provider == 'mongo');
      expect(
          await File('${output.path}/config/pmd/zero-pmd-ruleset.xml').exists(),
          provider == 'mongo');
      expect(await user.readAsString(), 'user-owned');
    }
    final managed = File(
        '${output.path}/src/main/java/group/zn/zero/prototype/MongoJsonDocumentService.java');
    final prior = await managed.readAsString();
    await managed.writeAsString('$prior\n// user change\n');
    final changed = await managed.readAsString();
    // 同一蓝图的受管修改由通用writer统一拒绝，不将其视为provider迁移。
    final blueprint = const BlueprintCodec()
        .decode(await File('${output.path}/blueprint.json').readAsString());
    await expectLater(
        RepositoryGenerationService().generate(
            repositoryRoot: Directory('../../../..').absolute.path,
            outputDirectory: output.path,
            blueprint: blueprint,
            catalog: builtInCatalog()),
        throwsA(isA<Exception>()));
    expect(await managed.readAsString(), changed);
    expect(await user.readAsString(), 'user-owned');
  }, timeout: const Timeout(Duration(minutes: 5)));
}
