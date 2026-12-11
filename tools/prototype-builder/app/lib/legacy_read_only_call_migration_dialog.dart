import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

Future<LegacyReadOnlyCallMigrationPreview?> showLegacyReadOnlyCallMigration(
  BuildContext context,
  BlueprintDocument base,
  ServiceCallLink call,
) {
  const migration = LegacyReadOnlyCallMigration();
  final contracts = migration.contractsFor(base, call);
  LegacyReadOnlyCallMigrationPreview? preview;
  String? error;
  return showDialog<LegacyReadOnlyCallMigrationPreview>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('迁移到类型化请求端口'),
        content: SizedBox(
          width: 490,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${call.source} → ${call.target} · ${call.operations.single}',
                ),
                const SizedBox(height: 12),
                if (contracts.isEmpty)
                  const Text('请先在画板声明同名只读操作契约，填写请求和响应字段。')
                else
                  DropdownButtonFormField<String>(
                    key: const ValueKey('board-call-migration-contract'),
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: '操作契约'),
                    items: [
                      for (final contract in contracts)
                        DropdownMenuItem(
                          value: contract.id,
                          child: Text('${contract.id} · v${contract.version}'),
                        ),
                    ],
                    onChanged: (id) {
                      if (id == null) return;
                      setState(() {
                        preview = null;
                        error = null;
                        try {
                          preview = migration.preview(
                            base,
                            linkId: call.id,
                            contractId: id,
                          );
                        } on FormatException catch (failure) {
                          error = failure.message;
                        }
                      });
                    },
                  ),
                if (error case final message?) ...[
                  const SizedBox(height: 12),
                  Text(
                    message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                if (preview case final proposal?) ...[
                  const SizedBox(height: 12),
                  Text(
                    '${proposal.sourcePort.id} → ${proposal.targetPort.id}',
                    key: const ValueKey('board-call-migration-ports'),
                  ),
                  if (proposal.call.brokerRef case final broker?)
                    Text('保留关系 ${proposal.call.id}、Kafka 节点 $broker 和入口剩余期限。')
                  else if (proposal.call.direct case final route?) ...[
                    Text('保留关系 ${proposal.call.id}、${_transport(route)} ${route.path}、端口 ${route.port} 和 ${route.timeoutMillis} 毫秒期限。'),
                    if (route.transport.encrypted)
                      Text('监听 ${route.listenAddress}，目标 ${route.destination}。'),
                    if (route.outboundAlias case final alias?) Text('出站材料 $alias'),
                    if (route.inboundAlias case final alias?) Text('入站材料 $alias'),
                  ]
                  else
                    Text('保留关系 ${proposal.call.id}、同进程异步调用及入口剩余期限。'),
                  if (proposal.call.discoverTarget)
                    const Text('继续按两端既有 Nacos 发现设置选路。'),
                  if (proposal.call.retryReadOnly)
                    const Text('保留调用职责的只读安全重试预算。'),
                  if (proposal.call.returnsDirectly)
                    const Text(ServiceCallLink.returnDirectlyDescription),
                  const Text('重新生成后，Java 调用者和处理器需使用所选类型化契约。'),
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
            key: const ValueKey('board-confirm-call-migration'),
            onPressed: preview == null
                ? null
                : () => Navigator.pop(context, preview),
            child: const Text('确认迁移'),
          ),
        ],
      ),
    ),
  );
}

String _transport(ServiceDirectRoute route) => switch (route.transport) {
  ServiceCallTransport.grpc => 'gRPC h2c',
  ServiceCallTransport.grpcTls => 'gRPC TLS',
  ServiceCallTransport.https => 'HTTPS',
  _ => 'HTTP',
};

Future<bool> confirmLegacyStateCallMigration(
  BuildContext context,
  LegacyStateCallMigrationPreview preview,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('迁移提交与原结果查询'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('保持原进程、可信主体、剩余期限和状态域 ${preview.domainRef}。'),
              for (final change in preview.changes) ...[
                Text('${change.original.name} · ${change.original.id}'),
                if (change.original.brokerRef case final broker?) ...[
                  Text('${change.sourceProcess} → ${change.targetProcess} · Kafka $broker'),
                  const Text('提交沿用权威租约选路，查询沿用调用方的只读收据材料。'),
                ],
                for (final entry in change.calls.entries)
                  ListTile(
                    title: Text('${entry.key.label} · ${entry.value.id}'),
                    subtitle: Text(
                      '${entry.value.portLink!.sourcePortRef} → ${entry.value.portLink!.targetPortRef}\n'
                      '${entry.value.operationContract!.id} · v${entry.value.operationContract!.version}',
                    ),
                  ),
              ],
              const Text('提交沿用原关系标识。查询使用新端口和关系。重新生成后，分别通过生成的操作契约提交和查询，继续使用原幂等键、版本和业务规则。'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('board-confirm-state-call-migration'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认迁移'),
          ),
        ],
      ),
    ) ??
    false;
