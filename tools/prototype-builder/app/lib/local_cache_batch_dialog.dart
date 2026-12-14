import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

Future<LocalCacheBatchPreview?> showLocalCacheBatchDialog(
  BuildContext context,
  BlueprintDocument blueprint,
  List<ModuleInstanceSpec> modules, {
  String? initialId,
}) => showDialog<LocalCacheBatchPreview>(
  context: context,
  builder: (context) => _LocalCacheBatchDialog(
    blueprint: blueprint,
    modules: modules,
    initialId: initialId,
  ),
);

enum _FieldAction {
  keep('保留各实例的值'),
  set('设为同一个值'),
  inherit('恢复继承');

  const _FieldAction(this.label);
  final String label;
}

class _LocalCacheBatchDialog extends StatefulWidget {
  final BlueprintDocument blueprint;
  final List<ModuleInstanceSpec> modules;
  final String? initialId;

  const _LocalCacheBatchDialog({
    required this.blueprint,
    required this.modules,
    this.initialId,
  });

  @override
  State<_LocalCacheBatchDialog> createState() => _LocalCacheBatchDialogState();
}

class _LocalCacheBatchDialogState extends State<_LocalCacheBatchDialog> {
  static const _edit = LocalCacheBatchEdit();
  late final _owners = {
    for (final role in widget.blueprint.architecture.roles) role.id: role.name,
  };
  final _ids = <String>{};
  final _actions = <String, _FieldAction>{};
  final _inputs = <String, String>{};
  LocalCacheBatchPreview? _current;
  LocalCacheBatchPreview? _preview;
  String? _error;
  String? _fieldError;

  @override
  void initState() {
    super.initState();
    if (widget.initialId case final id?) _ids.add(id);
  }

  void _toggle(String id, bool selected) {
    setState(() {
      if (selected) {
        _ids.add(id);
      } else {
        _ids.remove(id);
      }
      _error = null;
      _current = null;
      if (_ids.length < 2) return;
      try {
        _current = _edit.preview(widget.blueprint, _ids.toList(), const {});
      } on FormatException catch (failure) {
        _error = failure.message;
      }
    });
  }

  void _propose() {
    final patch = <String, int?>{};
    for (final field in LocalCacheModule.fields.values) {
      switch (_actions[field.path]) {
        case _FieldAction.set:
          final value = int.tryParse(
            _inputs[field.path]?.trim() ?? '',
            radix: 10,
          );
          if (value == null || !field.accepts(value)) {
            setState(() => _fieldError = field.path);
            return;
          }
          patch[field.path] = value;
        case _FieldAction.inherit:
          patch[field.path] = null;
        case null || _FieldAction.keep:
          break;
      }
    }
    setState(() {
      _error = null;
      _fieldError = null;
      try {
        _preview = _edit.preview(widget.blueprint, _ids.toList(), patch);
      } on FormatException catch (failure) {
        _error = failure.message;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    return AlertDialog(
      key: ValueKey(
        preview == null ? 'cache-batch-editor' : 'cache-batch-review',
      ),
      title: Text(preview == null ? '批量配置本地缓存' : '预览本地缓存配置'),
      scrollable: true,
      content: SizedBox(
        width: 525,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: preview == null
              ? _editor(context)
              : _review(context, preview),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        if (preview == null)
          FilledButton(
            key: const ValueKey('cache-batch-preview'),
            onPressed:
                _current != null &&
                    _actions.values.any((action) => action != _FieldAction.keep)
                ? _propose
                : null,
            child: const Text('预览配置'),
          )
        else ...[
          TextButton(
            key: const ValueKey('cache-batch-back'),
            onPressed: () => setState(() => _preview = null),
            child: const Text('返回修改'),
          ),
          FilledButton(
            key: const ValueKey('cache-batch-apply'),
            onPressed: preview.canApply
                ? () => Navigator.pop(context, preview)
                : null,
            child: const Text('应用到所选实例'),
          ),
        ],
      ],
    );
  }

  List<Widget> _editor(BuildContext context) => [
    Text('选择至少两个本地缓存 · 已选 ${_ids.length} 个'),
    for (final module in widget.modules)
      CheckboxListTile(
        key: ValueKey('cache-batch-select:${module.id}'),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(module.name),
        subtitle: Text('${_ownerName(module.ownerRef)} · ${module.id}'),
        value: _ids.contains(module.id),
        onChanged: (value) => _toggle(module.id, value == true),
      ),
    if (_error case final error?) _notice(context, error),
    if (_current case final current?)
      for (final field in LocalCacheModule.fields.values) ...[
        const SizedBox(height: 12),
        if (current.currentValuesDiffer(field.path))
          for (final module in widget.modules)
            if (current.instances[module.id] case final item?)
              Text('${module.name} · ${_describe(item.before[field.path])}'),
        DropdownButtonFormField<_FieldAction>(
          key: ValueKey('cache-batch-action:${field.path}'),
          initialValue: _actions[field.path] ?? _FieldAction.keep,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: field.label,
            helperText: current.currentValuesDiffer(field.path)
                ? '所选实例的当前值不同'
                : null,
          ),
          items: [
            for (final action in _FieldAction.values)
              DropdownMenuItem(value: action, child: Text(action.label)),
          ],
          onChanged: (value) => setState(() {
            _actions[field.path] = value ?? _FieldAction.keep;
            if (_fieldError == field.path) _fieldError = null;
          }),
        ),
            if (_actions[field.path] == _FieldAction.set) ...[
              const SizedBox(height: 12),
          TextFormField(
            key: ValueKey('cache-batch-value:${field.path}'),
            initialValue: _inputs[field.path],
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: '${field.label}的新值',
              suffixText: field.unit,
              errorText: _fieldError == field.path
                  ? '请输入${field.valueDescription}'
                  : null,
            ),
            onChanged: (value) {
              _inputs[field.path] = value;
              if (_fieldError == field.path) {
                setState(() => _fieldError = null);
              }
            },
          ),
            ],
      ],
  ];

  List<Widget> _review(BuildContext context, LocalCacheBatchPreview preview) =>
      [
        for (final issue in preview.diagnostics)
          _notice(context, issue.explanation),
        if (!preview.canApply && preview.diagnostics.isEmpty)
          const Text('所选实例没有配置变更。'),
        if (preview.canApply) const Text('参数在生成工程启动时生效。'),
        for (final module in widget.modules)
          if (preview.instances[module.id] case final impact?)
            Padding(
              key: ValueKey('cache-batch-impact:${module.id}'),
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${module.name} · ${module.id}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  Text(_ownerName(impact.ownerRef)),
                  for (final field in LocalCacheModule.fields.values)
                    if (_actions[field.path]
                        case _FieldAction.set || _FieldAction.inherit) ...[
                      const SizedBox(height: 6),
                      Text(field.label),
                      Text('当前 · ${_describe(impact.before[field.path])}'),
                      Text('应用后 · ${_describe(impact.after[field.path])}'),
                    ],
                ],
              ),
            ),
      ];

  String _ownerName(String id) =>
      _owners[id] == null ? id : '${_owners[id]} · $id';

  static String _describe(EffectiveServiceParameter? value) => value == null
      ? '无法解析'
      : '${value.value} ${value.parameter.unit ?? ''} · ${value.sourceChain.join(' → ')}';

  static Widget _notice(BuildContext context, String message) => Text(
    message,
    style: TextStyle(color: Theme.of(context).colorScheme.error),
  );
}
