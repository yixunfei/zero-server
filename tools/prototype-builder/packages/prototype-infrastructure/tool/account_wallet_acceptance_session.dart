import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'account_wallet_acceptance_project.dart';
import 'network_acceptance_config.dart';
import 'network_acceptance_docker_fault.dart';

/// Narrow shared boundary for the two account/wallet protocol acceptance tools.
class AccountWalletSession {
  final Directory evidence;
  final IoProcessAdapter adapter;
  final List<AccountWalletChild> children = [];
  final List<Map<String, Object?>> commands = [];
  final List<Map<String, Object?>> protocolOperations = [];
  final List<Map<String, Object?>> protocolEvents = [];
  int protocolClientSequence = 0;
  final List<String> cleanupFailures = [];
  final Set<String> _secrets = {};
  final Set<Future<AccountWalletChild>> _starts = {};
  final _cancel = Completer<void>();
  bool closing = false;
  bool secretOutput = false;
  bool unsafeDiagnostics = false;
  bool invalidProtocol = false;
  bool get cancelled => _cancel.isCompleted;
  bool get safetyFailed =>
      secretOutput ||
      unsafeDiagnostics ||
      invalidProtocol ||
      cleanupFailures.isNotEmpty;

  AccountWalletSession(this.evidence,
      {this.adapter = const IoProcessAdapter()});

  void protect(String value) {
    if (value.isEmpty) return;
    _secrets.add(value);
    try {
      final uri = Uri.tryParse(value);
      if (uri != null && uri.userInfo.contains(':')) {
        final password = uri.userInfo.substring(uri.userInfo.indexOf(':') + 1);
        _secrets.add(password);
        _secrets.add(Uri.decodeComponent(password));
      }
    } on Object {
      // Raw value is still protected; no input or parser exception is reported.
    }
  }

  void protectEnvironment(Map<String, String> values) {
    for (final entry in values.entries) {
      if (entry.key.endsWith('PASSWORD') ||
          entry.key.endsWith('TOKEN') ||
          entry.key.endsWith('_URI')) protect(entry.value);
    }
  }

  String strongPassword() {
    final random = Random.secure();
    final value =
        'Aa1!${base64Url.encode(List.generate(32, (_) => random.nextInt(256)))}';
    protect(value);
    return value;
  }

  void cancel() {
    if (!cancelled) _cancel.complete();
  }

  void ensureActive() =>
      requireAccountWallet(!cancelled && !closing, 'cancelled');

  Future<T> wait<T>(Future<T> operation,
      {Duration timeout = const Duration(seconds: 15)}) async {
    ensureActive();
    return Future.any([
      operation.timeout(timeout),
      _cancel.future
          .then<T>((_) => throw const NetworkAcceptanceFailure('cancelled'))
    ]);
  }

  Future<void> delay(Duration duration) => wait(Future<void>.delayed(duration),
      timeout: duration + const Duration(seconds: 1));

  /// Captures bounded output in memory first. No raw child stream reaches disk.
  Future<AccountWalletChild> start(String executable, List<String> arguments,
      {required String workingDirectory,
      required Map<String, String> environment,
      String purpose = 'java'}) async {
    ensureActive();
    final record = <String, Object?>{
      'command': [executable, ...arguments],
      'workingDirectory': workingDirectory,
      'purpose': purpose,
      'log': 'child-${commands.length + 1}.log',
      'startedAt': DateTime.now().toUtc().toIso8601String(),
      'exitCode': null
    };
    commands.add(record);
    final future = adapter
        .start(executable, arguments,
            workingDirectory: workingDirectory,
            environment:
                networkChildEnvironment(Platform.environment, environment),
            includeParentEnvironment: false)
        .then((managed) async {
      final child = AccountWalletChild(managed, record);
      children.add(child);
      record['pid'] = managed.process.pid;
      if (closing || cancelled) await stop(child);
      return child;
    });
    _starts.add(future);
    try {
      return await wait(future, timeout: const Duration(seconds: 30));
    } finally {
      // A late start still belongs to close(); never discard its ownership.
      if (children.any((child) => identical(child.record, record)))
        _starts.remove(future);
    }
  }

  Future<String> line(AccountWalletChild child, String marker) async {
    final value = await wait(
        child.managed.waitForOutput(
            (line) =>
                line.stream == ProcessOutputStream.stdout &&
                line.text.startsWith(marker),
            timeout: const Duration(seconds: 30)),
        timeout: const Duration(seconds: 30));
    inspectOutput(child.output);
    requireAccountWallet(
        !secretOutput && !unsafeDiagnostics, 'unsafe child output');
    return value.text;
  }

  Future<int> finish(AccountWalletChild child,
      {Duration timeout = const Duration(seconds: 30),
      bool eof = false}) async {
    if (eof) await child.managed.process.stdin.close();
    final code = await wait(child.managed.exitCode, timeout: timeout);
    child.record.addAll({
      'exitCode': code,
      'termination': eof ? 'stdin-eof' : 'natural',
      'finishedAt': DateTime.now().toUtc().toIso8601String()
    });
    child.exited = true;
    inspectOutput(child.output);
    requireAccountWallet(
        !secretOutput && !unsafeDiagnostics, 'unsafe child output');
    return code;
  }

  Future<void> stop(AccountWalletChild child) async {
    if (child.exited) return;
    child.record['termination'] = 'task-owned-cleanup-stop';
    child.record['exitCode'] = await child.managed.stop();
    child.record['finishedAt'] = DateTime.now().toUtc().toIso8601String();
    child.exited = true;
  }

  Future<AccountWalletServer> server(AccountWalletProject project,
      AccountWalletEnvironment environment, String main,
      {String? configRoot}) async {
    requireAccountWallet(
        const {'LoginServer', 'PrototypeServer'}.contains(main),
        'unsupported server main');
    final child = await start(
        javaExecutable,
        [
          '-cp',
          project.classpath,
          'group.zn.zero.prototype.$main',
          '0',
          if (main == 'PrototypeServer' && project.monitoring) '0'
        ],
        workingDirectory: project.root,
        environment: environment.selected(main, configRoot: configRoot),
        purpose: main);
    final prefix = main == 'LoginServer' ? 'LOGIN_SERVER' : 'GAME_SERVER';
    final ready = await line(child, '${prefix}_READY port=');
    final match =
        RegExp('^${prefix}_READY port=([0-9]+)(?: monitor=([0-9]+))?\$')
            .firstMatch(ready);
    requireAccountWallet(
        match != null, 'invalid actual server readiness marker');
    final port = int.parse(match!.group(1)!);
    requireAccountWallet(
        port > 0 && port <= 65535, 'invalid actual server port');
    final server = AccountWalletServer(this, child, prefix, port);
    if (main == 'PrototypeServer' && project.monitoring) {
      final monitor = await line(child, 'GAME_MONITOR_LISTEN ');
      final parsed =
          RegExp(r'^GAME_MONITOR_LISTEN (?:127\.0\.0\.1|localhost):([0-9]+)$')
              .firstMatch(monitor);
      requireAccountWallet(parsed != null, 'invalid monitor listener marker');
      server.monitorPort = int.parse(parsed!.group(1)!);
      requireAccountWallet(
          server.monitorPort! > 0 && server.monitorPort! <= 65535,
          'invalid actual monitor port');
    }
    child.server = server;
    child.record.addAll({
      'actualPort': port,
      'monitorPort': server.monitorPort,
      'readyObserved': true
    });
    return server;
  }

  Future<String> runJava(
      AccountWalletProject project,
      Map<String, String> environment,
      String mainOrSource,
      List<String> arguments,
      {String purpose = 'trusted-fixture'}) async {
    final child = await start(
        javaExecutable, ['-cp', project.classpath, mainOrSource, ...arguments],
        workingDirectory: project.root,
        environment: environment,
        purpose: purpose);
    final code = await finish(child);
    requireAccountWallet(code == 0, 'trusted Java process failed');
    return child.output;
  }

  void inspectOutput(String text) {
    if (_secrets.any(text.contains) ||
        RegExp(r'\b[A-Za-z][A-Za-z0-9+.-]*://[^\s/@]+:[^\s/@]+@')
            .hasMatch(text)) {
      secretOutput = true;
    }
    if (RegExp(
            r'(?:sasl\.jaas\.config\s*=|\b(?:Consumer|Producer|AdminClient)Config values:|org\.slf4j.*(?:WARN|ERROR)|StaticLoggerBinder|no-operation \(NOP\)|multiple SLF4J|No SLF4J providers)',
            caseSensitive: false)
        .hasMatch(text)) unsafeDiagnostics = true;
  }

  String sanitized(String raw) {
    inspectOutput(raw);
    var text = raw;
    final secrets = _secrets.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final value in secrets) text = text.replaceAll(value, '<redacted>');
    return text.replaceAll(
        RegExp(r'[A-Za-z][A-Za-z0-9+.-]*://[^\s/@]+:[^\s/@]+@'),
        '<redacted-uri>@');
  }

  /// Redact JSON string values/keys before encoding. Numeric metadata remains
  /// typed metadata, so a short synthetic credential cannot break JSON syntax.
  String sanitizedJson(Object? value) {
    inspectOutput(jsonEncode(value));
    var nodes = 0;
    Object? convert(Object? item, int depth) {
      requireAccountWallet(
          ++nodes <= 100000 && depth <= 32, 'report exceeds structural budget');
      if (item is String) return sanitized(item);
      if (item is List)
        return [for (final entry in item) convert(entry, depth + 1)];
      if (item is Map) {
        final output = <String, Object?>{};
        for (final entry in item.entries) {
          requireAccountWallet(
              entry.key is String, 'report requires string keys');
          final key = sanitized(entry.key as String);
          if (output.containsKey(key)) return '<redacted-metadata-map>';
          output[key] = convert(entry.value, depth + 1);
        }
        return output;
      }
      requireAccountWallet(item == null || item is num || item is bool,
          'unsupported report value');
      return item;
    }

    return const JsonEncoder.withIndent('  ').convert(convert(value, 0));
  }

  /// Caller first awaits its faults, clients, input recheck and session.close().
  /// This only owns the common safety priority and typed report serialization.
  Future<int> writeReportResult(Map<String, Object?> report, int code,
      {bool recoveryFailed = false}) async {
    requireAccountWallet(
        closing, 'await session.close before writing final report');
    if (_starts.isNotEmpty || children.any((child) => !child.exited)) {
      cleanupFailures
          .add('owned process completion unavailable before final report');
    }
    final output = File(path.join(evidence.path, 'report.json'));
    requireAccountWallet(!await output.exists(),
        'refuse to overwrite an existing evidence report');
    if (cancelled && code == 0) code = 130;
    report['finishedAt'] = DateTime.now().toUtc().toIso8601String();
    void resultFields() => report.addAll({
          'status': code == 0
              ? 'passed'
              : code == 130
                  ? 'cancelled'
                  : 'failed',
          'passed': code == 0,
          'exitCode': code,
          'secretOutput': secretOutput,
          'unsafeDiagnostics': unsafeDiagnostics,
          'invalidProtocol': invalidProtocol,
          'cleanupFailures': cleanupFailures
        });
    // Include every final field before deciding success/cancellation. A newly
    // detected failure can change status once; scan that final status as well.
    for (var pass = 0; pass < 2; pass++) {
      if (safetyFailed || recoveryFailed) code = 1;
      resultFields();
      inspectOutput(jsonEncode(report));
    }
    if (safetyFailed || recoveryFailed) code = 1;
    resultFields();
    await output.writeAsString(sanitizedJson(report));
    return code;
  }

  Future<void> close() async {
    if (closing) return;
    closing = true;
    for (final pending in _starts.toList()) {
      try {
        await pending.timeout(const Duration(seconds: 30));
      } on Object {
        cleanupFailures
            .add('pending task-owned process could not be confirmed');
      }
    }
    for (final child in children.reversed) {
      try {
        if (!child.exited) {
          if (child.server != null)
            await child.server!.stop();
          else
            await stop(child);
        }
        await child.managed.exitCode;
      } on Object {
        cleanupFailures
            .add('task-owned child exit/output could not be confirmed');
        try {
          await stop(child);
        } on Object {
          cleanupFailures.add('task-owned cleanup stop failed');
        }
      } finally {
        // Final dual-stream tail is authoritative even after cancellation/errors.
        final text = sanitized(child.output);
        await File(path.join(evidence.path, child.record['log'] as String))
            .writeAsString(text);
        try {
          await child.managed.dispose();
        } on Object {
          cleanupFailures.add('task-owned output disposal failed');
        }
      }
    }
  }
}

class AccountWalletChild {
  final ManagedProcess managed;
  final Map<String, Object?> record;
  bool exited = false;
  AccountWalletServer? server;
  AccountWalletChild(this.managed, this.record);
  String get output =>
      [...managed.stdoutLines, ...managed.stderrLines].join('\n');
}

class AccountWalletServer {
  final AccountWalletSession session;
  final AccountWalletChild child;
  final String marker;
  final int port;
  int? monitorPort;
  bool stopped = false;
  AccountWalletServer(this.session, this.child, this.marker, this.port);
  Process get process => child.managed.process;

  Future<void> stop() async {
    if (stopped) return;
    try {
      await process.stdin.close();
      final code =
          await child.managed.exitCode.timeout(const Duration(seconds: 25));
      child.exited = true;
      child.record.addAll({
        'exitCode': code,
        'termination': 'stdin-eof',
        'finishedAt': DateTime.now().toUtc().toIso8601String()
      });
      session.inspectOutput(child.output);
      requireAccountWallet(
          code == 0 && child.managed.stdoutLines.contains('${marker}_CLOSED'),
          'server did not close naturally with its CLOSED marker');
      for (final value in [port, if (monitorPort != null) monitorPort!]) {
        final socket =
            await ServerSocket.bind(InternetAddress.loopbackIPv4, value)
                .timeout(const Duration(seconds: 3));
        await socket.close();
      }
      child.record
          .addAll({'closedMarkerObserved': true, 'portsReleased': true});
    } on Object {
      if (!child.exited) await session.stop(child);
      rethrow;
    } finally {
      stopped = true;
    }
  }
}

String get javaExecutable {
  final home = Platform.environment['JAVA_HOME'];
  return home == null
      ? 'java'
      : path.join(home, 'bin', Platform.isWindows ? 'java.exe' : 'java');
}

/// Shared report boundary; business assertions stay in their original runners.
class AccountWalletContext {
  final AccountWalletSettings settings;
  final AccountWalletProject project;
  final AccountWalletEnvironment environment;
  final AccountWalletSession session;
  final List<String> checks;
  final Map<String, Object?> details;
  final List<Map<String, Object?>> stages;
  NetworkDockerPauseFault? activeFault;
  final List<Future<void> Function()> _closers = [];
  AccountWalletContext(this.settings, this.project, this.environment,
      this.session, this.checks, this.details, this.stages);
  void onClose(Future<void> Function() action) => _closers.add(action);
  void cancel() {
    session.cancel();
    activeFault?.cancel();
  }

  Future<T> stage<T>(String name, Future<T> Function() action) async {
    final matches = stages.where((row) => row['stage'] == name);
    final row =
        matches.isEmpty ? <String, Object?>{'stage': name} : matches.single;
    if (matches.isEmpty) stages.add(row);
    row.addAll({
      'status': 'running',
      'startedAt': DateTime.now().toUtc().toIso8601String()
    });
    try {
      session.ensureActive();
      final result = await action();
      row['status'] = 'passed';
      return result;
    } on Object catch (failure) {
      row['status'] =
          failure is NetworkDockerFaultRecoveryFailure || session.safetyFailed
              ? 'failed'
              : session.cancelled
                  ? 'cancelled'
                  : failure is TimeoutException
                      ? 'timed-out'
                      : 'failed';
      row['diagnostic'] = failure.runtimeType.toString();
      rethrow;
    } finally {
      row['finishedAt'] = DateTime.now().toUtc().toIso8601String();
    }
  }
}

class AccountWalletAcceptanceRunner {
  final AccountWalletSettings settings;
  final Directory evidence;
  final AccountWalletKind kind;
  final AccountWalletSession session;
  AccountWalletContext? _context;
  AccountWalletAcceptanceRunner(this.settings, this.evidence, this.kind,
      {IoProcessAdapter adapter = const IoProcessAdapter()})
      : session = AccountWalletSession(evidence, adapter: adapter);
  void cancel() {
    session.cancel();
    _context?.activeFault?.cancel();
  }

  Future<int> execute(
      Future<void> Function(AccountWalletContext) scenario) async {
    try {
      await _validateEvidence();
    } on Object {
      return 2;
    }
    final checks = <String>[];
    final stages = <Map<String, Object?>>[];
    final report = <String, Object?>{
      'schemaVersion': 1,
      'kind': kind.name,
      'status': 'running',
      'passed': false,
      'productionReady': false,
      'workingDirectory': Directory.current.path,
      'startedAt': DateTime.now().toUtc().toIso8601String(),
      'settings': {
        'generatedDirectory': settings.generatedDirectory,
        'environmentFile': settings.environmentFile,
        'runtimeClasspathFile': settings.runtimeClasspathFile,
        'redisFaultFile': settings.redisFaultFile
      },
      'checks': checks,
      'stages': stages,
      'commands': session.commands,
      'protocolOperations': session.protocolOperations,
      'protocolEvents': session.protocolEvents,
      'protocolObservationBoundary':
          'asynchronous events are recorded separately; no delivery assertion implied'
    };
    var code = 1;
    try {
      await _prepare(report, checks, stages);
      await scenario(_context!);
      session.ensureActive();
      code = 0;
    } on Object catch (failure) {
      if (report['preflightStatus'] != 'passed')
        report['preflightStatus'] = 'failed';
      report['diagnostic'] = failure.runtimeType.toString();
      report['timedOut'] = failure is TimeoutException;
      code =
          failure is NetworkDockerFaultRecoveryFailure || session.safetyFailed
              ? 1
              : session.cancelled
                  ? 130
                  : 1;
    } finally {
      code = await _finalize(report, code);
    }
    return code;
  }

  Future<void> _validateEvidence() async {
    final root = await networkProspectivePath(settings.generatedDirectory);
    final output = await evidence.resolveSymbolicLinks();
    requireAccountWallet(
        !networkPathsOverlap(root, output) &&
            path.equals(evidence.absolute.path, output) &&
            await evidence.list(followLinks: false).isEmpty,
        'evidence must be empty and outside project');
    for (final reference in [settings.environmentFile, settings.redisFaultFile]
        .whereType<String>()) {
      final file = await File(reference).resolveSymbolicLinks();
      requireAccountWallet(
          !path.isWithin(root, file) && !path.isWithin(output, file),
          'external configuration must remain outside project and evidence');
    }
  }

  Future<void> _prepare(Map<String, Object?> report, List<String> checks,
      List<Map<String, Object?>> stages) async {
    session.ensureActive();
    report['preflightStatus'] = 'running';
    report['toolSources'] = await _toolSources();
    final project = await AccountWalletProject.inspect(settings, kind);
    report['project'] = project.report;
    final environment = await AccountWalletEnvironment.load(settings, project);
    session.protectEnvironment(environment.values);
    report['environment'] = environment.report;
    report['preflightStatus'] = 'passed';
    for (final name
        in kind == AccountWalletKind.account ? _accountStages : _walletStages) {
      final selected = switch (name) {
        'monitor-auth-and-initial-reset' ||
        'monitor-ingress-real-outcomes' =>
          project.monitoring,
        'unselected-monitor-no-resource' =>
          project.composition && !project.monitoring,
        'csv-runtime-and-reconnect' => project.config,
        _ => true
      };
      stages.add({
        'stage': name,
        'status': selected ? 'not-executed' : 'not-selected'
      });
    }
    _context = AccountWalletContext(
        settings, project, environment, session, checks, {}, stages);
    report['details'] = _context!.details;
  }

  Future<void> _verifyInputs(Map<String, Object?> report) async {
    if (_context == null) return;
    try {
      requireAccountWallet(
          jsonEncode(await _toolSources()) == jsonEncode(report['toolSources']),
          'tool source changed during acceptance');
      final finalProject = await AccountWalletProject.inspect(settings, kind);
      requireAccountWallet(
          jsonEncode(finalProject.report) ==
              jsonEncode(_context!.project.report),
          'project changed during acceptance');
      final file = settings.environmentFile;
      if (file != null) {
        requireAccountWallet(
            sha256.convert(await readNetworkBytes(file, 65536)).toString() ==
                _context!.environment.report['sha256'],
            'environment file changed during acceptance');
      }
      final faultFile = settings.redisFaultFile;
      final faultReference = _context!.details['redisFaultFile'];
      if (faultFile != null && faultReference is Map) {
        requireAccountWallet(
            sha256
                    .convert(await readNetworkBytes(faultFile, 65536))
                    .toString() ==
                faultReference['sha256'],
            'fault target file changed during acceptance');
      }
      report['readOnlyInputsUnchanged'] = true;
    } on Object {
      report['readOnlyInputsUnchanged'] = false;
      session.cleanupFailures.add(
          'tool, project or protected configuration changed during acceptance');
    }
  }

  Future<int> _finalize(Map<String, Object?> report, int code) async {
    // No outer cancellation race: fault.withPaused and all finally recovery have already completed.
    final fault = _context?.activeFault;
    if (fault != null) {
      _context!.details['redisFault'] = fault.report;
      session.commands.addAll(fault.commands);
    }
    for (final close
        in _context?._closers.reversed ?? <Future<void> Function()>[]) {
      try {
        await close();
      } on Object {
        session.cleanupFailures.add('client cleanup failed');
      }
    }
    try {
      await session.close();
    } on Object {
      session.cleanupFailures.add('evidence or session cleanup failed');
    }
    await _verifyInputs(report);
    return session.writeReportResult(report, code,
        recoveryFailed: fault?.report['restored'] == false);
  }
}

Future<void> accountWalletMain(List<String> args, AccountWalletKind kind,
    Future<void> Function(AccountWalletContext) scenario) async {
  late AccountWalletInvocation invocation;
  try {
    invocation = await AccountWalletInvocation.parse(args, kind);
  } on Object catch (failure) {
    stderr.writeln('ACCOUNT_WALLET_INPUT_REJECTED ${failure.runtimeType}');
    exitCode = 2;
    return;
  }
  final runner = AccountWalletAcceptanceRunner(
      invocation.settings, invocation.evidence, kind);
  final subscription =
      ProcessSignal.sigint.watch().listen((_) => runner.cancel());
  try {
    exitCode = await runner.execute(scenario);
    stdout.writeln(
        'ACCOUNT_WALLET_ACCEPTANCE ${exitCode == 0 ? 'PASSED' : 'FAILED'} report=${path.join(invocation.evidence.path, 'report.json')}');
  } finally {
    await subscription.cancel();
  }
}

/// Tool-owned source fixtures are hashed, never installed into a user project.
Future<String> accountWalletFixture(
    String name, Map<String, Object?> details) async {
  requireAccountWallet(
      name == 'WalletAcceptanceFixture.java', 'unknown trusted fixture');
  final library = await Isolate.resolvePackageUri(Uri.parse(
      'package:prototype_infrastructure/prototype_infrastructure.dart'));
  requireAccountWallet(library != null, 'tool package location unavailable');
  final file = File.fromUri(library!.resolve('../tool/fixtures/$name'));
  final bytes = await readNetworkBytes(file.path, 1024 * 1024);
  details['trustedFixture'] = {
    'source': file.path,
    'sha256': sha256.convert(bytes).toString(),
    'owner': 'tool asset; generated project unchanged'
  };
  return file.path;
}

const _accountStages = [
  'redis-exact-fault-preflight',
  'start-actual-mains',
  'monitor-auth-and-initial-reset',
  'unselected-monitor-no-resource',
  'account-room-and-persistence',
  'csv-runtime-and-reconnect',
  'monitor-ingress-real-outcomes',
  'restart-persistence-and-configured-ttl',
  'redis-exact-fault-and-recovery',
  'shared-rate-limit',
  'natural-shutdown-and-port-release'
];
const _walletStages = [
  'start-actual-mains',
  'account-and-client-authority-boundaries',
  'trusted-wallet-credit-replay-conflict-debit-and-rejection',
  'wallet-query-and-player-isolation',
  'restart-and-durable-replay',
  'natural-shutdown-and-port-release'
];

Future<Map<String, String>> _toolSources() async {
  final library = await Isolate.resolvePackageUri(Uri.parse(
      'package:prototype_infrastructure/prototype_infrastructure.dart'));
  requireAccountWallet(library != null, 'tool package location unavailable');
  final result = <String, String>{};
  for (final item in [
    'tool/account_wallet_acceptance_project.dart',
    'tool/account_wallet_acceptance_session.dart',
    'tool/account_wallet_acceptance_wire.dart',
    'tool/account_ingress_acceptance.dart',
    'tool/run_account_acceptance.dart',
    'tool/run_wallet_acceptance.dart',
    'tool/fixtures/WalletAcceptanceFixture.java',
    'tool/acceptance_managed_project.dart',
    'tool/network_acceptance_config.dart',
    'tool/network_acceptance_docker_fault.dart',
    'lib/src/process_adapter.dart'
  ]) {
    final file = File.fromUri(library!.resolve('../$item'));
    result[item] = sha256
        .convert(await readNetworkBytes(file.path, 4 * 1024 * 1024))
        .toString();
  }
  return result;
}
