import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_board_model.dart';

/// 图案来自声明的类型，不根据服务名称推断用途。轮廓始终位于原布局范围内。
enum BoardSilhouette {
  server,
  chip,
  database,
  tables,
  cache,
  broker,
  document,
  analytics,
  folder,
  directory,
  lease,
  gateway,
  api,
  terminal,
  bucket,
  component;

  static BoardSilhouette of(BoardNode node) {
    if (!node.dependency) {
      return node.design?.remote == false ? chip : server;
    }
    if (node.kafkaBroker) return broker;
    return switch (ArchitectureDependency.read(node.object)) {
      ArchitectureDependency.postgresql => database,
      ArchitectureDependency.mysql => tables,
      ArchitectureDependency.redis => cache,
      ArchitectureDependency.kafka => broker,
      ArchitectureDependency.mongo => document,
      ArchitectureDependency.clickhouse => analytics,
      ArchitectureDependency.hadoop => folder,
      ArchitectureDependency.nacos => directory,
      ArchitectureDependency.leaseRegistry => lease,
      ArchitectureDependency.proxy => gateway,
      ArchitectureDependency.externalApi => api,
      ArchitectureDependency.externalClient => terminal,
      ArchitectureDependency.objectStorage => bucket,
      null =>
        node.object.attributes['provider'] == ServiceStateDomain.provider
            ? database
            : component,
    };
  }

  double get topSpace => switch (this) {
    database || bucket => 21,
    tables => 15,
    folder || directory || cache => 14,
    chip => 7,
    _ => 0,
  };

  double get inset => switch (this) {
    broker || gateway || lease || api => 17,
    chip || cache || bucket || analytics => 9,
    _ => 0,
  };

  Path outline(Rect rect) {
    final w = rect.width, h = rect.height;
    final path = Path();
    void polygon(List<Offset> points) => path.addPolygon(points, true);
    void rounded(Rect box, double radius) =>
        path.addRRect(RRect.fromRectAndRadius(box, Radius.circular(radius)));
    switch (this) {
      case server:
        rounded(Offset.zero & rect.size, 10);
      case chip:
        rounded(Rect.fromLTWH(7, 7, w - 14, h - 14), 9);
        for (var i = 1; i <= 6; i++) {
          final x = w * i / 7, y = h * i / 7;
          for (final dx in [0.0, w - 7]) {
            path.addRect(Rect.fromLTWH(dx, y - 4, 7, 8));
          }
          for (final dy in [0.0, h - 7]) {
            path.addRect(Rect.fromLTWH(x - 4, dy, 8, 7));
          }
        }
      case database:
      case bucket:
        final taper = this == bucket ? 16.0 : 0.0;
        path
          ..moveTo(0, 15)
          ..cubicTo(0, -5, w, -5, w, 15)
          ..lineTo(w - taper, h - 15)
          ..cubicTo(w - taper, h + 5, taper, h + 5, taper, h - 15)
          ..close();
      case tables:
        path
          ..moveTo(0, 14)
          ..cubicTo(0, -4, w, -4, w, 14)
          ..lineTo(w, h - 14)
          ..quadraticBezierTo(w, h, w - 14, h)
          ..lineTo(14, h)
          ..quadraticBezierTo(0, h, 0, h - 14)
          ..close();
      case cache:
        path
          ..moveTo(0, 22)
          ..quadraticBezierTo(0, 14, 7, 14)
          ..quadraticBezierTo(7, 7, 14, 7)
          ..quadraticBezierTo(14, 0, 22, 0)
          ..lineTo(w - 8, 0)
          ..quadraticBezierTo(w, 0, w, 8)
          ..lineTo(w, h - 22)
          ..quadraticBezierTo(w, h - 14, w - 7, h - 14)
          ..quadraticBezierTo(w - 7, h - 7, w - 14, h - 7)
          ..quadraticBezierTo(w - 14, h, w - 22, h)
          ..lineTo(8, h)
          ..quadraticBezierTo(0, h, 0, h - 8)
          ..close();
      case broker:
        polygon([
          const Offset(28, 0),
          Offset(w - 28, 0),
          Offset(w, h / 2),
          Offset(w - 28, h),
          Offset(28, h),
          Offset(0, h / 2),
        ]);
      case document:
        polygon([
          Offset.zero,
          Offset(w - 28, 0),
          Offset(w, 28),
          Offset(w, h),
          Offset(0, h),
        ]);
      case analytics:
        polygon([
          const Offset(13, 0),
          Offset(w, 0),
          Offset(w, h - 22),
          Offset(w - 22, h),
          Offset(0, h),
          const Offset(0, 13),
        ]);
      case folder:
        polygon([
          Offset.zero,
          Offset(w * .36, 0),
          Offset(w * .44, 15),
          Offset(w, 15),
          Offset(w, h),
          Offset(0, h),
        ]);
      case directory:
        path
          ..moveTo(0, 22)
          ..lineTo(w / 2, 0)
          ..lineTo(w, 22)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close();
      case lease:
        rounded(Offset.zero & rect.size, 50);
      case gateway:
        polygon([
          Offset.zero,
          Offset(w - 30, 0),
          Offset(w, h / 2),
          Offset(w - 30, h),
          Offset(0, h),
          Offset(28, h / 2),
        ]);
      case api:
        polygon([
          const Offset(25, 0),
          Offset(w, 0),
          Offset(w - 25, h),
          Offset(0, h),
        ]);
      case terminal:
        rounded(Rect.fromLTWH(0, 0, w, h - 12), 12);
        path.addRect(Rect.fromLTWH(w * .42, h - 12, w * .16, 9));
        rounded(Rect.fromLTWH(w * .28, h - 4, w * .44, 4), 2);
      case component:
        polygon([
          const Offset(16, 0),
          Offset(w - 16, 0),
          Offset(w, 16),
          Offset(w, h - 16),
          Offset(w - 16, h),
          Offset(16, h),
          Offset(0, h - 16),
          const Offset(0, 16),
        ]);
    }
    return rect.topLeft == Offset.zero ? path : path.shift(rect.topLeft);
  }

  /// 从矩形上的原始锚点向中心找轮廓。保留并行边的相对位置。
  Offset anchor(Rect rect, Offset point, {bool horizontal = false}) {
    if (this == server &&
        ((point.dx - rect.center.dx).abs() <= rect.width / 2 - 10 ||
            (point.dy - rect.center.dy).abs() <= rect.height / 2 - 10)) {
      return point;
    }
    final path = outline(rect);
    if (path.contains(Offset.lerp(point, rect.center, .001)!)) return point;
    var inside = horizontal ? Offset(rect.center.dx, point.dy) : rect.center;
    var outside = point;
    for (var i = 0; i < 9; i++) {
      final probe = (inside + outside) / 2;
      if (path.contains(probe)) {
        inside = probe;
      } else {
        outside = probe;
      }
    }
    return inside;
  }
}

/// 常规视图和远景使用相同轮廓和结构线。结构线避开可编辑文字和端口。
class BoardNodeBorder extends OutlinedBorder {
  final BoardSilhouette shape;
  final Color accent;

  const BoardNodeBorder(this.shape, this.accent, {required super.side});
  @override
  BoardNodeBorder copyWith({BorderSide? side}) =>
      BoardNodeBorder(shape, accent, side: side ?? this.side);
  @override
  BoardNodeBorder scale(double t) => copyWith(side: side.scale(t));
  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      shape.outline(rect);
  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      shape.outline(rect.deflate(side.width));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final w = rect.width, h = rect.height;
    final line = Paint()
      ..color = accent.withValues(alpha: .68)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    canvas.save();
    canvas.translate(rect.left, rect.top);
    canvas.drawPath(
      shape.outline(Offset.zero & rect.size),
      side.toPaint()..strokeJoin = StrokeJoin.round,
    );
    switch (shape) {
      case BoardSilhouette.database:
      case BoardSilhouette.bucket:
        final lid = Path()
          ..moveTo(0, 15)
          ..cubicTo(0, 33, w, 33, w, 15);
        canvas.drawPath(lid, line);
        canvas.drawOval(
          Rect.fromLTWH(1, 1, w - 2, 27),
          Paint()..color = accent.withValues(alpha: .10),
        );
      case BoardSilhouette.tables:
        canvas.drawLine(const Offset(0, 15), Offset(w, 15), line);
        canvas.drawLine(const Offset(0, 20), Offset(w, 20), line);
      case BoardSilhouette.document:
        canvas.drawPath(
          Path()
            ..moveTo(w - 28, 0)
            ..lineTo(w - 28, 28)
            ..lineTo(w, 28),
          line,
        );
      case BoardSilhouette.folder:
        canvas.drawLine(const Offset(0, 15), Offset(w * .44, 15), line);
      case BoardSilhouette.terminal:
        canvas.drawLine(Offset(1, h - 13), Offset(w - 1, h - 13), line);
      case BoardSilhouette.cache:
        for (final offset in [7.0, 14.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(21 - offset, offset)
              ..lineTo(w - offset - 8, offset)
              ..quadraticBezierTo(w - offset, offset, w - offset, offset + 8)
              ..lineTo(w - offset, h - 21 + offset),
            line,
          );
        }
      default:
        break;
    }
    canvas.restore();
  }

  @override
  bool operator ==(Object other) =>
      other is BoardNodeBorder &&
      other.shape == shape &&
      other.side == side &&
      other.accent == accent;
  @override
  int get hashCode => Object.hash(shape, side, accent);
}
