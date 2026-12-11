import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'acceptance_managed_project.dart';
import 'network_acceptance_config.dart';
import 'network_acceptance_docker_fault.dart';

void requireOwner(bool condition, String message) {
  if (!condition) throw NetworkAcceptanceFailure(message);
}

/// 仅两个精确owner组合；设置只有外部引用，不接受秘密或任意命令。
class OwnerAcceptanceConfig {
  final String providerDirectory;
  final String callerDirectory;
  final Map<String, String> configurations;
  final Map<String, String> negatives;
  final Duration timeout;
  final bool controlled;
  final NetworkDockerFaultTarget? kafka;
  final String? adminProperties;
  final String? providerPrincipal;

  const OwnerAcceptanceConfig(
      this.providerDirectory,
      this.callerDirectory,
      this.configurations,
      this.negatives,
      this.timeout,
      this.controlled,
      this.kafka,
      this.adminProperties,
      this.providerPrincipal);

  static Future<OwnerAcceptanceConfig> load(String file) async {
    final raw = jsonDecode(await readNetworkText(file, 65536));
    requireOwner(raw is Map<String, dynamic>, 'settings object required');
    final map = raw as Map<String, dynamic>;
    requireOwner(
        map.keys.every(const {
          'providerDirectory',
          'callerDirectory',
          'configurations',
          'negativeConfigurations',
          'timeoutSeconds',
          'controlled',
          'kafka'
        }.contains),
        'unknown settings key');
    final configurations = _references(map['configurations'],
        const {'providerA', 'providerB', 'callerA', 'callerB', 'claimA'},
        required: true);
    final negatives = _references(map['negativeConfigurations'] ?? {}, const {
      'expired',
      'unknown-key',
      'unreachable-database',
      'wrong-password',
      'untrusted',
      'caller-cannot-provide',
      'wrong-hmac',
      'wrong-subject',
      'nacos-wrong-password',
      'nacos-unreachable'
    });
    final seconds = map['timeoutSeconds'] ?? 60;
    requireOwner(seconds is int && seconds >= 10 && seconds <= 300,
        'timeoutSeconds must be 10..300');
    final controlled = map['controlled'] ?? false;
    requireOwner(controlled is bool, 'controlled must be boolean');
    NetworkDockerFaultTarget? target;
    String? admin;
    String? principal;
    if (map['kafka'] != null) {
      final kafka = map['kafka'];
      requireOwner(
          kafka is Map &&
              kafka.keys.toSet().difference(const {
                'target',
                'adminProperties',
                'providerPrincipal'
              }).isEmpty &&
              kafka.length == 3,
          'strict Kafka fault reference required');
      target = NetworkDockerFaultTarget.fromJson(kafka['target']);
      admin = kafka['adminProperties'] as String?;
      principal = kafka['providerPrincipal'] as String?;
      requireOwner(
          admin != null &&
              RegExp(r'^/[A-Za-z0-9_./-]{1,240}$').hasMatch(admin) &&
              !admin.split('/').contains('..'),
          'container admin file reference invalid');
      requireOwner(
          principal != null &&
              RegExp(r'^User:[A-Za-z0-9_-]{1,64}$').hasMatch(principal),
          'provider principal invalid');
    }
    return OwnerAcceptanceConfig(
        absoluteNetworkPath(map['providerDirectory']),
        absoluteNetworkPath(map['callerDirectory']),
        configurations,
        negatives,
        Duration(seconds: seconds),
        controlled as bool,
        target,
        admin,
        principal);
  }

  static Map<String, String> _references(Object? raw, Set<String> allowed,
      {bool required = false}) {
    requireOwner(raw is Map && raw.keys.every(allowed.contains),
        'invalid configuration references');
    final map = raw as Map;
    requireOwner(!required || map.keys.toSet().containsAll(allowed),
        'all role references required');
    return {
      for (final entry in map.entries)
        entry.key as String: absoluteNetworkPath(entry.value)
    };
  }
}

/// 专项只接受无转义的UTF-8 key=value子集；真实Java仍作最终配置/认证校验。
Future<Map<String, String>> readOwnerProperties(String file) async {
  final text = await readNetworkText(file, 65536);
  final result = <String, String>{};
  for (final raw in const LineSplitter().convert(text)) {
    if (raw.trim().isEmpty || raw.trimLeft().startsWith('#')) continue;
    final split = raw.indexOf('=');
    requireOwner(
        split > 0 && !raw.contains('\\'), 'simple UTF-8 properties required');
    final key = raw.substring(0, split).trim();
    requireOwner(!result.containsKey(key), 'duplicate configuration key');
    result[key] = raw.substring(split + 1).trim();
  }
  return result;
}

/// 读取引用用于一致性/泄密检查，不回显配置、密码、HMAC或JAAS。
Future<Map<String, String>> inspectOwnerMaterial(
    String file,
    List<String> secrets,
    Map<String, Object?> report,
    List<String> forbiddenRoots) async {
  Future<String> outside(String value) async {
    final resolved =
        await File(absoluteNetworkPath(value)).resolveSymbolicLinks();
    requireOwner(
        forbiddenRoots.every((root) => !networkPathsOverlap(root, resolved)),
        'security materials must remain outside projects and evidence');
    return resolved;
  }

  final actual = await outside(file);
  final values = await readOwnerProperties(actual);
  report.addAll({
    'reference': actual,
    'sha256':
        sha256.convert(await readAcceptanceBytes(actual, 65536)).toString()
  });
  for (final key in ['databasePasswordFile', 'hmacKeyFile']) {
    final value = values[key];
    if (value == null) continue;
    final bytes = await readAcceptanceBytes(
        await outside(value), key == 'hmacKeyFile' ? 32 : 512);
    if (key == 'hmacKeyFile') {
      requireOwner(bytes.length == 32, '32-byte HMAC reference required');
      secrets.addAll([
        base64.encode(bytes),
        base64Url.encode(bytes),
        bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()
      ]);
    } else {
      final password = utf8.decode(bytes).trim();
      requireOwner(password.length >= 16, 'external password required');
      secrets.add(password);
    }
  }
  if (values['kafkaPropertiesFile'] case final String kafka) {
    final props = await readOwnerProperties(await outside(kafka));
    final jaas = props['sasl.jaas.config'] ?? '';
    final passwords = RegExp(r'password\s*=\s*"([^"]+)"').allMatches(jaas);
    for (final match in passwords) secrets.add(match[1]!);
    if (jaas.isNotEmpty) secrets.add(jaas);
    final trust = props['ssl.truststore.location'];
    if (trust != null) await outside(trust);
  }
  if (values['nacosPropertiesFile'] case final String nacos) {
    final props = await readOwnerProperties(await outside(nacos));
    if (props['passwordFile'] case final String password) {
      secrets.add(utf8
          .decode(await readAcceptanceBytes(await outside(password), 512))
          .trim());
    }
  }
  return values;
}
