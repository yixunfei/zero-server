import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_board_port_editor.dart';

/// 从实例组属性选择稳定成员，按同一启动计划预览覆盖。
class ServiceReplicaNetworkEditor extends StatefulWidget {
  final BlueprintDocument blueprint;
  final StatelessReplicaGroup group;
  final ServiceAssemblyPlan Function() serviceAssembly;
  final ValueChanged<BlueprintDocument> onChanged;

  const ServiceReplicaNetworkEditor({
    super.key,
    required this.blueprint,
    required this.group,
    required this.serviceAssembly,
    required this.onChanged,
  });

  @override
  State<ServiceReplicaNetworkEditor> createState() =>
      _ServiceReplicaNetworkEditorState();
}

class _ServiceReplicaNetworkEditorState
    extends State<ServiceReplicaNetworkEditor> {
  Future<void> _edit(String member) {
    final base = widget.blueprint;
    final group = widget.group;
    final assembly = widget
        .serviceAssembly()
        .statelessReplicas
        .where((item) => item.group.id == group.id)
        .singleOrNull;
    final inputs = {
      for (final path in ServiceProcessNetworkBudget.paths)
        path: group.memberNetworkBudgets[member]?[path]?.toString() ?? '',
    };
    Map<String, int> values() => StatelessReplicaGroup.readMemberNetworkBudget({
      for (final entry in inputs.entries)
        if (entry.value.trim().isNotEmpty)
          entry.key: int.tryParse(entry.value.trim(), radix: 10),
    });
    List<Widget> preview() {
      try {
        final effective = assembly?.effectiveMemberBudget(member, values());
        if (effective == null) return [const Text('完成副本组装配后可预览有效值。')];
        return [
          for (final entry in effective.entries)
            Text(
              '${entry.value.parameter.label} ${entry.value.value}${entry.value.parameter.unit ?? ''}'
              ' · ${entry.value.sourceChain.join(' → ')}',
              key: ValueKey(('replica-network-preview', member, entry.key)),
            ),
        ];
      } on FormatException catch (failure) {
        return [Text(failure.message)];
      }
    }

    return editBoardFields(
      context,
      '$member 的网络预算',
      (update) => [
        const Text('留空沿用所属职责的有效值。保存后在该成员下次启动时生效。'),
        for (final parameter in ServiceProcessNetworkBudget.parameters.values)
          TextFormField(
            key: ValueKey(('replica-network-field', member, parameter.path)),
            initialValue: inputs[parameter.path],
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: parameter.label,
              suffixText: parameter.unit,
              helperText: parameter.valueDescription,
            ),
            onChanged: (value) => update(() => inputs[parameter.path] = value),
          ),
        ...preview(),
      ],
      () {
        if (!mounted || !identical(widget.blueprint, base)) {
          throw const FormatException('设计已变化，请重新打开成员网络预算。');
        }
        final next = values();
        assembly?.effectiveMemberBudget(member, next);
        final edited = const StatelessReplicaGroupEditing()
            .configureMemberNetwork(base, group.id, member, next, base: base);
        if (!identical(edited, base)) widget.onChanged(edited);
      },
    );
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    key: ValueKey('configure-board-replica-network:${widget.group.id}'),
    tooltip: '配置成员网络预算',
    onSelected: _edit,
    itemBuilder: (_) => [
      for (final member in widget.group.members)
        PopupMenuItem(
          key: ValueKey('board-replica-network-member:$member'),
          value: member,
          child: Text(member),
        ),
    ],
    child: const Padding(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Text('配置成员网络预算'),
    ),
  );
}
