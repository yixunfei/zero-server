import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

typedef GenerationDefaultValue = ({Object value, String source});

/// 可继承的启动参数目录。资源地址、身份、权限及关系选择在各自的编辑入口填写。
enum GenerationDefaultGroup {
  redis('Redis 缓存', {'redisCache'}),
  kafka('Kafka 请求和消息', {'rpc', 'rpcReadRetry'}),
  nacos('Nacos 发现', {'discovery'}),
  network('服务入口', {'network'}),
  local('本地缓存和请求', {'localCache', 'localCall'});

  const GenerationDefaultGroup(this.label, this.uses);
  final String label;
  final Set<String> uses;

  Iterable<ServiceRuntimeParameter> get fields =>
      GenerationDefaultScheme.definitions.values
          .where((p) => uses.contains(p.appliesTo));
}

/// 保存实际缺省值与来源，供其它工作台和 CLI 独立解析。
final class GenerationDefaultScheme {
  static const extensionKey = 'startupDefaultScheme';
  static const diagnosticCode = 'STARTUP-DEFAULT-01';
  static const catalogSource = 'catalog.default';
  static const workbenchSource = 'workbench.default-scheme';
  static const _schemaVersion = 1;

  static final definitions = Map<String, ServiceRuntimeParameter>.unmodifiable({
    for (final parameter in serviceRuntimeParameters)
      if (GenerationDefaultGroup.values
          .any((group) => group.uses.contains(parameter.appliesTo)))
        parameter.path: parameter,
    ...RedisCacheModule.fields,
  });

  final Map<String, GenerationDefaultValue> values;

  GenerationDefaultScheme._(Map<String, GenerationDefaultValue> values)
      : values = Map.unmodifiable(values);

  factory GenerationDefaultScheme.fromOverrides(Map<String, Object> overrides) {
    for (final entry in overrides.entries) {
      _check(entry.key, entry.value);
    }
    final scheme = GenerationDefaultScheme._({
      for (final parameter in definitions.values)
        parameter.path: (
          value: overrides[parameter.path] ?? parameter.defaultValue,
          source: overrides.containsKey(parameter.path)
              ? workbenchSource
              : catalogSource,
        ),
    });
    scheme._checkConstraints();
    return scheme;
  }

  factory GenerationDefaultScheme.fromJson(Object? raw) {
    if (raw is! Map ||
        raw.length != 2 ||
        raw['version'] != _schemaVersion ||
        raw['values'] is! Map) {
      throw const FormatException('默认方案需要版本 1 和有效值列表。');
    }
    final values = <String, GenerationDefaultValue>{};
    for (final entry in (raw['values'] as Map).entries) {
      final key = entry.key;
      final item = entry.value;
      if (key is! String ||
          item is! Map ||
          item.length != 2 ||
          !const {catalogSource, workbenchSource}.contains(item['source'])) {
        throw const FormatException('默认方案条目需要稳定的参数路径、值与来源。');
      }
      _check(key, item['value']);
      values[key] =
          (value: item['value'] as Object, source: item['source'] as String);
    }
    final scheme = GenerationDefaultScheme._(values);
    scheme._checkConstraints();
    return scheme;
  }

  static void _check(String path, Object? value) {
    final parameter = definitions[path];
    if (parameter == null) throw FormatException('默认方案的参数 $path 未接入。');
    if (!parameter.accepts(value)) {
      throw FormatException(
          '默认方案的${parameter.label}需要${parameter.valueDescription}。');
    }
  }

  void _checkConstraints() {
    for (final constraint in serviceRuntimeConstraints) {
      final a = values[constraint.smaller]?.value;
      final b = values[constraint.larger]?.value;
      if (a is int && b is int && constraint.violated(a, b)) {
        throw FormatException(constraint.explanation);
      }
    }
  }

  static GenerationDefaultScheme? read(BlueprintDocument blueprint) =>
      blueprint.extensions.containsKey(extensionKey)
          ? GenerationDefaultScheme.fromJson(blueprint.extensions[extensionKey])
          : null;

  /// 固定配方允许随蓝图保存默认方案，同时继续检查额外设计扩展。
  static bool hasOnlyDefaultExtension(BlueprintDocument blueprint) =>
      blueprint.extensions.keys.every((key) => key == extensionKey);

  static Diagnostic diagnostic(FormatException failure) => Diagnostic(
        code: diagnosticCode,
        path: 'extensions.$extensionKey',
        explanation: failure.message,
        severity: DiagnosticSeverity.error,
        blocking: true,
        suggestions: const ['在设置中预览并替换此蓝图的默认方案。'],
      );

  Map<String, Object> get overrides => {
        for (final entry in values.entries)
          if (entry.value.source == workbenchSource)
            entry.key: entry.value.value,
      };

  Map<String, Object> toJson() => {
        'version': _schemaVersion,
        'values': {
          for (final entry in values.entries)
            entry.key: {
              'value': entry.value.value,
              'source': entry.value.source
            },
        },
      };

  BlueprintDocument install(BlueprintDocument blueprint) =>
      BlueprintDocument.fromJson({
        ...blueprint.toJson(),
        'extensions': {...blueprint.extensions, extensionKey: toJson()},
      });
}
