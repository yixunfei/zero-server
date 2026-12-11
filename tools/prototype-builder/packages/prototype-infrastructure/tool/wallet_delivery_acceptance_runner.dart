import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'acceptance_managed_project.dart';
import 'account_wallet_acceptance_project.dart';
import 'account_wallet_acceptance_session.dart';
import 'network_acceptance_config.dart';
import 'network_acceptance_docker_fault.dart';
import 'prepare_wallet_delivery_acceptance.dart';
import 'wallet_delivery_acceptance_config.dart';
import 'wallet_delivery_acceptance_pause.dart';

part 'wallet_delivery_acceptance_scenarios.dart';

/// 有限B3b专项；生命周期/捕获/最终安全门与账户专项共用真实进程边界。
class WalletDeliveryAcceptanceRunner {
  final WalletDeliverySettings settings;
  final Directory evidence;
  final AccountWalletSession session;
  final List<Map<String, Object?>> stages = [];
  final Map<String, Object?> details = {};
  final Map<String, String> _assets = {};
  NetworkDockerPauseFault? _fault;
  late AccountWalletProject _project;
  late WalletDeliveryMaterials _materials;
  late String _classpath;
  WalletDeliveryAcceptanceRunner(this.settings, this.evidence,
      {IoProcessAdapter adapter = const IoProcessAdapter()})
      : session = AccountWalletSession(evidence, adapter: adapter);

  void cancel() {
    session.cancel();
    _fault?.cancel();
  }

  Future<int> execute() async {
    try {
      await _validateEvidence();
    } on Object {
      return 2;
    }
    final report = <String, Object?>{
      'schema': 'zero.acceptance.wallet-delivery',
      'version': 1,
      'productionReady': false,
      'startedAt': DateTime.now().toUtc().toIso8601String(),
      'workingDirectory': Directory.current.path,
      'stages': stages,
      'details': details,
      'commands': session.commands,
      'boundaries': {
        'build': 'prebuilt; plain verify is an external prerequisite',
        'qualityProfile':
            'not-provided by the base account/wallet generation contract',
        'unselectedResources': [
          'PostgreSQL',
          'login Redis',
          'game Redis',
          'LoginServer',
          'PrototypeServer'
        ],
        'workerShutdown':
            'finite ZERO_OUTBOX_RUN_SECONDS; natural OUTBOX_STOPPED, not stdin EOF',
        'commitFailure':
            'MockConsumer with real Mongo; real broker commit fault not-executed',
        'cancellation':
            'does not undo acknowledged or unknown wallet/broker writes',
        'data':
            'new topic and initially empty wallet collections; preserve all records after run',
      }
    };
    const names = _deliveryStages;
    stages.addAll([
      for (final name in names) {'stage': name, 'status': 'not-executed'}
    ]);
    var code = 1;
    bool recoveryFailed = false;
    try {
      await _inspectInputs();
      await _prepareFixtures();
      await _defaultDelivery();
      await _controlledDelivery();
      code = 0;
    } on Object catch (failure) {
      recoveryFailed = failure is NetworkDockerFaultRecoveryFailure;
      code = recoveryFailed || session.safetyFailed
          ? 1
          : session.cancelled
              ? 130
              : 1;
      details['diagnostic'] = failure.runtimeType.toString();
    } finally {
      await session.close();
      try {
        if (details.containsKey('project')) {
          final checked = await AccountWalletProject.inspect(
              settings.projectSettings, AccountWalletKind.wallet);
          requireAccountWallet(
              jsonEncode(checked.report) == jsonEncode(_project.report),
              'project changed during acceptance');
          await _materials.verifyUnchanged();
          await settings.verifyUnchanged();
          requireAccountWallet(
              jsonEncode(await walletDeliveryToolSources()) ==
                  jsonEncode(details['toolSources']),
              'tool sources changed during acceptance');
          final original =
              details['entrypointAndUserFiles'] as Map<String, String>;
          for (final entry in original.entries) {
            final file = await acceptanceInsideFile(_project.root, entry.key);
            requireAccountWallet(
                sha256
                        .convert(await readAcceptanceBytes(
                            file.path, 2 * 1024 * 1024))
                        .toString() ==
                    entry.value,
                'entrypoint or user source changed during acceptance');
          }
          for (final entry in _assets.entries) {
            requireAccountWallet(
                sha256
                        .convert(await readAcceptanceBytes(entry.key, 262144))
                        .toString() ==
                    entry.value,
                'tool fixture changed during acceptance');
          }
          details['inputsUnchanged'] = true;
        }
      } on Object {
        code = 1;
        details['inputsUnchanged'] = false;
      }
    }
    return session.writeReportResult(report, code,
        recoveryFailed: recoveryFailed);
  }

  Future<void> _validateEvidence() async {
    final actual = await evidence.resolveSymbolicLinks();
    requireAccountWallet(
        path.equals(evidence.path, actual) &&
            !networkPathsOverlap(
                await networkProspectivePath(settings.generatedDirectory),
                actual) &&
            await evidence.list(followLinks: false).isEmpty,
        'new empty unaliased evidence outside project required');
    for (final file in settings.externalFiles) {
      requireAccountWallet(
          !networkPathsOverlap(actual, await File(file).resolveSymbolicLinks()),
          'evidence overlaps selected material');
    }
  }

  void mark(String name, String status) =>
      stages.singleWhere((row) => row['stage'] == name)['status'] = status;
  Future<T> stage<T>(String name, Future<T> Function() action) async {
    final row = stages.singleWhere((row) => row['stage'] == name);
    row.addAll({
      'status': 'running',
      'startedAt': DateTime.now().toUtc().toIso8601String()
    });
    try {
      session.ensureActive();
      final result = await action();
      row['status'] = 'passed';
      return result;
    } on Object catch (failure) {
      row['status'] =
          failure is NetworkDockerFaultRecoveryFailure || session.safetyFailed
              ? 'failed'
              : session.cancelled
                  ? 'cancelled'
                  : failure is TimeoutException
                      ? 'timed-out'
                      : 'failed';
      row['diagnostic'] = failure.runtimeType.toString();
      rethrow;
    } finally {
      row['finishedAt'] = DateTime.now().toUtc().toIso8601String();
    }
  }

  Future<String> run(String main, List<String> args,
      {Map<String, String>? environment,
      String? classpath,
      String? expectedFailure}) async {
    final child = await session.start(
        javaExecutable, ['-cp', classpath ?? _classpath, main, ...args],
        workingDirectory: _project.root,
        environment: environment ?? _materials.fixture(settings),
        purpose:
            expectedFailure == null ? 'delivery-fixture' : 'expected-negative');
    final code =
        await session.finish(child, timeout: const Duration(seconds: 45));
    requireAccountWallet(
        expectedFailure == null
            ? code == 0
            : code != 0 && child.output.contains(expectedFailure),
        'Java scenario exit or expected outcome differs');
    return child.output;
  }

  Future<void> fixture(String mode, String marker) async {
    requireAccountWallet(
        (await run('group.zn.zero.outbox.kafka.WalletDeliveryFixture', [mode]))
            .contains(marker),
        'delivery fixture result marker unavailable');
  }

  Future<void> safety(String mode, String marker) async {
    requireAccountWallet(
        (await run('group.zn.zero.outbox.kafka.WalletDeliverySafety', [mode]))
            .contains(marker),
        'controlled safety marker unavailable');
  }

  Future<void> consumer(String mode, String marker) async {
    requireAccountWallet(
        (await run('group.zn.zero.outbox.kafka.WalletDeliveryConsumerSafety',
                [mode]))
            .contains(marker),
        'consumer safety marker unavailable');
  }

  Future<AccountWalletChild> worker(String mode, String name, int seconds) =>
      session.start(
          javaExecutable,
          [
            '-cp',
            _project.classpath,
            'group.zn.zero.prototype.WalletOutboxRuntime',
            mode
          ],
          workingDirectory: _project.root,
          environment: _materials.worker(settings, name,
              seconds: seconds,
              metricsFile: path.join(evidence.path, '$name.metrics')),
          purpose: 'default-$mode');

  Future<void> _quarantineReplay() async {
    final output = await run(
        'group.zn.zero.outbox.kafka.WalletDeliveryConsumerSafety',
        ['quarantine']);
    final line = const LineSplitter()
        .convert(output)
        .singleWhere((line) => line.startsWith('DELIVERY_QUARANTINE '));
    final value = jsonDecode(line.substring('DELIVERY_QUARANTINE '.length))
        as Map<String, dynamic>;
    requireAccountWallet(
        value.length == 2 &&
            value['failureId'] is String &&
            value['rawHash'] is String &&
            (value['failureId'] as String).length <= 1024 &&
            RegExp(r'^[a-f0-9]{64}$').hasMatch(value['rawHash']),
        'invalid bounded replay metadata');
    final args = [
      'replay-consumer',
      value['failureId'] as String,
      value['rawHash'] as String,
      'quarantine-replay-${settings.runId}',
      'acceptance',
      'restored-original-dependency'
    ];
    final first = await run('group.zn.zero.prototype.WalletOutboxAdmin', args);
    final second = await run('group.zn.zero.prototype.WalletOutboxAdmin', args);
    requireAccountWallet(
        first.contains('CONSUMER_REPLAY_APPLIED') &&
            second.contains('CONSUMER_REPLAY_DUPLICATE'),
        'actual admin replay is not same-intent idempotent');
    await run('group.zn.zero.prototype.WalletOutboxAdmin',
        [...args.take(4), 'other-operator', args.last],
        expectedFailure: 'resolution request conflict');
    await consumer('quarantine-verify', 'DELIVERY_QUARANTINE_VERIFIED');
  }
}
