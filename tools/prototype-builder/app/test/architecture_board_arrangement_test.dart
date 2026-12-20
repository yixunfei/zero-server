import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_builder_app/architecture_board_arrangement.dart';
import 'package:prototype_builder_app/architecture_board_model.dart';
import 'package:prototype_domain/prototype_domain.dart';

void main() {
  test('展开的混合尺寸卡片按外框排成行列或网格，结果与选择顺序无关', () {
    final layout = BoardLayout(
      const {
        'a': Offset(100, 90),
        'b': Offset(120, 40),
        'c': Offset(100, 90),
        'd': Offset(70, 120),
        'e': Offset(0, 15),
      },
      expandedServices: {'a'},
      display: const BoardDisplay(
        sizes: {'a': BoardCardSize.prominent, 'b': BoardCardSize.compact},
      ),
    );
    final graph = _graph(layout);
    final ids = layout.positions.keys.toSet();
    expect(
      graph.sizeOf('a').height,
      greaterThan(BoardCardSize.prominent.extent.height),
    );
    for (final action in BoardArrangement.values.where((a) => a.packs)) {
      final result = arrangeBoardSelection(graph, ids, action)!;
      expect(
        result,
        arrangeBoardSelection(graph, ids.toList().reversed.toSet(), action),
      );
      final next = graph.withLayout(layout.withPositions(result));
      expect(arrangeBoardSelection(next, ids, action), result);
      final occupied = <Rect>[];
      for (final id in ids) {
        final card = result[id]! & graph.sizeOf(id);
        expect(occupied.any(card.inflate(48).overlaps), isFalse);
        occupied.add(card);
      }
      if (action == BoardArrangement.grid) {
        expect(occupied.map((r) => r.top).toSet(), hasLength(2));
        expect(occupied.map((r) => r.left).toSet(), hasLength(3));
      }
    }
    expect(graph.positions, layout.positions);
  });

  test('居中与右、底对齐依据实际卡片边缘，另一轴不改变', () {
    final layout = BoardLayout(const {
      'a': Offset(-80, -40),
      'b': Offset(550, 500),
    }, display: const BoardDisplay(sizes: {'b': BoardCardSize.compact}));
    final graph = _graph(layout);
    final ids = layout.positions.keys.toSet();
    for (final action in BoardArrangement.values.where((a) => !a.packs)) {
      final positions = arrangeBoardSelection(graph, ids, action)!;
      final rects = ids.map((id) => positions[id]! & graph.sizeOf(id));
      double reference(Rect r) => switch (action) {
        BoardArrangement.left => r.left,
        BoardArrangement.centerX => r.center.dx,
        BoardArrangement.right => r.right,
        BoardArrangement.top => r.top,
        BoardArrangement.centerY => r.center.dy,
        BoardArrangement.bottom => r.bottom,
        _ => throw StateError('未预期的对齐方式'),
      };
      expect(rects.map(reference).toSet(), hasLength(1));
      for (final id in ids) {
        final before = graph.positions[id]!;
        final after = positions[id]!;
        expect(before.dx == after.dx || before.dy == after.dy, isTrue);
      }
    }
  });

  test('排成一行时避让未选中的连续障碍，固定节点不会意外移动', () {
    final layout = BoardLayout(
      const {
        'a': Offset.zero,
        'b': Offset(1200, 0),
        'c': Offset(305, 0),
        'd': Offset(305, 210),
        'e': Offset(305, -210),
      },
      fixedNodes: {'c'},
    );
    final graph = _graph(layout);
    final arranged = arrangeBoardSelection(graph, {
      'a',
      'b',
    }, BoardArrangement.row)!;
    expect(arranged.keys, unorderedEquals(['a', 'b']));
    for (final id in arranged.keys) {
      final card = arranged[id]! & graph.sizeOf(id);
      for (final other in ['c', 'd', 'e']) {
        expect(
          card.overlaps(graph.positions[other]! & graph.sizeOf(other)),
          isFalse,
        );
      }
    }
    final next = graph.withLayout(
      layout.withPositions({...graph.positions, ...arranged}),
    );
    expect(next.positions['c'], const Offset(305, 0));
    expect(next.fixedNodes, {'c'});
    expect(
      arrangeBoardSelection(next, {'a', 'b'}, BoardArrangement.row),
      arranged,
    );
  });

  test('贴近正边界时整组回移，超长行拒绝后仍能在边界内排成网格', () {
    const limit = BoardLayout.coordinateLimit;
    final layout = BoardLayout({
      for (var i = 0; i < 702; i++) 'n$i': const Offset(limit, limit),
    });
    final graph = _graph(layout);
    final ids = layout.positions.keys.toSet();
    expect(arrangeBoardSelection(graph, ids, BoardArrangement.row), isNull);
    final positions = arrangeBoardSelection(graph, ids, BoardArrangement.grid)!;
    expect(positions.values.toSet(), hasLength(ids.length));
    final saved = layout.withPositions(positions).write({});
    expect(BoardLayout.read(saved)!.positions, positions);
    expect(graph.positions, layout.positions);
  });
}

BoardGraph _graph(BoardLayout layout) => BoardGraph.project(
  ArchitectureBlueprint(
    roles: [
      for (final id in layout.positions.keys)
        ServiceDesign(
          role: BlueprintObject(
            id: id,
            name: id,
            kind: 'role',
            scope: ScopeKind.role,
          ),
          location: ServiceRuntimeLocation.local,
          features: const [],
        ).toRole(),
    ],
    ports: [
      if (layout.positions.containsKey('a'))
        const ArchitecturePort(
          id: 'port.a',
          name: '入口',
          ownerRef: 'a',
          direction: PortDirection.provide,
        ),
    ],
  ),
  const [],
  layout,
);
