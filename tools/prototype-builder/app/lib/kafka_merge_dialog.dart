import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_board_model.dart';

Future<ServiceKafkaMergePreview?> previewKafkaMerge(
  BuildContext context,
  BlueprintDocument blueprint,
  BoardGraph graph,
  String sourceId,
) async {
  const editing = ServiceKafkaEditing();
  final targets = blueprint.architecture.components.where(
    (node) => node.id != sourceId && ServiceKafkaBroker.isBroker(node),
  );
  final target = await showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('选择保留的 Kafka 集群'),
      children: [
        for (final node in targets)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, node.id),
            child: Text('${node.name} · ${node.id}'),
          ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ],
    ),
  );
  if (target == null || !context.mounted) return null;
  try {
    final preview = editing.previewMerge(blueprint, sourceId, target);
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('预览 Kafka 集群合并'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '移除 ${preview.removed.name} · ${preview.removed.id}\n地址 ${preview.removed.bootstrap ?? '由运行材料提供'}',
                ),
                Text(
                  '保留 ${preview.retained.name} · ${preview.retained.id}\n地址 ${preview.retained.bootstrap ?? '由运行材料提供'}',
                ),
                for (final broker in [preview.removed, preview.retained])
                  if (broker.expectedClusterId case final id?)
                    Text('集群 ID $id'),
                for (final broker in [preview.removed, preview.retained])
                  for (final entry in broker.environmentBootstrap.entries)
                    Text('${broker.id} · ${entry.key} · ${entry.value}'),
                const Divider(),
                Text('${preview.references.length} 个引用将指向保留集群，各关系和契约继续使用原 ID。'),
                for (final reference in preview.references)
                  ListTile(
                    dense: true,
                    title: Text('${reference.name} · ${reference.id}'),
                    subtitle: Text(
                      graph.relationships[reference.id]?.direction ??
                          '消息契约的 Kafka 资源',
                    ),
                  ),
                const Text('请按保留集群的地址、主题和权限更新受影响进程的运行材料。'),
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
            onPressed: () => Navigator.pop(context, true),
            child: const Text('合并并更新引用'),
          ),
        ],
      ),
    );
    return accepted == true ? preview : null;
  } on ProjectGenerationException catch (failure) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  } on FormatException catch (failure) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }
  return null;
}
