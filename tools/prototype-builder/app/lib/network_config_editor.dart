import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 共享编辑器的三个显式组合目标。
enum NetworkConfigTarget { network, postgresql, rpcQuery }

/// 传输与配置schema一次提交；不自动转换旧设计，草稿不会被后台蓝图覆盖。
class NetworkConfigEditor extends StatefulWidget {
  final BlueprintDocument blueprint;
  final void Function(List<String>, ConfigCsvSchema) onApply;

  /// 仅切换显式目标用例，schema/草稿编辑行为共用。
  final NetworkConfigTarget target;
  const NetworkConfigEditor({
    super.key,
    required this.blueprint,
    required this.onApply,
    this.target = NetworkConfigTarget.network,
  });
  @override
  State<NetworkConfigEditor> createState() => _NetworkConfigEditorState();
}

class _NetworkConfigEditorState extends State<NetworkConfigEditor> {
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
    final pg =
        widget.target == NetworkConfigTarget.postgresql &&
            usesNetworkPostgresqlConfig(widget.blueprint)
        ? NetworkPostgresqlConfigPlan.resolve(widget.blueprint)
        : null;
    final network =
        widget.target == NetworkConfigTarget.network &&
            usesNetworkConfig(widget.blueprint)
        ? NetworkConfigPlan.resolve(widget.blueprint)
        : null;
    final rpc =
        widget.target == NetworkConfigTarget.rpcQuery &&
            usesNetworkRpcConfig(widget.blueprint)
        ? NetworkRpcConfigPlan.resolve(widget.blueprint)
        : null;
    _schema.text =
        (pg?.config ?? network?.config ?? rpc?.config)?.toText() ??
        configCsvExample;
    final transports = pg?.transports ?? network?.transports ?? rpc?.transports;
    _tcp = transports?.contains('tcp') ?? true;
    _websocket = transports?.contains('websocket') ?? true;
    _dirty = false;
    _error = null;
  }

  @override
  void didUpdateWidget(covariant NetworkConfigEditor oldWidget) {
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
    super.dispose();
  }

  void _apply() {
    try {
      final schema = ConfigCsvSchema.parse(_schema.text);
      final transports = [if (_tcp) 'tcp', if (_websocket) 'websocket'];
      if (widget.target == NetworkConfigTarget.postgresql) {
        const NetworkPostgresqlConfigRequirementUseCase().apply(
          widget.blueprint,
          transports,
          schema,
        );
      } else if (widget.target == NetworkConfigTarget.rpcQuery) {
        const NetworkRpcConfigRequirementUseCase().apply(
          widget.blueprint,
          transports,
          schema,
        );
      } else {
        const NetworkConfigRequirementUseCase().apply(
          widget.blueprint,
          transports,
          schema,
        );
      }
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
    title: Text(
      widget.target == NetworkConfigTarget.rpcQuery
          ? '异步网络RPC与CSV启动配置'
          : widget.target == NetworkConfigTarget.postgresql
          ? '持久数据业务与CSV启动配置'
          : '业务网络与CSV启动配置',
    ),
    subtitle: Text(
      widget.target == NetworkConfigTarget.postgresql
          ? '先完整校验配置，再创建PG数据和业务入口；不启用监控'
          : widget.target == NetworkConfigTarget.rpcQuery
          ? '双端先完整加载配置，再创建认证RPC角色会话；不启用监控'
          : '先完整加载配置，再开放TCP/WebSocket业务入口',
    ),
    childrenPadding: const EdgeInsets.all(12),
    children: [
      Wrap(
        spacing: 10,
        children: [
          FilterChip(
            label: Text(
              widget.target == NetworkConfigTarget.postgresql
                  ? 'TCP文档业务'
                  : 'TCP业务',
            ),
            selected: _tcp,
            onSelected: (value) => setState(() {
              _tcp = value;
              _dirty = true;
            }),
          ),
          FilterChip(
            label: Text(
              widget.target == NetworkConfigTarget.postgresql
                  ? 'WebSocket文档业务'
                  : 'WebSocket业务',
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
              widget.target == NetworkConfigTarget.rpcQuery
                  ? '应用异步RPC与CSV配置组合'
                  : widget.target == NetworkConfigTarget.postgresql
                  ? '应用持久数据与CSV配置组合'
                  : '应用业务网络与CSV配置组合',
            ),
          ),
          TextButton(
            onPressed: () => setState(_load),
            child: Text(
              widget.target == NetworkConfigTarget.rpcQuery
                  ? '重新载入RPC配置'
                  : widget.target == NetworkConfigTarget.postgresql
                  ? '重新载入持久数据配置'
                  : '重新载入业务配置',
            ),
          ),
        ],
      ),
    ],
  );
}
