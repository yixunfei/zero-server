import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/architecture_board.dart';
import 'package:prototype_builder_app/architecture_board_model.dart';
import 'package:prototype_builder_app/architecture_board_scene.dart';
import 'package:prototype_domain/prototype_domain.dart';

const _base = BlueprintDocument(
  project: ProjectSpec(id: 'navigation', name: '画板定位'),
);
const _first = 'role.service1';
const _second = 'role.service2';

void main() {
  testWidgets('完整 ID 区分前缀，重复查找、切回全图和还原比例只改变视口', (tester) async {
    var design = _base;
    for (var i = 0; i < 10; i++) {
      design = const ServiceDesignEditing().add(
        design,
        ServiceRuntimeLocation.local,
      );
    }
    await _show(
      tester,
      design,
      BoardLayout({
        for (var i = 1; i <= 10; i++) 'role.service$i': Offset(i * 540, 0),
      }),
      width: 800,
    );
    final scene = find.byType(ArchitectureBoardScene);
    final camera = tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!;
    final scale = camera.value.getMaxScaleOnAxis();
    expect(scale, lessThan(.3));
    final before = _board(tester).snapshot;
    await _search(tester, 'ROLE.SERVICE1');
    expect(tester.widget<ArchitectureBoardScene>(scene).selected?.id, _first);
    final area = tester.getRect(scene);
    final visible =
        area.width - tester.widget<ArchitectureBoardScene>(scene).rightInset;
    expect(visible, lessThan(area.width));
    double position() => tester.getCenter(_key('board-node:$_first')).dx;
    expect(position(), closeTo(area.left + visible / 2, 1));
    expect(camera.value.getMaxScaleOnAxis(), greaterThan(.8));
    await _press(tester, LogicalKeyboardKey.digit0);
    expect(camera.value.getMaxScaleOnAxis(), lessThanOrEqualTo(scale));
    expect(position(), lessThan(area.left + visible / 2 - 20));
    await _search(tester, _first);
    expect(position(), closeTo(area.left + visible / 2, 1));
    await _press(tester, LogicalKeyboardKey.minus);
    expect(camera.value.getMaxScaleOnAxis(), lessThan(.85));
    await _tap(tester, _key('board-zoom-percent'));
    expect(camera.value.getMaxScaleOnAxis(), closeTo(1, .001));
    await _tap(tester, _key('board-toggle-minimap'));
    final minimap = _key('board-minimap-surface');
    expect(tester.getRect(minimap).right, lessThan(area.left + visible));
    await _tap(tester, minimap);
    final translation = camera.value.getTranslation();
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(camera.value.getTranslation().x, lessThan(translation.x));
    expect(_board(tester).snapshot, before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('查找被筛选的 Kafka 关系时临时显示两段，退出后原筛选仍然有效', (tester) async {
    final design = RuntimeStarter.distributed.create(_base);
    final id = design.architecture.links.single.id;
    final layout = BoardLayout(
      const {},
      display: const BoardDisplay(filter: BoardRelationshipKind.message),
    );
    await _show(tester, design, layout);
    final before = _board(tester).snapshot;
    expect(_key('board-edge:$id:out'), findsNothing);
    await _search(tester, id);
    for (final leg in ['out', 'in']) {
      final label = _key('board-edge:$id:$leg');
      expect(label, findsOneWidget);
      expect(
        tester
            .getRect(find.byType(InteractiveViewer))
            .contains(tester.getCenter(label)),
        isTrue,
      );
    }
    await _press(tester, LogicalKeyboardKey.escape);
    expect(_key('board-edge:$id:out'), findsNothing);
    expect(_key('board-edge:$id:in'), findsNothing);
    expect(_board(tester).snapshot, before);
  });

  testWidgets('方向键微调与多选步进受坐标边界限制，整组选区一次撤销，查找框不移动节点', (tester) async {
    var design = _base;
    for (var i = 0; i < 2; i++) {
      design = const ServiceDesignEditing().add(
        design,
        ServiceRuntimeLocation.local,
      );
    }
    const limit = BoardLayout.coordinateLimit;
    const initial = {
      _first: Offset(limit - 405, 0),
      _second: Offset(limit - 5, 0),
    };
    await _show(tester, design, BoardLayout(initial));
    final before = _board(tester).snapshot;
    Map<String, Offset> positions() => tester
        .widget<ArchitectureBoardScene>(find.byType(ArchitectureBoardScene))
        .graph
        .positions;
    await _tap(tester, _key('board-node:$_first'));
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(positions()[_first], initial[_first]! + const Offset(0, 1));
    expect(positions()[_second], initial[_second]);
    await _press(tester, LogicalKeyboardKey.keyZ, control: true);
    expect(_board(tester).snapshot, before);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await _tap(tester, _key('board-node:$_second'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _press(tester, LogicalKeyboardKey.arrowRight, shift: true);
    expect(positions(), const {
      _first: Offset(limit - 400, 0),
      _second: Offset(limit, 0),
    });
    expect(_board(tester).snapshot.blueprint, same(design));
    final moved = _board(tester).snapshot;
    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _press(tester, LogicalKeyboardKey.keyF);
    await _press(tester, LogicalKeyboardKey.keyF, control: true);
    await tester.enterText(_key('board-find-query'), 'service');
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(_key('board-find-query'), findsOneWidget);
    expect(_board(tester).snapshot, moved);
    await _tap(tester, find.text('关闭'));
    await _press(tester, LogicalKeyboardKey.keyZ, control: true);
    expect(_board(tester).snapshot, before);
    await _press(tester, LogicalKeyboardKey.keyY, control: true);
    expect(_board(tester).snapshot, moved);
    expect(tester.takeException(), isNull);
  });
}

ArchitectureBoard _board(WidgetTester tester) =>
    tester.widget<ArchitectureBoard>(find.byType(ArchitectureBoard));

Finder _key(String id) => find.byKey(ValueKey(id));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
  bool control = false,
}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

Future<void> _search(WidgetTester tester, String query) async {
  await _tap(tester, find.byTooltip('查找架构对象'));
  await tester.enterText(_key('board-find-query'), query);
  await tester.pumpAndSettle();
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

Future<void> _show(
  WidgetTester tester,
  BlueprintDocument design,
  BoardLayout layout, {
  double width = 1400,
}) async {
  tester.view.physicalSize = Size(width, width == 800 ? 600 : 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  var snapshot = (blueprint: design, view: layout.write({}));
  final history = BoardHistory()..synchronize(snapshot);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, update) => ArchitectureBoard(
            snapshot: snapshot,
            initialTarget: null,
            plan: const CompositionPlan(),
            readiness: const GenerationReadiness(),
            serviceAssembly: () => ServiceAssemblyPlan.resolve(design),
            canUndo: history.canUndo,
            canRedo: history.canRedo,
            onChanged: (next) {
              history.record(snapshot, next);
              update(() => snapshot = next);
            },
            onServiceSelected: (_) {},
            onOpenReviewIssue: (_) {},
            onOpenForm: (_) {},
            onReview: () {},
            onUndo: () => update(() => snapshot = history.undo()!),
            onRedo: () => update(() => snapshot = history.redo()!),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
