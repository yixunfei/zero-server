import 'dart:math';

import 'package:flutter/material.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 新建一次分配一次，后续改名、保存和快速建模均保留该ID。
String newDraftProjectId() {
  final random = Random.secure();
  final suffix = List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  return 'project-$suffix';
}

/// 只显示存储返回的快照；选择、加载和替换确认由工作台负责。
class DraftPickerDialog extends StatefulWidget {
  final List<BlueprintDraftInfo> drafts;
  final List<RecoveryEntry> recoveries;
  const DraftPickerDialog({
    super.key,
    required this.drafts,
    this.recoveries = const [],
  });

  @override
  State<DraftPickerDialog> createState() => _DraftPickerState();
}

class _DraftPickerState extends State<DraftPickerDialog> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final drafts = widget.drafts
        .where(
          (item) =>
              item.id.toLowerCase().contains(query) ||
              (item.name ?? '').toLowerCase().contains(query),
        )
        .toList();
    final copies = widget.recoveries
        .where((item) => item.name.toLowerCase().contains(query))
        .toList();
    return AlertDialog(
      title: const Text('打开已保存的草稿'),
      content: SizedBox(
        width: 620,
        height: 400,
        child: Column(
          children: [
            if (widget.drafts.isNotEmpty || widget.recoveries.isNotEmpty)
              TextField(
                key: const ValueKey('draft-search'),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: '按名称或草稿 ID 搜索',
                ),
                onChanged: (text) =>
                    setState(() => query = text.trim().toLowerCase()),
              ),
            Expanded(
              child: copies.isEmpty && drafts.isEmpty && query.isNotEmpty
                  ? const Center(child: Text('没有匹配的草稿'))
                  : copies.isEmpty && drafts.isEmpty
                  ? const Center(
                      child: Text(
                        '还没有已保存的草稿。\n编辑后点击“保存草稿”，即可在这里继续。',
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView.separated(
                      itemCount: drafts.length + copies.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        if (index < copies.length) {
                          final copy = copies[index];
                          return ListTile(
                            key: ValueKey('recovery:${copy.slot}'),
                            leading: const Icon(Icons.restore),
                            enabled: copy.digest.isNotEmpty,
                            title: Text(copy.name),
                            subtitle: Text(
                              copy.digest.isEmpty
                                  ? '恢复副本不可用'
                                  : '恢复副本 · ${_format(copy.modified.toLocal())}\n作为新项目打开，原草稿保持不变',
                            ),
                            isThreeLine: true,
                            onTap: () => Navigator.pop(context, copy),
                          );
                        }
                        final draft = drafts[index - copies.length];
                        return ListTile(
                          enabled: draft.canOpen,
                          leading: Icon(
                            draft.canOpen
                                ? Icons.description_outlined
                                : Icons.warning_amber_outlined,
                          ),
                          title: Text(draft.name ?? draft.id),
                          subtitle: Text(
                            [
                              draft.id,
                              if (draft.modifiedAt != null)
                                '保存于 ${_format(draft.modifiedAt!.toLocal())}',
                              if (draft.issue != null) draft.issue!,
                            ].join('\n'),
                          ),
                          isThreeLine: true,
                          onTap: draft.canOpen
                              ? () => Navigator.pop(context, draft.id)
                              : null,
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

  String _format(DateTime value) =>
      '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')} '
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
}
