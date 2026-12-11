import 'dart:async';
import 'dart:io';

import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

void main() {
  late Directory fixtures;
  late File script;
  const adapter = IoProcessAdapter();

  setUpAll(() async {
    fixtures = await Directory.systemTemp.createTemp('zero-process-output-');
    script = File('${fixtures.path}/child.dart');
    await script.writeAsString(_child);
  });
  tearDownAll(() async {
    await fixtures.delete(recursive: true);
  });

  Future<ManagedProcess> start(String mode,
          {IoProcessAdapter backend = const IoProcessAdapter()}) =>
      backend.start(Platform.resolvedExecutable, [script.path, mode],
          workingDirectory: fixtures.path);

  test('physical exit waits for both inherited output streams to finish',
      () async {
    final child = await start('inherited');
    try {
      expect(await child.exitCode, 0);
      expect(child.stdoutLines, contains('OUT_TAILCHILD_OUT_END'));
      expect(child.stderrLines, contains('ERR_TAILCHILD_ERR_END'));
    } finally {
      await child.stop();
      await child.dispose();
      // The explicit fixture descendant exits independently even on the old
      // adapter, whose premature cancellation closes its inherited pipes.
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  });

  test('waitForOutput resolves final unterminated tails before exit failure',
      () async {
    final child = await start('inherited');
    try {
      final tails = Future.wait([
        child.waitForOutput((v) => v.text == 'OUT_TAILCHILD_OUT_END'),
        child.waitForOutput((v) => v.text == 'ERR_TAILCHILD_ERR_END'),
      ]);
      expect((await tails).length, 2);
      expect(await child.exitCode, 0);
    } finally {
      await child.stop();
      await child.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  });

  test('run preserves complete quick stdout and stderr with nonzero exit',
      () async {
    for (var i = 0; i < 8; i++) {
      final result = await adapter.run(
          Platform.resolvedExecutable, [script.path, 'quick'],
          workingDirectory: fixtures.path, timeout: const Duration(seconds: 5));
      expect(result.exitCode, 7);
      expect(result.timedOut, isFalse);
      expect(result.stdout.split(Platform.lineTerminator), hasLength(129));
      expect(result.stderr.split(Platform.lineTerminator), hasLength(129));
      expect(result.stdout, endsWith('OUT_TAIL'));
      expect(result.stderr, endsWith('ERR_TAIL'));
    }
  });

  test('completed output remains available to late marker waiters', () async {
    final child = await start('quick');
    try {
      expect(await child.exitCode, 7);
      final tail = await child.waitForOutput((v) => v.text == 'ERR_TAIL');
      expect(tail.stream, ProcessOutputStream.stderr);
      await expectLater(child.waitForOutput((v) => v.text == 'ABSENT'),
          throwsA(isA<ProcessExecutionException>()));
    } finally {
      await child.dispose();
    }
  });

  test('an inherited pipe that exceeds drain budget fails despite exit zero',
      () async {
    const short =
        IoProcessAdapter(outputDrainTimeout: Duration(milliseconds: 40));
    final child = await start('inherited', backend: short);
    try {
      await expectLater(
          child.exitCode,
          throwsA(isA<ProcessExecutionException>()
              .having((v) => v.message, 'message', contains('未在预算内排空'))));
      expect(await child.process.exitCode, 0);
    } finally {
      await child.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  });

  test('a long unterminated line is bounded before decoding', () async {
    const bounded = IoProcessAdapter(maxCapturedOutputBytes: 4096);
    await expectLater(
        bounded.run(Platform.resolvedExecutable, [script.path, 'overflow'],
            workingDirectory: fixtures.path,
            timeout: const Duration(seconds: 5)),
        throwsA(isA<ProcessExecutionException>()
            .having((v) => v.message, 'message', contains('字节预算'))));
  });

  test('invalid capture budgets are rejected before attempting a process',
      () async {
    for (final backend in const [
      IoProcessAdapter(outputDrainTimeout: Duration.zero),
      IoProcessAdapter(outputDrainTimeout: Duration(seconds: 31)),
      IoProcessAdapter(maxCapturedOutputBytes: 0),
      IoProcessAdapter(maxCapturedOutputBytes: 64 * 1024 * 1024 + 1),
    ]) {
      await expectLater(
          backend.start('nonexistent-process-must-not-start', const [],
              workingDirectory: fixtures.path),
          throwsA(isA<ProcessExecutionException>()
              .having((v) => v.message, 'message', contains('无效的进程输出预算'))));
    }
  });

  test('stop retains ready output and repeated dispose is idempotent',
      () async {
    final child = await start('hang');
    try {
      await child.waitForOutput((v) => v.text == 'CHILD_READY');
      final code = await child.stop();
      expect(code, isNot(0));
      expect(child.stdoutLines, contains('CHILD_READY'));
      await Future.wait([child.dispose(), child.dispose()]);
      expect(await child.exitCode, code);
    } finally {
      child.process.kill();
      await child.process.exitCode;
      await child.dispose();
    }
  });

  test('run timeout returns timedOut after its own process is stopped',
      () async {
    final result = await adapter.run(
        Platform.resolvedExecutable, [script.path, 'hang'],
        workingDirectory: fixtures.path, timeout: const Duration(seconds: 1));
    expect(result.timedOut, isTrue);
    expect(result.exitCode, isNot(0));
  });

  test(
      'early dispose cancels observation without killing or claiming full output',
      () async {
    final child = await start('hang');
    try {
      await child.waitForOutput((v) => v.text == 'CHILD_READY');
      final incomplete = expectLater(
          child.exitCode,
          throwsA(isA<ProcessExecutionException>()
              .having((v) => v.message, 'message', contains('已取消'))));
      await Future.wait([child.dispose(), child.dispose()]);
      await child.process.stdin.close();
      expect(await child.process.exitCode, 0);
      await incomplete;
    } finally {
      child.process.kill();
      await child.process.exitCode;
      await child.dispose();
    }
  });

  test('marker predicate errors propagate without an unhandled output event',
      () async {
    final child = await start('quick');
    try {
      await expectLater(
          child.waitForOutput((v) => throw StateError('predicate')),
          throwsStateError);
      expect(await child.exitCode, 7);
    } finally {
      await child.dispose();
    }
  });
}

const _child = r'''
import 'dart:async';
import 'dart:io';
Future<void> main(List<String> args) async {
  if (args.single == 'hang') {
    stdout.writeln('CHILD_READY'); await stdout.flush();
    await stdin.drain<void>(); exit(0);
  }
  if (args.single == 'overflow') {
    try { stdout.write('X' * 65536); await stdout.flush(); }
    catch (_) { /* The bounded adapter may close this exact pipe early. */ }
    exit(0);
  }
  if (args.single == 'keep-open') {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    try {
      stdout.write('CHILD_OUT_END'); stderr.write('CHILD_ERR_END');
      await Future.wait([stdout.flush(), stderr.flush()]);
    } catch (_) { /* Old adapter closes these exact fixture pipes early. */ }
    exit(0);
  }
  for (var i = 0; i < 128; i++) {
    stdout.writeln('out-$i'); stderr.writeln('err-$i');
  }
  stdout.write('OUT_TAIL'); stderr.write('ERR_TAIL');
  await Future.wait([stdout.flush(), stderr.flush()]);
  if (args.single == 'inherited') {
    await Process.start(Platform.resolvedExecutable,
        [Platform.script.toFilePath(), 'keep-open'],
        mode: ProcessStartMode.inheritStdio);
    exit(0);
  }
  exit(7);
}
''';
