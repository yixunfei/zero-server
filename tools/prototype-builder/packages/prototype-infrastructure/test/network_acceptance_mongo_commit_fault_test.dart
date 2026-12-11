import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

import '../tool/network_acceptance_config.dart';
import '../tool/network_acceptance_docker_fault.dart';
import '../tool/network_acceptance_mongo_commit_fault.dart';

const _id = '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const _identity = {
  'context': 'test-local',
  'containerId': _id,
  'composeProject': 'owned-test',
  'composeService': 'mongo'
};
const _canary = 'synthetic-admin-password-canary';

Future<(NetworkMongoCommitFault, _FakeDocker)> _fixture(
    {Duration timeout = const Duration(seconds: 1)}) async {
  final base = await Directory.systemTemp.createTemp('zero-mongo-commit-fake-');
  addTearDown(() async {
    expect(
        path.isWithin(Directory.systemTemp.absolute.path, base.absolute.path),
        isTrue);
    await base.delete(recursive: true);
  });
  final provider = File(path.join(base.path, 'external.properties'));
  await provider.writeAsString(
      'ZERO_MONGO_ADMIN_URI=mongodb://admin:$_canary@localhost:27017/admin?authSource=admin\n');
  final docker = _FakeDocker();
  return (
    NetworkMongoCommitFault(
        target: NetworkDockerFaultTarget.fromJson(_identity),
        adminEnvironmentFile: provider.path,
        projectDirectory: path.join(base.path, 'project'),
        workingDirectory: path.join(base.path, 'evidence'),
        timeout: timeout,
        adapter: docker),
    docker
  );
}

void main() {
  test(
      'strict settings retain only explicit target/admin reference and reject combined faults',
      () async {
    final (fault, _) = await _fixture();
    final settingsFile = File(path.join(
        File(fault.adminEnvironmentFile).parent.path, 'settings.json'));
    final base = <String, Object?>{
      'generatedDirectory': fault.projectDirectory,
      'mongoCommitFault': {
        'target': _identity,
        'adminEnvironmentFile': fault.adminEnvironmentFile
      }
    };
    await settingsFile.writeAsString(jsonEncode(base));
    final parsed = await NetworkAcceptanceSettings.load(settingsFile.path);
    expect(parsed.mongoCommitFault!.target.toJson(), _identity);
    expect(parsed.mongoCommitFault!.adminEnvironmentFile,
        fault.adminEnvironmentFile);
    for (final bad in [
      {...base, 'fault': _identity},
      {
        ...base,
        'mongoCommitFault': {'target': _identity}
      },
      {
        ...base,
        'mongoCommitFault': {
          'target': _identity,
          'adminEnvironmentFile': 'relative'
        }
      },
      {
        ...base,
        'mongoCommitFault': {
          'target': _identity,
          'adminEnvironmentFile': fault.adminEnvironmentFile,
          'script': 'canary-no-echo'
        }
      }
    ]) {
      await settingsFile.writeAsString(jsonEncode(bad));
      await expectLater(
          NetworkAcceptanceSettings.load(settingsFile.path), throwsA(anything));
    }
  });
  test(
      'unique appName appends only selected URI and cannot override an existing one',
      () async {
    final (fault, _) = await _fixture();
    expect(fault.withApplicationName('mongodb://host/db'),
        endsWith('?appName=${fault.applicationName}'));
    expect(fault.withApplicationName('mongodb://host/db?authSource=admin'),
        endsWith('&appName=${fault.applicationName}'));
    for (final uri in [
      'mongodb://host/db?APPname=old',
      'mongodb+srv://host/db',
      'mongodb://host/db#fragment',
      'not-a-uri'
    ]) {
      expect(() => fault.withApplicationName(uri),
          throwsA(isA<NetworkMongoCommitFaultFailure>()));
    }
  });

  test(
      'fixed control targets exact ID; secrets use only stdin; update enters exactly once',
      () async {
    final (fault, docker) = await _fixture();
    await fault.validate();
    expect(docker.arms, 0);
    final value = await fault.withWriteConcernError(() async {
      docker.count++;
      return 71;
    });
    expect(value, 71);
    expect(docker.arms, 1);
    expect(docker.restores, 1);
    expect(docker.active, isFalse);
    expect(fault.report['restored'], isTrue);
    expect(fault.report['phase'], 'completed');
    expect(fault.report['actionStatus'], 'passed');
    expect(fault.report['finalTimesEntered'], 1);
    expect(docker.inputs.any((script) => script.contains(_canary)), isTrue);
    expect(
        docker.inputs.every((script) =>
            script.contains('failCommands: ["update"]') &&
            script.contains('mode: {times: 1}') &&
            script.contains('code: 64') &&
            script.contains('FOREIGN_FAILPOINT')),
        isTrue);
    expect(jsonEncode(fault.report), isNot(contains(_canary)));
    expect(jsonEncode(fault.commands), isNot(contains('new Mongo(')));
    expect(fault.report['adminEnvironmentFileSha256'], hasLength(64));
    expect(() => fault.commands.add({}), throwsUnsupportedError);
  });

  test(
      'business checks reject actual privileged credentials without exposing them',
      () async {
    final (fault, _) = await _fixture();
    expect(
        () => fault.validateUserCheck(
            const NetworkUserBusinessCheck('business', 'OK')),
        throwsA(isA<NetworkMongoCommitFaultFailure>()));
    await fault.validate();
    for (final check in [
      const NetworkUserBusinessCheck('business:$_canary', 'OK'),
      const NetworkUserBusinessCheck('business', 'OK\n$_canary'),
    ]) {
      expect(() => fault.validateUserCheck(check),
          throwsA(isA<NetworkAcceptanceFailure>()));
    }
    expect(
        () => fault
            .validateUserCheck(const NetworkUserBusinessCheck('用户业务规则', 'OK')),
        returnsNormally);
    expect(jsonEncode(fault.report), isNot(contains(_canary)));
  });

  test(
      'remote context, wrong ID/label and stopped/paused targets never run admin or mutate',
      () async {
    for (final change in <void Function(_FakeDocker)>[
      (docker) => docker.endpoint = 'tcp://127.0.0.1:2375',
      (docker) => docker.wrongId = true,
      (docker) => docker.wrongLabels = true,
      (docker) => docker.running = false,
      (docker) => docker.paused = true,
    ]) {
      final (fault, docker) = await _fixture();
      change(docker);
      var action = false;
      await expectLater(fault.withWriteConcernError(() async {
        action = true;
      }), throwsA(anything));
      expect(action, isFalse);
      expect(docker.inputs, isEmpty);
      expect(docker.arms, 0);
      expect(docker.restores, 0);
    }
  });

  test(
      'initial active failpoint and admin authentication failure do not mutate',
      () async {
    for (final authenticationFailure in [true, false]) {
      final (fault, docker) = await _fixture();
      docker.authenticationFailure = authenticationFailure;
      docker.active = !authenticationFailure;
      docker.owned = false;
      await expectLater(fault.withWriteConcernError(() async {}),
          throwsA(isA<NetworkMongoCommitFaultFailure>()));
      expect(docker.arms, 0);
      expect(docker.restores, 0);
      expect(fault.report['restored'], isNull);
    }
  });

  test(
      'unknown arm timeout still restores its possibly executed exact configuration',
      () async {
    final (fault, docker) =
        await _fixture(timeout: const Duration(milliseconds: 50));
    docker.armTimeout = true;
    var action = false;
    await expectLater(fault.withWriteConcernError(() async {
      action = true;
    }), throwsA(isA<NetworkMongoCommitFaultRecoveryFailure>()));
    expect(action, isFalse);
    expect(fault.report['armOutcome'], 'unknown');
    expect(fault.report['restored'], isFalse);
    expect(fault.report['observedOff'], isTrue);
    expect(docker.active, isFalse);
    expect(docker.restores, 1);
    expect(fault.commands.where((record) => record['timedOut'] == true),
        hasLength(1));
  });

  test(
      'unmatched command is failure after restoration, never a passed injection',
      () async {
    final (fault, docker) = await _fixture();
    await expectLater(fault.withWriteConcernError(() async {}),
        throwsA(isA<NetworkMongoCommitFaultFailure>()));
    expect(fault.report['restored'], isTrue);
    expect(fault.report['actionStatus'], 'failed');
    expect(docker.active, isFalse);
  });

  test(
      'action failure preserves diagnostic object only after confirmed restoration',
      () async {
    final (fault, docker) = await _fixture();
    final failure = StateError('synthetic-private-caller-payload');
    await expectLater(fault.withWriteConcernError(() async {
      throw failure;
    }), throwsA(same(failure)));
    expect(docker.active, isFalse);
    expect(fault.report['restored'], isTrue);
    expect(jsonEncode(fault.report),
        isNot(contains('synthetic-private-caller-payload')));
  });

  test(
      'cancellation and concurrent use await restoration; no second action or arm',
      () async {
    final (fault, docker) = await _fixture();
    final entered = Completer<void>();
    final action = Completer<void>();
    final running = fault.withWriteConcernError(() async {
      entered.complete();
      await action.future;
    });
    await entered.future;
    await expectLater(fault.withWriteConcernError(() async {}),
        throwsA(isA<NetworkMongoCommitFaultFailure>()));
    fault.cancel();
    await expectLater(
        running, throwsA(isA<NetworkMongoCommitFaultCancelled>()));
    action.complete();
    expect(docker.arms, 1);
    expect(docker.restores, 1);
    expect(fault.report['restored'], isTrue);
    expect(fault.report['actionStatus'], 'cancelled');
    expect(docker.active, isFalse);
  });

  test('pre-cancellation makes no Docker/admin requests', () async {
    final (fault, docker) = await _fixture();
    fault.cancel();
    await expectLater(fault.withWriteConcernError(() async {}),
        throwsA(isA<NetworkMongoCommitFaultCancelled>()));
    expect(docker.calls, isEmpty);
    expect(docker.inputs, isEmpty);
  });

  test('cancellation after confirmed arm restores before any business action',
      () async {
    final (fault, docker) = await _fixture();
    docker.afterArm = fault.cancel;
    var action = false;
    await expectLater(fault.withWriteConcernError(() async {
      action = true;
    }), throwsA(isA<NetworkMongoCommitFaultCancelled>()));
    expect(action, isFalse);
    expect(fault.report['restored'], isTrue);
    expect(fault.report['armOutcome'], 'confirmed');
    expect(fault.report['actionStatus'], 'not-executed');
    expect(docker.active, isFalse);
  });

  test(
      'action timeout restores but does not label unfinished action unexecuted',
      () async {
    final (fault, docker) =
        await _fixture(timeout: const Duration(milliseconds: 50));
    final action = Completer<void>();
    await expectLater(fault.withWriteConcernError(() => action.future),
        throwsA(isA<TimeoutException>()));
    action.complete();
    expect(fault.report['restored'], isTrue);
    expect(fault.report['actionStatus'], 'timed-out');
    expect(docker.active, isFalse);
  });

  test('foreign exact filter is never disabled during final restoration',
      () async {
    final (fault, docker) = await _fixture();
    await expectLater(fault.withWriteConcernError(() async {
      docker.count++;
      docker.owned = false;
    }), throwsA(isA<NetworkMongoCommitFaultRecoveryFailure>()));
    expect(docker.active, isTrue);
    expect(docker.offMutations, 0);
    expect(fault.report['restored'], isFalse);
    expect(fault.report['phase'], 'recovery-failed');
  });

  test(
      'unconfirmed off result is recovery failure even when simulated state is off',
      () async {
    final (fault, docker) = await _fixture();
    docker.restoreExitFailure = true;
    await expectLater(fault.withWriteConcernError(() async {
      docker.count++;
    }), throwsA(isA<NetworkMongoCommitFaultRecoveryFailure>()));
    expect(docker.active, isFalse);
    expect(fault.report['restored'], isFalse);
    expect(fault.report['recoveryStatus'], contains('unconfirmed'));
  });

  test(
      'recovery failure wins over cancellation and caller payload stays private',
      () async {
    final (fault, docker) = await _fixture();
    docker.restoreExitFailure = true;
    final entered = Completer<void>();
    final action = Completer<void>();
    final running = fault.withWriteConcernError(() async {
      entered.complete();
      await action.future;
    });
    await entered.future;
    fault.cancel();
    await expectLater(
        running, throwsA(isA<NetworkMongoCommitFaultRecoveryFailure>()));
    action.complete();
    expect(fault.report['phase'], 'recovery-failed');
    expect(fault.report['restored'], isFalse);
  });

  test(
      'raw secret output fails even with cancellation and is never saved in report',
      () async {
    final (fault, docker) = await _fixture();
    docker.leakAtArm = true;
    docker.afterArm = fault.cancel;
    await expectLater(fault.withWriteConcernError(() async {}),
        throwsA(isA<NetworkMongoCommitFaultRecoveryFailure>()));
    expect(fault.secretOutput, isTrue);
    expect(docker.active, isFalse);
    expect(fault.report['restored'], isFalse);
    expect(fault.report['observedOff'], isTrue);
    expect(fault.report['phase'], 'recovery-failed');
    expect(jsonEncode(fault.report), isNot(contains(_canary)));
  });

  test('admin file/URI enforce external exact key and container-local 27017',
      () async {
    final (fault, docker) = await _fixture();
    final file = File(fault.adminEnvironmentFile);
    for (final text in [
      'ZERO_MONGO_ADMIN_URI=mongodb://admin:canary@remote:27017/admin\n',
      'ZERO_MONGO_ADMIN_URI=mongodb://admin:canary@localhost:27018/admin\n',
      'ZERO_MONGO_ADMIN_URI=mongodb://admin:canary@localhost/admin?appName=foreign\n',
      'ZERO_MONGO_ADMIN_URI=mongodb://localhost/admin\n',
      'PATH=canary\n'
    ]) {
      await file.writeAsString(text);
      await expectLater(
          fault.validate(), throwsA(isA<NetworkAcceptanceFailure>()));
      expect(docker.calls, isEmpty);
    }
    final inside = File(path.join(fault.projectDirectory, 'admin.properties'));
    await inside.parent.create(recursive: true);
    await inside.writeAsString(
        'ZERO_MONGO_ADMIN_URI=mongodb://admin:canary@localhost/admin\n');
    final unsafe = NetworkMongoCommitFault(
        target: fault.target,
        adminEnvironmentFile: inside.path,
        projectDirectory: fault.projectDirectory,
        workingDirectory: fault.workingDirectory,
        timeout: const Duration(seconds: 1),
        adapter: docker);
    await expectLater(
        unsafe.validate(), throwsA(isA<NetworkMongoCommitFaultFailure>()));
    expect(docker.calls, isEmpty);
  });
}

/// 纯内存Docker、mongosh和stdin边界。脚本只检查固定结构，不实际执行JS或外部进程。
class _FakeDocker extends IoProcessAdapter {
  String endpoint = 'npipe:////./pipe/dockerDesktopLinuxEngine';
  bool wrongId = false, wrongLabels = false, running = true, paused = false;
  bool active = false, owned = true, authenticationFailure = false;
  bool armTimeout = false, restoreExitFailure = false, leakAtArm = false;
  int count = 0, arms = 0, restores = 0, offMutations = 0;
  void Function()? afterArm;
  final calls = <List<String>>[];
  final inputs = <String>[];
  @override
  Future<ProcessRunResult> run(String executable, List<String> arguments,
      {required String workingDirectory,
      Duration timeout = const Duration(minutes: 10),
      Map<String, String>? environment}) async {
    calls.add(List.of(arguments));
    String stdout;
    if (arguments[2] == 'context') {
      stdout = jsonEncode([
        {
          'Name': 'test-local',
          'Endpoints': {
            'docker': {'Host': endpoint}
          }
        }
      ]);
    } else {
      expect(arguments, ['--host', endpoint, 'inspect', _id]);
      stdout = jsonEncode([
        {
          'Id': wrongId ? 'f' * 64 : _id,
          'Config': {
            'Labels': {
              'com.docker.compose.project':
                  wrongLabels ? 'foreign' : 'owned-test',
              'com.docker.compose.service': 'mongo'
            }
          },
          'State': {'Running': running, 'Paused': paused}
        }
      ]);
    }
    return ProcessRunResult(
        executable: executable,
        arguments: arguments,
        exitCode: 0,
        timedOut: false,
        stdout: stdout,
        stderr: '',
        elapsed: Duration.zero);
  }

  @override
  Future<ManagedProcess> start(String executable, List<String> arguments,
      {required String workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true}) async {
    expect(executable, 'docker');
    expect(arguments, [
      '--host',
      endpoint,
      'exec',
      '-i',
      _id,
      'timeout',
      '--signal=TERM',
      '--kill-after=1s',
      '1s',
      'mongosh',
      '--nodb',
      '--norc',
      '--quiet',
      '--file',
      '/dev/stdin'
    ]);
    expect(includeParentEnvironment, isFalse);
    expect(
        environment!.keys.where((key) => key.toUpperCase().startsWith('ZERO_')),
        isEmpty);
    expect(jsonEncode(arguments), isNot(contains(_canary)));
    calls.add(List.of(arguments));
    late _Managed child;
    child = _Managed((script) {
      inputs.add(script);
      final operation =
          RegExp('const operation = "(\\w+)";').firstMatch(script)![1]!;
      if (authenticationFailure) {
        child.finish(1, 'CONTROL_FAILED');
        return;
      }
      if (operation == 'arm') {
        arms++;
        if (active) {
          child.finish(1, 'CONTROL_FAILED');
          return;
        }
        active = true;
        owned = true;
        afterArm?.call();
        if (leakAtArm) {
          child.finish(0, _canary);
          return;
        }
        if (armTimeout) return;
      } else if (operation == 'restore') {
        restores++;
        if (active && !owned) {
          child.finish(1, 'CONTROL_FAILED');
          return;
        }
        if (active) {
          active = false;
          offMutations++;
        }
        if (restoreExitFailure) {
          child.finish(1, 'CONTROL_FAILED');
          return;
        }
      }
      child.finish(
          0,
          'ZERO_MONGO_COMMIT_CONTROL ${jsonEncode({
                'off': !active,
                'owned': owned,
                'count': count
              })}');
    });
    return child;
  }
}

class _Managed implements ManagedProcess {
  final _exit = Completer<int>();
  final _stdout = <String>[];
  late final _Process _process;
  _Managed(void Function(String) onInput) {
    _process = _Process(onInput, _exit);
  }
  void finish(int code, String stdout) {
    _stdout.add(stdout);
    if (!_exit.isCompleted) _exit.complete(code);
  }

  @override
  Process get process => _process;
  @override
  List<String> get stdoutLines => List.unmodifiable(_stdout);
  @override
  List<String> get stderrLines => const [];
  @override
  Future<int> get exitCode => _exit.future;
  @override
  Future<int> stop({Duration gracePeriod = const Duration(seconds: 3)}) async {
    if (!_exit.isCompleted) _exit.complete(137);
    return _exit.future;
  }

  @override
  Future<void> dispose() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Process implements Process {
  @override
  final IOSink stdin;
  @override
  final Future<int> exitCode;
  _Process(void Function(String) onInput, Completer<int> exit)
      : stdin = IOSink(_Input(onInput)),
        exitCode = exit.future;
  @override
  int get pid => 424242;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Input implements StreamConsumer<List<int>> {
  final void Function(String) onInput;
  final bytes = <int>[];
  _Input(this.onInput);
  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final part in stream) {
      bytes.addAll(part);
    }
  }

  @override
  Future<void> close() async {
    onInput(utf8.decode(bytes));
  }
}
