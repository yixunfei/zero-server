import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 维护开关schema草稿；应用后才修改蓝图，所有入口使用同一个严格解析器。
class GmMaintenanceEditor extends StatefulWidget {
  /// 当前持久化蓝图。
  final BlueprintDocument blueprint;

  /// 成功验证的schema交给父组件应用。
  final ValueChanged<GmMaintenanceSchema> onApply;
  const GmMaintenanceEditor({
    super.key,
    required this.blueprint,
    required this.onApply,
  });
  @override
  State<GmMaintenanceEditor> createState() => _GmMaintenanceEditorState();
}

/// 仅拥有本地文本草稿和错误状态，不读取运行凭据。
class _GmMaintenanceEditorState extends State<GmMaintenanceEditor> {
  /// 由本组件创建并释放的输入控制器。
  late final TextEditingController _text;

  /// 未应用草稿标记，外部蓝图变化时避免覆盖。
  bool _dirty = false;

  /// 不回显原始输入的应用层错误。
  String? _error;
  @override
  void initState() {
    super.initState();
    _text = TextEditingController();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant GmMaintenanceEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.blueprint != widget.blueprint) {
      if (!_dirty) {
        _load();
      } else {
        _error = '蓝图已变化；请重新载入或应用草稿。';
      }
    }
  }

  void _load() {
    final gm = GmMaintenancePlan.resolve(widget.blueprint);
    _text.text = (gm.schema ?? GmMaintenanceSchema.parse('{}')).toText();
    _dirty = false;
    _error = null;
  }

  void _apply() {
    try {
      final schema = GmMaintenanceSchema.parse(_text.text);
      _dirty = false;
      widget.onApply(schema);
      setState(() => _error = null);
    } on ProjectGenerationException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('本机维护开关'),
    subtitle: const Text('双人审批、预演、维护状态和审计'),
    childrenPadding: const EdgeInsets.all(12),
    expandedCrossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('生成独立本机维护工程；运行时使用两个不同身份进行审批和执行。'),
      const Text('端口0–65535；0表示随机端口。维护状态仅在当前进程有效，不填写凭据。'),
      const SizedBox(height: 12),
      TextField(
        key: const Key('gm-maintenance-schema-json'),
        controller: _text,
        minLines: 5,
        maxLines: 8,
        decoration: const InputDecoration(labelText: '维护开关配置 JSON'),
        onChanged: (_) => _dirty = true,
      ),
      if (_error != null)
        SelectableText(
          _error!,
          key: const Key('gm-maintenance-schema-error'),
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      Wrap(
        spacing: 12,
        children: [
          FilledButton(
            key: const Key('apply-gm-maintenance-schema'),
            onPressed: _apply,
            child: const Text('应用维护开关需求'),
          ),
          TextButton(
            onPressed: () => setState(_load),
            child: const Text('重新载入维护开关配置'),
          ),
        ],
      ),
    ],
  );
}
