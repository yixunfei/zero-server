import 'dart:convert';

import 'package:path/path.dart' as path;

import 'network_acceptance_config.dart';

/// RPC专项的非敏感参数；不接受密码、任意命令或隐式Docker目标。
class RpcAcceptanceConfig {
  final String providerDirectory;
  final String callerDirectory;
  final String providerConfig;
  final String callerConfig;
  final Duration timeout;
  final Map<String, String> negativeConfigs;
  final Map<String, String>? fault;

  RpcAcceptanceConfig.fromJson(Map<String, dynamic> json)
      : providerDirectory = _absolute(json['providerDirectory']),
        callerDirectory = _absolute(json['callerDirectory']),
        providerConfig = _absolute(json['providerConfig']),
        callerConfig = _absolute(json['callerConfig']),
        timeout = _timeout(json['timeoutSeconds']),
        negativeConfigs = _negative(json['negativeConfigs']),
        fault = _fault(json['fault']) {
    if (json.keys.toSet().difference({
      'providerDirectory',
      'callerDirectory',
      'providerConfig',
      'callerConfig',
      'timeoutSeconds',
      'negativeConfigs',
      'fault'
    }).isNotEmpty) throw const FormatException('unknown acceptance field');
    if (path.equals(providerDirectory, callerDirectory) ||
        path.isWithin(providerDirectory, callerDirectory) ||
        path.isWithin(callerDirectory, providerDirectory)) {
      throw const FormatException('independent project directories required');
    }
  }

  static Future<RpcAcceptanceConfig> load(String file) async {
    return RpcAcceptanceConfig.fromJson(
        jsonDecode(await readNetworkText(file, 32768)) as Map<String, dynamic>);
  }

  static String _absolute(Object? value) {
    if (value is! String ||
        value.isEmpty ||
        !path.isAbsolute(value) ||
        RegExp(r'[\r\n\x00]').hasMatch(value)) {
      throw const FormatException('absolute path required');
    }
    return path.normalize(value);
  }

  static Duration _timeout(Object? value) {
    if (value is! int || value < 1 || value > 300)
      throw const FormatException('timeoutSeconds must be 1..300');
    return Duration(seconds: value);
  }

  static Map<String, String> _negative(Object? value) {
    if (value == null) return const {};
    if (value is! Map ||
        value.keys.toSet().difference({
          'wrong-key',
          'untrusted',
          'wrong-password',
          'expired',
          'hostname-mismatch'
        }).isNotEmpty) throw const FormatException('invalid negativeConfigs');
    return Map.unmodifiable(
        value.map((key, value) => MapEntry(key as String, _absolute(value))));
  }

  static Map<String, String>? _fault(Object? value) {
    if (value == null) return null;
    const keys = {'context', 'containerId', 'composeProject', 'composeService'};
    if (value is! Map ||
        value.keys.toSet().difference(keys).isNotEmpty ||
        !value.keys.toSet().containsAll(keys) ||
        value.values.any((v) => v is! String)) {
      throw const FormatException('explicit fault identity required');
    }
    final result = Map<String, String>.from(value);
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(result['containerId']!) ||
        result.values.any((v) => !RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(v))) {
      throw const FormatException('invalid fault identity');
    }
    return Map.unmodifiable(result);
  }
}
