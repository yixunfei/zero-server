import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'service_online_acceptance_java.dart';
import 'service_online_acceptance_process.dart';
import 'service_online_acceptance_project.dart';

/// 只验收用户指定的实际桌面工程；从不生成工程、变更受管文件或自动再绑定来源。
/// 尚未收到执行授权时仅使用 --help；真实执行必须提供新的外部秘密/证据目录。
Future<void> main(List<String> args) async {
  if (args.length == 1 && args.single == '--help') {
    stdout.writeln('dart run tool/run_service_online_acceptance.dart '
        '<desktop-generated-project> <new-evidence-directory> <new-protected-material-directory>');
    return;
  }
  if (args.length != 3) throw ArgumentError('three paths required; use --help');
  final project = await ServiceOnlineProject.inspect(path.absolute(args[0]));
  final evidence = await _newCanonicalPath(args[1]);
  final secretRoot = await _newCanonicalPath(args[2]);
  final repository = path.normalize(
      path.join(File.fromUri(Platform.script).parent.path, '../../../../..'));
  onlineRequire(
      !path.equals(project.root, repository) &&
          !path.isWithin(repository, project.root),
      'generated-project-must-be-outside-checkout');
  for (final target in [evidence, secretRoot]) {
    onlineRequire(
        !path.equals(target, project.root) &&
            !path.isWithin(project.root, target) &&
            !path.isWithin(target, project.root),
        'acceptance-roots-must-be-separated');
    onlineRequire(
        await FileSystemEntity.type(target, followLinks: false) ==
            FileSystemEntityType.notFound,
        'new-acceptance-directory-must-not-exist');
  }
  onlineRequire(
      !path.isWithin(evidence, secretRoot) &&
          !path.isWithin(secretRoot, evidence) &&
          !path.equals(secretRoot, evidence) &&
          !path.isWithin(repository, secretRoot),
      'secret-material-must-be-outside-checkout-project-and-evidence');
  await Directory(evidence).create(recursive: true);
  final run = _Run(project, evidence, secretRoot);
  await run.execute();
}

/// 新目录也先解析最近已有父目录，避免junction把秘密/证据放回工程或checkout。
Future<String> _newCanonicalPath(String supplied) async {
  final absolute = path.normalize(path.absolute(supplied));
  var ancestor = Directory(path.dirname(absolute));
  while (!await ancestor.exists()) {
    onlineRequire(!path.equals(ancestor.path, ancestor.parent.path),
        'path-root-does-not-exist');
    ancestor = ancestor.parent;
  }
  return path.normalize(path.join(await ancestor.resolveSymbolicLinks(),
      path.relative(absolute, from: ancestor.path)));
}

class _Run {
  final ServiceOnlineProject project;
  final String evidence;
  final String secretRoot;
  late final ServiceOnlineCommands commands = ServiceOnlineCommands(evidence);
  final Map<String, Object?> report = {};
  late String validConfig;
  late String tokensFile;
  _Run(this.project, this.evidence, this.secretRoot);

  Future<void> execute() async {
    report.addAll({
      'schema': 'zero.service-online-acceptance.v1',
      'status': 'running',
      'started': DateTime.now().toUtc().toIso8601String(),
      'project': project.root,
      'protectedMaterials': secretRoot,
      'admission': project.admission,
      'managedHashesBefore': project.managedHashes,
      'productionReady': false,
      'commands': commands.records,
      'notCovered': [
        'external providers',
        'WebSocket',
        'all timeout/cancellation/budget combinations',
        'performance',
        'regeneration protection (root owns)',
        'durable recovery after memory process restart',
        'notification recovery after changing invalid runtime configuration'
      ],
    });
    await save();
    try {
      await _prepareProtectedMaterial();
      report['userFiles'] = await project.addUserFiles(serviceOnlineUserFiles);
      await save();
      await commands.run(
          'environment-java', 'java', ['-version'], project.root);
      await commands.run('environment-maven',
          Platform.isWindows ? 'mvn.cmd' : 'mvn', ['-version'], project.root);
      await commands.run(
          'quality',
          Platform.isWindows ? 'mvn.cmd' : 'mvn',
          [
            '-B',
            '-Pquality',
            'clean',
            'verify',
            'dependency:copy-dependencies'
          ],
          project.root,
          timeout: const Duration(minutes: 10));
      await _preflightFailure(
          'invalid-config',
          '${project.service}.runtime.memory.records=0\n',
          'runtime parameter out of range');
      await _preflightFailure(
          'invalid-credentials', '', 'invalid external credentials',
          badCredentials: true);
      await _scenario(
          'default', 'group.zn.zero.prototype.ServiceApplication', validConfig);
      await _scenario('capacity', 'group.zn.zero.prototype.ServiceApplication',
          validConfig);
      await _scenario('custom', 'game.town.TownApplication', validConfig);
      final notificationConfig = await _config(
          'notification-failure.properties',
          '${project.service}.runtime.topics.maxPayloadBytes=2\n');
      await _scenario('notification-failure', 'game.town.TownApplication',
          notificationConfig);
      await project.assertUnchanged();
      report['managedFilesUnchanged'] = true;
      report['status'] = 'passed';
    } catch (failure) {
      // 不保存任意异常/请求正文；具体子进程输出已做秘密扫描，安全原因码另存。
      report['status'] = 'failed';
      report['failureType'] = failure.runtimeType.toString();
      if (failure is StateError) {
        var reason = failure.message;
        for (final secret in commands.secrets) {
          reason = reason.replaceAll(secret, '[REDACTED]');
        }
        report['failureReason'] = reason;
      }
      rethrow;
    } finally {
      report['ended'] = DateTime.now().toUtc().toIso8601String();
      await save();
    }
    stdout.writeln(
        jsonEncode({'status': report['status'], 'evidence': evidence}));
  }

  Future<void> _prepareProtectedMaterial() async {
    // 先限制权限，后生成任何随机秘密。不会从已有目录取用或覆盖材料。
    await Directory(secretRoot).create(recursive: true);
    if (Platform.isWindows) {
      final identity = await commands.start(
          'current-user-identity',
          'powershell.exe',
          [
            '-NoProfile',
            '-NonInteractive',
            '-Command',
            '[System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value'
          ],
          project.root);
      final identityExit = await identity.finish(const Duration(seconds: 15));
      final sidLines = identity.lines
          .where((line) => RegExp(r'^S-1-[0-9-]+$').hasMatch(line))
          .toList();
      final sid = sidLines.length == 1 ? sidLines.single : '';
      onlineRequire(
          identityExit == 0 &&
              sidLines.length == 1 &&
              identity.childPids.length == 1 &&
              identity.lines.length == 2 &&
              identity.lines.every((line) =>
                  line == sid ||
                  line == 'OWNED_CHILD_PID ${identity.childPids.single}'),
          'cannot-determine-current-user-sid');
      await commands.run(
          'protect-material-directory',
          'icacls.exe',
          [secretRoot, '/inheritance:r', '/grant:r', '*$sid:(OI)(CI)F'],
          project.root);
    } else {
      await commands.run('protect-material-directory', 'chmod',
          ['700', secretRoot], project.root);
    }
    final random = Random.secure();
    final tokens = <String, String>{};
    for (final subject in ['alice', 'bob']) {
      tokens[subject] =
          base64UrlEncode(List<int>.generate(32, (_) => random.nextInt(256)))
              .replaceAll('=', '');
    }
    final hashes = tokens.map((subject, token) =>
        MapEntry(subject, sha256.convert(utf8.encode(token)).toString()));
    commands.secrets.addAll([...tokens.values, ...hashes.values]);
    tokensFile = path.join(secretRoot, 'client-tokens.tsv');
    await File(tokensFile).writeAsString(
        tokens.entries.map((e) => '${e.key}\t${e.value}\n').join(),
        flush: true);
    await File(path.join(secretRoot, 'server-identities.tsv')).writeAsString(
        hashes.entries.map((e) => '${e.key}\t${e.value}\n').join(),
        flush: true);
    await File(path.join(secretRoot, 'invalid-identities.tsv'))
        .writeAsString('alice\tinvalid\n', flush: true);
    validConfig = await _config('valid.properties', '');
    report['identityMaterial'] = {
      'randomBitsPerToken': 256,
      'subjects': 2,
      'location': secretRoot,
      'tokenAndCredentialHashExcludedFromEvidence': true,
      'retention':
          'task-local materials retained; no configured expiry or auto rotation; stop using after acceptance'
    };
  }

  Future<String> _config(String name, String extra,
      {bool invalid = false}) async {
    final file = path.join(secretRoot, name);
    final credential = path
        .join(secretRoot,
            invalid ? 'invalid-identities.tsv' : 'server-identities.tsv')
        .replaceAll('\\', '/');
    await File(file).writeAsString(
        '${project.service}.credentialsFile=$credential\n$extra',
        flush: true);
    return file;
  }

  Future<void> _preflightFailure(String label, String override, String expected,
      {bool badCredentials = false}) async {
    final guard = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    ServiceOnlineProcess? child;
    final failures = <Map<String, Object?>>[];
    try {
      final config = await _config('$label.properties',
          '$override${project.service}.tcp.port=${guard.port}\n',
          invalid: badCredentials);
      child = await commands.start(
          label,
          'java',
          _javaArguments(
              'group.zn.zero.prototype.ServiceApplication', [config]),
          project.root);
      final code = await child.finish(const Duration(seconds: 15));
      onlineRequire(
          code != 0 &&
              !child.lines.any((line) => line.startsWith('SERVICE_READY ')) &&
              child.lines.any((line) => line.contains(expected)),
          'preflight-failure-not-before-bind-$label');
      report[label] = {
        'passed': true,
        'guardPort': guard.port,
        'evidence':
            'expected validation/credentials failure before occupied-port bind; no ready output',
        'scope':
            'source preflight order plus independent process failure; not an OS-level all-allocation trace'
      };
    } catch (failure) {
      failures.add(_failure('primary', failure));
    } finally {
      try {
        if (child != null && child.exitCode == null) {
          await child.terminate();
          await child.finish(const Duration(seconds: 10));
        }
      } catch (cleanup) {
        failures.add(_failure('process-cleanup', cleanup));
      }
      try {
        await guard.close().timeout(const Duration(seconds: 3));
      } catch (cleanup) {
        failures.add(_failure('port-guard-close', cleanup));
      }
    }
    if (failures.isNotEmpty)
      report[label] = {'passed': false, 'failures': failures};
    await save();
    onlineRequire(failures.isEmpty, 'preflight-or-cleanup-failed-$label');
  }

  Future<void> _scenario(String mode, String main, String config) async {
    final server = await commands.start(
        '$mode-server', 'java', _javaArguments(main, [config]), project.root);
    int? port;
    var portReleased = false;
    final failures = <Map<String, Object?>>[];
    try {
      port = await server.ready(project.service);
      await commands.run(
          '$mode-client',
          'java',
          _javaArguments(
              'game.town.TownAcceptanceClient', [mode, '$port', tokensFile]),
          project.root,
          timeout: const Duration(seconds: 60));
    } catch (failure) {
      failures.add(_failure('primary', failure));
    } finally {
      try {
        await server.stopNormally();
      } catch (cleanup) {
        failures.add(_failure('process-cleanup', cleanup));
      }
      if (port != null) {
        try {
          final released =
              await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
          await released.close().timeout(const Duration(seconds: 3));
          portReleased = true;
        } catch (cleanup) {
          failures.add(_failure('port-release-check', cleanup));
        }
      }
    }
    report[mode] = {
      'passed': failures.isEmpty,
      'serverLauncherPid': server.process.pid,
      'serverChildPids': server.childPids,
      'port': port,
      'distinctClientProcess': true,
      'freshStore': true,
      'portRebindAfterClose': portReleased,
      'normalExit':
          server.exitCode == 0 && !server.forced && server.failures.isEmpty,
      'failures': failures,
      'threadEvidence': server.exitCode == 0 &&
              !server.forced &&
              server.failures.isEmpty
          ? 'independent JVM exited normally; owned non-daemon threads did not retain process'
          : 'normal JVM/thread shutdown not confirmed; inspect process cleanup evidence'
    };
    await save();
    onlineRequire(failures.isEmpty, 'scenario-or-cleanup-failed-$mode');
  }

  Map<String, Object?> _failure(String stage, Object failure) => {
        'stage': stage,
        'type': failure.runtimeType.toString(),
        if (failure is StateError) 'reason': failure.message,
      };

  List<String> _javaArguments(String main, List<String> arguments) => [
        '-cp',
        'target/classes${Platform.isWindows ? ';' : ':'}target/dependency/*',
        main,
        ...arguments
      ];

  Future<void> save() => File(path.join(evidence, 'result.json')).writeAsString(
      const JsonEncoder.withIndent('  ').convert(report),
      flush: true);
}
