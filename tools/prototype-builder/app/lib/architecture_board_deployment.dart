import 'package:flutter/material.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_board_model.dart';

typedef BoardDeploymentHost = ({String? id, bool invalid});
typedef BoardDeploymentProcess = ({
  BlueprintObject object,
  List<BlueprintObject> roles,
  List<BlueprintObject> groups,
});

/// 只读取蓝图中的部署声明。主机栏是投影，不产生新的部署对象。
class BoardDeploymentProjection {
  final hosts = <BoardDeploymentHost, List<BoardDeploymentProcess>>{};
  final unresolvedGroups = <BlueprintObject>[];
  final unplacedRoles = <BlueprintObject>[];

  BoardDeploymentProjection(ArchitectureBlueprint graph) {
    final counts = <String, int>{};
    for (final object in graph.allObjects) {
      counts.update(object.id, (count) => count + 1, ifAbsent: () => 1);
    }
    bool unique(BlueprintObject object) => counts[object.id] == 1;
    final processes = {
      for (final object in graph.deployments.where(unique)) object.id: object,
    };
    final groups = <String, List<BlueprintObject>>{};
    for (final group in graph.instanceGroups.where(unique)) {
      final processId = boardGroupProcessRef(group);
      if (processId == null || !processes.containsKey(processId)) {
        unresolvedGroups.add(group);
      } else {
        groups.putIfAbsent(processId, () => []).add(group);
      }
    }

    final placements = <String, Set<String>>{};
    for (final item in graph.placements.where(unique)) {
      if (item.attributes['roleRef'] case final String roleId
          when item.kind == 'rolePlacement') {
        final refs = placements.putIfAbsent(roleId, () => {});
        if (item.attributes['deploymentRef'] case final String processId) {
          refs.add(processId);
        }
      }
    }
    final declared = <String, Set<String>>{};
    for (final process in processes.values) {
      final refs = process.attributes['roleRefs'];
      for (final id in {
        ...process.refs,
        if (refs is List) ...refs.whereType<String>(),
      }) {
        declared.putIfAbsent(id, () => {}).add(process.id);
      }
    }
    final roles = <String, List<BlueprintObject>>{};
    for (final role in graph.roles.where(unique)) {
      final owners =
          (placements[role.id] ?? declared[role.id] ?? const <String>{}).where(
            processes.containsKey,
          );
      if (owners.isEmpty) unplacedRoles.add(role);
      for (final owner in owners) {
        roles.putIfAbsent(owner, () => []).add(role);
      }
    }
    for (final process in processes.values) {
      hosts.putIfAbsent(_host(process), () => []).add((
        object: process,
        roles: roles[process.id] ?? const [],
        groups: groups[process.id] ?? const [],
      ));
    }
  }

  static BoardDeploymentHost _host(BlueprintObject process) {
    try {
      return (id: serviceProcessNodeId(process), invalid: false);
    } on FormatException {
      return (id: null, invalid: true);
    }
  }

  static String label(BoardDeploymentHost host) => switch (host) {
    (id: final String id, invalid: _) => '主机 · $id',
    (id: null, invalid: true) => '主机标识待修正',
    _ => '未分配主机',
  };

  static String key(BoardDeploymentHost host) => switch (host) {
    (id: final String id, invalid: _) => 'board-host:id:$id',
    (id: null, invalid: true) => 'board-host:invalid',
    _ => 'board-host:unassigned',
  };
}

String? boardGroupProcessRef(BlueprintObject group) {
  final ref = group.attributes['deploymentRef'];
  if (!group.attributes.containsKey('deploymentRef')) return group.scopeRef;
  return ref is String && (group.scopeRef == null || group.scopeRef == ref)
      ? ref
      : null;
}

String boardGroupCount(BlueprintObject group) =>
    switch (group.attributes['count']) {
      final int count when count > 0 => '声明 $count 个实例',
      _ => '实例数量待核对',
    };

class ArchitectureBoardDeployment extends StatelessWidget {
  final BoardDeploymentProjection projection;
  final BoardTarget? selected;
  final ValueChanged<BoardTarget> onSelect;

  const ArchitectureBoardDeployment({
    super.key,
    required this.projection,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) => ListView(
    key: const ValueKey('board-deployment-view'),
    padding: const EdgeInsets.all(16),
    children: [
      Text('部署拓扑', style: Theme.of(context).textTheme.titleLarge),
      const Text('按蓝图声明查看主机、进程、服务与实例组。选择对象可打开属性。'),
      const SizedBox(height: 12),
      if (projection.hosts.isEmpty) const Text('蓝图尚未声明部署单元。'),
      for (final entry in projection.hosts.entries)
        _section(
          context,
          BoardDeploymentProjection.label(entry.key),
          [for (final process in entry.value) _process(process)],
          key: ValueKey(BoardDeploymentProjection.key(entry.key)),
        ),
      if (projection.unresolvedGroups.isNotEmpty)
        _section(context, '部署归属待核对的实例组', [
          for (final group in projection.unresolvedGroups) _group(group),
        ]),
      if (projection.unplacedRoles.isNotEmpty)
        _section(context, '无已解析放置的服务', [
          for (final role in projection.unplacedRoles) _role(role, null),
        ]),
    ],
  );

  Widget _process(BoardDeploymentProcess process) => Card.outlined(
    margin: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _tile(
          process.object,
          BoardSection.process,
          isSimpleServiceProcess(process.object) ? '进程' : '规划部署单元',
          Icons.dns_outlined,
          key: ValueKey('board-projection-process:${process.object.id}'),
        ),
        for (final role in process.roles) _role(role, process.object.id),
        for (final group in process.groups) _group(group),
      ],
    ),
  );

  Widget _group(BlueprintObject group) => _tile(
    group,
    BoardSection.instanceGroup,
    '实例组 · ${boardGroupCount(group)}',
    Icons.layers_outlined,
    key: ValueKey('board-projection-group:${group.id}'),
  );

  Widget _role(BlueprintObject role, String? processId) => _tile(
    role,
    BoardSection.service,
    '服务',
    Icons.hub_outlined,
    key: ValueKey(('board-projection-service', processId, role.id)),
  );

  Widget _tile(
    BlueprintObject object,
    BoardSection section,
    String label,
    IconData icon, {
    required Key key,
  }) => ListTile(
    key: key,
    dense: true,
    leading: Icon(icon),
    title: Text(object.name.isEmpty ? object.id : object.name),
    subtitle: Text('$label · ${object.id}'),
    selected: selected?.id == object.id,
    onTap: () => onSelect(boardTarget(section, object.id)),
  );

  Widget _section(
    BuildContext context,
    String label,
    List<Widget> children, {
    Key? key,
  }) => Padding(
    key: key,
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(label, style: Theme.of(context).textTheme.titleMedium),
        ),
        const SizedBox(height: 4),
        ...children,
      ],
    ),
  );
}
