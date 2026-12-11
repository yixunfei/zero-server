import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as path;
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'network_acceptance_config.dart';
import 'network_acceptance_docker_fault.dart';
import 'owner_acceptance_config.dart';
import 'owner_acceptance_kafka_fault.dart';
import 'owner_acceptance_project.dart';
import 'owner_acceptance_session.dart';

/// owner原型的有限实际专项；设置/构建前置与实际事务/协议行为分别记录。
class OwnerAcceptanceRunner {
  final String settingsFile;
  final Directory evidence;
  final IoProcessAdapter adapter;
  final checks = <String, Map<String, Object?>>{
    for (final id in [
      'preflight',
      'table-preflight',
      'provider-a',
      'provider-b',
      'unicode-routing',
      'second-resource-isolation',
      'explicit-replay',
      'request-conflict',
      'version-conflict',
      'transaction-fences',
      'wire-fences',
      'nacos-discovery-fences',
      'user-rule',
      'unknown-result',
      'explicit-reconciliation',
      'transport-outage',
      'same-deployment-recovery',
      'graceful-close',
      'new-incarnation',
      'live-lease-not-preempted',
      'forced-exit',
      'expired-claim',
      'receipt-after-claim',
      'renewal-failure-stops-admission',
      'final-close',
      'absent-provider',
      'missing-config',
      'no-secret-output',
      'diagnostic-binding',
      'negative-expired',
      'negative-unknown-key',
      'negative-unreachable-database',
      'negative-wrong-password',
      'negative-untrusted',
      'negative-caller-cannot-provide',
      'negative-wrong-hmac',
      'negative-wrong-subject',
      'negative-nacos-wrong-password',
      'negative-nacos-unreachable'
    ])
      id: {'status': 'not-executed'}
  };
  final sources = <String, Object?>{};
  final materials = <String, Map<String, String>>{};
  final secrets = <String>[];
  final cleanupFailures = <String>[];
  OwnerAcceptanceConfig? config;
  OwnerAcceptanceProject? provider;
  OwnerAcceptanceProject? caller;
  OwnerAcceptanceSession? session;
  NetworkDockerPauseFault? kafka;
  OwnerReplyWriteFault? replyFault;
  bool cancelled = false;
  bool recoveryFailed = false;
  String? error;
  final String runId = List.generate(8,
          (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'))
      .join();
  int versionA = 0;
  int versionB = 0;

  OwnerAcceptanceRunner(this.settingsFile, this.evidence,
      {this.adapter = const IoProcessAdapter()});

  void cancel() {
    cancelled = true;
    kafka?.cancel();
    session?.cancel();
  }

  Future<int> execute() async {
    var passed = false;
    try {
      await check('preflight', _preflight);
      await _scenarios();
      passed = true;
    } on NetworkDockerFaultRecoveryFailure {
      recoveryFailed = true;
      error = 'explicit fault restoration could not be confirmed';
    } on TimeoutException {
      error = 'stage timed out; remote write outcome may be unknown';
    } on NetworkAcceptanceFailure catch (failure) {
      error = failure.message;
    } on Object catch (failure) {
      error = 'owner acceptance failed: ${failure.runtimeType}';
    } finally {
      await session?.close();
      cleanupFailures.addAll(session?.cleanupFailures ?? []);
      if (session?.children.isNotEmpty ?? false) {
        checks['no-secret-output'] = {
          'status': session!.secretOutput ? 'failed' : 'passed'
        };
        checks['diagnostic-binding'] = {
          'status': session!.unsafeDiagnostics ? 'failed' : 'passed'
        };
      }
      for (final item in checks.values) {
        if (item['status'] == 'running')
          item['status'] = cancelled ? 'cancelled' : 'failed';
        if (item['status'] == 'not-executed')
          item['reason'] ??=
              'not selected/configured or earlier stage did not execute';
      }
      final unsafe = (session?.secretOutput ?? false) ||
          (session?.unsafeDiagnostics ?? false);
      passed = passed &&
          !cancelled &&
          !unsafe &&
          !recoveryFailed &&
          cleanupFailures.isEmpty;
      if (unsafe)
        error = 'unsafe child output detected; inspect output-withheld markers';
      final code = recoveryFailed || unsafe || cleanupFailures.isNotEmpty
          ? 1
          : cancelled
              ? 130
              : passed
                  ? 0
                  : 1;
      await File(path.join(evidence.path, 'report.json')).writeAsString(
          const JsonEncoder.withIndent('  ').convert({
            'status': passed
                ? 'passed'
                : code == 130
                    ? 'cancelled'
                    : 'failed',
            'exitCode': code,
            'error': error,
            'settingsReference': settingsFile,
            'sources': sources,
            'checks': checks,
            'commands': session?.commands ?? [],
            'kafkaPause': kafka?.report,
            'replyWriteFault': replyFault?.report,
            'cleanupFailures': cleanupFailures,
            'productionReady': false,
            'scope':
                'two exact owner prototypes; no automatic retry, failover, SLO or topic/data deletion'
          }),
          flush: true);
      return code;
    }
  }

  Future<void> check(String id, Future<void> Function() action) async {
    if (cancelled) throw const NetworkAcceptanceFailure('cancelled');
    checks[id] = {'status': 'running'};
    try {
      await action();
      checks[id]!['status'] = 'passed';
    } on Object {
      checks[id]!['status'] = cancelled ? 'cancelled' : 'failed';
      rethrow;
    }
  }

  Future<void> _preflight() async {
    config = await OwnerAcceptanceConfig.load(settingsFile);
    final cfg = config!;
    provider = await OwnerAcceptanceProject.inspect(cfg.providerDirectory,
        controlled: cfg.controlled);
    caller = await OwnerAcceptanceProject.inspect(cfg.callerDirectory,
        controlled: cfg.controlled);
    requireOwner(
        !networkPathsOverlap(provider!.root, caller!.root) &&
            [provider!.root, caller!.root]
                .every((root) => !networkPathsOverlap(root, evidence.path)),
        'independent projects and evidence required');
    requireOwner(
        provider!.profile.id == caller!.profile.id &&
            provider!.sourceSnapshot == caller!.sourceSnapshot &&
            jsonEncode(provider!.blueprint.toJson()) ==
                jsonEncode(caller!.blueprint.toJson()),
        'two projects must share exact design and source');
    sources.addAll({'provider': provider!.report, 'caller': caller!.report});
    await _readMaterials(cfg);
    _validateMaterials(cfg);
    final first = materials['providerA']!;
    session = OwnerAcceptanceSession(evidence, cfg.timeout, secrets,
        adapter: adapter);
    if (cancelled) session!.cancel();
    if (cfg.kafka != null) {
      kafka = NetworkDockerPauseFault(
          target: cfg.kafka!,
          workingDirectory: evidence.path,
          timeout: cfg.timeout,
          adapter: adapter);
      await kafka!.validate();
      replyFault = OwnerReplyWriteFault(
          identity: kafka!,
          bootstrap: first['bootstrap']!,
          namespace: first['namespace']!,
          adminProperties: cfg.adminProperties!,
          providerPrincipal: cfg.providerPrincipal!,
          adapter: adapter);
    }
  }

  Future<void> _readMaterials(OwnerAcceptanceConfig cfg) async {
    final reports = <String, Object?>{};
    final forbidden = [provider!.root, caller!.root, evidence.path];
    for (final entry in {...cfg.configurations, ...cfg.negatives}.entries) {
      final report = <String, Object?>{};
      materials[entry.key] =
          await inspectOwnerMaterial(entry.value, secrets, report, forbidden);
      reports[entry.key] = report;
    }
    sources['externalMaterials'] = reports;
  }

  void _validateMaterials(OwnerAcceptanceConfig cfg) {
    final first = materials['providerA']!;
    const shared = [
      'bootstrap',
      'namespace',
      'processes',
      'databaseUrl',
      'databaseUser',
      'databasePasswordFile',
      'tablePrefix',
      'hmacKeyFile',
      'allowedSubject',
      'expiresAt',
      'resourceType',
      'generation',
      'leaseMillis',
      'requestMillis',
      'discovery',
      'nacosPropertiesFile'
    ];
    for (final name in cfg.configurations.keys) {
      final row = materials[name]!;
      final role = name.startsWith('caller') ? 'caller' : 'provider';
      requireOwner(
          row['role'] == role && row['discovery'] == provider!.profile.mode,
          'positive role or discovery differs');
      requireOwner(shared.every((key) => row[key] == first[key]),
          'deployment material mismatch');
      final expires = DateTime.tryParse(row['expiresAt'] ?? '');
      requireOwner(
          expires != null &&
              expires.isAfter(DateTime.now().toUtc()) &&
              expires.isBefore(
                  DateTime.now().toUtc().add(const Duration(hours: 24))),
          'positive identity expiry invalid');
      requireOwner(row['claim'] == (name == 'claimA' ? 'true' : 'false'),
          'claim must be explicit');
    }
    requireOwner(
        first['resourceId'] == materials['callerA']!['resourceId'] &&
            first['resourceId'] == materials['claimA']!['resourceId'] &&
            materials['providerB']!['resourceId'] ==
                materials['callerB']!['resourceId'] &&
            first['resourceId'] != materials['providerB']!['resourceId'] &&
            first['processId'] != materials['providerB']!['processId'],
        'two independent resources/providers required');
    requireOwner(cfg.configurations.length == 5,
        'five explicit role configurations required');
  }

  String ref(String name) => config!.configurations[name]!;
  Future<String> qa(String action, {String configuration = 'callerA'}) =>
      session!.run(
          caller!, ref(configuration), [action, provider!.profile.mode],
          mainClass: 'group.zn.zero.ownership.prototype.OwnerAcceptanceProbe');
  Future<Map<String, String>> snapshot(
          {String configuration = 'callerA'}) async =>
      fields(await qa('snapshot', configuration: configuration),
          'OWNER_QA_STATE ');

  Future<OwnerAcceptanceChild> startProvider(String configuration) async {
    final child =
        await session!.start(provider!, ref(configuration), ['provider']);
    final ready = await session!.line(child, 'OWNER_READY ');
    final state = fields(ready, 'OWNER_READY ');
    requireOwner(
        state['process'] == materials[configuration]!['processId'] &&
            RegExp(r'^[a-f0-9]{32}$').hasMatch(state['incarnation'] ?? ''),
        'provider identity marker invalid');
    child.record['ready'] = state;
    return child;
  }

  Future<String> commit(
          String configuration, String id, int expected, String value,
          {bool success = true, bool user = false}) =>
      session!.run(
          caller!, ref(configuration), ['commit', id, '$expected', value],
          success: success,
          mainClass: user ? 'example.NormalizeStateMain' : null);

  void committed(String output, int version, String value,
      {bool replayed = false, String marker = 'OWNER_COMMITTED '}) {
    final result = fields(output, marker);
    requireOwner(
        result['version'] == '$version' &&
            result['replayed'] == '$replayed' &&
            result['valueBase64'] == base64.encode(utf8.encode(value)),
        'durable commit receipt differs');
  }

  Future<void> _scenarios() async {
    if (config!.controlled) await _tablePreflight();
    late OwnerAcceptanceChild a;
    late OwnerAcceptanceChild b;
    await check('provider-a', () async {
      a = await startProvider('providerA');
    });
    await check('provider-b', () async {
      b = await startProvider('providerB');
    });
    await _defaultCommits(a);
    if (config!.controlled) await _userScenarios();
    await _negatives();
    if (kafka != null) await _transportFault();
    a = await _restart(a);
    if (config!.controlled) a = await _claim(a);
    await _finalClose(a, b);
  }

  Future<void> _tablePreflight() async {
    await check('table-preflight', () async {
      final tables = fields(await qa('tables'), 'OWNER_QA_TABLES ');
      requireOwner(tables['present'] == '0' || tables['present'] == '5',
          'partial existing table family refused');
      checks['table-preflight']!['existingTables'] =
          int.parse(tables['present']!);
      final a = await snapshot();
      final b = await snapshot(configuration: 'callerB');
      requireOwner(
          a['version'] == '0' &&
              a['receipts'] == '0' &&
              a['owner'] == 'none' &&
              b['version'] == '0' &&
              b['receipts'] == '0' &&
              b['owner'] == 'none',
          'fresh task resource generation required; existing state preserved');
    });
  }

  Future<void> _defaultCommits(OwnerAcceptanceChild a) async {
    final cfg = config!;
    const value = '你好-zero-owner';
    final firstId = 'first-$runId';
    await check('unicode-routing', () async {
      committed(await commit('callerA', firstId, 0, value), 1, value);
      versionA = 1;
      if (cfg.controlled) {
        final result = await snapshot();
        requireOwner(
            result['version'] == '1' &&
                result['owner'] == materials['providerA']!['processId'] &&
                result['incarnation'] ==
                    (a.record['ready'] as Map)['incarnation'],
            'authoritative route did not select exact provider');
      }
    });
    await check('second-resource-isolation', () async {
      if (cfg.controlled)
        requireOwner(
            (await snapshot(configuration: 'callerB'))['version'] == '0',
            'other resource was written');
      committed(await commit('callerB', 'second-$runId', 0, 'second-resource'),
          1, 'second-resource');
      versionB = 1;
      if (cfg.controlled)
        requireOwner((await snapshot())['version'] == '$versionA',
            'second resource changed first');
    });
    await check('explicit-replay', () async {
      committed(await commit('callerA', firstId, 0, value), 1, value,
          replayed: true);
    });
    await check('request-conflict', () async {
      requireOwner(
          (await commit('callerA', firstId, 0, 'conflict', success: false))
              .contains('ZERO-OWNERSHIP-REQUEST-CONFLICT'),
          'stable request conflict required');
    });
    await check('version-conflict', () async {
      requireOwner(
          (await commit('callerA', 'cas-$runId', 0, 'conflict', success: false))
              .contains('ZERO-OWNERSHIP-VERSION-CONFLICT'),
          'stable CAS conflict required');
    });
  }

  Future<void> _userScenarios() async {
    await check('transaction-fences', () async {
      requireOwner(
          fields(await qa('fences'), 'OWNER_QA_FENCES ')['checks'] == '7',
          'real PostgreSQL fence checks incomplete');
      checks['transaction-fences']!['boundary'] =
          'real transaction and receiver interleave; not a Kafka wire simulation';
    });
    await check('user-rule', () async {
      committed(
          await commit('callerA', 'user-$runId', versionA, '  你好-zero  ',
              user: true),
          versionA + 1,
          '你好-ZERO');
      versionA++;
    });
    await check('wire-fences', () async {
      final output = await session!.run(
          caller!, ref('callerA'), ['fences', provider!.profile.mode],
          mainClass: 'group.zn.zero.ownership.prototype.OwnerAcceptanceWire');
      requireOwner(fields(output, 'OWNER_QA_WIRE_FENCES ')['checks'] == '6',
          'real wire fence and permission checks incomplete');
      requireOwner((await snapshot())['version'] == '$versionA',
          'rejected wire request changed durable state');
    });
    await _unknownResult();
    if (provider!.profile.mode == 'nacos')
      await check('nacos-discovery-fences', () async {
        final output = await session!.run(caller!, ref('callerA'), [],
            mainClass:
                'group.zn.zero.ownership.prototype.OwnerAcceptanceDiscovery');
        final result = fields(output, 'OWNER_QA_DISCOVERY ');
        requireOwner(
            result['checks'] == '5' &&
                result['exactRegistrationsRemoved'] == 'true',
            'real naming missing/ambiguous/precise-withdrawal checks incomplete');
        requireOwner((await snapshot())['version'] == '$versionA',
            'naming oracle changed business state');
      });
  }

  Future<OwnerAcceptanceChild> _restart(OwnerAcceptanceChild a) async {
    final cfg = config!;
    final oldIncarnation = (a.record['ready'] as Map)['incarnation'];
    await check('graceful-close', () async {
      requireOwner(await session!.finish(a, eof: true) == 0,
          'provider EOF did not exit naturally');
      if (cfg.controlled) {
        final state = await snapshot();
        requireOwner(state['owner'] == 'none' && state['route'] == 'false',
            'EOF left authoritative lease/route');
      }
    });
    await check('new-incarnation', () async {
      a = await startProvider('providerA');
      final ready = a.record['ready'] as Map;
      requireOwner(
          ready['incarnation'] != oldIncarnation &&
              ready['restoredVersion'] == '$versionA',
          'restart did not restore with fresh incarnation');
    });
    await check('live-lease-not-preempted', () async {
      await session!
          .run(provider!, ref('claimA'), ['provider'], success: false);
      if (cfg.controlled)
        requireOwner(
            (await snapshot())['incarnation'] ==
                (a.record['ready'] as Map)['incarnation'],
            'failed claim changed live owner');
    });
    return a;
  }

  Future<OwnerAcceptanceChild> _claim(OwnerAcceptanceChild a) async {
    const value = '你好-zero-owner';
    final firstId = 'first-$runId';
    await check('forced-exit', () async {
      requireOwner(a.process.process.kill(ProcessSignal.sigkill),
          'task-owned PID kill was not accepted');
      a.record['termination'] = 'explicit-task-owned-force-kill';
      requireOwner(await session!.finish(a) != 0,
          'forced termination was reported graceful');
    });
    await check('expired-claim', () async {
      final lease = int.parse(materials['providerA']!['leaseMillis']!);
      final deadline =
          DateTime.now().add(Duration(milliseconds: lease + 10000));
      while ((await snapshot())['owner'] != 'none') {
        requireOwner(DateTime.now().isBefore(deadline),
            'old lease did not expire within recorded budget');
        await session!
            .wait(Future<void>.delayed(const Duration(milliseconds: 250)));
      }
      a = await startProvider('claimA');
      requireOwner((a.record['ready'] as Map)['restoredVersion'] == '$versionA',
          'claim did not restore durable version');
    });
    await check('receipt-after-claim', () async {
      committed(await commit('callerA', firstId, 0, value), 1, value,
          replayed: true);
      requireOwner((await snapshot())['version'] == '$versionA',
          'old receipt replay incremented state');
    });
    await check('renewal-failure-stops-admission', () async {
      requireOwner((await qa('expire')).contains('OWNER_QA_EXPIRED rows=1'),
          'test lease expiry not confirmed');
      await session!.wait(Future<void>.delayed(Duration(
          milliseconds:
              int.parse(materials['providerA']!['leaseMillis']!) ~/ 3 + 300)));
      final closed = await session!.run(
          caller!, ref('callerA'), ['closed', provider!.profile.mode],
          mainClass: 'group.zn.zero.ownership.prototype.OwnerAcceptanceWire');
      requireOwner(closed.contains('OWNER_QA_WIRE_CLOSED checks=1'),
          'original provider did not close admission after renewal failed');
      await commit(
          'callerA', 'after-renew-failure-$runId', versionA, 'must-not-write',
          success: false);
      requireOwner((await snapshot())['version'] == '$versionA',
          'write occurred after renewal failure');
    });
    return a;
  }

  Future<void> _finalClose(
      OwnerAcceptanceChild a, OwnerAcceptanceChild b) async {
    final cfg = config!;
    await check('final-close', () async {
      requireOwner(
          await session!.finish(a, eof: true) == 0 &&
              await session!.finish(b, eof: true) == 0,
          'final providers failed natural EOF');
      if (cfg.controlled) {
        final first = await snapshot();
        final second = await snapshot(configuration: 'callerB');
        requireOwner(first['route'] == 'false' && second['route'] == 'false',
            'closed routes remain live');
      }
    });
    await check('absent-provider', () async {
      await commit('callerA', 'absent-$runId', versionA, 'must-not-write',
          success: false);
    });
    await check('missing-config', () async {
      await session!.run(caller!, null, ['commit', 'missing', '0', 'invalid'],
          success: false);
    });
  }

  Future<void> _negatives() async {
    for (final entry in config!.negatives.entries) {
      await check('negative-${entry.key}', () async {
        final row = materials[entry.key]!;
        final args = row['role'] == 'provider'
            ? ['provider']
            : ['commit', 'negative-$runId', '$versionA', 'must-not-write'];
        final output = await session!.run(
            row['role'] == 'provider' ? provider! : caller!, entry.value, args,
            success: false);
        final expected = switch (entry.key) {
          'expired' || 'unknown-key' => 'ZERO-OWNERSHIP-INVALID-REQUEST',
          'unreachable-database' => 'ZERO-OWNERSHIP-STORAGE-UNAVAILABLE',
          'wrong-password' ||
          'untrusted' ||
          'caller-cannot-provide' =>
            'ZERO-RPC-TRANSPORT-UNAVAILABLE',
          'wrong-hmac' => 'ZERO-RPC-INVALID-REQUEST',
          // 可信接收门先于owner状态边界拒绝，仍须保持下面的持久版本不变断言。
          'wrong-subject' => 'ZERO-RPC-INVALID-REQUEST',
          'nacos-wrong-password' => 'ZERO-DISCOVERY-NACOS-CLIENT-ERROR',
          'nacos-unreachable' => 'ZERO-DISCOVERY-REGISTRY-UNAVAILABLE',
          _ => throw const NetworkAcceptanceFailure('unknown negative scenario')
        };
        requireOwner(
            output.contains('OWNER_FAILED $expected') &&
                !output.contains('OWNER_READY '),
            'negative configuration failed at an unexpected boundary');
        checks['negative-${entry.key}']!['failureCodePrefix'] = expected;
        if (config!.controlled)
          requireOwner((await snapshot())['version'] == '$versionA',
              'negative request changed durable state');
      });
    }
  }

  Future<void> _unknownResult() async {
    if (replyFault == null) return;
    final child = await session!.start(caller!, ref('callerA'), [],
        mainClass: 'example.OwnerAcceptanceCaller');
    final ready = fields(
        await session!.line(child, 'OWNER_USER_READY '), 'OWNER_USER_READY ');
    final id = 'unknown-$runId';
    final oldVersion = versionA;
    await check('unknown-result', () async {
      await replyFault!.withDenied(ready['reply']!, () async {
        try {
          final outcome = await session!
              .controlled(child, id, oldVersion, 'committed-with-lost-reply');
          requireOwner(outcome.startsWith('OWNER_USER_FAILED '),
              'lost reply unexpectedly reported success');
          final state = await snapshot();
          requireOwner(
              state['version'] == '${oldVersion + 1}' &&
                  state['valueBase64'] ==
                      base64.encode(utf8.encode('committed-with-lost-reply')),
              'database did not prove commit after caller timeout');
          versionA++;
          checks['unknown-result']!.addAll({
            'outcome': 'unknown-to-caller; database-proven-committed',
            'automaticRetry': false,
            'sameCallerStillAlive': true
          });
        } on Object {
          if (cancelled) throw const NetworkDockerFaultCancelled();
          rethrow;
        }
      });
    });
    await check('explicit-reconciliation', () async {
      committed(
          await session!
              .controlled(child, id, oldVersion, 'committed-with-lost-reply'),
          versionA,
          'committed-with-lost-reply',
          replayed: true,
          marker: 'OWNER_USER_COMMITTED ');
      requireOwner((await snapshot())['version'] == '$versionA',
          'explicit reconciliation wrote another version');
      requireOwner(await session!.finish(child, eof: true) == 0,
          'controlled caller EOF did not release resources');
    });
  }

  Future<void> _transportFault() async {
    final oldVersion = versionA;
    await check('transport-outage', () async {
      await kafka!.withPaused(() async {
        try {
          await commit(
              'callerA', 'outage-$runId', oldVersion, 'expired-during-outage',
              success: false);
        } on Object {
          if (cancelled) throw const NetworkDockerFaultCancelled();
          rethrow;
        }
      }, actionTimeout: config!.timeout);
    });
    await check('same-deployment-recovery', () async {
      if (config!.controlled)
        requireOwner((await snapshot())['version'] == '$oldVersion',
            'outage request unexpectedly committed; inspect unknown outcome');
      committed(
          await commit('callerA', 'recovered-$runId', oldVersion, 'recovered'),
          oldVersion + 1,
          'recovered');
      versionA++;
    });
  }

  static Map<String, String> fields(String output, String marker) {
    final lines = const LineSplitter()
        .convert(output)
        .where((line) => line.startsWith(marker))
        .toList();
    requireOwner(lines.isNotEmpty, 'required owner marker missing');
    return {
      for (final item in lines.last.substring(marker.length).split(' '))
        if (item.indexOf('=') > 0)
          item.substring(0, item.indexOf('=')):
              item.substring(item.indexOf('=') + 1)
    };
  }
}
