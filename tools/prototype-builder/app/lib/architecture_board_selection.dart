import 'package:flutter/material.dart';

import 'architecture_board_arrangement.dart';
import 'architecture_board_model.dart';

/// 多选时替代单节点的属性编辑。列表按需构建，大图无需同时创建全部条目。
class BoardSelectionInspector extends StatelessWidget {
  final BoardGraph graph;
  final Set<String> selected;
  final ValueChanged<BoardArrangement>? onArrange;
  final ValueChanged<Set<String>> onSelect;
  final ValueChanged<String> onLocate;
  final VoidCallback onFind;
  final VoidCallback? onCopy;
  final VoidCallback? onToggleFixed;

  const BoardSelectionInspector({
    super.key,
    required this.graph,
    required this.selected,
    required this.onArrange,
    required this.onSelect,
    required this.onLocate,
    required this.onFind,
    required this.onCopy,
    required this.onToggleFixed,
  });

  @override
  Widget build(BuildContext context) {
    final ids = selected.toList(growable: false);
    final theme = Theme.of(context);
    final fixed = selected.where(graph.fixedNodes.contains).length;
    final pinned = fixed == ids.length;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '已选择 ${ids.length} 个节点',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              TextButton(
                key: const ValueKey('board-selection-clear'),
                onPressed: () => onSelect(const {}),
                child: const Text('清除选择'),
              ),
            ],
          ),
          Expanded(
            child: ListView.builder(
              key: const ValueKey('board-multi-selection'),
              itemCount: ids.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) return _controls(context, fixed, pinned);
                final id = ids[index - 1];
                final node = graph.nodeForTarget(id)!;
                return ListTile(
                  key: ValueKey('board-selection-item:$id'),
                  onTap: () => onLocate(id),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  minLeadingWidth: 20,
                  horizontalTitleGap: 10,
                  leading: Icon(
                    graph.fixedNodes.contains(id)
                        ? Icons.push_pin_outlined
                        : node.dependency
                        ? Icons.storage
                        : Icons.dns_outlined,
                    size: 18,
                  ),
                  title: Tooltip(
                    message: '定位 ${node.name}，保留选区（F 返回整组）',
                    child: Text(
                      node.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  subtitle: Text(
                    id,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: IconButton(
                    key: ValueKey('board-selection-exclude:$id'),
                    tooltip: '从选区移出 ${node.name}（$id）',
                    onPressed: () => onSelect({...selected}..remove(id)),
                    icon: const Icon(Icons.remove_circle_outline, size: 19),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _controls(BuildContext context, int fixed, bool pinned) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 6),
        Row(
          children: [
            for (final action in BoardArrangement.values.where((a) => a.packs))
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: FilledButton.tonalIcon(
                    key: ValueKey('board-arrange:${action.name}'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                    onPressed: onArrange == null
                        ? null
                        : () => onArrange!(action),
                    icon: Icon(action.icon, size: 17),
                    label: Text(action.label),
                  ),
                ),
              ),
          ],
        ),
        Row(
          children: [
            for (final action in BoardArrangement.values.where((a) => !a.packs))
              Expanded(
                child: IconButton(
                  key: ValueKey('board-align-${action.name}'),
                  tooltip: action.label,
                  onPressed: onArrange == null
                      ? null
                      : () => onArrange!(action),
                  icon: Icon(action.icon, size: 20),
                ),
              ),
          ],
        ),
        if (fixed > 0)
          Text(
            '已固定 $fixed 个节点。手动整理会更新它们的固定位置。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        const Divider(),
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('board-selection-find'),
                  icon: const Icon(Icons.search, size: 18),
                  label: const Text('查找节点'),
                  onPressed: onFind,
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('board-selection-fixed'),
              tooltip: pinned ? '取消固定位置' : '固定节点位置',
              onPressed: onToggleFixed,
              iconSize: 19,
              icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
            ),
            IconButton(
              key: const ValueKey('board-selection-copy'),
              tooltip: '复制选中子图',
              onPressed: onCopy,
              iconSize: 19,
              icon: const Icon(Icons.copy_outlined),
            ),
          ],
        ),
      ],
    );
  }
}
