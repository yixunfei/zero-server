import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_board_model.dart';

BoardLayout? placeBoardSubgraphCopy(
  BoardGraph graph,
  BoardLayout layout,
  Set<String> selected,
  Map<String, String> ids, {
  BoardGraph? sourceGraph,
  BoardLayout? sourceLayout,
}) {
  Rect bounds(BoardGraph board, Iterable<String> nodes) => nodes
      .map((id) => board.positions[id]! & board.sizeOf(id))
      .reduce((first, second) => first.expandToInclude(second));
  final source = sourceGraph ?? graph;
  final group = bounds(source, selected);
  final canvas = graph.positions.isEmpty
      ? null
      : bounds(graph, graph.positions.keys);
  const gap = 48.0;
  const limit = BoardLayout.coordinateLimit;
  final Offset offset;
  if (canvas == null) {
    offset = Offset.zero;
  } else if (canvas.right + gap + group.width <= limit) {
    offset = Offset(canvas.right + gap - group.left, 0);
  } else if (canvas.bottom + gap + group.height <= limit) {
    offset = Offset(0, canvas.bottom + gap - group.top);
  } else if (canvas.left - gap - group.width >= -limit) {
    offset = Offset(canvas.left - gap - group.right, 0);
  } else if (canvas.top - gap - group.height >= -limit) {
    offset = Offset(0, canvas.top - gap - group.bottom);
  } else {
    return null;
  }
  final display = layout.display;
  final sourceDisplay = (sourceLayout ?? layout).display;
  return layout.withPositions(
    {
      ...graph.positions,
      for (final id in selected) ids[id]!: source.positions[id]! + offset,
    },
    expanded: {
      ...layout.expandedServices,
      for (final id in selected)
        if ((sourceLayout ?? layout).expandedServices.contains(id)) ids[id]!,
    },
    presentation: BoardDisplay(sizes: {
      ...display.sizes,
      for (final id in selected)
        ids[id]!: ?sourceDisplay.sizes[id],
    }, filter: display.filter, focus: display.focus, aggregateKafka: display.aggregateKafka),
  );
}

Future<Set<String>?> selectBoardSubgraph(
  BuildContext context,
  BlueprintDocument source,
) {
  final roles = source.architecture.roles;
  final selected = <String>{};
  return showDialog<Set<String>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text('选择职责 · ${source.project.name}'),
        content: SizedBox(
          width: 490,
          height: roles.isEmpty ? 48 : 280,
          child: roles.isEmpty
              ? const Text('源蓝图没有逻辑职责。')
              : ListView.builder(
                  itemCount: roles.length,
                  itemBuilder: (context, index) {
                    final role = roles[index];
                    return CheckboxListTile(
                      key: ValueKey('board-import-role:${role.id}'),
                      title: Text(role.name),
                      subtitle: Text(role.id),
                      value: selected.contains(role.id),
                      onChanged: (checked) => setState(() {
                        if (checked == true) {
                          selected.add(role.id);
                        } else {
                          selected.remove(role.id);
                        }
                      }),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('board-preview-import-subgraph'),
            onPressed: selected.isEmpty
                ? null
                : () => Navigator.pop(context, Set<String>.of(selected)),
            child: const Text('预览导入'),
          ),
        ],
      ),
    ),
  );
}

Future<bool?> showBoardSubgraphCopy(
  BuildContext context,
  ArchitectureSubgraphCopyPreview preview,
  BoardLayout? placement, {
  bool importing = false,
}) => showDialog<bool>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(importing ? '导入子图' : '复制选中子图'),
    content: SizedBox(
      width: 490,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final blocker in preview.blockers) Text(blocker),
            if (preview.canApply && placement == null)
              const Text('画板边缘没有足够空间放置副本，请先移动已有节点。'),
            if (preview.messageRoutes.isNotEmpty ||
                preview.unboundMessageConfiguration.isNotEmpty)
              _MessageCopyDetails(preview),
            if (preview.idMapping.isNotEmpty) ...[
              const Text('新对象标识'),
              for (final entry in preview.idMapping.entries)
                Text('${entry.key} → ${entry.value}'),
            ],
            if (preview.disconnectedLinks.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('副本断开的关系'),
              for (final id in preview.disconnectedLinks) Text(id),
            ],
            if (preview.retainedContracts.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('继续引用的契约'),
              for (final id in preview.retainedContracts) Text(id),
            ],
            if (preview.importedContracts.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('新导入的契约'),
              for (final id in preview.importedContracts) Text(id),
            ],
            if (preview.requestCalls.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('副本同进程请求'),
              for (final call in preview.requestCalls)
                if (call.portLink?.requestBinding case final binding?)
                  Padding(
                    key: ValueKey('board-subgraph-request:${call.id}'),
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '${call.id} · ${binding.execution.label} · ${binding.deadlineMillis} 毫秒\n'
                      '${call.source} → ${call.target} · ${call.operationContract!.id}',
                    ),
                  ),
            ],
            if (preview.cacheAccesses.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('副本本地缓存借用'),
              for (final access in preview.cacheAccesses)
                Text(
                  '${access.id} → ${access.module.spec.id} · ${access.owner}',
                ),
            ],
            if (preview.cacheConfiguration.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('副本缓存启动参数'),
              for (final entry in preview.cacheConfiguration.entries) ...[
                Text(entry.key),
                for (final value in entry.value.values)
                  Text(
                    '${value.parameter.label} ${value.value}'
                    '${value.parameter.unit == null ? '' : ' ${value.parameter.unit}'}'
                    ' · ${value.sourceChain.join(' → ')}',
                  ),
              ],
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: Text(placement != null ? '取消' : '关闭'),
      ),
      if (placement != null)
        FilledButton(
          key: const ValueKey('board-confirm-subgraph-copy'),
          onPressed: () => Navigator.pop(context, true),
          child: Text(importing ? '导入到当前蓝图' : '创建副本'),
        ),
    ],
  ),
);

class _MessageCopyDetails extends StatelessWidget {
  final ArchitectureSubgraphCopyPreview preview;

  const _MessageCopyDetails(this.preview);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (preview.messageRoutes.isNotEmpty) ...[
        const Text('副本同进程消息'),
        for (final route in preview.messageRoutes)
          Padding(
            key: ValueKey('board-subgraph-message:${route.id}'),
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              '${route.id} · ${route.link.interaction.label} · ${route.deadlineMillis} 毫秒\n'
              '${route.source.id} / ${route.link.sourcePortRef} → '
              '${route.target.id} / ${route.link.targetPortRef}\n'
              '${route.contract.id} · v${route.contract.version} · ${route.link.messageBinding!.label}',
            ),
          ),
        const SizedBox(height: 8),
        const Text('副本职责预算'),
        for (final role in preview.messageConfiguration.entries) ...[
          Text(role.key),
          for (final value in role.value.values)
            Text(
              key: ValueKey(
                'board-subgraph-message-budget:${role.key}:${value.parameter.path}',
              ),
              '${value.parameter.label} ${value.value}'
              '${switch (value.parameter.unit) {
                'request' => ' 个',
                'ms' => ' 毫秒',
                final unit? => ' $unit',
                null => '',
              }} · ${value.allowsOverride ? '允许覆盖' : '禁止覆盖'}\n'
              '${value.sourceChain.join(' → ')}',
            ),
        ],
      ],
      if (preview.unboundMessageConfiguration.isNotEmpty) ...[
        const Text('副本配置等待接线'),
        for (final value in preview.unboundMessageConfiguration)
          Text(
            key: ValueKey(
              'board-subgraph-unbound-budget:${value.scopeRef}:${value.path}',
            ),
            '${value.scopeRef} · ${value.path} = ${value.value}'
            ' · ${value.allowOverride ? '允许覆盖' : '禁止覆盖'}',
          ),
      ],
      const SizedBox(height: 12),
    ],
  );
}
