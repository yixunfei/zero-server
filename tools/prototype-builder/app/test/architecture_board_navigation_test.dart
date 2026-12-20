import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/architecture_board.dart';
import 'package:prototype_builder_app/architecture_board_model.dart';
import 'package:prototype_builder_app/architecture_board_scene.dart';
import 'package:prototype_builder_app/architecture_board_shape.dart';
import 'package:prototype_builder_app/runtime_starter_picker.dart';
import 'package:prototype_domain/prototype_domain.dart';

const _base = BlueprintDocument(
  project: ProjectSpec(id: 'navigation', name: '画板定位'),
);
const _first = 'role.service1';
const _second = 'role.service2';

void main() {
  testWidgets('外部组件使用各自的轮廓，节点边界、连线与快改复用同一对象', (tester) async {
    const editing = ArchitectureDependencyEditing();
    var draft = RuntimeStarter.custom.create(_base);
    for (final type in ArchitectureDependency.values) {
      draft = editing.add(draft, type);
    }
    final source = draft.architecture.roles.first.id;
    final postgres = draft.architecture.components.first.id;
    draft = editing.connect(draft, source, postgres);
    await _show(tester, draft, const BoardLayout.empty());
    final unique = <BoardSilhouette>{};
    for (final component in draft.architecture.components) {
      final card = tester.widget<Material>(_key('board-shape:${component.id}'));
      final outline = card.shape! as BoardNodeBorder;
      unique.add(outline.shape);
      for (final size in BoardCardSize.values) {
        final rect = const Offset(54, 37) & size.extent;
        final path = outline.getOuterPath(rect);
        expect(path.contains(rect.center), isTrue);
        final point = outline.shape.anchor(rect, rect.topRight);
        expect(path.contains(Offset.lerp(point, rect.center, .01)!), isTrue);
        expect(path.contains(Offset.lerp(rect.center, point, 1.02)!), isFalse);
      }
    }
    expect(unique, hasLength(ArchitectureDependency.values.length));
    expect(
      unique,
      containsAll([
        BoardSilhouette.cache,
        BoardSilhouette.database,
        BoardSilhouette.broker,
        BoardSilhouette.gateway,
      ]),
    );
    expect(_scene(tester).graph.relationsOf(postgres).single.source, source);
    await _tap(tester, _key('board-node:$postgres'));
    expect(_scene(tester).selected?.id, postgres);
    await _tap(tester, _key('board-inspector-quick'));
    expect(_key('board-component-name:$postgres'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.escape);
    expect(_board(tester).snapshot.blueprint, same(draft));
    expect(tester.takeException(), isNull);
  });

  testWidgets('折叠后右键浏览不展开，选中同一对象、请求编辑或新建关系时展开', (tester) async {
    final draft = RuntimeStarter.browserGateway.create(_base);
    final id = draft.architecture.roles.first.id;
    await _show(tester, draft, const BoardLayout.empty());
    final toggle = _key('board-toggle-inspector');
    final handle = _key('board-resize-inspector');
    await _tap(tester, _key('board-node:$id'));
    final before = tester.getCenter(handle).dx;
    await tester.drag(handle, const Offset(-85, 0));
    await tester.pumpAndSettle();
    expect(tester.getCenter(handle).dx, closeTo(before - 85, 1));
    await _tap(tester, toggle);
    expect(handle, findsNothing);
    await _rightClick(tester, id);
    expect(handle, findsNothing);
    await _press(tester, LogicalKeyboardKey.escape);
    await _tap(tester, _key('board-node:$id'));
    expect(tester.getCenter(handle).dx, closeTo(before - 85, 1));
    await _tap(tester, toggle);
    await _tap(tester, _key('board-reopen-inspector'));
    await tester.tap(handle);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(handle);
    await tester.pumpAndSettle();
    expect(tester.getCenter(handle).dx, closeTo(before, 1));
    await _tap(tester, toggle);
    await _tap(tester, _key('board-add-relation'));
    expect(handle, findsOneWidget);
    expect(_board(tester).snapshot.blueprint, same(draft));
    expect(_board(tester).canUndo, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('起点切换保留独立编辑，补全入口后采用预设并继续快改', (tester) async {
    tester.view.physicalSize = const Size(1240, 1280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    BlueprintDocument? applied;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RuntimeStarterPicker(
              source: _base,
              hasExistingDesign: false,
              onApply: (draft, {required replace}) => applied = draft,
            ),
          ),
        ),
      ),
    );
    await _tap(tester, find.text('其他可运行起点'));
    Future<void> choose(String key) async {
      await tester.ensureVisible(_key(key));
      await _tap(tester, _key(key));
    }

    await choose('runtime-example:workspace');
    await tester.enterText(_key('example-service-name'), '编辑入口');
    await tester.enterText(_key('example-worker-name'), '文档协作');
    await choose('example-transport:websocket');
    await choose('use-runtime-example');
    expect(_key('example-error'), findsOneWidget);
    expect(applied, isNull);
    await choose('example-transport:tcp');
    await choose('runtime-example:sharedContent');
    await choose('runtime-example:workspace');
    await choose('use-runtime-example');
    final draft = applied!;
    expect(draft.architecture.roles.map((r) => r.name), ['编辑入口', '文档协作']);
    final endpoint = draft.architecture.endpoints.single;
    expect(endpoint.attributes['transport'], 'tcp');
    await _show(tester, draft, const BoardLayout.empty());
    final id = draft.architecture.roles.first.id;
    await _tap(tester, _key('board-node:$id'));
    await _press(tester, LogicalKeyboardKey.f2);
    final port = _key('board-quick-port:${endpoint.id}');
    await tester.enterText(_key('board-quick-name:$id'), '新入口');
    await tester.enterText(port, '65536');
    await _tap(tester, _key('board-quick-save'));
    expect(find.text('请填 0–65535'), findsOneWidget);
    expect(_board(tester).snapshot.blueprint, same(draft));
    await tester.enterText(port, '7010');
    await _tap(tester, _key('board-quick-save'));
    final result = _board(tester).snapshot.blueprint.architecture;
    expect(result.roles.first.name, '新入口');
    expect(result.endpoints.single.id, endpoint.id);
    expect(
      result.endpoints.single.attributes['bind'],
      containsPair('port', 7010),
    );
    expect(
      result.links.single.toJson(),
      draft.architecture.links.single.toJson(),
    );
    _board(tester).onUndo();
    await tester.pumpAndSettle();
    expect(_board(tester).snapshot.blueprint, same(draft));
    expect(_board(tester).canUndo, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('右键子菜单和侧栏能够跳转、取消快改、沿 Kafka 关系编辑组件', (tester) async {
    final draft = RuntimeStarter.browserGateway.create(_base);
    final id = draft.architecture.roles.first.id;
    final broker = draft.architecture.components.single.id;
    await _show(tester, draft, const BoardLayout.empty());
    await _rightClick(tester, id);
    await _tap(tester, _key('board-context-configure'));
    await _tap(tester, _key('board-context-network'));
    expect(_scene(tester).selected?.section, BoardSection.network);
    await _tap(tester, _key('board-inspector-quick'));
    await tester.enterText(_key('board-quick-name:$id'), '不应用');
    await _press(tester, LogicalKeyboardKey.escape);
    expect(_board(tester).canUndo, isFalse);
    await _tap(tester, _key('board-inspector-related'));
    final query = _key('board-neighbor-query');
    await tester.enterText(query, 'unknown');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的关系'), findsOneWidget);
    await tester.enterText(query, 'kafka');
    await tester.pumpAndSettle();
    final edge = _scene(tester).graph.relationsOf(id).single;
    await _tap(tester, _key('board-neighbor:${edge.visualId}:1:$broker'));
    expect(_scene(tester).selected?.id, broker);
    expect(_scene(tester).graph.relationsOf(broker), hasLength(1));
    await _rightClick(tester, broker);
    expect(_key('board-context-configure'), findsNothing);
    await _tap(tester, _key('board-context-quick'));
    await tester.enterText(_key('board-component-name:$broker'), '消息中继');
    await _tap(tester, find.text('保存配置'));
    final graph = _board(tester).snapshot.blueprint.architecture;
    expect(graph.components.single.name, '消息中继');
    expect(
      graph.links.single.toJson(),
      draft.architecture.links.single.toJson(),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('节点问题归集监听诊断并跳到对应面板，保留建议', (tester) async {
    final draft = RuntimeStarter.workspace.create(_base);
    final id = draft.architecture.roles.first.id;
    final endpoint = draft.architecture.endpoints.single.id;
    final issue = Diagnostic(
      code: 'TEST-ENDPOINT',
      severity: DiagnosticSeverity.gap,
      path: 'architecture.endpoints.$endpoint.bind.port',
      relatedIds: [endpoint],
      explanation: '请补全监听配置',
      suggestions: const ['请选择未占用的端口。'],
      blocking: true,
    );
    final blocker = GenerationReadinessIssue(
      GenerationReadinessArea.architecture,
      issue.explanation,
      diagnostic: issue,
    );
    await _show(
      tester,
      draft,
      const BoardLayout.empty(),
      readiness: GenerationReadiness(blockers: [blocker, blocker]),
    );
    await _tap(tester, _key('board-node:$id'));
    expect(_scene(tester).graph.nodeForTarget(id)!.issues, hasLength(1));
    await _tap(tester, _key('board-inspector-issues'));
    expect(find.text('待补全 · 请补全监听配置'), findsOneWidget);
    await _tap(tester, _key('board-diagnostic:0'));
    expect(_scene(tester).selected?.id, endpoint);
    expect(_scene(tester).selected?.section, BoardSection.network);
    expect(find.text('请选择未占用的端口。'), findsOneWidget);
    tester.view.physicalSize = const Size(800, 600);
    await tester.pumpAndSettle();
    final viewport = tester.getRect(find.byType(ArchitectureBoardScene));
    expect(
      tester.getRect(_key('board-node:$id')).right,
      lessThan(viewport.right - _scene(tester).rightInset),
    );
    expect(_key('board-inspector-hint').hitTestable(), findsOneWidget);
    await _tap(tester, _key('board-inspector-quick'));
    expect(_key('board-quick-port:$endpoint'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.escape);
    await _tap(tester, _key('board-problem:$id'));
    expect(_key('board-diagnostic:0'), findsOneWidget);
    expect(_board(tester).canUndo, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('右键已选节点时保留多选，并仅显示适合整组的操作', (tester) async {
    final draft = RuntimeStarter.workspace.create(_base);
    final id = draft.architecture.roles.first.id;
    await _show(tester, draft, const BoardLayout.empty());
    await _tap(tester, _key('board-node:$id'));
    await _press(tester, LogicalKeyboardKey.keyA, control: true);
    final ids = _scene(tester).selectedNodes;
    expect(ids.length, greaterThan(1));
    await _rightClick(tester, id);
    expect(_key('board-context-quick'), findsNothing);
    expect(_key('board-context-remove'), findsNothing);
    await _tap(tester, _key('board-context-arrange'));
    await _tap(tester, _key('board-context-column'));
    expect(_scene(tester).selectedNodes, ids);
    expect(_board(tester).canUndo, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('查找结果只批选节点，支持追加和逐个移出，窄窗口保留文字全选', (tester) async {
    var design = _base;
    for (var i = 0; i < 11; i++) {
      design = const ServiceDesignEditing().add(
        design,
        ServiceRuntimeLocation.local,
      );
    }
    await _show(tester, design, const BoardLayout.empty(), width: 800);
    final initial = _board(tester).snapshot;
    await _tap(tester, find.byTooltip('查找架构对象'));
    final query = _key('board-find-query');
    await tester.enterText(query, 'service1');
    await _press(tester, LogicalKeyboardKey.keyA, control: true);
    final field = tester.widget<EditableText>(
      find.descendant(of: query, matching: find.byType(EditableText)),
    );
    expect(
      field.controller.selection.textInside(field.controller.text),
      'service1',
    );
    expect(_scene(tester).selectedNodes, isEmpty);
    expect(find.text('选中 3 个节点'), findsOneWidget);
    await _tap(tester, _key('board-find-select-nodes'));
    const matches = {_first, 'role.service10', 'role.service11'};
    expect(_scene(tester).selectedNodes, matches);
    expect(_scene(tester).selected, isNull);
    final viewport = tester.getRect(find.byType(ArchitectureBoardScene));
    for (final id in matches) {
      final card = tester.getCenter(_key('board-node:$id'));
      expect(card.dx, lessThan(viewport.right - _scene(tester).rightInset));
    }
    await _tap(tester, _key('board-selection-find'));
    await tester.enterText(query, _second);
    await tester.pumpAndSettle();
    await _tap(tester, _key('board-find-add-nodes'));
    expect(_scene(tester).selectedNodes, {...matches, _second});
    await _tap(tester, _key('board-selection-find'));
    await tester.enterText(query, _first);
    await tester.pumpAndSettle();
    await _tap(tester, _key('board-find-exclude:$_first'));
    expect(_scene(tester).selectedNodes, {
      'role.service10',
      'role.service11',
      _second,
    });
    for (final id in matches.skip(1)) {
      await _tap(tester, _key('board-selection-exclude:$id'));
    }
    expect(_scene(tester).selectedNodes, isEmpty);
    expect(_scene(tester).selected?.id, _second);
    expect(_board(tester).snapshot, initial);
    expect(_board(tester).canUndo, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('画板全选、整理及重复整理只生成一次布局修改，支持撤销重做和固定位置', (tester) async {
    final design = RuntimeStarter.distributed.create(_base);
    final ids = design.architecture.roles.map((role) => role.id).toList();
    final first = ids.first;
    final layout = BoardLayout(
      {first: const Offset(80, 430)},
      fixedNodes: {first},
      display: BoardDisplay(sizes: {first: BoardCardSize.compact}),
    );
    await _show(tester, design, layout);
    final original = _board(tester).snapshot;
    final all = _scene(tester).graph.positions.keys.toSet();
    expect(all.length, greaterThan(ids.length));
    await _tap(tester, _key('board-node:$first'));
    await _press(tester, LogicalKeyboardKey.keyA, control: true);
    expect(_scene(tester).selectedNodes, all);
    expect(_board(tester).snapshot, original);
    await _tap(tester, _key('board-arrange:row'));
    final row = _board(tester).snapshot;
    expect(row.blueprint, same(design));
    final arranged = _scene(tester).graph;
    final sorted = all.toList()
      ..sort(
        (a, b) =>
            arranged.positions[a]!.dx.compareTo(arranged.positions[b]!.dx),
      );
    expect(arranged.fixedNodes, {first});
    expect(arranged.cardSize(first), BoardCardSize.compact);
    for (var i = 1; i < sorted.length; i++) {
      final previous = sorted[i - 1];
      final next = arranged.positions[sorted[i]]!;
      final rect = arranged.positions[previous]! & arranged.sizeOf(previous);
      expect(next.dx - rect.right, 48);
      expect(next.dy, rect.top);
    }
    await _tap(tester, _key('board-arrange:row'));
    expect(_board(tester).snapshot, row);
    await _press(tester, LogicalKeyboardKey.keyZ, control: true);
    expect(_board(tester).snapshot, original);
    expect(_board(tester).canUndo, isFalse);
    await _press(tester, LogicalKeyboardKey.keyY, control: true);
    expect(_board(tester).snapshot, row);
    await _tap(tester, _key('board-arrange:column'));
    expect(
      _scene(tester).graph.positions.values.map((p) => p.dx).toSet(),
      hasLength(1),
    );
    await _tap(tester, _key('board-arrange:grid'));
    final packed = _scene(tester).graph;
    expect(
      packed.positions.values.map((p) => p.dx).toSet().length,
      greaterThan(1),
    );
    expect(
      packed.positions.values.map((p) => p.dy).toSet().length,
      greaterThan(1),
    );
    await _tap(tester, _key('board-selection-fixed'));
    expect(_scene(tester).graph.fixedNodes, all);
    expect(_board(tester).snapshot.blueprint, same(design));
    await _tap(tester, _key('board-selection-clear'));
    expect(_scene(tester).selectedNodes, isEmpty);
    expect(_scene(tester).selected, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('整理后缩窄窗口和撤销时仍看得到选区，手动缩放后不再自动适配', (tester) async {
    var design = _base;
    for (var i = 0; i < 4; i++) {
      design = const ServiceDesignEditing().add(
        design,
        ServiceRuntimeLocation.local,
      );
    }
    await _show(
      tester,
      design,
      BoardLayout({
        for (var i = 1; i <= 4; i++) 'role.service$i': Offset(1000.0 * i, 0),
      }),
    );
    await _tap(tester, find.byTooltip('查找架构对象'));
    await _tap(tester, _key('board-find-select-nodes'));
    final selection = _scene(tester).selectedNodes;
    final first = _key('board-node:$_first');
    final originalWidth = tester.getSize(first).width;
    final group = tester.getRect(first);
    await _tap(tester, _key('board-selection-item:$_first'));
    expect(_scene(tester).selectedNodes, selection);
    expect(tester.getRect(first).width, greaterThan(group.width));
    expect(tester.getRect(first).width, closeTo(originalWidth, .01));
    await _press(tester, LogicalKeyboardKey.keyF);
    expect(tester.getRect(first).width, closeTo(group.width, .01));
    expect(_board(tester).canUndo, isFalse);
    await _tap(tester, _key('board-arrange:grid'));
    final camera = tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!;
    final wide = camera.value.getMaxScaleOnAxis();
    tester.view.physicalSize = const Size(800, 600);
    await tester.pumpAndSettle();
    final viewport = tester.getRect(find.byType(ArchitectureBoardScene));
    final available = viewport.right - _scene(tester).rightInset;
    void visible() {
      for (final id in _scene(tester).selectedNodes) {
        final card = tester.getRect(_key('board-node:$id'));
        expect(card.left, greaterThanOrEqualTo(viewport.left));
        expect(card.right, lessThanOrEqualTo(available));
        expect(card.top, greaterThanOrEqualTo(viewport.top));
        expect(card.bottom, lessThan(viewport.bottom));
      }
    }

    expect(camera.value.getMaxScaleOnAxis(), lessThan(wide));
    visible();
    await _press(tester, LogicalKeyboardKey.keyZ, control: true);
    visible();
    await _press(tester, LogicalKeyboardKey.keyY, control: true);
    visible();
    await _press(tester, LogicalKeyboardKey.minus);
    final manual = camera.value.clone();
    tester.view.physicalSize = const Size(1100, 760);
    await tester.pumpAndSettle();
    expect(camera.value, manual);
    expect(tester.takeException(), isNull);
  });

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

ArchitectureBoardScene _scene(WidgetTester tester) =>
    tester.widget<ArchitectureBoardScene>(find.byType(ArchitectureBoardScene));

Finder _key(String id) => find.byKey(ValueKey(id));

Future<void> _rightClick(WidgetTester tester, String id) async {
  await tester.tap(
    _key('board-node:$id'),
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  await tester.pumpAndSettle();
}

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
  GenerationReadiness readiness = const GenerationReadiness(),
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
            readiness: readiness,
            serviceAssembly: () =>
                ServiceAssemblyPlan.resolve(snapshot.blueprint),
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
