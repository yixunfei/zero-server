import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 监控schema草稿；应用后才修改蓝图，所有入口使用同一个严格解析器。
class MonitorEditor extends StatefulWidget {
  /// 当前持久化蓝图。
  final BlueprintDocument blueprint;

  /// 成功验证的schema交给父组件应用。
  final ValueChanged<MonitorSchema> onApply;
  const MonitorEditor({
    super.key,
    required this.blueprint,
    required this.onApply,
  });
  @override
  State<MonitorEditor> createState() => _MonitorEditorState();
}

/// 仅拥有本地文本草稿和错误状态，不读取运行凭据。
class _MonitorEditorState extends State<MonitorEditor> {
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
  void didUpdateWidget(covariant MonitorEditor oldWidget) {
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
    final monitor = MonitorPlan.resolve(widget.blueprint);
    _text.text = (monitor.schema ?? MonitorSchema.parse('{}')).toText();
    _dirty = false;
    _error = null;
  }

  void _apply() {
    try {
      final schema = MonitorSchema.parse(_text.text);
      _dirty = false;
      widget.onApply(schema);
      setState(() => _error = null);
    } on ProjectGenerationException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('本机 JVM 监控'),
    subtitle: const Text('固定指标、认证只读端点与 Prometheus / Grafana 资产'),
    childrenPadding: const EdgeInsets.all(12),
    expandedCrossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('生成独立监控工程；其他业务组合会显示缺口。仅监听本机，三个端点均需运行时 Bearer 凭据。'),
      const Text('采样周期1000–10000毫秒、heap比率0.5–0.95、告警持续5–300秒。最多16 KiB，不填写凭据。'),
      const SizedBox(height: 12),
      TextField(
        key: const Key('monitor-schema-json'),
        controller: _text,
        minLines: 5,
        maxLines: 8,
        decoration: const InputDecoration(labelText: '监控配置 JSON'),
        onChanged: (_) => _dirty = true,
      ),
      if (_error != null)
        SelectableText(
          _error!,
          key: const Key('monitor-schema-error'),
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      Wrap(
        spacing: 12,
        children: [
          FilledButton(
            key: const Key('apply-monitor-schema'),
            onPressed: _apply,
            child: const Text('应用监控需求'),
          ),
          TextButton(
            onPressed: () => setState(_load),
            child: const Text('重新载入监控配置'),
          ),
        ],
      ),
    ],
  );
}
