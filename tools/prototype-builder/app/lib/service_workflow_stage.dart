import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'service_configuration_editor.dart';
import 'service_design_editor.dart';
import 'workflow.dart';

/// 显式服务设计的阶段展示；编辑与诊断仍由同一个类型化编辑器及共享用例负责。
/// 旧目录用于按需审查已有设计，不能替代职责能力的实际装配。
class ServiceWorkflowStage extends StatefulWidget {
  final WorkflowStep stage;
  final String? selectedDetailId;
  final String? selectedServiceId;
  final Key? userDataRepairKey;
  final Diagnostic? configurationIssue;
  final int configurationNavigationRequest;
  final BlueprintDocument blueprint;
  final ValueChanged<BlueprintDocument> onChanged;
  final ValueChanged<String> onServiceSelected;
  final ValueChanged<String> onOpenStep;
  final Widget Function(WorkflowStep) advancedDetailBuilder;

  const ServiceWorkflowStage({
    super.key,
    required this.stage,
    this.selectedDetailId,
    this.selectedServiceId,
    this.userDataRepairKey,
    this.configurationIssue,
    this.configurationNavigationRequest = 0,
    required this.blueprint,
    required this.onChanged,
    required this.onServiceSelected,
    required this.onOpenStep,
    required this.advancedDetailBuilder,
  });

  @override
  State<ServiceWorkflowStage> createState() => _ServiceWorkflowStageState();
}

class _ServiceWorkflowStageState extends State<ServiceWorkflowStage> {
  bool _advancedOpen = false;
  String? _advancedId;

  @override
  void initState() {
    super.initState();
    _locateDetail();
  }

  @override
  void didUpdateWidget(covariant ServiceWorkflowStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stage.id != widget.stage.id ||
        oldWidget.selectedDetailId != widget.selectedDetailId) {
      _locateDetail();
    }
  }

  void _locateDetail() {
    final selected = widget.selectedDetailId;
    final primary =
        selected == widget.stage.id ||
        (widget.stage.id == 'capabilities' && selected == 'endpoints');
    _advancedOpen = !primary && widget.stage.detailIds.contains(selected);
    _advancedId = _advancedOpen ? selected : null;
  }

  @override
  Widget build(BuildContext context) {
    final diagnostics = ServiceAssemblyPlan.resolve(
      widget.blueprint,
    ).diagnostics;
    final detail = workflowDetailOrNull(
      _advancedId ?? widget.stage.detailIds.first,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(switch (widget.stage.id) {
          'roles' => '建立服务、命名并确定运行位置。在这里审查数据由谁负责，下一步分配能力与连接。',
          'capabilities' => '为已有服务逐项分配功能，并完成数据、监听和进程配置。修改会保留仍然有效的输入。',
          _ => '审查所选能力的目录默认值；只为需要改变的参数添加覆盖。来源和高级策略按需展开。',
        }, style: const TextStyle(height: 1.5)),
        const SizedBox(height: 16),
        if (widget.stage.id == 'configuration')
          ServiceConfigurationEditor(
            key: ValueKey(
              'configuration-navigation:${widget.configurationNavigationRequest}',
            ),
            focusedIssue: widget.configurationIssue,
            blueprint: widget.blueprint,
            onChanged: widget.onChanged,
          )
        else
          ServiceDesignEditor(
            blueprint: widget.blueprint,
            onChanged: widget.onChanged,
            section: widget.stage.id == 'roles'
                ? ServiceEditorSection.responsibilities
                : ServiceEditorSection.capabilities,
            selectedServiceId: widget.selectedServiceId,
            userDataRepairKey: widget.userDataRepairKey,
            onServiceSelected: widget.onServiceSelected,
            onOpenResponsibilities: () => widget.onOpenStep('roles'),
            onOpenCapabilities: () => widget.onOpenStep('capabilities'),
          ),
        if (diagnostics.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('当前装配还有 ${diagnostics.length} 项诊断；选项已保存不表示运行接线完成。'),
          TextButton.icon(
            key: const ValueKey('service-workflow-open-review'),
            onPressed: () => widget.onOpenStep('review'),
            icon: const Icon(Icons.rule_folder_outlined),
            label: const Text('查看完整装配审查'),
          ),
        ],
        const Divider(height: 32),
        TextButton.icon(
          key: ValueKey('service-workflow-advanced:${widget.stage.id}'),
          onPressed: () => setState(() => _advancedOpen = !_advancedOpen),
          icon: Icon(_advancedOpen ? Icons.expand_less : Icons.expand_more),
          label: const Text('高级目录与导入审查'),
        ),
        if (_advancedOpen) ...[
          const Text(
            '这里可审查已有数据归属、来源和导入细项。目录选择只记录设计决定；'
            '没有被本次职责装配接入的字段会阻断生成。普通能力与连接请在上方编辑。',
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final id in widget.stage.detailIds)
                if (workflowDetailOrNull(id) case final item?)
                  ChoiceChip(
                    key: ValueKey('service-advanced-detail:$id'),
                    label: Text(item.title),
                    selected: item.id == detail?.id,
                    onSelected: (_) => setState(() => _advancedId = id),
                  ),
            ],
          ),
          const SizedBox(height: 20),
          if (detail != null)
            KeyedSubtree(
              key: ValueKey('service-advanced-editor:${detail.id}'),
              child: widget.advancedDetailBuilder(detail),
            ),
        ],
      ],
    );
  }
}
