import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'generation_outcome.dart';

/// 只把同一份设计的写入报告与计划对照。历史摘要不含逐文件证据。
class ServiceDeliveryPanel extends StatefulWidget {
  final ServiceAssemblyPlan assembly;
  final BlueprintDocument blueprint;
  final GenerationOutcome? outcome;
  final bool reviewed;

  const ServiceDeliveryPanel({
    super.key,
    required this.assembly,
    required this.blueprint,
    required this.reviewed,
    this.outcome,
  });

  @override
  State<ServiceDeliveryPanel> createState() => _ServiceDeliveryPanelState();
}

class _ServiceDeliveryPanelState extends State<ServiceDeliveryPanel> {
  String filter = '';
  bool open = false;

  @override
  Widget build(BuildContext context) {
    final plan = widget.assembly;
    return Material(
      color: Colors.transparent,
      child: ExpansionTile(
        key: const ValueKey('review-service-delivery'),
        title: Text('能力与生成文件 · ${plan.deliveries.length} 项绑定'),
        onExpansionChanged: (expanded) => setState(() {
          open = expanded;
          if (!open) filter = '';
        }),
        children: [if (open) ..._contents(plan)],
      ),
    );
  }

  List<Widget> _contents(ServiceAssemblyPlan plan) {
    final outcome = widget.outcome;
    final files =
        outcome != null &&
            !outcome.planOnly &&
            outcome.matches(widget.blueprint)
        ? {...outcome.created, ...outcome.updated, ...outcome.unchanged}
        : null;
    final matches = plan.deliveries
        .where((item) => item.matchesSearch(filter))
        .toList();
    return [
      TextField(
        key: const ValueKey('delivery-search'),
        decoration: const InputDecoration(
          hintText: '查找对象、模块、参数或文件',
          prefixIcon: Icon(Icons.search),
        ),
        onChanged: (value) =>
            setState(() => filter = value.trim().toLowerCase()),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(
          '${widget.reviewed ? "来源已确认" : "待核对来源"} · ${files == null ? "显示计划文件" : "已对照本次会话的写入报告"} · 运行待验证',
        ),
      ),
      if (matches.isEmpty) const Text('没有匹配的能力或文件'),
      for (final item in matches)
        ExpansionTile(
          key: ValueKey('delivery:${item.binding.contractRef}'),
          title: Text(item.target),
          subtitle: Text(item.binding.moduleId ?? item.binding.providerId),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(
              [
                for (final id in item.services)
                  '${plan.processFor(id) ?? "本地进程"} / $id',
                '提供方  ${item.binding.providerId}',
                '契约  ${item.binding.contractRef}',
                '装配报告  reports/service-assembly.json',
                for (final path in item.binding.generatedFiles)
                  '${files == null
                      ? "计划"
                      : files.contains(path)
                      ? "已写入或保留"
                      : "回执未列出"}  $path',
                for (final ref in item.binding.verificationRefs) '验证参考  $ref',
              ].join('\n'),
            ),
            if (item.configuration.isNotEmpty)
              ExpansionTile(
                title: Text('有效配置与来源 · ${item.configuration.length} 项'),
                children: [
                  const SelectableText(
                    'src/main/resources/service-runtime.properties',
                  ),
                  for (final entry in item.configuration.entries)
                    ListTile(
                      title: SelectableText(
                        '${entry.key} = ${entry.value.value} ${entry.value.parameter.unit ?? ""}'
                            .trim(),
                      ),
                      subtitle: SelectableText(
                        entry.value.sourceChain.isEmpty
                            ? entry.value.source
                            : entry.value.sourceChain.join(' → '),
                      ),
                    ),
                ],
              ),
          ],
        ),
    ];
  }
}

/// 审查和写入预览使用同一组绑定字段。只匹配配置名，不读取配置值。
extension ServiceDeliverySearch on ServiceDelivery {
  Iterable<String> get relatedFiles sync* {
    yield* binding.generatedFiles;
    yield 'reports/service-assembly.json';
    if (configuration.isNotEmpty) {
      yield 'src/main/resources/service-runtime.properties';
    }
  }

  bool matchesSearch(String normalizedFilter, {bool includeFiles = true}) =>
      normalizedFilter.isEmpty ||
      [
        target,
        ...services,
        binding.contractRef,
        binding.providerId,
        ?binding.moduleId,
        if (includeFiles) ...relatedFiles,
        ...configuration.keys,
      ].any((field) => field.toLowerCase().contains(normalizedFilter));
}
