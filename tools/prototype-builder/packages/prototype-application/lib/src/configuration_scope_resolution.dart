import 'package:prototype_domain/prototype_domain.dart';
import 'service_process_network_budget.dart';

/// 配置作用域解析结果：每条路径的覆盖链与无法排序的覆盖冲突。
class ConfigurationScopeResolution {
  final List<ConfigurationScopeChain> chains;
  final List<Diagnostic> diagnostics;

  const ConfigurationScopeResolution({
    this.chains = const [],
    this.diagnostics = const [],
  });
}

/// 把蓝图配置整理为可审阅的覆盖链。
///
/// 工具层只推导顺序与冲突，不实现分层加载：运行时按区域/部署读取配置、热更新
/// 生效顺序和缓存回退仍属 gap。
class ConfigurationScopeResolver {
  const ConfigurationScopeResolver();

  ConfigurationScopeResolution resolve(BlueprintDocument blueprint) {
    final byPath = <String, List<ConfigValue>>{};
    for (final value in blueprint.configuration) {
      byPath.putIfAbsent(value.path, () => <ConfigValue>[]).add(value);
    }
    final chains = <ConfigurationScopeChain>[];
    final diagnostics = <Diagnostic>[];
    final paths = byPath.keys.toList()..sort();
    for (final path in paths) {
      final runtimeNetworkBudget =
          blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion &&
              ServiceProcessNetworkBudget.paths.contains(path);
      final entries = [
        for (final value in byPath[path]!)
          _ConfigEntry(value, _layerFor(value, runtimeNetworkBudget)),
      ]..sort(_compare);
      final conflicts = _conflictRefs(
        entries,
        independentBudgetScopes: runtimeNetworkBudget,
      );
      if (conflicts.isNotEmpty) {
        final rung =
            entries.firstWhere((entry) => conflicts.contains(entry.layer.id));
        diagnostics.add(
          Diagnostic(
            code: 'CONFIG-05',
            severity: DiagnosticSeverity.error,
            path: 'configuration.$path',
            relatedIds: [path, ...conflicts],
            explanation: '同一路径在 ${rung.layer.rung.rankName} 层有 '
                '${conflicts.length} 个值不同、无法排序的覆盖位置，'
                '运行时该用哪个取决于定义顺序。',
            suggestions: const [
              '把其中一个值改到更具体或更全局的作用域，或删除重复覆盖。',
            ],
            blocking: true,
          ),
        );
      }
      chains.add(
        ConfigurationScopeChain(
          path: path,
          layers: List<ConfigurationScopeLayer>.unmodifiable(
            [for (final entry in entries) entry.layer],
          ),
          conflictRefs: List<String>.unmodifiable(conflicts),
        ),
      );
    }
    return ConfigurationScopeResolution(
      chains: List<ConfigurationScopeChain>.unmodifiable(chains),
      diagnostics: List<Diagnostic>.unmodifiable(diagnostics),
    );
  }

  ConfigurationScopeLayer _layerFor(ConfigValue value, bool runtimeNetworkBudget) =>
      ConfigurationScopeLayer(
        id: '${value.scope.name}:${value.scopeRef ?? '*'}:${value.source}',
        scope: value.scope,
        scopeRef: value.scopeRef,
        source: value.source,
        changeMode: value.changeMode,
        allowOverride: value.allowOverride,
        rung: runtimeNetworkBudget && ServiceProcessNetworkBudget.isEnvironmentDeclaration(value)
            ? ConfigurationScopeRung.environmentOverride
            : ConfigurationScopeRung.forScope(
                value.scope,
                explicit: value.scopeRef != null && value.scopeRef!.isNotEmpty,
              ),
      );

  /// 从最具体到最全局排序；同层按覆盖对象与来源稳定排序。
  int _compare(_ConfigEntry a, _ConfigEntry b) {
    final byRung = a.layer.rung.rank.compareTo(b.layer.rung.rank);
    if (byRung != 0) return byRung;
    final byRef = (a.layer.scopeRef ?? '').compareTo(b.layer.scopeRef ?? '');
    if (byRef != 0) return byRef;
    return a.layer.id.compareTo(b.layer.id);
  }

  /// 同一层内值不同的层无法排序，必须报告而不是静默取第一个。
  List<String> _conflictRefs(List<_ConfigEntry> entries,
      {required bool independentBudgetScopes}) {
    final conflicts = <String>[];
    for (var index = 1; index < entries.length; index++) {
      final previous = entries[index - 1];
      final current = entries[index];
      if (previous.layer.rung != current.layer.rung) continue;
      // 一个服务的启动配置不会同时应用到另一个服务；具体服务由调用方选定。
      // 保留其他可能重叠的对象层检查，不把不同服务的值误判为同位置冲突。
      if (previous.value.scope == ScopeKind.role &&
          current.value.scope == ScopeKind.role &&
          previous.value.scopeRef != null &&
          current.value.scopeRef != null &&
          previous.value.scopeRef != current.value.scopeRef) continue;
      if (independentBudgetScopes &&
          previous.value.scope == current.value.scope &&
          const {ScopeKind.deployment, ScopeKind.environment}.contains(current.value.scope) &&
          previous.value.scopeRef != null &&
          current.value.scopeRef != null &&
          previous.value.scopeRef != current.value.scopeRef) continue;
      if (_sameValue(previous.value, current.value)) continue;
      if (!conflicts.contains(previous.layer.id)) {
        conflicts.add(previous.layer.id);
      }
      if (!conflicts.contains(current.layer.id))
        conflicts.add(current.layer.id);
    }
    return conflicts;
  }

  bool _sameValue(ConfigValue a, ConfigValue b) =>
      a.type == b.type && a.unit == b.unit && a.value == b.value;
}

class _ConfigEntry {
  final ConfigValue value;
  final ConfigurationScopeLayer layer;

  const _ConfigEntry(this.value, this.layer);
}
