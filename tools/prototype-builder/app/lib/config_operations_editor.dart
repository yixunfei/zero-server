import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 两份 schema 作为同一次显式组合提交；草稿不自动覆盖已有设计。
class ConfigOperationsEditor extends StatefulWidget {
  final BlueprintDocument blueprint;
  final void Function(ConfigCsvSchema, LocalOperationsSchema) onApply;
  const ConfigOperationsEditor({
    super.key,
    required this.blueprint,
    required this.onApply,
  });
  @override
  State<ConfigOperationsEditor> createState() => _ConfigOperationsEditorState();
}

class _ConfigOperationsEditorState extends State<ConfigOperationsEditor> {
  final _config = TextEditingController();
  final _operations = TextEditingController();
  bool _dirty = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final plan = ConfigOperationsPlan.resolve(widget.blueprint);
    _config.text = plan.config?.toText() ?? configCsvExample;
    _operations.text = (plan.operations ?? LocalOperationsSchema.parse('{}'))
        .toText();
    _dirty = false;
    _error = null;
  }

  @override
  void didUpdateWidget(covariant ConfigOperationsEditor oldWidget) {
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
      final config = ConfigCsvSchema.parse(_config.text);
      final operations = LocalOperationsSchema.parse(_operations.text);
      const ConfigOperationsRequirementUseCase().apply(
        widget.blueprint,
        config,
        operations,
      );
      widget.onApply(config, operations);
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
    title: const Text('配置在线重载与运维组合'),
    subtitle: const Text('完整候选、双人审批、维护期间发布与 JVM 监控'),
    childrenPadding: const EdgeInsets.all(12),
    children: [
      const Text('使用独立空白工程。运行凭据从环境读取；重启重新加载磁盘，集合版本从 1 开始。'),
      TextField(
        controller: _config,
        minLines: 6,
        maxLines: 12,
        decoration: const InputDecoration(labelText: '在线配置表 schema JSON'),
        onChanged: (_) => setState(() {
          _dirty = true;
          _error = null;
        }),
      ),
      TextField(
        controller: _operations,
        minLines: 4,
        maxLines: 10,
        decoration: const InputDecoration(labelText: '在线配置运维 JSON'),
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
          FilledButton(onPressed: _apply, child: const Text('应用配置运维组合')),
          TextButton(
            onPressed: () => setState(_load),
            child: const Text('重新载入组合'),
          ),
        ],
      ),
    ],
  );
}
