import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:test/test.dart';

import '../tool/network_acceptance_config.dart';
import '../tool/owner_acceptance_config.dart';
import '../tool/owner_acceptance_fixtures.dart';
import '../tool/owner_acceptance_project.dart';
import '../tool/owner_acceptance_runner.dart';
import '../tool/prepare_owner_acceptance.dart';
import 'owner_acceptance_fixture.dart';

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('owner-acceptance-test-');
  });
  tearDown(() async {
    expect(
        path.isWithin(await Directory.systemTemp.resolveSymbolicLinks(),
            await root.resolveSymbolicLinks()),
        isTrue);
    await root.delete(recursive: true);
  });

  test('exact profiles use shared readiness and reject mismatched discovery',
      () {
    for (final nacos in [false, true]) {
      final id =
          nacos ? 'ownership.kafka-nacos-v1' : 'ownership.kafka-static-v1';
      expect(
          OwnerAcceptanceProfile.resolve(id, ownerFixtureBlueprint(nacos)).mode,
          nacos ? 'nacos' : 'static');
      expect(
          () =>
              OwnerAcceptanceProfile.resolve(id, ownerFixtureBlueprint(!nacos)),
          throwsA(isA<NetworkAcceptanceFailure>()));
    }
    expect(
        () => OwnerAcceptanceProfile.resolve(
            'other', ownerFixtureBlueprint(false)),
        throwsA(isA<NetworkAcceptanceFailure>()));
  });

  test(
      'Nacos oracle is selected only by its profile; user rule stays public and client-free',
      () {
    final static = ownerAcceptanceFiles('static');
    final nacos = ownerAcceptanceFiles('nacos');
    expect(
        static.keys
            .any((file) => file.endsWith('OwnerAcceptanceDiscovery.java')),
        isFalse);
    expect(
        nacos.keys
            .any((file) => file.endsWith('OwnerAcceptanceDiscovery.java')),
        isTrue);
    final normalizer = static['src/main/java/example/NormalizeStateMain.java']!;
    expect(normalizer, contains('OwnerStateMain.run(normalized)'));
    expect(normalizer, isNot(contains('Executor')));
    expect(normalizer, isNot(contains('KafkaRpcAdapter')));
  });

  test(
      'strict settings reject literal secrets, unknown roles, missing refs and arbitrary commands',
      () async {
    final settings = await createOwnerFixtureSettings(root);
    final original =
        jsonDecode(await settings.readAsString()) as Map<String, dynamic>;
    for (final invalid in [
      {...original, 'password': 'must-not-echo'},
      {...original, 'timeoutSeconds': 301},
      {...original, 'controlled': 'true'},
      {
        ...original,
        'configurations': {'providerA': '/missing'}
      },
      {
        ...original,
        'negativeConfigurations': {'arbitrary': '/missing'}
      },
      {
        ...original,
        'kafka': {'command': 'delete everything'}
      }
    ]) {
      await settings.writeAsString(jsonEncode(invalid));
      await expectLater(OwnerAcceptanceConfig.load(settings.path),
          throwsA(isA<NetworkAcceptanceFailure>()));
    }
  });

  test(
      'local subprocess fixture verifies default orchestration and natural EOF without middleware',
      () async {
    final settings = await createOwnerFixtureSettings(root);
    final script = File(path.join(root.path, 'fixture.dart'));
    await script.writeAsString(ownerFixtureProcess);
    final evidence = await Directory(path.join(root.path, 'evidence')).create();
    final runner = OwnerAcceptanceRunner(settings.path, evidence,
        adapter: OwnerFixtureAdapter(script.path));
    expect(await runner.execute(), 0,
        reason: '${runner.error}; ${runner.checks}');
    for (final name in [
      'unicode-routing',
      'second-resource-isolation',
      'explicit-replay',
      'request-conflict',
      'version-conflict',
      'graceful-close',
      'new-incarnation',
      'live-lease-not-preempted',
      'final-close',
      'absent-provider'
    ]) {
      expect(runner.checks[name]!['status'], 'passed', reason: name);
    }
    expect(runner.checks['unknown-result']!['status'], 'not-executed');
    expect(runner.session!.children.every((child) => child.exited), isTrue);
    expect(
        runner.session!.commands.every(
            (command) => command['termination'] != 'task-owned-cleanup-stop'),
        isTrue);
  });

  test(
      'changed managed blueprint and external material inside project fail before process start',
      () async {
    final settings = await createOwnerFixtureSettings(root);
    final blueprint = File(path.join(root.path, 'provider/blueprint.json'));
    final original = await blueprint.readAsString();
    await blueprint.writeAsString('$original ');
    final runner = OwnerAcceptanceRunner(settings.path,
        await Directory(path.join(root.path, 'changed')).create());
    expect(await runner.execute(), 1);
    expect(runner.session?.commands ?? [], isEmpty);
    await blueprint.writeAsString(original);
    final json =
        jsonDecode(await settings.readAsString()) as Map<String, dynamic>;
    final config = File((json['configurations'] as Map)['callerA'] as String);
    final inside = File(path.join(root.path, 'provider/secret.properties'));
    await inside.writeAsString(await config.readAsString());
    (json['configurations'] as Map)['callerA'] = inside.path;
    await settings.writeAsString(jsonEncode(json));
    final second = OwnerAcceptanceRunner(settings.path,
        await Directory(path.join(root.path, 'inside')).create());
    expect(await second.execute(), 1);
    expect(second.session?.commands ?? [], isEmpty);
  });

  test(
      'cancellation cannot hide secret output and logs withhold leaked contents',
      () async {
    final settings = await createOwnerFixtureSettings(root);
    final script = File(path.join(root.path, 'fixture.dart'));
    await script.writeAsString(ownerFixtureProcess);
    final evidence = await Directory(path.join(root.path, 'evidence')).create();
    final runner = OwnerAcceptanceRunner(settings.path, evidence,
        adapter: OwnerFixtureAdapter(script.path,
            leak: 'safe-fixture-password-canary-123456'));
    final future = runner.execute();
    while (runner.session?.children.isNotEmpty != true)
      await Future<void>.delayed(const Duration(milliseconds: 10));
    final child = runner.session!.children.first;
    await child.process
        .waitForOutput((line) => line.text.startsWith('OWNER_READY '));
    runner.cancel();
    expect(await future, 1);
    final all = (await evidence
            .list()
            .where((entity) => entity is File)
            .cast<File>()
            .asyncMap((file) => file.readAsString())
            .toList())
        .join();
    expect(all, isNot(contains('safe-fixture-password-canary-123456')));
    expect(all, contains('OUTPUT_WITHHELD_SECRET_DETECTED'));
  });

  test(
      'CLI rejects existing output and generated-project evidence even with invalid settings',
      () async {
    final settings = await createOwnerFixtureSettings(root);
    await settings.writeAsString('{"password":"must-not-echo"}');
    final output = path.join(root.path, 'provider/evidence');
    final result = await Process.run(Platform.resolvedExecutable,
        ['run', 'tool/run_owner_acceptance.dart', settings.path, output]);
    expect(result.exitCode, 2);
    expect(await Directory(output).exists(), isFalse);
    expect(
        '${result.stdout}${result.stderr}', isNot(contains('must-not-echo')));
    final existing = await Directory(path.join(root.path, 'existing')).create();
    final canary = File(path.join(existing.path, 'user.txt'));
    await canary.writeAsString('preserved');
    final duplicate = await Process.run(Platform.resolvedExecutable, [
      'run',
      'tool/run_owner_acceptance.dart',
      settings.path,
      existing.path
    ]);
    expect(duplicate.exitCode, 2);
    expect(await canary.readAsString(), 'preserved');
  });

  test(
      'preparer refuses any existing output before creating its peer or modifying input',
      () async {
    final settings = await createOwnerFixtureSettings(root);
    final existing = await Directory(path.join(root.path, 'existing')).create();
    final next = path.join(root.path, 'must-not-create');
    await expectLater(
        OwnerAcceptancePreparer().prepare(path.join(root.path, 'provider'),
            path.join(root.path, 'caller'), existing.path, next),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(await Directory(next).exists(), isFalse);
    expect(await settings.exists(), isTrue);
  });
}
