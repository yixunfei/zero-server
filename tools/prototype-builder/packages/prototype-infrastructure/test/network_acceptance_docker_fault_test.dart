import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

import '../tool/network_acceptance_docker_fault.dart';

const _id = '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const _identity = {
  'context': 'test-local',
  'containerId': _id,
  'composeProject': 'owned-test',
  'composeService': 'mongo'
};
const _secret = 'inspect-and-stderr-canary-secret';

/// 纯内存daemon/CLI边界；不会创建进程，也不会接触实际Docker。
class _FakeDocker extends IoProcessAdapter {
  String endpoint = 'npipe:////./pipe/dockerDesktopLinuxEngine';
  bool running = true;
  bool paused = false;
  bool wrongId = false;
  bool wrongLabels = false;
  bool pauseTimedOut = false;
  bool pauseExitFailure = false;
  bool unpauseTimedOut = false;
  bool unpauseExitFailure = false;
  bool unpauseActuallyRestores = true;
  bool controlThrowsAfterPause = false;
  bool recoveryInspectFailsOnce = false;
  bool identityChangesAfterPause = false;
  Completer<void>? pauseGate;
  Completer<void>? unpauseGate;
  final pauseEntered = Completer<void>();
  final unpauseEntered = Completer<void>();
  final calls = <List<String>>[];
  var inspectCount = 0;
  var pauseCount = 0;
  var unpauseCount = 0;

  @override
  Future<ProcessRunResult> run(String executable, List<String> arguments,
      {required String workingDirectory,
      Duration timeout = const Duration(minutes: 10),
      Map<String, String>? environment}) async {
    expect(executable, 'docker');
    expect(environment, containsPair('DOCKER_CONTEXT', ''));
    expect(environment, containsPair('DOCKER_HOST', ''));
    calls.add(List.of(arguments));
    final operation = arguments[2];
    var stdout = '';
    var code = 0;
    var timedOut = false;
    if (operation == 'context') {
      expect(arguments,
          ['--context', 'test-local', 'context', 'inspect', 'test-local']);
      stdout = jsonEncode([
        {
          'Name': 'test-local',
          'Endpoints': {
            'docker': {'Host': endpoint}
          }
        }
      ]);
    } else {
      expect(arguments.take(2), ['--host', endpoint]);
      expect(arguments.last, _id);
      if (operation == 'inspect') {
        inspectCount++;
        if (recoveryInspectFailsOnce && paused) {
          recoveryInspectFailsOnce = false;
          throw const ProcessExecutionException(_secret);
        }
        stdout = jsonEncode([
          {
            'Id': wrongId ? 'f' * 64 : _id,
            'Config': {
              'Env': ['PASSWORD=$_secret'],
              'Labels': {
                'com.docker.compose.project':
                    wrongLabels ? 'unrelated' : 'owned-test',
                'com.docker.compose.service': 'mongo'
              }
            },
            'State': {'Running': running, 'Paused': paused}
          }
        ]);
      } else if (operation == 'pause') {
        pauseCount++;
        expect(paused, isFalse);
        paused = true;
        if (!pauseEntered.isCompleted) pauseEntered.complete();
        if (pauseGate != null) await pauseGate!.future;
        if (identityChangesAfterPause) wrongLabels = true;
        if (controlThrowsAfterPause)
          throw const ProcessExecutionException(_secret);
        timedOut = pauseTimedOut;
        code = pauseExitFailure ? 1 : 0;
      } else if (operation == 'unpause') {
        unpauseCount++;
        if (unpauseActuallyRestores) paused = false;
        if (!unpauseEntered.isCompleted) unpauseEntered.complete();
        if (unpauseGate != null) await unpauseGate!.future;
        timedOut = unpauseTimedOut;
        code = unpauseExitFailure ? 1 : 0;
      } else {
        fail('forbidden Docker operation $operation');
      }
    }
    return ProcessRunResult(
        executable: executable,
        arguments: arguments,
        exitCode: code,
        timedOut: timedOut,
        stdout: stdout,
        stderr: _secret,
        elapsed: const Duration(milliseconds: 1));
  }
}

NetworkDockerPauseFault _fault(_FakeDocker adapter) => NetworkDockerPauseFault(
    target: NetworkDockerFaultTarget.fromJson(_identity),
    workingDirectory: Directory.systemTemp.absolute.path,
    timeout: const Duration(seconds: 1),
    adapter: adapter);

void main() {
  test(
      'strict target rejects unknown/missing fields, short IDs and unsafe text',
      () {
    for (final input in [
      null,
      {},
      {..._identity, 'extra': 'ignored'},
      {..._identity, 'containerId': _id.substring(0, 12)},
      {..._identity, 'containerId': _id.toUpperCase()},
      {..._identity, 'context': 'test\nlocal'},
      {..._identity, 'composeService': 1}
    ]) {
      expect(() => NetworkDockerFaultTarget.fromJson(input),
          throwsFormatException);
    }
    expect(NetworkDockerFaultTarget.fromJson(_identity).toJson(), _identity);
  });

  test('local endpoint and identity are verified before exact pause/unpause',
      () async {
    for (final endpoint in [
      'npipe:////./pipe/dockerDesktopLinuxEngine',
      'unix:///var/run/docker.sock'
    ]) {
      final adapter = _FakeDocker()..endpoint = endpoint;
      final fault = _fault(adapter);
      expect(await fault.validateLocalEndpoint(), endpoint);
      expect(await fault.inspectValidatedTarget(),
          {'running': true, 'paused': false});
      expect(adapter.pauseCount, 0);
      final result = await fault.withPaused(() async {
        expect(adapter.paused, isTrue);
        return 41;
      });
      expect(result, 41);
      expect(adapter.paused, isFalse);
      expect(adapter.pauseCount, 1);
      expect(adapter.unpauseCount, 1);
      expect(fault.report, containsPair('restored', true));
      expect(fault.report, containsPair('phase', 'completed'));
      expect(fault.report, containsPair('recoveryStatus', 'restored'));
      expect(jsonEncode(fault.report), isNot(contains(_secret)));
      expect(
          fault.commands.every((v) =>
              v.containsKey('exitCode') &&
              v.containsKey('timedOut') &&
              v.containsKey('workingDirectory')),
          isTrue);
      expect(() => fault.commands.add({}), throwsUnsupportedError);
      expect(
          () => fault.commands.first['exitCode'] = 9, throwsUnsupportedError);
    }
  });

  test(
      'remote endpoint, wrong exact identity, paused or stopped target never mutate',
      () async {
    final adapters = [
      for (final endpoint in [
        'tcp://127.0.0.1:2375',
        'ssh://local.example',
        'npipe:////remote/pipe/docker_engine',
        'unix://remote/run/docker.sock',
        'unix://:123/run/docker.sock',
        'unix:///run/docker.sock?token=canary'
      ])
        _FakeDocker()..endpoint = endpoint,
      _FakeDocker()..wrongId = true,
      _FakeDocker()..wrongLabels = true,
      _FakeDocker()..paused = true,
      _FakeDocker()..running = false,
    ];
    for (final adapter in adapters) {
      var called = false;
      final fault = _fault(adapter);
      await expectLater(fault.withPaused(() async {
        called = true;
      }), throwsA(isA<NetworkDockerFaultFailure>()));
      expect(called, isFalse);
      expect(adapter.pauseCount, 0);
      expect(adapter.unpauseCount, 0);
      expect(fault.report['restored'], isNull);
    }
  });

  test(
      'pause timeout/failed exit/thrown execution remains unknown and restores',
      () async {
    for (final adapter in [
      _FakeDocker()..pauseTimedOut = true,
      _FakeDocker()..pauseExitFailure = true,
      _FakeDocker()..controlThrowsAfterPause = true
    ]) {
      final fault = _fault(adapter);
      var called = false;
      await expectLater(fault.withPaused(() async {
        called = true;
      }), throwsA(anything));
      expect(called, isFalse);
      expect(adapter.paused, isFalse);
      expect(adapter.unpauseCount, 1);
      expect(fault.report['pauseOutcome'], 'unknown');
      expect(fault.report['actionStatus'], 'not-executed');
      expect(fault.report['restored'], true);
      expect(jsonEncode(fault.report), isNot(contains(_secret)));
    }
  });

  test('exception preserves action error only after verified restoration',
      () async {
    final adapter = _FakeDocker();
    final fault = _fault(adapter);
    final error = StateError('controlled action failure');
    await expectLater(
        fault.withPaused(() async => throw error), throwsA(same(error)));
    expect(adapter.paused, isFalse);
    expect(fault.report['actionStatus'], 'failed');
    expect(fault.report['restored'], true);
  });

  test(
      'action timeout restores without treating unfinished action as unexecuted',
      () async {
    final adapter = _FakeDocker();
    final fault = _fault(adapter);
    final unfinished = Completer<void>();
    await expectLater(
        fault.withPaused(() => unfinished.future,
            actionTimeout: const Duration(milliseconds: 5)),
        throwsA(isA<TimeoutException>()));
    expect(adapter.paused, isFalse);
    expect(fault.report['actionStatus'], 'timed-out');
    expect(fault.report['restored'], true);
    unfinished.complete();
  });

  test('cancellation during action waits for restoration before completing',
      () async {
    final adapter = _FakeDocker();
    final fault = _fault(adapter);
    final entered = Completer<void>();
    final unfinished = Completer<void>();
    final result = fault.withPaused(() {
      entered.complete();
      return unfinished.future;
    });
    final checked =
        expectLater(result, throwsA(isA<NetworkDockerFaultCancelled>()));
    await entered.future;
    fault.cancel();
    await checked;
    expect(adapter.paused, isFalse);
    expect(fault.report['actionStatus'], 'cancelled');
    expect(fault.report['restored'], true);
    unfinished.complete();
  });

  test(
      'cancellation during pending pause still restores its possibly executed mutation',
      () async {
    final adapter = _FakeDocker()..pauseGate = Completer<void>();
    final fault = _fault(adapter);
    var called = false;
    final result = fault.withPaused(() async {
      called = true;
    });
    final checked =
        expectLater(result, throwsA(isA<NetworkDockerFaultCancelled>()));
    await adapter.pauseEntered.future;
    fault.cancel();
    adapter.pauseGate!.complete();
    await checked;
    expect(called, isFalse);
    expect(adapter.paused, isFalse);
    expect(adapter.unpauseCount, 1);
    expect(fault.report['restored'], true);
  });

  test(
      'pre-cancelled target and concurrent invocation never issue another pause',
      () async {
    final adapter = _FakeDocker();
    final cancelled = _fault(adapter)..cancel();
    await expectLater(cancelled.withPaused(() async {}),
        throwsA(isA<NetworkDockerFaultCancelled>()));
    expect(adapter.calls, isEmpty);
    final fault = _fault(adapter);
    final entered = Completer<void>();
    final release = Completer<void>();
    final result = fault.withPaused(() {
      entered.complete();
      return release.future;
    });
    await entered.future;
    await expectLater(fault.withPaused(() async {}),
        throwsA(isA<NetworkDockerFaultFailure>()));
    expect(adapter.pauseCount, 1);
    release.complete();
    await result;
  });

  test(
      'cancellation during restoration preserves completed action and waits for recovery',
      () async {
    final adapter = _FakeDocker()..unpauseGate = Completer<void>();
    final fault = _fault(adapter);
    final result = fault.withPaused(() async => 1);
    final checked =
        expectLater(result, throwsA(isA<NetworkDockerFaultCancelled>()));
    await adapter.unpauseEntered.future;
    fault.cancel();
    adapter.unpauseGate!.complete();
    await checked;
    expect(fault.report['actionStatus'], 'passed');
    expect(fault.report['restored'], true);
    expect(fault.report['phase'], 'cancelled');
  });

  test(
      'unpause failure remains failure and records the exact retained paused target',
      () async {
    final adapter = _FakeDocker()
      ..unpauseExitFailure = true
      ..unpauseActuallyRestores = false;
    final fault = _fault(adapter);
    final actionFailure = StateError('action failed');
    await expectLater(
        fault.withPaused(() async => throw actionFailure),
        throwsA(isA<NetworkDockerFaultRecoveryFailure>()
            .having((v) => v.actionFailure, 'cause', same(actionFailure))));
    expect(adapter.paused, isTrue);
    expect(adapter.unpauseCount, 1);
    expect(fault.report['restored'], false);
    expect(fault.report['recoveryStatus'], 'still-paused-or-stopped');
    expect(jsonEncode(fault.report), isNot(contains(_secret)));
  });

  test(
      'unknown unpause result is reported even if final state proves restoration',
      () async {
    final adapter = _FakeDocker()..unpauseTimedOut = true;
    final fault = _fault(adapter);
    await expectLater(fault.withPaused(() async => 1),
        throwsA(isA<NetworkDockerFaultRecoveryFailure>()));
    expect(adapter.paused, isFalse);
    expect(fault.report['restored'], true);
    expect(fault.report['recoveryStatus'], 'restored-control-unconfirmed');
    expect(
        fault.commands.singleWhere(
            (v) => (v['command'] as List).contains('unpause'))['timedOut'],
        true);
  });

  test(
      'recovery inspection outage still attempts exact unpause and verifies afterwards',
      () async {
    final adapter = _FakeDocker()
      ..pauseTimedOut = true
      ..recoveryInspectFailsOnce = true;
    final fault = _fault(adapter);
    await expectLater(
        fault.withPaused(() async {}), throwsA(isA<TimeoutException>()));
    expect(adapter.unpauseCount, 1);
    expect(adapter.paused, isFalse);
    expect(fault.report['restored'], true);
  });

  test('post-pause identity drift refuses to mutate a no-longer-owned target',
      () async {
    final adapter = _FakeDocker()..identityChangesAfterPause = true;
    final fault = _fault(adapter);
    await expectLater(fault.withPaused(() async {}),
        throwsA(isA<NetworkDockerFaultRecoveryFailure>()));
    expect(adapter.unpauseCount, 0);
    expect(fault.report['restored'], false);
    expect(fault.report['recoveryStatus'], 'identity-mismatch');
  });
}
