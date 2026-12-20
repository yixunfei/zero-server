import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'architecture_board_model.dart';

/// 手动整理只改变选中卡片的位置。固定标记仍用于后续的全图自动排布。
enum BoardArrangement {
  row('排成一行', Icons.view_column_outlined),
  column('排成一列', Icons.view_agenda_outlined),
  grid('网格排列', Icons.grid_view_outlined),
  left('左对齐', Icons.align_horizontal_left),
  centerX('水平居中', Icons.align_horizontal_center),
  right('右对齐', Icons.align_horizontal_right),
  top('顶对齐', Icons.align_vertical_top),
  centerY('垂直居中', Icons.align_vertical_center),
  bottom('底对齐', Icons.align_vertical_bottom);

  const BoardArrangement(this.label, this.icon);

  final String label;
  final IconData icon;

  bool get packs => this == row || this == column || this == grid;
}

const _gap = 48.0;
const _limit = BoardLayout.coordinateLimit;

/// 计算选区的新坐标，不改写原图。无可用空间时整组拒绝，避免部分越界。
Map<String, Offset>? arrangeBoardSelection(
  BoardGraph graph,
  Set<String> selected,
  BoardArrangement action,
) {
  if (selected.isEmpty) return const {};
  final cards = {
    for (final id in selected) id: graph.positions[id]! & graph.sizeOf(id),
  };
  final bounds = cards.values.reduce((a, b) => a.expandToInclude(b));
  if (!action.packs) {
    final aligned = {
      for (final item in cards.entries)
        item.key: _align(item.value, bounds, action),
    };
    return aligned.values.every(
          (p) => p.dx.abs() <= _limit && p.dy.abs() <= _limit,
        )
        ? aligned
        : null;
  }

  // 按原来的阅读顺序整理。完全重合时以稳定 ID 决定顺序，避免重排抖动。
  final ids = selected.toList()
    ..sort((a, b) {
      final first = cards[a]!;
      final second = cards[b]!;
      final x = first.left.compareTo(second.left);
      final y = first.top.compareTo(second.top);
      if (action == BoardArrangement.row && x != 0) return x;
      if (y != 0) return y;
      return x != 0 ? x : a.compareTo(b);
    });
  final columns = switch (action) {
    BoardArrangement.row => ids.length,
    BoardArrangement.column => 1,
    _ => math.sqrt(ids.length).ceil(),
  };
  final widths = List.filled(columns, 0.0);
  final heights = List.filled((ids.length / columns).ceil(), 0.0);
  for (var i = 0; i < ids.length; i++) {
    final card = cards[ids[i]]!;
    widths[i % columns] = math.max(widths[i % columns], card.width);
    heights[i ~/ columns] = math.max(heights[i ~/ columns], card.height);
  }
  final xs = _starts(widths);
  final ys = _starts(heights);
  if (xs.last > 2 * _limit || ys.last > 2 * _limit) return null;
  final origin = Offset(
    math.min(bounds.left, _limit - xs.last),
    math.min(bounds.top, _limit - ys.last),
  );
  final area = origin & Size(xs.last + widths.last, ys.last + heights.last);
  final others = [
    for (final entry in graph.positions.entries)
      if (!selected.contains(entry.key)) entry.value & graph.sizeOf(entry.key),
  ];
  final shift = _avoidOthers(area, Offset(xs.last, ys.last), others);
  if (shift == null) return null;
  return {
    for (var i = 0; i < ids.length; i++)
      ids[i]: origin + shift + Offset(xs[i % columns], ys[i ~/ columns]),
  };
}

Offset _align(Rect card, Rect bounds, BoardArrangement action) =>
    switch (action) {
      BoardArrangement.left => Offset(bounds.left, card.top),
      BoardArrangement.centerX => Offset(
        bounds.center.dx - card.width / 2,
        card.top,
      ),
      BoardArrangement.right => Offset(bounds.right - card.width, card.top),
      BoardArrangement.top => Offset(card.left, bounds.top),
      BoardArrangement.centerY => Offset(
        card.left,
        bounds.center.dy - card.height / 2,
      ),
      BoardArrangement.bottom => Offset(card.left, bounds.bottom - card.height),
      _ => throw ArgumentError.value(action),
    };

List<double> _starts(List<double> sizes) {
  final starts = [0.0];
  for (var i = 1; i < sizes.length; i++) {
    starts.add(starts.last + sizes[i - 1] + _gap);
  }
  return starts;
}

/// 只在选区将覆盖其他卡片时平移整组。沿两个轴各扫一次障碍区间，
/// 取能放下整组的最短位移。坐标限制作用在卡片左上角。
Offset? _avoidOthers(Rect area, Offset last, List<Rect> others) {
  if (!others.any(area.overlaps)) return Offset.zero;
  Offset? nearest;
  void consider(Offset shift) {
    final start = area.topLeft + shift;
    if (start.dx < -_limit ||
        start.dy < -_limit ||
        start.dx + last.dx > _limit ||
        start.dy + last.dy > _limit) {
      return;
    }
    if (nearest == null || shift.distanceSquared < nearest!.distanceSquared) {
      nearest = shift;
    }
  }

  for (final vertical in [true, false]) {
    final intervals = <(double, double)>[];
    for (final rect in others) {
      if (vertical) {
        if (rect.right <= area.left || rect.left >= area.right) continue;
        intervals.add((
          rect.top - area.bottom - _gap,
          rect.bottom - area.top + _gap,
        ));
      } else {
        if (rect.bottom <= area.top || rect.top >= area.bottom) continue;
        intervals.add((
          rect.left - area.right - _gap,
          rect.right - area.left + _gap,
        ));
      }
    }
    intervals.sort((a, b) => a.$1.compareTo(b.$1));
    var before = 0.0;
    var after = 0.0;
    for (final (start, end) in intervals) {
      if (start >= after) break;
      if (end > after) after = end;
    }
    // 区间长度取决于障碍物尺寸，反向扫描要按终点排序。
    intervals.sort((a, b) => b.$2.compareTo(a.$2));
    for (final (start, end) in intervals) {
      if (end <= before) break;
      if (start < before) before = start;
    }
    for (final delta in [after, before]) {
      consider(vertical ? Offset(0, delta) : Offset(delta, 0));
    }
  }
  return nearest;
}
