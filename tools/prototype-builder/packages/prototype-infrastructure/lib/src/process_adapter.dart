import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

enum ProcessOutputStream { stdout, stderr }

class ProcessOutputLine {
  final ProcessOutputStream stream;
  final String text;

  const ProcessOutputLine(this.stream, this.text);
}

class ProcessRunResult {
  final String executable;
  final List<String> arguments;
  final int exitCode;
  final bool timedOut;
  final String stdout;
  final String stderr;
  final Duration elapsed;

  const ProcessRunResult({
    required this.executable,
    required this.arguments,
    required this.exitCode,
    required this.timedOut,
    required this.stdout,
    required this.stderr,
    required this.elapsed,
  });

  bool get succeeded => !timedOut && exitCode == 0;
}

class ProcessExecutionException implements Exception {
  final String message;

  const ProcessExecutionException(this.message);

  @override
  String toString() => 'ProcessExecutionException: $message';
}

class ManagedProcess {
  final Process process;
  final String executable;
  final List<String> arguments;
  final List<String> _stdoutLines = [];
  final List<String> _stderrLines = [];
  int? _knownExitCode;
  final Duration _outputDrainTimeout;
  final int _maxCapturedOutputBytes;
  final _stdoutDone = Completer<void>();
  final _stderrDone = Completer<void>();
  int _capturedBytes = 0;
  Object? _captureFailure;
  StackTrace? _captureStack;
  bool _disposed = false;
  Future<void>? _cancellation;
  Future<void>? _disposal;
  Future<void>? _outputClose;
  late final Future<_CapturedExit> _completion;
  final StreamController<ProcessOutputLine> _output =
      StreamController<ProcessOutputLine>.broadcast();
  late final StreamSubscription<String> _stdoutSubscription;
  late final StreamSubscription<String> _stderrSubscription;

  ManagedProcess._(this.process, this.executable, this.arguments,
      this._outputDrainTimeout, this._maxCapturedOutputBytes) {
    _stdoutSubscription = _listen(
        process.stdout, ProcessOutputStream.stdout, _stdoutLines, _stdoutDone);
    _stderrSubscription = _listen(
        process.stderr, ProcessOutputStream.stderr, _stderrLines, _stderrDone);
    _completion = _observeExit();
  }

  StreamSubscription<String> _listen(Stream<List<int>> stream,
      ProcessOutputStream kind, List<String> lines, Completer<void> done) {
    return stream
        .map((bytes) {
          // Bound before UTF8 decoding/LineSplitter: a missing newline cannot grow
          // an unlimited intermediate string. Both streams share one capture budget.
          if (bytes.length > _maxCapturedOutputBytes - _capturedBytes) {
            throw const ProcessExecutionException('进程输出超过捕获字节预算。');
          }
          _capturedBytes += bytes.length;
          return bytes;
        })
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) {
          if (_disposed) return;
          lines.add(line);
          _output.add(ProcessOutputLine(kind, line));
        }, onError: (Object error, StackTrace stack) {
          _failCapture(error, stack);
          if (!done.isCompleted) done.complete();
        }, onDone: () {
          if (!done.isCompleted) done.complete();
        }, cancelOnError: true);
  }

  void _failCapture(Object error, StackTrace stack) {
    if (_captureFailure != null) return;
    _captureFailure = error;
    _captureStack = stack;
    if (!_output.isClosed) _output.addError(error, stack);
  }

  Future<_CapturedExit> _observeExit() async {
    var code = -1;
    try {
      code = await process.exitCode;
    } catch (error, stack) {
      _failCapture(error, stack);
    }
    _knownExitCode = code;
    try {
      await Future.wait([_stdoutDone.future, _stderrDone.future])
          .timeout(_outputDrainTimeout);
    } on TimeoutException catch (_, stack) {
      _failCapture(
          const ProcessExecutionException('进程已退出，但stdout/stderr未在预算内排空。'),
          stack);
      try {
        await _cancelOutput();
      } catch (error, stack) {
        _failCapture(error, stack);
      }
    }
    try {
      await _closeOutput();
    } catch (error, stack) {
      _failCapture(error, stack);
    }
    return _CapturedExit(code, _captureFailure, _captureStack);
  }

  List<String> get stdoutLines => List.unmodifiable(_stdoutLines);
  List<String> get stderrLines => List.unmodifiable(_stderrLines);

  /// Physical exit plus both output streams drained. An incomplete capture is
  /// an explicit failure, even when the operating system returned exit code 0.
  Future<int> get exitCode async {
    final result = await _completion;
    if (result.failure != null) {
      Error.throwWithStackTrace(
          result.failure!, result.stack ?? StackTrace.current);
    }
    return result.code;
  }

  Future<ProcessOutputLine> waitForOutput(
    bool Function(ProcessOutputLine line) matches, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final result = Completer<ProcessOutputLine>();
    void offer(ProcessOutputLine line) {
      if (result.isCompleted) return;
      try {
        if (matches(line)) result.complete(line);
      } catch (error, stack) {
        result.completeError(error, stack);
      }
    }

    final subscription =
        _output.stream.listen(offer, onError: (Object error, StackTrace stack) {
      if (!result.isCompleted) result.completeError(error, stack);
    });
    for (final line in [
      ..._stdoutLines.map(
        (line) => ProcessOutputLine(ProcessOutputStream.stdout, line),
      ),
      ..._stderrLines.map(
        (line) => ProcessOutputLine(ProcessOutputStream.stderr, line),
      ),
    ]) {
      offer(line);
      if (result.isCompleted) break;
    }
    if (!result.isCompleted && _captureFailure != null) {
      result.completeError(_captureFailure!, _captureStack);
    }
    final exitWatcher = exitCode.then<void>((code) {
      // The broadcast may still have a queued delivery. At completed exit all
      // decoded lines are authoritative, so check the tail before failing.
      for (final line in [
        ..._stdoutLines
            .map((v) => ProcessOutputLine(ProcessOutputStream.stdout, v)),
        ..._stderrLines
            .map((v) => ProcessOutputLine(ProcessOutputStream.stderr, v)),
      ]) {
        offer(line);
        if (result.isCompleted) return;
      }
      if (!result.isCompleted) {
        result.completeError(
          ProcessExecutionException(
            '进程在等待输出标记前退出：$executable，exitCode=$code',
          ),
        );
      }
    }, onError: (Object error, StackTrace stack) {
      if (!result.isCompleted) result.completeError(error, stack);
    });
    try {
      return await result.future.timeout(timeout);
    } finally {
      await subscription.cancel();
      unawaited(exitWatcher);
    }
  }

  Future<int> stop({
    Duration gracePeriod = const Duration(seconds: 5),
  }) async {
    if (_knownExitCode == null) {
      process.kill();
      try {
        await process.exitCode.timeout(gracePeriod);
      } on TimeoutException {
        if (!Platform.isWindows) {
          process.kill(ProcessSignal.sigkill);
          await process.exitCode.timeout(gracePeriod);
        } else {
          throw const ProcessExecutionException('进程停止未在预算内确认。');
        }
      }
    }
    return exitCode;
  }

  /// Cancels observation only; it does not kill the process. Disposing before
  /// output completes cannot subsequently be reported as a complete capture.
  Future<void> dispose() => _disposal ??= _dispose();

  Future<void> _dispose() async {
    _disposed = true;
    if (!_stdoutDone.isCompleted || !_stderrDone.isCompleted) {
      _failCapture(const ProcessExecutionException('输出捕获已取消，结果不完整。'),
          StackTrace.current);
    }
    try {
      await _cancelOutput();
    } finally {
      await _closeOutput();
    }
  }

  Future<void> _cancelOutput() => _cancellation ??= _cancelSubscriptions();

  Future<void> _cancelSubscriptions() async {
    try {
      await Future.wait([
        Future<void>.sync(_stdoutSubscription.cancel),
        Future<void>.sync(_stderrSubscription.cancel),
      ]).timeout(_outputDrainTimeout);
    } finally {
      if (!_stdoutDone.isCompleted) _stdoutDone.complete();
      if (!_stderrDone.isCompleted) _stderrDone.complete();
    }
  }

  Future<void> _closeOutput() =>
      _outputClose ??= _output.close().timeout(_outputDrainTimeout);
}

class _CapturedExit {
  final int code;
  final Object? failure;
  final StackTrace? stack;
  const _CapturedExit(this.code, this.failure, this.stack);
}

class IoProcessAdapter {
  final Duration outputDrainTimeout;
  final int maxCapturedOutputBytes;

  /// Capture budgets apply to each managed process, across both streams.
  const IoProcessAdapter({
    this.outputDrainTimeout = const Duration(seconds: 5),
    this.maxCapturedOutputBytes = 8 * 1024 * 1024,
  });

  Future<ManagedProcess> start(
    String executable,
    List<String> arguments, {
    required String workingDirectory,
    Map<String, String>? environment,
    bool includeParentEnvironment = true,
  }) async {
    if (outputDrainTimeout <= Duration.zero ||
        outputDrainTimeout > const Duration(seconds: 30) ||
        maxCapturedOutputBytes <= 0 ||
        maxCapturedOutputBytes > 64 * 1024 * 1024) {
      throw const ProcessExecutionException('无效的进程输出预算。');
    }
    final normalizedDirectory = path.normalize(path.absolute(workingDirectory));
    if (!await Directory(normalizedDirectory).exists()) {
      throw ProcessExecutionException(
        '进程工作目录不存在：$normalizedDirectory',
      );
    }
    final runInShell = Platform.isWindows &&
        RegExp(r'\.(cmd|bat)$', caseSensitive: false).hasMatch(executable);
    final process = await Process.start(
      executable,
      arguments,
      workingDirectory: normalizedDirectory,
      environment: environment,
      includeParentEnvironment: includeParentEnvironment,
      runInShell: runInShell,
    );
    return ManagedProcess._(process, executable, List.unmodifiable(arguments),
        outputDrainTimeout, maxCapturedOutputBytes);
  }

  Future<ProcessRunResult> run(
    String executable,
    List<String> arguments, {
    required String workingDirectory,
    Duration timeout = const Duration(minutes: 10),
    Map<String, String>? environment,
  }) async {
    final startedAt = DateTime.now();
    final managed = await start(
      executable,
      arguments,
      workingDirectory: workingDirectory,
      environment: environment,
    );
    var timedOut = false;
    var exitCode = -1;
    try {
      try {
        exitCode = await managed.exitCode.timeout(timeout);
      } on TimeoutException {
        timedOut = true;
        exitCode = await managed.stop();
      }
    } finally {
      try {
        if (managed._knownExitCode == null) await managed.stop();
      } finally {
        await managed.dispose();
      }
    }
    return ProcessRunResult(
      executable: executable,
      arguments: List.unmodifiable(arguments),
      exitCode: exitCode,
      timedOut: timedOut,
      stdout: managed.stdoutLines.join(Platform.lineTerminator),
      stderr: managed.stderrLines.join(Platform.lineTerminator),
      elapsed: DateTime.now().difference(startedAt),
    );
  }
}
