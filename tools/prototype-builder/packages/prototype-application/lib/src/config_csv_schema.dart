import 'dart:convert';
import 'package:prototype_domain/prototype_domain.dart';
import 'project_generation.dart';
import 'operations_schema.dart' show LocalOperationsSchema;

/// CSV 支持的标量及其 Java 映射，不接受隐式转换。
enum ConfigCsvType {
  int32('int', 'Integer'),
  int64('long', 'Long'),
  boolean('boolean', 'Boolean'),
  string('String', 'String');

  /// Java record 分量类型。
  final String javaType;

  /// Java 泛型中的装箱类型。
  final String boxedType;
  const ConfigCsvType(this.javaType, this.boxedType);
}

/// 不可变字段；引用保留标量，target 是 config.* 表 ID。
class ConfigCsvField {
  /// 已校验的 ASCII 标识符。
  final String name;

  /// 显式标量类型。
  final ConfigCsvType type;

  /// 同包目标表 ID；没有引用时为空。
  final String? target;
  const ConfigCsvField(this.name, this.type, {this.target});

  /// 返回新的 JSON 描述，不修改 schema。
  Map<String, dynamic> toJson() => {
        'name': name,
        'type': type.name,
        if (target != null) 'target': target,
      };
}

/// 经校验后可直接生成的表；名称与文件名分别检查碰撞。
class ConfigCsvTable {
  /// 已校验的 ASCII 标识符。
  final String name;

  /// 根目录下的单层 CSV 文件名。
  final String file;

  /// 唯一主键字段名。
  final String primary;

  /// 按 schema 声明顺序的不可变字段。
  final List<ConfigCsvField> fields;
  const ConfigCsvTable(this.name, this.file, this.primary, this.fields);

  /// 蓝图稳定表 ID。
  String get id => 'config.$name';

  /// 与表名对应的 Java record 类名。
  String get rowClass => '${name[0].toUpperCase()}${name.substring(1)}Row';

  /// 已存在且类型合法的主键字段。
  ConfigCsvField get key => fields.singleWhere((f) => f.name == primary);

  /// 返回新的 JSON 描述，不修改 schema。
  Map<String, dynamic> toJson() => {
        'name': name,
        'file': file,
        'primary': primary,
        'fields': fields.map((f) => f.toJson()).toList(),
      };

  /// 返回包含完整固定策略的新蓝图对象，无外部 IO。
  BlueprintObject toObject({bool live = false}) => BlueprintObject(
          id: id,
          kind: 'configSet',
          name: name,
          scope: ScopeKind.project,
          attributes: {
            'sources': [
              {'path': file, 'format': 'csv'}
            ],
            'encoding': 'UTF-8',
            'csv': {
              'headerRows': [1],
              'dialect': 'RFC4180'
            },
            'schema': {
              'fields': [
                for (final f in fields) {'name': f.name, 'type': f.type.name}
              ]
            },
            'keys': {'primary': primary},
            'references': [
              for (final f in fields)
                if (f.target != null) {'field': f.name, 'target': f.target}
            ],
            'mapping': 'java-record',
            'loadPolicyRef': live ? 'managed-full-candidate' : 'startup-full',
            'discovery': 'explicit-manifest',
            'publication':
                live ? 'approved-collection-cas' : 'startup-snapshot',
            'retention':
                live ? 'current-and-one-candidate' : 'process-lifetime',
          });
}

/// UI/CLI/蓝图共用的有界 schema。所有错误仅含位置，不回显输入内容。
class ConfigCsvSchema {
  /// 按 schema 声明顺序的不可变表清单。
  final List<ConfigCsvTable> tables;
  const ConfigCsvSchema._(this.tables);

  /// 导入 UTF-8 JSON schema；超限、未知键、非法名称/引用均失败。
  factory ConfigCsvSchema.parse(String text) {
    if (utf8.encode(text).length > 262144) _fail('schema', '超过 256 KiB');
    Object? decoded;
    try {
      decoded = jsonDecode(text);
      if (LocalOperationsSchema.hasDuplicateKeys(text))
        _fail('schema', '拒绝重复字段');
    } on FormatException {
      _fail('schema', 'JSON 格式错误');
    }
    final root = _map(decoded, 'schema', {'tables'});
    final values = _list(root['tables'], 'tables');
    final tables = <ConfigCsvTable>[];
    if (values.isEmpty || values.length > 16) _fail('tables', '需要 1–16 张表');
    for (var i = 0; i < values.length; i++) {
      final p = 'tables[$i]';
      final t = _map(values[i], p, {'name', 'file', 'primary', 'fields'});
      final fields = _list(t['fields'], '$p.fields');
      if (fields.isEmpty || fields.length > 32)
        _fail('$p.fields', '需要 1–32 个字段');
      final parsed = <ConfigCsvField>[];
      for (var j = 0; j < fields.length; j++) {
        final fp = '$p.fields[$j]';
        final f = _map(fields[j], fp, {'name', 'type', 'target'},
            optional: {'target'});
        final types = ConfigCsvType.values.where((e) => e.name == f['type']);
        if (types.isEmpty) _fail('$fp.type', '仅支持 int32/int64/boolean/string');
        final target =
            f.containsKey('target') ? _text(f['target'], '$fp.target') : null;
        parsed.add(ConfigCsvField(_text(f['name'], '$fp.name'), types.single,
            target: target));
      }
      tables.add(ConfigCsvTable(
          _text(t['name'], '$p.name'),
          _text(t['file'], '$p.file'),
          _text(t['primary'], '$p.primary'),
          List.unmodifiable(parsed)));
    }
    _validate(tables);
    return ConfigCsvSchema._(List.unmodifiable(tables));
  }

  /// 蓝图按完整策略形状校验，禁止把不支持的属性静默丢弃。
  factory ConfigCsvSchema.fromObjects(List<BlueprintObject> objects,
      {bool live = false}) {
    final compact = <Map<String, dynamic>>[];
    for (var i = 0; i < objects.length; i++) {
      final o = objects[i];
      final p = 'configSets[$i]';
      if (!o.id.startsWith('config.')) _fail('$p.id', '需要 config. 前缀');
      final a = o.attributes;
      try {
        final fields = (a['schema']['fields'] as List)
            .map((f) => Map<String, dynamic>.from(f as Map))
            .toList();
        for (final value in a['references'] as List) {
          final ref = _map(value, '$p.references', {'field', 'target'});
          final matches = fields.where((f) => f['name'] == ref['field']);
          if (matches.length != 1 || matches.single.containsKey('target'))
            _fail('$p.references', '引用字段缺失或重复');
          matches.single['target'] = ref['target'];
        }
        compact.add({
          'name': o.id.substring(7),
          'file': a['sources'][0]['path'],
          'primary': a['keys']['primary'],
          'fields': fields
        });
      } on ProjectGenerationException {
        rethrow;
      } catch (_) {
        _fail(p, 'schema、来源、主键或引用形状错误');
      }
    }
    final schema = ConfigCsvSchema.parse(jsonEncode({'tables': compact}));
    for (var i = 0; i < objects.length; i++) {
      final expected =
          schema.tables[i].toObject(live: live).copyWith(name: objects[i].name);
      if (!configCsvSame(expected.toJson(), objects[i].toJson())) {
        _fail('configSets[$i]', '包含未支持的策略、状态或对象属性');
      }
    }
    return schema;
  }

  /// 确定顺序的规范 JSON；用于导出和 schema 摘要。
  String toText() => const JsonEncoder.withIndent('  ').convert({
        'tables': tables.map((t) => t.toJson()).toList(),
      });

  static void _validate(List<ConfigCsvTable> tables) {
    final names = <String>{};
    final files = <String>{};
    for (var i = 0; i < tables.length; i++) {
      final t = tables[i];
      final p = 'tables[$i]';
      _identifier(t.name, '$p.name');
      if (!names.add(t.name.toLowerCase())) _fail('$p.name', '表名大小写折叠碰撞');
      if (!t.file.endsWith('.csv')) _fail('$p.file', '需要单层 .csv 文件名');
      _identifier(t.file.substring(0, t.file.length - 4), '$p.file');
      if (!files.add(t.file.toLowerCase())) _fail('$p.file', '文件名大小写折叠碰撞');
      final fields = <String>{};
      for (var j = 0; j < t.fields.length; j++) {
        final f = t.fields[j];
        _identifier(f.name, '$p.fields[$j].name');
        if (!fields.add(f.name.toLowerCase()))
          _fail('$p.fields[$j].name', '字段名大小写折叠碰撞');
      }
      if (!t.fields
          .any((f) => f.name == t.primary && f.type != ConfigCsvType.boolean)) {
        _fail('$p.primary', '主键须为已有 int32/int64/string 字段');
      }
    }
    for (var i = 0; i < tables.length; i++) {
      final t = tables[i];
      for (var j = 0; j < t.fields.length; j++) {
        final f = t.fields[j];
        if (f.target == null) continue;
        final targets = tables.where((other) => other.id == f.target);
        if (targets.length != 1 || targets.single.key.type != f.type) {
          _fail('tables[$i].fields[$j].target', '目标不存在或主键类型不一致');
        }
      }
    }
  }
}

Map<String, dynamic> _map(Object? value, String path, Set<String> keys,
    {Set<String> optional = const {}}) {
  if (value is! Map<String, dynamic> ||
      value.keys.any((k) => !keys.contains(k)) ||
      keys.difference(optional).any((k) => !value.containsKey(k)))
    _fail(path, '键集合不符合契约');
  return value;
}

List<dynamic> _list(Object? value, String path) {
  if (value is! List) _fail(path, '需要数组');
  return value;
}

String _text(Object? value, String path) {
  if (value is! String) _fail(path, '需要字符串');
  return value;
}

Never _fail(String path, String reason) =>
    throw ProjectGenerationException('$path：$reason');

final _identifierPattern = RegExp(r'^[a-z][A-Za-z0-9]{0,47}$');
final _reserved = {
  ...('abstract assert boolean break byte case catch char class const continue default do double else enum extends final finally float for goto if implements import instanceof int interface long native new package private protected public return short static strictfp super switch synchronized this throw throws transient try void volatile while true false null record var yield sealed permits module open opens requires exports to uses provides with transitive when _')
      .split(' '),
  ...('clone finalize getclass hashcode notify notifyall tostring wait equals load loadonio loadonmanagedio tables schemahash tablecount con prn aux nul clock')
      .split(' '),
  for (var i = 0; i <= 9; i++) ...['com$i', 'lpt$i'],
};
void _identifier(String value, String path) {
  if (!_identifierPattern.hasMatch(value) ||
      _reserved.contains(value.toLowerCase())) {
    _fail(path, '非法或保留标识符（小写开头 ASCII，最长 48）');
  }
}

/// JSON 结构等价；键顺序不影响契约。
bool configCsvSame(Object? a, Object? b) {
  if (a is Map && b is Map)
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && configCsvSame(a[k], b[k]));
  if (a is List && b is List)
    return a.length == b.length &&
        List.generate(a.length, (i) => i)
            .every((i) => configCsvSame(a[i], b[i]));
  return a == b;
}

/// 可编辑的两表示例，不是生成器的固定业务模型。
const configCsvExample = '''{"tables":[
  {"name":"kinds","file":"kinds.csv","primary":"id","fields":[{"name":"id","type":"int32"},{"name":"title","type":"string"}]},
  {"name":"items","file":"items.csv","primary":"id","fields":[{"name":"id","type":"int64"},{"name":"kindId","type":"int32","target":"config.kinds"},{"name":"name","type":"string"},{"name":"enabled","type":"boolean"}]}
]}''';
