import 'package:flutter/material.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'workbench_input.dart';

typedef RelationshipEnds = ({String? source, String? target});

/// 关系编辑只需要唯一的服务器和已声明进程，避免每次输入都计算完整装配。
class RelationshipOptions {
  final Map<String, BlueprintObject> servers;
  final Map<String, BlueprintObject> processes;
  final Set<String> repeatedNames;
  final Set<String> _repeatedProcessNames = {};

  RelationshipOptions(ArchitectureBlueprint architecture)
    : servers = {},
      processes = {},
      repeatedNames = {} {
    final counts = <String, int>{};
    for (final object in architecture.allObjects) {
      counts.update(object.id, (count) => count + 1, ifAbsent: () => 1);
    }
    final names = <String>{};
    for (final role in architecture.roles) {
      if (counts[role.id] != 1) continue;
      try {
        if (ServiceDesign.read(role)?.remote != true) continue;
      } on FormatException {
        continue;
      }
      servers[role.id] = role;
      if (!names.add(role.name)) repeatedNames.add(role.name);
    }
    final ambiguous = <String>{};
    final processNames = <String>{};
    for (final process in architecture.deployments.where(
      isSimpleServiceProcess,
    )) {
      final roleRefs = process.attributes['roleRefs'];
      if (roleRefs is! List || counts[process.id] != 1) continue;
      if (!processNames.add(process.name)) {
        _repeatedProcessNames.add(process.name);
      }
      for (final id in roleRefs.whereType<String>()) {
        if (!servers.containsKey(id)) continue;
        if (processes.containsKey(id)) ambiguous.add(id);
        processes[id] = process;
      }
    }
    for (final id in ambiguous) {
      processes.remove(id);
    }
  }

  String? name(String? id) {
    final role = servers[id];
    if (role == null) return null;
    return repeatedNames.contains(role.name)
        ? '${role.name} · ${role.id}'
        : role.name;
  }

  String processLabel(BlueprintObject process) =>
      _repeatedProcessNames.contains(process.name)
      ? '${process.name} (${process.id})'
      : process.name;
}

/// 交换的是请求方向，已有操作及配置由当前编辑器保留供重新审查。
class RelationshipEndpointFields extends StatelessWidget {
  final RelationshipOptions options;
  final RelationshipEnds ends;
  final ValueChanged<RelationshipEnds> onChanged;

  const RelationshipEndpointFields({
    super.key,
    required this.options,
    required this.ends,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final (source: source, target: target) = ends;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _choose(context, '调用方', source, target, (value) {
          onChanged((source: value, target: target));
        }),
        const SizedBox(height: 12),
        _choose(context, '处理服务', target, source, (value) {
          onChanged((source: source, target: value));
        }),
        Row(
          children: [
            Expanded(
              child: Text(
                '出站 · ${options.name(source) ?? '选择调用方'} → 入站 · ${options.name(target) ?? '选择接收方'}',
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
            IconButton(
              tooltip: '交换调用方向',
              onPressed: source == null || target == null || source == target
                  ? null
                  : () => onChanged((source: target, target: source)),
              icon: const Icon(Icons.swap_horiz),
            ),
          ],
        ),
      ],
    );
  }

  Widget _choose(
    BuildContext context,
    String label,
    String? selected,
    String? other,
    ValueChanged<String?> onChanged,
  ) => DropdownButtonFormField<String>(
    initialValue: selected,
    isExpanded: true,
    decoration: pendingInput(
      context,
      InputDecoration(labelText: label),
      pending: !options.servers.containsKey(selected),
      choice: true,
    ),
    items: [
      if (selected != null && !options.servers.containsKey(selected))
        DropdownMenuItem(
          value: selected,
          enabled: false,
          child: Text('原服务不可用 · $selected', overflow: TextOverflow.ellipsis),
        ),
      for (final id in options.servers.keys)
        DropdownMenuItem(
          value: id,
          enabled: id != other,
          child: Text(options.name(id)!, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: onChanged,
  );
}
