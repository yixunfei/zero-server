import 'dart:async';
import 'dart:io';

import 'wizard_client.dart';

typedef WizardServiceProbe = Future<void> Function();

abstract interface class WizardServiceManager {
  Future<void> ensureAvailable({
    required String baseUrl,
    required WizardServiceProbe probe,
  });

  Future<void> dispose();
}

/// Owns a Java wizard service started by the desktop client.
class LocalWizardServiceManager implements WizardServiceManager {
  final Duration probeTimeout;
  final Duration startupTimeout;
  final _ownedProcesses = <Process>{};
  bool _disposed = false;

  LocalWizardServiceManager({
    this.probeTimeout = const Duration(seconds: 2),
    this.startupTimeout = const Duration(seconds: 20),
  });

  bool get ownsProcess => _ownedProcesses.isNotEmpty;

  /// Reuses a ready service or starts a local Java service when its resources are available.
  @override
  Future<void> ensureAvailable({
    required String baseUrl,
    required WizardServiceProbe probe,
  }) async {
    if (await _isReady(probe)) return;
    if (Platform.environment['ZERO_WIZARD_DISABLE_SERVICE_AUTOSTART'] == '1') {
      return;
    }

    final uri = Uri.tryParse(baseUrl.trim());
    if (uri == null || uri.scheme != 'http' || uri.host.isEmpty) {
      return;
    }
    if (!_isLoopback(uri)) return;
    if (uri.path != '/api/v1' && uri.path != '/api/v1/') return;
    final launchSpec = _findLaunchSpec();
    if (launchSpec == null) {
      throw const WizardServiceException(
        'SERVICE_RESOURCES_MISSING',
        '未找到随包向导服务 JAR 和生成模板资源；请使用完整 Release 便携包。',
      );
    }

    final java = _javaExecutable();
    await _validateJava(java);
    if (_disposed) return;
    Process? started;
    try {
      final process = await Process.start(
        java,
        <String>[
          '-jar',
          launchSpec.jar.path,
          '--root',
          launchSpec.root.path,
          '--server',
          '--port',
          '${uri.port}',
          '--parent-pid',
          '$pid',
        ],
        workingDirectory: launchSpec.root.path,
      );
      started = process;
      unawaited(process.stdout.drain<void>());
      unawaited(process.stderr.drain<void>());
      if (_disposed) {
        await _stop(process);
        return;
      }
      _ownedProcesses.add(process);
      unawaited(process.exitCode.then((_) => _ownedProcesses.remove(process)));
      await _waitUntilReady(probe, process);
    } catch (exception) {
      if (started != null && _ownedProcesses.remove(started)) await _stop(started);
      throw WizardServiceException(
        'SERVICE_START_FAILED',
        '无法自动启动向导服务：$exception',
      );
    }
  }

  /// Stops only the Java process created by this manager.
  @override
  Future<void> dispose() async {
    _disposed = true;
    final processes = _ownedProcesses.toList();
    _ownedProcesses.clear();
    await Future.wait(processes.map(_stop));
  }

  Future<void> _stop(Process process) async {
    if (await process.exitCode
            .timeout(const Duration(milliseconds: 100), onTimeout: () => -1) !=
        -1) {
      return;
    }
    process.kill(ProcessSignal.sigterm);
    await process.exitCode.timeout(const Duration(seconds: 3), onTimeout: () {
      process.kill(ProcessSignal.sigterm);
      return -1;
    });
  }

  Future<bool> _isReady(WizardServiceProbe probe) async {
    try {
      await probe().timeout(probeTimeout);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _waitUntilReady(WizardServiceProbe probe, Process process) async {
    final deadline = DateTime.now().add(startupTimeout);
    while (DateTime.now().isBefore(deadline)) {
      if (await _isReady(probe)) return;
      final exited = await process.exitCode
          .timeout(const Duration(milliseconds: 50), onTimeout: () => -1);
      if (exited != -1) {
        throw StateError('Java service exited with code $exited');
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    throw TimeoutException('向导服务启动超时');
  }

  /// Verifies that the selected runtime can execute the Java 21 service JAR.
  Future<void> _validateJava(String executable) async {
    ProcessResult result;
    try {
      result = await Process.run(executable, const ['-version']);
    } on ProcessException catch (exception) {
      throw WizardServiceException(
        'JAVA_RUNTIME_MISSING',
        '未找到 Java 21+ 运行时；请安装 JDK 21+ 并配置 JAVA_HOME 或 PATH。($exception)',
      );
    }
    final output = '${result.stdout}\n${result.stderr}';
    final match = RegExp(r'version "(\d+)').firstMatch(output);
    final major = match == null ? null : int.tryParse(match.group(1)!);
    if (result.exitCode != 0 || major == null) {
      throw const WizardServiceException(
        'JAVA_RUNTIME_INVALID',
        '无法读取 Java 运行时版本；请使用可执行的 JDK 21+。',
      );
    }
    if (major < 21) {
      throw WizardServiceException(
        'JAVA_RUNTIME_UNSUPPORTED',
        '向导服务需要 Java 21+，当前运行时为 Java $major。请配置 JAVA_HOME 或 PATH。',
      );
    }
  }

  LaunchSpec? _findLaunchSpec() {
    final executableDirectory = File(Platform.resolvedExecutable).parent;
    final currentDirectory = Directory.current;
    final roots = <Directory>[
      Directory(
          '${executableDirectory.path}${Platform.pathSeparator}service${Platform.pathSeparator}zero-server'),
      executableDirectory,
      Directory.current,
      ..._ancestors(executableDirectory),
      ..._ancestors(currentDirectory),
    ];
    final jarCandidates = <File>[
      if (Platform.environment['ZERO_WIZARD_JAR'] case final path?) File(path),
      File(
          '${executableDirectory.path}${Platform.pathSeparator}service${Platform.pathSeparator}zero-wizard.jar'),
      ...roots.map((root) => File(
          '${root.path}${Platform.pathSeparator}tools${Platform.pathSeparator}prototype-wizard${Platform.pathSeparator}target${Platform.pathSeparator}zero-wizard-0.1.0-SNAPSHOT.jar')),
    ];
    final jar = jarCandidates.firstWhere(
      (candidate) => candidate.existsSync(),
      orElse: () => File(''),
    );
    if (jar.path.isEmpty) return null;

    final configuredRoot = Platform.environment['ZERO_WIZARD_ROOT'];
    final candidates = <Directory>[
      if (configuredRoot != null && configuredRoot.isNotEmpty)
        Directory(configuredRoot),
      ...roots,
    ];
    final root = candidates.firstWhere(
      (candidate) =>
          Directory('${candidate.path}${Platform.pathSeparator}templates')
              .existsSync() &&
          File('${candidate.path}${Platform.pathSeparator}scripts${Platform.pathSeparator}RunLocalPrototype.java')
              .existsSync(),
      orElse: () => Directory(''),
    );
    if (root.path.isEmpty) return null;
    return LaunchSpec(jar, root);
  }

  Iterable<Directory> _ancestors(Directory directory) sync* {
    var current = directory.absolute;
    while (current.parent.path != current.path) {
      current = current.parent;
      yield current;
    }
  }

  static bool _isLoopback(Uri uri) =>
      uri.host == '127.0.0.1' || uri.host == 'localhost' || uri.host == '::1';

  String _javaExecutable() {
    final javaHome = Platform.environment['JAVA_HOME'];
    if (javaHome != null && javaHome.isNotEmpty) {
      final executable = File(
          '$javaHome${Platform.pathSeparator}bin${Platform.pathSeparator}${Platform.isWindows ? 'java.exe' : 'java'}');
      if (executable.existsSync()) return executable.path;
    }
    return Platform.isWindows ? 'java.exe' : 'java';
  }
}

class LaunchSpec {
  final File jar;
  final Directory root;

  const LaunchSpec(this.jar, this.root);
}
