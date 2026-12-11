import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

import '../tool/prepare_wallet_delivery_acceptance.dart';
import '../tool/wallet_delivery_acceptance_config.dart';
import '../tool/wallet_delivery_acceptance_runner.dart';

void main() {
  late Directory suite;
  late String root;
  late Map<String, dynamic> settings;
  setUpAll(() async {
    suite =
        await Directory.systemTemp.createTemp('zero-wallet-delivery-boundary-');
    root = path.join(suite.path, 'project');
    var blueprint = const RoomLifecycleRequirementUseCase().addTo(
        const BlueprintDocument(
            project: ProjectSpec(
                id: 'delivery-boundary', name: 'Delivery boundary')));
    blueprint = const AccountAccessRequirementUseCase().addTo(blueprint);
    blueprint = const WalletLedgerRequirementUseCase().addTo(blueprint);
    blueprint = const WalletOutboxDeliveryRequirementUseCase().addTo(blueprint);
    await RepositoryGenerationService().generate(
        repositoryRoot: Directory('../../../..').absolute.path,
        outputDirectory: root,
        blueprint: blueprint,
        catalog: builtInCatalog());
    for (final name in [
      'LoginServer',
      'PrototypeServer',
      'WalletOutboxRuntime',
      'WalletOutboxAdmin'
    ]) {
      final file = File(path.join(
          root, 'target/classes/group/zn/zero/prototype/$name.class'));
      await file.parent.create(recursive: true);
      await file
          .writeAsBytes([0]); // Synthetic metadata; no Java/provider claim.
    }
    final userClass = File(path.join(
        root, 'target/classes/example/acceptance/WalletRewardService.class'));
    await userClass.parent.create(recursive: true);
    await userClass.writeAsBytes([0]);
    final jar = File(path.join(root, 'target/dependency/fixture.jar'));
    await jar.parent.create(recursive: true);
    await jar.writeAsBytes([0]);
    final mongo = File(path.join(suite.path, 'mongo.properties'));
    await mongo.writeAsString(
        'ZERO_MONGO_URI=mongodb://synthetic:synthetic-canary@127.0.0.1:27017/?replicaSet=rs0\n'
        'ZERO_MONGO_DATABASE=synthetic\nZERO_OUTBOX_SOURCE_ID=synthetic-source\n');
    final certificate = File(path.join(suite.path, 'ca.pem'));
    await certificate.writeAsString('synthetic-certificate-no-provider');
    final kafka = File(path.join(suite.path, 'kafka.properties'));
    await kafka.writeAsString(
        'security.protocol=SASL_SSL\nsasl.mechanism=PLAIN\n'
        'sasl.jaas.config=org.apache.kafka.common.security.plain.PlainLoginModule required '
        'username="synthetic" password="synthetic-canary";\nssl.truststore.type=PEM\n'
        'ssl.truststore.location=${certificate.path.replaceAll('\\', '/')}\n'
        'ssl.endpoint.identification.algorithm=https\n');
    settings = {
      'generatedDirectory': root,
      'environmentFile': mongo.path,
      'kafkaPropertiesFile': kafka.path,
      'kafkaAdminPropertiesFile': kafka.path,
      'bootstrapServers': '127.0.0.1:39095',
      'topic': 'zero.acceptance.wallet.${'a' * 32}'
    };
  });
  tearDownAll(() async => suite.delete(recursive: true));

  test(
      'strict reference settings reject secrets, commands, ambiguous identities and budgets',
      () {
    final parsed = WalletDeliverySettings.fromJson(settings);
    expect(parsed.group, '${parsed.topic}.projection');
    for (final invalid in [
      {'password': 'private-canary'},
      {'command': 'java'},
      {'timeoutSeconds': 999},
      {'environmentFile': null},
      {'generatedDirectory': 'relative'},
      {'topic': 'existing-user-topic'},
      {'topic': 'zero.acceptance.wallet.${'a' * 31}'},
      {'bootstrapServers': 'user:private-canary@127.0.0.1:39095'},
      {'bootstrapServers': '127.0.0.1:65536'},
      {'controlled': 'true'},
      {'negativeKafkaPropertiesFile': 'relative'},
      {'negativeMongoEnvironmentFile': 'relative'},
      {
        'kafkaFault': {'containerId': 'short'}
      },
    ]) {
      expect(() => WalletDeliverySettings.fromJson({...settings, ...invalid}),
          throwsA(anything));
    }
  });

  test(
      'properties reject unselected provider keys and Java properties ambiguity without echo',
      () {
    for (final content in [
      'ZERO_MONGO_URI=x\nZERO_POSTGRES_PASSWORD=private-canary',
      'ZERO_MONGO_URI=x\nZERO_MONGO_URI=y',
      'ZERO_MONGO_URI=x\\\ny',
      'ZERO_MONGO_URI=',
      'ZERO_MONGO_URI=x\x00private-canary',
    ]) {
      expect(
          () => parseWalletDeliveryProperties(content, walletDeliveryMongoKeys),
          throwsA(
              predicate((failure) => !'$failure'.contains('private-canary'))));
    }
  });

  test(
      'selected materials retain references and hashes while workers borrow no admin, PG or Redis',
      () async {
    final configuration = WalletDeliverySettings.fromJson(settings);
    final materials = await WalletDeliveryMaterials.load(
        configuration, path.join(suite.path, 'new-evidence'));
    final worker = materials.worker(configuration, 'worker');
    expect(
        worker.keys.any((key) =>
            key.contains('REDIS') ||
            key.contains('POSTGRES') ||
            key.contains('ADMIN')),
        isFalse);
    expect(worker['ZERO_OUTBOX_KAFKA_PROPERTIES_FILE'],
        configuration.kafkaPropertiesFile);
    expect(
        materials.fixture(
            configuration)['ZERO_ACCEPTANCE_ADMIN_KAFKA_PROPERTIES_FILE'],
        configuration.kafkaAdminPropertiesFile);
    expect(jsonEncode(materials.report), isNot(contains('synthetic-canary')));
    expect(materials.secrets, contains('synthetic-canary'));
    await materials.verifyUnchanged();
  });

  test('changed external configuration fails final provenance check', () async {
    final copy = File(path.join(suite.path, 'changed.properties'));
    await copy.writeAsString(
        await File(settings['environmentFile'] as String).readAsString());
    final configuration = WalletDeliverySettings.fromJson(
        {...settings, 'environmentFile': copy.path});
    final materials = await WalletDeliveryMaterials.load(
        configuration, path.join(suite.path, 'new-evidence2'));
    await copy.writeAsString('${await copy.readAsString()}# modified\n');
    await expectLater(materials.verifyUnchanged(), throwsA(anything));
  });

  test('settings provenance is recorded and an edited input is refused',
      () async {
    final file = File(path.join(suite.path, 'settings.json'));
    await file.writeAsString(jsonEncode(settings));
    final parsed = await WalletDeliverySettings.load(file.path);
    expect(parsed.settingsSha256, matches(r'^[a-f0-9]{64}$'));
    await parsed.verifyUnchanged();
    await file.writeAsString(jsonEncode({...settings, 'controlled': true}));
    await expectLater(parsed.verifyUnchanged(), throwsA(anything));
  });

  test(
      'negative authentication references retain selected identity and never enter default workers',
      () async {
    final negative = File(path.join(suite.path, 'negative-mongo.properties'));
    final original =
        await File(settings['environmentFile'] as String).readAsString();
    await negative.writeAsString(
        original.replaceAll('synthetic-canary', 'different-private-canary'));
    var configuration = WalletDeliverySettings.fromJson({
      ...settings,
      'negativeMongoEnvironmentFile': negative.path,
      'negativeKafkaPropertiesFile': settings['kafkaPropertiesFile']
    });
    final materials = await WalletDeliveryMaterials.load(
        configuration, path.join(suite.path, 'auth-evidence'));
    expect(materials.negativeMongo!['ZERO_MONGO_URI'],
        contains('different-private-canary'));
    expect(materials.worker(configuration, 'worker')['ZERO_MONGO_URI'],
        isNot(contains('different-private-canary')));
    expect(materials.secrets, contains('different-private-canary'));
    expect(jsonEncode(materials.report),
        isNot(contains('different-private-canary')));
    await negative.writeAsString(original.replaceAll(
        'ZERO_MONGO_DATABASE=synthetic', 'ZERO_MONGO_DATABASE=other-user-db'));
    await expectLater(
        WalletDeliveryMaterials.load(
            configuration, path.join(suite.path, 'auth-evidence2')),
        throwsA(anything));
  });

  test('Kafka material cannot disable TLS or hostname verification', () async {
    final file = File(path.join(suite.path, 'weakened-kafka.properties'));
    final original =
        await File(settings['kafkaPropertiesFile'] as String).readAsString();
    for (final text in [
      original.replaceAll(
          'security.protocol=SASL_SSL', 'security.protocol=PLAINTEXT'),
      original.replaceAll('algorithm=https', 'algorithm=disabled')
    ]) {
      await file.writeAsString(text);
      await expectLater(
          WalletDeliveryMaterials.load(
              WalletDeliverySettings.fromJson(
                  {...settings, 'kafkaPropertiesFile': file.path}),
              path.join(suite.path, 'no-weakened-tls')),
          throwsA(anything));
    }
  });

  test(
      'existing evidence/project overlap/provider copies are refused without touching user files',
      () async {
    final configuration = WalletDeliverySettings.fromJson(settings);
    final existing = await suite.createTemp('existing-');
    final keep = File(path.join(existing.path, 'keep.txt'));
    await keep.writeAsString('user data');
    for (final output in [
      existing.path,
      root,
      path.join(root, 'evidence'),
      suite.path
    ]) {
      await expectLater(createWalletDeliveryEvidence(configuration, output),
          throwsA(anything));
    }
    final inside = File(path.join(root, 'user-private.properties'));
    await inside.writeAsString('preserve');
    await expectLater(
        createWalletDeliveryEvidence(
            WalletDeliverySettings.fromJson(
                {...settings, 'environmentFile': inside.path}),
            path.join(suite.path, 'never-created')),
        throwsA(anything));
    expect(await keep.readAsString(), 'user data');
    expect(await inside.readAsString(), 'preserve');
  });

  test(
      'prepare preserves any existing user extension and creates no second file',
      () async {
    final user = File(path.join(root, walletDeliveryUserSources.keys.first));
    await user.parent.create(recursive: true);
    await user.writeAsString('existing user rule');
    await expectLater(prepareWalletDeliveryUser(root), throwsA(anything));
    expect(await user.readAsString(), 'existing user rule');
    expect(
        await File(path.join(root, walletDeliveryUserSources.keys.last))
            .exists(),
        isFalse);
    await user
        .delete(); // This test created and owns the synthetic canary only.
    final hashes = await prepareWalletDeliveryUser(root);
    expect(hashes.length, 2);
    expect(await user.readAsString(), contains('rewardMinor() { return 77; }'));
    await expectLater(prepareWalletDeliveryUser(root), throwsA(anything));
    expect(await user.readAsString(), contains('rewardMinor() { return 77; }'));
  });

  test(
      'fixture compile failure is retained and never reaches topic or provider stages',
      () async {
    final adapter = _ScriptAdapter(suite, blockCompile: false);
    final output = await suite.createTemp('failed-run-');
    final runner = WalletDeliveryAcceptanceRunner(
        WalletDeliverySettings.fromJson(settings), output,
        adapter: adapter);
    expect(await runner.execute(), 1);
    final report = jsonDecode(
            await File(path.join(output.path, 'report.json')).readAsString())
        as Map;
    final rows = report['stages'] as List;
    expect(
        rows.singleWhere(
            (row) => row['stage'] == 'D02-fixture-compile')['status'],
        'failed');
    expect(
        rows.singleWhere(
            (row) => row['stage'] == 'D03-new-topic-empty-wallet')['status'],
        'not-executed');
    expect((report['commands'] as List).last['exitCode'], 7);
    expect(adapter.requests.length, 2);
    expect(
        adapter.requests.every((values) => values.keys.every(
            (key) => !key.contains('POSTGRES') && !key.contains('REDIS'))),
        isTrue);
    expect(await File(path.join(output.path, 'child-2.log')).readAsString(),
        contains('synthetic compile failure'));
  });

  test(
      'public cancellation during owned compile retains cancelled and later not-executed states',
      () async {
    final adapter = _ScriptAdapter(suite, blockCompile: true);
    final output = await suite.createTemp('cancelled-run-');
    final runner = WalletDeliveryAcceptanceRunner(
        WalletDeliverySettings.fromJson(settings), output,
        adapter: adapter);
    final operation = runner.execute();
    await adapter.compileStarted.future.timeout(const Duration(seconds: 15));
    runner.cancel();
    expect(await operation.timeout(const Duration(seconds: 15)), 130);
    final report = jsonDecode(
            await File(path.join(output.path, 'report.json')).readAsString())
        as Map;
    expect(report['status'], 'cancelled');
    expect(
        (report['stages'] as List).singleWhere(
            (row) => row['stage'] == 'D02-fixture-compile')['status'],
        'cancelled');
    expect(
        (report['stages'] as List).singleWhere(
            (row) => row['stage'] == 'D04-default-dispatcher')['status'],
        'not-executed');
    expect(report['cleanupFailures'], isEmpty);
    expect((report['commands'] as List).last['termination'],
        'task-owned-cleanup-stop');
  });
}

class _ScriptAdapter extends IoProcessAdapter {
  final Directory suite;
  final bool blockCompile;
  final List<Map<String, String>> requests = [];
  final compileStarted = Completer<void>();
  _ScriptAdapter(this.suite, {required this.blockCompile});
  @override
  Future<ManagedProcess> start(String executable, List<String> arguments,
      {required String workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true}) async {
    requests.add(Map.of(environment ?? {}));
    final compile = requests.length == 2;
    final source = File(path.join(suite.path,
        'fake-${blockCompile ? 'blocked' : 'failed'}-${requests.length}.dart'));
    await source.writeAsString(compile
        ? blockCompile
            ? "import 'dart:async'; Future<void> main() async { await Completer<void>().future; }"
            : "import 'dart:io'; void main() { stderr.writeln('synthetic compile failure'); exitCode=7; }"
        : "void main() { print('DELIVERY_DIAGNOSTICS_READY factory=org.slf4j.impl.SimpleLoggerFactory'); }");
    final result = await super.start(Platform.resolvedExecutable, [source.path],
        workingDirectory: workingDirectory,
        environment: environment,
        includeParentEnvironment: includeParentEnvironment);
    if (compile) compileStarted.complete();
    return result;
  }
}
