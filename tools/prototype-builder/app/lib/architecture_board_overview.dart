import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_board_model.dart';
import 'architecture_board_node_style.dart';

/// 属性区顶部固定保留当前对象、配置与关联入口，长表单无需滚回顶部。
class BoardInspectorHeader extends StatelessWidget {
  final BoardGraph graph;
  final BoardNode node;
  final Diagnostic? issue;
  final VoidCallback onQuickEdit;
  final VoidCallback onRelated;
  final VoidCallback onIssues;
  final VoidCallback onLocate;
  const BoardInspectorHeader({
    super.key,
    required this.graph,
    required this.node,
    required this.issue,
    required this.onQuickEdit,
    required this.onRelated,
    required this.onIssues,
    required this.onLocate,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style = node.styleOf(colors);
    final count = graph.relationsOf(node.id).length;
    return ColoredBox(
      color: Color.alphaBlend(
        style.accent.withValues(alpha: .06),
        colors.surface,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(style.icon, color: style.accent, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Tooltip(
                    message: '${node.name} · ${node.id}',
                    child: Text(
                      '${style.label} · ${node.name}',
                      key: const ValueKey('board-inspector-title'),
                      style: theme.textTheme.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('board-inspector-locate'),
                  tooltip: '定位当前节点',
                  onPressed: onLocate,
                  icon: const Icon(Icons.center_focus_strong, size: 18),
                ),
              ],
            ),
            Wrap(
              spacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (node.canQuickEdit)
                  FilledButton.tonalIcon(
                    key: const ValueKey('board-inspector-quick'),
                    onPressed: onQuickEdit,
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('快速编辑'),
                  ),
                if (count > 0)
                  TextButton.icon(
                    key: const ValueKey('board-inspector-related'),
                    onPressed: onRelated,
                    icon: const Icon(Icons.hub_outlined, size: 16),
                    label: Text('关联 $count'),
                  ),
                if (node.issues.isNotEmpty || !node.unique)
                  TextButton.icon(
                    key: const ValueKey('board-inspector-issues'),
                    onPressed: onIssues,
                    style: TextButton.styleFrom(
                      foregroundColor: node.blockingCount > 0 || !node.unique
                          ? colors.error
                          : colors.tertiary,
                    ),
                    icon: const Icon(Icons.report_problem_outlined, size: 16),
                    label: Text(
                      !node.unique
                          ? '标识重复'
                          : node.blockingCount > 0
                          ? '待修复 ${node.blockingCount}'
                          : '提示 ${node.issues.length}',
                    ),
                  ),
              ],
            ),
            if (issue case final problem?)
              Tooltip(
                message: [
                  problem.explanation,
                  ...problem.suggestions,
                ].join('\n'),
                child: Text(
                  '${boardIssueLabel(problem)} · ${problem.suggestions.firstOrNull ?? problem.explanation}',
                  key: const ValueKey('board-inspector-hint'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: problem.blocking ? colors.error : colors.tertiary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 逻辑关系按 ID 展示一次，中间节点和两端均可定位。筛选仅在对话框内生效。
Future<BoardTarget?> browseBoardRelations(
  BuildContext context,
  BoardGraph graph,
  BoardNode node,
) {
  final edges = graph.relationsOf(node.id).toList();
  String name(String? id) => graph.nodeForTarget(id)?.name ?? id ?? '';
  final rows = [
    for (final edge in edges)
      (
        edge: edge,
        from: graph.relationships[edge.id]?.source ?? edge.source,
        to: graph.relationships[edge.id]?.target ?? edge.target,
        detail: graph.relationships[edge.id]?.detail ?? edge.kind.label,
      ),
  ];
  var query = '';
  return showDialog<BoardTarget>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final matches = rows
            .where(
              (r) =>
                  query.isEmpty ||
                  [
                    r.edge.id,
                    r.edge.label,
                    r.from,
                    name(r.from),
                    r.to,
                    name(r.to),
                    r.edge.kafka,
                    name(r.edge.kafka),
                    r.detail,
                  ].join(' ').toLowerCase().contains(query),
            )
            .toList();
        return AlertDialog(
          title: Text(
            '${node.name} · 关联 ${rows.length}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          content: SizedBox(
            width: 530,
            height: rows.length == 1 ? 242 : 400,
            child: Column(
              children: [
                TextField(
                  key: const ValueKey('board-neighbor-query'),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: '查找节点、协议或关系 ID',
                  ),
                  onChanged: (value) =>
                      update(() => query = value.trim().toLowerCase()),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: matches.isEmpty
                      ? const Center(child: Text('没有匹配的关系'))
                      : ListView.separated(
                          itemCount: matches.length,
                          separatorBuilder: (_, _) => const Divider(),
                          itemBuilder: (context, i) {
                            final row = matches[i];
                            final edge = row.edge;
                            final forwarding =
                                row.from != node.id && row.to != node.id;
                            final label = forwarding
                                ? '转发'
                                : row.from == node.id
                                ? '出站'
                                : '入站';
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ListTile(
                                  key: ValueKey(
                                    'board-neighbor-link:${edge.visualId}',
                                  ),
                                  contentPadding: EdgeInsets.zero,
                                  title: Text('$label · ${edge.label}'),
                                  subtitle: Text('${row.detail}\n${edge.id}'),
                                  trailing: Icon(
                                    edge.blocked
                                        ? Icons.error_outline
                                        : Icons.chevron_right,
                                    color: edge.blocked
                                        ? Theme.of(context).colorScheme.error
                                        : null,
                                  ),
                                  onTap: () =>
                                      Navigator.pop(context, edge.selection),
                                ),
                                Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    for (final (index, id) in [
                                      row.from,
                                      ?edge.kafka,
                                      row.to,
                                    ].indexed) ...[
                                      if (index > 0)
                                        const Icon(
                                          Icons.arrow_forward,
                                          size: 16,
                                        ),
                                      if (id == node.id)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                          ),
                                          child: Text(name(id)),
                                        )
                                      else
                                        TextButton(
                                          key: ValueKey(
                                            'board-neighbor:${edge.visualId}:$index:$id',
                                          ),
                                          onPressed: () => Navigator.pop(
                                            context,
                                            boardTarget(
                                              graph
                                                          .nodeForTarget(id)
                                                          ?.dependency ==
                                                      true
                                                  ? BoardSection.dependency
                                                  : BoardSection.service,
                                              id,
                                            ),
                                          ),
                                          child: Text(name(id)),
                                        ),
                                    ],
                                  ],
                                ),
                              ],
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
          ],
        );
      },
    ),
  );
}

String boardIssueLabel(Diagnostic item) => switch (item.severity) {
  DiagnosticSeverity.gap || DiagnosticSeverity.question => '待补全',
  DiagnosticSeverity.error => '错误',
  _ => item.blocking ? '阻止生成' : '提示',
};

String boardIssueHint(GenerationReadinessIssue issue) {
  final diagnostic = issue.diagnostic;
  if (diagnostic != null && diagnostic.suggestions.isNotEmpty) {
    return diagnostic.suggestions.first;
  }
  return switch (issue.area) {
    GenerationReadinessArea.architecture => '查看关联对象，核对配置和引用。',
    GenerationReadinessArea.requirementCoverage => '为需求选择对应的能力。',
    GenerationReadinessArea.capability => '检查所选能力与运行方式是否匹配。',
    GenerationReadinessArea.decision => '回到需求页确认待定项。',
    GenerationReadinessArea.owner => '核对状态的归属服务。',
    GenerationReadinessArea.acceptance => '补充缺失的验收场景。',
    GenerationReadinessArea.contract => '检查需求与组合契约的关联。',
  };
}

Future<Diagnostic?> browseBoardIssues(BuildContext context, BoardNode node) {
  final issues = [
    ...node.issues.where((i) => i.blocking),
    ...node.issues.where((i) => !i.blocking),
  ];
  return showDialog<Diagnostic>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        '${node.name} · 需要关注',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!node.unique) const Text('多个对象使用相同的标识。请先到架构详情核对引用。'),
              for (final (index, issue) in issues.indexed)
                ListTile(
                  key: ValueKey('board-diagnostic:$index'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${boardIssueLabel(issue)} · ${issue.explanation}',
                  ),
                  subtitle: Text(
                    [...issue.suggestions, issue.code, issue.path].join('\n'),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(context, issue),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    ),
  );
}
