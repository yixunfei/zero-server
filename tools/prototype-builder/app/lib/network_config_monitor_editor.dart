import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 需要CSV与监控两个schema的显式组合。
enum NetworkConfigMonitorTarget { postgresql, rpcQuery }

/// 传输与配置schema一次提交；不自动转换旧设计，草稿不会被后台蓝图覆盖。
class NetworkConfigMonitorEditor extends StatefulWidget {
  final BlueprintDocument blueprint;
  final NetworkConfigMonitorTarget target;
  final void Function(List<String>, ConfigCsvSchema, MonitorSchema) onApply;

  /// 仅切换显式目标用例，schema/草稿编辑行为共用。
  const NetworkConfigMonitorEditor({
    super.key,
    required this.blueprint,
    this.target = NetworkConfigMonitorTarget.postgresql,
    required this.onApply,
  });
  @override
  State<NetworkConfigMonitorEditor> createState() =>
      _NetworkConfigMonitorEditorState();
}

class _NetworkConfigMonitorEditorState
    extends State<NetworkConfigMonitorEditor> {
  final _schema = TextEditingController();
  final _monitor = TextEditingController();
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
    final plan =
        widget.target == NetworkConfigMonitorTarget.postgresql &&
            usesNetworkPostgresqlConfigMonitor(widget.blueprint)
        ? NetworkPostgresqlConfigMonitorPlan.resolve(widget.blueprint)
        : null;
    final rpc =
        widget.target == NetworkConfigMonitorTarget.rpcQuery &&
            usesNetworkRpcConfigMonitor(widget.blueprint)
        ? NetworkRpcConfigMonitorPlan.resolve(widget.blueprint)
        : null;
    _schema.text = (plan?.config ?? rpc?.config)?.toText() ?? configCsvExample;
    _monitor.text =
        (plan?.monitor ?? rpc?.monitor)?.toText() ??
        MonitorSchema.parse('{}').toText();
    final transports = plan?.transports ?? rpc?.transports;
    _tcp = transports?.contains('tcp') ?? true;
    _websocket = transports?.contains('websocket') ?? true;
    _dirty = false;
    _error = null;
  }

  @override
  void didUpdateWidget(covariant NetworkConfigMonitorEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.blueprint != widget.blueprint ||
        oldWidget.target != widget.target) {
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
    _monitor.dispose();
    super.dispose();
  }

  void _apply() {
    try {
      final schema = ConfigCsvSchema.parse(_schema.text);
      final transports = [if (_tcp) 'tcp', if (_websocket) 'websocket'];
      final monitor = MonitorSchema.parse(_monitor.text);
      if (widget.target == NetworkConfigMonitorTarget.rpcQuery) {
        const NetworkRpcConfigMonitorRequirementUseCase().apply(
          widget.blueprint,
          transports,
          schema,
          monitor,
        );
      } else {
        const NetworkPostgresqlConfigMonitorRequirementUseCase().apply(
          widget.blueprint,
          transports,
          schema,
          monitor,
        );
      }
      widget.onApply(transports, schema, monitor);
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
    title: Text(
      widget.target == NetworkConfigMonitorTarget.rpcQuery
          ? '配置、异步RPC与JVM监控'
          : '配置、持久数据与JVM监控',
    ),
    subtitle: Text(
      widget.target == NetworkConfigMonitorTarget.rpcQuery
          ? '完整CSV先于监控/Kafka/业务监听；ready仅JVM新鲜'
          : '完整CSV先于监听与PG；监控ready仅表示JVM新鲜',
    ),
    childrenPadding: const EdgeInsets.all(12),
    children: [
      Wrap(
        spacing: 10,
        children: [
          FilterChip(
            label: Text(
              widget.target == NetworkConfigMonitorTarget.rpcQuery
                  ? 'TCP查询业务'
                  : 'TCP文档业务',
            ),
            selected: _tcp,
            onSelected: (value) => setState(() {
              _tcp = value;
              _dirty = true;
            }),
          ),
          FilterChip(
            label: Text(
              widget.target == NetworkConfigMonitorTarget.rpcQuery
                  ? 'WebSocket查询业务'
                  : 'WebSocket文档业务',
            ),
            selected: _websocket,
            onSelected: (value) => setState(() {
              _websocket = value;
              _dirty = true;
            }),
          ),
        ],
      ),
      const Text('业务实现直接读取强类型不可变快照，CSV变更后重启。请使用空白工程或本组合设计。'),
      TextField(
        controller: _schema,
        minLines: 6,
        maxLines: 12,
        decoration: const InputDecoration(labelText: '业务启动配置 schema JSON'),
        onChanged: (_) => setState(() {
          _dirty = true;
          _error = null;
        }),
      ),
      TextField(
        controller: _monitor,
        minLines: 4,
        maxLines: 8,
        decoration: const InputDecoration(labelText: 'JVM监控 schema JSON'),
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
            child: Text(
              widget.target == NetworkConfigMonitorTarget.rpcQuery
                  ? '应用配置RPC监控组合'
                  : '应用配置持久数据监控组合',
            ),
          ),
          TextButton(
            onPressed: () => setState(_load),
            child: const Text('重新载入组合配置'),
          ),
        ],
      ),
    ],
  );
}
