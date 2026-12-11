import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

import '../tool/network_acceptance_config.dart';
import '../tool/rpc_acceptance_profile.dart';
import '../tool/rpc_acceptance_runner.dart';
import 'rpc_acceptance_fixture.dart';

class _FaultAdapter extends RpcFixtureAdapter {
  final bool failRecovery;
  bool paused = false;
  final pauseEntered = Completer<void>();
  final releasePause = Completer<void>();
  _FaultAdapter(super.script, this.failRecovery);

  @override
  Future<ProcessRunResult> run(String executable, List<String> arguments,
      {required String workingDirectory,
      Duration timeout = const Duration(minutes: 10),
      Map<String, String>? environment}) async {
    expect(executable, 'docker');
    final operation = arguments[2];
    var output = '';
    var code = 0;
    if (operation == 'context')
      output = jsonEncode([
        {
          'Name': 'fixture-local',
          'Endpoints': {
            'docker': {'Host': 'npipe:////./pipe/rpcFixture'}
          }
        }
      ]);
    else if (operation == 'inspect')
      output = jsonEncode([
        {
          'Id': 'f' * 64,
          'Config': {
            'Env': ['PRIVATE=must-not-record-inspect'],
            'Labels': {
              'com.docker.compose.project': 'fixture-owned',
              'com.docker.compose.service': 'kafka'
            }
          },
          'State': {'Running': true, 'Paused': paused}
        }
      ]);
    else if (operation == 'pause') {
      paused = true;
      pauseEntered.complete();
      await releasePause.future;
    } else if (operation == 'unpause') {
      if (failRecovery)
        code = 1;
      else
        paused = false;
    } else
      fail('unexpected Docker operation');
    return ProcessRunResult(
        executable: executable,
        arguments: arguments,
        exitCode: code,
        timedOut: false,
        stdout: output,
        stderr: 'must-not-record-inspect',
        elapsed: Duration.zero);
  }
}

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('rpc-runner-test-');
  });
  tearDown(() async {
    final resolved = await root.resolveSymbolicLinks();
    final allowed = await Directory.systemTemp.resolveSymbolicLinks();
    expect(path.isWithin(allowed, resolved), isTrue);
    await root.delete(recursive: true);
  });

  test(
      'two standalone descriptors use shared readiness and exact monitor arguments',
      () {
    for (final monitor in [false, true]) {
      final id = monitor ? rpcMonitorProfileId : rpcQueryProfileId;
      final profile =
          RpcAcceptanceProfile.resolve(id, rpcFixtureBlueprint(monitor));
      expect(profile.monitor, monitor);
      expect(profile.arguments('caller', input: 'file'),
          ['caller', if (monitor) '0', 'file']);
    }
    expect(
        () =>
            RpcAcceptanceProfile.resolve('unknown', rpcFixtureBlueprint(false)),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(
        () => RpcAcceptanceProfile.resolve(
            rpcMonitorProfileId, rpcFixtureBlueprint(false)),
        throwsA(isA<NetworkAcceptanceFailure>()));
    final json = rpcFixtureBlueprint(false).toJson();
    ((json['requirements'] as Map)['nodes'] as List).first['decision'] =
        'pending';
    expect(
        () => RpcAcceptanceProfile.resolve(
            rpcQueryProfileId, BlueprintDocument.fromJson(json)),
        throwsA(isA<NetworkAcceptanceFailure>()));
  });

  for (final monitor in [false, true]) {
    test(
        'standalone monitor=$monitor orchestration uses local Dart fixture only and preserves original checks',
        () async {
      final settings = await createRpcFixtureSettings(root, monitor: monitor);
      final script = File(path.join(root.path, 'fixture.dart'));
      await script.writeAsString(rpcFixtureJava);
      final evidence =
          await Directory(path.join(root.path, 'evidence')).create();
      final runner = RpcAcceptanceRunner(settings.path, evidence,
          adapter: RpcFixtureAdapter(script.path, monitor: monitor));
      expect(await runner.execute(), 0,
          reason: '${runner.error}; ${runner.checks}');
      for (final name in [
        'unicode',
        'empty',
        'maximum',
        'unknown-result',
        'user-normal',
        'business-error',
        'absent-provider',
        'default-close'
      ]) {
        expect(runner.checks[name]!['status'], 'passed', reason: name);
      }
      expect(runner.checks['monitor-jvm-fresh']!['status'],
          monitor ? 'passed' : 'not-executed');
      expect(runner.checks['monitor-during-unknown']!['status'],
          monitor ? 'passed' : 'not-executed');
      expect(runner.processes.every((process) => process.finished), isTrue);
      expect(runner.commands.every((command) => command['cleanupStop'] != true),
          isTrue);
      if (monitor)
        expect(
            runner.commands
                .where((command) => command.containsKey('monitorPort'))
                .every((command) => command['monitorPortReleased'] == true),
            isTrue);
      final report =
          await File(path.join(evidence.path, 'report.json')).readAsString();
      expect(report, isNot(contains('A' * 48)));
    });
  }

  test(
      'different selected profiles, changed managed sources and linked metadata fail before Java',
      () async {
    final settings = await createRpcFixtureSettings(root);
    final script = File(path.join(root.path, 'fixture.dart'));
    await script.writeAsString(rpcFixtureJava);
    final blueprint = File(path.join(root.path, 'provider', 'blueprint.json'));
    final original = await blueprint.readAsString();
    await blueprint.writeAsString('$original ');
    Future<RpcAcceptanceRunner> run(String name) async {
      final evidence = await Directory(path.join(root.path, name)).create();
      final runner = RpcAcceptanceRunner(settings.path, evidence,
          adapter: RpcFixtureAdapter(script.path));
      expect(await runner.execute(), 1);
      expect(runner.commands, isEmpty);
      return runner;
    }

    await run('changed');
    await blueprint.writeAsString(original);
    final identityFile = File(path.join(
        root.path, 'provider', '.prototype-builder', 'ownership.json'));
    final identityText = await identityFile.readAsString();
    final identity = jsonDecode(identityText) as Map<String, dynamic>;
    identity['projectId'] = 'mismatched-project-id';
    await identityFile.writeAsString(jsonEncode(identity));
    await run('identity');
    await identityFile.writeAsString(identityText);
    await createRpcFixtureProject(path.join(root.path, 'caller'), 'caller',
        monitor: true);
    await run('mismatched');
    final metadata = File(path.join(
        root.path, 'provider', '.prototype-builder', 'ownership.json'));
    final external = File(path.join(root.path, 'external.json'));
    await metadata.rename(external.path);
    await Link(metadata.path).create(external.path);
    await run('linked');
    expect(await external.exists(), isTrue);
  });

  test(
      'malformed settings cannot place evidence within an existing generated project',
      () async {
    final settings = await createRpcFixtureSettings(root);
    await settings.writeAsString('{"password":"private-must-not-echo"}');
    final output = path.join(root.path, 'provider', 'unexpected-evidence');
    final result = await Process.run(Platform.resolvedExecutable,
        ['run', 'tool/run_rpc_acceptance.dart', settings.path, output]);
    expect(result.exitCode, 2);
    expect(await Directory(output).exists(), isFalse);
    expect('${result.stdout}${result.stderr}',
        isNot(contains('private-must-not-echo')));
  });

  for (final failRecovery in [false, true]) {
    test(
        'public cancellation waits exact fake fault restoration; failure=$failRecovery',
        () async {
      final settings = await createRpcFixtureSettings(root);
      final json =
          jsonDecode(await settings.readAsString()) as Map<String, dynamic>;
      json['fault'] = {
        'context': 'fixture-local',
        'containerId': 'f' * 64,
        'composeProject': 'fixture-owned',
        'composeService': 'kafka'
      };
      await settings.writeAsString(jsonEncode(json));
      final script = File(path.join(root.path, 'fixture.dart'));
      await script.writeAsString(rpcFixtureJava);
      final adapter = _FaultAdapter(script.path, failRecovery);
      final evidence =
          await Directory(path.join(root.path, 'evidence')).create();
      final runner =
          RpcAcceptanceRunner(settings.path, evidence, adapter: adapter);
      final completion = runner.execute();
      await adapter.pauseEntered.future.timeout(const Duration(seconds: 10));
      await runner.cancel();
      adapter.releasePause.complete();
      expect(await completion, failRecovery ? 1 : 130);
      final text =
          await File(path.join(evidence.path, 'report.json')).readAsString();
      final report = jsonDecode(text) as Map;
      expect(report['status'], failRecovery ? 'failed' : 'cancelled');
      expect(report['faultRecoveryFailed'], failRecovery);
      expect(report['fault']['restored'], !failRecovery);
      expect(text, isNot(contains('must-not-record-inspect')));
    });
  }

  test(
      'raw output safety failure stays failed during cancellation and saves only redacted logs',
      () async {
    final settings = await createRpcFixtureSettings(root);
    final script = File(path.join(root.path, 'fixture.dart'));
    await script.writeAsString(rpcFixtureJava);
    final evidence = await Directory(path.join(root.path, 'evidence')).create();
    final runner = RpcAcceptanceRunner(settings.path, evidence,
        adapter: RpcFixtureAdapter(script.path, leak: 'A' * 48));
    final completion = runner.execute();
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (runner.processes.isEmpty && DateTime.now().isBefore(deadline))
      await Future<void>.delayed(const Duration(milliseconds: 10));
    await runner.processes.first.managed.waitForOutput(
        (line) => line.text == 'A' * 48,
        timeout: const Duration(seconds: 5));
    await runner.cancel();
    expect(await completion, 1);
    expect(runner.checks['no-secret-output']!['status'], 'failed');
    await for (final file in evidence.list())
      if (file is File)
        expect(await file.readAsString(), isNot(contains('A' * 48)));
  });
}
