import 'models.dart';

enum DataScopeKind { realm, shard, parallelCluster }

/// 逻辑数据命名空间，生命周期独立于部署位置和运行实例。
final class DataScope {
  static const objectKind = 'dataScope';
  static const diagnosticCode = 'DATA-SCOPE-01';
  static final _id = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$');
  static final _namespace = RegExp(r'^[a-z0-9][a-z0-9-]{0,62}$');

  final BlueprintObject object;
  final DataScopeKind kind;
  final String namespace;

  const DataScope._(this.object, this.kind, this.namespace);

  String get id => object.id;

  static DataScope require(ArchitectureBlueprint architecture, String id) {
    final matches = architecture.dataScopes.where((scope) => scope.id == id);
    if (matches.length != 1 ||
        architecture.allObjects.where((object) => object.id == id).length !=
            1 ||
        architecture.ports.any((port) => port.id == id)) {
      throw const FormatException('需要明确选择唯一且存在的数据作用域。');
    }
    return DataScope.read(matches.single);
  }

  factory DataScope.read(BlueprintObject object) {
    final attributes = object.attributes;
    final rawKind = attributes['kind'];
    final namespace = attributes['namespace'];
    final kind = DataScopeKind.values.where((item) => item.name == rawKind);
    if (object.kind != objectKind ||
        !_id.hasMatch(object.id) ||
        object.name.trim().isEmpty ||
        object.name.length > 128 ||
        object.scope != ScopeKind.project ||
        object.scopeRef != null ||
        object.refs.isNotEmpty ||
        attributes.length != 2 ||
        kind.length != 1 ||
        namespace is! String ||
        !_namespace.hasMatch(namespace)) {
      throw const FormatException('数据作用域需要唯一标识、名称、逻辑类型和 1 至 63 位小写命名空间。');
    }
    return DataScope._(object, kind.single, namespace);
  }
}

List<Diagnostic> validateDataScopes(ArchitectureBlueprint architecture) {
  final diagnostics = <Diagnostic>[];
  final byNamespace = <String, DataScope>{};
  for (final object in architecture.dataScopes) {
    try {
      final scope = DataScope.read(object);
      final previous = byNamespace.putIfAbsent(scope.namespace, () => scope);
      if (!identical(previous, scope)) {
        diagnostics.add(_scopeIssue(
            object.id, '同一项目内的数据命名空间必须唯一。', [previous.id, object.id]));
      }
    } on FormatException catch (failure) {
      diagnostics.add(_scopeIssue(object.id, failure.message, [object.id]));
    }
  }
  return diagnostics;
}

Diagnostic _scopeIssue(String id, String message, List<String> related) =>
    Diagnostic(
      code: DataScope.diagnosticCode,
      severity: DiagnosticSeverity.error,
      path: 'architecture.dataScopes.$id',
      relatedIds: related,
      explanation: message,
      blocking: true,
    );
