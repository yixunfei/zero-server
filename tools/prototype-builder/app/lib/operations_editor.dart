import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 本机运维组合配置编辑器；不读取或保存运行凭据。
class LocalOperationsEditor extends StatefulWidget {
  final BlueprintDocument blueprint;
  final ValueChanged<LocalOperationsSchema> onApply;
  const LocalOperationsEditor({
    super.key,
    required this.blueprint,
    required this.onApply,
  });
  @override
  State<LocalOperationsEditor> createState() => _LocalOperationsEditorState();
}

class _LocalOperationsEditorState extends State<LocalOperationsEditor> {
  late final TextEditingController _text;
  String? _error;
  bool _dirty = false;
  @override
  void initState() {
    super.initState();
    _text = TextEditingController();
    _load();
  }

  void _load() {
    final current = LocalOperationsPlan.resolve(widget.blueprint).schema;
    _text.text = (current ?? LocalOperationsSchema.parse('{}')).toText();
    _dirty = false;
    _error = null;
  }

  @override
  void didUpdateWidget(covariant LocalOperationsEditor oldWidget) {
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
    _text.dispose();
    super.dispose();
  }

  void _apply() {
    try {
      final schema = LocalOperationsSchema.parse(_text.text);
      widget.onApply(schema);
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
    title: const Text('本机运维组合'),
    subtitle: const Text('同一 JVM：维护探针与 JVM 监控，两个回环端口'),
    childrenPadding: const EdgeInsets.all(12),
    children: [
      const Text('凭据只在生成工程运行时从三个环境变量读取；维护 probe 与监控 ready 语义独立。'),
      const SizedBox(height: 8),
      TextField(
        controller: _text,
        minLines: 6,
        maxLines: 10,
        decoration: const InputDecoration(labelText: '本机运维配置 JSON'),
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
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(
          onPressed: _apply,
          icon: const Icon(Icons.check),
          label: const Text('应用组合'),
        ),
      ),
    ],
  );
}
