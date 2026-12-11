import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

import '../tool/network_acceptance_config.dart';
import '../tool/network_rpc_acceptance_config.dart';
import '../tool/network_rpc_acceptance_project.dart';
import '../tool/network_rpc_acceptance_runner.dart';
import '../tool/network_rpc_acceptance_session.dart';
import 'network_rpc_acceptance_fixture.dart';

/// 只在内存模拟精确Docker身份及恢复；Java替身仍为本机Dart fixture进程。
class _FaultFixture extends NetworkRpcFixtureAdapter {
  final bool failRecovery;
  bool paused = false;
  final pauseEntered = Completer<void>();
  final releasePause = Completer<void>();
  _FaultFixture(super.script, {required this.failRecovery});
  @override
  Future<ProcessRunResult> run(String executable, List<String> arguments,
      {required String workingDirectory,
      Duration timeout = const Duration(minutes: 10),
      Map<String, String>? environment}) async {
    expect(executable, 'docker');
    final operation = arguments[2];
    var output = '';
    var code = 0;
    if (operation == 'context') {
      output = jsonEncode([
        {
          'Name': 'fixture-local',
          'Endpoints': {
            'docker': {'Host': 'npipe:////./pipe/fixtureEngine'}
          }
        }
      ]);
    } else if (operation == 'inspect') {
      output = jsonEncode([
        {
          'Id': 'f' * 64,
          'Config': {
            'Env': ['PASSWORD=inspect-secret-canary'],
            'Labels': {
              'com.docker.compose.project': 'fixture-owned',
              'com.docker.compose.service': 'kafka'
            }
          },
          'State': {'Running': true, 'Paused': paused}
        }
      ]);
    } else if (operation == 'pause') {
      paused = true;
      pauseEntered.complete();
      await releasePause.future;
    } else if (operation == 'unpause') {
      if (failRecovery)
        code = 1;
      else
        paused = false;
    } else {
      fail('unexpected Docker action');
    }
    return ProcessRunResult(
        executable: executable,
        arguments: arguments,
        exitCode: code,
        timedOut: false,
        stdout: output,
        stderr: 'inspect-secret-canary',
        elapsed: Duration.zero);
  }
}

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('network-rpc-entry-test-');
  });
  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  Map<String, dynamic> simple() => {
        'providerDirectory': path.join(root.path, 'provider'),
        'callerDirectory': path.join(root.path, 'caller'),
        'providerConfig': path.join(root.path, 'provider.properties'),
        'callerConfig': path.join(root.path, 'caller.properties'),
        'timeoutSeconds': 10
      };

  test(
      'child environment removes case aliases for inherited materials and implicit Java options',
      () {
    final parent = {
      'zero_rpc_config_file': 'private-canary',
      'Zero_Monitor_Bearer_Token': 'private-canary',
      'Java_Tool_Options': '-Dprivate=canary',
      '_java_options': '-Dprivate=canary',
      'jdk_java_options': '-Dprivate=canary',
      'java_opts': '-Dprivate=canary',
      'JAVA_OPTIONS': '-Dprivate=canary',
      'Java_Flags': '-Dprivate=canary',
      'classPath': 'untrusted',
      'PATH': 'toolchain',
      'JAVA_HOME': 'jdk',
      'NORMAL': 'keep'
    };
    expect(networkRpcChildEnvironment(parent),
        {'PATH': 'toolchain', 'JAVA_HOME': 'jdk', 'NORMAL': 'keep'});
    expect(parent['zero_rpc_config_file'], 'private-canary');
  });

  test(
      'strict settings reuse S6 paths and reject secrets, commands and partial fault targets',
      () {
    for (final json in [
      {...simple(), 'password': 'never-echo'},
      {...simple(), 'command': 'java -jar arbitrary'},
      {...simple(), 'timeoutSeconds': 0},
      {
        ...simple(),
        'callerDirectory': path.join(root.path, 'provider', 'nested')
      },
      {...simple(), 'providerConfigRoot': 'relative/path'},
      {
        ...simple(),
        'fault': {'containerId': 'short'}
      },
      {
        ...simple(),
        'user': {
          'providerMainClass': '-Dsecret=value',
          'callerMainClass': 'example.Caller',
          'request': 'x',
          'expectedResponse': 'OK\nx'
        }
      },
      {
        ...simple(),
        'user': {
          'providerMainClass': 'example.Provider',
          'callerMainClass': 'example.Caller',
          'request': 'x' * 4094,
          'expectedResponse': 'OK\nx'
        }
      },
    ]) {
      expect(
          () => NetworkRpcAcceptanceSettings.fromJson(json),
          throwsA(
              anyOf(isA<FormatException>(), isA<NetworkAcceptanceFailure>())));
    }
    expect(NetworkRpcAcceptanceSettings.fromJson(simple()).rpc.negativeConfigs,
        isEmpty);
  });

  test('four exact descriptors share readiness and preserve selected arguments',
      () {
    for (final id in [
      networkRpcQueryProfileId,
      networkRpcMonitorProfileId,
      networkRpcConfigProfileId,
      networkRpcConfigMonitorProfileId
    ]) {
      for (final transports in [
        <String>['tcp'],
        <String>['websocket'],
        <String>['tcp', 'websocket']
      ]) {
        final blueprint =
            networkRpcFixtureBlueprint(id, transports: transports);
        final profile = NetworkRpcAcceptanceProfile.resolve(id, blueprint);
        expect(profile.transports, transports);
        expect(profile.arguments('provider', 'CSV'),
            ['provider', if (profile.config) 'CSV', if (profile.monitor) '0']);
      }
    }
    final json = networkRpcFixtureBlueprint(networkRpcQueryProfileId).toJson();
    ((json['requirements'] as Map)['nodes'] as List).first['decision'] =
        'pending';
    expect(
        () => NetworkRpcAcceptanceProfile.resolve(
            networkRpcQueryProfileId, BlueprintDocument.fromJson(json)),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(
        () => NetworkRpcAcceptanceProfile.resolve(
            'unknown', networkRpcFixtureBlueprint(networkRpcQueryProfileId)),
        throwsA(isA<NetworkAcceptanceFailure>()));
  });

  test(
      'invalid or oversized settings fail safely and preserve unexecuted states',
      () async {
    const sentinel = 'private-setting-value-never-echo';
    final input = File(path.join(root.path, 'settings.json'));
    for (final text in [
      jsonEncode({...simple(), 'password': sentinel}),
      '{"secret":"$sentinel",',
      'x' * 65537
    ]) {
      await input.writeAsString(text);
      final evidence =
          await Directory(path.join(root.path, 'evidence-${text.length}'))
              .create();
      final runner = NetworkRpcAcceptanceRunner(input.path, evidence);
      expect(await runner.execute(), 1);
      final report =
          await File(path.join(evidence.path, 'report.json')).readAsString();
      expect(report, isNot(contains(sentinel)));
      final json = jsonDecode(report) as Map;
      expect(json['checks']['preflight']['status'], 'failed');
      expect(json['checks']['ready-query']['status'], 'not-executed');
      expect(json['commands'], isEmpty);
    }
  });

  test('CLI rejects existing or overlapping evidence without altering files',
      () async {
    final input = File(path.join(root.path, 'settings.json'));
    await input.writeAsString(jsonEncode(simple()));
    final preserved = File(path.join(root.path, 'old-report.json'));
    await preserved.writeAsString('old evidence');
    final existing = await Process.run(Platform.resolvedExecutable,
        ['run', 'tool/run_network_rpc_acceptance.dart', input.path, root.path]);
    expect(existing.exitCode, 2);
    expect(await preserved.readAsString(), 'old evidence');
    final forbidden =
        path.join(simple()['providerDirectory'] as String, 'evidence');
    final overlap = await Process.run(Platform.resolvedExecutable,
        ['run', 'tool/run_network_rpc_acceptance.dart', input.path, forbidden]);
    expect(overlap.exitCode, 2);
    expect(await Directory(forbidden).exists(), isFalse);
  });

  test('malformed settings cannot create evidence within a generated project',
      () async {
    final settings =
        await createNetworkRpcFixtureSettings(root, networkRpcQueryProfileId);
    final input = File(path.join(root.path, 'settings.json'));
    await input
        .writeAsString(jsonEncode({...settings, 'password': 'never-echo'}));
    final output =
        path.join(settings['callerDirectory'] as String, 'unexpected-evidence');
    final result = await Process.run(Platform.resolvedExecutable,
        ['run', 'tool/run_network_rpc_acceptance.dart', input.path, output]);
    expect(result.exitCode, 2);
    expect(await Directory(output).exists(), isFalse);
  });

  test(
      'ownership changes and symlink project aliases are rejected before processes',
      () async {
    final settings =
        await createNetworkRpcFixtureSettings(root, networkRpcQueryProfileId);
    final changed = File(
        path.join(settings['callerDirectory'] as String, 'blueprint.json'));
    final original = await changed.readAsString();
    await changed.writeAsString('$original ');
    final evidence =
        await Directory(path.join(root.path, 'changed-evidence')).create();
    final runner = NetworkRpcAcceptanceRunner(
        path.join(root.path, 'settings.json'), evidence);
    expect(await runner.execute(), 1);
    expect(runner.session!.commands, isEmpty);
    await changed.writeAsString(original);
    final alias = Link(path.join(root.path, 'caller-alias'));
    await alias.create(settings['providerDirectory'] as String);
    await File(path.join(root.path, 'settings.json')).writeAsString(
        jsonEncode({...settings, 'callerDirectory': alias.path}));
    final aliasEvidence =
        await Directory(path.join(root.path, 'alias-evidence')).create();
    final aliased = NetworkRpcAcceptanceRunner(
        path.join(root.path, 'settings.json'), aliasEvidence);
    expect(await aliased.execute(), 1);
    expect(aliased.session!.commands, isEmpty);
  });

  test('ownership metadata cannot be linked to an external dependency',
      () async {
    final settings =
        await createNetworkRpcFixtureSettings(root, networkRpcQueryProfileId);
    final provider = settings['providerDirectory'] as String;
    final metadata =
        File(path.join(provider, '.prototype-builder', 'ownership.json'));
    final outside = File(path.join(root.path, 'outside-ownership.json'));
    await metadata.rename(outside.path);
    await Link(metadata.path).create(outside.path);
    final evidence =
        await Directory(path.join(root.path, 'linked-metadata-evidence'))
            .create();
    final runner = NetworkRpcAcceptanceRunner(
        path.join(root.path, 'settings.json'), evidence);
    expect(await runner.execute(), 1);
    expect(runner.session!.commands, isEmpty);
    expect(await outside.exists(), isTrue);
  });

  test('different selected designs and unselected CSV roots are rejected',
      () async {
    final settings =
        await createNetworkRpcFixtureSettings(root, networkRpcQueryProfileId);
    await createNetworkRpcFixtureProject(
        settings['callerDirectory'] as String, networkRpcMonitorProfileId);
    final evidence =
        await Directory(path.join(root.path, 'mismatch-evidence')).create();
    final runner = NetworkRpcAcceptanceRunner(
        path.join(root.path, 'settings.json'), evidence);
    expect(await runner.execute(), 1);
    expect(runner.session!.commands, isEmpty);
    await expectLater(
        NetworkRpcAcceptanceProject.inspect(
            settings['providerDirectory'] as String,
            root.path,
            null,
            evidence.path),
        throwsA(isA<NetworkAcceptanceFailure>()));
  });

  for (final id in [
    networkRpcQueryProfileId,
    networkRpcMonitorProfileId,
    networkRpcConfigProfileId,
    networkRpcConfigMonitorProfileId
  ]) {
    test('$id runs orchestration against local Dart socket fixture only',
        () async {
      final settings = await createNetworkRpcFixtureSettings(root, id);
      final descriptor = NetworkRpcAcceptanceProfile.resolve(
          id, networkRpcFixtureBlueprint(id));
      final script = File(path.join(root.path, 'fixture.dart'));
      await script.writeAsString(networkRpcFixtureJavaReplacement);
      final adapter = NetworkRpcFixtureAdapter(script.path,
          config: descriptor.config, monitor: descriptor.monitor);
      final evidence =
          await Directory(path.join(root.path, 'evidence')).create();
      final runner = NetworkRpcAcceptanceRunner(
          path.join(root.path, 'settings.json'), evidence,
          adapter: adapter);
      final code = await runner.execute();
      expect(code, 0, reason: '${runner.error}; ${jsonEncode(runner.checks)}');
      final reportText =
          await File(path.join(evidence.path, 'report.json')).readAsString();
      final report = jsonDecode(reportText) as Map;
      expect(report['checks']['ready-query']['status'], 'passed');
      expect(report['checks']['absent-provider']['status'], 'passed');
      expect(
          report['checks']['remote-unknown-result']['status'], 'not-executed');
      expect(report['checks']['inflight-drain']['status'], 'not-executed');
      expect(report['checks']['fault-query-failure']['status'], 'not-executed');
      expect(report['checks']['user-extensions']['status'], 'not-executed');
      expect(report['preconditions']['mavenMode'], 'not-executed');
      expect(runner.session!.children.every((child) => child.exited), isTrue);
      expect(
          runner.session!.commands
              .every((record) => record['cleanupStop'] != true),
          isTrue);
      expect(reportText, isNot(contains('A' * 48)));
      final tokens = adapter.environments
          .map((env) => env['ZERO_MONITOR_BEARER_TOKEN'])
          .whereType<String>()
          .toList();
      expect(tokens.toSet(), hasLength(tokens.length));
      for (final token in tokens) {
        expect(reportText, isNot(contains(token)));
      }
      if (descriptor.config) {
        expect(
            await File(path.join(settings['callerDirectory'] as String,
                    'config', 'fixture.csv'))
                .readAsString(),
            'fixture');
      }
    });
  }

  test(
      'explicit dual user classes are checked as unmanaged source and run with the same CLI contract',
      () async {
    await createNetworkRpcFixtureSettings(root, networkRpcQueryProfileId,
        user: true);
    final script = File(path.join(root.path, 'fixture.dart'));
    await script.writeAsString(networkRpcFixtureJavaReplacement);
    final adapter = NetworkRpcFixtureAdapter(script.path);
    final evidence = await Directory(path.join(root.path, 'evidence')).create();
    final runner = NetworkRpcAcceptanceRunner(
        path.join(root.path, 'settings.json'), evidence,
        adapter: adapter);
    expect(await runner.execute(), 0, reason: runner.error);
    expect(runner.checks['user-extensions']!['status'], 'passed');
    expect(
        (runner.sources['caller'] as Map)['userSourceSha256'], isA<String>());
    expect(
        runner.session!.commands.any((command) =>
            (command['command'] as List).contains('example.UserCaller')),
        isTrue);
  });

  test(
      'timeout and cancellation terminate only fixture children and keep truthful reports',
      () async {
    await createNetworkRpcFixtureSettings(root, networkRpcQueryProfileId,
        timeout: 1);
    final script = File(path.join(root.path, 'fixture.dart'));
    await script.writeAsString(networkRpcFixtureJavaReplacement.replaceFirst(
        "await Completer<void>().future;",
        "await stdin.drain<void>(); return;"));
    final adapter = NetworkRpcFixtureAdapter(script.path, hang: true);
    final evidence =
        await Directory(path.join(root.path, 'timeout-evidence')).create();
    final timed = NetworkRpcAcceptanceRunner(
        path.join(root.path, 'settings.json'), evidence,
        adapter: adapter);
    expect(await timed.execute(), 1);
    expect(timed.timedOut, isTrue);
    expect(timed.session!.children.single.exited, isTrue);
    expect(timed.checks['provider-start']!['status'], 'failed');
    final cancelledEvidence =
        await Directory(path.join(root.path, 'cancel-evidence')).create();
    final cancelled = NetworkRpcAcceptanceRunner(
        path.join(root.path, 'settings.json'), cancelledEvidence,
        adapter: adapter);
    final completion = cancelled.execute();
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (cancelled.session?.children.isEmpty != false &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(cancelled.session?.children, isNotEmpty);
    await cancelled.cancel();
    expect(await completion, 130);
    expect(cancelled.session!.children.every((child) => child.exited), isTrue);
    final report = jsonDecode(
        await File(path.join(cancelledEvidence.path, 'report.json'))
            .readAsString()) as Map;
    expect(report['status'], 'cancelled');
    expect(report['checks']['caller-start']['status'], 'not-executed');
  });

  test(
      'controlled user stage proves unknown result and natural in-flight drain against local fixtures',
      () async {
    final settings = await createNetworkRpcFixtureSettings(
        root, networkRpcMonitorProfileId,
        user: true);
    (settings['user'] as Map)['controlled'] = {'responsePrefix': 'user:'};
    await File(path.join(root.path, 'settings.json'))
        .writeAsString(jsonEncode(settings));
    final script = File(path.join(root.path, 'controlled-fixture.dart'));
    await script.writeAsString(networkRpcFixtureJavaReplacement);
    final adapter =
        NetworkRpcFixtureAdapter(script.path, monitor: true, controlled: true);
    final evidence =
        await Directory(path.join(root.path, 'controlled-evidence')).create();
    final runner = NetworkRpcAcceptanceRunner(
        path.join(root.path, 'settings.json'), evidence,
        adapter: adapter);
    expect(await runner.execute(), 0,
        reason: '${runner.error}; ${runner.checks}');
    expect(
        runner
            .checks['remote-unknown-result']!['providerBusinessStageAtTimeout'],
        'pending');
    expect(runner.checks['remote-unknown-result']!['slowInvocations'], 1);
    expect(runner.checks['inflight-drain']!['status'], 'passed');
    expect(runner.checks['inflight-drain']!['monitor'],
        'fresh JVM only during drain');
    expect(runner.session!.children.every((child) => child.exited), isTrue);
    expect(
        runner.session!.commands
            .every((command) => command['cleanupStop'] != true),
        isTrue);
  });

  test('raw secret output fails before redaction and is absent from saved logs',
      () async {
    await createNetworkRpcFixtureSettings(root, networkRpcQueryProfileId);
    final script = File(path.join(root.path, 'fixture.dart'));
    await script.writeAsString(networkRpcFixtureJavaReplacement);
    final adapter = NetworkRpcFixtureAdapter(script.path, leak: 'A' * 48);
    final evidence =
        await Directory(path.join(root.path, 'leak-evidence')).create();
    final runner = NetworkRpcAcceptanceRunner(
        path.join(root.path, 'settings.json'), evidence,
        adapter: adapter);
    expect(await runner.execute(), 1);
    expect(runner.checks['no-secret-output']!['status'], 'failed');
    await for (final file in evidence.list()) {
      if (file is File) {
        expect(await file.readAsString(), isNot(contains('A' * 48)));
      }
    }
  });

  test('output safety failure has priority over concurrent public cancellation',
      () async {
    await createNetworkRpcFixtureSettings(root, networkRpcQueryProfileId);
    final script = File(path.join(root.path, 'fixture.dart'));
    await script.writeAsString(networkRpcFixtureJavaReplacement);
    final adapter = NetworkRpcFixtureAdapter(script.path, leak: 'A' * 48);
    final evidence =
        await Directory(path.join(root.path, 'cancel-leak-evidence')).create();
    final runner = NetworkRpcAcceptanceRunner(
        path.join(root.path, 'settings.json'), evidence,
        adapter: adapter);
    final completion = runner.execute();
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (runner.session?.children.isEmpty != false &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final child = runner.session!.children.first;
    await child.managed.waitForOutput((line) => line.text == 'A' * 48,
        timeout: const Duration(seconds: 5));
    await runner.cancel();
    expect(await completion, 1);
    final report = jsonDecode(
            await File(path.join(evidence.path, 'report.json')).readAsString())
        as Map;
    expect(report['status'], 'failed');
    expect(report['checks']['no-secret-output']['status'], 'failed');
    expect(report.toString(), isNot(contains('A' * 48)));
  });

  for (final failRecovery in [false, true]) {
    test(
        'fault cancellation awaits precise fake restoration; restorationFailure=$failRecovery',
        () async {
      final settings =
          await createNetworkRpcFixtureSettings(root, networkRpcQueryProfileId);
      settings['fault'] = {
        'context': 'fixture-local',
        'containerId': 'f' * 64,
        'composeProject': 'fixture-owned',
        'composeService': 'kafka'
      };
      final input = File(path.join(root.path, 'settings.json'));
      await input.writeAsString(jsonEncode(settings));
      final script = File(path.join(root.path, 'fixture.dart'));
      await script.writeAsString(networkRpcFixtureJavaReplacement);
      final adapter = _FaultFixture(script.path, failRecovery: failRecovery);
      final evidence =
          await Directory(path.join(root.path, 'fault-evidence')).create();
      final runner =
          NetworkRpcAcceptanceRunner(input.path, evidence, adapter: adapter);
      final completion = runner.execute();
      await adapter.pauseEntered.future.timeout(const Duration(seconds: 8));
      await runner.cancel();
      adapter.releasePause.complete();
      expect(await completion, failRecovery ? 1 : 130);
      final text =
          await File(path.join(evidence.path, 'report.json')).readAsString();
      final report = jsonDecode(text) as Map;
      expect(report['status'], failRecovery ? 'failed' : 'cancelled');
      expect(report['faultRecoveryFailed'], failRecovery);
      expect(report['fault']['restored'], !failRecovery);
      expect(report['checks']['fault-recovery']['status'], 'not-executed');
      expect(runner.session!.children.every((child) => child.exited), isTrue);
      expect(text, isNot(contains('inspect-secret-canary')));
    });
  }

  test(
      'cancelling a running fault query preserves the helper cancelled action state',
      () async {
    final settings =
        await createNetworkRpcFixtureSettings(root, networkRpcQueryProfileId);
    settings['fault'] = {
      'context': 'fixture-local',
      'containerId': 'f' * 64,
      'composeProject': 'fixture-owned',
      'composeService': 'kafka'
    };
    final input = File(path.join(root.path, 'settings.json'));
    await input.writeAsString(jsonEncode(settings));
    final script = File(path.join(root.path, 'fixture.dart'));
    final code = networkRpcFixtureJavaReplacement.replaceFirst(
        'var reply=text.startsWith',
        "if(text=='paused-new-query'){stdout.writeln('FIXTURE_PAUSED_QUERY_OBSERVED');return;} var reply=text.startsWith");
    expect(code, contains('FIXTURE_PAUSED_QUERY_OBSERVED'));
    await script.writeAsString(code);
    final adapter = _FaultFixture(script.path, failRecovery: false);
    final evidence =
        await Directory(path.join(root.path, 'fault-query-cancel')).create();
    final runner =
        NetworkRpcAcceptanceRunner(input.path, evidence, adapter: adapter);
    final completion = runner.execute();
    await adapter.pauseEntered.future.timeout(const Duration(seconds: 8));
    adapter.releasePause.complete();
    final caller =
        runner.session!.children.singleWhere((child) => child.role == 'caller');
    await caller.managed.waitForOutput(
        (line) => line.text == 'FIXTURE_PAUSED_QUERY_OBSERVED',
        timeout: const Duration(seconds: 8));
    await runner.cancel();
    expect(await completion, 130);
    final report = jsonDecode(
            await File(path.join(evidence.path, 'report.json')).readAsString())
        as Map;
    expect(report['fault']['phase'], 'cancelled');
    expect(report['fault']['actionStatus'], 'cancelled');
    expect(report['fault']['restored'], isTrue);
    expect(report['checks']['fault-query-failure']['status'], 'cancelled');
    expect(runner.session!.children.every((child) => child.exited), isTrue);
  });
}
