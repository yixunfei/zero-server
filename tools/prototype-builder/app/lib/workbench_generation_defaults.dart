import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';

typedef GenerationDefaultsChoice = ({
  GenerationDefaultScheme scheme,
  bool apply,
});

class WorkbenchGenerationDefaultsStore {
  final File file;

  WorkbenchGenerationDefaultsStore(Directory root)
    : file = File(
        '${root.path}${Platform.pathSeparator}generation-defaults.json',
      );

  Future<GenerationDefaultScheme> load() async {
    try {
      return GenerationDefaultScheme.fromJson(
        jsonDecode(await file.readAsString()),
      );
    } on FileSystemException {
      return GenerationDefaultScheme.fromOverrides(const {});
    } on FormatException {
      return GenerationDefaultScheme.fromOverrides(const {});
    }
  }

  Future<void> save(GenerationDefaultScheme scheme) async {
    await file.parent.create(recursive: true);
    final staging = await file.parent.createTemp('generation-defaults-');
    final next = File('${staging.path}${Platform.pathSeparator}defaults.json');
    try {
      await next.writeAsString(jsonEncode(scheme.toJson()), flush: true);
      await next.rename(file.path);
    } finally {
      if (await next.exists()) await next.delete();
      await staging.delete();
    }
  }
}

Future<GenerationDefaultsChoice?> editWorkbenchGenerationDefaults(
  BuildContext context,
  GenerationDefaultScheme scheme,
) => showDialog<GenerationDefaultsChoice>(
  context: context,
  builder: (context) => _GenerationDefaultsDialog(scheme),
);

class _GenerationDefaultsDialog extends StatefulWidget {
  final GenerationDefaultScheme scheme;
  const _GenerationDefaultsDialog(this.scheme);

  @override
  State<_GenerationDefaultsDialog> createState() =>
      _GenerationDefaultsDialogState();
}

class _GenerationDefaultsDialogState extends State<_GenerationDefaultsDialog> {
  late final _overrides = {...widget.scheme.overrides};
  var _group = GenerationDefaultGroup.redis;
  var _advanced = false;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final fields = _group.fields;
    return AlertDialog(
      title: const Text('生成默认方案'),
      content: SizedBox(
        width: 580,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('新建蓝图随附当前方案。已有蓝图可先预览有效值的变化。'),
            const SizedBox(height: 12),
            DropdownButtonFormField<GenerationDefaultGroup>(
              key: const ValueKey('generation-default-group'),
              initialValue: _group,
              decoration: const InputDecoration(labelText: '组件与用途'),
              items: [
                for (final group in GenerationDefaultGroup.values)
                  DropdownMenuItem(value: group, child: Text(group.label)),
              ],
              onChanged: (group) => setState(() {
                _group = group!;
                _advanced = false;
              }),
            ),
            Expanded(
              child: ListView(
                key: ValueKey(_group),
                children: [
                  if (fields.any((field) => field.advanced))
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('显示高级参数'),
                      value: _advanced,
                      onChanged: (value) => setState(() => _advanced = value),
                    ),
                  for (final field in fields)
                    if (!field.advanced || _advanced) _field(field),
                ],
              ),
            ),
            if (_error case final error?)
              Text(
                error,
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
        OutlinedButton(
          onPressed: () => _finish(apply: true),
          child: const Text('预览应用到当前蓝图'),
        ),
        FilledButton(
          onPressed: () => _finish(apply: false),
          child: const Text('保存为新蓝图默认'),
        ),
      ],
    );
  }

  Widget _field(ServiceRuntimeParameter parameter) {
    final path = parameter.path;
    final override = _overrides[path];
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (parameter.type == 'bool')
            DropdownButtonFormField<String>(
              key: ValueKey('generation-default:$path'),
              initialValue: override?.toString() ?? '',
              decoration: InputDecoration(labelText: parameter.label),
              items: const [
                DropdownMenuItem(value: '', child: Text('继承目录值')),
                DropdownMenuItem(value: 'true', child: Text('开启')),
                DropdownMenuItem(value: 'false', child: Text('关闭')),
              ],
              onChanged: (value) =>
                  _set(path, value == '' ? null : value == 'true'),
            )
          else
            TextFormField(
              key: ValueKey('generation-default:$path'),
              initialValue: override?.toString() ?? '',
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: parameter.label,
                hintText: '继承目录值',
                suffixText: parameter.unit,
              ),
              onChanged: (value) =>
                  _set(path, value.trim().isEmpty ? null : value.trim()),
            ),
          const SizedBox(height: 4),
          Text(
            '${parameter.description}\n${parameter.valueDescription} · 目录缺省 ${parameter.defaultValue} · 启动时生效',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  void _set(String path, Object? value) {
    if (value == null) {
      _overrides.remove(path);
    } else {
      _overrides[path] = value;
    }
    if (_error != null) setState(() => _error = null);
  }

  void _finish({required bool apply}) {
    try {
      final values = <String, Object>{};
      for (final entry in _overrides.entries) {
        final value = entry.value;
        if (value is String) {
          final parsed = int.tryParse(value);
          if (parsed == null) {
            final label = GenerationDefaultScheme.definitions[entry.key]!.label;
            throw FormatException('$label需要整数。');
          }
          values[entry.key] = parsed;
        } else {
          values[entry.key] = value;
        }
      }
      Navigator.pop(context, (
        scheme: GenerationDefaultScheme.fromOverrides(values),
        apply: apply,
      ));
    } on FormatException catch (failure) {
      setState(() => _error = failure.message);
    }
  }
}

Future<bool> confirmGenerationDefaultImpact(
  BuildContext context,
  GenerationDefaultPreview preview,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('预览当前蓝图的默认方案'),
        content: SizedBox(
          width: 650,
          height: 400,
          child: ListView(
            children: [
              if (preview.affected.isEmpty) const Text('当前没有会改变有效值或来源的使用项。'),
              for (final item in preview.affected)
                _impact(item, preserved: false),
              for (final item in preview.preserved)
                _impact(item, preserved: true),
              for (final issue in preview.blockers)
                ListTile(
                  leading: const Icon(Icons.error_outline),
                  title: Text(issue.explanation),
                  subtitle: Text(issue.path),
                ),
              if (preview.changedPaths.isNotEmpty)
                Text('${preview.changedPaths.length} 项缺省值或来源会随蓝图保存，并用于后续恢复继承。'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: preview.blockers.isEmpty
                ? () => Navigator.pop(context, true)
                : null,
            child: const Text('应用到当前蓝图'),
          ),
        ],
      ),
    ) ==
    true;

Widget _impact(GenerationDefaultImpact item, {required bool preserved}) {
  final unit = item.parameter.unit ?? '';
  final process = item.processId ?? '本地职责';
  final oldValue = '${item.before.value}$unit（${item.before.source}）';
  final newValue = '${item.after.value}$unit（${item.after.source}）';
  final status = item.before.allowsOverride ? '显式值优先' : '上级配置已锁定';
  return ListTile(
    key: ValueKey('default-impact:${item.targetId}:${item.parameter.path}'),
    contentPadding: EdgeInsets.zero,
    title: Text('${item.parameter.label} · ${item.targetId}'),
    subtitle: Text(
      '$process\n${preserved ? '$oldValue · $status' : '$oldValue → $newValue'}\n'
      '覆盖链 ${item.after.sourceChain.join(' → ')}',
    ),
  );
}
