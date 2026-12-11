import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 两份 schema 作为同一次显式组合提交；草稿不自动覆盖已有设计。
class ConfigMonitorEditor extends StatefulWidget {
  final BlueprintDocument blueprint;
  final void Function(String, ConfigCsvSchema, MonitorSchema) onApply;
  const ConfigMonitorEditor({
    super.key,
    required this.blueprint,
    required this.onApply,
  });
  @override
  State<ConfigMonitorEditor> createState() => _ConfigMonitorEditorState();
}

class _ConfigMonitorEditorState extends State<ConfigMonitorEditor> {
  final _config = TextEditingController();
  final _operations = TextEditingController();
  String _profile = configMonitorProfileId;
  bool _dirty = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final plan = ConfigMonitorPlan.resolve(widget.blueprint);
    _profile = usesConfigCsv(widget.blueprint)
        ? configCsvProfileId
        : usesMonitor(widget.blueprint)
        ? monitorProfileId
        : configMonitorProfileId;
    _config.text =
        (usesConfigCsv(widget.blueprint)
                ? ConfigCsvPlan.resolve(widget.blueprint).schema
                : plan.config)
            ?.toText() ??
        configCsvExample;
    _operations.text =
        ((usesMonitor(widget.blueprint)
                    ? MonitorPlan.resolve(widget.blueprint).schema
                    : plan.monitor) ??
                MonitorSchema.parse('{}'))
            .toText();
    _dirty = false;
    _error = null;
  }

  @override
  void didUpdateWidget(covariant ConfigMonitorEditor oldWidget) {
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
    _config.dispose();
    _operations.dispose();
    super.dispose();
  }

  void _apply() {
    try {
      final config = ConfigCsvSchema.parse(
        _profile == monitorProfileId ? configCsvExample : _config.text,
      );
      final operations = MonitorSchema.parse(
        _profile == configCsvProfileId ? '{}' : _operations.text,
      );
      switchConfigMonitor(widget.blueprint, _profile, config, operations);
      widget.onApply(_profile, config, operations);
      setState(() {
        _dirty = false;
        _error = null;
      });
    } on ProjectGenerationException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('启动配置与本机监控'),
    subtitle: const Text('显式选择CSV、JVM监控或无GM组合'),
    childrenPadding: const EdgeInsets.all(12),
    children: [
      DropdownButton<String>(
        value: _profile,
        items: const [
          DropdownMenuItem(
            value: configMonitorProfileId,
            child: Text('CSV启动配置 + JVM监控（无GM）'),
          ),
          DropdownMenuItem(value: configCsvProfileId, child: Text('仅CSV启动配置')),
          DropdownMenuItem(value: monitorProfileId, child: Text('仅JVM监控')),
        ],
        onChanged: (value) => setState(() {
          _profile = value!;
          _dirty = true;
        }),
      ),
      const Text('显式切换会替换当前合法的CSV/监控设计。CSV修改后重启；监控凭据从环境读取。'),
      if (_profile != monitorProfileId)
        TextField(
          controller: _config,
          minLines: 6,
          maxLines: 12,
          decoration: const InputDecoration(labelText: '启动配置表 schema JSON'),
          onChanged: (_) => setState(() {
            _dirty = true;
            _error = null;
          }),
        ),
      if (_profile != configCsvProfileId)
        TextField(
          controller: _operations,
          minLines: 4,
          maxLines: 10,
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
          FilledButton(onPressed: _apply, child: const Text('应用所选能力')),
          TextButton(
            onPressed: () => setState(_load),
            child: const Text('重新载入组合'),
          ),
        ],
      ),
    ],
  );
}
