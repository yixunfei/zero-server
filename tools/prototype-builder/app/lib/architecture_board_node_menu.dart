import 'package:flutter/material.dart';

import 'architecture_board_arrangement.dart';
import 'architecture_board_model.dart';
import 'architecture_board_node_style.dart';

enum NodeAction {
  edit,
  quick,
  related,
  focus,
  pin,
  expand,
  copy,
  remove,
  connect,
  issues,
  locate,
}

/// 右键和 Shift+F10 共用同一个菜单。分组操作只对明确的选区生效。
List<Widget> boardNodeMenu({
  required BoardNode node,
  required BoardGraph graph,
  required bool editable,
  required Set<String> selection,
  required ValueChanged<Enum> invoke,
}) {
  final multiple = selection.length > 1 && selection.contains(node.id);
  final ids = multiple ? selection : {node.id};
  final pinned = ids.every(graph.fixedNodes.contains);
  final count = graph.relationsOf(node.id).length;
  const compact = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(48, 38)),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );
  Widget item(Enum value, String title, IconData icon, {String? hint}) =>
      MenuItemButton(
        key: ValueKey('board-context-${value.name}'),
        style: compact,
        leadingIcon: Icon(icon, size: 18),
        trailingIcon: hint == null ? null : Text(hint),
        onPressed: () => invoke(value),
        child: Text(title),
      );
  return [
    if (multiple) ...[
      item(
        NodeAction.locate,
        '查看选区（${ids.length}）',
        Icons.center_focus_strong,
        hint: 'F',
      ),
      if (editable)
        SubmenuButton(
          key: const ValueKey('board-context-arrange'),
          style: compact,
          leadingIcon: const Icon(Icons.grid_view_outlined, size: 18),
          menuChildren: [
            for (final action in BoardArrangement.values)
              item(action, action.label, action.icon),
          ],
          child: const Text('整理选区'),
        ),
    ] else ...[
      if (node.canQuickEdit)
        item(NodeAction.quick, '快速编辑', Icons.edit_outlined, hint: 'F2'),
      item(NodeAction.edit, '定位并编辑节点', Icons.tune),
      if (editable && node.unique)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final size in BoardCardSize.values)
              SizedBox(
                width: 86,
                child: MenuItemButton(
                  key: ValueKey('board-context-size:${size.name}'),
                  style: compact.copyWith(
                    padding: const WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 6),
                    ),
                  ),
                  leadingIcon: graph.cardSize(node.id) == size
                      ? const Icon(Icons.check, size: 15)
                      : null,
                  onPressed: () => invoke(size),
                  child: Text(size.label, semanticsLabel: '${size.label}尺寸'),
                ),
              ),
          ],
        ),
      const Divider(height: 1),
      if (!node.dependency && node.unique)
        SubmenuButton(
          key: const ValueKey('board-context-configure'),
          style: compact,
          leadingIcon: const Icon(Icons.settings_outlined, size: 18),
          menuChildren: [
            item(BoardSection.network, '接入与进程', Icons.lan_outlined),
            item(BoardSection.state, '状态与存储', Icons.storage),
            item(BoardSection.capabilities, '模块', Icons.widgets_outlined),
            item(BoardSection.relationships, '出入口与关系', Icons.swap_horiz),
            item(BoardSection.parameters, '参数', Icons.tune),
          ],
          child: const Text('配置服务'),
        ),
      if (node.canConnect &&
          graph.nodes.any((other) => other.id != node.id && other.canConnect))
        item(NodeAction.connect, '添加出站关系', Icons.add_link),
      if (count > 0)
        item(NodeAction.related, '查看关联（$count）', Icons.hub_outlined),
      if (node.issues.isNotEmpty || !node.unique)
        item(
          NodeAction.issues,
          node.blockingCount > 0 || !node.unique ? '查看待修复项' : '查看提示',
          Icons.error_outline,
        ),
      if (editable &&
          node.unique &&
          (count > 0 || graph.display.focus == node.id))
        item(
          NodeAction.focus,
          graph.display.focus == node.id ? '取消节点聚焦' : '聚焦此节点的关系',
          Icons.filter_alt_outlined,
        ),
      if (editable && node.children.isNotEmpty)
        item(
          NodeAction.expand,
          graph.isExpanded(node.id) ? '折叠节点' : '展开节点',
          Icons.unfold_more,
        ),
    ],
    if (editable && node.unique) ...[
      item(
        NodeAction.pin,
        pinned ? '取消固定位置' : '固定节点位置',
        Icons.push_pin_outlined,
      ),
      if (ids.every((id) => graph.nodeForTarget(id)?.dependency == false))
        item(NodeAction.copy, '复制选中子图', Icons.copy_outlined),
    ],
    if (!multiple && node.canRemove) ...[
      const Divider(height: 1),
      item(NodeAction.remove, '删除节点…', Icons.delete_outline),
    ],
  ];
}
