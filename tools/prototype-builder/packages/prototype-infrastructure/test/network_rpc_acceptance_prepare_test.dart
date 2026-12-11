import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

import '../tool/network_acceptance_config.dart';
import '../tool/network_rpc_acceptance_config.dart';
import '../tool/network_rpc_acceptance_fixtures.dart';
import '../tool/prepare_network_rpc_acceptance.dart';
import 'network_rpc_acceptance_fixture.dart';

class _FailSecondService extends RepositoryGenerationService {
  var calls = 0;
  @override
  Future<ProjectWriteReport> generate(
      {required String repositoryRoot,
      required String outputDirectory,
      required BlueprintDocument blueprint,
      required CatalogSnapshot catalog}) async {
    calls++;
    if (calls == 2) {
      await Directory(outputDirectory).create(recursive: true);
      await File(path.join(outputDirectory, 'partial.txt'))
          .writeAsString('preserve partial output');
      throw const ProjectGenerationException('secret-canary-never-echo');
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
    root = await Directory.systemTemp.createTemp('network-rpc-prepare-');
  });
  tearDown(() async {
    final actual = await root.resolveSymbolicLinks();
    final allowed = await Directory.systemTemp.resolveSymbolicLinks();
    expect(path.isWithin(allowed, actual), isTrue);
    await root.delete(recursive: true);
  });

  Future<String> template(String profile) async {
    final target = path.join(root.path, 'template');
    await RepositoryGenerationService().generate(
        repositoryRoot: repository,
        outputDirectory: target,
        blueprint: networkRpcFixtureBlueprint(profile),
        catalog: builtInCatalog());
    return target;
  }

  test(
      'controlled protocol settings are strict and match the configured response',
      () {
    final base = {
      'providerMainClass': networkRpcUserMain,
      'callerMainClass': networkRpcUserMain,
      'request': 'hello',
      'expectedResponse': 'OK\nclient:user:hello',
      'controlled': {'responsePrefix': 'client:user:'}
    };
    expect(NetworkRpcUserScenario.fromJson(base).controlledResponsePrefix,
        'client:user:');
    for (final value in [
      {...base, 'controlled': true},
      {
        ...base,
        'controlled': {'responsePrefix': '', 'command': 'arbitrary'}
      },
      {
        ...base,
        'controlled': {'responsePrefix': 'bad\nline'}
      },
      {
        ...base,
        'controlled': {'responsePrefix': 'x' * 513}
      },
      {...base, 'expectedResponse': 'OK\nwrong'}
    ]) {
      expect(() => NetworkRpcUserScenario.fromJson(value),
          throwsA(isA<NetworkAcceptanceFailure>()));
    }
  });

  for (final id in [
    networkRpcQueryProfileId,
    networkRpcMonitorProfileId,
    networkRpcConfigProfileId,
    networkRpcConfigMonitorProfileId
  ]) {
    test(
        '$id prepares unmanaged user factories and preserves regeneration/switch protections',
        () async {
      final source = await template(id);
      final provider = path.join(root.path, 'provider');
      final caller = path.join(root.path, 'caller');
      final result = await NetworkRpcAcceptancePreparer()
          .prepare(repository, source, provider, caller);
      expect(result['profile'], id);
      final original = networkRpcFixtureBlueprint(id);
      final descriptor = NetworkRpcAcceptanceProfile.resolve(id, original);
      final expected = networkRpcUserFiles(descriptor);
      for (final output in [provider, caller]) {
        final ownership = OwnershipManifest.fromJson(jsonDecode(await File(
                path.join(output, '.prototype-builder', 'ownership.json'))
            .readAsString()) as Map<String, dynamic>);
        expect(ownership.files.any((file) => expected.containsKey(file.path)),
            isFalse);
        final marker = jsonDecode(
            await File(path.join(output, 'network-rpc-user.json'))
                .readAsString()) as Map;
        final user = NetworkRpcUserScenario.fromJson(marker['user']);
        expect(user.providerMainClass, networkRpcUserMain);
        expect(user.controlledResponsePrefix, isNotNull);
        final extension = File(path.join(output, expected.keys.first));
        final changedUser =
            '${await extension.readAsString()}\n// user preserved\n';
        await extension.writeAsString(changedUser);
        await RepositoryGenerationService().generate(
            repositoryRoot: repository,
            outputDirectory: output,
            blueprint: original,
            catalog: builtInCatalog());
        expect(await extension.readAsString(), changedUser);
        final managed = File(path.join(output, 'pom.xml'));
        final originalPom = await managed.readAsString();
        await managed
            .writeAsString('$originalPom\n<!-- user changed managed file -->');
        await expectLater(
            RepositoryGenerationService().generate(
                repositoryRoot: repository,
                outputDirectory: output,
                blueprint: original,
                catalog: builtInCatalog()),
            throwsA(isA<ProjectGenerationException>()));
        expect(await extension.readAsString(), changedUser);
        await managed.writeAsString(originalPom);
        final probe = const NetworkProbeRequirementUseCase()
            .apply(BlueprintDocument(project: original.project), ['tcp']);
        await RepositoryGenerationService().generate(
            repositoryRoot: repository,
            outputDirectory: output,
            blueprint: probe,
            catalog: builtInCatalog());
        expect(
            await File(path.join(output, 'src/main/java',
                    '${descriptor.mainClass.replaceAll('.', '/')}.java'))
                .exists(),
            isFalse);
        expect(await extension.readAsString(), changedUser);
      }
    }, timeout: const Timeout(Duration(minutes: 2)));
  }

  test(
      'preflight rejects all existing/overlapping/linked targets before creating either project',
      () async {
    final source = await template(networkRpcQueryProfileId);
    final first = path.join(root.path, 'new-provider');
    final existing = await Directory(path.join(root.path, 'existing')).create();
    final sentinel = File(path.join(existing.path, 'user.txt'));
    await sentinel.writeAsString('keep');
    for (final pair in [
      [first, existing.path],
      [first, path.join(first, 'caller')],
      [path.join(repository, 'unexpected-user-project'), first],
      [first, path.join(source, 'unexpected-user-project')],
      [root.path, first]
    ]) {
      await expectLater(
          NetworkRpcAcceptancePreparer()
              .prepare(repository, source, pair[0], pair[1]),
          throwsA(isA<NetworkAcceptanceFailure>()));
      expect(await Directory(first).exists(), isFalse);
      expect(await sentinel.readAsString(), 'keep');
    }
    final linked = Link(path.join(root.path, 'linked-parent'));
    await linked.create(existing.path);
    await expectLater(
        NetworkRpcAcceptancePreparer().prepare(
            repository, source, first, path.join(linked.path, 'new-caller')),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(await Directory(first).exists(), isFalse);
    expect(await Directory(path.join(existing.path, 'new-caller')).exists(),
        isFalse);
  });

  test(
      'changed template is refused and generation failure preserves both completed and partial outputs',
      () async {
    final source = await template(networkRpcQueryProfileId);
    final managed = File(path.join(source, 'pom.xml'));
    final original = await managed.readAsString();
    await managed.writeAsString('$original changed');
    final provider = path.join(root.path, 'provider');
    final caller = path.join(root.path, 'caller');
    await expectLater(
        NetworkRpcAcceptancePreparer()
            .prepare(repository, source, provider, caller),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(await Directory(provider).exists(), isFalse);
    await managed.writeAsString(original);
    final failing = _FailSecondService();
    await expectLater(
        NetworkRpcAcceptancePreparer(service: failing)
            .prepare(repository, source, provider, caller),
        throwsA(isA<ProjectGenerationException>()));
    expect(failing.calls, 2);
    expect(await File(path.join(provider, 'network-rpc-user.json')).exists(),
        isTrue);
    expect(await File(path.join(caller, 'partial.txt')).readAsString(),
        'preserve partial output');
  });
}
