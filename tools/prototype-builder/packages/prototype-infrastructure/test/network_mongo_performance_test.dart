import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';
import '../tool/network_acceptance_config.dart';
import '../tool/network_mongo_performance_config.dart';
import '../tool/network_mongo_performance_result.dart';
import '../tool/network_mongo_performance_runner.dart';

void main() {
  test('strict finite settings and immutable worker list', () {
    final value = _settings();
    final parsed = NetworkMongoPerformanceSettings.fromJson(value);
    expect(parsed.concurrencies, [4, 16]);
    expect(parsed.warmupOperations, 1024);
    expect(parsed.measuredOperations, 4096);
    expect(() => parsed.concurrencies.add(8), throwsUnsupportedError);
    for (final changed in [
      {'command': 'private-canary'},
      {'uri': 'private-canary'},
      {'concurrencies': []},
      {
        'concurrencies': [1, 2, 3]
      },
      {
        'concurrencies': [4, 4]
      },
      {
        'concurrencies': [0]
      },
      {
        'concurrencies': [65]
      },
      {
        'concurrencies': ['4']
      },
      {'warmupOperations': 255},
      {'warmupOperations': 65537},
      {'measuredOperations': 1023},
      {'measuredOperations': 65537},
      {'timeoutSeconds': 0},
      {'timeoutSeconds': 301},
      {'generatedDirectory': 'relative'},
      {'environmentFile': 'relative'},
    ]) {
      expect(
          () =>
              NetworkMongoPerformanceSettings.fromJson({...value, ...changed}),
          throwsA(isA<NetworkAcceptanceFailure>().having(
              (error) => error.message,
              'safe reason',
              isNot(contains('private-canary')))));
    }
    expect(
        () => NetworkMongoPerformanceSettings(
                value['generatedDirectory'] as String,
                value['environmentFile'] as String,
                timeout: const Duration(milliseconds: 1500))
            .validate(),
        throwsA(isA<NetworkAcceptanceFailure>()));
  });

  test(
      'fixed results preserve actual URI retry flags for legacy and bound contract for new factory',
      () {
    for (final mode in ['seed', 'legacy', 'bounded']) {
      final result = _parse(_result(mode), mode);
      expect((result['configuredDriver'] as Map)['retryReads'], isFalse);
      expect((result['configuredDriver'] as Map)['retryWrites'], isFalse);
      expect((result['configuredDriver'] as Map)['poolMaxPerServer'],
          mode == 'legacy' ? 100 : 8);
      expect(() => result['password'] = 'ignored', throwsUnsupportedError);
    }
  });

  test(
      'unknown/private/missing fields and invalid measurement cannot enter reports',
      () {
    for (final change in [
      {'password': 'private-canary'},
      {'keyCount': 0},
      {'namespace': 'unowned'},
      {'status': 'skipped'},
      {'measuredOperations': 0},
      {'concurrency': 65},
      {'observedMaxBusinessInFlight': 17},
      {'p50Micros': -1},
      {'p99Micros': 1},
      {'gcCollectionsDuringMeasurement': -1},
      {'javaRuntime': 'private-canary\n'},
      {
        'gcNames': ['x' * 129]
      },
      {
        'driverVersion': {'secret': 'private-canary'}
      },
      {'allocationCoverage': 'x' * 1025},
    ]) {
      expect(
          () => _parse({..._result('bounded'), ...change}, 'bounded'),
          throwsA(isA<NetworkAcceptanceFailure>().having(
              (error) => error.message,
              'safe reason',
              isNot(contains('private-canary')))));
    }
    final wrongPool = _result('bounded');
    (wrongPool['configuredDriver'] as Map)['poolMaxPerServer'] = 100;
    expect(() => _parse(wrongPool, 'bounded'),
        throwsA(isA<NetworkAcceptanceFailure>()));
    final missing = _result('bounded')..remove('gcNames');
    expect(() => _parse(missing, 'bounded'),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(
        () => networkMongoPerformanceResult('private-canary',
            mode: 'bounded',
            namespace: _namespace,
            concurrency: 16,
            warmup: 1024,
            measured: 4096),
        throwsA(isA<NetworkAcceptanceFailure>().having((error) => error.message,
            'safe JSON error', isNot(contains('private-canary')))));
  });

  test(
      'ABBA comparison retains per-sample meaning and does not pool percentiles',
      () {
    Map<String, Object?> sample(String mode, num throughput, num p95) => {
          ..._result(mode),
          'throughputOperationsPerSecond': throughput,
          'p95Micros': p95,
        };
    final results = [
      sample('legacy', 100, 2),
      sample('bounded', 1000, 4),
      sample('bounded', 2000, 8),
      sample('legacy', 200, 6)
    ];
    final summary = networkMongoPerformanceComparison(results).single;
    expect(
        (summary['legacyMean'] as Map)['throughputOperationsPerSecond'], 150);
    expect(
        (summary['boundedMean'] as Map)['throughputOperationsPerSecond'], 1500);
    expect(
        (summary['boundedDividedByLegacy']
            as Map)['throughputOperationsPerSecond'],
        10);
    expect((summary['legacyMean'] as Map)['p95Micros'], 4);
    expect(summary['summaryMethod'], contains('not pooled percentiles'));
    expect(
        networkMongoPerformanceComparison(results.take(3).toList()), isEmpty);
  });

  test(
      'evidence path rejection preserves existing files and never reads provider contents',
      () async {
    final directory = await _temp();
    final root = await Directory(path.join(directory.path, 'project')).create();
    final provider = File(path.join(directory.path, 'external.properties'));
    await provider
        .writeAsString('private-canary-must-not-be-read-by-path-rejection');
    final settings = File(path.join(directory.path, 'settings.json'));
    await settings.writeAsString(jsonEncode(
        {'generatedDirectory': root.path, 'environmentFile': provider.path}));
    final keep = File(path.join(root.path, 'user.txt'));
    await keep.writeAsString('keep');
    for (final output in [
      root.path,
      path.join(root.path, 'inside'),
      directory.path
    ]) {
      final result = await Process.run(Platform.resolvedExecutable, [
        'run',
        'tool/run_network_mongo_performance.dart',
        settings.path,
        output
      ]);
      expect(result.exitCode, 2);
      expect(result.stdout.toString() + result.stderr.toString(),
          isNot(contains('private-canary')));
      expect(await keep.readAsString(), 'keep');
    }
    expect(await Directory(path.join(root.path, 'inside')).exists(), isFalse);
  });

  test(
      'unsupported shared profile fails before provider file read or any process',
      () async {
    final directory = await _temp();
    final root = await Directory(path.join(directory.path, 'project')).create();
    await Directory(path.join(root.path, '.prototype-builder')).create();
    await File(path.join(root.path, '.prototype-builder/ownership.json'))
        .writeAsString(jsonEncode({
      'schema': 'zero.prototype.project-ownership',
      'schemaVersion': '1.0.0',
      'projectId': 'probe',
      'profileId': networkProbeProfileId,
      'files': [
        {'path': 'README.md', 'owner': 'generated', 'sha256': '0' * 64}
      ]
    }));
    final blueprint = const NetworkProbeRequirementUseCase().apply(
        const BlueprintDocument(
            project: ProjectSpec(id: 'probe', name: 'Probe')),
        ['tcp']);
    await File(path.join(root.path, 'blueprint.json'))
        .writeAsString(const BlueprintCodec().encode(blueprint));
    final output =
        await Directory(path.join(directory.path, 'evidence')).create();
    final runner = NetworkMongoPerformanceRunner(
        NetworkMongoPerformanceSettings(
            root.path, path.join(directory.path, 'nonexistent.properties')),
        output);
    expect(await runner.execute(), 1);
    final report = jsonDecode(
        await File(path.join(output.path, 'report.json')).readAsString());
    expect(report['error'],
        'performance comparison requires exact Mongo network profile');
    expect(report['commands'], isEmpty);
    expect(report['checks']['network-contract']['status'], 'not-executed');
  });

  test('nested raw-secret failure remains failed1 after public cancellation',
      () async {
    final directory = await _temp();
    final root = path.join(directory.path, 'project');
    await RepositoryGenerationService().generate(
        repositoryRoot: Directory('../../../..').absolute.path,
        outputDirectory: root,
        blueprint: const NetworkMongoDataRequirementUseCase().apply(
            const BlueprintDocument(
                project: ProjectSpec(
                    id: 'performance-boundary', name: 'Performance boundary')),
            ['tcp']),
        catalog: builtInCatalog());
    for (final relative in [
      'target/classes/group/zn/zero/prototype/NetworkMongoDataMain.class',
      'target/classes/group/zn/zero/data/mongo/MongoDataAdapter.class'
    ]) {
      final file = File(path.join(root, relative));
      await file.parent.create(recursive: true);
      await file.writeAsBytes([0]);
    }
    await Directory(path.join(root, 'target/dependency'))
        .create(recursive: true);
    final provider = File(path.join(directory.path, 'external.properties'));
    await provider.writeAsString(
        'ZERO_MONGO_URI=mongodb://fixture:synthetic-worker-canary@localhost:1/test\nZERO_MONGO_DATABASE=test\n');
    final childScript = File(path.join(directory.path, 'leak.dart'));
    await childScript.writeAsString(
        "import 'dart:io'; Future<void> main() async { print(Platform.environment['ZERO_MONGO_URI']); await stdin.drain<void>(); }");
    final adapter = _ControlledChild(childScript.path);
    final output =
        await Directory(path.join(directory.path, 'evidence')).create();
    final runner = NetworkMongoPerformanceRunner(
        NetworkMongoPerformanceSettings(root, provider.path), output,
        processes: adapter,
        fixture: File('tool/fixtures/NetworkMongoFactoryLoad.java').absolute);
    final running = runner.execute();
    await adapter.started.future.timeout(const Duration(seconds: 15));
    await adapter.child!.waitForOutput(
        (line) => line.text.contains('synthetic-worker-canary'),
        timeout: const Duration(seconds: 5));
    await runner.cancel();
    expect(await running, 1);
    final text =
        await File(path.join(output.path, 'report.json')).readAsString();
    final report = jsonDecode(text);
    expect(report['status'], 'failed');
    expect(report['rawSecretOutput'], isTrue);
    expect(report['checks']['dataset-seed']['status'], 'not-executed');
    expect(report['commands'], isEmpty);
    expect(text, isNot(contains('synthetic-worker-canary')));
    expect(
        await File(path.join(output.path, 'network-contract/normal.log'))
            .readAsString(),
        '[REDACTED]');
    expect(await adapter.child!.exitCode, isNotNull);
  });
}

Map<String, Object?> _settings() => {
      'generatedDirectory': path.join(Directory.systemTemp.path, 'project'),
      'environmentFile':
          path.join(Directory.systemTemp.path, 'external.properties')
    };
const _namespace = 'acceptance_perf_0123456789abcdef01234567';
Map<String, Object?> _result(String mode) => {
      'mode': mode,
      'namespace': _namespace,
      'keyCount': 128,
      'documentTextUtf8Bytes': 256,
      'driverVersion': '5.9.2',
      'configurationSource': 'actual locked driver',
      'clientCreationMicros': 5.0,
      'configuredDriver': {
        'retryReads': false,
        'retryWrites': false,
        'operationTimeoutMillis': mode == 'legacy' ? null : 2000,
        'serverSelectionTimeoutMillis': 2000,
        'socketConnectTimeoutMillis': 2000,
        'socketReadTimeoutMillis': 2000,
        'poolMaxPerServer': mode == 'legacy' ? 100 : 8,
        'poolMinPerServer': 0,
        'poolMaxConnectingPerServer': 2,
        'poolMaxWaitMillis': 2000
      },
      'driverMonitorConnections': 'not-measured',
      'javaRuntime': '21',
      'javaVendor': 'test',
      'vmName': 'test',
      'osName': 'test',
      'osArch': 'amd64',
      'availableProcessors': 8,
      'maxHeapBytes': 268435456,
      'gcNames': ['G1 Young Generation'],
      'workload': 'readonly',
      'status': mode == 'seed' ? 'seeded-new-dataset' : 'passed',
      if (mode != 'seed') ...{
        'concurrency': 16,
        'warmupOperations': 1024,
        'measuredOperations': 4096,
        'elapsedSeconds': 2.0,
        'throughputOperationsPerSecond': 2048.0,
        'p50Micros': 1.0,
        'p95Micros': 2.0,
        'p99Micros': 3.0,
        'businessThreadAllocatedBytes': 8192,
        'businessThreadAllocatedBytesPerOperation': 2.0,
        'allocationCoverage': 'business worker threads only',
        'gcCollectionsDuringMeasurement': 0,
        'gcCollectionMillisDuringMeasurement': 0,
        'observedMaxBusinessInFlight': 16,
        'configuredBusinessInFlight': 16,
        'latencyDefinition': 'nearest rank',
        'firstProviderProbeMicros': 8.0
      }
    };
Map<String, Object?> _parse(Map<String, Object?> value, String mode) =>
    networkMongoPerformanceResult(jsonEncode(value),
        mode: mode,
        namespace: _namespace,
        concurrency: 16,
        warmup: 1024,
        measured: 4096);

Future<Directory> _temp() async {
  final result =
      await Directory.systemTemp.createTemp('zero-mongo-performance-');
  addTearDown(() async {
    expect(
        path.isWithin(Directory.systemTemp.absolute.path, result.absolute.path),
        isTrue);
    await result.delete(recursive: true);
  });
  return result;
}

class _ControlledChild extends IoProcessAdapter {
  final String script;
  final started = Completer<void>();
  ManagedProcess? child;
  _ControlledChild(this.script);
  @override
  Future<ManagedProcess> start(String executable, List<String> arguments,
      {required String workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true}) async {
    child = await super.start(Platform.resolvedExecutable, [script],
        workingDirectory: workingDirectory,
        environment: environment,
        includeParentEnvironment: includeParentEnvironment);
    started.complete();
    return child!;
  }
}
