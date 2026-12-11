import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 选择目标职责并预览模块归属变化，返回等待提交的共享候选。
Future<ModuleOwnerMovePreview?> showServiceModuleMoveDialog(
  BuildContext context,
  BlueprintDocument blueprint,
  ModuleInstanceSpec module,
) {
  final choices = {
    for (final role in blueprint.architecture.roles)
      if (role.id != module.ownerRef &&
          role.attributes.containsKey('runtimeLocation'))
        role.id: role.name,
  };
  final source = blueprint.architecture.roles
      .where((role) => role.id == module.ownerRef)
      .firstOrNull;
  String? target;
  String? error;
  ModuleOwnerMovePreview? preview;
  return showDialog<ModuleOwnerMovePreview>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) => AlertDialog(
        title: Text('移动模块 · ${module.name}'),
        content: SizedBox(
          width: 485,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '当前职责 · ${source?.name ?? module.ownerRef} · ${module.ownerRef}',
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('module-move-owner:${module.id}'),
                  initialValue: target,
                  decoration: const InputDecoration(labelText: '目标职责'),
                  isExpanded: true,
                  items: [
                    for (final entry in choices.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(
                          '${entry.value} · ${entry.key}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (id) {
                    if (id == null) return;
                    refresh(() {
                      target = id;
                      preview = null;
                      error = null;
                      try {
                        preview = const ModuleOwnerMove().preview(
                          blueprint,
                          module.id,
                          id,
                        );
                      } on FormatException catch (failure) {
                        error = failure.message;
                      }
                    });
                  },
                ),
                if (error case final failure?) Text(failure),
                if (preview case final proposed?) ...[
                  if (proposed.affectedLinks.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text('受影响的关系'),
                    for (final link in proposed.affectedLinks) Text(link),
                  ],
                  for (final issue in proposed.diagnostics)
                    Text(
                      issue.explanation,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  for (final entry in proposed.before.entries)
                    if (proposed.after[entry.key] case final after?) ...[
                      const SizedBox(height: 12),
                      Text(entry.value.parameter.label),
                      Text('当前 · ${_valueAndSource(entry.value)}'),
                      Text('移动后 · ${_valueAndSource(after)}'),
                    ],
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            key: ValueKey('module-confirm-move:${module.id}'),
            onPressed: preview?.canApply == true
                ? () => Navigator.pop(context, preview)
                : null,
            child: const Text('确认移动'),
          ),
        ],
      ),
    ),
  );
}

String _valueAndSource(EffectiveServiceParameter value) =>
    '${value.value} ${value.parameter.unit ?? ''} · ${value.sourceChain.join(' → ')}';
