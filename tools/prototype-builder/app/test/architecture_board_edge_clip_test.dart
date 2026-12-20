import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_builder_app/architecture_board_model.dart';
import 'package:prototype_builder_app/architecture_board_scene.dart';
import 'package:prototype_domain/prototype_domain.dart';

void main() {
  testWidgets('没有连线的大图也能从远景进入展开的节点，再返回全图', (tester) async {
    final graph = _denseGraph(links: false, expanded: {'role.clip0'});
    BoardTarget? selected;
    Set<String> selectedNodes = const {};
    Map<String, Offset>? moves;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, update) => ArchitectureBoardScene(
              graph: graph,
              selected: selected,
              selectedNodes: selectedNodes,
              armedSource: null,
              layoutEditable: true,
              onSelect: (value) => update(() => selected = value),
              onSelectNodes: (ids) => update(() {
                selected = null;
                selectedNodes = ids;
              }),
              onMove: (positions) => moves = positions,
              onConnect: (_, _) {},
              onArm: (_) {},
              onOpenInsertMenu: (_, _) {},
              onOpenEdgeMenu: (_, _, _) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final port = find.byKey(const ValueKey('board-child:port.clip0.out'));
    final node = find.byKey(const ValueKey('board-node:role.clip0'));
    final far = find.byKey(const ValueKey('board-node:role.clip99'));
    expect(far, findsOneWidget);
    expect(port, findsNothing);
    await tester.tap(node);
    await tester.pumpAndSettle();
    expect(selected?.id, 'role.clip0');
    expect(port, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('board-center-selection')));
    await tester.pumpAndSettle();
    expect(port.hitTestable(), findsOneWidget);
    expect(far, findsNothing);
    expect(moves, isNull);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(selectedNodes, hasLength(100));
    expect(far, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(moves, hasLength(100));
    expect(
      moves!['role.clip99'],
      graph.positions['role.clip99']! + const Offset(1, 0),
    );
    await tester.tap(find.byTooltip('适配画板视图'));
    await tester.pumpAndSettle();
    expect(far, findsOneWidget);
    expect(graph.isExpanded('role.clip0'), isTrue);
    expect(tester.takeException(), isNull);
  });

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
    final viewport = find.byType(InteractiveViewer);
    final camera = tester
        .widget<InteractiveViewer>(viewport)
        .transformationController!;
    final original = camera.value.clone();
    final highlight = find.byKey(const ValueKey('board-edge-highlight'));
    expect(highlight, findsNothing);
    await render(boardTarget(BoardSection.service, 'role.clip0'));
    expect(camera.value, original);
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
    for (var step = 0; step < 8; step++) {
      await tester.tap(find.byTooltip('放大画板'));
      await tester.pumpAndSettle();
      if (step == 3) _expectClippedDashes(tester);
    }
    // 缩放后两角暂时移出视口，仍能通过选中定位。
    expect(find.byKey(label), findsNothing);
    const distant = ValueKey('board-edge:link.clip.98.1');
    expect(find.byKey(distant), findsNothing);
    final nodes = find.byWidgetPredicate((widget) {
      final key = widget.key;
      return key is ValueKey<String> && key.value.startsWith('board-node:');
    });
    final labels = find.byWidgetPredicate((widget) {
      final key = widget.key;
      return key is ValueKey<String> && key.value.startsWith('board-edge:');
    });
    expect(nodes.evaluate().length, inInclusiveRange(1, 99));
    expect(labels.evaluate().length, inInclusiveRange(1, 299));
    final previousNodes = tester.widgetList(nodes).map((w) => w.key).toSet();
    final first = _clip(tester)!;
    _expectCoverage(tester, viewport, camera, first);

    await _pan(tester, viewport, camera, const Offset(-30, 25));
    expect(_clip(tester), first);
    await _pan(tester, viewport, camera, const Offset(-410, 0));
    final afterPan = _clip(tester)!;
    expect(afterPan, isNot(first));
    expect(
      tester.widgetList(nodes).map((w) => w.key).toSet(),
      isNot(previousNodes),
    );
    _expectCoverage(tester, viewport, camera, afterPan);

    tester.view.physicalSize = const Size(620, 960);
    tester.view.devicePixelRatio = 1.25;
    await tester.pumpAndSettle();
    _expectCoverage(tester, viewport, camera, _clip(tester)!);
    await render(boardTarget(BoardSection.link, 'link.clip.98.1'));
    expect(find.byKey(distant), findsOneWidget);
    expect(
      tester.getRect(viewport).contains(tester.getCenter(find.byKey(distant))),
      isTrue,
    );
    await render();
    await tester.tap(find.byTooltip('适配画板视图'));
    await tester.pumpAndSettle();
    expect(_clip(tester), isNull);
    expect(find.byKey(label), findsNothing);
    expect(nodes, findsNWidgets(100));
  });
}

BoardGraph _denseGraph({bool links = true, Set<String> expanded = const {}}) {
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
      links: links
          ? [
              for (var index = 0; index < nodes; index++)
                for (final offset in [1, 5, 12])
                  ArchitecturePortLink.create(
                    id: 'link.clip.$index.$offset',
                    name: 'Link $index.$offset',
                    sourcePortRef: 'port.clip$index.out',
                    targetPortRef: 'port.clip${(index + offset) % nodes}.in',
                    interaction: PortInteraction.requestResponse,
                  ),
            ]
          : const [],
    ),
    const [],
    BoardLayout({
      for (var index = 0; index < nodes; index++)
        role(index): Offset((index % 10) * 350.0, (index ~/ 10) * 270.0),
    }, expandedServices: expanded),
  );
}

// 中等倍率下，长虚线的首尾不应把整条画板外的路径带入光栅阶段。
// 本图的每段虚线长度不超过 12，另外留出绘制窗口的 16 单位余量。
void _expectClippedDashes(WidgetTester tester) {
  final clip = _clip(tester)!;
  final margin = clip.inflate(30);
  var crossing = false;
  final layers = find.byWidgetPredicate((widget) {
    final key = widget.key;
    return key is ValueKey<(String, int)> && key.value.$1 == 'board-edge-chunk';
  });
  for (final layer in tester.widgetList(layers)) {
    final paint = find.descendant(
      of: find.byKey(layer.key!),
      matching: find.byType(CustomPaint),
    );
    final canvas = TestRecordingCanvas();
    tester
        .widget<CustomPaint>(paint)
        .painter!
        .paint(canvas, tester.getSize(paint));
    for (final call in canvas.invocations) {
      final op = call.invocation;
      if (op.memberName != #drawRawPoints) continue;
      final points = op.positionalArguments[1] as List<double>;
      expect(points.length % 4, 0);
      expect(margin.contains(Offset(points.first, points[1])), isTrue);
      expect(
        margin.contains(Offset(points[points.length - 2], points.last)),
        isTrue,
      );
      for (var i = 0; i < points.length; i += 4) {
        if (clip.contains(Offset(points[i], points[i + 1])) !=
            clip.contains(Offset(points[i + 2], points[i + 3]))) {
          crossing = true;
        }
      }
    }
  }
  expect(crossing, isTrue, reason: '穿过裁剪边界的短线段应原样提交');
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
