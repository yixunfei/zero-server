import 'package:flutter/material.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'blueprint_editing.dart';
import 'workbench_appearance.dart';

/// 服务器链路的传输协议与目标端口：按目标服务器分组，逐条或整组选择。
///
/// 链路只声明“连哪台服务器的哪个监听”；同一台服务器可以同时监听 HTTP 和
/// 自定义 RPC，也可以用同一协议开多个端口。选项直接来自目标服务器的内部
/// 监听，选中即写入 `transport`、`targetPort` 与 `transportOverride`；目标
/// 服务器没有对应监听时只给提示，真正的判定仍由校验器
/// （`SERVER-08`/`SERVER-11`/`SERVER-12`/`SERVER-13`）给出。
class ServerLinkProtocolSection extends StatelessWidget {
  final ArchitectureBlueprint architecture;
  final ValueChanged<ArchitectureBlueprint> onChanged;

  const ServerLinkProtocolSection({
    super.key,
    required this.architecture,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final edges = [
      for (final edge in serverTopologyEdges(architecture))
        if (edge.kind == 'server') edge,
    ];
    if (edges.isEmpty) return const SizedBox.shrink();
    final links = {for (final link in architecture.links) link.id: link};
    final deployments = {
      for (final deployment in architecture.deployments)
        deployment.id: deployment,
    };
    final groups = <String, List<ServerTopologyEdge>>{};
    for (final edge in edges) {
      groups.putIfAbsent(edge.targetDeploymentRef ?? '', () => []).add(edge);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '链路协议 · ${edges.length} 条',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          Padding(
            padding: EdgeInsets.only(top: 3, bottom: 6),
            child: Text(
              '按目标服务器分组；每条链路单独选协议和端口，选项来自目标服务器的内部监听。'
              '同一目标的不同来源可以使用不同协议，同协议多端口时在这里指定连哪一个；'
              '组内两条以上时可以把整组统一设为同一个监听。',
              style: TextStyle(
                fontSize: 10,
                color: context.workbenchColors.onSurfaceVariant,
              ),
            ),
          ),
          for (final entry in groups.entries) ...[
            _groupHeader(context, entry.key, entry.value, deployments),
            for (final edge in entry.value)
              _row(context, edge, links, deployments),
          ],
        ],
      ),
    );
  }

  /// 组头只陈述事实：目标、链路数、目标已声明的内部监听。
  Widget _groupHeader(
    BuildContext context,
    String targetKey,
    List<ServerTopologyEdge> group,
    Map<String, BlueprintObject> deployments,
  ) {
    final target = deployments[targetKey];
    final declared = _declaredOptions(
      target == null
          ? const <ServerListener>[]
          : serverInternalListeners(target),
    );
    final cross = [
      for (final edge in group)
        if (!_sameDeployment(edge)) edge,
    ];
    final listeners = declared.isEmpty
        ? '无内部监听'
        : declared.map((option) => option.label).join('、');
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 5),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '→ ${_deploymentLabel(target, targetKey.isEmpty ? null : targetKey)}'
                  ' · ${group.length} 条',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '监听：$listeners',
                  style: TextStyle(
                    fontSize: 9.5,
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (cross.length > 1 && declared.isNotEmpty)
            _bulkMenu(context, targetKey, cross, declared),
        ],
      ),
    );
  }

  /// 整组写入：一次替换所有命中链路，避免 N 次独立写回产生中间态。
  Widget _bulkMenu(
    BuildContext context,
    String targetKey,
    List<ServerTopologyEdge> edges,
    List<_ProtocolOption> options,
  ) {
    return PopupMenuButton<String>(
      key: ValueKey('server-link-bulk-$targetKey'),
      tooltip: '把本组链路统一设为同一个监听',
      onSelected: (value) {
        final option = options.firstWhere((item) => item.key == value);
        _applyToLinks([for (final edge in edges) edge.linkRef], option);
      },
      itemBuilder: (context) => [
        for (final option in options)
          PopupMenuItem<String>(
            value: option.key,
            child: Text('统一设为 ${option.label}'),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          border: Border.all(color: context.workbenchColors.outline),
          borderRadius: BorderRadius.circular(4),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('整组设为', style: TextStyle(fontSize: 10)),
            Icon(Icons.arrow_drop_down, size: 14),
          ],
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    ServerTopologyEdge edge,
    Map<String, BlueprintObject> links,
    Map<String, BlueprintObject> deployments,
  ) {
    final link = links[edge.linkRef];
    if (link == null) return const SizedBox.shrink();
    final sameDeployment = _sameDeployment(edge);
    final target = deployments[edge.targetDeploymentRef];
    final internal = target == null
        ? const <ServerListener>[]
        : serverInternalListeners(target);
    final current = edge.transport ?? '';
    final targetPort = edge.targetPort;
    final declared = _declaredOptions(internal);
    final sameProtocol = [
      for (final option in declared)
        if (option.protocol == current) option,
    ];
    final pinned = targetPort == null
        ? null
        : sameProtocol.where((option) => option.port == targetPort).firstOrNull;
    final _ProtocolOption selected;
    if (current.isEmpty) {
      selected = const _ProtocolOption('', null, label: '未声明');
    } else if (pinned != null) {
      selected = pinned;
    } else if (sameProtocol.length == 1) {
      selected = sameProtocol.single;
    } else if (sameProtocol.length > 1) {
      selected = _ProtocolOption(current, null, label: '$current · 端口待定');
    } else {
      selected = _ProtocolOption(current, null, label: '$current · 目标未声明');
    }
    final options = <_ProtocolOption>[
      if (!declared.any((option) => option.key == selected.key)) selected,
      ...declared,
    ];
    final hint = _hint(
      sameDeployment: sameDeployment,
      target: target,
      internal: internal,
      sameProtocol: sameProtocol,
      current: current,
      targetPort: targetPort,
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 7, 8, 7),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainer,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_label(architecture, edge.sourceRef)} → '
                  '${_label(architecture, edge.targetRef)}',
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 2),
                Text(
                  '${edge.linkRef} · 目标 '
                  '${_deploymentLabel(target, edge.targetDeploymentRef)}',
                  style: TextStyle(
                    fontSize: 9.5,
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
                if (hint != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      hint,
                      style: TextStyle(
                        fontSize: 9.5,
                        color: context.workbenchWarning,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (sameDeployment)
            const Chip(
              label: Text('同进程调用'),
              labelStyle: TextStyle(fontSize: 10),
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            )
          else
            SizedBox(
              width: 190,
              child: DropdownButtonFormField<String>(
                key: ValueKey('server-link-transport-${edge.linkRef}-$current'),
                initialValue: selected.key,
                isDense: true,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '传输协议',
                  isDense: true,
                ),
                items: [
                  for (final option in options)
                    DropdownMenuItem(
                      value: option.key,
                      child: Text(
                        option.label,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (key) {
                  if (key == null || key == selected.key) return;
                  final option = options.firstWhere((item) => item.key == key);
                  _applyToLinks([link.id], option);
                },
              ),
            ),
          if (!sameDeployment) ...[
            const SizedBox(width: 8),
            Text(
              targetPort != null && targetPort > 0 ? ':$targetPort' : '端口待定',
              style: TextStyle(
                fontSize: 10,
                color: context.workbenchColors.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 行内提示只解释“为什么还连不上”，判定仍由校验器给出。
  String? _hint({
    required bool sameDeployment,
    required BlueprintObject? target,
    required List<ServerListener> internal,
    required List<_ProtocolOption> sameProtocol,
    required String current,
    required int? targetPort,
  }) {
    if (sameDeployment) return null;
    if (target == null) return '目标服务器无法解析；先确认链路两端角色已经有部署。';
    if (internal.isEmpty) return '目标服务器还没有内部监听，跨服务器链路无处落地。';
    if (sameProtocol.isEmpty) {
      return '目标服务器没有「$current」内部监听；先改选已声明的协议，或到服务器配置里补一条。';
    }
    if (sameProtocol.length == 1) {
      final port = sameProtocol.single.port;
      if (targetPort != null && port != null && targetPort != port) {
        return '目标服务器的「$current」监听在 :$port，当前 :$targetPort 不会连到那里（SERVER-12）。';
      }
      return null;
    }
    final ports = [
      for (final option in sameProtocol)
        if (option.port != null) option.port.toString(),
    ].join('、');
    if (targetPort == null) {
      return '目标服务器有多条「$current」内部监听（$ports），请选定端口（否则报 SERVER-13）。';
    }
    return '端口 :$targetPort 不是「$current」的内部监听（$ports），会报 SERVER-13。';
  }

  bool _sameDeployment(ServerTopologyEdge edge) =>
      edge.sourceDeploymentRef != null &&
      edge.sourceDeploymentRef == edge.targetDeploymentRef;

  List<_ProtocolOption> _declaredOptions(List<ServerListener> internal) {
    final options = <_ProtocolOption>[];
    final seen = <String>{};
    for (final listener in internal) {
      final protocol = listener.protocol.trim();
      if (protocol.isEmpty) continue;
      final option = _ProtocolOption(
        protocol,
        listener.port > 0 ? listener.port : null,
      );
      if (seen.add(option.key)) options.add(option);
    }
    return options;
  }

  /// 单条与整组共用同一写入路径：一条链路只改一次，且只保留目标监听上的端口。
  void _applyToLinks(List<String> linkRefs, _ProtocolOption option) {
    final ids = linkRefs.toSet();
    onChanged(
      BlueprintEditing.replaceObjects(
        architecture,
        ArchitectureCollection.links,
        [
          for (final item in architecture.links)
            if (ids.contains(item.id)) _withOption(item, option) else item,
        ],
      ),
    );
  }

  BlueprintObject _withOption(BlueprintObject link, _ProtocolOption option) {
    final attributes = <String, dynamic>{
      ...link.attributes,
      'transport': option.protocol,
      'transportOverride': true,
      if (option.port != null && option.port! > 0) 'targetPort': option.port,
    };
    if (option.port == null || option.port! <= 0) {
      attributes.remove('targetPort');
    }
    return link.copyWith(attributes: attributes);
  }

  String _label(ArchitectureBlueprint architecture, String ref) {
    for (final role in architecture.roles) {
      if (role.id == ref) return role.name;
    }
    for (final object in architecture.allObjects) {
      if (object.id == ref) return object.name;
    }
    return ref;
  }

  String _deploymentLabel(BlueprintObject? deployment, String? ref) {
    if (deployment != null) return deployment.name;
    return ref ?? '未解析';
  }
}

/// 链路协议的一个可选项：目标服务器上的真实监听，或当前状态的占位项。
class _ProtocolOption {
  final String protocol;
  final int? port;
  final String label;

  const _ProtocolOption(this.protocol, this.port, {String? label})
    : label = label ?? (port == null ? protocol : '$protocol · :$port');

  String get key => '$protocol|${port ?? ''}';
}
