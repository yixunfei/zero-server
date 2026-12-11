import 'package:flutter/material.dart';
import 'package:prototype_domain/prototype_domain.dart';

Future<String?> chooseQuickStartRuntimeRole(
  BuildContext context, {
  required BlueprintDocument source,
  required List<BlueprintObject> roles,
}) {
  String? roleId;
  return showDialog<String>(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (dialogContext, setState) => AlertDialog(
        title: const Text('从规划创建运行草稿'),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '选择一个角色，承接它的名称和稳定标识。'
                  '新草稿保留项目说明和原始需求文字，从无房间、单进程、回环 TCP 起步。'
                  '身份材料在运行时提供。随后可在画板增加服务、模块或连线。',
                ),
                const SizedBox(height: 12),
                Text(
                  '原规划会完整导出。'
                  '原有 ${source.requirements.nodes.length} 项结构化需求、'
                  '${source.selections.length} 项选择以及原状态、通信与部署仍在原规划中。',
                ),
                const SizedBox(height: 16),
                DropdownButton<String>(
                  isExpanded: true,
                  value: roleId,
                  hint: const Text('选择要承接的角色'),
                  onChanged: (value) => setState(() => roleId = value),
                  items: [
                    for (final role in roles)
                      DropdownMenuItem(
                        value: role.id,
                        child: Text(
                          '${role.name} · ${role.id}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: roleId == null
                ? null
                : () => Navigator.pop(dialogContext, roleId),
            child: const Text('导出原规划并创建'),
          ),
        ],
      ),
    ),
  );
}
