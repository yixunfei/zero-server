import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_catalog/prototype_catalog.dart';

import 'terminology.dart';
import 'workbench_appearance.dart';

class ConfigurationEditor extends StatelessWidget {
  final List<ConfigValue> values;
  final List<CatalogConfigurationField> dictionary;
  final ValueChanged<List<ConfigValue>> onChanged;

  const ConfigurationEditor({
    super.key,
    required this.values,
    required this.dictionary,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Divider(height: 32),
      Row(
        children: [
          const Expanded(
            child: Text(
              '配置字段',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
          ),
          OutlinedButton.icon(
            onPressed: () => _edit(context),
            icon: const Icon(Icons.add, size: 17),
            label: const Text('添加字段'),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: () => _pickCatalogField(context),
            icon: const Icon(Icons.search, size: 17),
            label: const Text('浏览字段目录'),
          ),
        ],
      ),
      const SizedBox(height: 6),
      Text(
        '只记录需要覆盖或新增的字段：类型、单位、作用域、来源链、敏感性和变更方式。'
        '真实凭据只保存引用，不保存值。',
        style: TextStyle(
          color: context.workbenchColors.onSurfaceVariant,
          fontSize: 12,
          height: 1.45,
        ),
      ),
      const SizedBox(height: 12),
      if (values.isEmpty)
        Text(
          '还没有配置字段。目录中的字段仍会在审查页的技术附录里显示。',
          style: TextStyle(
            color: context.workbenchColors.onSurfaceVariant,
            fontSize: 11,
          ),
        ),
      for (var index = 0; index < values.length; index++)
        _tile(context, index, values[index]),
    ],
  );

  Widget _tile(BuildContext context, int index, ConfigValue value) => Container(
    margin: const EdgeInsets.only(bottom: 7),
    decoration: BoxDecoration(
      color: context.workbenchColors.surfaceContainer,
      borderRadius: BorderRadius.circular(5),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: ListTile(
        dense: true,
        title: Text(value.path),
        subtitle: Text(
          '${configTypeLabel(value.type)}'
          '${value.unit == null ? '' : ' · ${value.unit}'} · '
          '${scopeLabel(value.scope)} · ${changeModeLabel(value.changeMode)} · '
          '来源 ${value.source}',
          style: const TextStyle(fontSize: 10),
        ),
        trailing: Wrap(
          spacing: 0,
          children: [
            if (value.sensitive)
              Padding(
                padding: EdgeInsets.only(top: 12, right: 6),
                child: Icon(
                  Icons.key_outlined,
                  size: 16,
                  color: context.workbenchWarning,
                ),
              ),
            IconButton(
              tooltip: '编辑配置字段',
              onPressed: () => _edit(context, index: index, initial: value),
              icon: const Icon(Icons.edit_outlined, size: 17),
            ),
            IconButton(
              tooltip: '删除配置字段',
              onPressed: () {
                final next = [...values]..removeAt(index);
                onChanged(next);
              },
              icon: const Icon(Icons.delete_outline, size: 17),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _edit(
    BuildContext context, {
    int? index,
    ConfigValue? initial,
    CatalogConfigurationField? suggestedField,
  }) async {
    final value = await showDialog<ConfigValue>(
      context: context,
      builder: (_) =>
          _ConfigDialog(initial: initial, suggestedField: suggestedField),
    );
    if (value == null) return;
    final next = [...values];
    if (index == null) {
      next.add(value);
    } else {
      next[index] = value;
    }
    next.sort(
      (a, b) =>
          '${a.scope.name}:${a.path}'.compareTo('${b.scope.name}:${b.path}'),
    );
    onChanged(next);
  }

  Future<void> _pickCatalogField(BuildContext context) async {
    final field = await showDialog<CatalogConfigurationField>(
      context: context,
      builder: (_) => _CatalogFieldPicker(fields: dictionary),
    );
    if (!context.mounted) return;
    if (field != null) {
      _edit(context, suggestedField: field);
    }
  }
}

class _CatalogFieldPicker extends StatefulWidget {
  final List<CatalogConfigurationField> fields;

  const _CatalogFieldPicker({required this.fields});

  @override
  State<_CatalogFieldPicker> createState() => _CatalogFieldPickerState();
}

class _CatalogFieldPickerState extends State<_CatalogFieldPicker> {
  String _query = '';

  List<CatalogConfigurationField> get _filtered {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return widget.fields;
    return widget.fields
        .where((field) {
          final text =
              '${field.path} ${field.type} ${field.activation} ${field.categoryTitle}'
                  .toLowerCase();
          return text.contains(query);
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('配置字段目录'),
    content: SizedBox(
      width: 660,
      height: 560,
      child: Column(
        children: [
          TextField(
            autofocus: true,
            decoration: const InputDecoration(labelText: '筛选字段路径、类型或主题'),
            onChanged: (value) => setState(() => _query = value),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Text('${_filtered.length} / ${widget.fields.length} 个字段'),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: ListView.builder(
              itemCount: _filtered.length,
              itemBuilder: (context, index) {
                final field = _filtered[index];
                return ListTile(
                  dense: true,
                  title: Text(field.path),
                  subtitle: Text(
                    '${field.type} · ${field.categoryNumber} ${field.categoryTitle} · ${field.activation}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.chevron_right, size: 18),
                  onTap: () => Navigator.pop(context, field),
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
    ],
  );
}

class _ConfigDialog extends StatefulWidget {
  final ConfigValue? initial;
  final CatalogConfigurationField? suggestedField;

  const _ConfigDialog({required this.initial, required this.suggestedField});

  @override
  State<_ConfigDialog> createState() => _ConfigDialogState();
}

class _ConfigDialogState extends State<_ConfigDialog> {
  late final TextEditingController _path;
  late final TextEditingController _value;
  late final TextEditingController _unit;
  late final TextEditingController _source;
  late final TextEditingController _sourceChain;
  late String _type;
  late ScopeKind _scope;
  late String _changeMode;
  late bool _sensitive;
  late bool _allowOverride;
  CatalogConfigurationField? _selectedField;
  String? _error;

  @override
  void initState() {
    super.initState();
    final value = widget.initial;
    _path = TextEditingController(
      text: value?.path ?? widget.suggestedField?.path ?? '',
    );
    _value = TextEditingController(text: value?.value?.toString() ?? '');
    _unit = TextEditingController(text: value?.unit ?? '');
    _source = TextEditingController(text: value?.source ?? 'user');
    final suggestion = widget.suggestedField;
    _sourceChain = TextEditingController(
      text:
          value?.sourceChain.join(',') ??
          (suggestion == null ? 'user' : 'catalog:${suggestion.source},user'),
    );
    _type = value?.type ?? _typeFor(suggestion?.type ?? 'string');
    _scope = value?.scope ?? ScopeKind.project;
    _changeMode = value?.changeMode ?? 'startup';
    _sensitive = value?.sensitive ?? false;
    _allowOverride = value?.allowOverride ?? false;
    _selectedField = suggestion;
  }

  @override
  void dispose() {
    _path.dispose();
    _value.dispose();
    _unit.dispose();
    _source.dispose();
    _sourceChain.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.initial == null ? '添加配置字段' : '编辑配置字段'),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _path,
              decoration: const InputDecoration(labelText: '字段路径'),
            ),
            if (widget.initial?.scopeRef != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '作用域对象：${widget.initial!.scopeRef}'
                    '（${scopeLabel(widget.initial!.scope)}级覆盖；'
                    '为空表示该作用域全局值）',
                    style: TextStyle(
                      color: context.workbenchColors.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                ),
              ),
            if (_selectedField != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '目录类型：${configTypeLabel(_typeFor(_selectedField!.type))}'
                  '（${_selectedField!.type}）\n'
                  '启用来源：${_selectedField!.activation}\n'
                  '校验影响：${_selectedField!.validation}\n'
                  '来源：${_selectedField!.source}',
                  style: TextStyle(
                    color: context.workbenchColors.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ),
            DropdownButtonFormField<String>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: '类型'),
              items:
                  const [
                        'string',
                        'enum',
                        'int',
                        'double',
                        'bool',
                        'duration',
                        'bytes',
                        'list',
                        'map',
                      ]
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(configTypeLabel(value)),
                        ),
                      )
                      .toList(),
              onChanged: (value) => setState(() => _type = value ?? _type),
            ),
            TextField(
              controller: _value,
              decoration: const InputDecoration(labelText: '值（敏感字段只能填引用名）'),
            ),
            TextField(
              controller: _unit,
              decoration: const InputDecoration(labelText: '单位（可选）'),
            ),
            DropdownButtonFormField<ScopeKind>(
              initialValue: _scope,
              decoration: const InputDecoration(labelText: '作用域'),
              items: ScopeKind.values
                  .map(
                    (value) => DropdownMenuItem(
                      value: value,
                      child: Text(scopeLabel(value)),
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _scope = value ?? _scope),
            ),
            TextField(
              controller: _source,
              decoration: const InputDecoration(labelText: '当前来源'),
            ),
            TextField(
              controller: _sourceChain,
              decoration: const InputDecoration(labelText: '来源链（逗号分隔）'),
            ),
            DropdownButtonFormField<String>(
              initialValue: _changeMode,
              decoration: const InputDecoration(labelText: '变更模式'),
              items:
                  const [
                        'readonly',
                        'startup',
                        'hot',
                        'nextRound',
                        'restart',
                        'migration',
                      ]
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(changeModeLabel(value)),
                        ),
                      )
                      .toList(),
              onChanged: (value) =>
                  setState(() => _changeMode = value ?? _changeMode),
            ),
            SwitchListTile(
              value: _sensitive,
              onChanged: (value) => setState(() => _sensitive = value),
              title: const Text('敏感字段（只保存凭据引用）'),
            ),
            SwitchListTile(
              value: _allowOverride,
              onChanged: (value) => setState(() => _allowOverride = value),
              title: const Text('允许同作用域覆盖'),
            ),
            if (_error != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _error!,
                  style: TextStyle(color: context.workbenchWarning),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _save, child: const Text('保存字段')),
    ],
  );

  void _save() {
    final path = _path.text.trim();
    final source = _source.text.trim();
    if (path.isEmpty || source.isEmpty) {
      setState(() => _error = '字段路径和来源为必填项。');
      return;
    }
    if (_sensitive && _value.text.trim().isNotEmpty) {
      setState(() => _error = '敏感字段不能保存真实值，请填 credentialRef 或环境变量名。');
      return;
    }
    dynamic parsed;
    try {
      parsed = _parseValue(_value.text.trim());
    } on FormatException catch (error) {
      setState(() => _error = error.message);
      return;
    }
    Navigator.pop(
      context,
      ConfigValue(
        path: path,
        type: _type,
        value: parsed,
        unit: _unit.text.trim().isEmpty ? null : _unit.text.trim(),
        source: source,
        sourceChain: _sourceChain.text
            .split(',')
            .map((item) => item.trim())
            .where((item) => item.isNotEmpty)
            .toList(),
        scope: _scope,
        // 作用域对象不由这个对话框编辑；丢掉它会让一条区域/数据域覆盖值
        // 在保存后静默变成全局值。
        scopeRef: widget.initial?.scopeRef,
        sensitive: _sensitive,
        changeMode: _changeMode,
        allowOverride: _allowOverride,
      ),
    );
  }

  String _typeFor(String type) {
    final normalized = type.toLowerCase();
    if (normalized.contains('bool')) return 'bool';
    if (normalized.contains('duration')) return 'duration';
    if (normalized.contains('bytes')) return 'bytes';
    if (normalized.contains('double') || normalized.contains('rate')) {
      return 'double';
    }
    if (normalized.contains('int') || normalized.contains('count')) {
      return 'int';
    }
    if (normalized.contains('list') || normalized.contains('[]')) return 'list';
    if (normalized.contains('map') || normalized.contains('object')) {
      return 'map';
    }
    return 'string';
  }

  dynamic _parseValue(String text) {
    if (text.isEmpty) return null;
    switch (_type) {
      case 'int':
        final value = int.tryParse(text);
        if (value == null) throw const FormatException('int 字段需要整数。');
        return value;
      case 'double':
        final value = double.tryParse(text);
        if (value == null) throw const FormatException('double 字段需要数字。');
        return value;
      case 'bool':
        if (text == 'true' || text == 'false') return text == 'true';
        throw const FormatException('bool 字段只能是 true 或 false。');
      case 'list':
        final value = jsonDecode(text);
        if (value is! List) throw const FormatException('list 字段必须是 JSON 数组。');
        return value;
      case 'map':
        final value = jsonDecode(text);
        if (value is! Map) throw const FormatException('map 字段必须是 JSON 对象。');
        return value;
      default:
        return text;
    }
  }
}
