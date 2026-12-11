import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'network_acceptance_config.dart';
import 'network_rpc_acceptance_session.dart' show networkRpcChildEnvironment;
import 'owner_acceptance_config.dart';
import 'owner_acceptance_project.dart';

/// 只拥有本次直接启动的PID，退出包括双输出流排空。
class OwnerAcceptanceChild {
  final ManagedProcess process;
  final Map<String, Object?> record;
  bool exited = false;
  int outputSequence = 0;
  OwnerAcceptanceChild(this.process, this.record);
  String get output =>
      [...process.stdoutLines, ...process.stderrLines].join('\n');
}

/// 不构建/改配置；收敛受管子进程、取消、输出安全与自然EOF语义。
class OwnerAcceptanceSession {
  final Directory evidence;
  final Duration timeout;
  final IoProcessAdapter adapter;
  final List<String> secrets;
  final List<OwnerAcceptanceChild> children = [];
  final List<Map<String, Object?>> commands = [];
  final List<String> cleanupFailures = [];
  final _starts = <Future<OwnerAcceptanceChild>>{};
  final _cancel = Completer<void>();
  bool closing = false;
  bool secretOutput = false;
  bool unsafeDiagnostics = false;
  bool get cancelled => _cancel.isCompleted;

  OwnerAcceptanceSession(this.evidence, this.timeout, this.secrets,
      {this.adapter = const IoProcessAdapter()});

  void cancel() {
    if (!cancelled) _cancel.complete();
  }

  Future<T> wait<T>(Future<T> operation) => Future.any([
        operation.timeout(timeout),
        _cancel.future
            .then<T>((_) => throw const NetworkAcceptanceFailure('cancelled'))
      ]);

  Future<OwnerAcceptanceChild> start(OwnerAcceptanceProject project,
      String? configuration, List<String> arguments,
      {String? mainClass}) async {
    requireOwner(!closing && !cancelled, 'cancelled');
    final javaArgs = [
      '-cp',
      'target/classes${Platform.isWindows ? ';' : ':'}target/dependency/*',
      mainClass ?? project.profile.mainClass,
      ...arguments
    ];
    final record = <String, Object?>{
      'command': ['java', ...javaArgs],
      'workingDirectory': project.root,
      'configurationReference': configuration,
      'log': 'java-${commands.length + 1}.log',
      'startedAt': DateTime.now().toUtc().toIso8601String(),
      'exitCode': null
    };
    commands.add(record);
    final environment = networkRpcChildEnvironment(Platform.environment);
    if (configuration != null)
      environment['ZERO_OWNER_CONFIG_FILE'] = configuration;
    final future = adapter
        .start('java', javaArgs,
            workingDirectory: project.root,
            environment: environment,
            includeParentEnvironment: false)
        .then((process) async {
      record['pid'] = process.process.pid;
      final child = OwnerAcceptanceChild(process, record);
      children.add(child);
      if (closing || cancelled) await stop(child);
      return child;
    });
    _starts.add(future);
    try {
      return await future;
    } finally {
      _starts.remove(future);
    }
  }

  Future<String> line(OwnerAcceptanceChild child, String marker) async {
    final previous = child.outputSequence;
    final observed = await wait(child.process.waitForOutput((line) {
      if (!line.text.startsWith(marker)) return false;
      final all = child.process.stdoutLines
          .where((item) => item.startsWith(marker))
          .length;
      return all > previous;
    }, timeout: timeout));
    child.outputSequence = child.process.stdoutLines
        .where((item) => item.startsWith(marker))
        .length;
    return observed.text;
  }

  Future<int> finish(OwnerAcceptanceChild child, {bool eof = false}) async {
    if (eof) await child.process.process.stdin.close();
    final code = await wait(child.process.exitCode);
    child.exited = true;
    child.record.addAll({
      'exitCode': code,
      'finishedAt': DateTime.now().toUtc().toIso8601String(),
      'termination':
          eof ? 'stdin-eof' : child.record['termination'] ?? 'natural'
    });
    return code;
  }

  Future<void> stop(OwnerAcceptanceChild child) async {
    if (child.exited) return;
    child.record['termination'] = 'task-owned-cleanup-stop';
    child.record['exitCode'] = await child.process.stop();
    child.exited = true;
  }

  Future<String> run(
      OwnerAcceptanceProject project, String? configuration, List<String> args,
      {String? mainClass, bool success = true}) async {
    final child =
        await start(project, configuration, args, mainClass: mainClass);
    final code = await finish(child);
    requireOwner(success ? code == 0 : code != 0, 'unexpected Java exit code');
    if (!success)
      requireOwner(child.output.contains('OWNER_FAILED '),
          'stable failure marker required');
    return child.output;
  }

  Future<void> close() async {
    closing = true;
    for (final start in _starts.toList()) {
      try {
        await start.timeout(const Duration(seconds: 10));
      } on Object {
        cleanupFailures.add('pending child start cleanup unconfirmed');
      }
    }
    for (final child in children) {
      try {
        if (!child.exited) {
          try {
            await child.process.process.stdin.close();
            child.record['exitCode'] = await child.process.exitCode
                .timeout(const Duration(seconds: 15));
            child.record['termination'] = 'cleanup-eof';
            child.exited = true;
          } on Object {
            await stop(child);
          }
        }
        final raw = child.output;
        final leaked = secrets
                .any((secret) => secret.length >= 8 && raw.contains(secret)) ||
            RegExp(r'eyJ[A-Za-z0-9_-]+[.][A-Za-z0-9_-]+[.][A-Za-z0-9_-]+')
                .hasMatch(raw);
        secretOutput = secretOutput || leaked;
        unsafeDiagnostics = unsafeDiagnostics ||
            RegExp(r'StaticLoggerBinder|no-operation \(NOP\)|multiple SLF4J|No SLF4J providers|(?:Producer|Consumer|AdminClient)Config values:|sasl\.jaas\.config',
                    caseSensitive: false)
                .hasMatch(raw);
        final file =
            File(path.join(evidence.path, child.record['log']! as String));
        await file.writeAsString(
            leaked ? 'OUTPUT_WITHHELD_SECRET_DETECTED\n' : raw,
            flush: true);
        child.record['outputWithheld'] = leaked;
      } on Object {
        cleanupFailures.add('child exit/output could not be confirmed');
      } finally {
        try {
          await child.process.dispose();
        } on Object {
          cleanupFailures.add('child capture disposal failed');
        }
      }
    }
  }

  Future<String> controlled(
      OwnerAcceptanceChild child, String id, int version, String value) async {
    final seen = child.process.stdoutLines
        .where((line) =>
            line.startsWith('OWNER_USER_COMMITTED ') ||
            line.startsWith('OWNER_USER_FAILED '))
        .length;
    child.process.process.stdin
        .writeln('$id\t$version\t${base64.encode(utf8.encode(value))}');
    await child.process.process.stdin.flush();
    final line = await wait(child.process.waitForOutput((line) {
      if (!line.text.startsWith('OWNER_USER_COMMITTED ') &&
          !line.text.startsWith('OWNER_USER_FAILED ')) return false;
      return child.process.stdoutLines
              .where((item) =>
                  item.startsWith('OWNER_USER_COMMITTED ') ||
                  item.startsWith('OWNER_USER_FAILED '))
              .length >
          seen;
    }, timeout: timeout));
    // waitForOutput also searches its history; return the latest completed command explicitly.
    final results = child.process.stdoutLines
        .where((line) =>
            line.startsWith('OWNER_USER_COMMITTED ') ||
            line.startsWith('OWNER_USER_FAILED '))
        .toList();
    return results.length > seen ? results.last : line.text;
  }
}
