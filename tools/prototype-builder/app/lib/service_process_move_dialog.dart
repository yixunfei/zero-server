import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

class ServiceProcessMoveDialog extends StatelessWidget {
  final ServiceProcessMovePreview preview;

  const ServiceProcessMoveDialog({super.key, required this.preview});

  String _process(BlueprintObject process) => [
    '${process.name} (${process.id})',
    if (process.attributes[serviceProcessNodeField] case final String node)
      '部署节点 $node',
    if (process.attributes[serviceProcessEnvironmentField]
        case final String environment)
      '运行环境 $environment',
  ].join(' · ');

  String _effective(EffectiveServiceParameter? parameter) {
    if (parameter == null) return '无有效值';
    final unit = parameter.parameter.unit;
    return '${parameter.value}${unit == null ? '' : ' $unit'}'
        ' · ${parameter.sourceChain.join(' → ')}'
        '${parameter.allowsOverride ? '' : ' · 禁止下层覆盖'}';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('预览进程迁移'),
    content: SizedBox(
      width: 500,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('原进程 · ${preview.sources.map(_process).join('、')}'),
          Text('目标进程 · ${_process(preview.target)}'),
          if (preview.affectedLinks.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('受影响的关系'),
            for (final id in preview.affectedLinks) Text(id),
          ],
          if (preview.parameters.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('有效参数变化'),
            for (final entry in preview.parameters.entries)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '${entry.key}\n'
                  '迁移前 · ${_effective(entry.value.before)}\n'
                  '迁移后 · ${_effective(entry.value.after)}',
                ),
              ),
          ],
          if (preview.newBlockers.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('生成前还需处理的问题'),
            for (final issue in preview.newBlockers)
              Text(
                issue.explanation,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('取消迁移'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, true),
        child: const Text('确认迁移'),
      ),
    ],
  );
}
