import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'network_acceptance_config.dart';
import 'network_acceptance_docker_fault.dart';

class NetworkMongoCommitFaultFailure extends NetworkAcceptanceFailure {
  const NetworkMongoCommitFaultFailure(super.message);
}

class NetworkMongoCommitFaultCancelled extends NetworkMongoCommitFaultFailure {
  const NetworkMongoCommitFaultCancelled()
      : super('Mongo commit fault cancelled');
}

class NetworkMongoCommitFaultSecretFailure
    extends NetworkMongoCommitFaultFailure {
  const NetworkMongoCommitFaultSecretFailure()
      : super('credential appeared in raw Mongo control output');
}

class NetworkMongoCommitFaultRecoveryFailure
    extends NetworkMongoCommitFaultFailure {
  final Object? actionFailure;
  final Object recoveryFailure;
  const NetworkMongoCommitFaultRecoveryFailure(
      this.actionFailure, this.recoveryFailure)
      : super('Mongo commit failpoint restoration was not fully confirmed');
}

/// 显式隔离Mongo的确认失败专项。固定命令/脚本、唯一appName、一次update；无任意脚本入口。
/// 公开方法必须完整await；取消/超时不能跳过finally，也不能证明控制命令未执行。
class NetworkMongoCommitFault {
  final NetworkDockerFaultTarget target;
  final String adminEnvironmentFile;
  final String projectDirectory;
  final String workingDirectory;
  final Duration timeout;
  final IoProcessAdapter adapter;
  late final NetworkDockerPauseFault _identity;
  final String applicationName =
      'zero-acceptance-${List.generate(24, (_) => Random.secure().nextInt(16).toRadixString(16)).join()}';
  final _cancellation = Completer<void>();
  final _commands = <Map<String, Object?>>[];
  final _secrets = <String>{};
  String? _endpoint;
  String? _adminUri;
  String? _adminFileSha256;
  String _phase = 'not-executed';
  String _armOutcome = 'not-executed';
  String _actionStatus = 'not-executed';
  String _recoveryStatus = 'not-required';
  bool? _restored;
  bool? _observedOff;
  bool _busy = false;
  bool _secretOutput = false;
  int? _initialCount;
  int? _finalCount;

  NetworkMongoCommitFault({
    required this.target,
    required String adminEnvironmentFile,
    required String projectDirectory,
    required String workingDirectory,
    required this.timeout,
    this.adapter = const IoProcessAdapter(),
  })  : adminEnvironmentFile = absoluteNetworkPath(adminEnvironmentFile),
        projectDirectory = absoluteNetworkPath(projectDirectory),
        workingDirectory = absoluteNetworkPath(workingDirectory) {
    if (timeout <= Duration.zero || timeout > const Duration(minutes: 5)) {
      throw const NetworkMongoCommitFaultFailure(
          'bounded control timeout required');
    }
    _identity = NetworkDockerPauseFault(
        target: target,
        workingDirectory: this.workingDirectory,
        timeout: timeout,
        adapter: adapter);
  }

  bool get cancelled => _cancellation.isCompleted;
  bool get secretOutput => _secretOutput;
  List<Map<String, Object?>> get commands => List.unmodifiable([
        ..._identity.commands,
        ..._commands
            .map((command) => Map<String, Object?>.unmodifiable(command)),
      ]);
  Map<String, Object?> get report => Map.unmodifiable({
        'target': target.toJson(),
        'adminEnvironmentFileReference': adminEnvironmentFile,
        'adminEnvironmentFileSha256': _adminFileSha256,
        'applicationName': applicationName,
        'phase': _phase,
        'armOutcome': _armOutcome,
        'actionStatus': _actionStatus,
        'cancelRequested': cancelled,
        'recoveryStatus': _recoveryStatus,
        'restored': _restored,
        'observedOff': _observedOff,
        'secretOutput': _secretOutput,
        'initialTimesEntered': _initialCount,
        'finalTimesEntered': _finalCount,
        'commands': commands,
      });

  void cancel() {
    if (!cancelled) _cancellation.complete();
    _identity.cancel();
  }

  /// 初始无活跃failpoint、精确本机容器及独立受保护admin文件，均是必须前置。
  Future<void> validate() async {
    if (_busy)
      throw const NetworkMongoCommitFaultFailure(
          'Mongo commit fault already active');
    _busy = true;
    try {
      await _validate();
    } finally {
      _busy = false;
    }
  }

  Future<void> _validate() async {
    _checkCancelled();
    _phase = 'validating';
    try {
      await _loadAdmin();
      _endpoint = await _identity.validateLocalEndpoint();
      final state = await _control('inspect');
      if (!state.off) {
        throw const NetworkMongoCommitFaultFailure(
            'existing active Mongo failpoint refused');
      }
      _checkCancelled();
      _phase = 'validated';
    } on Object {
      _phase = cancelled ? 'cancelled' : 'failed';
      rethrow;
    }
  }

  /// 只为本轮进程追加唯一appName；拒绝覆盖调用者既有appName，不写原配置文件。
  String withApplicationName(String uri) {
    final parsed = Uri.tryParse(uri);
    if (parsed == null ||
        parsed.scheme != 'mongodb' ||
        parsed.hasFragment ||
        parsed.queryParametersAll.keys
            .any((key) => key.toLowerCase() == 'appname')) {
      throw const NetworkMongoCommitFaultFailure(
          'Mongo commit fault requires URI without appName');
    }
    return '$uri${uri.contains('?') ? '&' : '?'}appName=$applicationName';
  }

  /// 只提供拒绝判断，特权凭据永不交给业务进程或调用方。
  void validateUserCheck(NetworkUserBusinessCheck check) {
    if (_adminUri == null) {
      throw const NetworkMongoCommitFaultFailure(
          'Mongo admin credentials have not been validated');
    }
    check.validate(secrets: _secrets);
  }

  Future<T> withWriteConcernError<T>(Future<T> Function() action) async {
    if (_busy)
      throw const NetworkMongoCommitFaultFailure(
          'Mongo commit fault already active');
    _busy = true;
    _restored = null;
    _observedOff = null;
    _initialCount = null;
    _finalCount = null;
    _armOutcome = 'not-executed';
    _actionStatus = 'not-executed';
    _recoveryStatus = 'not-required';
    var mayHaveArmed = false;
    Object? failure;
    StackTrace? trace;
    Object? recoveryFailure;
    late T value;
    try {
      await _validate();
      _checkCancelled();
      _phase = 'arming';
      // 在发出控制前标为未知；CLI异常/超时不证明服务端没有开启。
      mayHaveArmed = true;
      _armOutcome = 'unknown';
      final armed = await _control('arm');
      if (!armed.owned || armed.off) {
        throw const NetworkMongoCommitFaultFailure(
            'precise Mongo failpoint arm was not confirmed');
      }
      _initialCount = armed.count;
      _armOutcome = 'confirmed';
      _checkCancelled();
      _phase = 'action';
      _actionStatus = 'running';
      value = await Future.any<T>([
        Future<T>.sync(action),
        _cancellation.future
            .then<T>((_) => throw const NetworkMongoCommitFaultCancelled()),
      ]).timeout(timeout);
      final observed = await _control('inspect');
      _finalCount = observed.count;
      if (!observed.owned || observed.count != _initialCount! + 1) {
        throw const NetworkMongoCommitFaultFailure(
            'Mongo failpoint did not enter exactly once');
      }
      _actionStatus = 'passed';
    } catch (error, stack) {
      failure = error;
      trace = stack;
      if (_actionStatus == 'running') {
        _actionStatus = error is NetworkMongoCommitFaultCancelled
            ? 'cancelled'
            : error is TimeoutException
                ? 'timed-out'
                : 'failed';
      }
    } finally {
      if (mayHaveArmed) {
        _phase = 'restoring';
        try {
          final restored = await _control('restore', recovery: true);
          _observedOff = restored.off;
          _restored = restored.off && _armOutcome == 'confirmed';
          _finalCount = restored.count;
          _recoveryStatus = _restored == true
              ? 'confirmed-off'
              : restored.off
                  ? 'observed-off; arm-control-unconfirmed'
                  : 'not-confirmed-off';
          if (!restored.off) {
            throw const NetworkMongoCommitFaultFailure(
                'Mongo failpoint remains active');
          }
          if (_armOutcome != 'confirmed') {
            throw const NetworkMongoCommitFaultFailure(
                'Mongo arm control outcome remains unconfirmed');
          }
        } catch (error) {
          recoveryFailure = error;
          _restored = false;
          _recoveryStatus =
              'unconfirmed; inspect explicit target before resuming';
        }
      }
      _busy = false;
    }
    if (recoveryFailure != null) {
      _phase = 'recovery-failed';
      throw NetworkMongoCommitFaultRecoveryFailure(failure, recoveryFailure);
    }
    if (_secretOutput) {
      _phase = 'failed';
      throw const NetworkMongoCommitFaultSecretFailure();
    }
    if (failure != null) {
      _phase =
          failure is NetworkMongoCommitFaultCancelled ? 'cancelled' : 'failed';
      Error.throwWithStackTrace(failure, trace!);
    }
    _phase = cancelled ? 'cancelled' : 'completed';
    if (cancelled) throw const NetworkMongoCommitFaultCancelled();
    return value;
  }

  Future<void> _loadAdmin() async {
    final file = await File(adminEnvironmentFile).resolveSymbolicLinks();
    if (networkPathsOverlap(projectDirectory, file) ||
        networkPathsOverlap(workingDirectory, file)) {
      throw const NetworkMongoCommitFaultFailure(
          'Mongo admin file must remain outside project and evidence');
    }
    final bytes = await readNetworkBytes(file, 65536);
    final values = parseNetworkEnvironment(
        utf8.decode(bytes).replaceFirst(RegExp('^\uFEFF'), ''),
        const {'ZERO_MONGO_ADMIN_URI'});
    final value = values['ZERO_MONGO_ADMIN_URI'];
    final uri = value == null ? null : Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'mongodb' ||
        !const {'localhost', '127.0.0.1'}.contains(uri.host.toLowerCase()) ||
        (uri.hasPort && uri.port != 27017) ||
        uri.hasFragment ||
        !uri.userInfo.contains(':') ||
        uri.userInfo.split(':').last.isEmpty) {
      throw const NetworkMongoCommitFaultFailure(
          'Mongo admin URI requires authenticated container loopback:27017');
    }
    final reserved = {
      'appname',
      'connecttimeoutms',
      'serverselectiontimeoutms',
      'sockettimeoutms',
      'retryreads',
      'retrywrites'
    };
    if (uri.queryParametersAll.keys
        .any((key) => reserved.contains(key.toLowerCase()))) {
      throw const NetworkMongoCommitFaultFailure(
          'Mongo admin control URI options must be owned by this command');
    }
    final milliseconds = min(2000, timeout.inMilliseconds);
    _adminUri =
        '$value${value!.contains('?') ? '&' : '?'}appName=$applicationName-control'
        '&connectTimeoutMS=$milliseconds&serverSelectionTimeoutMS=$milliseconds'
        '&socketTimeoutMS=$milliseconds&retryReads=false&retryWrites=false';
    _secrets.addAll([
      value,
      _adminUri!,
      uri.userInfo.split(':').last,
      Uri.decodeComponent(uri.userInfo.split(':').last)
    ]);
    _adminFileSha256 = sha256.convert(bytes).toString();
  }

  Future<_MongoControlState> _control(String operation,
      {bool recovery = false}) async {
    if (!recovery) _checkCancelled();
    final targetState = await _identity.inspectValidatedTarget();
    if (targetState['running'] != true || targetState['paused'] != false) {
      throw const NetworkMongoCommitFaultFailure(
          'Mongo commit target is not running and unpaused');
    }
    final arguments = [
      '--host',
      _endpoint!,
      'exec',
      '-i',
      target.containerId,
      'timeout',
      '--signal=TERM',
      '--kill-after=1s',
      '${max(1, min(10, timeout.inSeconds))}s',
      'mongosh',
      '--nodb',
      '--norc',
      '--quiet',
      '--file',
      '/dev/stdin'
    ];
    final record = <String, Object?>{
      'role': 'mongo-commit-control',
      'operation': operation,
      'command': ['docker', ...arguments],
      'workingDirectory': workingDirectory,
      'stdin': 'not-recorded; fixed script contains privileged material',
      'output': 'not-recorded; raw output scanned before fixed diagnostic',
      'exitCode': null,
      'timedOut': false,
      'outcome': 'unknown'
    };
    _commands.add(record);
    final lines = await _executeControl(arguments, record, operation);
    final markers = lines.where((line) => line.startsWith(_marker)).toList();
    if (markers.length != 1) {
      throw const NetworkMongoCommitFaultFailure(
          'invalid Mongo control response');
    }
    final state =
        _MongoControlState.parse(markers.single.substring(_marker.length));
    record['outcome'] = 'confirmed';
    return state;
  }

  Future<List<String>> _executeControl(List<String> arguments,
      Map<String, Object?> record, String operation) async {
    ManagedProcess? child;
    var abandoned = false;
    Object? failure;
    StackTrace? trace;
    try {
      final environment =
          networkChildEnvironment(Platform.environment, const {})
            ..removeWhere((key, _) => const {'DOCKER_CONTEXT', 'DOCKER_HOST'}
                .contains(key.toUpperCase()));
      final starting = adapter
          .start('docker', arguments,
              workingDirectory: workingDirectory,
              environment: environment,
              includeParentEnvironment: false)
          .then((process) async {
        record['pid'] = process.process.pid;
        if (abandoned) {
          try {
            await process.stop().timeout(const Duration(seconds: 10));
          } finally {
            await process.dispose();
          }
          throw const NetworkMongoCommitFaultFailure(
              'late Mongo control process cleaned up');
        }
        return process;
      });
      // 一个晚到的Process.start不能在超时后取得带凭据stdin或开启failpoint。
      unawaited(starting.then<void>((_) {}, onError: (Object _) {}));
      child = await starting.timeout(timeout);
      child.process.stdin.write(_script(operation));
      await child.process.stdin.close().timeout(timeout);
      record['exitCode'] = await child.exitCode.timeout(timeout);
      if (record['exitCode'] == 124) {
        record['timedOut'] = true;
        throw TimeoutException(
            'Mongo control reached its container process budget');
      }
      if (record['exitCode'] != 0) {
        throw _controlFailure(child.stdoutLines);
      }
    } catch (error, stack) {
      abandoned = true;
      failure = error;
      trace = stack;
      if (error is TimeoutException) record['timedOut'] = true;
    } finally {
      if (child != null) {
        try {
          record['exitCode'] ??=
              await child.stop().timeout(const Duration(seconds: 10));
          final raw = [...child.stdoutLines, ...child.stderrLines].join('\n');
          if (_secrets.where((secret) => secret.isNotEmpty).any(raw.contains)) {
            _secretOutput = true;
            failure = const NetworkMongoCommitFaultSecretFailure();
            trace = StackTrace.current;
          } else if (utf8.encode(raw).length > 65536) {
            failure = const NetworkMongoCommitFaultFailure(
                'Mongo control output exceeded byte budget');
            trace = StackTrace.current;
          }
        } catch (error, stack) {
          failure = const NetworkMongoCommitFaultFailure(
              'Mongo control process cleanup/output was not confirmed');
          trace = stack;
        } finally {
          await child.dispose();
        }
      }
    }
    if (failure != null) {
      if (failure is TimeoutException ||
          failure is NetworkMongoCommitFaultFailure) {
        Error.throwWithStackTrace(failure, trace!);
      }
      throw const NetworkMongoCommitFaultFailure(
          'Mongo control execution was not confirmed');
    }
    return child!.stdoutLines;
  }

  static const _marker = 'ZERO_MONGO_COMMIT_CONTROL ';
  static NetworkMongoCommitFaultFailure _controlFailure(List<String> lines) {
    const marker = 'ZERO_MONGO_COMMIT_CONTROL_FAILED ';
    const reasons = {
      'CONTROL_FAILED',
      'EXISTING_FAILPOINT',
      'ARM_NOT_CONFIRMED',
      'FOREIGN_FAILPOINT',
      'RESTORE_NOT_CONFIRMED',
      'INVALID_OPERATION',
      'CLIENT_OR_SERVER_FAILURE'
    };
    for (final line in lines.where((line) => line.startsWith(marker))) {
      try {
        final value = jsonDecode(line.substring(marker.length));
        if (value is Map && reasons.contains(value['reason'])) {
          final code = value['serverCode'];
          final suffix = code is int && code >= 0 && code <= 1000000
              ? '; serverCode=$code'
              : '';
          return NetworkMongoCommitFaultFailure(
              'Mongo control command failed (${value['reason']}$suffix)');
        }
      } on FormatException {/* 原始行不写入诊断。 */}
    }
    return const NetworkMongoCommitFaultFailure('Mongo control command failed');
  }

  String _script(String operation) => '''
// Fixed isolated acceptance operation; never printed or accepted from settings.
(async () => {
const operation = ${jsonEncode(operation)};
const expectedApp = ${jsonEncode(applicationName)};
const expectedData = {failCommands: ["update"], appName: expectedApp,
  writeConcernError: {code: 64, errmsg: "ZERO_ACCEPTANCE_WC_UNKNOWN"}};
function exactKeys(value, names) {
  return value && typeof value === "object" &&
    Object.keys(value).sort().join(",") === names.sort().join(",");
}
function owned(data) {
  return exactKeys(data, ["failCommands", "appName", "writeConcernError"]) &&
    data.appName === expectedApp && Array.isArray(data.failCommands) &&
    data.failCommands.length === 1 && data.failCommands[0] === "update" &&
    exactKeys(data.writeConcernError, ["code", "errmsg"]) &&
    Number(data.writeConcernError.code) === 64 &&
    data.writeConcernError.errmsg === "ZERO_ACCEPTANCE_WC_UNKNOWN";
}
try {
  const connection = await new Mongo(${jsonEncode(_adminUri)});
  const admin = connection.getDB("admin");
  async function state() {
    const result = await admin.runCommand({getParameter: 1, "failpoint.failCommand": 1});
    if (result.ok !== 1) throw new Error("CONTROL_FAILED");
    const point = result["failpoint.failCommand"];
    if (!point || !Number.isSafeInteger(Number(point.mode)) ||
        !Number.isSafeInteger(Number(point.timesEntered))) throw new Error("CONTROL_FAILED");
    return {off: Number(point.mode) === 0, owned: owned(point.data),
      count: Number(point.timesEntered)};
  }
  let current = await state();
  if (operation === "arm") {
    if (!current.off) throw new Error("EXISTING_FAILPOINT");
    const result = await admin.runCommand({configureFailPoint: "failCommand", mode: {times: 1},
      data: expectedData});
    if (result.ok !== 1) throw new Error("CONTROL_FAILED");
    current = await state();
    if (current.off || !current.owned) throw new Error("ARM_NOT_CONFIRMED");
  } else if (operation === "restore") {
    if (!current.off) {
      if (!current.owned) throw new Error("FOREIGN_FAILPOINT");
      const result = await admin.runCommand({configureFailPoint: "failCommand", mode: "off"});
      if (result.ok !== 1) throw new Error("CONTROL_FAILED");
      current = await state();
    }
    if (!current.off) throw new Error("RESTORE_NOT_CONFIRMED");
  } else if (operation !== "inspect") { throw new Error("INVALID_OPERATION"); }
  print("$_marker" + JSON.stringify(current));
} catch (failure) {
  const reasons = ["CONTROL_FAILED", "EXISTING_FAILPOINT", "ARM_NOT_CONFIRMED",
    "FOREIGN_FAILPOINT", "RESTORE_NOT_CONFIRMED", "INVALID_OPERATION"];
  print("ZERO_MONGO_COMMIT_CONTROL_FAILED " + JSON.stringify({
    reason: reasons.includes(failure.message) ? failure.message : "CLIENT_OR_SERVER_FAILURE",
    serverCode: Number.isSafeInteger(failure.code) ? failure.code : null}));
  quit(1);
}
})().catch(() => {print("ZERO_MONGO_COMMIT_CONTROL_FAILED"); quit(1);});
''';

  void _checkCancelled() {
    if (cancelled) throw const NetworkMongoCommitFaultCancelled();
  }
}

class _MongoControlState {
  final bool off;
  final bool owned;
  final int count;
  const _MongoControlState(this.off, this.owned, this.count);
  static _MongoControlState parse(String raw) {
    Object? value;
    try {
      value = jsonDecode(raw);
    } on FormatException {
      throw const NetworkMongoCommitFaultFailure(
          'invalid Mongo control response');
    }
    if (value is! Map ||
        value.length != 3 ||
        value['off'] is! bool ||
        value['owned'] is! bool ||
        value['count'] is! int ||
        (value['count'] as int) < 0 ||
        (value['count'] as int) > 9007199254740991) {
      throw const NetworkMongoCommitFaultFailure(
          'invalid Mongo control response');
    }
    return _MongoControlState(
        value['off'] as bool, value['owned'] as bool, value['count'] as int);
  }
}
