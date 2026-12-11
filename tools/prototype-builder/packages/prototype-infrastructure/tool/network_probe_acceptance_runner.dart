import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'acceptance_managed_project.dart';
import 'network_acceptance_config.dart';
import 'network_probe_acceptance_config.dart';
import 'network_probe_acceptance_project.dart';

/// Diagnostic acceptance only. Runs original generated clients/server and a
/// small assertion client; never builds, edits output, controls Docker or retries.
class NetworkProbeAcceptanceRunner {
  final NetworkProbeAcceptanceSettings settings;
  final String evidenceDirectory;
  final IoProcessAdapter processes;
  final Map<String, String>? parentEnvironment;
  final checks = <String, Map<String, Object?>>{};
  final commands = <Map<String, Object?>>[];
  final _cancelled = Completer<void>();
  final _children = <_ProbeChild>[];
  final _starting = <Future<_ProbeChild>>[];
  final _secrets = <String>{};
  final _inputs = <String, String>{};
  final _cleanup = <Future<void> Function()>[];
  final _cleanupFailures = <String>[];
  Map<String, String> _environment = {};
  late Directory _evidence;
  NetworkProbeAcceptanceProject? _project;
  bool _closing = false;
  bool _used = false;
  bool _secretOutput = false;
  bool _timedOut = false;
  NetworkProbeAcceptanceRunner(this.settings, this.evidenceDirectory,
      {this.processes = const IoProcessAdapter(), this.parentEnvironment});

  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  Future<T> _wait<T>(Future<T> future) => Future.any([
        future.timeout(settings.timeout),
        _cancelled.future.then<T>((_) =>
            throw const NetworkAcceptanceFailure('probe acceptance cancelled')),
      ]);

  Future<int> run() async {
    requireProbe(!_used, 'runner is single-use');
    _used = true;
    settings.validate();
    final destination = absoluteNetworkPath(evidenceDirectory);
    requireProbe(
        !networkPathsOverlap(settings.generatedDirectory, destination) &&
            path.equals(destination, await networkProspectivePath(destination)),
        'new independent evidence required');
    requireProbe(
        await FileSystemEntity.type(destination, followLinks: false) ==
            FileSystemEntityType.notFound,
        'new evidence directory required');
    _evidence = await Directory(destination).create(recursive: true);
    for (final name in [
      'preflight',
      'java21',
      'self-test',
      'serve',
      'selected-listeners',
      'ping-echo',
      'invalid-datagrams',
      'invalid-control',
      'native-deadline',
      'startup-rollback',
      'invalid-input',
      'missing-materials',
      'bad-token',
      'bad-trust',
      'recovery-after-rejection',
      'natural-exit',
      'port-release',
      'inputs-unchanged'
    ]) {
      checks[name] = {'status': 'not-executed'};
    }
    var code = 1;
    Object? failure;
    try {
      await _check('preflight', _preflight);
      await _check('java21', () async {
        final output = await _once('java-version', ['-version']);
        requireProbe(
            RegExp(r'version "21(?:\.|\")').hasMatch(output), 'JDK21 required');
      });
      await _exercise();
      code = 0;
    } on TimeoutException catch (error) {
      _timedOut = true;
      failure = error;
    } on Object catch (error) {
      failure = error;
      code = _cancelled.isCompleted ? 130 : 1;
    } finally {
      _closing = true;
      for (final action in _cleanup.reversed) {
        try {
          await action().timeout(const Duration(seconds: 5));
        } catch (_) {
          _cleanupFailures.add('owned socket cleanup failed');
        }
      }
      for (final starting in _starting.toList()) {
        try {
          await starting.timeout(const Duration(seconds: 10));
        } catch (_) {
          _cleanupFailures.add('process start cleanup incomplete');
        }
      }
      for (final child in _children.toList()) {
        await _finish(child, force: true);
      }
      if (_cleanupFailures.isNotEmpty || _secretOutput) code = 1;
      await File(path.join(_evidence.path, 'report.json')).writeAsString(
          const JsonEncoder.withIndent('  ').convert({
            'schema': 'zero.prototype.network-probe-acceptance',
            'schemaVersion': '1.0.0',
            'status': code == 0
                ? 'passed'
                : code == 130
                    ? 'cancelled'
                    : 'failed',
            'exitCode': code,
            'timedOut': _timedOut,
            'source': _project?.evidence,
            'checks': checks,
            'commands': commands,
            'cleanupFailures': _cleanupFailures,
            'inputReferences': _inputs,
            'secretOutput': _secretOutput,
            'failure': failure is NetworkAcceptanceFailure
                ? failure.message
                : failure?.runtimeType.toString(),
            'evidenceType': processes.runtimeType == IoProcessAdapter
                ? 'native-subprocess'
                : 'injected-orchestration-fixture',
            'build': 'not-executed-by-runner',
            'quality': 'not-executed-by-runner',
            'scope':
                'original NetworkProbeMain900001/900002; no inference about business910001, player sessions or Redis KCP',
            'regeneration': 'not-executed-by-runner',
            'productionReady': false
          }),
          flush: true);
    }
    return code;
  }

  Future<T> _check<T>(String name, Future<T> Function() action) async {
    checks[name] = {'status': 'running'};
    try {
      requireProbe(!_cancelled.isCompleted, 'probe acceptance cancelled');
      final result = await action();
      requireProbe(!_secretOutput && _cleanupFailures.isEmpty,
          'probe output or cleanup failed');
      checks[name] = {...?checks[name], 'status': 'passed'};
      return result;
    } catch (_) {
      checks[name] = {
        ...?checks[name],
        'status': _cancelled.isCompleted ? 'cancelled' : 'failed'
      };
      rethrow;
    }
  }

  Future<void> _preflight() async {
    final project = await NetworkProbeAcceptanceProject.inspect(
        settings.generatedDirectory);
    _project = project;
    if (!project.kcp) {
      requireProbe(
          settings.environmentFile == null &&
              settings.badTokenFile == null &&
              settings.untrustedCertificateFile == null,
          'unselected security references refused');
      return;
    }
    requireProbe(
        settings.environmentFile != null &&
            settings.badTokenFile != null &&
            settings.untrustedCertificateFile != null,
        'selected KCP requires explicit positive/bad-token/untrusted-certificate references');
    final reference = await _external(settings.environmentFile!, 65536);
    _environment =
        await loadNetworkEnvironment(reference, probeEnvironmentKeys);
    requireProbe(_environment.keys.toSet().containsAll(probeEnvironmentKeys),
        'KCP security references incomplete');
    for (final key in probeEnvironmentKeys) {
      final file = await _external(_environment[key]!, 1024 * 1024);
      if (key == 'ZERO_PROBE_TOKEN_FILE' ||
          key == 'ZERO_PROBE_KEYSTORE_PASSWORD_FILE') {
        _secrets.add((await readNetworkText(file, 1024)).trim());
      }
    }
    final bad = await _external(settings.badTokenFile!, 1024);
    final token = (await readNetworkText(bad, 1024)).trim();
    requireProbe(
        RegExp(r'^[A-Za-z0-9_-]{43,128}$').hasMatch(token) &&
            !_secrets.contains(token),
        'bad token must be distinct valid token syntax');
    _secrets.add(token);
    final certificate =
        await _external(settings.untrustedCertificateFile!, 1024 * 1024);
    requireProbe(
        _inputs[certificate] !=
            _inputs[await File(_environment['ZERO_PROBE_TRUST_CERT']!)
                .resolveSymbolicLinks()],
        'untrusted certificate must differ from selected trust');
  }

  Future<String> _external(String value, int budget) async {
    final file = await File(absoluteNetworkPath(value)).resolveSymbolicLinks();
    requireProbe(
        !networkPathsOverlap(file, settings.generatedDirectory) &&
            !networkPathsOverlap(file, _evidence.path),
        'security materials must stay outside project/evidence');
    await readAcceptanceBytes(file, budget);
    _inputs[file] = await probeHash(file);
    return file;
  }

  List<String> _main(List<String> arguments, {bool fixture = false}) => [
        '-Dstdout.encoding=UTF-8',
        '-Dstderr.encoding=UTF-8',
        '-cp',
        'target/classes${Platform.isWindows ? ';' : ':'}target/dependency/*',
        fixture ? probeFixtureClass : probeMainClass,
        ...arguments
      ];

  Future<_ProbeChild> _start(String label, List<String> arguments,
      {Map<String, String>? environment, bool server = false}) async {
    requireProbe(
        !_closing && !_cancelled.isCompleted, 'probe acceptance cancelled');
    final record = <String, Object?>{
      'label': label,
      'command': ['java', ...arguments],
      'workingDirectory': settings.generatedDirectory,
      'startedAtUtc': DateTime.now().toUtc().toIso8601String(),
      'timedOut': false
    };
    commands.add(record);
    final watch = Stopwatch()..start();
    final selected = networkChildEnvironment(
        parentEnvironment ?? Platform.environment, environment ?? _environment);
    final starting = processes
        .start('java', arguments,
            workingDirectory: settings.generatedDirectory,
            environment: selected,
            includeParentEnvironment: false)
        .then((process) async {
      final child = _ProbeChild(process, record, watch, server);
      record['pid'] = process.process.pid;
      _children.add(child);
      if (_closing) {
        await _finish(child, force: true);
      }
      return child;
    });
    _starting.add(starting);
    unawaited(starting.then<void>((_) {
      _starting.remove(starting);
    }, onError: (Object error, StackTrace stack) {
      _starting.remove(starting);
    }));
    return _wait(starting);
  }

  Future<String> _once(String label, List<String> arguments,
      {Map<String, String>? environment, int expected = 0}) async {
    final child = await _start(label, arguments, environment: environment);
    child.record['expectedExitCode'] = expected;
    try {
      await child.process.process.stdin.close();
      final code = await _wait(child.process.exitCode);
      child.record['exitCode'] = code;
      child.completed = true;
      requireProbe(code == expected, 'probe client exit mismatch');
      return [...child.process.stdoutLines, ...child.process.stderrLines]
          .join('\n');
    } on TimeoutException {
      child.record['timedOut'] = true;
      rethrow;
    } finally {
      await _finish(child, force: !child.completed);
      requireProbe(!_secretOutput && _cleanupFailures.isEmpty,
          'probe output or cleanup failed');
    }
  }

  Future<void> _finish(_ProbeChild child, {required bool force}) async {
    if (child.finished) return;
    child.finished = true;
    try {
      if (!child.completed) {
        child.record['forcedCleanup'] = force;
        child.record['exitCode'] = await child.process.stop();
      }
      var output = [...child.process.stdoutLines, ...child.process.stderrLines]
          .join('\n');
      final ordered = _secrets.where((secret) => secret.isNotEmpty).toList()
        ..sort((a, b) => b.length.compareTo(a.length));
      for (final secret in ordered) {
        for (final form in {
          secret,
          Uri.encodeComponent(secret),
          jsonEncode(secret).substring(1, jsonEncode(secret).length - 1)
        }) {
          if (output.contains(form)) {
            _secretOutput = true;
            output = output.replaceAll(form, '[REDACTED]');
          }
        }
      }
      requireProbe(utf8.encode(output).length <= 1024 * 1024,
          'probe child log budget exceeded');
      await File(path.join(_evidence.path, '${child.record['label']}.log'))
          .writeAsString(output);
      child.record.addAll({
        'log': '${child.record['label']}.log',
        'elapsedMilliseconds': child.watch.elapsedMilliseconds,
        'finishedAtUtc': DateTime.now().toUtc().toIso8601String(),
        'naturalExit': child.completed,
        'cleanup': 'completed'
      });
    } catch (_) {
      child.record['cleanup'] = 'failed';
      _cleanupFailures.add('owned child cleanup/logging failed');
    } finally {
      try {
        await child.process.dispose();
      } catch (_) {
        _cleanupFailures.add('owned output drain failed');
      }
      _children.remove(child);
    }
  }

  Future<void> _exercise() async {
    final project = _project!;
    await _check('self-test', () async {
      final text = await _once('self-test', _main(['self-test']));
      requireProbe(
          text.contains('PASS selected transports, ping, echo, cleanup'),
          'self-test marker missing');
    });
    final server = await _check(
        'serve', () => _start('serve', _main(['serve']), server: true));
    final ports = await _check('selected-listeners', () => _ports(server));
    await _check('ping-echo', () => _clients(ports));
    if (project.transports.contains('udp')) {
      await _check('invalid-datagrams', () async {
        final result = await _once(
            'udp-boundaries', _main(['udp', '${ports['udp']}'], fixture: true));
        requireProbe(result.contains('PROBE_UDP_BOUNDARIES_PASSED'),
            'UDP assertions missing');
      });
    } else {
      checks['invalid-datagrams'] = {'status': 'not-selected'};
    }
    if (project.kcp) {
      await _check('invalid-control', () async {
        final result = await _once(
            'kcp-boundaries',
            _main(['kcp', '${ports['kcp']}', '${ports['kcp_data']}'],
                fixture: true));
        requireProbe(result.contains('PROBE_KCP_BOUNDARIES_PASSED'),
            'KCP assertions missing');
      });
    } else {
      checks['invalid-control'] = {'status': 'not-selected'};
    }
    await _check('native-deadline', _deadlines);
    await _check('startup-rollback', () async {
      final output = await _once('startup-rollback',
          _main(['rollback', project.transports.join(',')], fixture: true));
      requireProbe(output.contains('PROBE_STARTUP_ROLLBACK_PASSED'),
          'rollback assertions missing');
    });
    await _invalid(ports);
    await _check('natural-exit', () async {
      await server.process.process.stdin.close();
      server.record['exitCode'] = await _wait(server.process.exitCode);
      server.completed = true;
      requireProbe(server.record['exitCode'] == 0, 'serve EOF exit not zero');
      await _finish(server, force: false);
    });
    await _check('port-release', () => _released(ports));
    await _check('inputs-unchanged', () async {
      await verifyAcceptanceOwnership(project.root);
      final next = await NetworkProbeAcceptanceProject.inspect(project.root);
      requireProbe(
          next.evidence['fixtureSourceSha256'] ==
              project.evidence['fixtureSourceSha256'],
          'user fixture changed');
      for (final entry in _inputs.entries) {
        requireProbe(await probeHash(entry.key) == entry.value,
            'external material changed during acceptance');
      }
    });
  }

  Future<Map<String, int>> _ports(_ProbeChild server) async {
    final line = await _wait(server.process.waitForOutput(
        (line) =>
            line.stream == ProcessOutputStream.stdout &&
            line.text.startsWith('READY '),
        timeout: settings.timeout));
    final match = RegExp(
            r'^READY tcp=(-?\d+) websocket=(-?\d+) udp=(-?\d+) kcp=(-?\d+) kcp_data=(-?\d+)$')
        .firstMatch(line.text);
    requireProbe(match != null, 'invalid diagnostic READY');
    final ports = <String, int>{};
    final keys = ['tcp', 'websocket', 'udp', 'kcp', 'kcp_data'];
    for (var index = 0; index < keys.length; index++) {
      final key = keys[index], port = int.parse(match![index + 1]!);
      ports[key] = port;
      final selected = key == 'kcp_data'
          ? _project!.kcp
          : _project!.transports.contains(key);
      requireProbe(selected ? port > 0 && port <= 65535 : port == -1,
          'diagnostic listener selection mismatch');
    }
    return ports;
  }

  Future<void> _clients(Map<String, int> ports) async {
    const text = 'probe-中文-😀\nsecond line';
    final file = File(path.join(_evidence.path, 'echo.txt'));
    await file.writeAsString(text);
    for (final transport in _project!.transports) {
      for (final operation in ['ping', 'echo']) {
        final id = 'probe-$transport-$operation';
        final result = await _once(
            '$transport-$operation',
            _main([
              'client',
              transport,
              '${ports[transport]}',
              operation,
              id,
              if (operation == 'echo') ...['--text-file', file.path]
            ]));
        requireProbe(
            result.contains('requestId=$id') &&
                result.contains('errorCode=null') &&
                (operation == 'echo'
                    ? result.contains('text=$text')
                    : result.contains('pong=pong')),
            'probe response/correlation differs');
      }
    }
  }

  Future<void> _invalid(Map<String, int> ports) async {
    await _check('invalid-input', () async {
      for (final args in [
        ['unknown'],
        ['client', _project!.transports.first, '1', 'unknown', 'invalid'],
        ['client', _project!.transports.first, '1', 'ping', 'bad id']
      ]) {
        final output = await _once('invalid-${commands.length}', _main(args),
            environment: const {}, expected: 1);
        requireProbe(
            output.contains('IllegalArgumentException') &&
                !output.contains('READY '),
            'invalid args not refused');
      }
      for (final transport in ['tcp', 'websocket', 'udp', 'kcp']
          .where((value) => !_project!.transports.contains(value))) {
        final output = await _once('unselected-$transport',
            _main(['client', transport, '1', 'ping', 'unselected']),
            environment: const {}, expected: 1);
        requireProbe(output.contains('transport not selected'),
            'unselected client not refused first');
      }
      for (final (label, bytes) in [
        ('malformed-utf8', [0xc3, 0x28]),
        ('oversize-text', List.filled(4097, 120))
      ]) {
        final file = File(path.join(_evidence.path, '$label.txt'));
        await file.writeAsBytes(bytes);
        final output = await _once(
            label,
            _main([
              'client',
              _project!.transports.first,
              '1',
              'echo',
              'invalid-file',
              '--text-file',
              file.path
            ]),
            environment: const {},
            expected: 1);
        requireProbe(
            output.contains(label == 'malformed-utf8'
                ? 'MalformedInputException'
                : 'exceeds 4096'),
            'invalid text file not refused before connection');
      }
    });
    if (!_project!.kcp) {
      for (final label in [
        'missing-materials',
        'bad-token',
        'bad-trust',
        'recovery-after-rejection'
      ]) {
        checks[label] = {'status': 'not-selected'};
      }
      return;
    }
    await _check('missing-materials', () async {
      final output = await _once('missing-materials', _main(['self-test']),
          environment: const {}, expected: 1);
      requireProbe(
          output.contains('missing environment variable') &&
              !output.contains('PASS selected'),
          'missing KCP security unexpectedly passed');
    });
    await _check('bad-token', () async {
      final output = await _once('bad-token',
          _main(['client', 'kcp', '${ports['kcp']}', 'ping', 'bad-identity']),
          environment: {
            ..._environment,
            'ZERO_PROBE_TOKEN_FILE': settings.badTokenFile!
          },
          expected: 1);
      requireProbe(output.contains('control closed before response'),
          'wrong token was not rejected at control authority');
    });
    await _check('bad-trust', () async {
      final output = await _once('bad-trust',
          _main(['client', 'kcp', '${ports['kcp']}', 'ping', 'bad-trust']),
          environment: {
            ..._environment,
            'ZERO_PROBE_TRUST_CERT': settings.untrustedCertificateFile!
          },
          expected: 1);
      requireProbe(output.contains('SSLHandshakeException'),
          'untrusted certificate did not fail TLS handshake');
    });
    await _check('recovery-after-rejection', () async {
      final output = await _once(
          'after-rejection',
          _main(
              ['client', 'kcp', '${ports['kcp']}', 'ping', 'after-rejection']));
      requireProbe(output.contains('pong=pong'),
          'same server not usable after rejected security');
    });
  }

  Future<void> _deadlines() async {
    final observed = <String, int>{};
    if (_project!.transports.contains('udp')) {
      final sink =
          await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
      var count = 0;
      final subscription = sink.listen((event) {
        if (event == RawSocketEvent.read) {
          while (sink.receive() != null) {
            count++;
          }
        }
      });
      _cleanup.add(() async {
        await subscription.cancel();
        sink.close();
      });
      final output = await _once('udp-deadline',
          _main(['client', 'udp', '${sink.port}', 'ping', 'timeout-udp']),
          expected: 1);
      requireProbe(
          output.contains('SocketTimeoutException') &&
              output.contains('delivery unknown') &&
              count == 1,
          'UDP deadline or single-send contract differs');
      observed['udpDatagrams'] = count;
    }
    if (_project!.kcp) {
      final sink = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final sockets = <Socket>[];
      var count = 0;
      var bytes = 0;
      final subscription = sink.listen((socket) {
        count++;
        sockets.add(socket);
        socket.listen((data) {
          bytes += data.length;
          if (bytes > 65536) socket.destroy();
        }, onError: (_) => socket.destroy());
      });
      _cleanup.add(() async {
        for (final socket in sockets) {
          socket.destroy();
        }
        await subscription.cancel();
        await sink.close();
      });
      final output = await _once('kcp-deadline',
          _main(['client', 'kcp', '${sink.port}', 'ping', 'timeout-kcp']),
          expected: 1);
      requireProbe(
          (output.contains('TimeoutException') ||
                  output.contains('probe deadline exceeded')) &&
              count == 1 &&
              bytes <= 65536,
          'KCP TLS deadline or no-reconnect contract differs');
      observed['kcpControlConnections'] = count;
    }
    checks['native-deadline'] = {
      'status': 'running',
      'observed': observed,
      'nativeBudgetSeconds': 3,
      'scope':
          'UDP delivery unknown; KCP stalls during TLS before authorization; cleanup budgets separate',
      'automaticResend': false
    };
  }

  Future<void> _released(Map<String, int> ports) async {
    for (final entry in ports.entries) {
      if (entry.value <= 0) continue;
      if (entry.key == 'udp' || entry.key == 'kcp_data') {
        final socket = await RawDatagramSocket.bind(
            InternetAddress.loopbackIPv4, entry.value);
        socket.close();
      } else {
        final socket = await ServerSocket.bind(
            InternetAddress.loopbackIPv4, entry.value,
            shared: false);
        await socket.close();
      }
    }
  }
}

class _ProbeChild {
  final ManagedProcess process;
  final Map<String, Object?> record;
  final Stopwatch watch;
  final bool server;
  bool completed = false;
  bool finished = false;
  _ProbeChild(this.process, this.record, this.watch, this.server);
}
