import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

import '../tool/network_acceptance_config.dart';
import '../tool/prepare_owner_acceptance.dart';
import 'owner_acceptance_fixture.dart';

class _FailSecondOwner extends RepositoryGenerationService {
  int calls = 0;
  @override
  Future<ProjectWriteReport> generate(
      {required String repositoryRoot,
      required String outputDirectory,
      required BlueprintDocument blueprint,
      required CatalogSnapshot catalog}) async {
    if (++calls == 2) {
      await Directory(outputDirectory).create(recursive: true);
      await File(path.join(outputDirectory, 'partial.txt'))
          .writeAsString('preserve failed output');
      throw const ProjectGenerationException('injected owner failure');
    }
    return super.generate(
        repositoryRoot: repositoryRoot,
        outputDirectory: outputDirectory,
        blueprint: blueprint,
        catalog: catalog);
  }
}

void main() {
  final repository =
      path.normalize(path.join(Directory.current.path, '..', '..', '..', '..'));
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('owner-prepare-test-');
  });
  tearDown(() async {
    expect(
        path.isWithin(await Directory.systemTemp.resolveSymbolicLinks(),
            await root.resolveSymbolicLinks()),
        isTrue);
    await root.delete(recursive: true);
  });

  for (final nacos in [false, true]) {
    test(
        'real owner mode=$nacos prepares public user rule and preserves regeneration/switch boundaries',
        () async {
      final blueprint = ownerFixtureBlueprint(nacos);
      final template = path.join(root.path, 'template');
      Future<void> generate(String output, BlueprintDocument design) =>
          RepositoryGenerationService().generate(
              repositoryRoot: repository,
              outputDirectory: output,
              blueprint: design,
              catalog: builtInCatalog());
      await generate(template, blueprint);
      final provider = path.join(root.path, 'provider');
      final caller = path.join(root.path, 'caller');
      final result = await OwnerAcceptancePreparer()
          .prepare(repository, template, provider, caller);
      expect(result['profile'],
          nacos ? 'ownership.kafka-nacos-v1' : 'ownership.kafka-static-v1');
      final user = File(
          path.join(caller, 'src/main/java/example/NormalizeStateMain.java'));
      final source = await user.readAsString();
      expect(source, contains('OwnerStateMain.run(normalized)'));
      expect(source, isNot(contains('Executor')));
      final controlled = await File(path.join(
              caller, 'src/main/java/example/OwnerAcceptanceCaller.java'))
          .readAsString();
      expect(
          controlled,
          contains(nacos
              ? 'group.zn.zero.ownership.nacos.NacosOwnerPrototypeDirectory(config)'
              : 'directory = null'));
      final ownership = OwnershipManifest.fromJson(jsonDecode(
          await File(path.join(caller, '.prototype-builder/ownership.json'))
              .readAsString()) as Map<String, dynamic>);
      expect(
          ownership.files
              .any((file) => file.path.startsWith('src/main/java/example/')),
          isFalse);
      final changed = '$source\n// real user extension retained\n';
      await user.writeAsString(changed);
      await generate(caller, blueprint);
      expect(await user.readAsString(), changed);
      final managed = File(path.join(caller, 'pom.xml'));
      final original = await managed.readAsString();
      await managed.writeAsString('$original modified');
      await expectLater(generate(caller, blueprint),
          throwsA(isA<ProjectGenerationException>()));
      expect(await managed.readAsString(), '$original modified');
      expect(await user.readAsString(), changed);
      await managed.writeAsString(original);
      final switched = const NetworkProbeRequirementUseCase()
          .apply(BlueprintDocument(project: blueprint.project), ['tcp']);
      await generate(caller, switched);
      expect(
          await File(path.join(caller,
                  'src/main/java/group/zn/zero/prototype/OwnerStateMain.java'))
              .exists(),
          isFalse);
      expect(await user.readAsString(), changed);
    }, timeout: const Timeout(Duration(minutes: 2)));
  }

  test('prepare rejects source/output containment and links before generation',
      () async {
    final template = path.join(root.path, 'template');
    final next = path.join(root.path, 'never-created');
    await Directory(template).create();
    for (final output in [
      path.join(repository, 'forbidden-owner-output'),
      path.join(next, 'nested'),
      template
    ]) {
      await expectLater(
          OwnerAcceptancePreparer().prepare(repository, template, next, output),
          throwsA(isA<NetworkAcceptanceFailure>()));
      expect(await Directory(next).exists(), isFalse);
    }
    final alias = Link(path.join(root.path, 'alias'));
    await alias.create(template);
    await expectLater(
        OwnerAcceptancePreparer().prepare(
            repository, template, next, path.join(alias.path, 'child')),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(await Directory(next).exists(), isFalse);
  });

  test(
      'failure preserves first completed project and exact second partial scene',
      () async {
    final template = path.join(root.path, 'template');
    await RepositoryGenerationService().generate(
        repositoryRoot: repository,
        outputDirectory: template,
        blueprint: ownerFixtureBlueprint(false),
        catalog: builtInCatalog());
    final provider = path.join(root.path, 'provider');
    final caller = path.join(root.path, 'caller');
    final service = _FailSecondOwner();
    await expectLater(
        OwnerAcceptancePreparer(service: service)
            .prepare(repository, template, provider, caller),
        throwsA(isA<ProjectGenerationException>()));
    expect(await File(path.join(provider, 'owner-user.json')).exists(), isTrue);
    expect(await File(path.join(caller, 'partial.txt')).readAsString(),
        'preserve failed output');
    expect(service.calls, 2);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
