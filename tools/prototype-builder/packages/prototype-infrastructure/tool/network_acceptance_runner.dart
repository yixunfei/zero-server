import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'network_acceptance_config.dart';
import 'network_acceptance_profile.dart';
import 'network_acceptance_docker_fault.dart';
import 'network_acceptance_mongo_commit_fault.dart';
import 'network_acceptance_wire.dart';

/// 非RPC业务验收：只读已构建工程，不构建或管理外部服务。
/// 每一项均独立记证；未覆盖的工厂、故障与排空不从成功场景外推。
class NetworkAcceptanceRunner {
  final NetworkAcceptanceSettings settings;
  final Directory evidence;
  final IoProcessAdapter processes;
  final IoProcessAdapter dockerProcesses;
  NetworkDockerPauseFault? _fault;
  NetworkMongoCommitFault? _commitFault;
  String? _committedDocumentId;
  final Map<String, Map<String, Object?>> checks = {
    for (final name in [
      'ownership',
      'blueprint',
      'build-preconditions',
      'environment',
      'user-check-preconditions',
      'fault-preconditions',
      'mongo-commit-preconditions',
      'mongo-commit-control',
      'fault-control',
      'provider-outage',
      'provider-recovery',
      'monitor-during-provider-outage',
      'write-commit-uncertainty',
      'write-commit-seed',
      'write-commit-visible',
      'write-commit-restart',
      'startup',
      'selected-listeners',
      'greeting-roundtrip',
      'user-business-check',
      'document-crud-cas-replay',
      'shared-document-api',
      'invalid-wire',
      'monitor-authentication',
      'monitor-ready-metrics',
      'config-before-listener',
      'natural-exit',
      'port-release',
      'document-restart',
      'invalid-arguments',
      'missing-csv',
      'missing-provider-configuration',
      'missing-monitor-credential',
      'no-secret-output'
    ])
      name: {'status': 'not-executed'}
  };
  final commands = <Map<String, Object?>>[];
  final source = <String, Object?>{};
  final _running = <_NetworkChild>[];
  final _managedPaths = <String>[];
  final _starting = <Future<_NetworkChild>>[];
  final _wires = <NetworkBusinessWire>{};
  final _http = <HttpClient>{};
  final _cancelled = Completer<void>();
  final _redactions = <String>{};
  final _secrets = <String>{};
  final _cleanupFailures = <String>[];
  late NetworkAcceptanceProfile profile;
  Map<String, String> _environment = {};
  bool _resolved = false;
  bool _closing = false;
  bool timedOut = false;
  String? error;
  int _requestId = 700;
  final _suffix =
      List.generate(12, (_) => Random.secure().nextInt(16).toRadixString(16))
          .join();
  String get root => settings.generatedDirectory;
  String get _mainClass => settings.userMainClass ?? profile.mainClass;
  bool get cancelled => _cancelled.isCompleted;
  bool get _safetyFailed => checks['no-secret-output']!['status'] == 'failed';

  NetworkAcceptanceRunner(this.settings, this.evidence,
      {this.processes = const IoProcessAdapter(),
      this.dockerProcesses = const IoProcessAdapter()});

  /// 与Ctrl+C同一取消路径；所有回收和报告由execute统一处理。
  Future<void> cancel() async {
    if (!cancelled) _cancelled.complete();
    _fault?.cancel();
    _commitFault?.cancel();
  }

  Future<T> _wait<T>(Future<T> future) => Future.any([
        future.timeout(settings.timeout),
        _cancelled.future
            .then<T>((_) => throw const NetworkAcceptanceFailure('cancelled')),
      ]);

  static void require(bool condition, String message) {
    if (!condition) throw NetworkAcceptanceFailure(message);
  }

  Future<T> _check<T>(String name, Future<T> Function() action) async {
    if (cancelled || _closing)
      throw const NetworkAcceptanceFailure('cancelled');
    checks[name] = {'status': 'running'};
    try {
      final value = await _wait(action());
      if (cancelled) throw const NetworkAcceptanceFailure('cancelled');
      checks[name] = {'status': 'passed'};
      return value;
    } on Object {
      checks[name] = {'status': cancelled ? 'cancelled' : 'failed'};
      rethrow;
    }
  }

  void _notSelected(String name) {
    checks[name] = {
      'status': 'not-executed',
      'reason': 'capability not selected'
    };
  }

  /// 运行失败、超时和取消均落报告；清理失败不能返回成功/取消成功。
  Future<int> execute() async {
    var passed = false;
    try {
      await _preflight();
      await _exercise();
      passed = !cancelled;
    } on TimeoutException {
      timedOut = true;
      error = 'NETWORK_ACCEPTANCE_TIMEOUT';
    } on NetworkMongoCommitFaultRecoveryFailure {
      error = 'Mongo commit failpoint restoration was not fully confirmed';
      _cleanupFailures.add(
          'Mongo commit target requires inspection; see exact target and recovery state');
    } on NetworkMongoCommitFaultCancelled {
      error = 'Mongo commit fault cancelled';
    } on NetworkMongoCommitFaultSecretFailure catch (failure) {
      checks['no-secret-output'] = {'status': 'failed'};
      error = failure.message;
    } on NetworkDockerFaultRecoveryFailure {
      error = 'Docker target restoration was not fully confirmed';
      _cleanupFailures.add(
          'Docker target requires inspection; see fault target and recovery state');
    } on NetworkDockerFaultCancelled {
      error = 'Docker fault cancelled';
    } on NetworkDockerFaultFailure catch (failure) {
      error = failure.message;
    } on NetworkAcceptanceFailure catch (failure) {
      error = failure.message;
    } on Object catch (failure) {
      // I/O/解析异常可能携带输入或凭据，不保存原异常正文。
      error = 'NETWORK_ACCEPTANCE_FAILED ${failure.runtimeType}';
    } finally {
      _closing = true;
      for (final wire in _wires.toList()) {
        try {
          await wire.close().timeout(const Duration(seconds: 2));
        } on Object {
          _cleanupFailures.add('business channel cleanup failed');
        }
      }
      for (final client in _http.toList()) {
        client.close(force: true);
      }
      for (final pending in _starting.toList()) {
        try {
          await pending.timeout(const Duration(seconds: 10));
        } on Object {
          _cleanupFailures.add('pending process start did not finish');
        }
      }
      for (final child in _running) {
        await _cleanup(child);
      }
      if (_commitFault?.secretOutput == true) {
        checks['no-secret-output'] = {'status': 'failed'};
        error = 'credential appeared in raw Mongo control output';
      }
      timedOut = timedOut ||
          (_commitFault?.commands
                  .any((command) => command['timedOut'] == true) ??
              false);
      for (final state in checks.values) {
        if (state['status'] == 'running')
          state['status'] = cancelled ? 'cancelled' : 'failed';
      }
      if (_running.isNotEmpty &&
          checks['no-secret-output']!['status'] != 'failed') {
        checks['no-secret-output'] = {'status': 'passed'};
      }
      passed = passed &&
          !cancelled &&
          _cleanupFailures.isEmpty &&
          checks.values.every(
              (c) => c['status'] != 'failed' && c['status'] != 'cancelled');
      await _report(passed);
    }
    stdout.writeln(
        'NETWORK_ACCEPTANCE_${passed ? 'PASSED' : 'FAILED'} ${evidence.path}');
    return _cleanupFailures.isNotEmpty || _safetyFailed
        ? 1
        : cancelled
            ? 130
            : passed
                ? 0
                : 1;
  }

  Future<void> _preflight() async {
    late OwnershipManifest ownership;
    await _check('ownership', () async {
      ownership = OwnershipManifest.fromJson(jsonDecode(await readNetworkText(
          path.join(root, '.prototype-builder', 'ownership.json'),
          4 * 1024 * 1024)) as Map<String, dynamic>);
      require(ownership.files.isNotEmpty && ownership.files.length <= 10000,
          'ownership file count invalid');
      var total = 0;
      for (final item in ownership.files) {
        final file = await _insideFile(item.path);
        _managedPaths.add(file.path);
        final length = await file.length();
        total += length;
        require(length <= 16 * 1024 * 1024 && total <= 128 * 1024 * 1024,
            'managed source exceeds verification budget');
        require(
            sha256.convert(await file.readAsBytes()).toString() == item.sha256,
            'managed file changed or missing');
      }
      source['managedFileCount'] = ownership.files.length;
    });
    await _check('blueprint', () async {
      final blueprintFile = await _insideFile('blueprint.json');
      final blueprint = const BlueprintCodec()
          .decode(await readNetworkText(blueprintFile.path, 4 * 1024 * 1024));
      profile =
          NetworkAcceptanceProfile.resolve(ownership.profileId, blueprint);
      _resolved = true;
      for (final relative in [
        'blueprint.json',
        'reports/repository-source.json'
      ]) {
        final file = await _insideFile(relative);
        source[relative] = sha256.convert(await file.readAsBytes()).toString();
      }
      final manifest = jsonDecode(await readNetworkText(
          path.join(root, 'reports/repository-source.json'), 4 * 1024 * 1024));
      require(manifest is Map && manifest['snapshotSha256'] is String,
          'invalid repository source manifest');
      source['snapshotSha256'] = manifest['snapshotSha256'];
      source['version'] = manifest['version'];
    });
    await _check('build-preconditions', _buildPreconditions);
    await _check('environment', _prepareEnvironment);
    await _prepareFaults();
    await _prepareUserCheck();
  }

  Future<void> _prepareUserCheck() async {
    if (settings.userCheck == null) {
      checks['user-check-preconditions'] = {
        'status': 'not-executed',
        'reason': 'userCheck not requested'
      };
    } else {
      await _check('user-check-preconditions', () async {
        require(
            settings.userMainClass != null, 'userCheck requires userMainClass');
        final check = settings.userCheck!;
        check.validate(secrets: _secrets);
        _commitFault?.validateUserCheck(check);
        source['userCheck'] = {
          'requestUtf8Bytes': utf8.encode(check.request).length,
          'requestSha256':
              sha256.convert(utf8.encode(check.request)).toString(),
          'expectedResponseUtf8Bytes':
              utf8.encode(check.expectedResponse).length,
          'expectedResponseSha256':
              sha256.convert(utf8.encode(check.expectedResponse)).toString(),
          'transport': profile.transports.first,
          'requestedInvocations': 1
        };
      });
    }
  }

  Future<void> _prepareFaults() async {
    require(settings.fault == null || settings.mongoCommitFault == null,
        'choose one explicit fault scenario');
    final commit = settings.mongoCommitFault;
    if (commit == null) {
      checks['mongo-commit-preconditions'] = {
        'status': 'not-executed',
        'reason': 'mongoCommitFault not requested'
      };
    } else {
      await _check('mongo-commit-preconditions', () async {
        require(profile.provider == 'mongo',
            'Mongo commit fault requires a Mongo document profile');
        _commitFault = NetworkMongoCommitFault(
            target: commit.target,
            adminEnvironmentFile: commit.adminEnvironmentFile,
            projectDirectory: root,
            workingDirectory: evidence.path,
            timeout: settings.timeout,
            adapter: dockerProcesses);
        await _commitFault!.validate();
        final uri =
            _commitFault!.withApplicationName(_environment['ZERO_MONGO_URI']!);
        _environment = {..._environment, 'ZERO_MONGO_URI': uri};
        _redactions.add(uri);
        _secrets.add(uri);
      });
    }
    if (settings.fault == null) {
      checks['fault-preconditions'] = {
        'status': 'not-executed',
        'reason': 'fault not requested'
      };
    } else {
      await _check('fault-preconditions', () async {
        require(profile.persistent,
            'explicit Docker fault requires a persistent document profile');
        _fault = NetworkDockerPauseFault(
            target: settings.fault!,
            workingDirectory: evidence.path,
            timeout: settings.timeout,
            adapter: dockerProcesses);
        await _fault!.validate();
      });
    }
  }

  Future<void> _buildPreconditions() async {
    final defaultFile = await _insideFile(
        'target/classes/${profile.mainClass.replaceAll('.', '/')}.class');
    require(await Directory(path.join(root, 'target', 'dependency')).exists(),
        'build project and copy runtime dependencies first');
    final dependency = await Directory(path.join(root, 'target', 'dependency'))
        .resolveSymbolicLinks();
    require(path.isWithin(root, dependency),
        'runtime dependency directory escapes project');
    source['defaultMainClassSha256'] =
        sha256.convert(await defaultFile.readAsBytes()).toString();
    final userClass = networkUserMainClass(settings.userMainClass);
    if (userClass == null) {
      source['mainClassSha256'] = source['defaultMainClassSha256'];
      source['entryPoint'] = {
        'kind': 'generated',
        'mainClass': profile.mainClass
      };
    } else {
      final relative = 'src/main/java/${userClass.replaceAll('.', '/')}.java';
      final userFile = await _insideFile(relative);
      // 文件名大小写、链接别名都不能把managed文件伪装成用户源文件。
      require(
          !_managedPaths.any((managed) => path.equals(managed, userFile.path)),
          'userMainClass must reference a user-owned source outside ownership');
      require(await userFile.length() <= 16 * 1024 * 1024,
          'user source exceeds verification byte budget');
      final compiled = await _insideFile(
          'target/classes/${userClass.replaceAll('.', '/')}.class');
      source['mainClassSha256'] =
          sha256.convert(await compiled.readAsBytes()).toString();
      source['entryPoint'] = {
        'kind': 'user',
        'mainClass': userClass,
        'defaultMainClass': profile.mainClass,
        'sourcePath': relative,
        'sourceSha256': sha256.convert(await userFile.readAsBytes()).toString(),
        'classSha256': source['mainClassSha256']
      };
    }
  }

  Future<void> _prepareEnvironment() async {
    final file = settings.environmentFile;
    if (file != null) {
      require(profile.environmentKeys.isNotEmpty,
          'unselected provider environment file refused');
      final resolved = await File(file).resolveSymbolicLinks();
      require(
          !path.isWithin(root, resolved) &&
              !path.isWithin(evidence.path, resolved),
          'environment file must remain outside project and evidence');
      _environment =
          await loadNetworkEnvironment(resolved, profile.environmentKeys);
      _redactions.addAll(_environment.values);
      for (final entry in _environment.entries) {
        if (entry.key.contains('PASSWORD') || entry.key.endsWith('_URI')) {
          _secrets.add(entry.value);
          if (entry.key.endsWith('_URI')) {
            final uri = Uri.tryParse(entry.value);
            if (uri != null && uri.userInfo.contains(':')) {
              _secrets.add(Uri.decodeComponent(uri.userInfo.split(':').last));
            }
          }
        }
      }
    }
    require(profile.requiredEnvironmentKeys.every(_environment.containsKey),
        'selected provider requires explicit external environment file');
  }

  Future<File> _insideFile(String relative) async {
    final file = File(path.join(root, relative));
    final resolved = await file.resolveSymbolicLinks();
    require(path.isWithin(root, resolved) && await File(resolved).exists(),
        'file escapes generated project');
    return File(resolved);
  }

  List<String> _arguments({String? config}) => [
        '-cp',
        'target/classes${Platform.isWindows ? ';' : ':'}target/dependency/*',
        _mainClass,
        ...profile.arguments(config ?? path.join(root, 'config')),
      ];

  Map<String, String> _childEnvironment(Map<String, String> selected,
      {required bool monitorToken}) {
    final environment = networkChildEnvironment(Platform.environment, selected);
    if (profile.monitor && monitorToken) {
      final token = base64UrlEncode(
              List.generate(32, (_) => Random.secure().nextInt(256)))
          .replaceAll('=', '');
      _redactions.add(token);
      _secrets.add(token);
      environment['ZERO_MONITOR_BEARER_TOKEN'] = token;
    }
    return environment;
  }

  Future<_NetworkChild> _start(String label, List<String> arguments,
      {Map<String, String>? providerEnvironment,
      bool monitorToken = true}) async {
    if (cancelled || _closing)
      throw const NetworkAcceptanceFailure('cancelled');
    final environment = _childEnvironment(providerEnvironment ?? _environment,
        monitorToken: monitorToken);
    final record = <String, Object?>{
      'command': ['java', ...arguments],
      'workingDirectory': root,
      'log': '$label.log',
      'exitCode': null
    };
    commands.add(record);
    late Future<_NetworkChild> pending;
    pending = processes
        .start('java', arguments,
            workingDirectory: root,
            environment: environment,
            includeParentEnvironment: false)
        .then((process) async {
      record['pid'] = process.process.pid;
      final child = _NetworkChild(
          process, record, environment['ZERO_MONITOR_BEARER_TOKEN']);
      _running.add(child);
      // 若Process.start晚于取消/超时才返回，仍只终止本次创建的精确PID。
      if (_closing || cancelled)
        await process.stop().timeout(const Duration(seconds: 10));
      return child;
    });
    _starting.add(pending);
    try {
      return await pending;
    } finally {
      _starting.remove(pending);
    }
  }

  Future<_NetworkChild> _ready(String label) async {
    final child = await _start(label, _arguments());
    final marker = await child.process.waitForOutput(
        (line) =>
            line.stream == ProcessOutputStream.stdout &&
            line.text.startsWith('BUSINESS_READY '),
        timeout: settings.timeout);
    final match = RegExp(r'^BUSINESS_READY tcp=(-?\d+) websocket=(-?\d+)$')
        .firstMatch(marker.text);
    require(match != null, 'invalid business ready marker');
    child.ports['tcp'] = int.parse(match![1]!);
    child.ports['websocket'] = int.parse(match[2]!);
    if (profile.monitor) {
      final monitor = await child.process.waitForOutput(
          (line) =>
              line.stream == ProcessOutputStream.stdout &&
              line.text.startsWith('MONITOR_LISTEN '),
          timeout: settings.timeout);
      final port = RegExp(r'^MONITOR_LISTEN 127\.0\.0\.1:(\d+)$')
          .firstMatch(monitor.text);
      require(port != null, 'invalid monitor ready marker');
      child.monitorPort = int.parse(port![1]!);
    }
    return child;
  }

  Future<void> _exercise() async {
    final child = await _check('startup', () => _ready('normal'));
    await _check('selected-listeners', () async {
      for (final transport in ['tcp', 'websocket']) {
        final port = child.ports[transport]!;
        require(
            profile.transports.contains(transport)
                ? port > 0 && port < 65536
                : port == -1,
            'listener selection mismatch');
      }
    });
    if (profile.config) {
      await _check('config-before-listener', () async {
        final lines = child.process.stdoutLines;
        final config =
            lines.indexWhere((line) => line.startsWith('CONFIG_OK '));
        final ready =
            lines.indexWhere((line) => line.startsWith('BUSINESS_READY '));
        require(config >= 0 && config < ready,
            'configuration marker must precede business ready');
        if (profile.monitor) {
          require(
              config <
                  lines
                      .indexWhere((line) => line.startsWith('MONITOR_LISTEN ')),
              'configuration marker must precede monitor listener');
        }
      });
    } else {
      _notSelected('config-before-listener');
    }
    final documentIds = await _business(child);
    await _userBusiness(child);
    await _check('invalid-wire', () async {
      for (final transport in profile.transports) {
        await _wire(
            child, transport, (wire) => wire.requireInvalidFrameRejected());
      }
    });
    if (profile.monitor) {
      await _monitor(child);
    } else {
      _notSelected('monitor-authentication');
      _notSelected('monitor-ready-metrics');
    }
    await _faultCases(child, documentIds);
    await _mongoCommitCases(child);
    await _check('natural-exit', () => _naturalClose(child));
    await _check('port-release', () => _portsReleased(child));
    if (profile.documents) {
      await _check('document-restart', () async {
        final restarted = await _ready('restart');
        final result = await _call(restarted, profile.transports.first,
            _document('read', documentIds.first));
        if (profile.persistent) {
          _ok(result, version: '3', deleted: true);
        } else {
          _error(result, 'ZERO-DOCUMENT-NOT-FOUND');
        }
        if (_committedDocumentId != null) {
          await _check('write-commit-restart', () async {
            _requireCommittedDocument(await _call(
                restarted,
                profile.transports.first,
                _document('read', _committedDocumentId!)));
          });
        }
        await _naturalClose(restarted);
        await _portsReleased(restarted);
      });
    } else {
      _notSelected('document-restart');
    }
    await _invalidInputCases();
  }

  Future<void> _invalidInputCases() async {
    await _check(
        'invalid-arguments',
        () => _refused(
            'invalid-arguments', [..._arguments(), 'unexpected-argument']));
    if (profile.config) {
      await _check('missing-csv', () async {
        final empty =
            await Directory(path.join(evidence.path, 'empty-csv')).create();
        await _refused('missing-csv', _arguments(config: empty.path));
      });
    } else {
      _notSelected('missing-csv');
    }
    if (profile.persistent) {
      await _check(
          'missing-provider-configuration',
          () => _refused('missing-provider', _arguments(),
              providerEnvironment: const {}));
    } else {
      _notSelected('missing-provider-configuration');
    }
    if (profile.monitor) {
      await _check('missing-monitor-credential',
          () => _refused('missing-monitor', _arguments(), monitorToken: false));
    } else {
      _notSelected('missing-monitor-credential');
    }
  }

  Future<void> _faultCases(
      _NetworkChild child, List<String> documentIds) async {
    checks['write-commit-uncertainty'] = {
      'status': 'not-executed',
      'reason':
          'pause rejects the prerequisite read; a separate commit-stage injection is required'
    };
    if (_fault == null) {
      for (final name in [
        'fault-control',
        'provider-outage',
        'provider-recovery',
        'monitor-during-provider-outage'
      ]) {
        checks[name] = {
          'status': 'not-executed',
          'reason': 'fault not requested'
        };
      }
      return;
    }
    final transport = profile.transports.first;
    final writeId = 'fault_write_$_suffix';
    checks['fault-control'] = {'status': 'running'};
    try {
      // 不在withPaused外层race取消/超时；必须完整等到finally恢复后才能清理/报告。
      await _fault!.withPaused(() async {
        try {
          await _check('provider-outage', () async {
            _error(
                await _call(
                    child, transport, _document('read', documentIds.first)),
                'ZERO-DOCUMENT-READ-FAILED');
            // mutate先load再save；暂停时是前置读失败，不能伪称已验WRITE_UNKNOWN。
            _error(
                await _call(child, transport,
                    _document('create', writeId, '0', 'fault_$writeId')),
                'ZERO-DOCUMENT-READ-FAILED');
          });
          checks['provider-outage']!.addAll({
            'readRequests': 1,
            'writeRequests': 1,
            'writeFailureStage': 'prerequisite-read',
            'writeResponse': 'ZERO-DOCUMENT-READ-FAILED',
            'automaticResend': false,
            'memoryFallback': false
          });
          if (profile.monitor) {
            await _check('monitor-during-provider-outage', () async {
              require(
                  (await _httpRequest(
                              child.monitorPort!, '/ready', child.token))
                          .$1 ==
                      200,
                  'JVM monitor is not fresh during provider outage');
              final (status, metrics) = await _httpRequest(
                  child.monitorPort!, '/metrics', child.token);
              require(
                  status == 200 && metrics.contains('zero_monitor_ready 1.0'),
                  'JVM monitor metrics missing during provider outage');
            });
          } else {
            _notSelected('monitor-during-provider-outage');
          }
        } on Object {
          // 公共取消信号可能先于helper的取消Future到达回调；保持一致的取消标签。
          if (cancelled) throw const NetworkDockerFaultCancelled();
          rethrow;
        }
      }, actionTimeout: settings.timeout);
      checks['fault-control'] = {'status': 'passed'};
    } on Object {
      checks['fault-control'] = {'status': cancelled ? 'cancelled' : 'failed'};
      rethrow;
    }
    await _check('provider-recovery', () async {
      _ok(await _call(child, transport, _document('read', documentIds.first)),
          version: '3', deleted: true);
      _error(await _call(child, transport, _document('read', writeId)),
          'ZERO-DOCUMENT-NOT-FOUND');
    });
    checks['provider-recovery']!.addAll({
      'sameProcessPid': child.process.process.pid,
      'explicitNewReadRequests': 2,
      'writeKeyObserved': 'not-found',
      'automaticWriteRetry': false
    });
  }

  Future<List<String>> _business(_NetworkChild child) async {
    final documentIds = <String>[];
    if (profile.documents) {
      await _check('document-crud-cas-replay', () async {
        for (final transport in profile.transports) {
          final id = 'acceptance_${_suffix}_$transport';
          documentIds.add(id);
          final create = _document('create', id, '0', 'create_$id');
          final first = await _call(child, transport, create);
          _ok(first, version: '1');
          require(await _call(child, transport, create) == first,
              'last operation replay differs');
          _ok(await _call(child, transport, _document('read', id)),
              version: '1');
          _error(
              await _call(
                  child, transport, _document('update', id, '2', 'stale_$id')),
              'ZERO-DOCUMENT-VERSION-CONFLICT');
          _ok(
              await _call(
                  child, transport, _document('update', id, '1', 'update_$id')),
              version: '2');
          final deleted = _document('delete', id, '2', 'delete_$id');
          _ok(await _call(child, transport, deleted),
              version: '3', deleted: true);
          _ok(await _call(child, transport, deleted),
              version: '3', deleted: true);
          _ok(await _call(child, transport, _document('read', id)),
              version: '3', deleted: true);
          _error(await _call(child, transport, create),
              'ZERO-DOCUMENT-VERSION-CONFLICT');
          _error(await _call(child, transport, '{}'),
              'ZERO-DOCUMENT-INVALID-REQUEST');
        }
      });
      await _check('shared-document-api', () async {
        for (final transport in profile.transports) {
          _ok(
              await _call(
                  child, transport, _document('read', documentIds.first)),
              version: '3',
              deleted: true);
        }
      });
      _notSelected('greeting-roundtrip');
    } else {
      _notSelected('document-crud-cas-replay');
      _notSelected('shared-document-api');
      await _check('greeting-roundtrip', () async {
        for (final transport in profile.transports) {
          final response = await _call(child, transport, 'hello-中文-😀');
          require(
              profile.config
                  ? RegExp(r'^Hello, hello-中文-😀 \(configRows=\d+\)$')
                      .hasMatch(response)
                  : response == 'Hello, hello-中文-😀',
              'greeting response differs');
        }
      });
    }
    return documentIds;
  }

  Future<void> _mongoCommitCases(_NetworkChild child) async {
    final fault = _commitFault;
    if (fault == null) {
      for (final name in [
        'mongo-commit-control',
        'write-commit-seed',
        'write-commit-visible',
        'write-commit-restart'
      ]) {
        checks[name] = {
          'status': 'not-executed',
          'reason': 'mongoCommitFault not requested'
        };
      }
      return;
    }
    final transport = profile.transports.first;
    final id = 'commit_unknown_$_suffix';
    await _check('write-commit-seed', () async {
      _ok(
          await _call(
              child, transport, _document('create', id, '0', 'seed_$id')),
          version: '1');
    });
    var attempts = 0;
    checks['mongo-commit-control'] = {'status': 'running'};
    try {
      await fault.withWriteConcernError(() async {
        try {
          await _check('write-commit-uncertainty', () async {
            attempts++;
            _error(
                await _call(
                    child,
                    transport,
                    _document(
                        'update', id, '1', 'commit_$id', 'committed-中文-😀')),
                'ZERO-DOCUMENT-WRITE-UNKNOWN');
          });
        } on Object {
          if (cancelled) throw const NetworkMongoCommitFaultCancelled();
          rethrow;
        }
      });
      checks['mongo-commit-control'] = {'status': 'passed'};
    } on Object {
      checks['mongo-commit-control'] = {
        'status': cancelled ? 'cancelled' : 'failed'
      };
      rethrow;
    } finally {
      checks['write-commit-uncertainty']!.addAll({
        'transport': transport,
        'businessWriteRequests': attempts,
        'failureStage': 'server-write-concern',
        'operation': 'update',
        'expectedVersionBeforeWrite': '1',
        'automaticResend': false,
        'memoryFallback': false,
      });
    }
    await _check('write-commit-visible', () async {
      _requireCommittedDocument(
          await _call(child, transport, _document('read', id)));
    });
    checks['write-commit-visible']!.addAll({
      'sameProcessPid': child.process.process.pid,
      'explicitNewReadRequests': 1,
      'observedVersion': '2',
      'unknownWriteObserved': 'committed',
    });
    _committedDocumentId = id;
  }

  void _requireCommittedDocument(String response) {
    _ok(response, version: '2');
    final decoded = jsonDecode(response) as Map;
    require(
        (decoded['result'] as Map)['document'] is Map &&
            ((decoded['result'] as Map)['document'] as Map)['text'] ==
                'committed-中文-😀',
        'committed unknown write document differs');
  }

  Future<void> _userBusiness(_NetworkChild child) async {
    final check = settings.userCheck;
    if (check == null) {
      checks['user-business-check'] = {
        'status': 'not-executed',
        'reason': 'userCheck not requested'
      };
      return;
    }
    final transport = profile.transports.first;
    var attempts = 0;
    try {
      await _check('user-business-check', () async {
        // 仅选中顺序的首个传输一次；用户规则可能写入数据，不能跨传输重放。
        attempts++;
        final response = await _call(child, transport, check.request);
        if (_secrets
            .where((secret) => secret.isNotEmpty)
            .any(response.contains)) {
          checks['no-secret-output'] = {'status': 'failed'};
          throw const NetworkAcceptanceFailure(
              'credential appeared in user business response');
        }
        require(response == check.expectedResponse,
            'user business response differs from explicit expectation');
      });
    } finally {
      checks['user-business-check']!.addAll({
        'transport': transport,
        'requestAttempts': attempts,
        'automaticResend': false
      });
    }
  }

  Future<T> _wire<T>(_NetworkChild child, String transport,
      Future<T> Function(NetworkBusinessWire) action) async {
    if (cancelled || _closing)
      throw const NetworkAcceptanceFailure('cancelled');
    final wire = NetworkBusinessWire(settings.timeout);
    _wires.add(wire);
    try {
      await wire.connect(transport, child.ports[transport]!);
      return await action(wire);
    } finally {
      await wire.close();
      _wires.remove(wire);
    }
  }

  Future<String> _call(_NetworkChild child, String transport, String text) =>
      _wire(child, transport,
          (wire) => wire.request(text, requestId: _requestId++));

  String _document(String operation, String id,
          [String? version, String? operationId, String text = '中文-😀']) =>
      jsonEncode({
        'operation': operation,
        'domain': 'documents',
        'id': id,
        if (operation != 'read') ...{
          'expectedVersion': version,
          'operationId': operationId,
          if (operation != 'delete') 'document': {'text': text}
        }
      });

  void _ok(String response, {required String version, bool deleted = false}) {
    final value = jsonDecode(response);
    require(
        value is Map &&
            value['ok'] == true &&
            value['result'] is Map &&
            value['result']['version'] == version &&
            value['result']['deleted'] == deleted,
        'document success/version/tombstone differs');
  }

  void _error(String response, String code) {
    final value = jsonDecode(response);
    require(value is Map && value['ok'] == false && value['errorCode'] == code,
        'document error code differs');
  }

  Future<(int, String)> _httpRequest(
      int port, String route, String? token) async {
    final client = HttpClient()..connectionTimeout = settings.timeout;
    _http.add(client);
    try {
      final request =
          await client.getUrl(Uri.parse('http://127.0.0.1:$port$route'));
      if (token != null) request.headers.set('Authorization', 'Bearer $token');
      final response = await request.close();
      final bytes = await response.fold<List<int>>([], (all, part) {
        require(all.length + part.length <= 1024 * 1024,
            'monitor response exceeds budget');
        return all..addAll(part);
      });
      return (response.statusCode, utf8.decode(bytes));
    } finally {
      client.close(force: true);
      _http.remove(client);
    }
  }

  Future<void> _monitor(_NetworkChild child) async {
    final port = child.monitorPort!;
    require(port > 0 && port < 65536, 'invalid monitor port');
    await _check('monitor-authentication', () async {
      for (final route in ['/metrics', '/health', '/ready']) {
        for (final token in [null, 'invalid-canary']) {
          require((await _httpRequest(port, route, token)).$1 == 401,
              'monitor did not reject unauthorized request');
        }
      }
    });
    await _check('monitor-ready-metrics', () async {
      final deadline = DateTime.now().add(settings.timeout);
      while (true) {
        final status = (await _httpRequest(port, '/ready', child.token)).$1;
        if (status == 200) break;
        require(status == 503, 'unexpected monitor ready status');
        if (DateTime.now().isAfter(deadline))
          throw TimeoutException('JVM sample not fresh');
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      final (status, metrics) =
          await _httpRequest(port, '/metrics', child.token);
      require(
          status == 200 &&
              metrics.contains('zero_monitor_ready 1.0') &&
              metrics.contains('zero_jvm_memory_used_bytes'),
          'fresh JVM metrics missing');
      require((await _httpRequest(port, '/health', child.token)).$1 == 200,
          'monitor health failed');
    });
  }

  Future<void> _naturalClose(_NetworkChild child) async {
    await child.process.process.stdin.close();
    final code = await child.process.exitCode.timeout(settings.timeout);
    child.record['exitCode'] = code;
    child.record['naturalExit'] = true;
    require(code == 0, 'nonzero natural exit');
  }

  Future<void> _portsReleased(_NetworkChild child) async {
    for (final port in [
      ...child.ports.values,
      if (child.monitorPort != null) child.monitorPort!
    ]) {
      if (port <= 0) continue;
      final listener = await ServerSocket.bind(
          InternetAddress.loopbackIPv4, port,
          shared: false);
      await listener.close();
    }
  }

  Future<void> _refused(String label, List<String> args,
      {Map<String, String>? providerEnvironment,
      bool monitorToken = true}) async {
    final child = await _start(label, args,
        providerEnvironment: providerEnvironment, monitorToken: monitorToken);
    await child.process.process.stdin.close();
    child.record['exitCode'] =
        await child.process.exitCode.timeout(settings.timeout);
    require(child.record['exitCode'] != 0,
        'invalid configuration exited successfully');
    require(
        !child.process.stdoutLines.any((line) =>
            line.startsWith('BUSINESS_READY ') ||
            line.startsWith('MONITOR_LISTEN ')),
        'invalid configuration exposed a ready listener');
  }

  String _redact(String text) {
    var safe = text;
    final values = _redactions.where((v) => v.isNotEmpty).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final value in values) {
      safe = safe.replaceAll(value, '[REDACTED]');
    }
    return safe.replaceAll(
        RegExp(r'(?:mongodb(?:\+srv)?://|jdbc:postgresql:)[^\s]+'),
        '[REDACTED-URI]');
  }

  Future<void> _cleanup(_NetworkChild child) async {
    try {
      child.record['exitCode'] ??=
          await child.process.stop().timeout(const Duration(seconds: 10));
      child.record['cleanup'] = 'stopped';
      final raw = [...child.process.stdoutLines, ...child.process.stderrLines]
          .join('\n');
      if (_secrets.where((s) => s.isNotEmpty).any(raw.contains)) {
        checks['no-secret-output'] = {'status': 'failed'};
        error = 'credential appeared in raw child output';
      }
      if (utf8.encode(raw).length > 1024 * 1024) {
        _cleanupFailures.add('child output exceeded 1MiB evidence budget');
        child.record['outputTruncated'] = true;
      }
      final safe = _redact(raw);
      await File(path.join(evidence.path, child.record['log'] as String))
          .writeAsString(safe.length > 1024 * 1024
              ? safe.substring(0, 1024 * 1024)
              : safe);
    } on Object {
      child.record['cleanup'] = 'failed';
      _cleanupFailures
          .add('child cleanup/logging failed; inspect recorded PID');
    } finally {
      try {
        await child.process.dispose();
      } on Object {
        _cleanupFailures.add('child output cleanup failed');
      }
    }
  }

  Future<void> _report(bool passed) async {
    final status = _cleanupFailures.isNotEmpty || _safetyFailed
        ? 'failed'
        : cancelled
            ? 'cancelled'
            : passed
                ? 'passed'
                : 'failed';
    await File(path.join(evidence.path, 'report.json'))
        .writeAsString(const JsonEncoder.withIndent('  ').convert({
      'schema': 'zero.prototype.network-acceptance',
      'schemaVersion': '1.0.0',
      'recordedAtUtc': DateTime.now().toUtc().toIso8601String(),
      'profile': _resolved ? profile.id : null,
      'status': status,
      'workingDirectory': root,
      'timedOut': timedOut,
      'error': error,
      'source': source,
      'checks': checks,
      'commands': commands,
      'cleanupFailures': _cleanupFailures,
      'fault': _fault?.report,
      'mongoCommitFault': _commitFault?.report,
      'selected': _resolved
          ? {
              'transports': profile.transports,
              'config': profile.config,
              'monitor': profile.monitor,
              'provider': profile.provider
            }
          : null,
      'preconditions': {
        'build': 'not-executed; build using generated README first',
        'quality':
            'not-executed; matching Java quality/contract evidence required separately',
        'mavenMode': 'not-executed',
        'mavenCache': 'not-assessed',
        'environmentFileReference': settings.environmentFile,
        'injectedEnvironmentKeys': _environment.keys.toList()..sort(),
        'credentials':
            'explicit selected provider file; fresh per-child monitor token; parent ZERO_/Java options removed',
        'externalServices': settings.mongoCommitFault != null
            ? 'explicit exact owned Mongo failpoint only; never start/stop/delete'
            : settings.fault == null
                ? 'not-started-or-stopped-by-this-command'
                : 'explicit exact owned container pause/unpause only; never start/stop/delete',
        'scope':
            'generated or explicitly verified user main; same profile/protocol; diagnostic handler only; JVM ready is not provider health'
      },
      'notCovered': [
        'user-specific factory wiring/behavior beyond explicit userCheck and regeneration',
        'startup rollback/factory failure',
        'inflight cancellation/backpressure/drain',
        if (settings.fault == null) 'external provider outage',
        'provider authentication failure',
        if (checks['write-commit-uncertainty']!['status'] != 'passed')
          'commit-stage unknown result not verified',
        'monitor/CSV schema portability',
        'capacity/GC/production SLO'
      ],
      'limits': [
        'invalid inputs before safe evidence path return2 without writes',
        'hard OS termination cannot guarantee report or child cleanup',
        'forced cancellation is not graceful Java shutdown evidence'
      ],
    }));
  }
}

class _NetworkChild {
  final ManagedProcess process;
  final Map<String, Object?> record;
  final String? token;
  final ports = <String, int>{};
  int? monitorPort;
  _NetworkChild(this.process, this.record, this.token);
}
