import 'package:flutter/material.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'shared_widgets.dart' as shared;
import 'terminology.dart';
import 'workflow.dart';
import 'workbench_appearance.dart';

/// 场景参考：可选的标准流程、场景模板和垂直功能，不会限制需求。
class ScenarioCatalogStep extends StatefulWidget {
  final WorkflowStep step;
  final int stepIndex;
  final CatalogSnapshot catalog;
  final BlueprintDocument blueprint;
  final ValueChanged<String> onScenarioSelected;
  final ValueChanged<String> onScenarioRemoved;

  const ScenarioCatalogStep({
    super.key,
    required this.step,
    required this.stepIndex,
    required this.catalog,
    required this.blueprint,
    required this.onScenarioSelected,
    required this.onScenarioRemoved,
  });

  @override
  State<ScenarioCatalogStep> createState() => _ScenarioCatalogStepState();
}

class _ScenarioCatalogStepState extends State<ScenarioCatalogStep> {
  int _view = 0;
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = _suggestions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        shared.StepIntro(
          step: widget.step,
          stepIndex: widget.stepIndex,
          extraBody:
              '场景模板只写入“待审阅建议”，不会改变需求或技术选择；'
              '不需要参考时可以直接进入下一步。',
        ),
        const SizedBox(height: 22),
        _inventorySummary(),
        const SizedBox(height: 18),
        _suggestionSection(suggestions),
        const SizedBox(height: 18),
        _searchBar(),
        const SizedBox(height: 12),
        _viewSelector(),
        const SizedBox(height: 18),
        if (_view == 0) _verticalCapabilityCatalog(),
        if (_view == 1) _scenarioCatalog(),
        const SizedBox(height: 16),
        Text(
          '这些是参考材料，不是必选项。自定义或非标准玩法请直接写进需求；'
          '未实现的候选继续保留在目录和缺口报告中。',
          style: TextStyle(
            color: context.workbenchColors.onSurfaceVariant,
            fontSize: 12,
            height: 1.45,
          ),
        ),
      ],
    );
  }

  List<Map<String, dynamic>> get _suggestions {
    final raw = widget.blueprint.extensions['scenarioSuggestions'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  Widget _inventorySummary() => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      _CountPill(label: '核心流程', count: widget.catalog.scenarios.length),
      _CountPill(label: '场景模板', count: widget.catalog.recipes.length),
      _CountPill(
        label: '垂直功能',
        count: widget.catalog.verticalCapabilities.length,
      ),
    ],
  );

  Widget _suggestionSection(List<Map<String, dynamic>> suggestions) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          const Text(
            '已添加的参考',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 8),
          Text(
            '${suggestions.length} 条',
            style: TextStyle(
              fontSize: 11,
              color: context.workbenchColors.onSurfaceVariant,
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      if (suggestions.isEmpty)
        const shared.EmptyState(
          icon: Icons.lightbulb_outline,
          title: '还没有添加参考',
          body: '可以先描述完整需求；需要核对标准流程时，再从下方场景模板添加。',
        ),
      for (final item in suggestions) _suggestionCard(item),
    ],
  );

  Widget _suggestionCard(Map<String, dynamic> item) {
    final recipeId = '${item['id']}';
    final added = _suggestions.any((entry) => entry['id'] == recipeId);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '$recipeId · ${catalogNaturalizeText('${item['scenario']}')}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      shared.StatusPill(
                        text: decisionLabel(
                          _decisionValue('${item['decision']}'),
                        ),
                        color: context.workbenchColors.secondary,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  _DetailRow(
                    label: '架构建议',
                    value: catalogNaturalizeText(
                      '${item['architectureSuggestion']}',
                    ),
                  ),
                  _DetailRow(
                    label: '失败关注',
                    value: catalogNaturalizeText(
                      '${item['failureFocusSuggestion']}',
                    ),
                  ),
                  _DetailRow(
                    label: '来源',
                    value: catalogNaturalizeText('${item['source']}'),
                  ),
                ],
              ),
            ),
            if (added)
              IconButton(
                tooltip: '移除这条参考',
                onPressed: () => widget.onScenarioRemoved(recipeId),
                icon: const Icon(Icons.close, size: 17),
              ),
          ],
        ),
      ),
    );
  }

  DecisionState _decisionValue(String value) {
    for (final state in DecisionState.values) {
      if (state.name == value) return state;
    }
    return DecisionState.pending;
  }

  Widget _viewSelector() => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      _viewChip(
        0,
        '垂直功能 · ${widget.catalog.verticalCapabilities.length}',
        Icons.extension_outlined,
      ),
      _viewChip(1, '流程与场景模板 · ${widget.catalog.recipes.length}', Icons.route),
    ],
  );

  Widget _viewChip(int value, String label, IconData icon) => ChoiceChip(
    selected: _view == value,
    avatar: Icon(icon, size: 16),
    label: Text(label),
    onSelected: (_) => setState(() => _view = value),
  );

  Widget _scenarioCatalog() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const _CatalogSectionHeading(
        title: '核心游戏流程',
        subtitle: '先看玩家流程、关键失败和恢复，再决定是否把它作为参考；流程本身不决定数据库、协议或线程模型。',
      ),
      for (final scenario in _visibleScenarios)
        _ProcessScenarioTile(
          scenario: scenario,
          capabilities: widget.catalog.verticalCapabilities,
          recipes: widget.catalog.recipes,
          categories: widget.catalog.categories,
        ),
      const SizedBox(height: 14),
      const _CatalogSectionHeading(
        title: '场景模板',
        subtitle: '场景模板提供架构建议和失败关注点；可以组合多个模板，也可以一个都不选。',
      ),
      for (final recipe in _visibleRecipes)
        _RecipeTile(
          recipe: recipe,
          capabilities: _capabilitiesForRecipe(recipe.id),
          added: _suggestions.any((item) => item['id'] == recipe.id),
          onUse: () => widget.onScenarioSelected(recipe.id),
          onRemove: () => widget.onScenarioRemoved(recipe.id),
        ),
    ],
  );

  Widget _verticalCapabilityCatalog() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const _CatalogSectionHeading(
        title: '游戏垂直功能清单',
        subtitle: '每项功能列出正常流程、失败、恢复和验收关注点，并映射到场景模板与 01–21 技术主题。',
      ),
      for (final capability in _visibleCapabilities)
        _CapabilityTile(
          capability: capability,
          recipes: widget.catalog.recipes,
          categories: widget.catalog.categories,
        ),
      if (_visibleCapabilities.isEmpty)
        const shared.EmptyState(
          icon: Icons.search_off,
          title: '没有匹配的功能',
          body: '调整搜索词以继续浏览完整功能清单。',
        ),
    ],
  );

  Widget _searchBar() => TextField(
    controller: _searchController,
    onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
    decoration: InputDecoration(
      labelText: '筛选当前清单：流程、功能、场景模板或验收关注',
      prefixIcon: const Icon(Icons.search),
      suffixIcon: _query.isEmpty
          ? null
          : IconButton(
              tooltip: '清除搜索',
              onPressed: () {
                _searchController.clear();
                setState(() => _query = '');
              },
              icon: const Icon(Icons.close),
            ),
    ),
  );

  List<CatalogRecipe> get _sortedRecipes =>
      [...widget.catalog.recipes]..sort((a, b) => a.id.compareTo(b.id));

  List<CatalogRecipe> get _visibleRecipes => _sortedRecipes
      .where((recipe) {
        if (_query.isEmpty) return true;
        return [
          recipe.id,
          recipe.scenario,
          recipe.architecture,
          recipe.failureFocus,
        ].join(' ').toLowerCase().contains(_query);
      })
      .toList(growable: false);

  List<CatalogVerticalCapability> get _sortedCapabilities =>
      [...widget.catalog.verticalCapabilities]
        ..sort((a, b) => a.title.compareTo(b.title));

  List<CatalogVerticalCapability> get _visibleCapabilities =>
      _sortedCapabilities
          .where((item) {
            if (_query.isEmpty) return true;
            return [
              item.id,
              item.title,
              item.summary,
              ...item.recipeIds,
              ...item.topicNumbers,
              ...item.normalCases,
              ...item.failureCases,
              ...item.recoveryCases,
              ...item.acceptanceCases,
            ].join(' ').toLowerCase().contains(_query);
          })
          .toList(growable: false);

  List<CatalogScenario> get _visibleScenarios => _sortedScenarios
      .where((item) {
        if (_query.isEmpty) return true;
        return [
          item.id,
          item.title,
          item.summary,
          ...item.flow,
          ...item.failureCases,
          ...item.recoveryCases,
          ...item.acceptanceCases,
        ].join(' ').toLowerCase().contains(_query);
      })
      .toList(growable: false);

  List<CatalogScenario> get _sortedScenarios =>
      [...widget.catalog.scenarios]..sort((a, b) => a.id.compareTo(b.id));

  List<CatalogVerticalCapability> _capabilitiesForRecipe(String recipeId) =>
      _sortedCapabilities
          .where((capability) => capability.recipeIds.contains(recipeId))
          .toList(growable: false);
}

class _ProcessScenarioTile extends StatelessWidget {
  final CatalogScenario scenario;
  final List<CatalogVerticalCapability> capabilities;
  final List<CatalogRecipe> recipes;
  final List<CatalogCategory> categories;

  const _ProcessScenarioTile({
    required this.scenario,
    required this.capabilities,
    required this.recipes,
    required this.categories,
  });

  @override
  Widget build(BuildContext context) {
    final capabilitiesById = {
      for (final item in capabilities) item.id: item.title,
    };
    final recipesById = {for (final item in recipes) item.id: item.scenario};
    final topicsByNumber = {
      for (final item in categories) item.number: item.title,
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        key: PageStorageKey<String>('scenario-${scenario.id}'),
        title: Text(
          '${scenario.id} · ${catalogNaturalizeText(scenario.title)}',
        ),
        subtitle: Text(
          catalogNaturalizeText(scenario.summary),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: context.workbenchColors.onSurfaceVariant,
            fontSize: 11,
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DetailRow(
            label: '典型流程',
            value: catalogNaturalizeText(scenario.flow.join(' → ')),
          ),
          _DetailRow(
            label: '相关功能',
            value: scenario.capabilityIds
                .map((id) => catalogNaturalizeText(capabilitiesById[id] ?? id))
                .join('、'),
          ),
          _DetailRow(
            label: '对应场景模板',
            value: scenario.recipeIds
                .map(
                  (id) => catalogNaturalizeText('$id ${recipesById[id] ?? ''}'),
                )
                .join('；'),
          ),
          _DetailRow(
            label: '涉及主题',
            value: scenario.topicNumbers
                .map((id) => '$id ${topicsByNumber[id] ?? ''}')
                .join('、'),
          ),
          _CaseGroup(
            title: '失败场景',
            cases: scenario.failureCases.map(catalogNaturalizeText).toList(),
          ),
          _CaseGroup(
            title: '恢复场景',
            cases: scenario.recoveryCases.map(catalogNaturalizeText).toList(),
          ),
          _CaseGroup(
            title: '验收关注',
            cases: scenario.acceptanceCases.map(catalogNaturalizeText).toList(),
          ),
          _StatusRow(status: scenario.status),
        ],
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  final String label;
  final int count;

  const _CountPill({required this.label, required this.count});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: context.workbenchColors.primaryContainer,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: context.workbenchColors.outlineVariant),
    ),
    child: Text(
      '$label  $count',
      style: TextStyle(color: context.workbenchColors.primary, fontSize: 11),
    ),
  );
}

class _CatalogSectionHeading extends StatelessWidget {
  final String title;
  final String subtitle;

  const _CatalogSectionHeading({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: TextStyle(
            color: context.workbenchColors.onSurfaceVariant,
            fontSize: 12,
            height: 1.45,
          ),
        ),
      ],
    ),
  );
}

class _RecipeTile extends StatelessWidget {
  final CatalogRecipe recipe;
  final List<CatalogVerticalCapability> capabilities;
  final bool added;
  final VoidCallback onUse;
  final VoidCallback onRemove;

  const _RecipeTile({
    required this.recipe,
    required this.capabilities,
    required this.added,
    required this.onUse,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: ExpansionTile(
      key: PageStorageKey<String>('recipe-${recipe.id}'),
      title: Text('${recipe.id} · ${catalogNaturalizeText(recipe.scenario)}'),
      subtitle: Text(
        catalogNaturalizeText(recipe.architecture),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: context.workbenchColors.onSurfaceVariant,
          fontSize: 11,
        ),
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DetailRow(
          label: '架构建议',
          value: catalogNaturalizeText(recipe.architecture),
        ),
        _DetailRow(
          label: '失败与边界',
          value: catalogNaturalizeText(recipe.failureFocus),
        ),
        _DetailRow(
          label: '相关功能',
          value: capabilities.isEmpty
              ? '未映射'
              : capabilities
                    .map((item) => catalogNaturalizeText(item.title))
                    .join('、'),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: added
              ? OutlinedButton.icon(
                  onPressed: onRemove,
                  icon: const Icon(Icons.close, size: 16),
                  label: const Text('移除参考'),
                )
              : TextButton.icon(
                  onPressed: onUse,
                  icon: const Icon(Icons.playlist_add),
                  label: const Text('添加为待审阅参考'),
                ),
        ),
      ],
    ),
  );
}

class _CapabilityTile extends StatelessWidget {
  final CatalogVerticalCapability capability;
  final List<CatalogRecipe> recipes;
  final List<CatalogCategory> categories;

  const _CapabilityTile({
    required this.capability,
    required this.recipes,
    required this.categories,
  });

  @override
  Widget build(BuildContext context) {
    final recipeNames = {
      for (final recipe in recipes) recipe.id: recipe.scenario,
    };
    final topicNames = {
      for (final category in categories) category.number: category.title,
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        key: PageStorageKey<String>('capability-${capability.id}'),
        title: Text(catalogNaturalizeText(capability.title)),
        subtitle: Text(
          catalogNaturalizeText(capability.summary),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: context.workbenchColors.onSurfaceVariant,
            fontSize: 11,
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DetailRow(
            label: '场景模板',
            value: capability.recipeIds
                .map(
                  (id) => catalogNaturalizeText('$id ${recipeNames[id] ?? ''}'),
                )
                .join('；'),
          ),
          _DetailRow(
            label: '涉及主题',
            value: capability.topicNumbers
                .map((number) => '$number ${topicNames[number] ?? ''}')
                .join('、'),
          ),
          _CaseGroup(
            title: '正常流程',
            cases: capability.normalCases.map(catalogNaturalizeText).toList(),
          ),
          _CaseGroup(
            title: '失败场景',
            cases: capability.failureCases.map(catalogNaturalizeText).toList(),
          ),
          _CaseGroup(
            title: '恢复场景',
            cases: capability.recoveryCases.map(catalogNaturalizeText).toList(),
          ),
          _CaseGroup(
            title: '验收关注',
            cases: capability.acceptanceCases
                .map(catalogNaturalizeText)
                .toList(),
          ),
          _StatusRow(status: capability.status),
        ],
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  final ObjectStatus status;

  const _StatusRow({required this.status});

  @override
  Widget build(BuildContext context) => _DetailRow(
    label: '状态',
    value:
        '设计决策：${decisionLabel(status.decision)}；'
        '工具功能：${toolCapabilityLabel(status.tool)}；'
        '目标实现：${implementationLabel(status.implementation)}；'
        '生成验收：${verificationLabel(status.verification)}',
  );
}

class _CaseGroup extends StatelessWidget {
  final String title;
  final List<String> cases;

  const _CaseGroup({required this.title, required this.cases});

  @override
  Widget build(BuildContext context) => _DetailRow(
    label: title,
    value: cases.isEmpty ? '未声明' : cases.map((item) => '· $item').join('\n'),
  );
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _DetailRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 104,
          child: Text(
            label,
            style: TextStyle(
              color: context.workbenchColors.onSurfaceVariant,
              fontSize: 11,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontSize: 11, height: 1.45),
          ),
        ),
      ],
    ),
  );
}
