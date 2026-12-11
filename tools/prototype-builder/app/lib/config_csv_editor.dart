import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 可编辑表/字段/主键/引用，提交和 JSON 导入共用应用层规则。
class ConfigCsvEditor extends StatefulWidget {
  /// 当前蓝图，只用于读取已有表定义。
  final BlueprintDocument blueprint;

  /// 校验成功后提交不可变 schema；由父组件更新蓝图。
  final ValueChanged<ConfigCsvSchema> onApply;
  const ConfigCsvEditor({
    super.key,
    required this.blueprint,
    required this.onApply,
  });
  @override
  State<ConfigCsvEditor> createState() => _ConfigCsvEditorState();
}

class _ConfigCsvEditorState extends State<ConfigCsvEditor> {
  /// 界面草稿只有本地编辑状态，应用前不改变蓝图。
  List<_TableDraft> _tables = [];

  /// 当前可读校验错误，不包含原始单元格。
  String? _error;

  /// 草稿是否尚未应用。
  bool _dirty = false;

  /// 更换 schema 时更新输入框身份。
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _loadBlueprint();
  }

  @override
  void didUpdateWidget(covariant ConfigCsvEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!configCsvSame(
      oldWidget.blueprint.architecture.configSets
          .map((t) => t.toJson())
          .toList(),
      widget.blueprint.architecture.configSets.map((t) => t.toJson()).toList(),
    )) {
      if (_dirty) {
        _error = '蓝图中的配置已变化；请重新载入或应用当前草稿。';
      } else {
        _loadBlueprint();
      }
    }
  }

  void _loadBlueprint() {
    try {
      final objects = widget.blueprint.architecture.configSets;
      _setSchema(
        objects.isEmpty
            ? ConfigCsvSchema.parse(configCsvExample)
            : ConfigCsvSchema.fromObjects(objects),
      );
    } on ProjectGenerationException catch (e) {
      _error = e.message;
    }
  }

  void _setSchema(ConfigCsvSchema s) {
    _tables = s.tables.map((t) => _TableDraft.fromJson(t.toJson())).toList();
    _revision++;
    _dirty = false;
    _error = null;
  }

  void _changed() {
    _dirty = true;
  }

  String _text() => const JsonEncoder.withIndent(
    '  ',
  ).convert({'tables': _tables.map((t) => t.toJson()).toList()});
  void _apply() {
    try {
      final schema = ConfigCsvSchema.parse(_text());
      _dirty = false;
      widget.onApply(schema);
      setState(() => _error = null);
    } on ProjectGenerationException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _jsonDialog() async {
    final result = await showDialog<ConfigCsvSchema>(
      context: context,
      builder: (context) => _ConfigSchemaDialog(text: _text()),
    );
    if (result != null && mounted) {
      setState(() {
        _setSchema(result);
        _dirty = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('游戏配置表'),
    subtitle: const Text('CSV → 强类型只读配置；全部校验后开放，修改后重启生效'),
    childrenPadding: const EdgeInsets.all(12),
    expandedCrossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        '支持 int32、int64、boolean、string、单字段主键及同包外键。生成独立配置工程；其他业务需求会保留并显示组合缺口。',
      ),
      const Text('上限：16 表、32 字段/表、10000 行/表、4 MiB/表、4096 字节/单元格。'),
      Wrap(
        spacing: 8,
        children: [
          OutlinedButton(
            onPressed: _tables.length >= 16
                ? null
                : () => setState(() {
                    _tables.add(
                      _TableDraft(
                        'table${_tables.length + 1}',
                        'table${_tables.length + 1}.csv',
                        'id',
                        [_FieldDraft('id', 'int32', '')],
                      ),
                    );
                    _dirty = true;
                  }),
            child: const Text('添加配置表'),
          ),
          TextButton(
            onPressed: () => setState(() {
              _setSchema(ConfigCsvSchema.parse(configCsvExample));
              _dirty = true;
            }),
            child: const Text('载入双表示例'),
          ),
          TextButton(
            onPressed: _jsonDialog,
            child: const Text('导入 / 复制 schema'),
          ),
          TextButton(
            onPressed: () => setState(_loadBlueprint),
            child: const Text('重新载入蓝图'),
          ),
        ],
      ),
      for (var i = 0; i < _tables.length; i++) _table(i),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.all(8),
          child: SelectableText(
            _error!,
            key: const Key('config-schema-error'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      FilledButton(
        key: const Key('apply-config-schema'),
        onPressed: _apply,
        child: const Text('应用配置需求与表结构'),
      ),
    ],
  );

  Widget _table(int i) {
    final t = _tables[i];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('表 ${i + 1}'),
                const Spacer(),
                IconButton(
                  tooltip: '删除表 ${i + 1}',
                  onPressed: () => setState(() {
                    _tables.removeAt(i);
                    _revision++;
                    _dirty = true;
                  }),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _input('t$i-name', '表名', t.name, (v) => t.name = v),
                _input('t$i-file', 'CSV 文件名', t.file, (v) => t.file = v),
                _input('t$i-primary', '主键字段', t.primary, (v) => t.primary = v),
              ],
            ),
            const SizedBox(height: 12),
            for (var j = 0; j < t.fields.length; j++) _field(i, j),
            TextButton(
              onPressed: t.fields.length >= 32
                  ? null
                  : () => setState(() {
                      t.fields.add(
                        _FieldDraft(
                          'field${t.fields.length + 1}',
                          'string',
                          '',
                        ),
                      );
                      _dirty = true;
                    }),
              child: Text('添加字段（${t.fields.length}/32）'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(int i, int j) {
    final f = _tables[i].fields[j];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _input('t$i-f$j-name', '字段 ${j + 1} 名称', f.name, (v) => f.name = v),
          SizedBox(
            width: 140,
            child: DropdownButtonFormField<String>(
              key: ValueKey('config-$_revision-t$i-f$j-type'),
              initialValue: f.type,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '类型'),
              items: [
                for (final type in ConfigCsvType.values)
                  DropdownMenuItem(value: type.name, child: Text(type.name)),
              ],
              onChanged: (v) {
                if (v != null) {
                  f.type = v;
                  _changed();
                }
              },
            ),
          ),
          _input('t$i-f$j-target', '外键目标（可选）', f.target, (v) => f.target = v),
          IconButton(
            tooltip: '删除表 ${i + 1} 字段 ${j + 1}',
            onPressed: () => setState(() {
              _tables[i].fields.removeAt(j);
              _revision++;
              _dirty = true;
            }),
            icon: const Icon(Icons.remove_circle_outline),
          ),
        ],
      ),
    );
  }

  Widget _input(
    String id,
    String label,
    String value,
    ValueChanged<String> change,
  ) => SizedBox(
    width: 200,
    child: TextFormField(
      key: ValueKey('config-$_revision-$id'),
      initialValue: value,
      decoration: InputDecoration(labelText: label),
      onChanged: (v) {
        change(v);
        _changed();
      },
    ),
  );
}

/// 对话框拥有输入控制器，随路由退出动画完成后一起释放。
class _ConfigSchemaDialog extends StatefulWidget {
  /// 本次对话框的初始 JSON。
  final String text;
  const _ConfigSchemaDialog({required this.text});
  @override
  State<_ConfigSchemaDialog> createState() => _ConfigSchemaDialogState();
}

class _ConfigSchemaDialogState extends State<_ConfigSchemaDialog> {
  /// 由本路由拥有并释放的输入控制器。
  late final TextEditingController _controller;

  /// 当前可读校验错误，不包含原始单元格。
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.text);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _import() {
    try {
      Navigator.pop(context, ConfigCsvSchema.parse(_controller.text));
    } on ProjectGenerationException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('导入或复制配置 schema'),
    scrollable: true,
    content: SizedBox(
      width: 760,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('最多 256 KiB。字段 target 使用 config.表名；未知键和不支持的类型会拒绝。'),
          const SizedBox(height: 8),
          TextField(
            key: const Key('config-schema-json'),
            controller: _controller,
            minLines: 8,
            maxLines: 16,
            decoration: const InputDecoration(labelText: 'Schema JSON'),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _import, child: const Text('载入草稿')),
    ],
  );
}

/// 界面可变草稿；只在提交时生成不可变 application schema。
class _TableDraft {
  /// 可编辑的 ASCII 名称。
  String name;

  /// 可编辑的单层 CSV 文件名。
  String file;

  /// 可编辑的主键字段名称。
  String primary;

  /// 界面拥有的可变字段草稿。
  final List<_FieldDraft> fields;
  _TableDraft(this.name, this.file, this.primary, this.fields);
  factory _TableDraft.fromJson(Map<String, dynamic> j) => _TableDraft(
    j['name'] as String,
    j['file'] as String,
    j['primary'] as String,
    (j['fields'] as List)
        .map(
          (f) => _FieldDraft(
            f['name'] as String,
            f['type'] as String,
            f['target'] as String? ?? '',
          ),
        )
        .toList(),
  );
  Map<String, dynamic> toJson() => {
    'name': name,
    'file': file,
    'primary': primary,
    'fields': fields.map((f) => f.toJson()).toList(),
  };
}

/// 单字段界面草稿，不直接用于生成。
class _FieldDraft {
  /// 可编辑的 ASCII 名称。
  String name;

  /// 所选标量类型名称。
  String type;

  /// 可空的目标表 ID 输入。
  String target;
  _FieldDraft(this.name, this.type, this.target);
  Map<String, dynamic> toJson() => {
    'name': name,
    'type': type,
    if (target.isNotEmpty) 'target': target,
  };
}
