import 'package:flutter/material.dart';

import 'workflow.dart';
import 'workbench_appearance.dart';

/// 步骤标题：编号、阶段、目的和本页要决定的事项。
class StepIntro extends StatelessWidget {
  final WorkflowStep step;
  final int stepIndex;
  final String? extraBody;

  const StepIntro({
    super.key,
    required this.step,
    required this.stepIndex,
    this.extraBody,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Text(
              '步骤 ${(stepIndex + 1).toString().padLeft(2, '0')}',
              style: TextStyle(
                color: colors.primary,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
            StatusPill(
              text: step.phase.label,
              color: context.workbenchColors.secondary,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          step.title,
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w700,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child: Text(
            extraBody == null ? step.guidance : '${step.guidance}\n$extraBody',
            style: TextStyle(
              color: context.workbenchColors.onSurfaceVariant,
              fontSize: 13,
              height: 1.5,
            ),
          ),
        ),
        if (step.decisions.isNotEmpty) ...[
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              color: context.workbenchColors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: context.workbenchColors.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '本页要决定',
                  style: TextStyle(
                    fontSize: 11,
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                for (final decision in step.decisions)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '·  ',
                          style: TextStyle(
                            color: context.workbenchColors.primary,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            decision,
                            style: const TextStyle(fontSize: 12, height: 1.45),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class ReviewMetric extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final bool warning;

  const ReviewMetric({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    this.warning = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = warning
        ? context.workbenchWarning
        : Theme.of(context).colorScheme.primary;
    return Expanded(
      child: Container(
        margin: const EdgeInsets.only(right: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.workbenchColors.surfaceContainer,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: accent),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: warning
                          ? context.workbenchWarning
                          : context.workbenchColors.onSurface,
                    ),
                  ),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      color: context.workbenchColors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
  });

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(vertical: 35, horizontal: 20),
    decoration: BoxDecoration(
      color: context.workbenchColors.surfaceContainer,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: context.workbenchColors.outlineVariant),
    ),
    child: Column(
      children: [
        Icon(icon, size: 28, color: context.workbenchColors.onSurfaceVariant),
        const SizedBox(height: 10),
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 5),
        Text(
          body,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: context.workbenchColors.onSurfaceVariant,
            fontSize: 12,
          ),
        ),
      ],
    ),
  );
}

/// 技术细节面板：只在用户选中某项后展开，承载“为什么这样设计”和派生结果。
///
/// 面板本身不折叠；需要可折叠时由调用方放进 `ExpansionTile`，保证同一套
/// 排版出现在快速开局、目录候选和架构编辑器里。
class TechnicalDetailPanel extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData icon;
  final List<String> lines;
  final List<Widget> children;
  final Color? accent;

  const TechnicalDetailPanel({
    super.key,
    required this.title,
    this.subtitle,
    this.icon = Icons.schema_outlined,
    this.lines = const [],
    this.children = const [],
    this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tone = accent ?? colors.primary;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 10),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(5),
        border: Border(
          left: BorderSide(
            color: accent ?? context.workbenchColors.primary,
            width: 2,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 13, color: tone),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
          if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              subtitle!,
              style: TextStyle(
                fontSize: 9.5,
                color: context.workbenchColors.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ],
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '·  ',
                    style: TextStyle(
                      fontSize: 10,
                      color: context.workbenchColors.primary,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      line,
                      style: TextStyle(
                        fontSize: 10,
                        color: context.workbenchColors.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ...children,
        ],
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  final String text;
  final Color color;

  const StatusPill({super.key, required this.text, required this.color});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      text,
      style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w600),
    ),
  );
}
