import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 两个本机运维组合的专项真实验收，复用 S1 场景和受管进程适配器。
/// 参数：工程目录、新证据目录、可选单阶段超时秒数（默认40）。
/// 先按生成 README 构建并复制 runtime 依赖；本工具不构建、不启停外部服务。
Future<void> main(List<String> args) async {
  if (args.length < 2 || args.length > 3) {
    stderr.writeln(
        'generated-directory new-evidence-directory [timeout-seconds]');
    exitCode = 2;
    return;
  }
  final seconds = args.length == 3 ? int.tryParse(args[2]) : 40;
  if (seconds == null || seconds < 1 || seconds > 300) {
    stderr.writeln('timeout-seconds must be 1..300');
    exitCode = 2;
    return;
  }
  final evidence = Directory(path.absolute(args[1]));
  if (await evidence.exists()) {
    stderr.writeln('证据目录已存在；请指定新目录。');
    exitCode = 2;
    return;
  }
  await evidence.create(recursive: true);
  final run = OperationsAcceptanceRunner(
      path.absolute(args[0]), evidence, Duration(seconds: seconds));
  final interrupts = ProcessSignal.sigint.watch().listen((_) {
    unawaited(run.cancel());
  });
  try {
    exitCode = await run.execute();
  } finally {
    await interrupts.cancel();
  }
}

/// 凭据只注入子进程环境/HTTP头，日志落盘前脱敏，失败也保存报告。
/// 仅供此工具及其边界验证使用，不从基础设施包公共入口导出。
class OperationsAcceptanceRunner {
  final String root;
  final Directory evidence;
  final Duration timeout;
  final IoProcessAdapter processes = const IoProcessAdapter();
  final List<Map<String, Object?>> commands = [];
  final Map<String, String> checks = {
    for (final name in [
      'ownership',
      'build-preconditions',
      'listeners',
      'monitor-authentication',
      'gm-authentication',
      'config-query',
      'natural-exit',
      'ports-released',
      'missing-credential',
      'no-credential-logging'
    ])
      name: 'not-executed'
  };
  final Map<String, Object?> source = {};
  final List<String> secrets = [];
  final List<(ManagedProcess, Map<String, Object?>)> running = [];
  String? profile;
  String? error;
  bool timedOut = false;
  bool _cancelled = false;

  OperationsAcceptanceRunner(this.root, this.evidence, this.timeout);

  /// Ctrl+C停止本次Java PID；execute负责统一日志、dispose和失败报告。
  Future<void> cancel() async {
    _cancelled = true;
    for (final (process, record) in List.of(running)) {
      record['cancelRequested'] = true;
      try {
        record['exitCode'] ??= await process.stop();
      } on Object catch (failure) {
        error = 'cancel cleanup: ${_redact(failure.toString())}';
      }
    }
  }

  Future<int> execute() async {
    var passed = false;
    try {
      await _preflight();
      if (_cancelled) throw StateError('acceptance cancelled');
      await _exercise();
      passed = !_cancelled;
    } on TimeoutException catch (failure) {
      timedOut = true;
      error = _redact(failure.toString());
    } on Object catch (failure) {
      error = _redact(failure.toString());
    } finally {
      checks.updateAll((_, status) =>
          status == 'running' ? (_cancelled ? 'cancelled' : 'failed') : status);
      // 只停止本工具启动的直接 Java PID；不调用 taskkill 或扫描系统进程。
      for (final (process, record) in running) {
        try {
          record['exitCode'] ??= await process.stop();
          await _log(process, record);
        } on Object catch (failure) {
          passed = false;
          error = 'cleanup: ${_redact(failure.toString())}';
        } finally {
          await process.dispose();
        }
      }
      await File(path.join(evidence.path, 'report.json'))
          .writeAsString(const JsonEncoder.withIndent('  ').convert({
        'schema': 'zero.prototype.operations-acceptance',
        'schemaVersion': '1.0.0',
        'profile': profile,
        'workingDirectory': root,
        'recordedAtUtc': DateTime.now().toUtc().toIso8601String(),
        'status': _cancelled ? 'cancelled' : (passed ? 'passed' : 'failed'),
        'timedOut': timedOut,
        'error': error,
        'source': source,
        'preconditions': {
          'build': 'not-executed; use generated README quality command',
          'dependencies': 'target/dependency runtime JARs from prior build',
          'credentials': 'three fresh random tokens in child environment only',
          'configuration':
              'generated schema and config/ CSV for config variant',
          'network': 'real loopback HTTP; no external services',
          'mavenMode': 'not-executed',
          'mavenCache': 'not-assessed'
        },
        'checks': checks,
        'commands': commands,
        'limits': [
          'no config publication test',
          'no production load or HA',
          'external hard termination cannot guarantee report or child cleanup'
        ]
      }));
    }
    stdout.writeln(
        '${passed ? 'OPERATIONS_ACCEPTANCE_PASSED' : 'OPERATIONS_ACCEPTANCE_FAILED'} ${evidence.path}');
    return _cancelled ? 130 : (passed ? 0 : 1);
  }

  Future<void> _preflight() async {
    checks['ownership'] = 'running';
    final state = OwnershipManifest.fromJson(jsonDecode(
        await File(path.join(root, '.prototype-builder', 'ownership.json'))
            .readAsString()) as Map<String, dynamic>);
    profile = state.profileId;
    if (profile != localOperationsProfileId &&
        profile != configOperationsProfileId) {
      throw StateError('only ops.local-v1 / ops.config-local-v1 are accepted');
    }
    for (final entry in state.files) {
      final bytes = await File(path.join(root, entry.path)).readAsBytes();
      if (sha256.convert(bytes).toString() != entry.sha256) {
        throw StateError('managed file changed: ${entry.path}');
      }
    }
    checks['ownership'] = 'passed';
    checks['build-preconditions'] = 'running';
    for (final name in ['blueprint.json', 'reports/repository-source.json']) {
      source[name] = sha256
          .convert(await File(path.join(root, name)).readAsBytes())
          .toString();
    }
    final manifest = jsonDecode(
        await File(path.join(root, 'reports/repository-source.json'))
            .readAsString()) as Map;
    source['snapshotSha256'] = manifest['snapshotSha256'];
    source['version'] = manifest['version'];
    if (!await Directory(path.join(root, 'target', 'classes')).exists() ||
        !await Directory(path.join(root, 'target', 'dependency')).exists()) {
      throw StateError('build first using the generated README command');
    }
    checks['build-preconditions'] = 'passed';
  }

  Future<void> _exercise() async {
    final random = Random.secure();
    String token() => base64Url
        .encode(List.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
    final env = {
      for (final key in [
        'ZERO_GM_OPERATOR_TOKEN',
        'ZERO_GM_REVIEWER_TOKEN',
        'ZERO_MONITOR_BEARER_TOKEN'
      ])
        key: token()
    };
    secrets.addAll(env.values);
    final config = profile == configOperationsProfileId;
    final main =
        'group.zn.zero.prototype.ops.${config ? 'ConfigOperationsMain' : 'LocalOperationsMain'}';
    final arguments = [
      '-cp',
      'target/classes${Platform.isWindows ? ';' : ':'}target/dependency/*',
      main,
      if (config) 'config',
      '12'
    ];
    checks['listeners'] = 'running';
    final (server, record) = await _start('server', arguments, env);
    final line = await server.waitForOutput(
        (line) => line.text.startsWith('OPS_LISTEN '),
        timeout: timeout);
    final match = RegExp(r'gm=127\.0\.0\.1:(\d+) monitor=127\.0\.0\.1:(\d+)')
        .firstMatch(line.text);
    if (match == null) throw StateError('invalid listen marker');
    final gm = int.parse(match[1]!);
    final monitor = int.parse(match[2]!);
    checks['listeners'] = 'passed';
    final monitorToken = env['ZERO_MONITOR_BEARER_TOKEN']!;
    checks['monitor-authentication'] = 'running';
    for (final route in ['/health', '/ready', '/metrics']) {
      await _expectHttp(monitor, route, null, 401);
      await _expectHttp(monitor, route, 'invalid', 401);
      // ready 可在监听后、第一份样本前短暂返回503。
      final deadline = DateTime.now().add(timeout);
      while (true) {
        final (code, body) = await _request(monitor, route, monitorToken);
        if (code == 200) {
          if (route == '/metrics' && !body.contains('# TYPE'))
            throw StateError('missing metrics');
          break;
        }
        if (route == '/ready' &&
            code == 503 &&
            DateTime.now().isAfter(deadline)) {
          throw TimeoutException('monitor readiness timed out', timeout);
        }
        if (route != '/ready' || code != 503)
          throw StateError('monitor HTTP check failed');
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    checks['monitor-authentication'] = 'passed';
    checks['gm-authentication'] = 'running';
    await _expectHttp(gm, '/gm/maintenance', null, 401);
    await _expectHttp(
        gm, '/gm/maintenance', env['ZERO_GM_OPERATOR_TOKEN'], 200);
    checks['gm-authentication'] = 'passed';
    if (config) {
      checks['config-query'] = 'running';
      final (code, body) =
          await _request(gm, '/gm/config', env['ZERO_GM_OPERATOR_TOKEN']);
      if (code != 200 || !body.contains('revision'))
        throw StateError('config query failed');
      checks['config-query'] = 'passed';
    } else {
      checks['config-query'] = 'not-applicable';
    }
    checks['natural-exit'] = 'running';
    record['exitCode'] = await server.exitCode.timeout(timeout);
    if (record['exitCode'] != 0) throw StateError('nonzero natural exit');
    checks['natural-exit'] = 'passed';
    checks['ports-released'] = 'running';
    for (final port in [gm, monitor]) {
      Socket? socket;
      try {
        socket = await Socket.connect('127.0.0.1', port, timeout: timeout);
      } on SocketException {
        continue;
      } finally {
        socket?.destroy();
      }
      throw StateError('listener leaked');
    }
    checks['ports-released'] = 'passed';
    checks['missing-credential'] = 'running';
    final (refused, refusedRecord) = await _start('missing-credential',
        arguments, {...env, 'ZERO_GM_OPERATOR_TOKEN': ''});
    refusedRecord['exitCode'] = await refused.exitCode.timeout(timeout);
    if (refusedRecord['exitCode'] == 0 ||
        refused.stdoutLines.any((line) => line.contains('OPS_LISTEN')) ||
        !refused.stderrLines
            .any((line) => line.contains('ZERO-OPS-START-OR-RUN-FAILED'))) {
      throw StateError('missing credentials must fail with fixed error code');
    }
    checks['missing-credential'] = 'passed';
    checks['no-credential-logging'] = 'running';
    for (final (process, record) in running) {
      await _log(process, record);
      final text = [...process.stdoutLines, ...process.stderrLines].join('\n');
      if (secrets.any(text.contains))
        throw StateError('credential appeared in child output (redacted logs)');
    }
    checks['no-credential-logging'] = 'passed';
  }

  Future<(ManagedProcess, Map<String, Object?>)> _start(
      String name, List<String> args, Map<String, String> env) async {
    if (_cancelled) throw StateError('acceptance cancelled');
    final record = <String, Object?>{
      'command': ['java', ...args],
      'workingDirectory': root,
      'log': '$name.log',
      'exitCode': null
    };
    commands.add(record);
    final process = await processes.start('java', args,
        workingDirectory: root, environment: env);
    record['pid'] = process.process.pid;
    running.add((process, record));
    if (_cancelled) {
      await cancel();
      throw StateError('acceptance cancelled');
    }
    return (process, record);
  }

  Future<
      void> _log(ManagedProcess process, Map<String, Object?> record) => File(
          path.join(evidence.path, record['log']! as String))
      .writeAsString(_redact(
          'STDOUT\n${process.stdoutLines.join('\n')}\nSTDERR\n${process.stderrLines.join('\n')}\n'));

  String _redact(String text) {
    for (final secret in secrets) {
      text = text.replaceAll(secret, '[REDACTED]');
    }
    return text;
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

  Future<void> _expectHttp(
      int port, String route, String? token, int expected) async {
    final (code, _) = await _request(port, route, token);
    if (code != expected)
      throw StateError('HTTP $route expected=$expected actual=$code');
  }
}
