import 'dart:async';
import 'dart:convert';

import 'package:path/path.dart' as path;
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 显式隔离故障目标；不接受任意命令、短ID或未声明字段。
class NetworkDockerFaultTarget {
  final String context;
  final String containerId;
  final String composeProject;
  final String composeService;

  const NetworkDockerFaultTarget._(
      this.context, this.containerId, this.composeProject, this.composeService);

  factory NetworkDockerFaultTarget.fromJson(Object? value) {
    const keys = {'context', 'containerId', 'composeProject', 'composeService'};
    if (value is! Map ||
        value.keys.toSet().difference(keys).isNotEmpty ||
        !value.keys.toSet().containsAll(keys) ||
        value.values.any((v) => v is! String) ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(value['containerId'] as String) ||
        value.values.any((v) => !RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$')
            .hasMatch(v as String))) {
      throw const FormatException('explicit Docker fault identity required');
    }
    return NetworkDockerFaultTarget._(
        value['context'] as String,
        value['containerId'] as String,
        value['composeProject'] as String,
        value['composeService'] as String);
  }

  Map<String, Object?> toJson() => Map.unmodifiable({
        'context': context,
        'containerId': containerId,
        'composeProject': composeProject,
        'composeService': composeService,
      });
}

/// 安全诊断不包含Docker输出、inspect正文或连接环境。
class NetworkDockerFaultFailure implements Exception {
  final String message;
  const NetworkDockerFaultFailure(this.message);
  @override
  String toString() => 'NetworkDockerFaultFailure: $message';
}

class NetworkDockerFaultCancelled extends NetworkDockerFaultFailure {
  const NetworkDockerFaultCancelled() : super('Docker fault cancelled');
}

/// 同时保留原动作与恢复错误，但字符串/报告不会展开其可能敏感的原文。
class NetworkDockerFaultRecoveryFailure extends NetworkDockerFaultFailure {
  final Object? actionFailure;
  final Object recoveryFailure;
  const NetworkDockerFaultRecoveryFailure(
      this.actionFailure, this.recoveryFailure)
      : super('Docker fault recovery could not be fully confirmed');
}

class _IdentityFailure extends NetworkDockerFaultFailure {
  const _IdentityFailure() : super('Docker fault container identity mismatch');
}

/// 只暂停并恢复先前核验的精确容器；不启动、停止、删除容器或修改context。
///
/// 控制命令钉住已核验的本机endpoint，进程级清除覆盖该endpoint的Docker环境值。
/// cancel/timeout只结束动作观察，原IO可能仍完成；finally恢复不受取消打断。
/// 调用方须等待withPaused结束后再写报告/清理自己的业务进程，不可外层race离开。
class NetworkDockerPauseFault {
  final NetworkDockerFaultTarget target;
  final String workingDirectory;
  final Duration timeout;
  final IoProcessAdapter adapter;
  final List<Map<String, Object?>> _commands = [];
  final Completer<void> _cancellation = Completer<void>();
  String? _endpoint;
  bool _busy = false;
  bool _cancelled = false;
  String _phase = 'not-executed';
  String _pauseOutcome = 'not-executed';
  String _actionStatus = 'not-executed';
  String _recoveryStatus = 'not-required';
  bool? _restored;
  Map<String, bool>? _initialState;
  Map<String, bool>? _finalState;

  NetworkDockerPauseFault({
    required this.target,
    required String workingDirectory,
    required this.timeout,
    this.adapter = const IoProcessAdapter(),
  }) : workingDirectory = path.normalize(workingDirectory) {
    if (!path.isAbsolute(workingDirectory) ||
        workingDirectory.contains(RegExp(r'[\r\n\x00]')) ||
        timeout <= Duration.zero ||
        timeout > const Duration(minutes: 5)) {
      throw const FormatException(
          'absolute working directory and bounded timeout required');
    }
  }

  /// 不含任何stdout/stderr；列表和各记录均为不可变快照。
  List<Map<String, Object?>> get commands => List.unmodifiable(
      _commands.map((record) => Map<String, Object?>.unmodifiable(record)));

  Map<String, Object?> get report => Map.unmodifiable({
        'target': target.toJson(),
        'phase': _phase,
        'cancelRequested': _cancelled,
        'pauseOutcome': _pauseOutcome,
        'actionStatus': _actionStatus,
        'recoveryStatus': _recoveryStatus,
        'restored': _restored,
        if (_initialState != null)
          'initialState': Map.unmodifiable(_initialState!),
        if (_finalState != null) 'finalState': Map.unmodifiable(_finalState!),
        'commands': commands,
      });

  /// 同步信号；不并发操作Docker，不取消/跳过后续finally恢复。
  void cancel() {
    _cancelled = true;
    if (!_cancellation.isCompleted) _cancellation.complete();
  }

  /// 可提前进行只读前置；withPaused仍重新验证初始状态。
  Future<void> validate() async {
    if (_busy)
      throw const NetworkDockerFaultFailure('Docker fault already active');
    _initialState = null;
    try {
      await _validate();
    } catch (error) {
      _phase = error is NetworkDockerFaultCancelled ? 'cancelled' : 'failed';
      rethrow;
    }
  }

  /// 只读核验后返回钉住的本机endpoint，供同一显式目标的其他专属验收复用。
  Future<String> validateLocalEndpoint() async {
    await validate();
    return _endpoint!;
  }

  /// 只读复核已验证endpoint上的精确身份；不重新解析context，不改变容器状态。
  /// 最终恢复允许在取消后调用，但仍完整核验ID/labels。
  Future<Map<String, bool>> inspectValidatedTarget() async {
    if (_endpoint == null) {
      throw const NetworkDockerFaultFailure('Docker target is not validated');
    }
    return Map.unmodifiable(await _inspect());
  }

  Future<void> _validate() async {
    _checkCancelled();
    _phase = 'validating';
    final raw = await _docker(
        ['--context', target.context], ['context', 'inspect', target.context]);
    final Object? decoded = _json(raw);
    if (decoded is! List || decoded.length != 1 || decoded.single is! Map) {
      throw const NetworkDockerFaultFailure('invalid Docker context response');
    }
    final context = decoded.single as Map;
    final endpoints = context['Endpoints'];
    final docker = endpoints is Map ? endpoints['docker'] : null;
    final endpoint = docker is Map ? docker['Host'] : null;
    if (context['Name'] != target.context ||
        endpoint is! String ||
        !_local(endpoint)) {
      throw const NetworkDockerFaultFailure(
          'Docker fault requires a local endpoint');
    }
    _endpoint = endpoint;
    final state = await _inspect();
    _initialState = state;
    if (state['running'] != true || state['paused'] != false) {
      throw const NetworkDockerFaultFailure(
          'Docker fault requires running unpaused target');
    }
    _checkCancelled();
    _phase = 'validated';
  }

  /// action仅在确认暂停后调用一次；失败、超时、取消和未知控制结果均先恢复再返回。
  Future<T> withPaused<T>(Future<T> Function() action,
      {Duration? actionTimeout}) async {
    if (_busy)
      throw const NetworkDockerFaultFailure('Docker fault already active');
    final budget = actionTimeout ?? timeout;
    if (budget <= Duration.zero || budget > timeout) {
      throw const FormatException(
          'action timeout must fit the configured budget');
    }
    _busy = true;
    _pauseOutcome = 'not-executed';
    _actionStatus = 'not-executed';
    _recoveryStatus = 'not-required';
    _restored = null;
    _initialState = null;
    _finalState = null;
    var mayHavePaused = false;
    Object? failure;
    StackTrace? failureTrace;
    Object? recoveryFailure;
    late T value;
    try {
      await _validate();
      _checkCancelled();
      _phase = 'pausing';
      // 在发出命令前标记：CLI超时/异常不证明daemon没有执行pause。
      mayHavePaused = true;
      _pauseOutcome = 'unknown';
      await _control('pause');
      final state = await _inspect();
      if (state['running'] != true || state['paused'] != true) {
        throw const NetworkDockerFaultFailure('Docker pause was not observed');
      }
      _pauseOutcome = 'confirmed';
      _checkCancelled();
      _phase = 'action';
      _actionStatus = 'running';
      value = await Future.any<T>([
        Future<T>.sync(action),
        _cancellation.future
            .then<T>((_) => throw const NetworkDockerFaultCancelled()),
      ]).timeout(budget);
      _actionStatus = 'passed';
    } catch (error, stack) {
      failure = error;
      failureTrace = stack;
      if (_actionStatus == 'running') {
        _actionStatus = error is NetworkDockerFaultCancelled
            ? 'cancelled'
            : error is TimeoutException
                ? 'timed-out'
                : 'failed';
      }
    } finally {
      if (mayHavePaused) {
        try {
          await _restore();
        } catch (error) {
          recoveryFailure = error;
        }
      }
      _busy = false;
    }
    if (recoveryFailure != null) {
      _phase = 'failed';
      throw NetworkDockerFaultRecoveryFailure(failure, recoveryFailure);
    }
    if (failure != null) {
      _phase = failure is NetworkDockerFaultCancelled ? 'cancelled' : 'failed';
      Error.throwWithStackTrace(failure, failureTrace!);
    }
    if (_cancelled) {
      _phase = 'cancelled';
      throw const NetworkDockerFaultCancelled();
    }
    _phase = 'completed';
    return value;
  }

  Future<void> _restore() async {
    _phase = 'restoring';
    _recoveryStatus = 'checking';
    _restored = false;
    Map<String, bool>? before;
    try {
      before = await _inspect();
    } on _IdentityFailure {
      _recoveryStatus = 'identity-mismatch';
      rethrow;
    } catch (_) {
      // 已知精确ID及本机endpoint；读状态失败仍须尝试恢复可能成功的pause。
      _recoveryStatus = 'state-unconfirmed';
    }
    if (before?['running'] == true && before?['paused'] == false) {
      _finalState = before;
      _restored = true;
      _recoveryStatus = 'observed-unpaused';
      return;
    }
    if (before?['running'] == false) {
      _finalState = before;
      _recoveryStatus = 'target-not-running';
      throw const NetworkDockerFaultFailure(
          'fault target is no longer running');
    }
    Object? controlFailure;
    try {
      await _control('unpause');
    } catch (error) {
      controlFailure = error;
    }
    try {
      _finalState = await _inspect();
      _restored =
          _finalState!['running'] == true && _finalState!['paused'] == false;
    } catch (_) {
      _recoveryStatus = 'state-unconfirmed';
      rethrow;
    }
    if (_restored != true) {
      _recoveryStatus = 'still-paused-or-stopped';
      throw const NetworkDockerFaultFailure(
          'Docker target restoration was not observed');
    }
    _recoveryStatus =
        controlFailure == null ? 'restored' : 'restored-control-unconfirmed';
    if (controlFailure != null) throw controlFailure;
  }

  Future<void> _control(String operation) async {
    await _docker(['--host', _endpoint!], [operation, target.containerId]);
  }

  Future<Map<String, bool>> _inspect() async {
    final decoded = _json(
        await _docker(['--host', _endpoint!], ['inspect', target.containerId]));
    if (decoded is! List || decoded.length != 1 || decoded.single is! Map) {
      throw const NetworkDockerFaultFailure('invalid Docker target response');
    }
    final info = decoded.single as Map;
    final config = info['Config'];
    final labels = config is Map ? config['Labels'] : null;
    if (info['Id'] != target.containerId ||
        labels is! Map ||
        labels['com.docker.compose.project'] != target.composeProject ||
        labels['com.docker.compose.service'] != target.composeService) {
      throw const _IdentityFailure();
    }
    final state = info['State'];
    if (state is! Map ||
        state['Running'] is! bool ||
        state['Paused'] is! bool) {
      throw const NetworkDockerFaultFailure('invalid Docker target state');
    }
    return {
      'running': state['Running'] as bool,
      'paused': state['Paused'] as bool
    };
  }

  Future<String> _docker(List<String> selector, List<String> args) async {
    final arguments = List<String>.unmodifiable([...selector, ...args]);
    final record = <String, Object?>{
      'role': 'fault',
      'command': List<String>.unmodifiable(['docker', ...arguments]),
      'workingDirectory': workingDirectory,
      'exitCode': null,
      'timedOut': false,
      'outcome': 'unknown',
      'output': 'not-recorded; inspect may include secrets',
    };
    _commands.add(record);
    ProcessRunResult result;
    try {
      result = await adapter.run('docker', arguments,
          workingDirectory: workingDirectory,
          timeout: timeout,
          environment: const {'DOCKER_CONTEXT': '', 'DOCKER_HOST': ''});
    } catch (_) {
      throw const NetworkDockerFaultFailure(
          'Docker command execution was not confirmed');
    }
    record['exitCode'] = result.exitCode;
    record['timedOut'] = result.timedOut;
    if (result.timedOut) throw TimeoutException('Docker command timed out');
    if (!result.succeeded)
      throw const NetworkDockerFaultFailure('Docker command failed');
    record['outcome'] = 'confirmed';
    return result.stdout;
  }

  void _checkCancelled() {
    if (_cancelled) throw const NetworkDockerFaultCancelled();
  }

  Object? _json(String raw) {
    try {
      return jsonDecode(raw);
    } on FormatException {
      throw const NetworkDockerFaultFailure('invalid Docker response');
    }
  }

  bool _local(String endpoint) {
    if (RegExp(r'^npipe:/{2,4}\./pipe/[A-Za-z0-9_.-]+$').hasMatch(endpoint))
      return true;
    final uri = Uri.tryParse(endpoint);
    return uri != null &&
        uri.scheme == 'unix' &&
        uri.authority.isEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        uri.path.startsWith('/') &&
        uri.path.length > 1 &&
        !uri.path.contains(RegExp(r'[\r\n\x00]'));
  }
}
