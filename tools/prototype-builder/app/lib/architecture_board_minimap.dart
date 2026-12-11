import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';

/// 在小地图与画板之间转换坐标，导航只移动现有视口。
class ArchitectureBoardMinimap extends StatefulWidget {
  final Rect bounds;
  final Map<String, Rect> nodes;
  final String? selectedNode;
  final Size viewport;
  final TransformationController transform;
  final ValueChanged<Offset> onCenter;

  const ArchitectureBoardMinimap({
    super.key,
    required this.bounds,
    required this.nodes,
    required this.selectedNode,
    required this.viewport,
    required this.transform,
    required this.onCenter,
  });

  @override
  State<ArchitectureBoardMinimap> createState() =>
      _ArchitectureBoardMinimapState();
}

class _ArchitectureBoardMinimapState extends State<ArchitectureBoardMinimap> {
  final _focus = FocusNode(debugLabel: 'architecture minimap');
  bool _focused = false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _step(Offset direction) {
    final center = widget.transform.toScene(
      widget.viewport.center(Offset.zero),
    );
    final scale = widget.transform.value.getMaxScaleOnAxis();
    final step =
        Offset(widget.viewport.width, widget.viewport.height) / (4 * scale);
    widget.onCenter(
      center + Offset(step.dx * direction.dx, step.dy * direction.dy),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final size = Size(
      math.min(172, widget.viewport.width - 24),
      math.min(112, (widget.viewport.height - 24) / 2),
    );
    final projection = _MinimapProjection(widget.bounds.inflate(32), size);
    void navigate(Offset local) => widget.onCenter(projection.toScene(local));
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _step(const Offset(-1, 0)),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _step(const Offset(1, 0)),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _step(const Offset(0, -1)),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _step(const Offset(0, 1)),
      },
      child: Focus(
        focusNode: _focus,
        onFocusChange: (focused) => setState(() => _focused = focused),
        child: Semantics(
          label: '画板小地图',
          hint: '点击定位，聚焦后使用方向键移动视口',
          customSemanticsActions: {
            const CustomSemanticsAction(label: '向左移动视口'): () =>
                _step(const Offset(-1, 0)),
            const CustomSemanticsAction(label: '向右移动视口'): () =>
                _step(const Offset(1, 0)),
            const CustomSemanticsAction(label: '向上移动视口'): () =>
                _step(const Offset(0, -1)),
            const CustomSemanticsAction(label: '向下移动视口'): () =>
                _step(const Offset(0, 1)),
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              excludeFromSemantics: true,
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) {
                _focus.requestFocus();
                navigate(details.localPosition);
              },
              onPanStart: (details) {
                _focus.requestFocus();
                navigate(details.localPosition);
              },
              onPanUpdate: (details) => navigate(details.localPosition),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHigh,
                  border: Border.all(
                    color: _focused ? colors.primary : colors.outline,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SizedBox.fromSize(
                  key: const ValueKey('board-minimap-surface'),
                  size: size,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      RepaintBoundary(
                        child: CustomPaint(
                          painter: _MinimapNodes(
                            projection,
                            widget.nodes,
                            widget.selectedNode,
                            colors,
                          ),
                        ),
                      ),
                      RepaintBoundary(
                        child: CustomPaint(
                          painter: _MinimapViewport(
                            projection,
                            widget.viewport,
                            widget.transform,
                            colors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MinimapProjection {
  final Rect bounds;
  final Rect content;
  final double scale;

  factory _MinimapProjection(Rect bounds, Size size) {
    final scale = math.min(
      (size.width - 16) / bounds.width,
      (size.height - 16) / bounds.height,
    );
    final content = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: bounds.width * scale,
      height: bounds.height * scale,
    );
    return _MinimapProjection._(bounds, content, scale);
  }

  const _MinimapProjection._(this.bounds, this.content, this.scale);

  Offset toScene(Offset point) =>
      bounds.topLeft + (clamp(point) - content.topLeft) / scale;
  Offset clamp(Offset point) => Offset(
    point.dx.clamp(content.left, content.right),
    point.dy.clamp(content.top, content.bottom),
  );

  Offset toMap(Offset point) =>
      content.topLeft + (point - bounds.topLeft) * scale;
  Rect mapRect(Rect rect) =>
      Rect.fromPoints(toMap(rect.topLeft), toMap(rect.bottomRight));
}

class _MinimapNodes extends CustomPainter {
  final _MinimapProjection projection;
  final Map<String, Rect> nodes;
  final String? selected;
  final ColorScheme colors;

  const _MinimapNodes(this.projection, this.nodes, this.selected, this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = colors.outline;
    for (final entry in nodes.entries) {
      if (entry.key != selected) _draw(canvas, entry.value, paint);
    }
    if (nodes[selected] case final rect?) {
      _draw(canvas, rect, paint..color = colors.onSurface);
    }
  }

  void _draw(Canvas canvas, Rect node, Paint paint) {
    final rect = projection.mapRect(node);
    canvas.drawRect(
      Rect.fromCenter(
        center: rect.center,
        width: math.max(2, rect.width),
        height: math.max(2, rect.height),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _MinimapNodes old) =>
      old.projection.bounds != projection.bounds ||
      old.projection.content != projection.content ||
      !identical(old.nodes, nodes) ||
      old.selected != selected ||
      old.colors != colors;
}

class _MinimapViewport extends CustomPainter {
  final _MinimapProjection projection;
  final Size viewport;
  final TransformationController transform;
  final Color color;

  _MinimapViewport(this.projection, this.viewport, this.transform, this.color)
    : super(repaint: transform);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = projection.mapRect(
      Rect.fromPoints(
        transform.toScene(Offset.zero),
        transform.toScene(Offset(viewport.width, viewport.height)),
      ),
    );
    final visible = rect.intersect(projection.content);
    final paint = Paint()..color = color;
    if (visible.isEmpty) {
      canvas.drawCircle(projection.clamp(rect.center), 3, paint);
      return;
    }
    canvas.drawRect(visible, paint..color = color.withValues(alpha: 0.15));
    canvas.drawRect(
      visible,
      paint
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant _MinimapViewport old) =>
      old.projection.bounds != projection.bounds ||
      old.projection.content != projection.content ||
      old.viewport != viewport ||
      old.color != color ||
      old.transform != transform;
}
