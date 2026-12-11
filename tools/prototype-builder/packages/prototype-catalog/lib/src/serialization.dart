import 'dart:convert';

import 'catalog.dart';

class CatalogSchemaException implements Exception {
  final String message;

  const CatalogSchemaException(this.message);

  @override
  String toString() => 'CatalogSchemaException: $message';
}

class CatalogCodec {
  static const schema = 'zero.prototype.catalog';
  static const supportedMajor = 1;

  const CatalogCodec();

  String encode(CatalogSnapshot snapshot) {
    final validation = const CatalogValidator().validate(snapshot);
    if (validation.any((item) => item.blocking)) {
      throw CatalogSchemaException(
        '目录快照存在阻塞诊断: ${validation.map((item) => item.code).join(', ')}',
      );
    }
    final normalized = _normalize(<String, dynamic>{
      'schema': schema,
      'schemaVersion': '1.3.0',
      'catalog': _catalogJson(snapshot),
    });
    return const JsonEncoder.withIndent('  ').convert(normalized);
  }

  CatalogSnapshot decode(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map) {
      throw const CatalogSchemaException('目录 JSON 顶层必须是对象');
    }
    final document = Map<String, dynamic>.from(decoded);
    if (document['schema'] != schema) {
      throw CatalogSchemaException('不支持的目录 schema: ${document['schema']}');
    }
    final version = document['schemaVersion'];
    if (version is! String || !RegExp(r'^\d+\.\d+\.\d+$').hasMatch(version)) {
      throw const CatalogSchemaException('目录 schemaVersion 必须是 semver');
    }
    if (int.parse(version.split('.').first) != supportedMajor) {
      throw CatalogSchemaException(
        '不支持的目录 schema 主版本: ${version.split('.').first}',
      );
    }
    final catalog = document['catalog'];
    if (catalog is! Map) {
      throw const CatalogSchemaException('目录快照字段必须是对象');
    }
    final snapshot = CatalogSnapshot.fromJson(
      Map<String, dynamic>.from(catalog),
    );
    final validation = const CatalogValidator().validate(snapshot);
    if (validation.any((item) => item.blocking)) {
      throw CatalogSchemaException(
        '目录快照校验失败: ${validation.map((item) => item.code).join(', ')}',
      );
    }
    return snapshot;
  }

  Map<String, dynamic> _catalogJson(CatalogSnapshot snapshot) {
    final categories = [...snapshot.categories]
      ..sort((a, b) => a.number.compareTo(b.number));
    final options = [...snapshot.options]..sort((a, b) => a.id.compareTo(b.id));
    final recipes = [...snapshot.recipes]..sort((a, b) => a.id.compareTo(b.id));
    final policies = [...snapshot.policies]
      ..sort((a, b) => a.id.compareTo(b.id));
    final fields = [...snapshot.configurationFields]
      ..sort((a, b) => a.path.compareTo(b.path));
    final sources = [...snapshot.sources]
      ..sort((a, b) => a.path.compareTo(b.path));
    final verticalCapabilities = [...snapshot.verticalCapabilities]
      ..sort((a, b) => a.id.compareTo(b.id));
    final scenarios = [...snapshot.scenarios]
      ..sort((a, b) => a.id.compareTo(b.id));
    return {
      'version': snapshot.version,
      'categories': categories.map((item) => item.toJson()).toList(),
      'options': options.map((item) => item.toJson()).toList(),
      'policyIds': [...snapshot.policyIds]..sort(),
      'configurationPaths': [...snapshot.configurationPaths]..sort(),
      'recipeIds': [...snapshot.recipeIds]..sort(),
      'recipes': recipes.map((item) => item.toJson()).toList(),
      'policies': policies.map((item) => item.toJson()).toList(),
      'configurationFields': fields.map((item) => item.toJson()).toList(),
      'sources': sources.map((item) => item.toJson()).toList(),
      'verticalCapabilities':
          verticalCapabilities.map((item) => item.toJson()).toList(),
      'scenarios': scenarios.map((item) => item.toJson()).toList(),
    };
  }

  dynamic _normalize(dynamic value) {
    if (value is Map) {
      final entries = value.entries
          .map((entry) =>
              MapEntry(entry.key.toString(), _normalize(entry.value)))
          .toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      return <String, dynamic>{
        for (final entry in entries) entry.key: entry.value,
      };
    }
    if (value is List) return value.map(_normalize).toList();
    return value;
  }
}
