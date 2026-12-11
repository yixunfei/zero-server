import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

import '../tool/network_acceptance_config.dart';
import '../tool/prepare_rpc_acceptance.dart';
import '../tool/rpc_acceptance_profile.dart';
import 'rpc_acceptance_fixture.dart';

class _FailSecond extends RepositoryGenerationService {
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
      throw const ProjectGenerationException('injected failure');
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
    root = await Directory.systemTemp.createTemp('rpc-prepare-test-');
  });
  tearDown(() async {
    expect(
        path.isWithin(await Directory.systemTemp.resolveSymbolicLinks(),
            await root.resolveSymbolicLinks()),
        isTrue);
    await root.delete(recursive: true);
  });

  for (final monitor in [false, true]) {
    test(
        'real standalone template monitor=$monitor prepares correct owner and regeneration protections',
        () async {
      final blueprint = rpcFixtureBlueprint(monitor);
      final profile = RpcAcceptanceProfile.resolve(
          monitor ? rpcMonitorProfileId : rpcQueryProfileId, blueprint);
      final template = path.join(root.path, 'template');
      await RepositoryGenerationService().generate(
          repositoryRoot: repository,
          outputDirectory: template,
          blueprint: blueprint,
          catalog: builtInCatalog());
      final provider = path.join(root.path, 'provider'),
          caller = path.join(root.path, 'caller');
      final result = await RpcAcceptancePreparer()
          .prepare(repository, provider, caller, templateDirectory: template);
      expect(result['profile'], profile.id);
      final user = File(path.join(
          provider, 'src/main/java/example/rpcacceptance/CustomProvider.java'));
      final source = await user.readAsString();
      expect(source, contains('AtomicReference'));
      expect(
          source,
          monitor
              ? contains('new RpcMonitorMain(settings, service')
              : contains('new QueryRuntime(settings, service)'));
      if (monitor) expect(source, contains('var runtime = app.rpc();'));
      final ownership = OwnershipManifest.fromJson(jsonDecode(
          await File(path.join(provider, '.prototype-builder/ownership.json'))
              .readAsString()) as Map<String, dynamic>);
      expect(
          ownership.files
              .any((file) => file.path.endsWith('CustomProvider.java')),
          isFalse);
      final changed = '$source\n// user extension retained\n';
      await user.writeAsString(changed);
      await RepositoryGenerationService().generate(
          repositoryRoot: repository,
          outputDirectory: provider,
          blueprint: blueprint,
          catalog: builtInCatalog());
      expect(await user.readAsString(), changed);
      final managed = File(path.join(provider, 'pom.xml'));
      final original = await managed.readAsString();
      await managed.writeAsString('$original changed');
      await expectLater(
          RepositoryGenerationService().generate(
              repositoryRoot: repository,
              outputDirectory: provider,
              blueprint: blueprint,
              catalog: builtInCatalog()),
          throwsA(isA<ProjectGenerationException>()));
      expect(await user.readAsString(), changed);
      await managed.writeAsString(original);
      final switched = const NetworkProbeRequirementUseCase()
          .apply(BlueprintDocument(project: blueprint.project), ['tcp']);
      await RepositoryGenerationService().generate(
          repositoryRoot: repository,
          outputDirectory: provider,
          blueprint: switched,
          catalog: builtInCatalog());
      expect(
          await File(path.join(provider,
                  'src/main/java/${profile.mainClass.replaceAll('.', '/')}.java'))
              .exists(),
          isFalse);
      expect(await user.readAsString(), changed);
    }, timeout: const Timeout(Duration(minutes: 2)));
  }

  test(
      'old three-argument preparation still works and all target boundaries precede generation',
      () async {
    final provider = path.join(root.path, 'provider'),
        caller = path.join(root.path, 'caller');
    final result =
        await RpcAcceptancePreparer().prepare(repository, provider, caller);
    expect(result['profile'], rpcQueryProfileId);
    final receipt =
        await File(path.join(provider, 'rpc-user.json')).readAsString();
    final future = path.join(root.path, 'never-created');
    for (final second in [
      provider,
      path.join(future, 'nested'),
      path.join(repository, 'forbidden-output')
    ]) {
      await expectLater(
          RpcAcceptancePreparer().prepare(repository, future, second),
          throwsA(isA<NetworkAcceptanceFailure>()));
      expect(await Directory(future).exists(), isFalse);
    }
    final alias = Link(path.join(root.path, 'alias'));
    await alias.create(provider);
    await expectLater(
        RpcAcceptancePreparer()
            .prepare(repository, future, path.join(alias.path, 'nested')),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(await File(path.join(provider, 'rpc-user.json')).readAsString(),
        receipt);
    expect(await Directory(future).exists(), isFalse);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
      'partial second generation retains completed provider and exact failed scene',
      () async {
    final provider = path.join(root.path, 'provider'),
        caller = path.join(root.path, 'caller');
    final service = _FailSecond();
    await expectLater(
        RpcAcceptancePreparer(service: service)
            .prepare(repository, provider, caller),
        throwsA(isA<ProjectGenerationException>()));
    expect(await File(path.join(provider, 'rpc-user.json')).exists(), isTrue);
    expect(await File(path.join(caller, 'partial.txt')).readAsString(),
        'preserve partial output');
    expect(service.calls, 2);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
