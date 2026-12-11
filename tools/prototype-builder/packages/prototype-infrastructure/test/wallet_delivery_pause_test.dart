import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

import '../tool/account_wallet_acceptance_project.dart';
import '../tool/account_wallet_acceptance_session.dart';
import '../tool/network_acceptance_docker_fault.dart';
import '../tool/wallet_delivery_acceptance_pause.dart';

const _id = '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

void main() {
  Future<void> exercise(bool cancel) async {
    final root =
        await Directory.systemTemp.createTemp('zero-delivery-pause-fake-');
    final evidence = await Directory(path.join(root.path, 'evidence')).create();
    final flag = File(path.join(root.path, 'daemon-state.txt'));
    await flag.writeAsString('running');
    final adapter = _FakeBoundaries(flag, cancel);
    final session = AccountWalletSession(evidence, adapter: adapter);
    final target = NetworkDockerFaultTarget.fromJson({
      'context': 'test-local',
      'containerId': _id,
      'composeProject': 'owned-delivery-test',
      'composeService': 'kafka'
    });
    final fault = NetworkDockerPauseFault(
        target: target,
        workingDirectory: root.path,
        timeout: const Duration(seconds: 5),
        adapter: adapter);
    final project = AccountWalletProject(
        root.path,
        'account-wallet-outbox-kafka-v1',
        false,
        false,
        false,
        10000,
        'synthetic-classpath', const {});
    try {
      final operation = runWalletDeliveryKafkaPause(
          session: session,
          project: project,
          environment: const {},
          fixtureClasspath: 'synthetic-fixture-classpath',
          fault: fault);
      if (cancel) {
        final checked =
            expectLater(operation, throwsA(isA<NetworkDockerFaultCancelled>()));
        await adapter.paused.future.timeout(const Duration(seconds: 5));
        await adapter.child!.waitForOutput(
            (line) => line.text == 'TEST_DISPATCH_RECEIVED',
            timeout: const Duration(seconds: 5));
        session.cancel();
        fault.cancel();
        await checked;
        expect(fault.report['phase'], 'cancelled');
        expect(fault.report['actionStatus'], 'cancelled');
      } else {
        await operation;
        expect(
            adapter.child!.stdoutLines,
            contains(
                'DELIVERY_PAUSE_RECOVERED originalEvent=published walletReissued=false'));
        expect(fault.report['actionStatus'], 'passed');
      }
      expect(adapter.isPaused, isFalse);
      expect(await flag.readAsString(), 'running');
      expect(fault.report['restored'], true);
      expect(adapter.operations.indexOf('pause'),
          lessThan(adapter.operations.indexOf('unpause')));
      await session.close();
      expect(
          await session
              .writeReportResult({'fault': fault.report}, cancel ? 130 : 0),
          cancel ? 130 : 0);
      expect(session.cleanupFailures, isEmpty);
    } finally {
      await session.close();
      await root.delete(recursive: true);
    }
  }

  test(
      'publisher ready precedes exact pause and recovery barrier follows verified unpause',
      () => exercise(false));
  test(
      'public cancellation of paused publisher is reported only after exact restoration',
      () => exercise(true));
}

/// Fake daemon only; the small Dart child exercises actual stdin/output/exit ownership.
class _FakeBoundaries extends IoProcessAdapter {
  final File flag;
  final bool block;
  final paused = Completer<void>();
  final operations = <String>[];
  bool isPaused = false;
  ManagedProcess? child;
  _FakeBoundaries(this.flag, this.block);

  @override
  Future<ManagedProcess> start(String executable, List<String> arguments,
      {required String workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true}) async {
    final source = File(path.join(flag.parent.path, 'publisher.dart'));
    await source.writeAsString(_publisher);
    child = await super.start(
        Platform.resolvedExecutable, [source.path, flag.path, '$block'],
        workingDirectory: workingDirectory,
        environment: environment,
        includeParentEnvironment: includeParentEnvironment);
    return child!;
  }

  @override
  Future<ProcessRunResult> run(String executable, List<String> arguments,
      {required String workingDirectory,
      Duration timeout = const Duration(minutes: 10),
      Map<String, String>? environment}) async {
    expect(executable, 'docker');
    final operation = arguments[2];
    operations.add(operation);
    Object? output;
    if (operation == 'context') {
      output = [
        {
          'Name': 'test-local',
          'Endpoints': {
            'docker': {'Host': 'npipe:////./pipe/dockerDesktopLinuxEngine'}
          }
        }
      ];
    } else if (operation == 'inspect') {
      expect(arguments.last, _id);
      output = [
        {
          'Id': _id,
          'Config': {
            'Labels': {
              'com.docker.compose.project': 'owned-delivery-test',
              'com.docker.compose.service': 'kafka'
            }
          },
          'State': {'Running': true, 'Paused': isPaused}
        }
      ];
    } else if (operation == 'pause') {
      expect(child!.stdoutLines,
          contains('DELIVERY_PAUSE_READY publisher=authenticated-warmed'));
      isPaused = true;
      await flag.writeAsString('paused');
      paused.complete();
    } else if (operation == 'unpause') {
      if (!block)
        expect(child!.stdoutLines,
            contains('DELIVERY_PAUSE_UNKNOWN wallet=committed result=unknown'));
      isPaused = false;
      await flag.writeAsString('running');
    } else {
      fail('unexpected fake Docker operation');
    }
    return ProcessRunResult(
        executable: executable,
        arguments: arguments,
        exitCode: 0,
        timedOut: false,
        stdout: output == null ? '' : jsonEncode(output),
        stderr: '',
        elapsed: Duration.zero);
  }
}

const _publisher = r'''
import 'dart:convert';
import 'dart:io';
Future<void> main(List<String> args) async {
  final flag=File(args[0]); final block=args[1]=='true';
  stdout.writeln('DELIVERY_PAUSE_READY publisher=authenticated-warmed');
  await for(final line in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    if(line=='dispatch') {
      if(await flag.readAsString()!='paused') {exitCode=8;return;}
      stdout.writeln('TEST_DISPATCH_RECEIVED');
      if(!block) stdout.writeln('DELIVERY_PAUSE_UNKNOWN wallet=committed result=unknown');
    } else if(line=='recover') {
      if(await flag.readAsString()!='running') {exitCode=9;return;}
      stdout.writeln('DELIVERY_PAUSE_RECOVERED originalEvent=published walletReissued=false');return;
    } else {exitCode=7;return;}
  }
  exitCode=6;
}
''';
