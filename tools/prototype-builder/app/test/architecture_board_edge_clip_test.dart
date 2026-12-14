import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_builder_app/architecture_board_model.dart';
import 'package:prototype_builder_app/architecture_board_scene.dart';
import 'package:prototype_domain/prototype_domain.dart';

void main() {
  testWidgets('大图平移复用裁剪，越界和缩窄后保留完整视口', (tester) async {
    tester.view.physicalSize = const Size(1197, 908);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final graph = _denseGraph();
    List<BoardEdge>? browsed;
    expect(graph.edges, hasLength(300));
    Future<void> render([BoardTarget? selected]) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: ArchitectureBoardScene(
              graph: graph,
              selected: selected,
              selectedNodes: const {},
              armedSource: null,
              layoutEditable: true,
              onSelect: (_) {},
              onBrowseKind: (edges) => browsed = edges,
              onSelectNodes: (_) {},
              onMove: (_) => fail('平移不应改变节点布局'),
              onConnect: (_, _) {},
              onArm: (_) {},
              onOpenInsertMenu: (_, _) {},
              onOpenEdgeMenu: (_, _, _) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await render();
    CustomPainter base() => tester
        .widget<CustomPaint>(
          find.descendant(
            of: find.byKey(const ValueKey(('board-edge-chunk', 0))),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter!;
    final previous = base();
    final highlight = find.byKey(const ValueKey('board-edge-highlight'));
    expect(highlight, findsNothing);
    await render(boardTarget(BoardSection.service, 'role.clip0'));
    expect(base().shouldRepaint(previous), isFalse);
    final layer = find.descendant(
      of: highlight,
      matching: find.byType(CustomPaint),
    );
    final recording = TestRecordingCanvas();
    tester
        .widget<CustomPaint>(layer)
        .painter!
        .paint(recording, tester.getSize(layer));
    final painted = recording.invocations.where(
      (op) => op.invocation.memberName == #drawPath,
    );
    // 远景只画直接相邻的三条出向、三条入向关系。
    expect(painted, hasLength(6));
    await render(boardTarget(BoardSection.link, 'link.clip.0.1'));
    expect(highlight, findsOneWidget);
    expect(
      find.byKey(const ValueKey('board-edge:link.clip.0.1')),
      findsOneWidget,
    );
    await render();
    expect(_clip(tester), isNull);
    const label = ValueKey('board-edge:link.clip.0.1');
    expect(find.byKey(label), findsNothing);
    await tester.tap(find.byKey(const ValueKey('board-kind:request')));
    expect(browsed!.map((edge) => edge.id).toSet(), hasLength(300));
    final viewport = find.byType(InteractiveViewer);
    final camera = tester
        .widget<InteractiveViewer>(viewport)
        .transformationController!;
    for (var step = 0; step < 8; step++) {
      await tester.tap(find.byTooltip('放大画板'));
      await tester.pumpAndSettle();
    }
    expect(find.byKey(label), findsOneWidget);
    final first = _clip(tester)!;
    _expectCoverage(tester, viewport, camera, first);

    await _pan(tester, viewport, camera, const Offset(-30, 25));
    expect(_clip(tester), first);
    await _pan(tester, viewport, camera, const Offset(-410, 0));
    final afterPan = _clip(tester)!;
    expect(afterPan, isNot(first));
    _expectCoverage(tester, viewport, camera, afterPan);

    tester.view.physicalSize = const Size(620, 960);
    tester.view.devicePixelRatio = 1.25;
    await tester.pumpAndSettle();
    _expectCoverage(tester, viewport, camera, _clip(tester)!);
    await tester.tap(find.byTooltip('适配画板视图'));
    await tester.pumpAndSettle();
    expect(_clip(tester), isNull);
    expect(find.byKey(label), findsNothing);
  });
}

BoardGraph _denseGraph() {
  const nodes = 100;
  String role(int index) => 'role.clip$index';
  return BoardGraph.project(
    ArchitectureBlueprint(
      roles: [
        for (var index = 0; index < nodes; index++)
          ServiceDesign(
            role: BlueprintObject(
              id: role(index),
              kind: 'role',
              name: 'Node $index',
              scope: ScopeKind.role,
            ),
            location: ServiceRuntimeLocation.local,
            features: const [],
          ).toRole(),
      ],
      ports: [
        for (var index = 0; index < nodes; index++) ...[
          ArchitecturePort(
            id: 'port.clip$index.out',
            name: 'Send',
            ownerRef: role(index),
            direction: PortDirection.consume,
          ),
          ArchitecturePort(
            id: 'port.clip$index.in',
            name: 'Receive',
            ownerRef: role(index),
            direction: PortDirection.provide,
          ),
        ],
      ],
      links: [
        for (var index = 0; index < nodes; index++)
          for (final offset in [1, 5, 12])
            ArchitecturePortLink.create(
              id: 'link.clip.$index.$offset',
              name: 'Link $index.$offset',
              sourcePortRef: 'port.clip$index.out',
              targetPortRef: 'port.clip${(index + offset) % nodes}.in',
              interaction: PortInteraction.requestResponse,
            ),
      ],
    ),
    const [],
    BoardLayout({
      for (var index = 0; index < nodes; index++)
        role(index): Offset((index % 10) * 350.0, (index ~/ 10) * 270.0),
    }),
  );
}

Rect? _clip(WidgetTester tester) {
  final chunk = find.byKey(const ValueKey(('board-edge-chunk', 0)));
  final paint = find.descendant(of: chunk, matching: find.byType(CustomPaint));
  final canvas = TestRecordingCanvas();
  tester
      .widget<CustomPaint>(paint)
      .painter!
      .paint(canvas, tester.getSize(paint));
  final entry = canvas.invocations
      .where((entry) => entry.invocation.memberName == #clipRect)
      .singleOrNull;
  return entry?.invocation.positionalArguments.single as Rect?;
}

void _expectCoverage(
  WidgetTester tester,
  Finder viewport,
  TransformationController camera,
  Rect clip,
) {
  final visible = MatrixUtils.transformRect(
    Matrix4.inverted(camera.value),
    Offset.zero & tester.getSize(viewport),
  );
  expect(clip.left, lessThan(visible.left));
  expect(clip.top, lessThan(visible.top));
  expect(clip.right, greaterThan(visible.right));
  expect(clip.bottom, greaterThan(visible.bottom));
}

Future<void> _pan(
  WidgetTester tester,
  Finder viewport,
  TransformationController camera,
  Offset delta,
) async {
  final view = tester.getRect(viewport).deflate(32);
  final occupied = [
    for (final element in tester.elementList(
      find.byWidgetPredicate((widget) {
        final key = widget.key;
        return (key is ValueKey<(String, String)> &&
                key.value.$1 == 'board-node-view') ||
            (key is ValueKey<String> && key.value.startsWith('board-edge:'));
      }),
    ))
      if (element.renderObject case final RenderBox box)
        Rect.fromPoints(
          box.localToGlobal(Offset.zero),
          box.localToGlobal(box.size.bottomRight(Offset.zero)),
        ).inflate(8),
  ];
  final start =
      [
        for (var row = 1; row < 20; row++)
          for (var column = 1; column < 30; column++)
            Offset(
              view.left + view.width * column / 30,
              view.top + view.height * row / 20,
            ),
      ].firstWhere(
        (point) =>
            view.contains(point + delta) &&
            !occupied.any((rect) => rect.contains(point)),
      );
  final before = camera.value.getTranslation().clone();
  await tester.dragFrom(
    start,
    delta,
    kind: PointerDeviceKind.mouse,
    touchSlopX: 0,
    touchSlopY: 0,
  );
  await tester.pumpAndSettle();
  expect(camera.value.getTranslation(), isNot(before));
}
