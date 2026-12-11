import 'package:flutter/material.dart';

/// 固定切片的显式入口；外部秘密不进入蓝图。
class RpcQueryEditor extends StatelessWidget {
  /// 添加需求回调，不替换已有业务设计。
  final VoidCallback onApply;
  const RpcQueryEditor({super.key, required this.onApply});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('跨服务只读查询', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        const Text(
          '生成 Kafka 查询服务与 Java 客户端，在两个进程间验证文本回显。需要外部认证 Kafka 和安全材料，请在独立空白工程中使用。',
        ),
        const Text(
          '请求期限在“配置与策略”中调整，可查看最终值和来源。默认不自动重试，可显式选择有界安全查询重试；超时不代表服务端未执行。当前只支持静态路由和只读调用。',
        ),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: onApply, child: const Text('添加 RPC 查询需求')),
      ],
    ),
  );
}
