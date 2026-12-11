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
import 'network_acceptance_runner.dart';
import 'network_mongo_performance_config.dart';
import 'network_mongo_performance_result.dart';

/// 同URI/数据/并发的有限ABBA工厂比较；只读已构建用户工程，不自动构建或管理外部服务。
class NetworkMongoPerformanceRunner {
  final NetworkMongoPerformanceSettings settings;
  final Directory evidence;
  final IoProcessAdapter processes;
  final File fixture;
  NetworkAcceptanceRunner? _network;
  final _cancel = Completer<void>();
  final _children = <ManagedProcess>[];
  final _pending = <Future<ManagedProcess>>[];
  final _secrets = <String>{};
  final _redactions = <String>{};
  final _checks = <String, Map<String, Object?>>{};
  final _commands = <Map<String, Object?>>[];
  final _results = <Map<String, Object?>>[];
  final _source = <String, Object?>{};
  final _cleanupFailures = <String>[];
  Map<String, String> _environment = {};
  bool _closing = false,
      _secretOutput = false,
      _timedOut = false,
      _nestedFailure = false;
  String? _error;
  final String namespace =
      'acceptance_perf_${List.generate(24, (_) => Random.secure().nextInt(16).toRadixString(16)).join()}';

  NetworkMongoPerformanceRunner(this.settings, this.evidence,
      {this.processes = const IoProcessAdapter(), File? fixture})
      : fixture = fixture ??
            File(path.join(path.dirname(Platform.script.toFilePath()),
                'fixtures', 'NetworkMongoFactoryLoad.java')) {
    for (final label in [
      'source-preconditions',
      'network-contract',
      'dataset-seed',
      for (final concurrency in settings.concurrencies)
        for (final mode in ['legacy-a', 'bounded-a', 'bounded-b', 'legacy-b'])
          'c$concurrency-$mode'
    ]) {
      _checks[label] = {'status': 'not-executed'};
    }
  }
  bool get cancelled => _cancel.isCompleted;

  Future<void> cancel() async {
    if (!cancelled) _cancel.complete();
    await _network?.cancel();
  }

  Future<T> _check<T>(String label, Future<T> Function() action) async {
    if (cancelled)
      throw const NetworkAcceptanceFailure('performance cancelled');
    _checks[label] = {'status': 'running'};
    try {
      final result = await action();
      if (cancelled)
        throw const NetworkAcceptanceFailure('performance cancelled');
      _checks[label] = {'status': 'passed'};
      return result;
    } on Object {
      _checks[label] = {'status': cancelled ? 'cancelled' : 'failed'};
      rethrow;
    }
  }

  Future<int> execute() async {
    var passed = false;
    try {
      await _check('source-preconditions', _prepare);
      await _check('network-contract', () async {
        final folder =
            await Directory(path.join(evidence.path, 'network-contract'))
                .create();
        _network = NetworkAcceptanceRunner(
            NetworkAcceptanceSettings(settings.generatedDirectory,
                environmentFile: settings.environmentFile,
                timeout: settings.timeout),
            folder,
            processes: processes);
        final code = await _network!.execute();
        if (code != 0) {
          _nestedFailure = code != 130;
          throw const NetworkAcceptanceFailure(
              'formal network contract did not pass');
        }
        _source['networkSource'] = _network!.source;
        final actualHash = sha256
            .convert(await readNetworkBytes(settings.environmentFile, 65536))
            .toString();
        if (actualHash != _source['environmentFileSha256'])
          throw const NetworkAcceptanceFailure(
              'provider file changed between preconditions');
      });
      await _check('dataset-seed', () => _java('seed', 'dataset-seed', 1));
      for (final concurrency in settings.concurrencies) {
        for (final mode in ['legacy-a', 'bounded-a', 'bounded-b', 'legacy-b']) {
          final label = 'c$concurrency-$mode';
          await _check(label, () async {
            _results
                .add(await _java(mode.split('-').first, label, concurrency));
          });
        }
      }
      passed = true;
    } on TimeoutException {
      _timedOut = true;
      _error = 'Mongo factory workload deadline exceeded';
    } on NetworkAcceptanceFailure catch (failure) {
      _error = failure.message;
    } on Object catch (failure) {
      _error = 'Mongo factory workload failed ${failure.runtimeType}';
    } finally {
      _closing = true;
      for (final pending in _pending.toList()) {
        try {
          await pending.timeout(const Duration(seconds: 10));
        } on Object {
          _cleanupFailures.add('pending fixture process did not finish');
        }
      }
      for (final child in _children) {
        try {
          await child.stop().timeout(const Duration(seconds: 10));
        } on Object {
          _cleanupFailures.add('fixture process cleanup not confirmed');
        }
        try {
          await child.dispose();
        } on Object {
          _cleanupFailures.add('fixture output disposal not confirmed');
        }
      }
      _secretOutput = _secretOutput ||
          _network?.checks['no-secret-output']?['status'] == 'failed';
      passed = passed &&
          !cancelled &&
          !_secretOutput &&
          !_nestedFailure &&
          _cleanupFailures.isEmpty;
      await _report(passed);
    }
    return _secretOutput || _nestedFailure || _cleanupFailures.isNotEmpty
        ? 1
        : cancelled
            ? 130
            : passed
                ? 0
                : 1;
  }

  Future<void> _prepare() async {
    settings.validate();
    final owner = OwnershipManifest.fromJson(jsonDecode(await readNetworkText(
        path.join(
            settings.generatedDirectory, '.prototype-builder/ownership.json'),
        4 * 1024 * 1024)) as Map<String, dynamic>);
    final blueprint = const BlueprintCodec().decode(await readNetworkText(
        path.join(settings.generatedDirectory, 'blueprint.json'),
        4 * 1024 * 1024));
    final profile =
        NetworkAcceptanceProfile.resolve(owner.profileId, blueprint);
    if (profile.provider != 'mongo')
      throw const NetworkAcceptanceFailure(
          'performance comparison requires exact Mongo network profile');
    final external =
        await File(settings.environmentFile).resolveSymbolicLinks();
    if (networkPathsOverlap(settings.generatedDirectory, external) ||
        networkPathsOverlap(evidence.path, external)) {
      throw const NetworkAcceptanceFailure(
          'provider file must remain outside project and evidence');
    }
    final bytes = await readNetworkBytes(external, 65536);
    _environment = parseNetworkEnvironment(
        utf8.decode(bytes).replaceFirst(RegExp('^\uFEFF'), ''),
        profile.environmentKeys);
    if (!profile.requiredEnvironmentKeys.every(_environment.containsKey))
      throw const NetworkAcceptanceFailure(
          'explicit Mongo URI/database required');
    final uriText = _environment['ZERO_MONGO_URI']!;
    _secrets.add(uriText);
    final uri = Uri.tryParse(uriText);
    if (uri != null && uri.userInfo.contains(':'))
      _secrets.addAll([
        uri.userInfo.split(':').last,
        Uri.decodeComponent(uri.userInfo.split(':').last)
      ]);
    _redactions.addAll(_environment.values);
    _redactions.addAll(_secrets);
    _source['environmentFileReference'] = settings.environmentFile;
    _source['environmentFileSha256'] = sha256.convert(bytes).toString();
    _source['fixtureSha256'] = sha256
        .convert(await readNetworkBytes(fixture.path, 256 * 1024))
        .toString();
    for (final relative in [
      'vendor/zero-data-mongo/src/main/java/group/zn/zero/data/mongo/MongoDataAdapter.java',
      'target/classes/group/zn/zero/data/mongo/MongoDataAdapter.class'
    ]) {
      final file = await File(path.join(settings.generatedDirectory, relative))
          .resolveSymbolicLinks();
      if (!path.isWithin(settings.generatedDirectory, file))
        throw const NetworkAcceptanceFailure(
            'factory source/class escapes project');
      _source[relative] =
          sha256.convert(await readNetworkBytes(file, 1024 * 1024)).toString();
    }
  }

  Future<Map<String, Object?>> _java(
      String mode, String label, int concurrency) async {
    if (cancelled || _closing)
      throw const NetworkAcceptanceFailure('performance cancelled');
    final args = [
      '-Xms256m',
      '-Xmx256m',
      '-XX:+UseG1GC',
      '-Dorg.slf4j.simpleLogger.defaultLogLevel=warn',
      '-cp',
      'target/classes${Platform.isWindows ? ';' : ':'}target/dependency/*',
      fixture.absolute.path,
      mode,
      namespace,
      '$concurrency',
      '${settings.warmupOperations}',
      '${settings.measuredOperations}'
    ];
    final record = <String, Object?>{
      'command': ['java', ...args],
      'workingDirectory': settings.generatedDirectory,
      'label': label,
      'exitCode': null,
      'timedOut': false,
      'log': '$label.log'
    };
    _commands.add(record);
    ManagedProcess? child;
    late Future<ManagedProcess> pending;
    pending = processes
        .start('java', args,
            workingDirectory: settings.generatedDirectory,
            environment:
                networkChildEnvironment(Platform.environment, _environment),
            includeParentEnvironment: false)
        .then((process) async {
      record['pid'] = process.process.pid;
      _children.add(process);
      if (_closing || cancelled)
        await process.stop().timeout(const Duration(seconds: 10));
      return process;
    });
    _pending.add(pending);
    unawaited(pending.then<void>((_) {
      _pending.remove(pending);
    }, onError: (Object _) {
      _pending.remove(pending);
    }));
    try {
      child = await pending.timeout(settings.timeout);
      final code = await Future.any<int>([
        child.exitCode.timeout(settings.timeout),
        _cancel.future.then<int>((_) =>
            throw const NetworkAcceptanceFailure('performance cancelled'))
      ]);
      record['exitCode'] = code;
      if (code != 0)
        throw const NetworkAcceptanceFailure(
            'Mongo factory fixture exited unsuccessfully');
    } on TimeoutException {
      record['timedOut'] = true;
      rethrow;
    } finally {
      if (child != null) {
        var exited = false;
        try {
          record['exitCode'] ??=
              await child.stop().timeout(const Duration(seconds: 10));
          exited = true;
          final raw = [...child.stdoutLines, ...child.stderrLines].join('\n');
          final leaked =
              _secrets.where((secret) => secret.isNotEmpty).any(raw.contains);
          _secretOutput = _secretOutput || leaked;
          final oversized = utf8.encode(raw).length > 65536;
          var safe = raw;
          final redactions = _redactions
              .where((value) => value.isNotEmpty)
              .toList()
            ..sort((a, b) => b.length.compareTo(a.length));
          for (final value in redactions) {
            safe = safe.replaceAll(value, '[REDACTED]');
          }
          await File(path.join(evidence.path, '$label.log')).writeAsString(
              oversized
                  ? utf8.decode(utf8.encode(safe).take(65536).toList(),
                      allowMalformed: true)
                  : safe);
          if (leaked)
            throw const NetworkAcceptanceFailure(
                'credential appeared in raw performance output');
          if (oversized)
            throw const NetworkAcceptanceFailure(
                'fixture output exceeds byte budget');
        } finally {
          try {
            await child.dispose();
          } on Object {
            _cleanupFailures.add('fixture output disposal not confirmed');
          }
          if (exited) _children.remove(child);
        }
      }
    }
    final markers = child.stdoutLines
        .where((line) => line.startsWith('MONGO_FACTORY_LOAD_RESULT '))
        .toList();
    if (markers.length != 1)
      throw const NetworkAcceptanceFailure(
          'missing unique fixture completion result');
    return networkMongoPerformanceResult(
        markers.single.substring('MONGO_FACTORY_LOAD_RESULT '.length),
        mode: mode,
        namespace: namespace,
        concurrency: concurrency,
        warmup: settings.warmupOperations,
        measured: settings.measuredOperations);
  }

  Future<void> _report(bool passed) async {
    final failed =
        _secretOutput || _nestedFailure || _cleanupFailures.isNotEmpty;
    await File(path.join(evidence.path, 'report.json'))
        .writeAsString(const JsonEncoder.withIndent('  ').convert({
      'schema': 'zero.prototype.mongo-factory-performance',
      'schemaVersion': '1.0.0',
      'recordedAtUtc': DateTime.now().toUtc().toIso8601String(),
      'status': failed
          ? 'failed'
          : cancelled
              ? 'cancelled'
              : passed
                  ? 'passed'
                  : 'failed',
      'error': _error,
      'timedOut': _timedOut,
      'rawSecretOutput': _secretOutput,
      'source': _source,
      'checks': _checks,
      'commands': _commands,
      'results': _results,
      'comparisons': networkMongoPerformanceComparison(_results),
      'cleanupFailures': _cleanupFailures,
      'dataset': {
        'namespace': namespace,
        'keyCount': 128,
        'documentTextUtf8Bytes': 256,
        'state': _checks['dataset-seed']!['status'],
        'commitOutcome': _checks['dataset-seed']!['status'] == 'passed'
            ? '128 new documents seeded; retained'
            : _checks['dataset-seed']!['status'] == 'not-executed'
                ? 'not-executed'
                : 'unknown/possibly partial; retain namespace and inspect before any write',
        'ownership':
            'new random task dataset; existing collection refused; retained without deletion'
      },
      'networkContractReport': 'network-contract/report.json',
      'method': {
        'sequencePerConcurrency': ['legacy', 'bounded', 'bounded', 'legacy'],
        'jvm': 'fresh per sample; fixed256MiB/G1; per-JVM warmup',
        'cache': 'warm data cache; Maven cache not used by this command',
        'allocation':
            'measurement business worker threads only; driver monitor/JIT/other threads excluded',
        'budgets':
            'bounded client per-server pool8/maxConnecting2; driver monitors separate; observed business inflight independent'
      },
      'notCovered': [
        'capacity/production SLO',
        'write-heavy or failure-path performance',
        'full JVM allocation',
        'observed driver monitor or connection-pool occupancy',
        'cold server cache or long stability'
      ],
      'productionReady': false,
    }));
  }
}
