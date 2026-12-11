import 'package:flutter/material.dart';

import 'workflow.dart';
import 'workbench_appearance.dart';

/// 同一任务阶段内按需打开编辑器；不复制模型、准入或生成判断。
///
/// [selectedDetailId] 用于从诊断直接定位。切换详情只切换展示，已保存的
/// 蓝图仍由外层持有；[detailBuilder] 复用既有编辑器及回调。
class WorkflowDetailSections extends StatefulWidget {
  final WorkflowStep stage;
  final String? selectedDetailId;
  final ValueChanged<String> onDetailSelected;
  final Widget Function(WorkflowStep detail) detailBuilder;

  const WorkflowDetailSections({
    super.key,
    required this.stage,
    this.selectedDetailId,
    required this.onDetailSelected,
    required this.detailBuilder,
  });

  @override
  State<WorkflowDetailSections> createState() => _WorkflowDetailSectionsState();
}

class _WorkflowDetailSectionsState extends State<WorkflowDetailSections> {
  String? _selectedId;

  @override
  void initState() {
    super.initState();
    _selectInitial();
  }

  @override
  void didUpdateWidget(WorkflowDetailSections oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stage.id != widget.stage.id ||
        oldWidget.selectedDetailId != widget.selectedDetailId) {
      _selectInitial();
    }
  }

  void _selectInitial() {
    final ids = widget.stage.detailIds;
    _selectedId = ids.contains(widget.selectedDetailId)
        ? widget.selectedDetailId
        : ids.firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selectedId == null
        ? null
        : workflowDetailOrNull(_selectedId!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.stage.guidance, style: const TextStyle(height: 1.5)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final id in widget.stage.detailIds)
              if (workflowDetailOrNull(id) case final detail?)
                ChoiceChip(
                  key: ValueKey('workflow-detail-$id'),
                  label: Text(detail.title),
                  tooltip: detail.purpose,
                  selected: id == _selectedId,
                  onSelected: (_) {
                    setState(() => _selectedId = id);
                    widget.onDetailSelected(id);
                  },
                ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          '按需打开详情；未涉及的功能无需逐项填写。修改保存在同一份设计中。',
          style: TextStyle(
            fontSize: 12,
            color: context.workbenchColors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 24),
        if (selected != null)
          KeyedSubtree(
            key: ValueKey('workflow-editor-${selected.id}'),
            child: widget.detailBuilder(selected),
          ),
      ],
    );
  }
}
