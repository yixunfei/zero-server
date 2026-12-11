import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 首次绑定仍由应用层负责；已生成蓝图仅复用完全一致的来源与绑定。
/// [source] 必须来自本次真实读取的源码快照；纯计算，不修改 [blueprint]。
/// 来源漂移、重复来源或任何绑定差异抛出 [ProjectGenerationException]，不自动升级。
BlueprintDocument bindRepositorySnapshot(
    BlueprintDocument blueprint, ArtifactSource source) {
  const binder = RepositoryImplementationBinding();
  final saved =
      blueprint.artifacts.where((item) => item.id == source.id).toList();
  if (saved.isEmpty) return binder.bind(blueprint, source);
  if (saved.length != 1 ||
      _canonical(saved.single.toJson()) != _canonical(source.toJson())) {
    const kind = ProjectGenerationFailureKind.repositorySourceChanged;
    throw ProjectGenerationException('${kind.summary}。', failureKind: kind);
  }

  // 只在临时副本上重建期望绑定，复用唯一注册规则；绝不清除输入设计中的绑定。
  final input = blueprint.toJson();
  input['bindings'] = <Object>[];
  input['artifacts'] = blueprint.artifacts
      .where((item) => item.id != source.id)
      .map((item) => item.toJson())
      .toList();
  final expected = binder.bind(BlueprintDocument.fromJson(input), source);
  if (_bindings(blueprint.bindings) != _bindings(expected.bindings)) {
    const kind = ProjectGenerationFailureKind.repositoryBindingsChanged;
    throw ProjectGenerationException('${kind.summary}。', failureKind: kind);
  }
  return blueprint;
}

/// 绑定顺序不改变含义；保留全部字段与重复项，拒绝缺失或额外的声明。
String _bindings(List<ProviderBinding> bindings) {
  final values = bindings.map((item) => _canonical(item.toJson())).toList()
    ..sort();
  return jsonEncode(values);
}

/// JSON 对象键顺序不改变含义；列表内容和顺序完整保留。
String _canonical(Object? value) => jsonEncode(_ordered(value));

/// 递归排序 JSON 对象，纯计算，不修改来源元数据。
Object? _ordered(Object? value) {
  if (value is Map) {
    final keys = value.keys.cast<String>().toList()..sort();
    return {for (final key in keys) key: _ordered(value[key])};
  }
  if (value is List) return value.map(_ordered).toList();
  return value;
}
