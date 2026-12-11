import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'network_acceptance_config.dart';
import 'network_acceptance_docker_fault.dart';
import 'network_rpc_acceptance_config.dart';
import 'network_rpc_acceptance_project.dart';
import 'network_rpc_acceptance_session.dart';

/// 四种业务网络RPC组合的真实双角色专项，不构建、不改工程/CSV/外部安全材料。
class NetworkRpcAcceptanceRunner {
  final String settingsFile;
  final Directory evidence;
  final IoProcessAdapter adapter;
  final checks = <String, Map<String, Object?>>{
    for (final name in [
      'preflight',
      'provider-start',
      'caller-start',
      'ready-query',
      'unicode-empty-and-byte-budget',
      'invalid-wire',
      'concurrent-correlations',
      'monitor-authentication',
      'monitor-jvm-fresh',
      'fault-preflight',
      'fault-query-failure',
      'fault-jvm-fresh',
      'fault-recovery',
      'wrong-key',
      'untrusted',
      'wrong-password',
      'expired',
      'hostname-mismatch',
      'provider-natural-close',
      'absent-provider',
      'monitor-without-provider',
      'caller-natural-close',
      'invalid-arguments',
      'missing-config',
      'mismatched-role',
      'csv-before-resources',
      'missing-monitor-credential',
      'user-extensions',
      'remote-unknown-result',
      'inflight-drain',
      'no-secret-output',
      'diagnostic-binding',
    ])
      name: {'status': 'not-executed'},
  };
  final sources = <String, Object?>{};
  final materials = <String, Object?>{};
  final _secrets = <String>[];
  NetworkRpcAcceptanceSettings? settings;
  NetworkRpcAcceptanceSession? session;
  NetworkDockerPauseFault? fault;
  late NetworkRpcAcceptanceProject provider;
  late NetworkRpcAcceptanceProject caller;
  bool cancelled = false;
  bool timedOut = false;
  bool faultRecoveryFailed = false;
  String? error;

  NetworkRpcAcceptanceRunner(this.settingsFile, this.evidence,
      {this.adapter = const IoProcessAdapter()});

  Future<void> cancel() async {
    cancelled = true;
    session?.cancel();
    fault?.cancel();
  }

  Future<int> execute() async {
    var passed = false;
    try {
      await _check('preflight', _preflight);
      await _defaults();
      await _configurationFailures();
      if (settings!.user != null)
        await _userScenario();
      else
        _notExecuted('user-extensions', 'no explicit dual-role user scenario');
      if (settings!.user?.controlledResponsePrefix == null) {
        _notExecuted('remote-unknown-result',
            'requires a controlled delayed remote service; EOF and absent provider do not prove it');
        _notExecuted('inflight-drain',
            'idle EOF close checked; no controlled in-flight user service supplied');
      }
      passed = true;
    } on TimeoutException {
      timedOut = true;
      error = 'NETWORK_RPC_ACCEPTANCE_TIMEOUT';
    } on NetworkAcceptanceFailure catch (failure) {
      error = failure.message;
    } on NetworkDockerFaultRecoveryFailure {
      faultRecoveryFailed = true;
      error =
          'Docker fault restoration could not be fully confirmed; inspect the recorded exact target';
    } on Object catch (failure) {
      error = 'NETWORK_RPC_ACCEPTANCE_FAILED ${failure.runtimeType}';
    } finally {
      // withPaused在_defaults中完整await，其finally恢复结束后才到达这里。
      await session?.close();
      if (session != null && session!.children.isNotEmpty) {
        checks['no-secret-output'] = {
          'status': session!.secretOutput ? 'failed' : 'passed'
        };
        checks['diagnostic-binding'] = {
          'status': session!.unsafeDiagnostics ? 'failed' : 'passed'
        };
      }
      for (final state in checks.values) {
        if (state['status'] == 'running')
          state['status'] = cancelled ? 'cancelled' : 'failed';
      }
      passed = passed &&
          !faultRecoveryFailed &&
          !cancelled &&
          session != null &&
          session!.cleanupFailures.isEmpty &&
          checks.values.every((state) =>
              state['status'] != 'failed' && state['status'] != 'cancelled');
      await _report(passed);
    }
    final code = faultRecoveryFailed ||
            session?.secretOutput == true ||
            session?.unsafeDiagnostics == true ||
            session?.cleanupFailures.isNotEmpty == true
        ? 1
        : cancelled
            ? 130
            : passed
                ? 0
                : 1;
    stdout.writeln('NETWORK_RPC_ACCEPTANCE_EXIT=$code ${evidence.path}');
    return code;
  }

  Future<void> _check(String name, Future<void> Function() action) async {
    if (cancelled) throw const NetworkAcceptanceFailure('cancelled');
    checks[name] = {'status': 'running'};
    try {
      final future = action();
      if (session == null)
        await future.timeout(const Duration(seconds: 40));
      else
        await session!.wait(future);
      requireNetworkRpc(!cancelled, 'cancelled');
      checks[name] = {'status': 'passed'};
    } on Object {
      checks[name] = {'status': cancelled ? 'cancelled' : 'failed'};
      rethrow;
    }
  }

  void _notExecuted(String name, String reason) {
    checks[name] = {'status': 'not-executed', 'reason': reason};
  }

  Future<void> _preflight() async {
    final config = await NetworkRpcAcceptanceSettings.load(settingsFile);
    settings = config;
    session = NetworkRpcAcceptanceSession(
        evidence, config.rpc.timeout, _secrets,
        adapter: adapter);
    if (cancelled) session!.cancel();
    provider = await NetworkRpcAcceptanceProject.inspect(
        config.rpc.providerDirectory,
        config.providerConfigRoot,
        config.user?.providerMainClass,
        evidence.path);
    caller = await NetworkRpcAcceptanceProject.inspect(
        config.rpc.callerDirectory,
        config.callerConfigRoot,
        config.user?.callerMainClass,
        evidence.path);
    requireNetworkRpc(!networkPathsOverlap(provider.root, caller.root),
        'independent real project directories required');
    requireNetworkRpc(provider.designDigest == caller.designDigest,
        'provider and caller selected designs or sources differ');
    sources['provider'] = provider.report;
    sources['caller'] = caller.report;
    final forbidden = [provider.root, caller.root, evidence.path];
    final providerValues = await readNetworkRpcMaterials(
        config.rpc.providerConfig, _secrets, materials,
        positiveRole: 'provider', forbiddenRoots: forbidden);
    final callerValues = await readNetworkRpcMaterials(
        config.rpc.callerConfig, _secrets, materials,
        positiveRole: 'caller', forbiddenRoots: forbidden);
    requireNetworkRpc(
        providerValues['bootstrap'] == callerValues['bootstrap'] &&
            providerValues['namespace'] == callerValues['namespace'],
        'both roles must use the same endpoint and namespace');
    for (final negative in config.rpc.negativeConfigs.values) {
      await readNetworkRpcMaterials(negative, _secrets, materials,
          forbiddenRoots: forbidden);
    }
    if (config.rpc.fault != null) {
      fault = NetworkDockerPauseFault(
          target: NetworkDockerFaultTarget.fromJson(config.rpc.fault),
          workingDirectory: evidence.path,
          timeout: config.rpc.timeout,
          adapter: adapter);
      if (cancelled) fault!.cancel();
    }
  }

  Future<void> _defaults() async {
    final s = session!;
    late NetworkRpcChild p;
    late NetworkRpcChild c;
    await _check('provider-start', () async {
      p = await s.start(provider, 'provider', settings!.rpc.providerConfig);
      await s.ready(p, provider);
    });
    await _check('caller-start', () async {
      c = await s.start(caller, 'caller', settings!.rpc.callerConfig);
      await s.ready(c, caller);
    });
    await _check('ready-query', () => _readyQuery(c));
    await _check('unicode-empty-and-byte-budget', () async {
      for (final transport in caller.profile.transports) {
        for (final text in ['', '中文😀\nERROR', 'a' * 4093]) {
          requireNetworkRpc(await s.call(c, transport, text) == 'OK\n$text',
              'default remote echo or correlation differs');
        }
        requireNetworkRpc(
            await s.call(c, transport, 'a' * 4094) ==
                'ERROR\nZERO-RPC-CODEC-FAILED',
            '4094-byte echo must fail the 4093-byte success body budget');
      }
    });
    await _check('invalid-wire', () async {
      for (final transport in caller.profile.transports) {
        await s.invalidWire(c, transport);
      }
    });
    await _check('concurrent-correlations', () async {
      await Future.wait(List.generate(8, (i) async {
        final text = 'concurrent-$i';
        requireNetworkRpc(
            await s.call(
                    c,
                    caller.profile
                        .transports[i % caller.profile.transports.length],
                    text) ==
                'OK\n$text',
            'concurrent response or correlation differs');
      }));
    });
    if (caller.profile.monitor) {
      await _check('monitor-authentication', () async {
        for (final child in [p, c]) {
          for (final route in ['/metrics', '/health', '/ready']) {
            requireNetworkRpc(
                (await s.http(child, route, authenticated: false)).$1 == 401,
                'monitor accepted missing credentials');
          }
        }
      });
      await _check('monitor-jvm-fresh', () async {
        await _jvmFresh(p);
        await _jvmFresh(c);
      });
    } else {
      _notExecuted('monitor-authentication', 'monitor not selected');
      _notExecuted('monitor-jvm-fresh', 'monitor not selected');
    }
    await _faultScenarios(p, c);
    for (final name in [
      'wrong-key',
      'untrusted',
      'wrong-password',
      'expired',
      'hostname-mismatch'
    ]) {
      final file = settings!.rpc.negativeConfigs[name];
      if (file == null) {
        _notExecuted(name, 'negative material reference not supplied');
        continue;
      }
      await _check(name, () => _negativeMaterial(file));
    }
    await _check('provider-natural-close', () => s.finish(p));
    await _check('absent-provider', () async {
      final result = await s.call(
          c, caller.profile.transports.first, 'absent-provider-new-query');
      requireNetworkRpc(RegExp(r'^ERROR\nZERO-RPC-[A-Z-]+$').hasMatch(result),
          'absent provider returned success or an unstable error');
    });
    if (caller.profile.monitor)
      await _check('monitor-without-provider', () => _jvmFresh(c));
    else
      _notExecuted('monitor-without-provider', 'monitor not selected');
    await _check('caller-natural-close', () => s.finish(c));
  }

  Future<void> _readyQuery(NetworkRpcChild child, {String? expected}) async {
    final probes = <Map<String, Object?>>[];
    for (var attempt = 0; attempt < 5; attempt++) {
      final text = settings!.user != null && expected != null
          ? settings!.user!.request
          : 'acceptance-ready-new-query-$attempt';
      final response =
          await session!.call(child, caller.profile.transports.first, text);
      probes.add({
        'newQuery': attempt + 1,
        'success': response == (expected ?? 'OK\n$text')
      });
      child.record['readinessProbes'] = probes;
      if (response == (expected ?? 'OK\n$text')) return;
      requireNetworkRpc(response.startsWith('ERROR\nZERO-RPC-'),
          'unexpected readiness query response');
      if (attempt < 4) {
        await session!
            .wait(Future<void>.delayed(const Duration(milliseconds: 300)));
      }
    }
    throw const NetworkAcceptanceFailure(
        'provider never answered the bounded explicit readiness queries');
  }

  Future<void> _jvmFresh(NetworkRpcChild child) async {
    for (var attempt = 0; attempt < 30; attempt++) {
      final status = (await session!.http(child, '/ready')).$1;
      if (status == 200) break;
      requireNetworkRpc(status == 503, 'unexpected JVM readiness status');
      await session!
          .wait(Future<void>.delayed(const Duration(milliseconds: 100)));
    }
    final (status, metrics) = await session!.http(child, '/metrics');
    requireNetworkRpc(
        status == 200 &&
            metrics.contains('zero_monitor_ready 1.0') &&
            metrics.contains('zero_jvm_memory_used_bytes'),
        'JVM metrics are not fresh');
    requireNetworkRpc(
        (await session!.http(child, '/ready')).$1 == 200 &&
            (await session!.http(child, '/health')).$1 == 200,
        'JVM monitor not ready or healthy');
  }

  Future<void> _negativeMaterial(String file) async {
    final child = await session!.start(caller, 'caller', file);
    try {
      await session!.ready(child, caller);
    } on ProcessExecutionException {
      requireNetworkRpc(await session!.exit(child) == 1,
          'negative configuration did not fail startup');
      _requireNoReady(child);
      return;
    }
    final response = await session!.call(
        child, caller.profile.transports.first, 'negative-material-new-query');
    requireNetworkRpc(RegExp(r'^ERROR\nZERO-RPC-[A-Z-]+$').hasMatch(response),
        'negative materials returned a successful query');
    await session!.finish(child);
  }

  Future<void> _configurationFailures() async {
    for (final (name, args, reference, rpcConfig, monitorToken) in [
      (
        'invalid-arguments',
        <String>['unknown'],
        settings!.rpc.callerConfig,
        true,
        true
      ),
      (
        'missing-config',
        caller.profile.arguments('caller', caller.configRoot),
        settings!.rpc.callerConfig,
        false,
        true
      ),
      (
        'mismatched-role',
        caller.profile.arguments('caller', caller.configRoot),
        settings!.rpc.providerConfig,
        true,
        true
      ),
    ]) {
      await _check(
          name,
          () => _refused(caller, 'caller', args, reference,
              rpcConfig: rpcConfig, monitorToken: monitorToken));
    }
    if (caller.profile.config) {
      await _check('csv-before-resources', () async {
        final empty =
            await Directory(path.join(evidence.path, 'empty-csv')).create();
        final occupied = caller.profile.monitor
            ? await ServerSocket.bind(InternetAddress.loopbackIPv4, 0)
            : null;
        try {
          for (final (project, role, file) in [
            (provider, 'provider', settings!.rpc.providerConfig),
            (caller, 'caller', settings!.rpc.callerConfig)
          ]) {
            final child = await _refused(
                project,
                role,
                project.profile.arguments(role, empty.path,
                    monitorPort: occupied?.port ?? 0),
                file);
            requireNetworkRpc(
                child.managed.stderrLines
                    .any((line) => line.contains('ZERO-CONFIG-')),
                'CSV failure did not precede resource acquisition');
          }
        } finally {
          await occupied?.close();
        }
      });
    } else
      _notExecuted('csv-before-resources', 'CSV not selected');
    if (caller.profile.monitor) {
      await _check('missing-monitor-credential', () async {
        for (final (project, role, file) in [
          (provider, 'provider', settings!.rpc.providerConfig),
          (caller, 'caller', settings!.rpc.callerConfig)
        ]) {
          await _refused(project, role,
              project.profile.arguments(role, project.configRoot), file,
              monitorToken: false);
        }
      });
    } else
      _notExecuted('missing-monitor-credential', 'monitor not selected');
  }

  Future<NetworkRpcChild> _refused(NetworkRpcAcceptanceProject project,
      String role, List<String> args, String reference,
      {bool rpcConfig = true, bool monitorToken = true}) async {
    final child = await session!.start(project, role, reference,
        arguments: args, rpcConfig: rpcConfig, monitorToken: monitorToken);
    await child.managed.process.stdin.close();
    requireNetworkRpc(await session!.exit(child) == 1,
        'invalid configuration did not exit with failure');
    _requireNoReady(child);
    requireNetworkRpc(
        child.managed.stderrLines.any((line) =>
            RegExp(r'^NETWORK_RPC_[A-Z_]+FAILED ZERO-').hasMatch(line)),
        'failure did not use the documented stable error marker');
    return child;
  }

  void _requireNoReady(NetworkRpcChild child) {
    requireNetworkRpc(
        !child.managed.stdoutLines.any((line) => RegExp(
                r'^(?:BUSINESS_READY|QUERY_REGISTERED|CONFIG_OK|MONITOR_LISTEN)')
            .hasMatch(line)),
        'failed startup acquired a ready resource');
  }

  Future<void> _faultScenarios(NetworkRpcChild p, NetworkRpcChild c) async {
    if (fault == null) {
      for (final name in [
        'fault-preflight',
        'fault-query-failure',
        'fault-jvm-fresh',
        'fault-recovery'
      ]) {
        _notExecuted(name, 'explicit Docker fault target not supplied');
      }
      return;
    }
    await _check('fault-preflight', () => fault!.validate());
    await fault!.withPaused(() async {
      try {
        await _check('fault-query-failure', () async {
          final result = await session!
              .call(c, caller.profile.transports.first, 'paused-new-query');
          requireNetworkRpc(
              RegExp(r'^ERROR\nZERO-RPC-[A-Z-]+$').hasMatch(result),
              'paused transport returned success');
        });
        if (caller.profile.monitor)
          await _check('fault-jvm-fresh', () async {
            await _jvmFresh(p);
            await _jvmFresh(c);
          });
        else
          _notExecuted('fault-jvm-fresh', 'monitor not selected');
      } on Object {
        // runner和helper各自观察取消；统一callback的错误类型，避免先到的观察被误记失败。
        if (cancelled) throw const NetworkDockerFaultCancelled();
        rethrow;
      }
    }, actionTimeout: settings!.rpc.timeout);
    await _check('fault-recovery', () => _readyQuery(c));
  }

  Future<void> _userScenario() async {
    final user = settings!.user!;
    late NetworkRpcChild p;
    late NetworkRpcChild c;
    await _check('user-extensions', () async {
      p = await session!.start(
          provider, 'provider', settings!.rpc.providerConfig,
          mainClass: user.providerMainClass);
      await session!.ready(p, provider);
      c = await session!.start(caller, 'caller', settings!.rpc.callerConfig,
          mainClass: user.callerMainClass);
      await session!.ready(c, caller);
      await _readyQuery(c, expected: user.expectedResponse);
      for (final transport in caller.profile.transports) {
        requireNetworkRpc(
            await session!.call(c, transport, user.request) ==
                user.expectedResponse,
            'dual user service response differs');
      }
    });
    if (user.controlledResponsePrefix != null) {
      await _controlledUnknown(p, c, user.controlledResponsePrefix!);
      await _controlledDrain(p, c, user.controlledResponsePrefix!);
    } else {
      await session!.finish(c);
    }
    await session!.finish(p);
  }

  Future<void> _marker(NetworkRpcChild child, String marker) async {
    await session!.wait(child.managed.waitForOutput(
        (line) => line.text == marker,
        timeout: settings!.rpc.timeout));
  }

  Future<void> _command(
      NetworkRpcChild child, String command, String marker) async {
    child.managed.process.stdin.writeln(command);
    await child.managed.process.stdin.flush();
    await _marker(child, marker);
  }

  Future<void> _controlledUnknown(
      NetworkRpcChild p, NetworkRpcChild c, String prefix) async {
    await _check('remote-unknown-result', () async {
      final response =
          session!.call(c, caller.profile.transports.first, 'slow:1');
      response.ignore(); // 取消/标记失败时仍由session清理，防止尚未await的线缆Future无人观察。
      await _marker(p, 'USER_SLOW_STARTED 1');
      requireNetworkRpc(await response == 'ERROR\nZERO-RPC-REQUEST-TIMEOUT',
          'controlled remote query did not time out with the stable code');
      await _command(p, 'status 1', 'USER_STAGE 1 pending=true calls=1');
      await _command(c, 'pending 1', 'USER_PENDING 1 0');
      await _command(p, 'complete 1', 'USER_SLOW_COMPLETED 1 calls=1');
      await _command(p, 'status 3', 'USER_STAGE 3 pending=false calls=1');
      requireNetworkRpc(
          await session!
                  .call(c, caller.profile.transports.first, 'after-unknown') ==
              'OK\n${prefix}after-unknown',
          'same caller did not recover for an explicit new query');
    });
    checks['remote-unknown-result']!.addAll({
      'callerOutcome': 'timeout; remote result unknown at return',
      'providerBusinessStageAtTimeout': 'pending',
      'slowInvocations': 1,
      'callerPendingAfterTimeout': 0,
      'implicitRetryOrFallback': false,
      'completion': 'explicit; same caller explicit new query passed'
    });
  }

  Future<void> _controlledDrain(
      NetworkRpcChild p, NetworkRpcChild c, String prefix) async {
    await _check('inflight-drain', () async {
      final response =
          session!.call(c, caller.profile.transports.first, 'slow:2');
      response.ignore();
      await _marker(p, 'USER_SLOW_STARTED 2');
      await _command(p, 'status 2', 'USER_STAGE 2 pending=true calls=2');
      await _command(c, 'pending 2', 'USER_PENDING 2 1');
      await c.managed.process.stdin.close();
      await _marker(c, 'USER_CLOSING caller');
      final exited = await Future.any([
        c.managed.exitCode.then((_) => true),
        Future<bool>.delayed(const Duration(milliseconds: 100), () => false)
      ]);
      requireNetworkRpc(
          !exited, 'caller closed before its business stage drained');
      if (caller.profile.monitor) await _jvmFresh(c);
      await _command(p, 'complete 2', 'USER_SLOW_COMPLETED 2 calls=2');
      requireNetworkRpc(await response == 'OK\n${prefix}slow:2',
          'in-flight response was lost during natural caller close');
      await session!.finish(c, inputClosed: true);
    });
    checks['inflight-drain']!.addAll({
      'owner': 'caller business network and RPC',
      'providerBusinessStageAtEof': 'pending',
      'callerPendingAtEof': 1,
      'completion': 'explicit before drain budget; existing response preserved',
      'monitor': caller.profile.monitor
          ? 'fresh JVM only during drain'
          : 'not selected',
      'naturalExit': 0,
      'portsReleased': true
    });
  }

  Future<void> _report(bool passed) async {
    await File(path.join(evidence.path, 'report.json'))
        .writeAsString(const JsonEncoder.withIndent('  ').convert({
      'schema': 'zero.prototype.network-rpc-acceptance',
      'schemaVersion': '1.0.0',
      'status': passed
          ? 'passed'
          : cancelled &&
                  !faultRecoveryFailed &&
                  session?.secretOutput != true &&
                  session?.unsafeDiagnostics != true &&
                  session?.cleanupFailures.isEmpty != false
              ? 'cancelled'
              : 'failed',
      'recordedAtUtc': DateTime.now().toUtc().toIso8601String(),
      'settingsReference': settingsFile,
      'timedOut': timedOut,
      'faultRecoveryFailed': faultRecoveryFailed,
      'error': error,
      'sources': sources,
      'materials': materials,
      'checks': checks,
      'commands': [...?session?.commands, ...?fault?.commands],
      'cleanupFailures': session?.cleanupFailures ?? const [],
      'fault': fault?.report,
      'preconditions': {
        'configuration':
            'read-only external role materials and CSV directories',
        'build':
            'not-executed; build quality and copy runtime dependencies first',
        'mavenMode': 'not-executed',
        'mavenCache': 'not-assessed'
      },
      'coverage': 'selected scenarios only; not-executed is not passed',
      'limits': [
        'default idle EOF is not an in-flight drain proof',
        'JVM ready does not prove Kafka or business health',
        'no production load/HA/SLO',
        'hard termination cannot guarantee cleanup'
      ],
    }));
  }
}
