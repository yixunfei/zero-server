import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'service_online_acceptance_project.dart';
import 'service_online_acceptance_windows.dart';

/// 命令仅含路径/公开参数；原始输出只在有界内存，写证据前扫描秘密。
class ServiceOnlineCommands {
  final String evidence;
  final List<String> secrets = [];
  final List<Map<String, Object?>> records = [];
  final Future<Process> Function(String, List<String>,
      {String? workingDirectory}) _startProcess;

  /// 注入只用于验证启动失败；默认使用原始 Process.start，不增加重试或替代 host。
  ServiceOnlineCommands(this.evidence,
      {Future<Process> Function(String, List<String>,
              {String? workingDirectory})
          startProcess = Process.start})
      : _startProcess = startProcess;

  Future<Process> _startAttempt(
      String label,
      String requestedLabel,
      String stage,
      String executable,
      List<String> arguments,
      String cwd) async {
    final started = DateTime.now().toUtc();
    final elapsed = Stopwatch()..start();
    try {
      // 不套 Future.timeout：它不能取消底层创建，会丢失迟到 Process 的所有权。
      return await _startProcess(executable, arguments, workingDirectory: cwd);
    } on ProcessException catch (failure) {
      final record = <String, Object?>{
        'label': label,
        'requestedCommandLabel': requestedLabel,
        'stage': stage,
        'status': 'start-failed',
        'started': started.toIso8601String(),
        'ended': DateTime.now().toUtc().toIso8601String(),
        'startElapsedMillis': elapsed.elapsedMilliseconds,
        'osErrorCode': failure.errorCode,
        'pidAcquired': false,
        'launcherPid': null,
        'childPids': <int>[],
        'exitCode': null,
      };
      // message/toString/异常自带参数可能含秘密，只保留数值错误码和固定阶段。
      records.add(record);
      await File(path.join(evidence, '$label.json')).writeAsString(
          const JsonEncoder.withIndent('  ').convert(record),
          flush: true);
      rethrow;
    }
  }

  Future<ServiceOnlineProcess> start(String label, String executable,
      List<String> arguments, String cwd) async {
    for (final secret in secrets) {
      onlineRequire(
          !arguments.any((a) => a.contains(secret)), 'secret-in-command');
    }
    onlineRequire(Platform.isWindows, 'this-driver-requires-windows-owned-job');
    final launch = await serviceOnlineWindowsLaunch(
        evidence, label, executable, arguments, cwd,
        (builder, buildArgs, directory) async {
      final raw = await _startAttempt('launcher-build', label,
          'launcher-build-start', builder, buildArgs, directory);
      final build = ServiceOnlineProcess(this, 'launcher-build', builder,
          buildArgs, directory, raw, builder, buildArgs);
      final code = await build.finish(const Duration(seconds: 15));
      onlineRequire(code == 0, 'launcher-build-failed');
    });
    late Process process;
    try {
      process = await _startAttempt(
          label, label, 'owned-launcher-start', launch.$1, launch.$2, cwd);
    } on ProcessException {
      throw StateError('command-start-failed-$label');
    }
    return ServiceOnlineProcess(
        this, label, executable, arguments, cwd, process, launch.$1, launch.$2);
  }

  Future<int> run(
      String label, String executable, List<String> arguments, String cwd,
      {Duration timeout = const Duration(minutes: 5),
      bool success = true}) async {
    final child = await start(label, executable, arguments, cwd);
    final code = await child.finish(timeout);
    if (success) onlineRequire(code == 0, 'command-failed-$label');
    return code;
  }
}

/// 单命令的观察和清理；结束期限包括退出、输出排空和故障清理预留，不反复重置期限。
class ServiceOnlineProcess {
  final ServiceOnlineCommands owner;
  final String label, executable, cwd, launcher;
  final List<String> arguments, launcherArguments;
  final Process process;
  final DateTime started = DateTime.now().toUtc();
  final StringBuffer _output = StringBuffer();
  final List<String> lines = [];
  final List<Map<String, Object?>> failures = [];
  final List<int> childPids = [];
  String _stdoutPending = '', _stderrPending = '';
  final Completer<({String service, int tcp, int websocket})> _ready =
      Completer();
  final Completer<void> _fault = Completer<void>();
  final Completer<void> _stdoutDone = Completer<void>(),
      _stderrDone = Completer<void>();
  late final StreamSubscription<String> _stdout, _stderr;
  late final Future<int> exited;
  Future<int>? _finishing;
  bool forced = false, overBudget = false;
  int? exitCode;
  bool? terminationAccepted;

  ServiceOnlineProcess(this.owner, this.label, this.executable, this.arguments,
      this.cwd, this.process, this.launcher, this.launcherArguments) {
    exited = process.exitCode.then((code) {
      exitCode = code;
      return code;
    });
    _stdout = _observe(process.stdout, true, _stdoutDone);
    _stderr = _observe(process.stderr, false, _stderrDone);
    // 提前观察stdin失败，避免flush之前的异步broken-pipe变成未处理错误。
    unawaited(process.stdin.done.then((_) {},
        onError: (Object error, StackTrace stack) {
      _failure('stdin-stream', error);
    }));
  }

  StreamSubscription<String> _observe(
          Stream<List<int>> stream, bool stdout, Completer<void> done) =>
      stream
          .transform(const Utf8Decoder(allowMalformed: true))
          .listen((chunk) => _collectChunk(chunk, stdout),
              onError: (Object error, StackTrace stack) {
        _failure(stdout ? 'stdout' : 'stderr', error);
        if (!done.isCompleted) done.complete();
      }, onDone: () {
        if (!done.isCompleted) done.complete();
      });

  void _failure(String stage, Object failure) {
    failures.add({
      'stage': stage,
      'type': failure.runtimeType.toString(),
      if (failure is StateError) 'reason': failure.message,
      'at': DateTime.now().toUtc().toIso8601String()
    });
    if (!_fault.isCompleted) _fault.complete();
  }

  void _collectChunk(String chunk, bool standardOutput) {
    if (overBudget) return;
    if (_output.length + chunk.length > 8 * 1024 * 1024) {
      overBudget = true;
      _failure('output-budget', StateError('output-over-8MiB'));
      // 杀的是精确launcher；其job最后handle关闭会结束全部且仅本任务后代。
      _terminateOwnedJob();
      return;
    }
    _output.write(chunk);
    var pending = (standardOutput ? _stdoutPending : _stderrPending) + chunk;
    while (pending.contains('\n')) {
      final end = pending.indexOf('\n');
      _collectLine(pending.substring(0, end).replaceFirst(RegExp(r'\r$'), ''));
      pending = pending.substring(end + 1);
    }
    if (standardOutput) {
      _stdoutPending = pending;
    } else {
      _stderrPending = pending;
    }
  }

  void _collectLine(String line) {
    if (lines.length < 10000) lines.add(line);
    final child = RegExp(r'^OWNED_CHILD_PID ([0-9]+)$').firstMatch(line);
    if (child != null) childPids.add(int.parse(child.group(1)!));
    if (line == 'OWNED_DESCENDANTS_STILL_RUNNING' ||
        line == 'OWNED_OUTPUT_DRAIN_FAILED' ||
        line == 'OWNED_STDIN_FORWARD_FAILED' ||
        line == 'OWNED_LAUNCHER_FAILED') {
      _failure('launcher', StateError(line));
    }
    final ready = RegExp(
            r'^SERVICE_READY ([A-Za-z0-9_.-]+) tcp=(-1|[0-9]+) websocket=(-1|[0-9]+)$')
        .firstMatch(line);
    if (ready != null && !_ready.isCompleted)
      _ready.complete((
        service: ready.group(1)!,
        tcp: int.parse(ready.group(2)!),
        websocket: int.parse(ready.group(3)!)
      ));
  }

  Future<int> ready(String service) async {
    final ports = await readyEndpoints(service);
    onlineRequire(
        ports.tcp > 0 && ports.websocket == -1, 'tcp-only-ready-required');
    return ports.tcp;
  }

  /// One actual readiness line; callers must check exactly their selected transports.
  Future<({int tcp, int websocket})> readyEndpoints(String service) async {
    final ports = await Future.any<({String service, int tcp, int websocket})>([
      _ready.future,
      exited.then<({String service, int tcp, int websocket})>(
          (_) => throw StateError('server-exited-before-ready-$label')),
      _fault.future.then<({String service, int tcp, int websocket})>(
          (_) => throw StateError('server-stream-failed-$label')),
    ]).timeout(const Duration(seconds: 15));
    onlineRequire(
        ports.service == service && (ports.tcp > 0 || ports.websocket > 0),
        'unexpected-ready-service-or-port');
    return (tcp: ports.tcp, websocket: ports.websocket);
  }

  Future<int> finish(Duration timeout) => _finishing ??= _finish(timeout);

  Future<int> _finish(Duration timeout) async {
    final watch = Stopwatch()..start();
    Duration remaining() {
      final left = timeout - watch.elapsed;
      return left > Duration.zero ? left : const Duration(microseconds: 1);
    }

    final reserve =
        Duration(milliseconds: (timeout.inMilliseconds ~/ 4).clamp(1, 5000));
    final normal = timeout - reserve;
    try {
      await Future.any<void>([
        Future.wait<Object?>([exited, _stdoutDone.future, _stderrDone.future])
            .then((_) {}),
        _fault.future
            .then<void>((_) => throw StateError('process-observation-failed')),
      ]).timeout(normal);
    } catch (failure) {
      _failure('process-and-output-wait', failure);
      _terminateOwnedJob();
      try {
        await Future.wait<Object?>(
                [exited, _stdoutDone.future, _stderrDone.future])
            .timeout(remaining());
      } catch (cleanup) {
        _failure('bounded-cleanup-wait', cleanup);
      }
    } finally {
      // 即使退出/输出失败，也有界取消观察；取消本身绝不算进程清理成功。
      try {
        await Future.wait([_stdout.cancel(), _stderr.cancel()])
            .timeout(remaining());
      } catch (cleanup) {
        _failure('bounded-output-cancel', cleanup);
      }
      if (_stdoutPending.isNotEmpty) _collectLine(_stdoutPending);
      if (_stderrPending.isNotEmpty) _collectLine(_stderrPending);
      await _save(watch.elapsed, timeout);
    }
    onlineRequire(
        exitCode != null, 'owned-process-not-confirmed-exited-$label');
    onlineRequire(failures.isEmpty && !forced && !overBudget,
        'process-lifecycle-failed-$label');
    return exitCode!;
  }

  void _terminateOwnedJob() {
    forced = true;
    if (exitCode == null && terminationAccepted == null)
      terminationAccepted = process.kill();
  }

  Future<void> terminate() async {
    _terminateOwnedJob();
  }

  Future<void> _save(Duration elapsed, Duration budget) async {
    var output = _output.toString();
    final leaked = owner.secrets.any((secret) => output.contains(secret));
    for (final secret in owner.secrets) {
      output = output.replaceAll(secret, '[REDACTED]');
    }
    if (leaked)
      _failure('secret-scan', StateError('secret-leak-output-redacted'));
    await File(path.join(owner.evidence, '$label.log'))
        .writeAsString(output, flush: true);
    final record = <String, Object?>{
      'label': label,
      'executable': executable,
      'arguments': arguments,
      'cwd': cwd,
      'launcher': launcher,
      'launcherArguments': launcherArguments,
      'launcherPid': process.pid,
      'childPids': childPids,
      'ownership':
          'Windows kill-on-job-close; launcher assigned before command creation',
      'started': started.toIso8601String(),
      'ended': DateTime.now().toUtc().toIso8601String(),
      'exitCode': exitCode,
      'forcedTermination': forced,
      'terminationAccepted': terminationAccepted,
      'finishBudgetMillis': budget.inMilliseconds,
      'finishElapsedMillis': elapsed.inMilliseconds,
      'outputBudgetExceeded': overBudget,
      'secretLeakDetected': leaked,
      'failures': failures,
      'log': '$label.log',
    };
    owner.records.add(record);
    await File(path.join(owner.evidence, '$label.json')).writeAsString(
        const JsonEncoder.withIndent('  ').convert(record),
        flush: true);
  }

  Future<void> stopNormally() async {
    final watch = Stopwatch()..start();
    if (exitCode == null) {
      try {
        process.stdin.writeln();
        await process.stdin.flush().timeout(const Duration(seconds: 2));
        await process.stdin.close().timeout(const Duration(seconds: 2));
      } catch (failure) {
        _failure('stdin-close-request', failure);
      }
    }
    // stdin失败仍必须结束、排空、保存；写入阶段也包含在30秒总结束预算内。
    final code = await finish(const Duration(seconds: 30) - watch.elapsed);
    onlineRequire(code == 0, 'server-close-failed-$label');
  }
}
