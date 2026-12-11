import 'dart:convert';
import 'network_acceptance_config.dart';

/// 只接受固定夹具的有界结构；未知字段/非有限指标不能进入证据报告。
Map<String, Object?> networkMongoPerformanceResult(String text,
    {required String mode,
    required String namespace,
    required int concurrency,
    required int warmup,
    required int measured}) {
  if (!const {'seed', 'legacy', 'bounded'}.contains(mode)) {
    throw const NetworkAcceptanceFailure('unknown fixed performance mode');
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    throw const NetworkAcceptanceFailure('invalid performance result JSON');
  }
  if (decoded is! Map<String, dynamic>) {
    throw const NetworkAcceptanceFailure(
        'performance result must be an object');
  }
  final Map<String, dynamic> value = decoded;
  const common = {
    'mode',
    'namespace',
    'keyCount',
    'documentTextUtf8Bytes',
    'driverVersion',
    'configurationSource',
    'clientCreationMicros',
    'configuredDriver',
    'driverMonitorConnections',
    'javaRuntime',
    'javaVendor',
    'vmName',
    'osName',
    'osArch',
    'availableProcessors',
    'maxHeapBytes',
    'gcNames',
    'workload',
    'status'
  };
  const metrics = {
    'concurrency',
    'warmupOperations',
    'measuredOperations',
    'elapsedSeconds',
    'throughputOperationsPerSecond',
    'p50Micros',
    'p95Micros',
    'p99Micros',
    'businessThreadAllocatedBytes',
    'businessThreadAllocatedBytesPerOperation',
    'allocationCoverage',
    'gcCollectionsDuringMeasurement',
    'gcCollectionMillisDuringMeasurement',
    'observedMaxBusinessInFlight',
    'configuredBusinessInFlight',
    'latencyDefinition',
    'firstProviderProbeMicros'
  };
  if (value.keys.any((key) =>
          !{...common, if (mode != 'seed') ...metrics}.contains(key)) ||
      !value.keys
          .toSet()
          .containsAll({...common, if (mode != 'seed') ...metrics}) ||
      value['mode'] != mode ||
      value['namespace'] != namespace ||
      value['keyCount'] != 128 ||
      value['documentTextUtf8Bytes'] != 256 ||
      value['status'] != (mode == 'seed' ? 'seeded-new-dataset' : 'passed')) {
    throw const NetworkAcceptanceFailure(
        'invalid fixed Mongo performance result');
  }
  if (value['clientCreationMicros'] is! num ||
      !(value['clientCreationMicros'] as num).isFinite ||
      value['clientCreationMicros'] <= 0) {
    throw const NetworkAcceptanceFailure('invalid factory creation metric');
  }
  for (final entry in value.entries) {
    final item = entry.value;
    if (item is String &&
        (utf8.encode(item).length > 1024 ||
            RegExp(r'[\r\n\x00]').hasMatch(item))) {
      throw const NetworkAcceptanceFailure(
          'performance metadata exceeds budget');
    }
  }
  const strings = {
    'configurationSource',
    'driverMonitorConnections',
    'javaRuntime',
    'javaVendor',
    'vmName',
    'osName',
    'osArch',
    'workload'
  };
  if (strings.any(
          (key) => value[key] is! String || (value[key] as String).isEmpty) ||
      (value['driverVersion'] != null && value['driverVersion'] is! String) ||
      value['availableProcessors'] is! int ||
      value['availableProcessors'] < 1 ||
      value['availableProcessors'] > 4096 ||
      value['maxHeapBytes'] is! int ||
      value['maxHeapBytes'] <= 0 ||
      value['gcNames'] is! List ||
      (value['gcNames'] as List).isEmpty ||
      (value['gcNames'] as List).length > 8 ||
      (value['gcNames'] as List).any((name) =>
          name is! String ||
          utf8.encode(name).length > 128 ||
          RegExp(r'[\r\n\x00]').hasMatch(name))) {
    throw const NetworkAcceptanceFailure('invalid Mongo performance metadata');
  }
  final config = value['configuredDriver'];
  const configKeys = {
    'retryReads',
    'retryWrites',
    'operationTimeoutMillis',
    'serverSelectionTimeoutMillis',
    'socketConnectTimeoutMillis',
    'socketReadTimeoutMillis',
    'poolMaxPerServer',
    'poolMinPerServer',
    'poolMaxConnectingPerServer',
    'poolMaxWaitMillis'
  };
  if (config is! Map ||
      config.length != configKeys.length ||
      config.keys.any((key) => !configKeys.contains(key)) ||
      config['retryReads'] is! bool ||
      config['retryWrites'] is! bool ||
      config.entries
          .where((entry) => !const {
                'retryReads',
                'retryWrites',
                'operationTimeoutMillis'
              }.contains(entry.key))
          .any((entry) =>
              entry.value is! num ||
              !(entry.value as num).isFinite ||
              entry.value < 0) ||
      (config['operationTimeoutMillis'] != null &&
          (config['operationTimeoutMillis'] is! int ||
              config['operationTimeoutMillis'] < 0))) {
    throw const NetworkAcceptanceFailure(
        'invalid actual Mongo driver configuration');
  }
  if (mode != 'legacy' &&
      (config['poolMaxPerServer'] != 8 ||
          config['poolMaxConnectingPerServer'] != 2 ||
          config['retryReads'] != false ||
          config['retryWrites'] != false ||
          config['operationTimeoutMillis'] != 2000)) {
    throw const NetworkAcceptanceFailure(
        'bounded factory configuration differs from committed contract');
  }
  if (mode != 'seed') {
    const positive = {
      'elapsedSeconds',
      'throughputOperationsPerSecond',
      'p50Micros',
      'p95Micros',
      'p99Micros',
      'firstProviderProbeMicros'
    };
    const nonnegative = {
      'businessThreadAllocatedBytes',
      'businessThreadAllocatedBytesPerOperation',
      'gcCollectionsDuringMeasurement',
      'gcCollectionMillisDuringMeasurement'
    };
    if (value['concurrency'] != concurrency ||
        value['warmupOperations'] != warmup ||
        value['measuredOperations'] != measured ||
        value['configuredBusinessInFlight'] != concurrency ||
        value['observedMaxBusinessInFlight'] is! int ||
        value['observedMaxBusinessInFlight'] < 1 ||
        value['observedMaxBusinessInFlight'] > concurrency ||
        positive.any((key) =>
            value[key] is! num ||
            !(value[key] as num).isFinite ||
            value[key] <= 0) ||
        nonnegative.any((key) =>
            value[key] is! num ||
            !(value[key] as num).isFinite ||
            value[key] < 0) ||
        value['p50Micros'] > value['p95Micros'] ||
        value['p95Micros'] > value['p99Micros']) {
      throw const NetworkAcceptanceFailure('invalid Mongo measured metrics');
    }
  }
  return Map<String, Object?>.unmodifiable(value);
}

/// 各并发仅汇总完整ABBA的两个fresh-JVM样本；分位数取样本均值，不伪称合并分位。
List<Map<String, Object?>> networkMongoPerformanceComparison(
    List<Map<String, Object?>> results) {
  final comparisons = <Map<String, Object?>>[];
  for (final concurrency
      in results.map((value) => value['concurrency']).toSet()) {
    final legacy = results
        .where((value) =>
            value['concurrency'] == concurrency && value['mode'] == 'legacy')
        .toList();
    final bounded = results
        .where((value) =>
            value['concurrency'] == concurrency && value['mode'] == 'bounded')
        .toList();
    if (legacy.length != 2 || bounded.length != 2) continue;
    num mean(List<Map<String, Object?>> values, String key) =>
        values.map((value) => value[key] as num).reduce((a, b) => a + b) /
        values.length;
    const fields = [
      'clientCreationMicros',
      'firstProviderProbeMicros',
      'throughputOperationsPerSecond',
      'p50Micros',
      'p95Micros',
      'p99Micros',
      'businessThreadAllocatedBytesPerOperation',
      'gcCollectionsDuringMeasurement',
      'gcCollectionMillisDuringMeasurement'
    ];
    final oldMeans = {for (final field in fields) field: mean(legacy, field)};
    final newMeans = {for (final field in fields) field: mean(bounded, field)};
    comparisons.add({
      'concurrency': concurrency,
      'samplesPerMode': 2,
      'summaryMethod':
          'arithmetic mean of sample metrics; latency values are not pooled percentiles',
      'legacyMean': oldMeans,
      'boundedMean': newMeans,
      'boundedDividedByLegacy': {
        for (final field in fields.take(7))
          field:
              oldMeans[field] == 0 ? null : newMeans[field]! / oldMeans[field]!
      },
    });
  }
  return List.unmodifiable(comparisons);
}
