import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 将单节点或多选的整体边框吸附到相邻节点，结果仍是一个共用位移。
class BoardDragSnap {
  const BoardDragSnap(this.bounds, this.targets);

  final Rect bounds;
  final List<Rect> targets;

  ({Offset delta, List<Rect> guides}) resolve(
    Offset delta, {
    required Offset minDelta,
    required Offset maxDelta,
    required double scale,
  }) {
    final moved = bounds.shift(delta);
    final tolerance = 6 / scale;
    final reach = 48 / scale;
    final horizontal = _nearest(
      moved,
      tolerance,
      reach,
      minDelta.dx - delta.dx,
      maxDelta.dx - delta.dx,
    );
    final vertical = _nearest(
      _transpose(moved),
      tolerance,
      reach,
      minDelta.dy - delta.dy,
      maxDelta.dy - delta.dy,
      transpose: true,
    );
    final correction = Offset(horizontal?.delta ?? 0, vertical?.delta ?? 0);
    final aligned = moved.shift(correction);
    return (
      delta: delta + correction,
      guides: [
        if (horizontal case final hit?) _guide(aligned, hit),
        if (vertical case final hit?)
          _transpose(_guide(_transpose(aligned), hit)),
      ],
    );
  }

  ({double delta, double axis, Rect target})? _nearest(
    Rect moved,
    double tolerance,
    double reach,
    double minCorrection,
    double maxCorrection, {
    bool transpose = false,
  }) {
    ({double delta, double axis, Rect target})? best;
    var distance = tolerance;
    for (final target in targets) {
      final rect = transpose ? _transpose(target) : target;
      if (rect.bottom < moved.top - reach || rect.top > moved.bottom + reach) {
        continue;
      }
      for (final (from, to) in [
        (moved.left, rect.left),
        (moved.right, rect.right),
        (moved.left, rect.right),
        (moved.right, rect.left),
        (moved.center.dx, rect.center.dx),
      ]) {
        final correction = to - from;
        if (correction < minCorrection || correction > maxCorrection) continue;
        final next = correction.abs();
        if (next > distance || (next == distance && best != null)) continue;
        distance = next;
        best = (delta: correction, axis: to, target: rect);
      }
    }
    return best;
  }

  static Rect _transpose(Rect rect) =>
      Rect.fromLTRB(rect.top, rect.left, rect.bottom, rect.right);

  static Rect _guide(
    Rect moved,
    ({double delta, double axis, Rect target}) hit,
  ) => Rect.fromLTRB(
    hit.axis,
    math.min(moved.top, hit.target.top),
    hit.axis,
    math.max(moved.bottom, hit.target.bottom),
  );
}

/// 在视口中绘制对齐线，不参与节点布局或命中。
class BoardDragSnapPainter extends CustomPainter {
  BoardDragSnapPainter(this.guides, this.transform, this.color)
    : super(repaint: transform);

  final List<Rect> guides;
  final TransformationController transform;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final pen = Paint()
      ..color = color
      ..strokeWidth = 1.4;
    for (final guide in guides) {
      canvas.drawLine(
        MatrixUtils.transformPoint(transform.value, guide.topLeft),
        MatrixUtils.transformPoint(transform.value, guide.bottomRight),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(covariant BoardDragSnapPainter oldDelegate) =>
      guides != oldDelegate.guides ||
      transform != oldDelegate.transform ||
      color != oldDelegate.color;
}
