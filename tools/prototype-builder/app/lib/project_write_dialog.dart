import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';

import 'service_delivery_panel.dart';

/// 筛选只改变预览视图，确认始终覆盖完整的工程变更。
Future<bool> confirmProjectWrite(
  BuildContext context,
  ProjectWriteReport report,
  List<ServiceDelivery> deliveries,
) async {
  return await showDialog<bool>(
        context: context,
        builder: (_) => _WriteDialog(report: report, deliveries: deliveries),
      ) ??
      false;
}

class _WriteDialog extends StatefulWidget {
  final ProjectWriteReport report;
  final List<ServiceDelivery> deliveries;

  const _WriteDialog({required this.report, required this.deliveries});

  @override
  State<_WriteDialog> createState() => _WriteDialogState();
}

enum _Action {
  changes('全部变更'),
  remove('移除'),
  update('更新'),
  create('新增'),
  keep('保留');

  const _Action(this.label);
  final String label;
}

class _WriteDialogState extends State<_WriteDialog> {
  final search = TextEditingController();
  String filter = '';

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void _resetFilters() {
    search.clear();
    setState(() {
      filter = '';
      action = initialAction;
    });
  }

  late final groups = {
    _Action.remove: widget.report.removed,
    _Action.update: widget.report.updated,
    _Action.create: widget.report.created,
    _Action.keep: widget.report.unchanged,
  };
  late final changes =
      widget.report.created.length +
      widget.report.updated.length +
      widget.report.removed.length;
  _Action get initialAction => changes == 0 ? _Action.keep : _Action.changes;
  late _Action action = initialAction;

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final related = <String>{
      if (filter.isNotEmpty)
        for (final item in widget.deliveries)
          if (item.matchesSearch(filter, includeFiles: false))
            ...item.relatedFiles,
    };
    final rows = [
      for (final entry in groups.entries)
        if (action == _Action.changes
            ? entry.key != _Action.keep
            : action == entry.key)
          for (final path in entry.value)
            if (filter.isEmpty ||
                path.toLowerCase().contains(filter) ||
                related.contains(path))
              (action: entry.key, path: path),
    ];
    final hiddenRemovals =
        report.removed.length -
        rows.where((row) => row.action == _Action.remove).length;
    return AlertDialog(
      title: const Text('确认工程文件变更'),
      content: SizedBox(
        width: 650,
        height: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Tooltip(
              message: report.outputDirectory,
              child: SelectableText(report.outputDirectory, maxLines: 2),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              children: [
                for (final entry in groups.entries)
                  Text(
                    '${entry.key.label} ${entry.value.length}',
                    style: _style(entry.key, entry.value.isNotEmpty),
                  ),
              ],
            ),
            if (report.ownershipChanged) const Text('将同步更新文件归属清单。'),
            const SizedBox(height: 12),
            Row(
              children: [
                DropdownButton<_Action>(
                  key: const ValueKey('write-filter'),
                  value: action,
                  items: [
                    for (final option in _Action.values)
                      DropdownMenuItem(
                        value: option,
                        child: Text(option.label),
                      ),
                  ],
                  onChanged: (value) => setState(() => action = value!),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    key: const ValueKey('write-search'),
                    controller: search,
                    decoration: InputDecoration(
                      hintText: '查找路径、服务、模块或参数名',
                      fillColor: Theme.of(context).colorScheme.surface,
                      filled: true,
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: filter.isNotEmpty || action != initialAction
                          ? IconButton(
                              key: const ValueKey('reset-write-filters'),
                              tooltip: '重置所有筛选',
                              onPressed: _resetFilters,
                              icon: const Icon(Icons.clear),
                            )
                          : null,
                      isDense: true,
                    ),
                    onChanged: (text) =>
                        setState(() => filter = text.trim().toLowerCase()),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(rows.isEmpty ? '没有匹配的文件' : '显示 ${rows.length} 项'),
            ),
            if (rows.isEmpty) const Spacer(),
            if (rows.isNotEmpty)
              Expanded(
                child: ListView.builder(
                  key: ValueKey((action, filter)),
                  itemCount: rows.length,
                  itemBuilder: (_, index) {
                    final row = rows[index];
                    return Padding(
                      key: ValueKey('write-file:${row.path}'),
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            row.action.label,
                            style: _style(row.action, true),
                          ),
                          const SizedBox(width: 12),
                          Expanded(child: Text(row.path)),
                        ],
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 8),
            if (hiddenRemovals > 0)
              Semantics(
                liveRegion: true,
                child: Text(
                  '筛选隐藏了 $hiddenRemovals 项移除操作，确认后仍会执行。',
                  style: _style(_Action.remove, true),
                ),
              )
            else
              Text(
                report.noChanges ? '文件和归属清单均无变化。' : '筛选只影响显示。确认时会重新核对来源和全部变更。',
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('cancel-project-write'),
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey('confirm-project-write'),
          onPressed: () => Navigator.pop(context, true),
          child: Text(
            report.noChanges
                ? '重新核对'
                : changes == 0
                ? '更新归属清单'
                : '确认全部变更（$changes）',
          ),
        ),
      ],
    );
  }

  TextStyle? _style(_Action action, bool active) =>
      action == _Action.remove && active
      ? TextStyle(
          color: Theme.of(context).colorScheme.error,
          fontWeight: FontWeight.bold,
        )
      : null;
}
