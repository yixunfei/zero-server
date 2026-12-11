import 'models.dart';

/// 配置作用域的解析层级。
///
/// 数字越小越具体：同一路径存在多个可用值时，取层级最小的一层，其余层是该层
/// 的回落默认值。层级由两个因素决定：
///
/// - 是否显式覆盖：带 `scopeRef` 的值只作用于一个具体对象，比不带 `scopeRef`
///   的同作用域默认值更具体。
/// - 作用域深度：落位在部署内部，部署在区域内部，区域在工程/环境内部。
///
/// 因此“区域显式值”优先于“对象作用域默认值”，而“部署显式值”优先于“区域显式值”。
/// 这条规则只在工具层（计划与诊断）生效，运行时的分层加载仍属 gap。
enum ConfigurationScopeRung {
  /// 显式接入启动配置的环境覆盖。
  environmentOverride(5, 'environment'),

  /// 具体落位覆盖：角色落在某部署/某区域的配置。
  placement(10, 'placement'),

  /// 对象覆盖：角色、执行域、数据域、消息、链路、端点等显式对象。
  objectOverride(20, 'object'),

  /// 部署覆盖。
  deploymentOverride(30, 'deployment'),

  /// 区域覆盖。
  realmOverride(40, 'realm'),

  /// 对象作用域默认值（所有该类型对象共用，未指明对象）。
  objectDefault(50, 'object-default'),

  /// 部署作用域默认值。
  deploymentDefault(60, 'deployment-default'),

  /// 区域作用域默认值。
  realmDefault(70, 'realm-default'),

  /// 工程与环境默认值。
  globalDefault(80, 'global');

  const ConfigurationScopeRung(this.rank, this.rankName);

  /// 解析优先级，越小越具体。
  final int rank;

  /// 序列化与诊断使用的稳定名称。
  final String rankName;

  /// 由作用域种类与是否显式覆盖推导层级。
  static ConfigurationScopeRung forScope(
    ScopeKind scope, {
    required bool explicit,
  }) {
    switch (scope) {
      case ScopeKind.project:
      case ScopeKind.environment:
        return ConfigurationScopeRung.globalDefault;
      case ScopeKind.realm:
        return explicit
            ? ConfigurationScopeRung.realmOverride
            : ConfigurationScopeRung.realmDefault;
      case ScopeKind.deployment:
      case ScopeKind.instanceGroup:
        return explicit
            ? ConfigurationScopeRung.deploymentOverride
            : ConfigurationScopeRung.deploymentDefault;
      case ScopeKind.placement:
        return ConfigurationScopeRung.placement;
      case ScopeKind.role:
      case ScopeKind.endpoint:
      case ScopeKind.link:
      case ScopeKind.dataDomain:
      case ScopeKind.configSet:
      case ScopeKind.executionDomain:
      case ScopeKind.task:
      case ScopeKind.message:
      case ScopeKind.component:
        return explicit
            ? ConfigurationScopeRung.objectOverride
            : ConfigurationScopeRung.objectDefault;
    }
  }
}

/// 配置解析链上的一层来源。
///
/// 只记录覆盖位置与来源，不记录值：计划包会随工程导出，敏感配置的实际值必须
/// 留在配置仓库，序列化层不得复制。
class ConfigurationScopeLayer {
  final String id;
  final ScopeKind scope;
  final String? scopeRef;
  final String source;
  final String changeMode;
  final bool allowOverride;
  final ConfigurationScopeRung rung;

  const ConfigurationScopeLayer({
    required this.id,
    required this.scope,
    required this.rung,
    required this.source,
    this.scopeRef,
    this.changeMode = 'startup',
    this.allowOverride = false,
  });

  /// 该层是否作用于给定上下文。没有 `scopeRef` 的层作用于该作用域的全部对象。
  bool appliesTo(Set<String> entityIds) {
    final ref = scopeRef;
    return ref == null || entityIds.contains(ref);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'scope': _enumName(scope),
        if (scopeRef != null) 'scopeRef': scopeRef,
        'source': source,
        'changeMode': changeMode,
        'allowOverride': allowOverride,
        'rung': rung.rankName,
      };

  factory ConfigurationScopeLayer.fromJson(Map<String, dynamic> json) =>
      ConfigurationScopeLayer(
        id: json['id'] as String,
        scope: _enumValue(ScopeKind.values, json['scope'] as String),
        scopeRef: json['scopeRef'] as String?,
        source: json['source'] as String? ?? '',
        changeMode: json['changeMode'] as String? ?? 'startup',
        allowOverride: json['allowOverride'] as bool? ?? false,
        rung: _rung(json['rung'] as String?),
      );

  static ConfigurationScopeRung _rung(String? name) {
    for (final rung in ConfigurationScopeRung.values) {
      if (rung.rankName == name) return rung;
    }
    return ConfigurationScopeRung.globalDefault;
  }
}

/// 同一配置路径的解析链：从最具体到最全局。
class ConfigurationScopeChain {
  /// 配置路径。
  final String path;

  /// 有序层，索引 0 最具体。
  final List<ConfigurationScopeLayer> layers;

  /// 同一层级上存在无法排序的层（值不同）；工具不静默取其中一个。
  final List<String> conflictRefs;

  const ConfigurationScopeChain({
    required this.path,
    this.layers = const [],
    this.conflictRefs = const [],
  });

  bool get ambiguous => conflictRefs.isNotEmpty;

  String? get winningLayerId => layers.isEmpty ? null : layers.first.id;

  /// 在给定上下文中生效的层索引；没有任何层适用时返回 null。
  int? winningIndexFor(Iterable<String> entityIds) {
    final ids = entityIds.toSet();
    for (var index = 0; index < layers.length; index++) {
      if (layers[index].appliesTo(ids)) return index;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'path': path,
        'layers': layers.map((layer) => layer.toJson()).toList(),
        'conflictRefs': conflictRefs,
        'ambiguous': ambiguous,
      };

  factory ConfigurationScopeChain.fromJson(Map<String, dynamic> json) =>
      ConfigurationScopeChain(
        path: json['path'] as String,
        layers: [
          for (final layer in json['layers'] as List<dynamic>? ?? const [])
            ConfigurationScopeLayer.fromJson(
              Map<String, dynamic>.from(layer as Map),
            ),
        ],
        conflictRefs: [
          for (final ref in json['conflictRefs'] as List<dynamic>? ?? const [])
            ref.toString(),
        ],
      );
}

String _enumName(Object? value) => value.toString().split('.').last;

T _enumValue<T>(Iterable<T> values, String name) => values.firstWhere(
      (value) => _enumName(value) == name,
      orElse: () => throw FormatException('Unknown enum value: $name'),
    );
