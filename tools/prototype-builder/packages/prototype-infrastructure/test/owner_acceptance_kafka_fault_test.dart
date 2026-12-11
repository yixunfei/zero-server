import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

import '../tool/network_acceptance_config.dart';
import '../tool/network_acceptance_docker_fault.dart';
import '../tool/owner_acceptance_kafka_fault.dart';

final _id = 'a' * 64;
const _namespace = 'zero.owner.fixture';
const _reply = '$_namespace.reply.caller.0123456789abcdef0123456789abcdef';

/// Pure fake Docker boundary. No real process/service is ever started by these tests.
class _FakeAcl extends IoProcessAdapter {
  bool denied = false;
  bool addFailsAfterEffect = false;
  bool removeFails = false;
  bool wrongIdentity = false;
  Completer<void>? restoreGate;
  final restoring = Completer<void>();
  final calls = <List<String>>[];

  @override
  Future<ProcessRunResult> run(String executable, List<String> arguments,
      {required String workingDirectory,
      Duration timeout = const Duration(minutes: 10),
      Map<String, String>? environment}) async {
    expect(executable, 'docker');
    calls.add(List.of(arguments));
    final operation = arguments[2];
    var output = '';
    var code = 0;
    if (operation == 'context') {
      output = jsonEncode([
        {
          'Name': 'fixture-local',
          'Endpoints': {
            'docker': {'Host': 'npipe:////./pipe/ownerFixture'}
          }
        }
      ]);
    } else if (operation == 'inspect') {
      output = jsonEncode([
        {
          'Id': wrongIdentity ? 'b' * 64 : _id,
          'Config': {
            'Env': ['PASSWORD=must-not-record'],
            'Labels': {
              'com.docker.compose.project': 'fixture-owner',
              'com.docker.compose.service': 'kafka'
            }
          },
          'State': {'Running': true, 'Paused': false}
        }
      ]);
    } else {
      expect(operation, 'exec');
      expect(arguments[3], _id);
      expect(arguments.take(2), ['--host', 'npipe:////./pipe/ownerFixture']);
      expect(
          arguments,
          containsAll([
            '--command-config',
            '/safe/admin.properties',
            '--topic',
            _reply,
            '--resource-pattern-type',
            'literal'
          ]));
      if (arguments.contains('--add')) {
        denied = true;
        code = addFailsAfterEffect ? 1 : 0;
      } else if (arguments.contains('--remove')) {
        if (!restoring.isCompleted) restoring.complete();
        if (restoreGate != null) await restoreGate!.future;
        if (removeFails)
          code = 1;
        else
          denied = false;
      } else {
        expect(arguments, contains('--list'));
        output = denied ? 'permissionType=DENY' : '';
      }
    }
    return ProcessRunResult(
        executable: executable,
        arguments: arguments,
        exitCode: code,
        timedOut: false,
        stdout: output,
        stderr: 'must-not-record',
        elapsed: Duration.zero);
  }
}

OwnerReplyWriteFault _fault(_FakeAcl adapter) => OwnerReplyWriteFault(
    identity: NetworkDockerPauseFault(
        target: NetworkDockerFaultTarget.fromJson({
          'context': 'fixture-local',
          'containerId': _id,
          'composeProject': 'fixture-owner',
          'composeService': 'kafka'
        }),
        workingDirectory: Directory.systemTemp.absolute.path,
        timeout: const Duration(seconds: 2),
        adapter: adapter),
    bootstrap: 'localhost:19095',
    namespace: _namespace,
    adminProperties: '/safe/admin.properties',
    providerPrincipal: 'User:fixture-provider',
    adapter: adapter);

void main() {
  test(
      'exact fresh reply Deny is removed and unrelated ACL are never addressed',
      () async {
    final adapter = _FakeAcl();
    final fault = _fault(adapter);
    expect(
        await fault.withDenied(_reply, () async {
          expect(adapter.denied, isTrue);
          return 7;
        }),
        7);
    expect(adapter.denied, isFalse);
    expect(fault.report['restored'], isTrue);
    expect(fault.phase, 'completed');
    expect(jsonEncode(fault.report), isNot(contains('must-not-record')));
    expect(adapter.calls.where((args) => args.contains('--remove')).single,
        contains('--force'));
  });
  test(
      'existing exact Deny refuses without mutation or removing preexisting ACL',
      () async {
    final adapter = _FakeAcl()..denied = true;
    await expectLater(_fault(adapter).withDenied(_reply, () async => 1),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(adapter.denied, isTrue);
    expect(
        adapter.calls
            .any((args) => args.contains('--add') || args.contains('--remove')),
        isFalse);
  });
  test(
      'unknown add outcome still reconciles and restores the precise attempted Deny',
      () async {
    final adapter = _FakeAcl()..addFailsAfterEffect = true;
    final fault = _fault(adapter);
    await expectLater(fault.withDenied(_reply, () async => 1),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(adapter.denied, isFalse);
    expect(fault.restored, isTrue);
  });
  test('action failure retains failure after successful finally restoration',
      () async {
    final adapter = _FakeAcl();
    final fault = _fault(adapter);
    await expectLater(
        fault.withDenied(_reply, () async {
          throw const NetworkAcceptanceFailure('fixture action failed');
        }),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(adapter.denied, isFalse);
    expect(fault.actionStatus, 'failed');
    expect(fault.restored, isTrue);
  });
  test('cancel awaits restoration; recovery failure overrides cancellation',
      () async {
    for (final failRecovery in [false, true]) {
      final gate = Completer<void>();
      final adapter = _FakeAcl()
        ..restoreGate = gate
        ..removeFails = failRecovery;
      final fault = _fault(adapter);
      var completed = false;
      final future = fault.withDenied(_reply, () async {
        throw const NetworkDockerFaultCancelled();
      });
      final observed = expectLater(
              future,
              throwsA(failRecovery
                  ? isA<NetworkDockerFaultRecoveryFailure>()
                  : isA<NetworkDockerFaultCancelled>()))
          .then((_) => completed = true);
      await adapter.restoring.future;
      expect(completed, isFalse);
      gate.complete();
      await observed;
      expect(fault.restored, !failRecovery);
      expect(fault.actionStatus, 'cancelled');
    }
  });
  test(
      'foreign topic and mismatched container identity cannot reach any ACL command',
      () async {
    final adapter = _FakeAcl();
    await expectLater(
        _fault(adapter)
            .withDenied('zero.other.reply.caller.${'a' * 32}', () async => 1),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(adapter.calls, isEmpty);
    adapter.wrongIdentity = true;
    await expectLater(_fault(adapter).withDenied(_reply, () async => 1),
        throwsA(isA<NetworkDockerFaultFailure>()));
    expect(adapter.calls.any((args) => args.contains('exec')), isFalse);
  });
}
