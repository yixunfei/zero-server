import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as path;
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'network_acceptance_config.dart';
import 'network_acceptance_wire.dart';
import 'network_rpc_acceptance_project.dart';

/// Windows环境键不区分大小写；去掉父进程能力材料和隐式Java参数，再显式注入本次引用。
Map<String, String> networkRpcChildEnvironment(Map<String, String> parent) =>
    Map<String, String>.from(parent)
      ..removeWhere((key, _) {
        final normalized = key.toUpperCase();
        return normalized.startsWith('ZERO_') ||
            const {
              'JAVA_TOOL_OPTIONS',
              '_JAVA_OPTIONS',
              'JDK_JAVA_OPTIONS',
              'JAVA_OPTS',
              'JAVA_OPTIONS',
              'JAVA_FLAGS',
              'CLASSPATH'
            }.contains(normalized);
      });

/// 本次创建的直接子进程；默认入口的公开标记供真实TCP/WS与HTTP测试使用。
class NetworkRpcChild {
  final ManagedProcess managed;
  final Map<String, Object?> record;
  final String role;
  final String token;
  final Map<String, int> ports = {};
  int? monitorPort;
  bool exited = false;
  NetworkRpcChild(this.managed, this.record, this.role, this.token);
}

/// 复用受管进程/线缆端口；取消停止观察并由close统一回收，晚到连接也纳入清理。
class NetworkRpcAcceptanceSession {
  final Directory evidence;
  final Duration timeout;
  final IoProcessAdapter adapter;
  final List<String> secrets;
  final List<NetworkRpcChild> children = [];
  final List<Map<String, Object?>> commands = [];
  final List<String> cleanupFailures = [];
  final _starting = <Future<NetworkRpcChild>>{};
  final _wires = <NetworkBusinessWire>{};
  final _http = <HttpClient>{};
  final _cancellation = Completer<void>();
  bool _closing = false;
  int _sequence = 700;
  bool secretOutput = false;
  bool unsafeDiagnostics = false;
  bool get cancelled => _cancellation.isCompleted;

  NetworkRpcAcceptanceSession(this.evidence, this.timeout, this.secrets,
      {this.adapter = const IoProcessAdapter()});

  void cancel() {
    if (!cancelled) _cancellation.complete();
  }

  Future<T> wait<T>(Future<T> future) => Future.any([
        future.timeout(timeout),
        _cancellation.future
            .then<T>((_) => throw const NetworkAcceptanceFailure('cancelled')),
      ]);

  Future<NetworkRpcChild> start(
      NetworkRpcAcceptanceProject project, String role, String externalConfig,
      {List<String>? arguments,
      String? mainClass,
      bool rpcConfig = true,
      bool monitorToken = true}) async {
    requireNetworkRpc(!cancelled && !_closing, 'cancelled');
    final token = base64Url
        .encode(List.generate(32, (_) => Random.secure().nextInt(256)))
        .replaceAll('=', '');
    secrets.add(token);
    final args = [
      '-cp',
      'target/classes${Platform.isWindows ? ';' : ':'}target/dependency/*',
      mainClass ?? project.profile.mainClass,
      ...arguments ?? project.profile.arguments(role, project.configRoot)
    ];
    final record = <String, Object?>{
      'role': role,
      'command': ['java', ...args],
      'workingDirectory': project.root,
      'configurationReference': rpcConfig ? externalConfig : null,
      'monitorCredential': project.profile.monitor && monitorToken
          ? 'fresh-per-child; not-recorded'
          : 'not-provided',
      'log': 'java-${commands.length + 1}-$role.log',
      'exitCode': null,
    };
    commands.add(record);
    final environment = networkRpcChildEnvironment(Platform.environment);
    if (rpcConfig) environment['ZERO_RPC_CONFIG_FILE'] = externalConfig;
    if (project.profile.monitor && monitorToken)
      environment['ZERO_MONITOR_BEARER_TOKEN'] = token;
    final future = adapter
        .start('java', args,
            workingDirectory: project.root,
            environment: environment,
            includeParentEnvironment: false)
        .then((managed) async {
      record['pid'] = managed.process.pid;
      final child = NetworkRpcChild(managed, record, role, token);
      children.add(child);
      if (cancelled || _closing) {
        await _stop(child);
      }
      return child;
    });
    _starting.add(future);
    try {
      final child = await future;
      requireNetworkRpc(!cancelled && !_closing, 'cancelled');
      return child;
    } finally {
      _starting.remove(future);
    }
  }

  Future<void> ready(
      NetworkRpcChild child, NetworkRpcAcceptanceProject project) async {
    final marker =
        child.role == 'provider' ? 'QUERY_REGISTERED' : 'BUSINESS_READY';
    final line = await wait(child.managed.waitForOutput(
        (line) => line.text.startsWith(marker),
        timeout: timeout));
    if (child.role == 'caller') {
      final matches = RegExp(r'(tcp|websocket)=(-?\d+)').allMatches(line.text);
      for (final match in matches) {
        child.ports[match[1]!] = int.parse(match[2]!);
      }
      requireNetworkRpc(
          child.ports.length == 2 &&
              child.ports.entries.every((entry) =>
                  project.profile.transports.contains(entry.key)
                      ? entry.value > 0 && entry.value <= 65535
                      : entry.value == -1),
          'selected business listeners differ');
    } else {
      requireNetworkRpc(
          !child.managed.stdoutLines
              .any((line) => line.startsWith('BUSINESS_READY')),
          'provider unexpectedly owns business listeners');
    }
    if (project.profile.config) {
      final config = await wait(child.managed.waitForOutput(
          (line) => line.text.startsWith('CONFIG_OK '),
          timeout: timeout));
      final expected = (project.report['schemas'] as Map)['config'];
      requireNetworkRpc(
          config.text.contains('schemaSha256=$expected') &&
              config.text.contains('rows='),
          'runtime configuration schema differs from the selected managed schema');
    }
    if (project.profile.monitor) {
      final monitor = await wait(child.managed.waitForOutput(
          (line) => line.text.startsWith('MONITOR_LISTEN 127.0.0.1:'),
          timeout: timeout));
      child.monitorPort = int.tryParse(monitor.text.split(':').last);
      requireNetworkRpc(
          child.monitorPort != null &&
              child.monitorPort! > 0 &&
              child.monitorPort! <= 65535,
          'invalid monitor listener');
    }
    child.record['ports'] = child.ports;
    child.record['monitorPort'] = child.monitorPort;
  }

  Future<String> call(
      NetworkRpcChild child, String transport, String text) async {
    final wire = NetworkBusinessWire(timeout);
    _wires.add(wire);
    try {
      await wait(wire.connect(transport, child.ports[transport]!));
      return await wait(wire.request(text, requestId: ++_sequence));
    } finally {
      await wire.close();
      _wires.remove(wire);
    }
  }

  Future<void> invalidWire(NetworkRpcChild child, String transport) async {
    final wire = NetworkBusinessWire(timeout);
    _wires.add(wire);
    try {
      await wait(wire.connect(transport, child.ports[transport]!));
      await wait(wire.requireInvalidFrameRejected());
    } finally {
      await wire.close();
      _wires.remove(wire);
    }
  }

  Future<(int, String)> http(NetworkRpcChild child, String route,
      {bool authenticated = true}) async {
    final client = HttpClient()..connectionTimeout = timeout;
    _http.add(client);
    try {
      final request = await wait(client
          .getUrl(Uri.parse('http://127.0.0.1:${child.monitorPort}$route')));
      if (authenticated)
        request.headers.set('Authorization', 'Bearer ${child.token}');
      final response = await wait(request.close());
      final bytes = <int>[];
      await wait(response.forEach((chunk) {
        requireNetworkRpc(bytes.length + chunk.length <= 262144,
            'monitor response exceeds budget');
        bytes.addAll(chunk);
      }));
      return (response.statusCode, utf8.decode(bytes));
    } finally {
      client.close(force: true);
      _http.remove(client);
    }
  }

  Future<int> exit(NetworkRpcChild child) async {
    final code = await wait(child.managed.exitCode);
    child.record['exitCode'] = code;
    child.exited = true;
    return code;
  }

  Future<void> finish(NetworkRpcChild child, {bool inputClosed = false}) async {
    if (!inputClosed) await child.managed.process.stdin.close();
    requireNetworkRpc(await exit(child) == 0, 'natural EOF close failed');
    for (final port in [
      ...child.ports.values.where((p) => p > 0),
      if (child.monitorPort != null) child.monitorPort!
    ]) {
      final listener = await wait(
          ServerSocket.bind(InternetAddress.loopbackIPv4, port)
              .then((socket) async {
        if (cancelled || _closing) {
          await socket.close();
          throw const NetworkAcceptanceFailure('cancelled');
        }
        return socket;
      }));
      await listener.close();
    }
    child.record['portsReleased'] = true;
  }

  Future<void> close() async {
    _closing = true;
    for (final wire in _wires.toList()) {
      try {
        await wire.close().timeout(const Duration(seconds: 2));
      } on Object {
        cleanupFailures.add('wire cleanup failed');
      }
    }
    for (final client in _http.toList()) {
      client.close(force: true);
    }
    for (final start in _starting.toList()) {
      try {
        await start.timeout(const Duration(seconds: 10));
      } on Object {
        cleanupFailures.add('pending child start cleanup failed');
      }
    }
    for (final child in children) {
      try {
        if (!child.exited) {
          await _stop(child);
        }
        var text =
            'STDOUT\n${child.managed.stdoutLines.join('\n')}\nSTDERR\n${child.managed.stderrLines.join('\n')}\n';
        secretOutput = secretOutput ||
            secrets.any((secret) => secret.isNotEmpty && text.contains(secret));
        unsafeDiagnostics = unsafeDiagnostics ||
            RegExp(r'no-operation \(NOP\)|multiple SLF4J|No SLF4J providers|(?:Producer|Consumer|AdminClient)Config values:|sasl\.jaas\.config',
                    caseSensitive: false)
                .hasMatch(text);
        for (final secret in secrets) {
          if (secret.isNotEmpty) text = text.replaceAll(secret, '[REDACTED]');
        }
        await File(path.join(evidence.path, child.record['log']! as String))
            .writeAsString(text);
      } on Object {
        cleanupFailures.add('child cleanup or log save failed');
      } finally {
        try {
          await child.managed.dispose();
        } on Object {
          cleanupFailures.add('child capture disposal failed');
        }
      }
    }
  }

  Future<void> _stop(NetworkRpcChild child) async {
    child.record['cleanupStop'] = true;
    try {
      child.record['exitCode'] =
          await child.managed.stop().timeout(const Duration(seconds: 10));
      child.exited = true;
    } on Object {
      cleanupFailures
          .add('child stop could not be confirmed; inspect recorded PID');
    }
  }
}
