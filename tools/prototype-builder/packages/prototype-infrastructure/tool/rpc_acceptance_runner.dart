import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as path;
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'rpc_acceptance_config.dart';
import 'network_acceptance_config.dart';
import 'network_acceptance_docker_fault.dart';
import 'network_rpc_acceptance_project.dart';
import 'network_rpc_acceptance_session.dart';
import 'rpc_acceptance_profile.dart';
import 'rpc_acceptance_project.dart';

/// 仅用于RPC专项。失败正文使用固定说明，外部异常不回显材料内容。
class RpcAcceptanceFailure implements Exception {
  final String message;
  const RpcAcceptanceFailure(this.message);
  @override
  String toString() => message;
}

/// 一个本次创建的直接Java进程及其非敏感报告，不扫描/终止其他PID。
class RpcAcceptanceProcess {
  final ManagedProcess managed;
  final Map<String, Object?> record;
  bool finished = false;
  int sequence = 0;
  final String? token;
  int? monitorPort;
  RpcAcceptanceProcess(this.managed, this.record, this.token);
}

/// 真实独立工程验收；不构建、不改外部配置，不隐式启停Kafka。
/// execute统一回收本次PID并恢复显式pause目标；cancel与Ctrl+C共用处理。
class RpcAcceptanceRunner {
  final String settingsFile;
  final Directory evidence;
  final IoProcessAdapter adapter;
  final List<RpcAcceptanceProcess> processes = [];
  final List<Map<String, Object?>> commands = [];
  final Map<String, Object?> sources = {};
  final Map<String, Map<String, Object?>> checks = {
    for (final name in [
      'preflight',
      'fault-preflight',
      'default-provider',
      'unicode',
      'empty',
      'maximum',
      'concurrent-callers',
      'duplicate-read',
      'oversize',
      'invalid-utf8',
      'wrong-key',
      'untrusted',
      'wrong-password',
      'expired',
      'hostname-mismatch',
      'default-close',
      'absent-provider',
      'missing-config',
      'mismatched-role',
      'user-provider',
      'user-caller',
      'user-normal',
      'business-error',
      'unknown-result',
      'connection-loss',
      'same-process-recovery',
      'user-caller-close',
      'user-provider-close',
      'diagnostic-binding',
      'no-secret-output',
      'monitor-authentication',
      'monitor-jvm-fresh',
      'monitor-during-unknown',
      'monitor-during-outage',
      'monitor-without-provider'
    ])
      name: {'status': 'not-executed'}
  };
  final List<String> _secrets = [];
  final List<String> cleanupFailures = [];
  RpcAcceptanceConfig? config;
  String? error;
  bool cancelled = false;
  bool timedOut = false;
  bool faultRecoveryFailed = false;
  NetworkDockerPauseFault? fault;
  RpcAcceptanceProfile? profile;
  final projects = <String, RpcAcceptanceProject>{};
  final _starting = <Future<RpcAcceptanceProcess>>{};
  bool _closing = false;
  bool _secretOutput = false;
  bool _unsafeDiagnostics = false;
  int _processNumber = 0;
  int _diagnosticProjects = 0;

  RpcAcceptanceRunner(this.settingsFile, this.evidence,
      {this.adapter = const IoProcessAdapter()});

  /// 请求取消；启动与取消交错时，新PID也由_start检查并释放。
  Future<void> cancel() async {
    cancelled = true;
    fault?.cancel();
    for (final process in List.of(processes)) {
      if (process.finished) continue;
      process.record['cancelRequested'] = true;
      try {
        process.record['exitCode'] = await process.managed.stop();
      } on Object {
        cleanupFailures.add('cancel child stop failed');
      }
    }
  }

  Future<int> execute() async {
    var passed = false;
    try {
      await check('preflight', _preflight);
      if (fault != null)
        await check('fault-preflight', () => fault!.validate());
      await _defaultScenarios();
      await _userScenarios();
      passed = true;
    } on TimeoutException {
      timedOut = true;
      error = 'stage timed out';
    } on RpcAcceptanceFailure catch (failure) {
      error = failure.message;
    } on NetworkAcceptanceFailure catch (failure) {
      error = failure.message;
    } on NetworkDockerFaultRecoveryFailure {
      faultRecoveryFailed = true;
      error =
          'Docker fault restoration could not be confirmed; inspect exact recorded target';
    } on Object catch (failure) {
      error = 'acceptance failed: ${failure.runtimeType}';
    } finally {
      _closing = true;
      for (final start in _starting.toList()) {
        try {
          await start.timeout(const Duration(seconds: 10));
        } on Object {
          cleanupFailures
              .add('pending child start cleanup could not be confirmed');
        }
      }
      for (final process in processes) {
        try {
          if (!process.finished) {
            process.record['cleanupStop'] = true;
            process.record['exitCode'] = await process.managed.stop();
            process.finished = true;
          }
          try {
            await _releaseMonitor(process);
          } on Object {
            cleanupFailures.add('monitor port release could not be confirmed');
          }
          final raw = _output(process);
          _secretOutput = _secretOutput ||
              _secrets
                  .any((secret) => secret.isNotEmpty && raw.contains(secret));
          _unsafeDiagnostics = _unsafeDiagnostics ||
              RegExp(r'StaticLoggerBinder|no-operation \(NOP\)|multiple SLF4J|No SLF4J providers|(?:Producer|Consumer|AdminClient)Config values:|sasl\.jaas\.config',
                      caseSensitive: false)
                  .hasMatch(raw);
          await _saveLog(process);
        } on Object {
          cleanupFailures.add('child cleanup failed');
        } finally {
          try {
            await process.managed.dispose();
          } on Object {
            cleanupFailures.add('child capture disposal failed');
          }
        }
      }
      if (processes.isNotEmpty) {
        checks['no-secret-output'] = {
          'status': _secretOutput ? 'failed' : 'passed'
        };
        if (_diagnosticProjects == 2)
          checks['diagnostic-binding'] = {
            'status': _unsafeDiagnostics ? 'failed' : 'passed'
          };
      }
      for (final state in checks.values) {
        if (state['status'] == 'running')
          state['status'] = cancelled ? 'cancelled' : 'failed';
        if (state['status'] == 'not-executed')
          state['reason'] ??=
              'not selected, not configured, or earlier stage did not execute';
      }
      passed = passed &&
          !cancelled &&
          !faultRecoveryFailed &&
          cleanupFailures.isEmpty &&
          checks.values.every((state) =>
              state['status'] != 'failed' && state['status'] != 'cancelled');
      await _report(passed
          ? 'passed'
          : cancelled &&
                  !faultRecoveryFailed &&
                  !_secretOutput &&
                  !_unsafeDiagnostics &&
                  cleanupFailures.isEmpty
              ? 'cancelled'
              : 'failed');
    }
    final code = faultRecoveryFailed ||
            _secretOutput ||
            _unsafeDiagnostics ||
            cleanupFailures.isNotEmpty
        ? 1
        : cancelled
            ? 130
            : passed
                ? 0
                : 1;
    stdout.writeln('RPC_ACCEPTANCE_EXIT=$code ${evidence.path}');
    return code;
  }

  Future<void> check(String name, Future<void> Function() action) async {
    if (cancelled) throw const RpcAcceptanceFailure('acceptance cancelled');
    checks[name]!['status'] = 'running';
    await _report('running');
    try {
      await action();
      if (cancelled) throw const RpcAcceptanceFailure('acceptance cancelled');
      checks[name]!['status'] = 'passed';
    } on Object {
      checks[name]!['status'] = cancelled ? 'cancelled' : 'failed';
      rethrow;
    } finally {
      await _report('running');
    }
  }

  static void require(bool condition, String message) {
    if (!condition) throw RpcAcceptanceFailure(message);
  }

  Future<void> _preflight() async {
    config = await RpcAcceptanceConfig.load(settingsFile);
    final c = config!;
    RpcAcceptanceProject? previous;
    for (final role in ['provider', 'caller']) {
      final root = role == 'provider' ? c.providerDirectory : c.callerDirectory;
      final project = await RpcAcceptanceProject.inspect(root,
          evidence: evidence.path, userRole: role);
      if (previous != null)
        require(previous.designDigest == project.designDigest,
            'provider and caller selected designs or sources differ');
      previous = project;
      projects[role] = project;
      profile = project.profile;
      sources[role] = project.report;
      if (project.report['diagnosticLogging'] != null) _diagnosticProjects++;
    }
    require(
        !networkPathsOverlap(
            projects['provider']!.root, projects['caller']!.root),
        'independent real project directories required');
    final references = <String, Object?>{};
    final forbidden = [
      ...projects.values.map((project) => project.root),
      evidence.path
    ];
    final provider = await readNetworkRpcMaterials(
        c.providerConfig, _secrets, references,
        positiveRole: 'provider', forbiddenRoots: forbidden);
    final caller = await readNetworkRpcMaterials(
        c.callerConfig, _secrets, references,
        positiveRole: 'caller', forbiddenRoots: forbidden);
    sources['provider-configuration'] = references['provider'];
    sources['caller-configuration'] = references['caller'];
    require(
        provider['bootstrap'] == caller['bootstrap'] &&
            provider['namespace'] == caller['namespace'],
        'both configurations must use the same endpoint and namespace');
    for (final file in c.negativeConfigs.values) {
      await readNetworkRpcMaterials(file, _secrets, references,
          forbiddenRoots: forbidden);
    }
    if (c.fault != null) {
      fault = NetworkDockerPauseFault(
          target: NetworkDockerFaultTarget.fromJson(c.fault),
          workingDirectory: evidence.path,
          timeout: c.timeout,
          adapter: adapter);
      if (cancelled) fault!.cancel();
    }
  }

  Future<void> _defaultScenarios() async {
    late RpcAcceptanceProcess provider;
    await check('default-provider', () async {
      provider = await _start(
          'provider', 'group.zn.zero.prototype.RpcQueryMain', ['provider']);
      await _marker(provider, 'QUERY_REGISTERED');
    });
    if (profile!.monitor) {
      await check(
          'monitor-authentication', () => _monitorAuthentication([provider]));
      await check('monitor-jvm-fresh', () => _jvmFresh(provider));
    }
    for (final entry in {
      'unicode': utf8.encode('中文😀\nquote" slash\\'),
      'empty': <int>[],
      'maximum': List.filled(4096, 97)
    }.entries) {
      await check(entry.key, () => _client(entry.key, entry.value));
    }
    await check('concurrent-callers', () async {
      // 等待两端都结束后才传播失败，避免finally与尚在启动的子进程竞争。
      await Future.wait([
        _client('parallel-a', utf8.encode('caller-a')),
        _client('parallel-b', utf8.encode('caller-b'))
      ]);
    });
    await check('duplicate-read', () async {
      await _client('duplicate-a', utf8.encode('same-read'));
      await _client('duplicate-b', utf8.encode('same-read'));
    });
    await check('oversize',
        () => _client('oversize', List.filled(4097, 97), success: false));
    await check(
        'invalid-utf8', () => _client('invalid-utf8', [255], success: false));
    for (final entry in config!.negativeConfigs.entries) {
      await check(
          entry.key,
          () => _client(entry.key, utf8.encode('auth-check'),
              success: false, externalConfig: entry.value));
    }
    await check('default-close', () => _finish(provider, 'QUERY_CLOSED'));
    await check(
        'absent-provider',
        () => _client('absent-provider', utf8.encode('no-provider'),
            success: false));
    await check(
        'missing-config',
        () =>
            _client('missing-config', [], success: false, externalConfig: ''));
    await check(
        'mismatched-role',
        () => _client('mismatched-role', [],
            success: false, externalConfig: config!.providerConfig));
  }

  Future<void> _userScenarios() async {
    late RpcAcceptanceProcess provider;
    late RpcAcceptanceProcess caller;
    await check('user-provider', () async {
      provider =
          await _start('provider', 'example.rpcacceptance.CustomProvider', []);
      await _marker(provider, 'USER_PROVIDER_READY');
    });
    await check('user-caller', () async {
      caller =
          await _start('caller', 'example.rpcacceptance.InteractiveCaller', []);
      await _marker(caller, 'USER_CALLER_READY');
    });
    await check('user-normal', () async {
      require(
          await _call(caller, '中文', expected: 'user:中文'), 'user query failed');
    });
    await check('business-error', () async {
      require(!await _call(caller, 'reject'), 'business rejection was hidden');
    });
    await check('unknown-result', () async {
      require(!await _call(caller, 'slow'),
          'slow query should exceed caller deadline');
      await _marker(provider, 'USER_SLOW_STARTED');
      if (profile!.monitor)
        await check('monitor-during-unknown', () async {
          await _jvmFresh(provider);
          await _jvmFresh(caller);
        });
      provider.managed.process.stdin.writeln('complete');
      await provider.managed.process.stdin.flush();
      await provider.managed.waitForOutput(
          (line) => RegExp(r'^USER_INFLIGHT [1-9][0-9]*$').hasMatch(line.text),
          timeout: config!.timeout);
      await _marker(provider, 'USER_SLOW_COMPLETED');
    });
    if (profile!.monitor) {
      await check('monitor-authentication',
          () => _monitorAuthentication([provider, caller]));
      await check('monitor-jvm-fresh', () async {
        await _jvmFresh(provider);
        await _jvmFresh(caller);
      });
    }
    if (fault != null) {
      await fault!.withPaused(() async {
        try {
          await check('connection-loss', () async {
            require(!await _call(caller, 'during-outage'),
                'outage must not fall back to local success');
          });
          if (profile!.monitor)
            await check('monitor-during-outage', () async {
              await _jvmFresh(provider);
              await _jvmFresh(caller);
            });
        } on Object {
          if (cancelled) throw const NetworkDockerFaultCancelled();
          rethrow;
        }
      }, actionTimeout: config!.timeout);
      await check('same-process-recovery', () async {
        for (var attempt = 0; attempt < 3; attempt++) {
          if (await _call(caller, 'recovered-$attempt',
              expected: 'user:recovered-$attempt')) return;
        }
        throw const RpcAcceptanceFailure(
            'explicit new queries after recovery failed');
      });
    }
    await check(
        'user-caller-close', () => _finish(caller, 'USER_CALLER_CLOSED'));
    await check(
        'user-provider-close', () => _finish(provider, 'USER_PROVIDER_CLOSED'));
  }

  Future<RpcAcceptanceProcess> _start(
      String role, String main, List<String> args,
      {String? externalConfig}) async {
    require(!cancelled && !_closing, 'acceptance cancelled');
    final c = config!;
    final root = projects[role]!.root;
    final reference = externalConfig ??
        (role == 'provider' ? c.providerConfig : c.callerConfig);
    final generated = main == 'group.zn.zero.prototype.RpcQueryMain';
    final actualMain = generated ? profile!.mainClass : main;
    final actualArgs = generated && profile!.monitor
        ? [args.first, '0', ...args.skip(1)]
        : args;
    final arguments = [
      '-cp',
      'target/classes${Platform.isWindows ? ';' : ':'}target/dependency/*',
      actualMain,
      ...actualArgs
    ];
    final token = profile!.monitor
        ? base64Url
            .encode(List.generate(32, (_) => Random.secure().nextInt(256)))
            .replaceAll('=', '')
        : null;
    if (token != null) _secrets.add(token);
    final record = <String, Object?>{
      'role': role,
      'command': ['java', ...arguments],
      'workingDirectory': root,
      'configurationReference': reference,
      'log': 'java-${++_processNumber}-$role.log',
      'exitCode': null,
      if (token != null) 'monitorCredential': 'fresh-per-child; not-recorded'
    };
    commands.add(record);
    final environment = networkRpcChildEnvironment(Platform.environment);
    if (reference.isNotEmpty) environment['ZERO_RPC_CONFIG_FILE'] = reference;
    if (token != null) environment['ZERO_MONITOR_BEARER_TOKEN'] = token;
    final starting = adapter
        .start('java', arguments,
            workingDirectory: root,
            environment: environment,
            includeParentEnvironment: false)
        .then((managed) async {
      record['pid'] = managed.process.pid;
      final process = RpcAcceptanceProcess(managed, record, token);
      processes.add(process);
      if (cancelled || _closing) {
        record['cleanupStop'] = true;
        record['exitCode'] = await managed.stop();
        process.finished = true;
      }
      return process;
    });
    _starting.add(starting);
    try {
      final process = await starting;
      require(!cancelled && !_closing, 'acceptance cancelled');
      return process;
    } finally {
      _starting.remove(starting);
    }
  }

  Future<void> _client(String name, List<int> bytes,
      {bool success = true, String? externalConfig}) async {
    final file = File(path.join(evidence.path, '$name-input.txt'));
    await file.writeAsBytes(bytes);
    final process = await _start('caller',
        'group.zn.zero.prototype.RpcQueryMain', ['caller', file.absolute.path],
        externalConfig: externalConfig);
    if (name == 'absent-provider' && profile!.monitor) {
      await check('monitor-without-provider', () => _jvmFresh(process));
    }
    final code = await _exit(process);
    final lines = process.managed.stdoutLines;
    if (success) {
      require(
          code == 0 &&
              lines.contains('QUERY_OK ${base64.encode(bytes)}') &&
              lines.contains('QUERY_PENDING 0') &&
              lines.contains('QUERY_CLOSED'),
          'caller success or pending/close contract failed');
    } else {
      require(
          code != 0 &&
              !lines.any((line) => line.startsWith('QUERY_OK')) &&
              process.managed.stderrLines.any((line) =>
                  line.startsWith('${profile!.errorMarker} ZERO-RPC-')),
          'caller must reject with an explicit RPC error');
    }
  }

  Future<bool> _call(RpcAcceptanceProcess caller, String text,
      {String? expected}) async {
    final sequence = ++caller.sequence;
    caller.managed.process.stdin.writeln(text);
    await caller.managed.process.stdin.flush();
    await _marker(caller, 'USER_PENDING $sequence 0');
    final ok = caller.managed.stdoutLines
        .where((v) => v.startsWith('USER_OK $sequence '))
        .toList();
    if (ok.isNotEmpty) {
      if (expected != null)
        require(
            ok.single ==
                'USER_OK $sequence ${base64.encode(utf8.encode(expected))}',
            'custom response mismatch');
      return true;
    }
    require(
        caller.managed.stdoutLines
            .any((v) => v.startsWith('USER_FAILED $sequence ZERO-RPC-')),
        'user failure missing RPC error');
    return false;
  }

  Future<void> _marker(RpcAcceptanceProcess process, String marker) async {
    await process.managed
        .waitForOutput((line) => line.text == marker, timeout: config!.timeout);
  }

  Future<int> _exit(RpcAcceptanceProcess process) async {
    final code = await process.managed.exitCode.timeout(config!.timeout);
    process.record['exitCode'] = code;
    process.finished = true;
    await _releaseMonitor(process);
    await _saveLog(process);
    return code;
  }

  Future<void> _finish(RpcAcceptanceProcess process, String marker) async {
    await process.managed.process.stdin.close();
    require(
        await _exit(process) == 0 &&
            process.managed.stdoutLines.contains(marker),
        'natural close failed');
  }

  Future<int> _monitorPort(RpcAcceptanceProcess process) async {
    if (process.monitorPort != null) return process.monitorPort!;
    final line = await process.managed.waitForOutput(
        (line) => line.text.startsWith('MONITOR_LISTEN 127.0.0.1:'),
        timeout: config!.timeout);
    final port = int.tryParse(line.text.split(':').last);
    require(port != null && port > 0 && port <= 65535, 'invalid monitor port');
    process.monitorPort = port;
    process.record['monitorPort'] = port;
    return port!;
  }

  Future<(int, String)> _http(RpcAcceptanceProcess process, String route,
      {bool authenticated = true}) async {
    require(!cancelled, 'acceptance cancelled');
    final client = HttpClient()..connectionTimeout = config!.timeout;
    try {
      final port = await _monitorPort(process);
      final request = await client
          .getUrl(Uri.parse('http://127.0.0.1:$port$route'))
          .timeout(config!.timeout);
      if (authenticated)
        request.headers.set('Authorization', 'Bearer ${process.token}');
      final response = await request.close().timeout(config!.timeout);
      final bytes = <int>[];
      await response.forEach((chunk) {
        require(bytes.length + chunk.length <= 262144,
            'monitor response exceeds budget');
        bytes.addAll(chunk);
      }).timeout(config!.timeout);
      return (response.statusCode, utf8.decode(bytes));
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _monitorAuthentication(
      List<RpcAcceptanceProcess> selected) async {
    for (final process in selected) {
      for (final route in ['/metrics', '/health', '/ready']) {
        require((await _http(process, route, authenticated: false)).$1 == 401,
            'monitor accepted missing credentials');
      }
    }
  }

  Future<void> _jvmFresh(RpcAcceptanceProcess process) async {
    for (var attempt = 0; attempt < 30; attempt++) {
      final status = (await _http(process, '/ready')).$1;
      if (status == 200) break;
      require(status == 503, 'unexpected JVM readiness status');
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final (status, metrics) = await _http(process, '/metrics');
    require(
        status == 200 &&
            metrics.contains('zero_monitor_ready 1.0') &&
            metrics.contains('zero_jvm_memory_used_bytes'),
        'JVM metrics are not fresh');
    require(
        (await _http(process, '/ready')).$1 == 200 &&
            (await _http(process, '/health')).$1 == 200,
        'JVM monitor not ready or healthy');
  }

  Future<void> _releaseMonitor(RpcAcceptanceProcess process) async {
    if (!profile!.monitor || process.record['monitorPortReleased'] == true)
      return;
    final markers = process.managed.stdoutLines
        .where((line) => line.startsWith('MONITOR_LISTEN 127.0.0.1:'))
        .toList();
    if (markers.isEmpty) return; // 参数/输入在取得监控之前失败。
    final port = await _monitorPort(process);
    final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, port)
        .timeout(config!.timeout);
    await listener.close();
    process.record['monitorPortReleased'] = true;
  }

  String _output(RpcAcceptanceProcess process) => [
        ...process.managed.stdoutLines,
        ...process.managed.stderrLines
      ].join('\n');

  Future<void> _saveLog(RpcAcceptanceProcess process) async {
    var text =
        'STDOUT\n${process.managed.stdoutLines.join('\n')}\nSTDERR\n${process.managed.stderrLines.join('\n')}\n';
    for (final secret in _secrets) {
      text = text.replaceAll(secret, '[REDACTED]');
    }
    await File(path.join(evidence.path, process.record['log']! as String))
        .writeAsString(text);
  }

  Future<void> _report(String status) async {
    await File(path.join(evidence.path, 'report.json'))
        .writeAsString(const JsonEncoder.withIndent('  ').convert({
      'schema': 'zero.prototype.rpc-acceptance',
      'schemaVersion': '1.0.0',
      'profile': profile?.id,
      'status': status,
      'recordedAtUtc': DateTime.now().toUtc().toIso8601String(),
      'settingsReference': settingsFile,
      'timedOut': timedOut,
      'faultRecoveryFailed': faultRecoveryFailed,
      'error': error,
      'cleanupFailures': cleanupFailures,
      'sources': sources,
      'checks': checks,
      'commands': [...commands, ...?fault?.commands],
      'preconditions': {
        'configuration': 'read-only external properties; no setup or rotation',
        'build': 'not-executed; quality and runtime dependency copy required',
        'mavenMode': 'not-executed',
        'mavenCache': 'not-assessed'
      },
      'coverage': 'selected scenarios only; not-executed is not passed',
      'fault': fault?.report,
      'limits': [
        'no production load/HA',
        'no automatic certificate mutation',
        'hard termination cannot guarantee report or cleanup'
      ]
    }));
  }
}
