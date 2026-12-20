part of 'architecture_board_scene.dart';

/// 同一逻辑关系的两段 Kafka 曲线和聚合线共享高亮。
bool _nearby(BoardEdge edge, Set<String> adjacent) =>
    adjacent.contains(edge.dependency ? edge.visualId : edge.id) ||
    edge.members.any((member) => adjacent.contains(member.id));

class _Stroke {
  final BoardEdge edge;
  final Offset start;
  final Offset control;
  final Offset end;
  final double lane;
  _Stroke(this.edge, this.start, this.control, this.end, this.lane);

  late final Path path = Path()
    ..moveTo(start.dx, start.dy)
    ..quadraticBezierTo(control.dx, control.dy, end.dx, end.dy);
  late final PathMetric? metric = path.computeMetrics().firstOrNull;
  late final Rect bounds = path.getBounds();
  late final Offset labelAnchor = _pointAt(0.5);
  Offset get label => labelBounds.center;
  Rect get paintBounds =>
      bounds.expandToInclude(Rect.fromPoints(labelAnchor, label));
  late final double heading = math.atan2(end.dy - start.dy, end.dx - start.dx);
  late Rect labelBounds = defaultLabelBounds;
  late final Rect defaultLabelBounds = Rect.fromCenter(
    center: labelAnchor,
    width: 108,
    height: 42,
  );
  late final Path dashed = _dashes();
  late final Float32List overviewDashes = _overviewDashes();
  late final Path distantDashes = _dashes(minimumStep: 80);
  late final Path responseArrow = _responseArrow();
  late final List<Offset> _segments = _hitSegments();

  Offset _pointAt(double t) {
    final u = 1 - t;
    return start * (u * u) + control * (2 * u * t) + end * (t * t);
  }

  List<Offset> _hitSegments() {
    // 误差只取决于曲率。长直线仍只有一段，点击中间也能命中。
    final error = (start - control * 2 + end).distance / 4;
    final count = math.sqrt(error / 0.75).ceil().clamp(1, 256);
    return [for (var i = 0; i <= count; i++) _pointAt(i / count)];
  }

  double distanceSquared(Offset point) {
    var distance = double.infinity;
    for (var index = 1; index < _segments.length; index++) {
      final from = _segments[index - 1];
      final delta = _segments[index] - from;
      final relative = point - from;
      final length = delta.distanceSquared;
      final t = length == 0
          ? 0.0
          : ((relative.dx * delta.dx + relative.dy * delta.dy) / length).clamp(
              0.0,
              1.0,
            );
      distance = math.min(distance, (relative - delta * t).distanceSquared);
    }
    return distance;
  }

  double _dashStep(PathMetric line) {
    final base = edge.kind == BoardRelationshipKind.access ? 8.0 : 17.0;
    return math.max(base, line.length / 512);
  }

  // 概览将每段短虚线的两个端点一次提交，避免缩放时反复光栅化数百条子路径。
  // 起止位置仍沿原曲线取样，选中高亮、近景和命中检测继续使用精细几何。
  Float32List _overviewDashes() {
    final line = metric!;
    final step = math.max(24.0, _dashStep(line));
    final count = (line.length / step).ceil();
    final points = Float32List(count * 4);
    for (var i = 0; i < count; i++) {
      final at = i * step;
      final a = line.getTangentForOffset(at)!.position;
      final b = line
          .getTangentForOffset(math.min(at + step * .48, line.length))!
          .position;
      points[i * 4] = a.dx;
      points[i * 4 + 1] = a.dy;
      points[i * 4 + 2] = b.dx;
      points[i * 4 + 3] = b.dy;
    }
    return points;
  }

  /// 长连线可能只穿过视口一角。跳过完全在外侧的首尾虚线段，跨边界的
  /// 线段整段保留，实际裁剪仍由画布完成。只创建视图，不复制原始端点。
  Float32List visibleDashes(Rect clip) {
    final points = overviewDashes;
    bool outside(int i) {
      final x = points[i];
      final y = points[i + 1];
      final endX = points[i + 2];
      final endY = points[i + 3];
      return x < clip.left && endX < clip.left ||
          x > clip.right && endX > clip.right ||
          y < clip.top && endY < clip.top ||
          y > clip.bottom && endY > clip.bottom;
    }

    var start = 0;
    var end = points.length;
    while (start < end && outside(start)) {
      start += 4;
    }
    while (start < end && outside(end - 4)) {
      end -= 4;
    }
    return start == 0 && end == points.length
        ? points
        : Float32List.sublistView(points, start, end);
  }

  Path _dashes({double minimumStep = 0}) {
    final path = Path();
    final line = metric;
    if (line == null) return path;
    // 两个相邻端口之间也要能看出虚线，较短的关系尽量保留三段。
    final step = math.max(
      math.min(minimumStep, line.length / 3),
      _dashStep(line),
    );
    for (var at = 0.0; at < line.length; at += step) {
      path.addPath(
        line.extractPath(at, math.min(at + step * 0.48, line.length)),
        Offset.zero,
      );
    }
    return path;
  }

  Path _responseArrow() {
    final arrow = Path();
    final tail = metric?.getTangentForOffset(0);
    if (tail == null) return arrow;
    final forward = tail.position + tail.vector * 7;
    final side = Offset(-tail.vector.dy, tail.vector.dx) * 3;
    return arrow
      ..moveTo(forward.dx + side.dx, forward.dy + side.dy)
      ..lineTo(tail.position.dx, tail.position.dy)
      ..lineTo(forward.dx - side.dx, forward.dy - side.dy);
  }
}

List<_Stroke> _strokes(
  BoardGraph graph,
  Map<String, Rect> rects,
  Map<String, double> offsets, {
  String? relation,
}) {
  final groups = <(String, String), List<BoardEdge>>{};
  for (final edge in graph.displayEdgesFor(relation)) {
    final key = edge.source.compareTo(edge.target) < 0
        ? (edge.source, edge.target)
        : (edge.target, edge.source);
    (groups[key] ??= []).add(edge);
  }
  final strokes = [
    for (final entry in groups.entries)
      for (final (index, edge) in entry.value.indexed)
        _drawStroke(
          edge,
          rects[edge.source]!,
          rects[edge.target]!,
          (index - (entry.value.length - 1) / 2) *
              118 *
              (edge.source == entry.key.$1 ? 1 : -1),
          graph,
          offsets,
        ),
  ];
  _placeStrokeLabels(strokes, rects.values);
  return strokes;
}

double? _visiblePortY(
  BoardGraph graph,
  Rect rect,
  String id,
  Map<String, double> offsets,
) {
  final node = graph.nodeForTarget(id);
  final row = graph.portRows[id];
  if (node == null || row == null || !graph.isExpanded(node.id)) return null;
  final height = node.childPanelHeight;
  final local = (row + 0.5) * BoardNode.childHeight - (offsets[node.id] ?? 0);
  if (local < 0 || local >= height) return null;
  return rect.bottom - BoardNode.portFooterHeight - height + local;
}

_Stroke _drawStroke(
  BoardEdge edge,
  Rect source,
  Rect target,
  double lane,
  BoardGraph graph,
  Map<String, double> offsets,
) {
  final from = edge.sourcePortRef;
  final to = edge.targetPortRef;
  final fromShape = BoardSilhouette.of(graph.nodeForTarget(edge.source)!);
  final toShape = BoardSilhouette.of(graph.nodeForTarget(edge.target)!);
  if (from == null && to == null) {
    return _stroke(edge, source, target, lane, fromShape, toShape);
  }
  final aligned = (source.center.dx - target.center.dx).abs() < 32;
  final right = source.center.dx <= target.center.dx;
  Offset anchor(Rect rect, String? id, bool rightSide, BoardSilhouette shape) {
    final x = rightSide ? rect.right : rect.left;
    Offset at(double y) {
      final onEdge = shape.anchor(rect, Offset(x, y), horizontal: true);
      return Offset(onEdge.dx + (rightSide ? 3 : -3), y);
    }

    if (id == null) return at(rect.center.dy);
    final node = graph.nodeForTarget(id)!;
    final row = graph.portRows[id]!;
    final proxyY =
        rect.top +
        32 +
        (rect.height - 64) * (row + 1) / (node.children.length + 1);
    return at(_visiblePortY(graph, rect, id, offsets) ?? proxyY);
  }

  final start = anchor(source, from, aligned || right, fromShape);
  final end = anchor(target, to, aligned || !right, toShape);
  final middle = (start + end) / 2;
  if (aligned) {
    final sideLane = source.center.dy <= target.center.dy ? lane : -lane;
    return _Stroke(
      edge,
      start,
      middle + Offset(88 + sideLane.abs() + sideLane * 0.2, 0),
      end,
      lane,
    );
  }
  return _Stroke(
    edge,
    start,
    middle + Offset(0, right ? lane : -lane),
    end,
    lane,
  );
}

/// 只在标签冲突时尝试附近的槽位。网格限制每次候选所查的局部矩形。
void _placeStrokeLabels(List<_Stroke> strokes, Iterable<Rect> rects) {
  if (strokes.isEmpty) return;
  final occupied = <(int, int), List<Rect>>{};
  Iterable<(int, int)> cells(Rect box) sync* {
    const size = 120;
    for (
      var y = (box.top / size).floor();
      y <= (box.bottom / size).floor();
      y++
    ) {
      for (
        var x = (box.left / size).floor();
        x <= (box.right / size).floor();
        x++
      ) {
        yield (x, y);
      }
    }
  }

  void reserve(Rect box) {
    for (final cell in cells(box)) {
      (occupied[cell] ??= []).add(box);
    }
  }

  for (final rect in rects) {
    reserve(rect.deflate(4));
  }
  const offsets = [
    Offset.zero,
    Offset(0, -48),
    Offset(0, 48),
    Offset(-114, 0),
    Offset(114, 0),
    Offset(0, -96),
    Offset(0, 96),
    Offset(-114, -48),
    Offset(114, -48),
    Offset(-114, 48),
    Offset(114, 48),
  ];
  for (final stroke in strokes) {
    final original = stroke.labelBounds;
    for (final offset in offsets) {
      final candidate = original.shift(offset);
      final taken = cells(
        candidate,
      ).any((cell) => occupied[cell]?.any(candidate.overlaps) ?? false);
      if (taken) continue;
      stroke.labelBounds = candidate;
      break;
    }
    reserve(stroke.labelBounds.inflate(2));
  }
}

_Stroke _stroke(
  BoardEdge edge,
  Rect source,
  Rect target,
  double lane,
  BoardSilhouette fromShape,
  BoardSilhouette toShape,
) {
  final delta = target.center - source.center;
  final direction = delta.distance < 1
      ? const Offset(1, 0)
      : delta / delta.distance;
  double horizontal(Rect rect) => direction.dx.abs() / (rect.width / 2);
  double vertical(Rect rect) => direction.dy.abs() / (rect.height / 2);
  final dx = horizontal(source);
  final dy = vertical(source);
  final targetDx = horizontal(target);
  final targetDy = vertical(target);
  // 出入口与曲线朝同一侧偏移，避免竖直并行线交叉和标签重叠。
  Offset tangent(double x, double y) =>
      x >= y ? Offset(0, direction.dx.sign) : Offset(-direction.dy.sign, 0);
  final travel = lane * 0.45;
  final point = direction / math.max(dx, dy) + tangent(dx, dy) * travel;
  final opposite =
      direction / -math.max(targetDx, targetDy) +
      tangent(targetDx, targetDy) * travel;
  Offset port(Rect node, Offset delta) =>
      node.center +
      Offset(
        delta.dx.clamp(-node.width / 2, node.width / 2),
        delta.dy.clamp(-node.height / 2, node.height / 2),
      );
  final outward = dx >= dy
      ? Offset(direction.dx.sign, 0)
      : Offset(0, direction.dy.sign);
  final start = fromShape.anchor(source, port(source, point)) + outward * 3;
  final targetOutward = targetDx >= targetDy
      ? Offset(direction.dx.sign, 0)
      : Offset(0, direction.dy.sign);
  final end = toShape.anchor(target, port(target, opposite)) - targetOutward * 3;
  final bend = (start + end) / 2 + Offset(-direction.dy, direction.dx) * lane;
  return _Stroke(edge, start, bend, end, lane);
}

Offset _port(Rect rect) => rect.bottomRight - const Offset(24, 19);

class _EdgePainter extends CustomPainter {
  final List<_Stroke> strokes;
  final List<Rect> labelBounds;
  final bool overview;
  final bool distant;
  final Set<String> adjacent;
  final String? selected;
  final ColorScheme colors;
  final (Offset, Offset)? guide;
  final Offset origin;
  final ValueListenable<Rect?>? clipWindow;
  _EdgePainter(
    this.strokes,
    this.selected,
    this.colors,
    this.guide, {
    this.origin = Offset.zero,
    this.overview = false,
    this.distant = false,
    this.adjacent = const {},
    this.clipWindow,
  }) : labelBounds = [for (final stroke in strokes) stroke.labelBounds],
       super(repaint: clipWindow);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(-origin.dx, -origin.dy);
    final clip = clipWindow?.value;
    if (clip != null) {
      canvas.clipRect(clip, doAntiAlias: false);
    }
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final endpoint = Paint();
    final visible = clip?.inflate(16);
    for (var index = 0; index < strokes.length; index++) {
      final stroke = strokes[index];
      if (visible != null && !visible.overlaps(stroke.paintBounds)) continue;
      final edge = stroke.edge;
      final chosen = edge.represents(selected);
      final isSelected = chosen || _nearby(edge, adjacent);
      pen.color = edge.blocked
          ? colors.error
          : isSelected
          ? colors.primary
          : switch (edge.kind) {
              BoardRelationshipKind.request => colors.outline,
              BoardRelationshipKind.message => colors.tertiary,
              BoardRelationshipKind.access => colors.secondary,
            };
      pen.strokeWidth = isSelected
          ? (distant ? 10 : 3.3)
          : edge.members.isNotEmpty
          ? 2.8
          : 2.2;
      final metric = stroke.metric;
      if (metric == null || metric.length == 0) continue;
      final dashed = edge.kind != BoardRelationshipKind.request || edge.draft;
      if (dashed && overview && !isSelected && clipWindow != null) {
        pen.strokeCap = StrokeCap.butt;
        if (clip == null) {
          canvas.drawPath(stroke.distantDashes, pen);
        } else {
          final points = stroke.visibleDashes(visible!);
          if (points.isNotEmpty) {
            canvas.drawRawPoints(PointMode.lines, points, pen);
          }
        }
        pen.strokeCap = StrokeCap.round;
      } else {
        canvas.drawPath(dashed ? stroke.dashed : stroke.path, pen);
      }
      // 极远视图的端口和箭头只占一两个像素，只标出当前选择的方向。
      if (distant && !isSelected) continue;
      endpoint.color = pen.color;
      if (stroke.edge.sourcePortRef != null) {
        canvas.drawCircle(stroke.start, 3.5, endpoint);
      }
      if (stroke.edge.targetPortRef != null) {
        canvas.drawCircle(stroke.end, 3.5, endpoint);
      }
      final tip = metric.getTangentForOffset(metric.length);
      if (tip != null) {
        final length = distant ? 26.0 : 10.0;
        final backwards = tip.position - tip.vector * length;
        final side = Offset(-tip.vector.dy, tip.vector.dx) * (length / 2);
        canvas.drawLine(backwards + side, tip.position, pen);
        canvas.drawLine(backwards - side, tip.position, pen);
      }
      if ((!overview || chosen) && edge.kind == BoardRelationshipKind.request) {
        canvas.drawPath(
          stroke.responseArrow,
          Paint()
            ..color = pen.color.withValues(alpha: 0.58)
            ..strokeWidth = pen.strokeWidth * 0.75
            ..style = PaintingStyle.stroke,
        );
      } else if (edge.kind == BoardRelationshipKind.access && tip != null) {
        canvas.drawRect(
          Rect.fromCenter(
            center: tip.position - tip.vector * 11,
            width: 5,
            height: 5,
          ),
          endpoint,
        );
      }
      final label = labelBounds[index].center;
      if ((!overview || chosen) && label != stroke.labelAnchor) {
        canvas.drawLine(stroke.labelAnchor, label, pen..strokeWidth = 1.2);
      }
    }
    if (guide case final guide?) {
      canvas.drawLine(
        guide.$1,
        guide.$2,
        pen
          ..color = colors.primary
          ..strokeWidth = 2.5,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _EdgePainter oldDelegate) =>
      oldDelegate.selected != selected ||
      oldDelegate.overview != overview ||
      oldDelegate.distant != distant ||
      !setEquals(oldDelegate.adjacent, adjacent) ||
      oldDelegate.colors != colors ||
      oldDelegate.guide != guide ||
      oldDelegate.origin != origin ||
      oldDelegate.clipWindow != clipWindow ||
      !listEquals(oldDelegate.strokes, strokes) ||
      !listEquals(oldDelegate.labelBounds, labelBounds);
}
