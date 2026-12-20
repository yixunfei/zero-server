import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'blueprint_requirement_summary.dart';
import 'workbench_appearance.dart';
import 'workbench_panel_controls.dart';

class WorkbenchOverview extends StatelessWidget {
  final bool open;
  final double width;
  final double maxWidth;
  final VoidCallback onToggle;
  final ValueChanged<double> onResize;
  final Widget child;

  const WorkbenchOverview({
    super.key,
    required this.open,
    required this.width,
    required this.maxWidth,
    required this.onToggle,
    required this.onResize,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    const toggleKey = ValueKey('workbench-toggle-overview');
    if (!open) {
      return WorkbenchPanelTab(
        key: toggleKey,
        label: '概览',
        onPressed: onToggle,
      );
    }
    final actual = width.clamp(252.0, maxWidth);
    return SizedBox(
      width: actual,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Padding(padding: const EdgeInsets.only(left: 12), child: child),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: WorkbenchPanelDivider(
              key: const ValueKey('workbench-resize-overview'),
              width: actual,
              label: '蓝图概览',
              onResize: (v) => onResize(v.clamp(252.0, maxWidth)),
              onReset: () => onResize(286),
            ),
          ),
          Positioned(
            top: 27,
            right: 27,
            child: IconButton(
              key: toggleKey,
              tooltip: '收起蓝图概览',
              onPressed: onToggle,
              icon: const Icon(Icons.last_page, size: 18),
            ),
          ),
        ],
      ),
    );
  }
}

/// 右侧常驻概览：只显示当前蓝图的事实和下一步，不重复审查页的完整报告。
class OverviewPanel extends StatelessWidget {
  final BlueprintDocument blueprint;
  final CompositionPlan plan;
  final bool awaitingSource;
  final GenerationReadiness readiness;
  final ValueChanged<String> onOpenStep;
  final VoidCallback onOpenArchitectureOverview;
  final VoidCallback onOpenQuickStart;
  final VoidCallback? onRestartQuickStart;

  const OverviewPanel({
    super.key,
    required this.blueprint,
    required this.plan,
    required this.readiness,
    this.awaitingSource = false,
    required this.onOpenStep,
    required this.onOpenArchitectureOverview,
    required this.onOpenQuickStart,
    this.onRestartQuickStart,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final requirements = BlueprintRequirementSummary.fromBlueprint(blueprint);
    final objects = blueprint.architecture.allObjects.length;
    return Container(
      width: 262,
      margin: const EdgeInsets.only(top: 24, right: 24, bottom: 24),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: context.workbenchColors.outlineVariant),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '当前蓝图',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            ),
            const SizedBox(height: 12),
            _row(context, '项目', blueprint.project.name),
            _row(context, '在线需求', requirements.online),
            _row(context, '文字需求', requirements.text),
            _row(context, '本地能力', requirements.local),
            if (requirements.localAssignments > 0)
              _row(context, '本地分配', '${requirements.localAssignments} 项模块职责'),
            _row(context, '目录选择', '${blueprint.selections.length} 项'),
            _row(context, '配置字段', '${plan.resolvedConfiguration.length} 个'),
            _row(context, '架构对象', '$objects 个'),
            _row(
              context,
              '端点 / 链路',
              '${blueprint.architecture.endpoints.length} / ${blueprint.architecture.links.length}',
            ),
            _row(
              context,
              '数据域 / 部署',
              '${blueprint.architecture.dataDomains.length} / ${blueprint.architecture.deployments.length}',
            ),
            const SizedBox(height: 2),
            if (objects == 0)
              OutlinedButton.icon(
                onPressed: onOpenQuickStart,
                icon: const Icon(Icons.auto_awesome_outlined, size: 15),
                label: const Text('从快速开局开始'),
              )
            else
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: onOpenArchitectureOverview,
                  icon: const Icon(Icons.account_tree_outlined, size: 16),
                  label: const Text('查看架构总览'),
                ),
              ),
            if (onRestartQuickStart != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: onRestartQuickStart,
                  child: const Text('重新快速开局'),
                ),
              ),
            Divider(color: context.workbenchColors.outlineVariant, height: 26),
            const Text(
              '生成就绪度',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                Icon(
                  readiness.ready && !awaitingSource
                      ? Icons.check_circle_outline
                      : Icons.pending_actions_outlined,
                  size: 15,
                  color: readiness.ready && !awaitingSource
                      ? colors.primary
                      : context.workbenchWarning,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    awaitingSource
                        ? '待来源审查'
                        : readiness.ready
                        ? '可以生成运行工程'
                        : '还缺 ${readiness.blockers.length} 项条件',
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ],
            ),
            if (!readiness.ready) ...[
              const SizedBox(height: 8),
              for (final issue in readiness.blockers.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Text(
                    '· ${issue.message}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.workbenchColors.onSurfaceVariant,
                      fontSize: 10,
                      height: 1.4,
                    ),
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => onOpenStep('review'),
                  child: const Text('查看审查'),
                ),
              ),
            ],
            Divider(color: context.workbenchColors.outlineVariant, height: 26),
            const Text(
              '工作方式',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
            ),
            const SizedBox(height: 7),
            Text(
              '先明确运行边界、需求与服务职责；目录里的业务项不会裁剪需求。'
              '生成前审查能力分配、配置与来源，未覆盖部分会明确列出。',
              style: TextStyle(
                color: context.workbenchColors.onSurfaceVariant,
                fontSize: 11,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: () => onOpenStep('requirements'),
              icon: const Icon(Icons.description_outlined, size: 15),
              label: const Text('回到需求'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 86,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: context.workbenchColors.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontSize: 11, height: 1.35),
          ),
        ),
      ],
    ),
  );
}
