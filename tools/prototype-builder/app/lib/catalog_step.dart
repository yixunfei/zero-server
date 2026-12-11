import 'package:flutter/material.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_editor_step.dart';
import 'configuration_editor_step.dart';
import 'shared_widgets.dart' as shared;
import 'source_editor_step.dart';
import 'step_progress.dart';
import 'terminology.dart';
import 'workflow.dart';
import 'workbench_appearance.dart';

/// 一个目录主题步骤：先建立作用对象，再确认方案，最后补充配置或来源。
class CatalogStep extends StatefulWidget {
  final WorkflowStep step;
  final int stepIndex;
  final CatalogSnapshot catalog;
  final BlueprintDocument blueprint;
  final void Function(CatalogOption option, String candidate, String scopeRef)
  onCandidateToggled;
  final void Function(CatalogOption option, String policyId, String scopeRef)
  onPolicyToggled;
  final ValueChanged<ArchitectureBlueprint> onArchitectureChanged;
  final ValueChanged<List<ConfigValue>> onConfigurationChanged;
  final ValueChanged<List<ArtifactSource>> onArtifactsChanged;
  final ValueChanged<List<RepositorySpec>> onRepositoriesChanged;
  final ValueChanged<String> onOpenStep;

  const CatalogStep({
    super.key,
    required this.step,
    required this.stepIndex,
    required this.catalog,
    required this.blueprint,
    required this.onCandidateToggled,
    required this.onPolicyToggled,
    required this.onArchitectureChanged,
    required this.onConfigurationChanged,
    required this.onArtifactsChanged,
    required this.onRepositoriesChanged,
    required this.onOpenStep,
  });

  @override
  State<CatalogStep> createState() => _CatalogStepState();
}

enum _OptionFilter { all, selected, unselected }

class _CatalogStepState extends State<CatalogStep> {
  final _search = TextEditingController();
  String _query = '';
  _OptionFilter _filter = _OptionFilter.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final categories = _categories;
    final stats = stepSelectionStats(
      step: widget.step,
      catalog: widget.catalog,
      blueprint: widget.blueprint,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        shared.StepIntro(step: widget.step, stepIndex: widget.stepIndex),
        const SizedBox(height: 28),
        if (widget.step.collections.isNotEmpty) ...[
          _sectionHeading(
            context,
            number: '1',
            title: '建立作用对象',
            body: '这些对象是选项的作用域。对象 ID 用于跨页引用，显示名可以随时修改。',
          ),
          ArchitectureGraphEditor(
            architecture: widget.blueprint.architecture,
            collections: widget.step.collections,
            onChanged: widget.onArchitectureChanged,
          ),
          if (widget.step.id == 'roles')
            RolePlacementEditor(
              blueprint: widget.blueprint,
              onChanged: widget.onArchitectureChanged,
            ),
          if (widget.step.id == 'communication')
            MessageContractEditor(
              blueprint: widget.blueprint,
              onChanged: widget.onArchitectureChanged,
            ),
          const SizedBox(height: 30),
        ],
        _sectionHeading(
          context,
          number: widget.step.collections.isEmpty ? '1' : '2',
          title: '确认方案',
          body:
              '目录保留全部候选。选择只记录设计决定，不表示 provider 已经实现；'
              '未实现的选项会继续作为缺口出现在审查页。',
        ),
        _toolbar(stats),
        const SizedBox(height: 14),
        ..._categorySections(categories),
        if (_hasConfigurationSection) ...[
          const SizedBox(height: 30),
          _sectionHeading(
            context,
            number: widget.step.collections.isEmpty ? '2' : '3',
            title: '补充配置字段',
            body: '只填写需要覆盖或新增的字段；默认值和来源链仍由目录与组合器解释。',
          ),
          ConfigurationEditor(
            values: widget.blueprint.configuration,
            dictionary: widget.catalog.configurationFields,
            onChanged: widget.onConfigurationChanged,
          ),
        ],
        if (_hasSourceSection) ...[
          const SizedBox(height: 30),
          _sectionHeading(
            context,
            number: widget.step.collections.isEmpty ? '2' : '3',
            title: '声明实现来源',
            body: '来源只描述地址、版本、摘要、许可证和凭据引用；工具不会下载或保存凭据值。',
          ),
          SourceEditor(
            artifacts: widget.blueprint.artifacts,
            repositories: widget.blueprint.repositories,
            onArtifactsChanged: widget.onArtifactsChanged,
            onRepositoriesChanged: widget.onRepositoriesChanged,
          ),
        ],
      ],
    );
  }

  bool get _hasConfigurationSection => widget.step.id == 'configuration';

  bool get _hasSourceSection => widget.step.id == 'build';

  List<CatalogCategory> get _categories => [
    for (final category in widget.catalog.categories)
      if (widget.step.topicNumbers.contains(category.number)) category,
  ];

  Widget _sectionHeading(
    BuildContext context, {
    required String number,
    required String title,
    required String body,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary.withValues(alpha: .16),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            number,
            style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                body,
                style: TextStyle(
                  color: context.workbenchColors.onSurfaceVariant,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _toolbar(StepSelectionStats stats) => Container(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: BoxDecoration(
      color: context.workbenchColors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: context.workbenchColors.outlineVariant),
    ),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _search,
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
                decoration: InputDecoration(
                  labelText: '搜索本页选项、候选或配置字段',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清除搜索',
                          onPressed: () {
                            _search.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close, size: 18),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '已选 ${stats.selectedOptionIds.length} / ${stats.optionIds.length} 个选项族',
              style: TextStyle(
                fontSize: 12,
                color: context.workbenchColors.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _filterChip('全部', _OptionFilter.all),
            const SizedBox(width: 6),
            _filterChip('已选择', _OptionFilter.selected),
            const SizedBox(width: 6),
            _filterChip('未选择', _OptionFilter.unselected),
          ],
        ),
      ],
    ),
  );

  Widget _filterChip(String label, _OptionFilter filter) => ChoiceChip(
    label: Text(label, style: const TextStyle(fontSize: 11)),
    selected: _filter == filter,
    visualDensity: VisualDensity.compact,
    onSelected: (_) => setState(() => _filter = filter),
  );

  List<Widget> _categorySections(List<CatalogCategory> categories) {
    final result = <Widget>[];
    for (final category in categories) {
      if (category.extensionSlot) {
        result.add(
          const shared.EmptyState(
            icon: Icons.extension_outlined,
            title: '保留的目录扩展位',
            body: '第 22 项尚未命名。它不会出现在普通主题页，也不会影响当前可生成范围。',
          ),
        );
        continue;
      }
      final options = category.optionIds
          .map(widget.catalog.option)
          .whereType<CatalogOption>()
          .where(_matches)
          .toList(growable: false);
      if (categories.length > 1) {
        result.add(
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 8),
            child: Text(
              '${category.number}  ${category.title}',
              style: TextStyle(
                color: context.workbenchColors.onSurfaceVariant,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        );
      }
      if (options.isEmpty) {
        result.add(
          const shared.EmptyState(
            icon: Icons.search_off,
            title: '没有匹配的选项',
            body: '调整搜索词或切回“全部”，目录中的其他候选仍然保留。',
          ),
        );
      }
      result.addAll(
        options.map(
          (option) => CatalogOptionCard(
            key: ValueKey(option.id),
            option: option,
            currentStepId: widget.step.id,
            projectScopeRef: widget.blueprint.project.id,
            policies: widget.catalog.policies,
            scopes: widget.blueprint.architecture.allObjects
                .where((object) => object.scope == option.scope)
                .toList(growable: false),
            selections: widget.blueprint.selections
                .where(
                  (selection) =>
                      selection.optionId == option.id &&
                      selection.scope == option.scope,
                )
                .toList(growable: false),
            onCandidateToggled: widget.onCandidateToggled,
            onPolicyToggled: widget.onPolicyToggled,
            onOpenStep: widget.onOpenStep,
          ),
        ),
      );
    }
    return result;
  }

  bool _matches(CatalogOption option) {
    final hasSelection = widget.blueprint.selections.any(
      (selection) => selection.optionId == option.id,
    );
    if (_filter == _OptionFilter.selected && !hasSelection) return false;
    if (_filter == _OptionFilter.unselected && hasSelection) return false;
    if (_query.isEmpty) return true;
    final policies = widget.catalog.policies
        .where((policy) => option.policyIds.contains(policy.id))
        .map((policy) => '${policy.id} ${policy.summary}');
    return [
      option.id,
      option.title,
      option.description,
      option.relationSpecification,
      option.candidateSpecification ?? '',
      option.scenarioSpecification ?? '',
      ...option.candidates,
      for (final candidate in option.candidates)
        catalogCandidateDisplayLabel(option.id, candidate),
      for (final candidate in option.candidates)
        catalogNaturalizeText(
          catalogCandidatePresentation(option.id, candidate)?.description ?? '',
        ),
      ...option.configPaths,
      ...policies,
    ].join(' ').toLowerCase().contains(_query);
  }
}

/// 单个选项族。
class CatalogOptionCard extends StatefulWidget {
  final CatalogOption option;
  final String currentStepId;
  final String projectScopeRef;
  final List<CatalogPolicy> policies;
  final List<BlueprintObject> scopes;
  final List<Selection> selections;
  final void Function(CatalogOption option, String candidate, String scopeRef)
  onCandidateToggled;
  final void Function(CatalogOption option, String policyId, String scopeRef)
  onPolicyToggled;
  final ValueChanged<String> onOpenStep;

  const CatalogOptionCard({
    super.key,
    required this.option,
    required this.currentStepId,
    required this.projectScopeRef,
    required this.policies,
    required this.scopes,
    required this.selections,
    required this.onCandidateToggled,
    required this.onPolicyToggled,
    required this.onOpenStep,
  });

  @override
  State<CatalogOptionCard> createState() => _CatalogOptionCardState();
}

class _CatalogOptionCardState extends State<CatalogOptionCard> {
  String? _scopeRef;
  bool _showAllCandidates = false;
  bool _showPolicies = false;

  @override
  void initState() {
    super.initState();
    _scopeRef = _initialScopeRef;
  }

  @override
  void didUpdateWidget(covariant CatalogOptionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_scopeRef == null && widget.selections.isNotEmpty) {
      _scopeRef = _initialScopeRef;
    } else if (_scopeRef != null &&
        !widget.scopes.any((object) => object.id == _scopeRef)) {
      _scopeRef = null;
    }
  }

  String? get _initialScopeRef {
    if (widget.option.scope == ScopeKind.project) {
      return widget.projectScopeRef;
    }
    return widget.selections.isEmpty ? null : widget.selections.first.scopeRef;
  }

  String? get _effectiveScopeRef {
    if (widget.option.scope == ScopeKind.project) {
      return widget.projectScopeRef;
    }
    if (_scopeRef == null ||
        !widget.scopes.any((object) => object.id == _scopeRef)) {
      return null;
    }
    return _scopeRef;
  }

  Selection? get _selection {
    final ref = _effectiveScopeRef;
    if (ref == null) return null;
    for (final selection in widget.selections) {
      if (selection.scopeRef == ref) return selection;
    }
    return null;
  }

  bool get _expanded => _selection != null;

  @override
  Widget build(BuildContext context) {
    final option = widget.option;
    final colors = Theme.of(context).colorScheme;
    final selection = _selection;
    final selectedCount = selection?.values.length ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: context.workbenchColors.surfaceContainer,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(7),
          side: BorderSide(
            color: selection == null
                ? context.workbenchColors.outlineVariant
                : colors.primary.withValues(alpha: .32),
          ),
        ),
        child: ExpansionTile(
          key: PageStorageKey<String>('option-${option.id}'),
          initiallyExpanded: _expanded,
          tilePadding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          leading: Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selection == null
                  ? context.workbenchColors.surfaceContainerHigh
                  : colors.primary.withValues(alpha: .18),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Icon(
              selection == null ? Icons.tune : Icons.check,
              size: 17,
              color: selection == null
                  ? context.workbenchColors.onSurfaceVariant
                  : colors.primary,
            ),
          ),
          title: Row(
            children: [
              Flexible(
                child: Text(
                  catalogNaturalizeText(option.title),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 8),
              shared.StatusPill(
                text: relationLabel(option.relation),
                color: context.workbenchColors.secondary,
              ),
              const SizedBox(width: 6),
              shared.StatusPill(
                text: scopeLabel(option.scope),
                color: context.workbenchColors.tertiary,
              ),
              if (selectedCount > 0) ...[
                const SizedBox(width: 6),
                shared.StatusPill(
                  text: '已选 $selectedCount',
                  color: colors.primary,
                ),
              ],
            ],
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              catalogNaturalizeText(option.description),
              style: TextStyle(
                color: context.workbenchColors.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ),
          children: [
            if (option.scope != ScopeKind.project) ...[
              _scopeSelector(context),
              const SizedBox(height: 12),
            ],
            _candidateSection(context, selection),
            if (option.policyIds.isNotEmpty) ..._policySection(selection),
            const SizedBox(height: 6),
            _technicalDetails(context),
          ],
        ),
      ),
    );
  }

  Widget _scopeSelector(BuildContext context) {
    final scopes = widget.scopes;
    final missing = scopes.isEmpty;
    final targetStepId = stepIdForScope(widget.option.scope);
    final sameStep = targetStepId == widget.currentStepId;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '作用对象：${scopeObjectLabel(widget.option.scope)}',
                  style: TextStyle(
                    fontSize: 12,
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
              ),
              if (missing && !sameStep)
                TextButton.icon(
                  onPressed: () => widget.onOpenStep(targetStepId),
                  icon: const Icon(Icons.arrow_forward, size: 16),
                  label: Text('前往${workflowStepById(targetStepId).title}'),
                ),
            ],
          ),
          if (missing)
            Text(
              sameStep
                  ? '这个选项只对具体的${scopeObjectLabel(widget.option.scope)}生效。'
                        '请先在上方“建立作用对象”中创建一个对象，再回到这里选择。'
                  : '这个选项只对具体的${scopeObjectLabel(widget.option.scope)}生效。'
                        '请先在“${workflowStepById(targetStepId).title}”建立对象，再回来选择。',
              style: TextStyle(
                color: context.workbenchWarning,
                fontSize: 11,
                height: 1.4,
              ),
            )
          else
            DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                value: _effectiveScopeRef,
                hint: const Text('选择作用对象'),
                items: [
                  for (final object in scopes)
                    DropdownMenuItem(
                      value: object.id,
                      child: Text(
                        '${object.name} · ${object.id}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => setState(() => _scopeRef = value),
              ),
            ),
        ],
      ),
    );
  }

  Widget _candidateSection(BuildContext context, Selection? selection) {
    final candidates = widget.option.candidates;
    final kind = widget.option.candidateKind;
    final described = candidates.any(
      (candidate) =>
          catalogCandidatePresentation(widget.option.id, candidate) != null,
    );
    // 实现候选保持紧凑 chip；其他语义使用带说明的选择行，避免把流程节点、
    // 建议值或预算维度伪装成同一类“实现”。
    final useRows = described || kind != CatalogCandidateKind.implementation;
    final collapsedLimit = useRows ? 12 : 6;
    final visible = _showAllCandidates || candidates.length <= collapsedLimit
        ? candidates
        : candidates.take(collapsedLimit).toList(growable: false);
    final boundary = widget.option.scenarioSpecification?.trim();
    final ref = _effectiveScopeRef;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _candidateSectionTitle(candidates.length),
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          _candidateHint,
          style: TextStyle(
            color: context.workbenchColors.onSurfaceVariant,
            fontSize: 11,
            height: 1.4,
          ),
        ),
        if (boundary != null && boundary.isNotEmpty) ...[
          const SizedBox(height: 8),
          _boundaryNote(boundary),
        ],
        const SizedBox(height: 8),
        if (useRows)
          ...visible.indexed.map(
            (entry) => _CandidateRow(
              label: catalogCandidateDisplayLabel(widget.option.id, entry.$2),
              description:
                  catalogCandidatePresentation(widget.option.id, entry.$2) ==
                      null
                  ? null
                  : catalogNaturalizeText(
                      catalogCandidatePresentation(
                        widget.option.id,
                        entry.$2,
                      )!.description,
                    ),
              selected: selection?.values.contains(entry.$2) ?? false,
              multi: !_isSingleChoice,
              stepNumber: kind == CatalogCandidateKind.workflow
                  ? entry.$1 + 1
                  : null,
              onTap: ref == null
                  ? null
                  : () =>
                        widget.onCandidateToggled(widget.option, entry.$2, ref),
              detail: (selection?.values.contains(entry.$2) ?? false)
                  ? _candidateDetail(context, entry.$2)
                  : null,
            ),
          )
        else ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final candidate in visible)
                Tooltip(
                  message: catalogCandidateDisplayLabel(
                    widget.option.id,
                    candidate,
                  ),
                  waitDuration: const Duration(milliseconds: 400),
                  child: FilterChip(
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 230),
                      child: Text(
                        catalogCandidateDisplayLabel(
                          widget.option.id,
                          candidate,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                    selected: selection?.values.contains(candidate) ?? false,
                    onSelected: ref == null
                        ? null
                        : (_) => widget.onCandidateToggled(
                            widget.option,
                            candidate,
                            ref,
                          ),
                    visualDensity: VisualDensity.compact,
                    side: BorderSide(
                      color: context.workbenchColors.outlineVariant,
                    ),
                    backgroundColor:
                        context.workbenchColors.surfaceContainerHigh,
                    selectedColor: context.workbenchColors.primaryContainer,
                  ),
                ),
            ],
          ),
          for (final candidate in visible)
            if (selection?.values.contains(candidate) ?? false)
              _candidateDetail(context, candidate),
        ],
        if (candidates.length > collapsedLimit)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () =>
                  setState(() => _showAllCandidates = !_showAllCandidates),
              child: Text(
                _showAllCandidates
                    ? '收起候选'
                    : '展开其余 ${candidates.length - collapsedLimit} 项',
              ),
            ),
          ),
      ],
    );
  }

  /// 已选候选的技术细节：直接挂在候选行下面，未选中的候选保持一行。
  Widget _candidateDetail(BuildContext context, String candidate) {
    final option = widget.option;
    final presentation = catalogCandidatePresentation(option.id, candidate);
    final description = presentation?.description.trim();
    final scenario = option.scenarioSpecification?.trim();
    final candidateSpec = option.candidateSpecification?.trim();
    return Padding(
      padding: const EdgeInsets.only(left: 28, bottom: 6),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: PageStorageKey<String>(
            'candidate-detail-${option.id}-$candidate',
          ),
          tilePadding: const EdgeInsets.symmetric(horizontal: 6),
          childrenPadding: const EdgeInsets.only(bottom: 6),
          initiallyExpanded: true,
          leading: Icon(
            Icons.segment,
            size: 14,
            color: context.workbenchColors.onSurfaceVariant,
          ),
          title: Text(
            '已选候选 · 技术细节',
            style: TextStyle(
              fontSize: 10.5,
              color: context.workbenchColors.onSurfaceVariant,
            ),
          ),
          children: [
            shared.TechnicalDetailPanel(
              title: catalogCandidateDisplayLabel(option.id, candidate),
              subtitle: '目录声明与派生关系；选择只记录设计决定，不表示 provider 已实现。',
              icon: Icons.code,
              lines: [
                if (description != null && description.isNotEmpty)
                  '候选说明：${catalogNaturalizeText(description)}',
                if (scenario != null && scenario.isNotEmpty)
                  '适用边界：${catalogNaturalizeText(scenario)}',
                if (option.relationSpecification.trim().isNotEmpty)
                  '选择关系：${option.relationSpecification}',
                if (candidateSpec != null && candidateSpec.isNotEmpty)
                  '候选语义：${catalogNaturalizeText(catalogCandidateSpecificationDisplayText(option.id, candidateSpec))}',
                '配置字段：${option.configPaths.isEmpty ? '未声明' : option.configPaths.join('、')}',
                '目录来源：${option.source}',
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _boundaryNote(String text) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
    decoration: BoxDecoration(
      color: context.workbenchColors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(5),
      border: Border(
        left: BorderSide(color: context.workbenchWarning, width: 2),
      ),
    ),
    child: Text(
      '适用边界：${catalogNaturalizeText(text)}',
      style: TextStyle(
        color: context.workbenchColors.onSurfaceVariant,
        fontSize: 11,
        height: 1.45,
      ),
    ),
  );

  /// Keep the checkbox/radio icon aligned with `_toggleCandidate`: only
  /// single, repeat-single and value replace the previous choice.
  bool get _isSingleChoice =>
      widget.option.relation == SelectionRelation.single ||
      widget.option.relation == SelectionRelation.repeatSingle ||
      widget.option.relation == SelectionRelation.value;

  String _candidateSectionTitle(int count) {
    final override = catalogOptionPresentation(widget.option.id).candidateTitle;
    if (override != null) return '${catalogNaturalizeText(override)}（$count）';
    return '${catalogCandidateKindTitle(widget.option.candidateKind)}（$count）';
  }

  String get _candidateHint {
    final override = catalogOptionPresentation(widget.option.id).candidateHint;
    if (override != null) return catalogNaturalizeText(override);
    final kindHint = catalogCandidateKindHint(widget.option.candidateKind);
    if (widget.option.relation == SelectionRelation.derived) {
      return '由其他决策派生；这里只记录允许覆盖的派生项。';
    }
    if (_isSingleChoice) {
      return '$kindHint 同一作用域只能保留一个候选；再次点击已选项可取消。';
    }
    return '$kindHint 可以同时选择多项；未选中的项不会进入本次设计。';
  }

  List<Widget> _policySection(Selection? selection) {
    if (selection == null) {
      return [
        SizedBox(height: 8),
        Text(
          '选择候选后，可以确认这组选项适用的保护规则。',
          style: TextStyle(
            color: context.workbenchColors.onSurfaceVariant,
            fontSize: 11,
          ),
        ),
      ];
    }
    final policies = widget.policies
        .where((policy) => widget.option.policyIds.contains(policy.id))
        .toList(growable: false);
    final visible = _showPolicies ? policies : policies.take(4).toList();
    return [
      const Divider(height: 24),
      Row(
        children: [
          const Text(
            '保护规则',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '规则选择会随蓝图保存，供后续实现和验收核对。',
              style: TextStyle(
                color: context.workbenchColors.onSurfaceVariant,
                fontSize: 11,
              ),
            ),
          ),
          if (policies.length > 4)
            TextButton(
              onPressed: () => setState(() => _showPolicies = !_showPolicies),
              child: Text(_showPolicies ? '收起' : '展开全部 ${policies.length} 条'),
            ),
        ],
      ),
      const SizedBox(height: 4),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final policy in visible)
            Tooltip(
              message: [
                policy.id,
                if (policy.trigger.isNotEmpty)
                  '触发：${catalogNaturalizeText(policy.trigger)}',
                if (policy.actions.isNotEmpty)
                  '动作：${catalogNaturalizeText(policy.actions)}',
                if (policy.parametersAndAcceptance.isNotEmpty)
                  '参数与验收：${catalogNaturalizeText(policy.parametersAndAcceptance)}',
              ].join('\n'),
              child: FilterChip(
                label: Text(
                  policy.summary.isEmpty
                      ? policy.id
                      : catalogNaturalizeText(policy.summary),
                  style: const TextStyle(fontSize: 10),
                ),
                selected: selection.ruleRefs.contains(policy.id),
                onSelected: (_) => widget.onPolicyToggled(
                  widget.option,
                  policy.id,
                  selection.scopeRef,
                ),
                visualDensity: VisualDensity.compact,
              ),
            ),
        ],
      ),
    ];
  }

  Widget _technicalDetails(BuildContext context) => Theme(
    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
    child: ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(top: 4),
      leading: Icon(
        Icons.code,
        size: 16,
        color: context.workbenchColors.onSurfaceVariant,
      ),
      title: Text(
        '技术细节',
        style: TextStyle(
          fontSize: 12,
          color: context.workbenchColors.onSurfaceVariant,
        ),
      ),
      children: [
        _detailRow('目录 ID', widget.option.id),
        _detailRow(
          '候选语义',
          catalogCandidateKindTitle(widget.option.candidateKind),
        ),
        _detailRow(
          '选择关系',
          '${widget.option.relationSpecification.isEmpty ? relationLabel(widget.option.relation) : widget.option.relationSpecification}'
              ' · ${relationHint(widget.option.relation)}',
        ),
        if (widget.option.candidateSpecification != null)
          _detailRow(
            '候选说明',
            catalogNaturalizeText(
              catalogCandidateSpecificationDisplayText(
                widget.option.id,
                widget.option.candidateSpecification!,
              ),
            ),
          ),
        if (widget.option.scenarioSpecification != null)
          _detailRow(
            '适用边界',
            catalogNaturalizeText(widget.option.scenarioSpecification!),
          ),
        _detailRow(
          '配置字段',
          widget.option.configPaths.isEmpty
              ? '未声明'
              : widget.option.configPaths.join('、'),
        ),
        _detailRow(
          '保护规则',
          widget.option.policyIds.isEmpty
              ? '未声明'
              : widget.option.policyIds.join('、'),
        ),
        _detailRow('目录来源', widget.option.source),
        _detailRow('状态', _statusText()),
      ],
    ),
  );

  /// 目录默认状态不是逐项核定结果；默认四元组直接显示会制造精度错觉。
  String _statusText() {
    final status = widget.option.status;
    final isCatalogDefault =
        status.decision == DecisionState.pending &&
        status.tool == ToolCapabilityState.browsable &&
        status.implementation == ImplementationState.absent &&
        status.verification == VerificationState.generatable;
    if (isCatalogDefault) {
      return '未逐项核定（目录默认值；不代表实现、可生成或验收承诺）';
    }
    return '设计决策：${decisionLabel(status.decision)} · '
        '工具：${toolCapabilityLabel(status.tool)} · '
        '实现：${implementationLabel(status.implementation)} · '
        '验收：${verificationLabel(status.verification)}';
  }

  Widget _detailRow(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 80,
          child: Text(
            label,
            style: TextStyle(
              color: context.workbenchColors.onSurfaceVariant,
              fontSize: 11,
            ),
          ),
        ),
        Expanded(
          child: Text(value, style: const TextStyle(fontSize: 11, height: 1.4)),
        ),
      ],
    ),
  );
}

/// 带业务说明的候选行，用于避免把复合说明压成无法理解的 chip。
class _CandidateRow extends StatelessWidget {
  final String label;
  final String? description;
  final bool selected;
  final bool multi;
  final int? stepNumber;
  final VoidCallback? onTap;
  final Widget? detail;

  const _CandidateRow({
    required this.label,
    required this.description,
    required this.selected,
    required this.multi,
    this.stepNumber,
    required this.onTap,
    this.detail,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    final accent = enabled
        ? (selected ? colors.primary : context.workbenchColors.onSurfaceVariant)
        : context.workbenchColors.outline;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            selected: selected,
            enabled: enabled,
            button: true,
            label: description == null ? label : '$label。$description',
            child: Material(
              color: selected
                  ? context.workbenchColors.primaryContainer
                  : context.workbenchColors.surfaceContainerLow,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
                side: BorderSide(
                  color: selected
                      ? colors.primary.withValues(alpha: .38)
                      : context.workbenchColors.outlineVariant,
                ),
              ),
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (stepNumber != null) ...[
                        Container(
                          width: 22,
                          height: 22,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: selected
                                ? colors.primary.withValues(alpha: .18)
                                : context.workbenchColors.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Text(
                            '$stepNumber',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: selected
                                  ? colors.primary
                                  : context.workbenchColors.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Icon(
                        multi
                            ? (selected
                                  ? Icons.check_box
                                  : Icons.check_box_outline_blank)
                            : (selected
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_unchecked),
                        size: 18,
                        color: accent,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              label,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: enabled
                                    ? context.workbenchColors.onSurface
                                    : context.workbenchColors.onSurfaceVariant,
                              ),
                            ),
                            if (description != null) ...[
                              const SizedBox(height: 3),
                              Text(
                                description!,
                                style: TextStyle(
                                  fontSize: 11,
                                  height: 1.45,
                                  color: enabled
                                      ? context.workbenchColors.onSurfaceVariant
                                      : context
                                            .workbenchColors
                                            .onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          ?detail,
        ],
      ),
    );
  }
}
