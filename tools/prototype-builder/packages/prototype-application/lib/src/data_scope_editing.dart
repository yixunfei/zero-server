import 'package:prototype_domain/prototype_domain.dart';

import 'project_generation.dart';

/// 只编辑作用域声明。绑定已存在的持久键需要单独的迁移流程。
class DataScopeEditing {
  const DataScopeEditing();

  BlueprintDocument add(
    BlueprintDocument blueprint, {
    required String id,
    required String name,
    required DataScopeKind kind,
    required String namespace,
  }) {
    if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion) {
      throw const ProjectGenerationException('请先预览并接受 schema 2.0.0 升级。');
    }

    final architecture = blueprint.architecture;
    if (architecture.allObjects.any((object) =>
            object.id == id ||
            object.refs.contains(id) ||
            object.scopeRef == id ||
            object.attributes['dataScopeRef'] == id) ||
        architecture.ports.any((port) => port.id == id)) {
      throw const ProjectGenerationException('数据作用域标识已使用或被引用。');
    }
    final scope = DataScope.read(BlueprintObject(
      id: id,
      kind: DataScope.objectKind,
      name: name.trim(),
      scope: ScopeKind.project,
      attributes: {'kind': kind.name, 'namespace': namespace},
    ));
    final next =
        _replace(blueprint, [...architecture.dataScopes, scope.object]);
    final issues = validateDataScopes(next.architecture);
    if (issues.isNotEmpty) {
      throw ProjectGenerationException(issues.first.explanation);
    }
    return next;
  }

  BlueprintDocument remove(BlueprintDocument blueprint, String id) {
    final architecture = blueprint.architecture;
    DataScope.require(architecture, id);
    final referenced = architecture.allObjects.any((object) =>
        object.refs.contains(id) ||
        object.scopeRef == id ||
        object.attributes['dataScopeRef'] == id);
    if (referenced) {
      throw const ProjectGenerationException('解除已有对象的作用域引用后才能移除声明。');
    }
    return _replace(
        blueprint, architecture.dataScopes.where((scope) => scope.id != id));
  }

  BlueprintDocument _replace(
      BlueprintDocument blueprint, Iterable<BlueprintObject> scopes) {
    final json = blueprint.toJson();
    (json['architecture'] as Map<String, dynamic>)['dataScopes'] =
        scopes.map((scope) => scope.toJson()).toList();
    return BlueprintDocument.fromJson(json);
  }
}
