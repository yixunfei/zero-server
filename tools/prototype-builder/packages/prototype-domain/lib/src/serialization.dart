import 'dart:convert';

import 'architecture_port.dart';
import 'models.dart';
import 'module_instance.dart';
import 'operation_contract.dart';

class BlueprintSchemaException implements Exception {
  final String message;
  const BlueprintSchemaException(this.message);
  @override
  String toString() => 'BlueprintSchemaException: $message';
}

class BlueprintCodec {
  static const schema = 'zero.prototype.blueprint';
  static const supportedMajor = 2;
  static const _documentFields = {
    'schema',
    'schemaVersion',
    'catalogVersion',
    'project',
    'requirements',
    'architecture',
    'selections',
    'configuration',
    'contracts',
    'bindings',
    'artifacts',
    'repositories',
    'decisions',
    'openQuestions',
    'extensions',
    'editorView',
    'composition',
  };
  static final _architectureFields = {
    ...const ArchitectureBlueprint().toJson().keys,
    'moduleInstances',
    'ports',
    'dataScopes',
  };

  const BlueprintCodec();

  /// 编码前检查持久化边界；拒绝秘密真值和不可迁移来源，不修改输入。
  /// 凭据只保留引用，错误仅指出结构位置，不回显被拒绝的值。
  String encode(BlueprintDocument blueprint, {CompositionPlan? composition}) {
    final normalized = _normalize(blueprint.toJson(composition: composition));
    _validatePersistence(normalized);
    return const JsonEncoder.withIndent('  ').convert(normalized);
  }

  BlueprintDocument decode(String source) {
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      // FormatException.toString 含原始JSON片段，不能把潜在秘密带入UI/普通日志。
      throw const BlueprintSchemaException('蓝图 JSON 格式无效，请检查语法。');
    }
    if (decoded is! Map) throw const BlueprintSchemaException('顶层 JSON 必须是对象');
    final map = Map<String, dynamic>.from(decoded);
    _validatePersistence(map);
    if (map.keys.any((key) => !_documentFields.contains(key))) {
      throw const BlueprintSchemaException('蓝图含未知顶层字段，不能静默省略。');
    }
    final architecture = map['architecture'];
    if (architecture is Map &&
        architecture.keys.any((key) => !_architectureFields.contains(key))) {
      throw const BlueprintSchemaException('蓝图含未知架构集合，不能静默省略。');
    }
    try {
      return BlueprintDocument.fromJson(map);
    } on FormatException catch (failure) {
      throw BlueprintSchemaException(failure.message);
    }
  }

  /// 仅规范内部结构，供比较和先脱敏后导出的资料包使用。
  /// 此操作不构成可安全持久化的证明；落盘仍须经过 encode/decode 检查。
  Map<String, dynamic> normalize(
    BlueprintDocument blueprint, {
    CompositionPlan? composition,
  }) =>
      _normalize(blueprint.toJson(composition: composition));

  void _validatePersistence(Map<String, dynamic> document) {
    _validateHeader(document);
    _rejectSensitiveValues(document, path: r'$');
    for (final collection in ['artifacts', 'repositories']) {
      final sources = document[collection];
      if (sources is! List) continue;
      for (var index = 0; index < sources.length; index++) {
        final source = sources[index];
        if (source is! Map) continue;
        for (final field in ['relativeRoot', 'url']) {
          final location = source[field];
          if (location is String &&
              (RegExp(r'^(?:[A-Za-z]:|[\\/])').hasMatch(location) ||
                  location.toLowerCase().startsWith('file:'))) {
            throw BlueprintSchemaException(
                '蓝图不能保存本机绝对来源路径: \$.$collection[$index].$field');
          }
        }
      }
    }
  }

  void _validateHeader(Map<String, dynamic> map) {
    if (map['schema'] != schema)
      throw const BlueprintSchemaException('不支持的蓝图 schema。');
    final version = map['schemaVersion'];
    if (version is! String || !RegExp(r'^\d+\.\d+\.\d+$').hasMatch(version))
      throw const BlueprintSchemaException('schemaVersion 必须是 semver');
    final major = int.parse(version.split('.').first);
    if (major != 1 && version != ModuleInstanceSpec.schemaVersion)
      throw BlueprintSchemaException('不支持的 schema 主版本: $major');
    final architecture = map['architecture'];
    if (architecture is Map && architecture.containsKey('moduleInstances')) {
      if (version != ModuleInstanceSpec.schemaVersion) {
        throw const BlueprintSchemaException('模块实例需要 schema 2.0.0。');
      }
      if (architecture['moduleInstances'] is! List) {
        throw const BlueprintSchemaException('moduleInstances 必须是数组。');
      }
    }
    if (architecture is Map) {
      if (architecture.containsKey('dataScopes') &&
          (version != ModuleInstanceSpec.schemaVersion ||
              architecture['dataScopes'] is! List)) {
        throw const BlueprintSchemaException(
            'dataScopes 需要 schema 2.0.0 且必须是数组。');
      }
      if (architecture.containsKey('ports') && architecture['ports'] is! List) {
        throw const BlueprintSchemaException('ports 必须是数组。');
      }
      final links = architecture['links'];
      final hasPortLink = links is List &&
          links.any((link) =>
              link is Map &&
              link['attributes'] is Map &&
              link['attributes']['kind'] == ArchitecturePortLink.kind);
      if (version != ModuleInstanceSpec.schemaVersion &&
          (architecture.containsKey('ports') || hasPortLink)) {
        throw const BlueprintSchemaException('设计端口和端口关系需要 schema 2.0.0。');
      }
      final protocols = architecture['protocols'];
      if (version != ModuleInstanceSpec.schemaVersion &&
          protocols is List &&
          protocols.any((protocol) =>
              protocol is Map &&
              protocol['attributes'] is Map &&
              protocol['attributes']['kind'] == OperationContract.kind)) {
        throw const BlueprintSchemaException('操作契约需要 schema 2.0.0。');
      }
    }
  }

  void _rejectSensitiveValues(Object? value, {required String path}) {
    if (value is Map) {
      // ConfigValue 把秘密藏在 value 而非秘密键名下，导入也必须遵守界面约束。
      final fieldPath = value['path'];
      if (value['value'] != null &&
          (value['sensitive'] == true ||
              (fieldPath is String &&
                  value['type'] is String &&
                  _isSecretConfigurationPath(fieldPath)))) {
        throw BlueprintSchemaException('禁止在蓝图保存真实敏感值: $path.value');
      }
      for (final entry in value.entries) {
        final key = entry.key.toString().toLowerCase();
        if (key.contains('password') ||
            key.contains('token') ||
            key == 'secret' ||
            key.contains('privatekey') ||
            const {'apikey', 'clientsecret', 'secretkey', 'privatekey'}
                .contains(key.replaceAll(RegExp(r'[^a-z]'), '')))
          throw BlueprintSchemaException('禁止在蓝图保存真实敏感值: $path.${entry.key}');
        if (key == 'url' && entry.value is String) {
          _rejectEmbeddedCredentials(
              entry.value as String, '$path.${entry.key}');
        }
        _rejectSensitiveValues(entry.value, path: '$path.${entry.key}');
      }
    } else if (value is List) {
      for (var index = 0; index < value.length; index++) {
        _rejectSensitiveValues(value[index], path: '$path[$index]');
      }
    } else if (value is String &&
        RegExp(r'^(?:jdbc:)?[A-Za-z][A-Za-z0-9+.-]*://').hasMatch(value)) {
      _rejectEmbeddedCredentials(value, path);
    }
  }

  bool _isSecretConfigurationPath(String path) {
    final leaf =
        path.split('.').last.replaceAll(RegExp(r'[^A-Za-z]'), '').toLowerCase();
    // 只识别秘密槽位；password.hashProfile、token.ttl 等策略字段仍是普通设计。
    return RegExp(
            r'(?:password|passwd|pwd|token|secret|apikey|privatekey|credential)$')
        .hasMatch(leaf);
  }

  void _rejectEmbeddedCredentials(String value, String path) {
    final location = value.startsWith('jdbc:') ? value.substring(5) : value;
    final uri = Uri.tryParse(location);
    if (uri == null) {
      throw BlueprintSchemaException('来源地址格式无效: $path');
    }
    const sensitiveKey = r'(?:token|password|secret|api[_-]?key|credential)';
    try {
      if (uri.userInfo.isNotEmpty ||
          uri.queryParameters.keys.any(
            (key) => RegExp(sensitiveKey, caseSensitive: false).hasMatch(key),
          )) {
        throw BlueprintSchemaException('蓝图不能保存内嵌凭据的地址: $path');
      }
    } on FormatException {
      throw BlueprintSchemaException('来源地址格式无效: $path');
    }
  }

  dynamic _normalize(dynamic value) {
    if (value is Map) {
      final entries = value.entries
          .map(
            (entry) => MapEntry(entry.key.toString(), _normalize(entry.value)),
          )
          .toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      return <String, dynamic>{
        for (final entry in entries) entry.key: entry.value,
      };
    }
    if (value is List) {
      final normalized = value.map(_normalize).toList();
      if (normalized.every(
        (item) => item is Map && item.containsKey('id'),
      )) {
        normalized.sort(
          (a, b) => (a as Map)['id'].toString().compareTo(
                (b as Map)['id'].toString(),
              ),
        );
      }
      return normalized;
    }
    return value;
  }
}
