import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 传输与配置schema一次提交；不自动转换旧设计，草稿不会被后台蓝图覆盖。
class NetworkRpcMonitorEditor extends StatefulWidget {
  final BlueprintDocument blueprint;
  final void Function(List<String>, MonitorSchema) onApply;

  /// 仅切换显式目标用例，schema/草稿编辑行为共用。
  const NetworkRpcMonitorEditor({
    super.key,
    required this.blueprint,
    required this.onApply,
  });
  @override
  State<NetworkRpcMonitorEditor> createState() =>
      _NetworkRpcMonitorEditorState();
}

class _NetworkRpcMonitorEditorState extends State<NetworkRpcMonitorEditor> {
  final _schema = TextEditingController();
  bool _tcp = true;
  bool _websocket = true;
  bool _dirty = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final plan = usesNetworkRpcMonitor(widget.blueprint)
        ? NetworkRpcMonitorPlan.resolve(widget.blueprint)
        : null;
    _schema.text =
        plan?.monitor?.toText() ?? MonitorSchema.parse('{}').toText();
    final transports = plan?.transports;
    _tcp = transports?.contains('tcp') ?? true;
    _websocket = transports?.contains('websocket') ?? true;
    _dirty = false;
    _error = null;
  }

  @override
  void didUpdateWidget(covariant NetworkRpcMonitorEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.blueprint != widget.blueprint) {
      if (_dirty) {
        _error = '蓝图已变化；请重新载入或应用草稿。';
      } else {
        _load();
      }
    }
  }

  @override
  void dispose() {
    _schema.dispose();
    super.dispose();
  }

  void _apply() {
    try {
      final schema = MonitorSchema.parse(_schema.text);
      final transports = [if (_tcp) 'tcp', if (_websocket) 'websocket'];
      const NetworkRpcMonitorRequirementUseCase().apply(
        widget.blueprint,
        transports,
        schema,
      );
      widget.onApply(transports, schema);
      setState(() {
        _dirty = false;
        _error = null;
      });
    } on ProjectGenerationException catch (failure) {
      setState(() => _error = failure.message);
    }
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('异步网络RPC与JVM监控'),
    subtitle: const Text('caller业务网络/provider仅RPC；ready仅JVM新鲜'),
    childrenPadding: const EdgeInsets.all(12),
    children: [
      Wrap(
        spacing: 10,
        children: [
          FilterChip(
            label: const Text('TCP查询'),
            selected: _tcp,
            onSelected: (value) => setState(() {
              _tcp = value;
              _dirty = true;
            }),
          ),
          FilterChip(
            label: const Text('WebSocket查询'),
            selected: _websocket,
            onSelected: (value) => setState(() {
              _websocket = value;
              _dirty = true;
            }),
          ),
        ],
      ),
      const Text('异步复用QueryService，凭据在运行环境提供；请使用空白工程或本组合设计。'),
      TextField(
        controller: _schema,
        minLines: 6,
        maxLines: 12,
        decoration: const InputDecoration(labelText: 'RPC组合监控 schema JSON'),
        onChanged: (_) => setState(() {
          _dirty = true;
          _error = null;
        }),
      ),
      if (_error != null)
        SelectableText(
          _error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      Row(
        children: [
          FilledButton(
            onPressed: _tcp || _websocket ? _apply : null,
            child: Text('应用网络RPC与监控组合'),
          ),
          TextButton(
            onPressed: () => setState(_load),
            child: const Text('重新载入RPC监控配置'),
          ),
        ],
      ),
    ],
  );
}
