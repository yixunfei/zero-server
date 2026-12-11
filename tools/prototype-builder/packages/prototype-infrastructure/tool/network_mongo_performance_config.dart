import 'dart:convert';
import 'network_acceptance_config.dart';

/// 有限读负载设置；只引用已构建工程和外部provider文件，不接收URI/命令/JVM选项。
class NetworkMongoPerformanceSettings {
  final String generatedDirectory;
  final String environmentFile;
  final List<int> concurrencies;
  final int warmupOperations;
  final int measuredOperations;
  final Duration timeout;
  NetworkMongoPerformanceSettings(this.generatedDirectory, this.environmentFile,
      {List<int> concurrencies = const [4, 16],
      this.warmupOperations = 1024,
      this.measuredOperations = 4096,
      this.timeout = const Duration(seconds: 40)})
      : concurrencies = List.unmodifiable(concurrencies);

  static Future<NetworkMongoPerformanceSettings> load(String file) async =>
      NetworkMongoPerformanceSettings.fromJson(
          jsonDecode(await readNetworkText(file, 65536)));

  factory NetworkMongoPerformanceSettings.fromJson(Object? value) {
    const keys = {
      'generatedDirectory',
      'environmentFile',
      'concurrencies',
      'warmupOperations',
      'measuredOperations',
      'timeoutSeconds'
    };
    if (value is! Map || value.keys.any((key) => !keys.contains(key))) {
      throw const NetworkAcceptanceFailure(
          'invalid performance settings fields');
    }
    final workers = value['concurrencies'] ?? [4, 16];
    final warm = value['warmupOperations'] ?? 1024;
    final measure = value['measuredOperations'] ?? 4096;
    final seconds = value['timeoutSeconds'] ?? 40;
    if (workers is! List ||
        workers.isEmpty ||
        workers.length > 2 ||
        workers.any((n) => n is! int || n < 1 || n > 64) ||
        workers.toSet().length != workers.length ||
        warm is! int ||
        warm < 256 ||
        warm > 65536 ||
        measure is! int ||
        measure < 1024 ||
        measure > 65536 ||
        seconds is! int ||
        seconds < 1 ||
        seconds > 300) {
      throw const NetworkAcceptanceFailure(
          'performance budget outside explicit limits');
    }
    return NetworkMongoPerformanceSettings(
        absoluteNetworkPath(value['generatedDirectory']),
        absoluteNetworkPath(value['environmentFile']),
        concurrencies: List.unmodifiable(workers.cast<int>()),
        warmupOperations: warm,
        measuredOperations: measure,
        timeout: Duration(seconds: seconds));
  }

  /// 公开构造入口同样遵守JSON入口的预算，不允许绕过边界。
  void validate() {
    if (timeout.inMicroseconds !=
        timeout.inSeconds * Duration.microsecondsPerSecond) {
      throw const NetworkAcceptanceFailure(
          'performance timeout uses whole seconds');
    }
    NetworkMongoPerformanceSettings.fromJson({
      'generatedDirectory': generatedDirectory,
      'environmentFile': environmentFile,
      'concurrencies': concurrencies,
      'warmupOperations': warmupOperations,
      'measuredOperations': measuredOperations,
      'timeoutSeconds': timeout.inSeconds,
    });
  }
}
