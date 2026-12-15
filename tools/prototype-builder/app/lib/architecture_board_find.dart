import 'package:flutter/material.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_board_deployment.dart';
import 'architecture_board_model.dart';

typedef _Result = ({
  String title,
  String detail,
  String search,
  String? protocol,
  IconData icon,
  BoardTarget target,
});

final _wordBreak = RegExp(r'\s+');
final _directionArrow = RegExp(r'\s*→\s*');

String _searchText(String value) =>
    value.toLowerCase().replaceAll(_directionArrow, '→');

/// 全图或同一对节点的逻辑关系，按实际协议、方法、操作、方向和 ID 查找。
Future<BoardTarget?> findBoardObject(
  BuildContext context,
  BoardGraph graph, {
  BoardDeploymentProjection? deployment,
  (String, String)? between,
  List<BoardEdge>? overlapping,
  String? heading,
  String? selectedId,
}) {
  final relationships = overlapping != null
      ? overlapping.map((edge) => graph.relationships[edge.id]).nonNulls
      : between == null
      ? graph.relationships.values
      : graph.relationshipsBetween(between.$1, between.$2);
  final wholeBoard = between == null && overlapping == null;
  final results = <_Result>[
    if (deployment != null) ..._deploymentResults(deployment),
    if (wholeBoard)
      for (final node in graph.nodes)
        (
          title: node.name,
          detail: '${node.contextLabel} · ${node.id}',
          search: _searchText('${node.name} ${node.contextLabel} ${node.id}'),
          protocol: null,
          icon: node.dependency ? Icons.storage : Icons.dns_outlined,
          target: boardTarget(
            node.dependency ? BoardSection.dependency : BoardSection.service,
            node.id,
          ),
        ),
    if (wholeBoard)
      for (final node in graph.nodes)
        for (final child in node.children)
          (
            title: child.name,
            detail:
                '${switch (child.section) {
                  BoardSection.module => '模块实例',
                  BoardSection.port => '设计端口',
                  _ => '监听端点',
                }} · ${node.name} · ${child.id}',
            search: _searchText('${child.name} ${node.name} ${child.id}'),
            protocol: null,
            icon: child.section == BoardSection.module
                ? Icons.extension_outlined
                : Icons.settings_ethernet,
            target: boardTarget(child.section, child.id),
          ),
    for (final relation in relationships)
      (
        title: relation.name,
        detail: '${relation.direction}\n${relation.detail}\n${relation.id}',
        search: _searchText(
          '${relation.name} ${relation.direction} ${relation.detail} '
          '${relation.source}→${relation.target} ${relation.id}',
        ),
        protocol: relation.protocol,
        icon: relation.blocked ? Icons.error_outline : Icons.alt_route,
        target: boardTarget(BoardSection.link, relation.id),
      ),
    if (overlapping != null)
      for (final edge in overlapping.where((edge) => edge.dependency))
        (
          title: edge.label,
          detail:
              '${graph.nodeForTarget(edge.source)?.name ?? edge.source} → '
              '${graph.nodeForTarget(edge.target)?.name ?? edge.target}\n${edge.id}',
          search: _searchText(
            '${edge.label} ${edge.source}→${edge.target} ${edge.id}',
          ),
          protocol: null,
          icon: Icons.storage,
          target: edge.selection,
        ),
  ];
  final protocols =
      results.map((item) => item.protocol).whereType<String>().toSet().toList()
        ..sort();
  String name(String id) => graph.nodeForTarget(id)?.name ?? id;
  var query = '';
  String? protocol;
  return showDialog<BoardTarget>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final normalized = _searchText(query).trim();
        final words = normalized.split(_wordBreak);
        final matches = results
            .where(
              (item) =>
                  (protocol == null || item.protocol == protocol) &&
                  words.every(item.search.contains),
            )
            .toList();
        // role.service1 也会匹配 role.service10 和所有引用它的关系。仅唯一
        // 完整 ID 可越过这些部分匹配，重名或大小写歧义仍由用户选择。
        final exact = normalized.isEmpty
            ? null
            : matches
                  .where((item) => item.target.id?.toLowerCase() == normalized)
                  .singleOrNull;
        if (exact != null) {
          matches.remove(exact);
          matches.insert(0, exact);
        }
        final submit = exact ?? matches.singleOrNull;
        return AlertDialog(
          title: Text(
            overlapping != null
                ? heading ?? '此处的重叠关系'
                : wholeBoard
                ? '查找架构对象'
                : '两端的关系',
          ),
          content: SizedBox(
            width: 500,
            height: 425,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (between != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text('${name(between.$1)} ↔ ${name(between.$2)}'),
                  ),
                TextField(
                  key: const ValueKey('board-find-query'),
                  autofocus: true,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: '名称、方法、路径、操作或 ID',
                    helperText: '输入“调用方 → 接收方”可按方向匹配',
                  ),
                  textInputAction: TextInputAction.done,
                  onChanged: (value) => setState(() => query = value),
                  onSubmitted: (_) {
                    if (submit != null) Navigator.pop(context, submit.target);
                  },
                ),
                if (protocols.length > 1)
                  DropdownButton<String>(
                    key: const ValueKey('board-find-protocol'),
                    isExpanded: true,
                    value: protocol ?? '',
                    items: [
                      const DropdownMenuItem(value: '', child: Text('所有协议')),
                      for (final value in protocols)
                        DropdownMenuItem(value: value, child: Text(value)),
                    ],
                    onChanged: (value) =>
                        setState(() => protocol = value == '' ? null : value),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    submit == null
                        ? '匹配 ${matches.length} 项'
                        : '匹配 ${matches.length} 项，按 Enter 定位 ${submit.target.id}',
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                Expanded(
                  key: ValueKey((normalized, protocol)),
                  child: matches.isEmpty
                      ? const Center(child: Text('没有匹配的对象'))
                      : ListView.builder(
                          key: const ValueKey('board-find-results'),
                          itemCount: matches.length,
                          itemBuilder: (context, index) {
                            final match = matches[index];
                            return ListTile(
                              key: ValueKey('board-find:${match.target.id}'),
                              selected: match.target.id == selectedId,
                              leading: Icon(match.icon),
                              title: Text(match.title),
                              subtitle: Text(match.detail),
                              onTap: () => Navigator.pop(context, match.target),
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

Iterable<_Result> _deploymentResults(
  BoardDeploymentProjection projection,
) sync* {
  for (final entry in projection.hosts.entries) {
    final host = BoardDeploymentProjection.label(entry.key);
    for (final process in entry.value) {
      yield _deploymentResult(process.object, BoardSection.process, host);
      for (final group in process.groups) {
        yield _deploymentResult(
          group,
          BoardSection.instanceGroup,
          '$host · ${process.object.name}',
        );
      }
    }
  }
  for (final group in projection.unresolvedGroups) {
    yield _deploymentResult(group, BoardSection.instanceGroup, '部署归属待核对');
  }
}

_Result _deploymentResult(
  BlueprintObject object,
  BoardSection section,
  String detail,
) {
  final label = section == BoardSection.process ? '部署单元' : '实例组';
  return (
    title: object.name,
    detail: '$label · $detail · ${object.id}',
    search: _searchText('$label $detail ${object.name} ${object.id}'),
    protocol: null,
    icon: section == BoardSection.process
        ? Icons.dns_outlined
        : Icons.layers_outlined,
    target: boardTarget(section, object.id),
  );
}
