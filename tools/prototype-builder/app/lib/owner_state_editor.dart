import 'package:flutter/material.dart';

/// 两个明确组合入口；不把账号/房间自动切换为分布式状态。
class OwnerStateEditor extends StatelessWidget {
  final ValueChanged<bool> onApply;
  const OwnerStateEditor({super.key, required this.onApply});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('有主资源状态', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        const Text(
          '在独立工程中生成资源所有者定向调用、接收校验与 PostgreSQL 事务 fencing。需要外部认证 Kafka、PostgreSQL；Nacos 组合还需要认证发现服务。',
        ),
        const Text('写命令在提交后回执，不自动重试；超时结果未知。资源交接需显式接管，不包含账号/房间迁移或自动高可用。'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            OutlinedButton(
              onPressed: () => onApply(false),
              child: const Text('添加静态精确路由原型'),
            ),
            OutlinedButton(
              onPressed: () => onApply(true),
              child: const Text('添加 Nacos 精确发现原型'),
            ),
          ],
        ),
      ],
    ),
  );
}
