import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// 面板宽度属于工作台视图。父级负责可用空间和用户偏好，窗口缩窄不覆盖偏好。
class WorkbenchPanelDivider extends StatefulWidget {
  final String label;
  final double width;
  final bool left;
  final ValueChanged<double> onResize;
  final VoidCallback onReset;

  const WorkbenchPanelDivider({
    super.key,
    required this.label,
    required this.width,
    this.left = false,
    required this.onResize,
    required this.onReset,
  });

  @override
  State<WorkbenchPanelDivider> createState() => _PanelDividerState();
}

class _PanelDividerState extends State<WorkbenchPanelDivider> {
  bool active = false;
  double? origin;

  void _highlight(bool value) {
    if (mounted && active != value) setState(() => active = value);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: '${widget.label}宽度，${widget.width.round()} 像素',
      onIncrease: () => widget.onResize(widget.width + 24),
      onDecrease: () => widget.onResize(widget.width - 24),
      child: Tooltip(
        message: '拖动调整${widget.label}宽度，双击恢复默认宽度',
        waitDuration: const Duration(milliseconds: 550),
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeColumn,
          onEnter: (_) => _highlight(true),
          onExit: (_) => _highlight(false),
          child: GestureDetector(
            dragStartBehavior: DragStartBehavior.down,
            behavior: HitTestBehavior.opaque,
            onDoubleTap: widget.onReset,
            onHorizontalDragStart: (event) {
              origin =
                  event.globalPosition.dx -
                  (widget.left ? 1 : -1) * widget.width;
            },
            onHorizontalDragUpdate: (event) {
              final start = origin;
              if (start != null) {
                widget.onResize(
                  (event.globalPosition.dx - start) * (widget.left ? 1 : -1),
                );
              }
            },
            child: SizedBox(
              width: 12,
              height: double.infinity,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  VerticalDivider(
                    width: 1,
                    thickness: active ? 2 : 1,
                    color: active ? colors.primary : colors.outlineVariant,
                  ),
                  Container(
                    width: active ? 6 : 4,
                    height: 44,
                    decoration: BoxDecoration(
                      color: active ? colors.primary : colors.outline,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 右栏收起后保留一个可发现的边缘入口，未应用的编辑以标记提示。
class WorkbenchPanelTab extends StatelessWidget {
  final String label;
  final bool pending;
  final VoidCallback onPressed;
  const WorkbenchPanelTab({
    super.key,
    required this.label,
    required this.onPressed,
    this.pending = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: '展开$label${pending ? "（有未应用的输入）" : ""}',
      child: Material(
        color: pending
            ? theme.colorScheme.secondaryContainer
            : theme.colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.horizontal(
            left: Radius.circular(10),
          ),
          side: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 36,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Badge(
                    isLabelVisible: pending,
                    child: const Icon(Icons.chevron_left, size: 19),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    label.split('').join('\n'),
                    semanticsLabel: label,
                    style: theme.textTheme.labelMedium,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
