import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'blueprint_requirement_summary.dart';

import 'step_progress.dart';
import 'workbench_appearance.dart';
import 'workflow.dart';

enum WorkbenchExportAction { blueprint, catalog }

/// 左侧五阶段导航：显示用户任务和真实进度，目录细项留在阶段内部。
class WorkbenchSidebar extends StatelessWidget {
  final bool collapsed;
  final VoidCallback? onToggle;
  final int currentStep;
  final BlueprintDocument blueprint;
  final CatalogSnapshot catalog;
  final CompositionPlan plan;
  final GenerationReadiness readiness;
  final bool starting;
  final bool awaitingSource;
  final ServiceAssemblyPlan? serviceAssembly;
  final ValueChanged<int> onStepSelected;
  final VoidCallback onQuickStart;

  const WorkbenchSidebar({
    super.key,
    required this.currentStep,
    this.collapsed = false,
    this.onToggle,
    required this.blueprint,
    required this.catalog,
    required this.plan,
    required this.readiness,
    this.starting = false,
    this.awaitingSource = false,
    this.serviceAssembly,
    required this.onStepSelected,
    required this.onQuickStart,
  });

  @override
  Widget build(BuildContext context) {
    if (collapsed) {
      return Material(
        color: context.workbenchColors.surfaceContainerLowest,
        child: SizedBox(
          width: 64,
          child: Column(
            children: [
              const SizedBox(height: 12),
              IconButton(
                tooltip: '展开阶段导航',
                onPressed: onToggle,
                icon: const Icon(Icons.menu),
              ),
              TextButton(onPressed: onQuickStart, child: const Text('开始')),
              const Divider(),
              Expanded(
                child: ListView(
                  children: [
                    for (final (index, step) in workflowSteps.indexed)
                      IconButton(
                        tooltip: step.title,
                        onPressed: () => onStepSelected(index),
                        icon: Icon(step.icon),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '查看审查与生成',
                onPressed: () => onStepSelected(workflowSteps.length - 1),
                icon: const Icon(Icons.fact_check_outlined),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      );
    }
    return Container(
      width: 296,
      color: context.workbenchColors.surfaceContainerLowest,
      padding: const EdgeInsets.fromLTRB(16, 20, 10, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (onToggle != null)
            IconButton(
              tooltip: '收起阶段导航',
              onPressed: onToggle,
              icon: const Icon(Icons.menu_open),
            ),
          _brand(context),
          const SizedBox(height: 18),
          Expanded(child: _stepList(context)),
          _status(context),
        ],
      ),
    );
  }

  Widget _brand(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(
                Icons.account_tree,
                color: colors.onPrimary,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                '服务端原型工作台',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '需求 → 架构 → 可运行工程',
          style: TextStyle(
            color: context.workbenchColors.onSurfaceVariant,
            fontSize: 11,
          ),
        ),
      ],
    );
  }

  Widget _stepList(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final entries = <Widget>[];
    for (var index = 0; index < workflowSteps.length; index++) {
      final step = workflowSteps[index];
      final selected = currentStep == index;
      final progress = starting && step.kind == StepKind.review
          ? const StepProgress(WorkbenchStepState.todo, '待设计')
          : stepProgress(
              step: step,
              blueprint: blueprint,
              catalog: catalog,
              plan: plan,
              readiness: readiness,
              awaitingSource: awaitingSource,
              serviceAssembly: serviceAssembly,
            );
      entries.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(5),
              onTap: () => onStepSelected(index),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                decoration: BoxDecoration(
                  color: selected
                      ? context.workbenchColors.primaryContainer
                      : null,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Row(
                  children: [
                    Icon(
                      step.icon,
                      size: 16,
                      color: selected
                          ? colors.primary
                          : context.workbenchColors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 18,
                      child: Text(
                        (index + 1).toString().padLeft(2, '0'),
                        style: TextStyle(
                          fontSize: 10,
                          fontFamily: 'Consolas',
                          color: selected
                              ? colors.primary
                              : context.workbenchColors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            step.title,
                            maxLines: 2,
                            style: TextStyle(
                              fontSize: 12,
                              color: selected
                                  ? context.workbenchColors.onSurface
                                  : context.workbenchColors.onSurfaceVariant,
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                            ),
                          ),
                          const SizedBox(height: 5),
                          _progressLabel(
                            context,
                            progress,
                            selected,
                            colors.primary,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return ListView(padding: EdgeInsets.zero, children: entries);
  }

  Widget _progressLabel(
    BuildContext context,
    StepProgress progress,
    bool selected,
    Color accent,
  ) {
    final color = switch (progress.state) {
      WorkbenchStepState.optional => context.workbenchColors.onSurfaceVariant,
      WorkbenchStepState.todo => context.workbenchColors.onSurfaceVariant,
      WorkbenchStepState.started =>
        selected ? accent : context.workbenchColors.primary,
      WorkbenchStepState.blocked => context.workbenchWarning,
    };
    return Text(progress.label, style: TextStyle(fontSize: 10, color: color));
  }

  Widget _status(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ready = readiness.ready && !awaitingSource;
    final label = starting
        ? '选择示例或从空白画板开始'
        : awaitingSource
        ? '设计已准入 · 待来源审查'
        : ready
        ? '可以生成运行工程'
        : '还缺 ${readiness.blockers.length} 项生成条件';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(color: context.workbenchColors.outlineVariant, height: 18),
        Row(
          children: [
            Icon(
              ready
                  ? Icons.check_circle_outline
                  : Icons.pending_actions_outlined,
              size: 15,
              color: ready ? colors.primary : context.workbenchWarning,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  color: context.workbenchColors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () => onStepSelected(workflowSteps.length - 1),
            icon: const Icon(Icons.rule_folder_outlined, size: 16),
            label: const Text('查看审查与生成'),
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: double.infinity,
          child: TextButton.icon(
            onPressed: onQuickStart,
            icon: const Icon(Icons.home_outlined, size: 15),
            label: const Text('开始'),
          ),
        ),
      ],
    );
  }
}

/// 顶部：当前步骤、全局计数、前后导航和文件操作。
class WorkbenchHeader extends StatelessWidget {
  final WorkflowStep step;
  final int stepIndex;
  final BlueprintDocument blueprint;
  final CompositionPlan plan;
  final GenerationReadiness readiness;
  final bool starting;
  final bool awaitingSource;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onOverview;
  final String draftStatus;
  final bool boardVisible;
  final VoidCallback? onToggleBoard;
  final VoidCallback onPreview;
  final VoidCallback onSave;
  final VoidCallback? onOpenDraft;
  final VoidCallback onImport;
  final VoidCallback onExportBlueprint;
  final VoidCallback onExportCatalog;
  final VoidCallback? onGenerationResult;
  final ThemeMode appearance;
  final ValueChanged<ThemeMode>? onAppearanceChanged;
  final VoidCallback? onGenerationDefaults;

  const WorkbenchHeader({
    super.key,
    required this.step,
    required this.stepIndex,
    required this.blueprint,
    required this.plan,
    required this.readiness,
    this.starting = false,
    this.awaitingSource = false,
    required this.onPrevious,
    required this.onNext,
    required this.onOverview,
    this.draftStatus = '',
    this.boardVisible = false,
    this.onToggleBoard,
    required this.onPreview,
    required this.onSave,
    this.onOpenDraft,
    required this.onImport,
    required this.onExportBlueprint,
    required this.onExportCatalog,
    this.onGenerationResult,
    this.appearance = ThemeMode.system,
    this.onAppearanceChanged,
    this.onGenerationDefaults,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        _buildHeader(context, constraints.maxWidth),
  );

  Widget _buildHeader(BuildContext context, double width) {
    final colors = Theme.of(context).colorScheme;
    final compact = width < 1100;
    final veryCompact = width < 900;
    final useActionMenu = width < 500;
    final showSettingsDefaults = !useActionMenu && onGenerationDefaults != null;
    final requirements = BlueprintRequirementSummary.fromBlueprint(blueprint);
    return Container(
      height: 78,
      padding: EdgeInsets.symmetric(horizontal: widePadding(width)),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: context.workbenchColors.outlineVariant),
        ),
      ),
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: veryCompact
              ? IconButton.styleFrom(
                  minimumSize: width < 540
                      ? const Size.square(36)
                      : const Size.square(40),
                  padding: EdgeInsets.all(width < 540 ? 6 : 8),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                )
              : null,
        ),
        child: Row(
          children: [
            Icon(step.icon, color: colors.primary, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    boardVisible
                        ? blueprint.project.name
                        : stepIndex == 0
                        ? '开始'
                        : step.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                    ),
                  ),
                  Text(
                    draftStatus,
                    key: const ValueKey('draft-status'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.workbenchColors.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            if (!veryCompact && !starting) ...[
              if (boardVisible)
                Text(
                  '${blueprint.architecture.roles.length} 个服务 · ${blueprint.architecture.moduleInstances.length} 个模块',
                  style: Theme.of(context).textTheme.bodyMedium,
                )
              else
                Tooltip(
                  message: requirements.explanation,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '在线需求 ${requirements.online}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        Text(
                          '文字需求 ${requirements.text}',
                          style: TextStyle(
                            fontSize: 10,
                            color: context.workbenchColors.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          '本地能力 ${requirements.local}',
                          style: TextStyle(
                            fontSize: 10,
                            color: context.workbenchColors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              _Metric(
                label: '阻断',
                value: '${readiness.blockers.length}',
                warning: readiness.blockers.isNotEmpty,
              ),
              _Metric(
                label: '运行工程',
                value: awaitingSource
                    ? '待审查'
                    : readiness.ready
                    ? '就绪'
                    : '未就绪',
                warning: awaitingSource || !readiness.ready,
              ),
              const SizedBox(width: 10),
            ],
            if (!useActionMenu)
              IconButton(
                tooltip: '最近生成结果（本次会话）',
                onPressed: onGenerationResult,
                icon: const Icon(Icons.task_alt_outlined),
              ),
            if (onToggleBoard != null)
              if (compact)
                IconButton(
                  key: const ValueKey('workbench-architecture-board'),
                  tooltip: boardVisible ? '返回五阶段表单' : '打开架构画板',
                  isSelected: boardVisible,
                  onPressed: onToggleBoard,
                  icon: const Icon(Icons.space_dashboard_outlined),
                  selectedIcon: const Icon(Icons.view_list_outlined),
                )
              else
                TextButton.icon(
                  key: const ValueKey('workbench-architecture-board'),
                  onPressed: onToggleBoard,
                  icon: Icon(
                    boardVisible
                        ? Icons.view_list_outlined
                        : Icons.space_dashboard_outlined,
                    size: 18,
                  ),
                  label: Text(boardVisible ? '五阶段表单' : '架构画板'),
                ),
            if (!useActionMenu) ...[
              IconButton(
                tooltip: '架构总览',
                onPressed: onOverview,
                icon: const Icon(Icons.account_tree_outlined),
              ),
              IconButton(
                tooltip: '打开草稿',
                onPressed: onOpenDraft,
                icon: const Icon(Icons.folder_open_outlined),
              ),
            ],
            if (onAppearanceChanged != null || showSettingsDefaults)
              PopupMenuButton<Object>(
                key: const ValueKey('workbench-appearance'),
                tooltip: showSettingsDefaults ? '工作台设置' : '外观',
                icon: Icon(
                  showSettingsDefaults
                      ? Icons.settings_outlined
                      : Icons.brightness_6_outlined,
                ),
                onSelected: (action) {
                  if (action is ThemeMode) {
                    onAppearanceChanged?.call(action);
                  } else {
                    onGenerationDefaults?.call();
                  }
                },
                itemBuilder: (_) => [
                  if (onAppearanceChanged != null) ...[
                    for (final mode in ThemeMode.values)
                      CheckedPopupMenuItem(
                        key: ValueKey('workbench-appearance:${mode.name}'),
                        value: mode,
                        checked: mode == appearance,
                        child: Text(appearanceLabel(mode)),
                      ),
                    if (showSettingsDefaults) const PopupMenuDivider(),
                  ],
                  if (showSettingsDefaults)
                    const PopupMenuItem(
                      key: ValueKey('workbench-generation-defaults'),
                      value: 'defaults',
                      child: Text('生成默认方案'),
                    ),
                ],
              ),
            TextFieldTapRegion(
              child: IconButton(
                tooltip: '导入蓝图 JSON',
                onPressed: onImport,
                icon: const Icon(Icons.file_open_outlined),
              ),
            ),
            if (useActionMenu)
              _actionMenu()
            else ...[
              PopupMenuButton<WorkbenchExportAction>(
                tooltip: '导出蓝图或目录',
                onSelected: (action) => switch (action) {
                  WorkbenchExportAction.blueprint => onExportBlueprint(),
                  WorkbenchExportAction.catalog => onExportCatalog(),
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: WorkbenchExportAction.blueprint,
                    child: Text('蓝图与组合报告'),
                  ),
                  PopupMenuItem(
                    value: WorkbenchExportAction.catalog,
                    child: Text('完整选项目录快照'),
                  ),
                ],
                icon: const Icon(Icons.file_download_outlined),
              ),
              IconButton(
                tooltip: '预览蓝图 JSON',
                onPressed: onPreview,
                icon: const Icon(Icons.data_object_outlined),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: '上一步',
                onPressed: _previousAction,
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: '下一步',
                onPressed: _nextAction,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
            const SizedBox(width: 4),
            if (compact)
              IconButton(
                tooltip: '保存草稿',
                onPressed: onSave,
                icon: const Icon(Icons.save_outlined),
              )
            else
              FilledButton.icon(
                onPressed: onSave,
                icon: const Icon(Icons.save_outlined, size: 17),
                label: const Text('保存草稿'),
              ),
          ],
        ),
      ),
    );
  }

  VoidCallback? get _previousAction => stepIndex == 0 ? null : onPrevious;

  VoidCallback? get _nextAction =>
      stepIndex == workflowSteps.length - 1 ? null : onNext;

  Widget _actionMenu() => PopupMenuButton<VoidCallback>(
    key: const ValueKey('workbench-compact-actions'),
    tooltip: '更多工作台操作',
    onSelected: (action) => action(),
    itemBuilder: (context) => [
      for (final (label, action) in <(String, VoidCallback?)>[
        ('最近生成结果（本次会话）', onGenerationResult),
        ('架构总览', onOverview),
        ('打开草稿', onOpenDraft),
        if (onGenerationDefaults != null) ('生成默认方案', onGenerationDefaults),
        ('蓝图与组合报告', onExportBlueprint),
        ('完整选项目录快照', onExportCatalog),
        ('预览蓝图 JSON', onPreview),
        ('上一步', _previousAction),
        ('下一步', _nextAction),
      ])
        PopupMenuItem<VoidCallback>(
          value: action,
          enabled: action != null,
          child: Text(label),
        ),
    ],
  );

  double widePadding(double width) => width < 900 ? 18 : 30;
}

class _Metric extends StatelessWidget {
  final String label;
  final String value;
  final bool warning;

  const _Metric({
    required this.label,
    required this.value,
    this.warning = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: warning
                  ? context.workbenchWarning
                  : context.workbenchColors.onSurface,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              color: context.workbenchColors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
