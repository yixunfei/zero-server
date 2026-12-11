import 'package:prototype_domain/prototype_domain.dart';

import 'project_generation.dart';

/// 生成职责、调用及目标端口的稳定标识，避免新对象继承旧引用。
class ServiceEditingIds {
  static const extensionKey = 'serviceEditorIds';
  static const _prefixes = {'role': 'role.service', 'call': 'link.call'};
  static const _limit = 1000000000;

  static Map<String, int> read(Map<String, dynamic> extensions) {
    if (!extensions.containsKey(extensionKey)) return {};
    final raw = extensions[extensionKey];
    if (raw is! Map ||
        raw.entries.any((entry) =>
            !_prefixes.containsKey(entry.key) ||
            entry.value is! int ||
            (entry.value as int) < 1 ||
            (entry.value as int) > _limit)) {
      throw const FormatException('服务和调用的标识分配进度无效，原设计保留。');
    }
    return Map<String, int>.from(raw);
  }

  static ({String id, Map<String, dynamic> extensions}) allocate(
      BlueprintDocument blueprint, String kind) {
    final result = allocateBatch(blueprint, {kind: 1});
    return (id: result.ids[kind]!.single, extensions: result.extensions);
  }

  static ({Map<String, List<String>> ids, Map<String, dynamic> extensions})
      allocateBatch(BlueprintDocument blueprint, Map<String, int> counts,
          {bool persist = false,
          Iterable<String> additionallyReserved = const []}) {
    final cursors = read(blueprint.extensions);
    final starts = {for (final kind in counts.keys) kind: cursors[kind] ?? 1};
    void reserve(String value) {
      for (final kind in starts.keys) {
        final prefix = _prefixes[kind]!;
        if (!value.startsWith(prefix)) continue;
        final used = int.tryParse(value.substring(prefix.length));
        if (used != null && used >= starts[kind]! && used < _limit) {
          starts[kind] = used + 1;
        }
      }
    }

    _inspectDesignStrings(blueprint, reserve);
    additionallyReserved.forEach(reserve);
    final ids = <String, List<String>>{};
    for (final entry in counts.entries) {
      final kind = entry.key;
      final start = starts[kind]!;
      final count = entry.value;
      if (count == 0) continue;
      if (start + count > _limit) {
        throw const ProjectGenerationException('服务或调用标识分配已达上限，不能复用旧标识。');
      }
      ids[kind] =
          List.generate(count, (index) => '${_prefixes[kind]}${start + index}');
      cursors[kind] = start + count;
    }
    return (
      ids: ids,
      extensions: {
        ...blueprint.extensions,
        if (persist || _keepsCursor(blueprint)) extensionKey: cursors,
      },
    );
  }

  static Set<String> reservedStrings(BlueprintDocument blueprint) {
    final reserved = <String>{};
    _inspectDesignStrings(blueprint, reserved.add);
    return reserved;
  }

  static String rolePort(
    BlueprintDocument blueprint,
    String roleId,
    PortDirection direction,
  ) {
    final stem = 'port.$roleId.${direction.name}';
    final reserved = <String>{};
    _inspectDesignStrings(blueprint, (value) {
      if (value == stem || value.startsWith('$stem.')) reserved.add(value);
    });
    var id = stem;
    var suffix = 2;
    while (reserved.contains(id)) {
      id = '$stem.$suffix';
      suffix++;
    }
    return id;
  }

  static void _inspectDesignStrings(
      BlueprintDocument blueprint, void Function(String) accept) {
    void inspect(Object? value) {
      if (value is String) {
        accept(value);
      } else if (value is Iterable) {
        value.forEach(inspect);
      } else if (value is Map) {
        value.values.forEach(inspect);
      }
    }

    inspect(blueprint.toJson()..remove('editorView'));
  }

  /// 旧蓝图没有游标，移除其顺序标识时同样避免以后重新分配。
  static Map<String, dynamic> retire(
      BlueprintDocument blueprint, String kind, String id) {
    final prefix = _prefixes[kind]!;
    if (!_keepsCursor(blueprint) || !id.startsWith(prefix)) {
      return blueprint.extensions;
    }
    final number = int.tryParse(id.substring(prefix.length));
    if (number == null || number < 1 || number >= _limit) {
      return blueprint.extensions;
    }
    final cursors = read(blueprint.extensions);
    if ((cursors[kind] ?? 1) > number) return blueprint.extensions;
    return _advance(blueprint, cursors, kind, number + 1);
  }

  static Map<String, dynamic> _advance(BlueprintDocument blueprint,
          Map<String, int> cursors, String kind, int next) =>
      {
        ...blueprint.extensions,
        if (_keepsCursor(blueprint)) extensionKey: {...cursors, kind: next},
      };

  static bool _keepsCursor(BlueprintDocument blueprint) =>
      blueprint.extensions.containsKey(RuntimeBoundary.extensionKey) ||
      blueprint.extensions.containsKey(extensionKey);
}
