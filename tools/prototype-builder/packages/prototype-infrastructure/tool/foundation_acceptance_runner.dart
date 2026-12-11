import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 本机基础能力的真实验收；不构建、不修改工程、不管理外部服务。
/// 只有本工具创建的Java PID可被取消；日志落盘前先检查秘密再脱敏。
class FoundationAcceptanceRunner {
  final String root;
  final Directory evidence;
  final Duration timeout;
  final IoProcessAdapter processes = const IoProcessAdapter();
  final commands = <Map<String, Object?>>[];
  final source = <String, Object?>{};
  final checks = <String, String>{
    for (final name in [
      'ownership',
      'build-preconditions',
      'startup',
      'monitor-authentication',
      'monitor-ready-metrics',
      'natural-exit',
      'port-reuse',
      'missing-csv',
      'missing-credential',
      'occupied-port',
      'no-secret-output',
    ])
      name: 'not-executed'
  };
  final _running = <(ManagedProcess, Map<String, Object?>)>[];
  final _cancelled = Completer<void>();
  final _secrets = <String>[];
  String? profile;
  String? error;
  bool timedOut = false;
  bool get cancelled => _cancelled.isCompleted;
  bool get hasConfig => profile != monitorProfileId;
  bool get hasMonitor => profile != configCsvProfileId;

  FoundationAcceptanceRunner(this.root, this.evidence, this.timeout);

  /// 可在执行中主动取消；execute统一负责停止、日志和报告，不重复dispose。
  Future<void> cancel() async {
    if (!cancelled) _cancelled.complete();
  }

  Future<T> _wait<T>(Future<T> future) => Future.any([
        future.timeout(timeout),
        _cancelled.future
            .then<T>((_) => throw StateError('acceptance cancelled')),
      ]);

  Future<void> _check(String name, Future<void> Function() action) async {
    if (cancelled) throw StateError('acceptance cancelled');
    checks[name] = 'running';
    await action();
    checks[name] = 'passed';
  }

  /// 报告分别记录失败、未执行和取消；非零退出不冒充通过。
  Future<int> execute() async {
    var passed = false;
    try {
      await _preflight();
      await _exercise();
      passed = !cancelled;
    } on TimeoutException catch (failure) {
      timedOut = true;
      error = _redact(failure.toString());
    } on Object catch (failure) {
      error = _redact(failure.toString());
    } finally {
      checks.updateAll((_, state) =>
          state == 'running' ? (cancelled ? 'cancelled' : 'failed') : state);
      for (final (process, record) in _running) {
        try {
          record['exitCode'] ??=
              await process.stop().timeout(const Duration(seconds: 10));
          record['cleanup'] = 'stopped';
          // 原始输出检查在脱敏之前执行，失败/取消也不跳过。
          final raw =
              [...process.stdoutLines, ...process.stderrLines].join('\n');
          if (_secrets.any(raw.contains)) {
            passed = false;
            checks['no-secret-output'] = 'failed';
            error = 'credential appeared in child output';
          }
          await File(path.join(evidence.path, record['log'] as String))
              .writeAsString(_redact(raw));
        } on Object catch (failure) {
          passed = false;
          record['cleanup'] = 'failed';
          error = _redact('cleanup: $failure');
        } finally {
          await process.dispose();
        }
      }
      if (_running.isNotEmpty && checks['no-secret-output'] != 'failed') {
        checks['no-secret-output'] = 'passed';
      }
      passed = passed && !cancelled;
      await File(path.join(evidence.path, 'report.json'))
          .writeAsString(const JsonEncoder.withIndent('  ').convert({
        'schema': 'zero.prototype.foundation-acceptance',
        'schemaVersion': '1.0.0',
        'profile': profile,
        'workingDirectory': root,
        'recordedAtUtc': DateTime.now().toUtc().toIso8601String(),
        'status': cancelled
            ? 'cancelled'
            : passed
                ? 'passed'
                : 'failed',
        'timedOut': timedOut,
        'error': error,
        'source': source,
        'preconditions': {
          'build':
              'not-executed; build using generated README before this command',
          'quality': profile == configMonitorProfileId
              ? 'available; not-executed'
              : profile == null
                  ? 'not-assessed'
                  : 'not-provided-by-standalone-profile',
          'mavenMode': 'not-executed',
          'mavenCache': 'not-assessed',
          'credentials':
              'fresh random child-environment token; parent ZERO_* and Java option injection removed',
          'network': 'real loopback HTTP; no external services',
          'configuration':
              'original generated CSV read-only; missing-file case in isolated evidence directory',
        },
        'checks': checks,
        'commands': commands,
        'limits': [
          'no production capacity/SLO',
          'no Prometheus/Grafana deployment',
          'no inference from forced cancellation to graceful Java shutdown',
          'external hard termination cannot guarantee report or cleanup'
        ],
      }));
    }
    stdout.writeln(
        'FOUNDATION_ACCEPTANCE_${passed ? 'PASSED' : 'FAILED'} ${evidence.path}');
    return cancelled
        ? 130
        : passed
            ? 0
            : 1;
  }

  Future<void> _preflight() async {
    await _check('ownership', () async {
      final state = OwnershipManifest.fromJson(jsonDecode(
          await File(path.join(root, '.prototype-builder/ownership.json'))
              .readAsString()) as Map<String, dynamic>);
      profile = state.profileId;
      if (![configCsvProfileId, monitorProfileId, configMonitorProfileId]
          .contains(profile)) {
        throw StateError(
            'only CSV, monitor or explicit no-GM combination accepted');
      }
      for (final entry in state.files) {
        if (sha256
                .convert(await File(path.join(root, entry.path)).readAsBytes())
                .toString() !=
            entry.sha256) {
          throw StateError('managed file changed: ${entry.path}');
        }
      }
      final b = BlueprintDocument.fromJson(jsonDecode(
          await File(path.join(root, 'blueprint.json')).readAsString()));
      final blockers = switch (profile) {
        configCsvProfileId => ConfigCsvPlan.resolve(b).blockers,
        monitorProfileId => MonitorPlan.resolve(b).blockers,
        _ => ConfigMonitorPlan.resolve(b).blockers,
      };
      if (blockers.isNotEmpty)
        throw StateError('blueprint failed profile validation');
      for (final file in ['blueprint.json', 'reports/repository-source.json']) {
        source[file] = sha256
            .convert(await File(path.join(root, file)).readAsBytes())
            .toString();
      }
      final manifest = jsonDecode(
          await File(path.join(root, 'reports/repository-source.json'))
              .readAsString());
      source['snapshotSha256'] = manifest['snapshotSha256'];
      source['version'] = manifest['version'];
    });
    await _check('build-preconditions', () async {
      final main = path.join(
          root,
          'target/classes/group/zn/zero/prototype',
          profile == monitorProfileId
              ? 'monitor/MonitorMain.class'
              : 'config/${hasMonitor ? 'ConfigMonitorMain' : 'ConfigMain'}.class');
      if (!await File(main).exists() ||
          (hasConfig &&
              !await Directory(path.join(root, 'target/dependency'))
                  .exists())) {
        throw StateError(
            'build first and copy runtime dependencies using generated README');
      }
      source['mainClassSha256'] =
          sha256.convert(await File(main).readAsBytes()).toString();
    });
  }

  List<String> _arguments({String? config, int port = 0, int seconds = 6}) => [
        '-cp',
        'target/classes${Platform.isWindows ? ';' : ':'}target/dependency/*',
        'group.zn.zero.prototype.${profile == monitorProfileId ? 'monitor.MonitorMain' : hasMonitor ? 'config.ConfigMonitorMain' : 'config.ConfigMain'}',
        if (hasConfig) config ?? 'config',
        if (hasMonitor) ...['$port', '$seconds'],
      ];

  Future<(ManagedProcess, Map<String, Object?>)> _start(
      String name, List<String> args, String token) async {
    if (cancelled) throw StateError('acceptance cancelled');
    // 不继承用户生产凭据或Java agent参数；其它系统环境保持。
    final environment = Map<String, String>.of(Platform.environment)
      ..removeWhere((key, _) =>
          key.toUpperCase().startsWith('ZERO_') ||
          ['JAVA_TOOL_OPTIONS', 'JDK_JAVA_OPTIONS', '_JAVA_OPTIONS']
              .contains(key.toUpperCase()))
      ..['ZERO_MONITOR_BEARER_TOKEN'] = token
      ..['ZERO_GM_OPERATOR_TOKEN'] = 'unused-invalid-token'
      ..['ZERO_GM_REVIEWER_TOKEN'] = 'unused-invalid-token';
    final record = <String, Object?>{
      'command': ['java', ...args],
      'workingDirectory': root,
      'log': '$name.log',
      'exitCode': null
    };
    commands.add(record);
    final process = await processes.start('java', args,
        workingDirectory: root,
        environment: environment,
        includeParentEnvironment: false);
    record['pid'] = process.process.pid;
    _running.add((process, record));
    return (process, record);
  }

  Future<void> _exercise() async {
    final random = Random.secure();
    final token = base64Url
        .encode(List.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
    _secrets.add(token);
    late ManagedProcess server;
    late Map<String, Object?> record;
    int? port;
    await _check('startup', () async {
      (server, record) = await _start(
          'server', _arguments(), hasMonitor ? token : 'unused-invalid-token');
      final marker = hasMonitor ? 'MONITOR_LISTEN ' : 'CONFIG_OK ';
      final line = await _wait(server.waitForOutput(
          (line) => line.text.startsWith(marker),
          timeout: timeout));
      if (hasMonitor) {
        final match = RegExp(r'^MONITOR_LISTEN 127[.]0[.]0[.]1:(\d+)$')
            .firstMatch(line.text);
        if (match == null) throw StateError('invalid loopback listener marker');
        port = int.parse(match[1]!);
      }
      if (hasConfig &&
          !server.stdoutLines.any((line) => line.startsWith('CONFIG_OK '))) {
        throw StateError('CSV was not loaded before listener');
      }
    });
    if (hasMonitor) {
      await _check('monitor-authentication', () async {
        for (final route in ['/metrics', '/health', '/ready']) {
          for (final credential in [null, 'invalid']) {
            final (status, _) = await _wait(_request(port!, route, credential));
            if (status != 401)
              throw StateError('monitor authentication failed');
          }
        }
      });
      await _check('monitor-ready-metrics', () async {
        final deadline = DateTime.now().add(timeout);
        while (true) {
          final (status, _) = await _wait(_request(port!, '/ready', token));
          if (status == 200) break;
          if (status != 503) throw StateError('unexpected ready response');
          if (DateTime.now().isAfter(deadline))
            throw TimeoutException('sample not ready', timeout);
          await _wait(Future<void>.delayed(const Duration(milliseconds: 50)));
        }
        final (status, metrics) =
            await _wait(_request(port!, '/metrics', token));
        if (status != 200 ||
            !metrics.contains('zero_monitor_ready 1.0') ||
            !metrics.contains('zero_jvm_memory_used_bytes'))
          throw StateError('missing fresh JVM metrics');
        final (health, _) = await _wait(_request(port!, '/health', token));
        if (health != 200) throw StateError('health failed');
      });
    } else {
      checks['monitor-authentication'] = 'not-applicable';
      checks['monitor-ready-metrics'] = 'not-applicable';
    }
    await _check('natural-exit', () async {
      record['exitCode'] = await _wait(server.exitCode);
      if (record['exitCode'] != 0) throw StateError('nonzero natural exit');
    });
    if (hasMonitor) {
      await _check('port-reuse', () async {
        final socket = await ServerSocket.bind(
            InternetAddress.loopbackIPv4, port!,
            shared: false);
        await socket.close();
      });
      await _check('missing-credential',
          () => _refused('missing-credential', _arguments(), ''));
      await _check('occupied-port', () async {
        final occupied = await ServerSocket.bind(
            InternetAddress.loopbackIPv4, 0,
            shared: false);
        try {
          await _refused(
              'occupied-port', _arguments(port: occupied.port), token);
        } finally {
          await occupied.close();
        }
      });
    } else {
      checks['port-reuse'] = 'not-applicable';
      checks['missing-credential'] = 'not-applicable';
      checks['occupied-port'] = 'not-applicable';
    }
    if (hasConfig) {
      await _check('missing-csv', () async {
        final missing =
            await Directory(path.join(evidence.path, 'missing-config'))
                .create();
        await _refused('missing-csv', _arguments(config: missing.path), token);
      });
    } else {
      checks['missing-csv'] = 'not-applicable';
    }
  }

  Future<void> _refused(
      String name, List<String> arguments, String token) async {
    final (process, record) = await _start(name, arguments, token);
    record['exitCode'] = await _wait(process.exitCode);
    if (record['exitCode'] == 0 ||
        process.stdoutLines.any((line) =>
            line.startsWith('MONITOR_LISTEN ') ||
            line.startsWith('CONFIG_OK ')) ||
        !process.stderrLines.any((line) =>
            RegExp(r'(CONFIG_ERROR|CONFIG_MONITOR_ERROR|MONITOR_ERROR) ZERO-')
                .hasMatch(line))) {
      throw StateError(
          '$name did not fail before exposure with a fixed error code');
    }
  }

  Future<(int, String)> _request(int port, String route, String? token) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client
          .getUrl(Uri.http('127.0.0.1:$port', route))
          .timeout(timeout);
      if (token != null) request.headers.set('Authorization', 'Bearer $token');
      final response = await request.close().timeout(timeout);
      return (
        response.statusCode,
        await utf8.decoder.bind(response).join().timeout(timeout)
      );
    } finally {
      client.close(force: true);
    }
  }

  String _redact(String value) {
    for (final secret in _secrets) {
      value = value.replaceAll(secret, '[REDACTED]');
    }
    return value;
  }
}
