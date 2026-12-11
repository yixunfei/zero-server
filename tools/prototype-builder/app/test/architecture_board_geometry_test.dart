import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/architecture_board.dart';
import 'package:prototype_builder_app/architecture_board_model.dart';
import 'package:prototype_builder_app/architecture_board_scene.dart';
import 'package:prototype_builder_app/architecture_board_snap.dart';
import 'package:prototype_domain/prototype_domain.dart';

void main() {
  testWidgets('子图复制显示边界影响，确认一次提交并可撤销', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const first = 'role.service1';
    const second = 'role.service2';
    const third = 'role.service3';
    const services = ServiceDesignEditing();
    const ports = ArchitecturePortEditing();
    const modules = ModuleEditing();
    var design = BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: const ProjectSpec(id: 'board-copy', name: '子图复制'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson(),
      },
    );
    for (var index = 0; index < 3; index++) {
      design = services.add(design, ServiceRuntimeLocation.local);
    }
    design = modules.apply(
      design,
      const AddCacheModule('cache.original', ownerRef: first, name: '缓存'),
      base: design,
    );
    design = modules.apply(
      design,
      ConfigureModule('cache.original', {'runtime.cache.local.maxEntries': 2}),
      base: design,
    );
    const contract = 'protocol.lookup';
    design = ports.apply(
      design,
      SaveOperationContract(
        const BlueprintObject(
          id: contract,
          kind: 'protocol',
          name: '查询',
          scope: ScopeKind.project,
          attributes: {
            'kind': 'operationContract',
            'version': 1,
            'operation': 'lookup',
            'semantics': 'readOnly',
            'request': [],
            'response': [],
            'errors': [],
          },
        ),
      ),
      base: design,
    );
    for (final (id, role, direction, contractRef) in const [
      ('port.send', first, PortDirection.consume, null),
      ('port.receive', second, PortDirection.provide, contract),
      ('port.outside', third, PortDirection.provide, null),
      ('port.cache', 'cache.original', PortDirection.provide, null),
      ('port.call', first, PortDirection.consume, contract),
    ]) {
      design = ports.apply(
        design,
        AddArchitecturePort(
          ArchitecturePort(
            id: id,
            name: id,
            ownerRef: role,
            direction: direction,
            contractRef: contractRef,
          ),
        ),
        base: design,
      );
    }
    for (final (id, target) in const [
      ('link.inside', 'port.receive'),
      ('link.outside', 'port.outside'),
    ]) {
      design = ports.apply(
        design,
        SaveArchitecturePortLink(
          id,
          name: id,
          sourcePortRef: id == 'link.inside' ? 'port.call' : 'port.send',
          targetPortRef: target,
          interaction: PortInteraction.requestResponse,
        ),
        base: design,
      );
    }
    design = ports.apply(
      design,
      ConfigurePortRequest(
        'link.inside',
        PortRequestBinding(650, execution: PortRequestExecution.synchronous),
      ),
      base: design,
    );
    design = ports.apply(
      design,
      const SaveArchitecturePortLink(
        'link.cache',
        name: '借用缓存',
        sourcePortRef: 'port.send',
        targetPortRef: 'port.cache',
        interaction: PortInteraction.resourceAccess,
      ),
      base: design,
    );
    design = ports.apply(
      design,
      const ConfigurePortResource('link.cache', PortResourceBinding.localCache),
      base: design,
    );
    const points = {
      first: Offset(0, 0),
      second: Offset(360, 110),
      third: Offset(720, 0),
    };
    final initial = (
      blueprint: design,
      view: BoardLayout(
        points,
        expandedServices: {first},
        fixedNodes: {first},
      ).write(const {}),
    );
    var snapshot = initial;
    final history = BoardHistory()..synchronize(snapshot);
    final commits = <BoardSnapshot>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => ArchitectureBoard(
              snapshot: snapshot,
              initialTarget: null,
              plan: const CompositionPlan(),
              readiness: const GenerationReadiness(),
              serviceAssembly: () =>
                  ServiceAssemblyPlan.resolve(snapshot.blueprint),
              canUndo: history.canUndo,
              canRedo: history.canRedo,
              onChanged: (next) {
                history.record(snapshot, next);
                commits.add(next);
                setState(() => snapshot = next);
              },
              onServiceSelected: (_) {},
              onOpenReviewIssue: (_) {},
              onOpenForm: (_) {},
              onReview: () {},
              onUndo: () => setState(() => snapshot = history.undo()!),
              onRedo: () => setState(() => snapshot = history.redo()!),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('board-node:$first')));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.byKey(const ValueKey('board-node:$second')));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    Future<void> openPreview() async {
      await tester.tap(find.byTooltip('画板工具'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('board-copy-subgraph')));
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      expect(
        find.descendant(of: dialog, matching: find.text('link.outside')),
        findsOneWidget,
      );
      expect(find.text('副本缓存启动参数'), findsOneWidget);
      final request = find.byKey(
        const ValueKey('board-subgraph-request:link.call1'),
      );
      expect(request, findsOneWidget);
      expect(
        find.descendant(
          of: request,
          matching: find.textContaining('同步等待 · 650 毫秒'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('本地缓存条目上限 2 条'), findsOneWidget);
      expect(find.text('副本本地缓存借用'), findsOneWidget);
      expect(
        find.text('link.call2 → module.role.service4.1 · role.service4'),
        findsOneWidget,
      );
    }

    await openPreview();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(commits, isEmpty);
    await openPreview();
    await tester.tap(find.byKey(const ValueKey('board-confirm-subgraph-copy')));
    await tester.pumpAndSettle();
    expect(commits, hasLength(1));
    final layout = BoardLayout.read(snapshot.view)!;
    expect(layout.fixedNodes, {first});
    expect(layout.expandedServices, {first, 'role.service4'});
    expect(
      layout.positions['role.service5']! - layout.positions['role.service4']!,
      points[second]! - points[first]!,
    );
    final graph = snapshot.blueprint.architecture;
    expect(graph.roles, hasLength(5));
    expect(graph.moduleInstances.last.ownerRef, 'role.service4');
    expect(graph.moduleInstances.last.configuration, {
      'runtime.cache.local.maxEntries': 2,
    });
    final copiedRequest = graph.links.singleWhere(
      (link) => link.id == 'link.call1',
    );
    expect(copiedRequest.refs, [
      'port.role.service4.2',
      'port.role.service5.1',
    ]);
    expect(
      ArchitecturePortLink.read(copiedRequest)!.requestBinding!.execution,
      PortRequestExecution.synchronous,
    );
    final copiedAccess = ArchitecturePortLink.read(
      graph.links.singleWhere((link) => link.id == 'link.call2'),
    )!;
    expect(copiedAccess.resourceBinding, PortResourceBinding.localCache);
    expect(copiedAccess.sourcePortRef, 'port.role.service4.1');
    expect(copiedAccess.targetPortRef, 'port.module.role.service4.1.1');
    final scene = tester.widget<ArchitectureBoardScene>(
      find.byType(ArchitectureBoardScene),
    );
    expect(scene.selectedNodes, {'role.service4', 'role.service5'});
    expect(
      find.byKey(const ValueKey('board-node:role.service4')).hitTestable(),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('board-node:role.service5')).hitTestable(),
      findsOneWidget,
    );
    final reopened = const BlueprintCodec().decode(
      const BlueprintCodec().encode(
        BlueprintDocument.fromJson({
          ...snapshot.blueprint.toJson(),
          'editorView': snapshot.view,
        }),
      ),
    );
    expect(
      reopened.architecture.links
          .singleWhere((link) => link.id == 'link.call1')
          .refs,
      copiedRequest.refs,
    );
    expect(BoardLayout.read(reopened.editorView)!.positions, layout.positions);
    await tester.tap(find.byTooltip('撤销画板编辑'));
    await tester.pumpAndSettle();
    expect(snapshot, initial);
    expect(
      find.byKey(const ValueKey('board-node:$first')).hitTestable(),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('board-node:$second')).hitTestable(),
      findsOneWidget,
    );
  });

  test('吸附按视口倍率、邻近距离和布局边界选择目标', () {
    const snap = BoardDragSnap(Rect.fromLTWH(0, 0, 120, 80), [
      Rect.fromLTWH(200, 500, 120, 80),
      Rect.fromLTWH(202, 100, 120, 80),
    ]);
    ({Offset delta, List<Rect> guides}) resolve(double scale, double maxX) =>
        snap.resolve(
          const Offset(197, 100),
          minDelta: const Offset(-500, -500),
          maxDelta: Offset(maxX, 500),
          scale: scale,
        );
    final normal = resolve(1, 500);
    expect(normal.delta, const Offset(202, 100));
    expect(normal.guides, hasLength(2));
    expect(resolve(2, 500).delta, const Offset(197, 100));
    expect(resolve(1, 200).delta, const Offset(197, 100));
  });

  test('固定布局读取版本 1 和 2，并校验版本 3 的固定坐标', () {
    const id = 'role.service1';
    const points = {id: Offset(14, 30)};
    final first = BoardLayout(points).write(const {});
    final second = BoardLayout(points, expandedServices: {id}).write(first);
    expect(BoardLayout.read(first)!.positions, points);
    expect(BoardLayout.read(first)!.fixedNodes, isEmpty);
    expect(BoardLayout.read(second)!.expandedServices, {id});
    final third = BoardLayout(
      points,
      expandedServices: {id},
      fixedNodes: {id},
    ).write(second);
    expect(BoardLayout.read(third)!.fixedNodes, {id});
    expect(BoardLayout.read(third)!.write(const {}), third);
    final raw = third[BoardLayout.viewKey] as Map;
    for (final ids in [
      [id, id],
      ['role.missing'],
    ]) {
      expect(
        BoardLayout.read({
          BoardLayout.viewKey: {...raw, 'fixedNodes': ids},
        }),
        isNull,
      );
    }
  });

  testWidgets('自动排布保留固定坐标、避让展开节点并一次撤销', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const fixed = 'role.service1';
    const movable = 'role.service2';
    const last = 'role.service3';
    const points = {
      fixed: Offset(60, 80),
      movable: Offset(570, 510),
      last: Offset(750, 300),
    };
    const services = ServiceDesignEditing();
    const modules = ModuleEditing();
    var blueprint = BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: const ProjectSpec(id: 'fixed-layout', name: '固定布局'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson(),
      },
    );
    for (var index = 0; index < points.length; index++) {
      blueprint = services.add(blueprint, ServiceRuntimeLocation.server);
    }
    for (final id in ['cache-one', 'cache-two']) {
      blueprint = modules.apply(
        blueprint,
        AddCacheModule(id, ownerRef: fixed, name: id),
        base: blueprint,
      );
    }
    var snapshot = (
      blueprint: blueprint,
      view: BoardLayout(points, expandedServices: {fixed}).write(const {}),
    );
    final history = BoardHistory()..synchronize(snapshot);
    final commits = <BoardSnapshot>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: StatefulBuilder(
            builder: (context, setState) => ArchitectureBoard(
              snapshot: snapshot,
              initialTarget: null,
              plan: const CompositionPlan(),
              readiness: const GenerationReadiness(),
              serviceAssembly: () => ServiceAssemblyPlan.resolve(blueprint),
              canUndo: history.canUndo,
              canRedo: history.canRedo,
              onChanged: (next) {
                history.record(snapshot, next);
                commits.add(next);
                setState(() => snapshot = next);
              },
              onServiceSelected: (_) {},
              onOpenReviewIssue: (_) {},
              onOpenForm: (_) {},
              onReview: () {},
              onUndo: () => setState(() => snapshot = history.undo()!),
              onRedo: () => setState(() => snapshot = history.redo()!),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> choose(String key) async {
      await tester.tap(find.byTooltip('画板工具'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byKey(const ValueKey('board-node:$fixed')));
    await tester.pumpAndSettle();
    await choose('board-toggle-fixed');
    expect(BoardLayout.read(snapshot.view)!.fixedNodes, {fixed});
    expect(find.byTooltip('位置已固定'), findsOneWidget);
    final before = snapshot;
    await choose('board-auto-arrange');
    expect(commits, hasLength(2));
    final arranged = BoardLayout.read(snapshot.view)!;
    expect(arranged.positions[fixed], points[fixed]);
    expect(arranged.expandedServices, {fixed});
    expect(snapshot.blueprint, same(blueprint));
    final scene = tester.widget<ArchitectureBoardScene>(
      find.byType(ArchitectureBoardScene),
    );
    final graph = scene.graph;
    expect(arranged.positions, graph.positions);
    expect(graph.positions[fixed], points[fixed]);
    expect(graph.positions[movable], isNot(points[movable]));
    final reserved = graph.positions[fixed]! & graph.sizeOf(fixed);
    for (final id in [movable, last]) {
      expect(
        reserved.overlaps(graph.positions[id]! & graph.sizeOf(id)),
        isFalse,
      );
    }
    await choose('board-auto-arrange');
    expect(commits, hasLength(2));
    await tester.tap(find.byTooltip('撤销画板编辑'));
    await tester.pumpAndSettle();
    expect(snapshot, before);
    await choose('board-toggle-fixed');
    expect(BoardLayout.read(snapshot.view)!.fixedNodes, isEmpty);
    expect(BoardLayout.read(snapshot.view)!.positions, points);
  });

  testWidgets('画板横竖排切换保留视图与节点选中', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const role = 'role.viewport';
    final blueprint = const ServiceDesignEditing().save(
      const BlueprintDocument(
        project: ProjectSpec(id: 'viewport-probe', name: 'Viewport probe'),
      ),
      ServiceDesign(
        role: const BlueprintObject(
          id: role,
          name: 'Viewport',
          kind: 'role',
          scope: ScopeKind.role,
        ),
        location: ServiceRuntimeLocation.server,
        features: const [],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: ArchitectureBoard(
            snapshot: (blueprint: blueprint, view: const {}),
            initialTarget: null,
            plan: const CompositionPlan(),
            readiness: const GenerationReadiness(),
            serviceAssembly: () => ServiceAssemblyPlan.resolve(blueprint),
            canUndo: false,
            canRedo: false,
            onChanged: (_) => fail('窗口变化不应提交草稿'),
            onServiceSelected: (_) {},
            onOpenReviewIssue: (_) {},
            onOpenForm: (_) {},
            onReview: () {},
            onUndo: () {},
            onRedo: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scene = find.byType(ArchitectureBoardScene);
    final viewer = find.byType(InteractiveViewer);
    TransformationController controller() =>
        tester.widget<InteractiveViewer>(viewer).transformationController!;
    await tester.tap(find.byKey(const ValueKey('board-node:$role')));
    await tester.pumpAndSettle();
    final selected = tester.widget<ArchitectureBoardScene>(scene).selected;
    expect(selected?.id, role);
    final initialScale = controller().value.getMaxScaleOnAxis();
    await tester.tap(find.byTooltip('缩小画板'));
    await tester.pumpAndSettle();
    expect(
      controller().value.getMaxScaleOnAxis(),
      closeTo(initialScale * 0.8, 1e-9),
    );
    final camera = controller().value.storage.toList();
    final wide = tester.getSize(scene);

    tester.view.devicePixelRatio = 1.5;
    await tester.pumpAndSettle();
    expect(tester.getSize(scene).height, lessThan(wide.height));
    expect(controller().value.storage, orderedEquals(camera));
    expect(tester.widget<ArchitectureBoardScene>(scene).selected, selected);

    tester.view.devicePixelRatio = 1;
    await tester.pumpAndSettle();
    expect(tester.getSize(scene), wide);
    expect(controller().value.storage, orderedEquals(camera));
    expect(tester.widget<ArchitectureBoardScene>(scene).selected, selected);
  });

  testWidgets('小地图点击、拖动和方向键仅移动视口', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const first = 'role.service1';
    const second = 'role.service2';
    const services = ServiceDesignEditing();
    var blueprint = const BlueprintDocument(
      project: ProjectSpec(id: 'minimap-probe', name: '小地图验收'),
    );
    for (var i = 0; i < 2; i++) {
      blueprint = services.add(blueprint, ServiceRuntimeLocation.server);
    }
    final view = BoardLayout(const {
      first: Offset(-900, -400),
      second: Offset(2500, 1800),
    }).write(const {});
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: ArchitectureBoard(
            snapshot: (blueprint: blueprint, view: view),
            initialTarget: null,
            plan: const CompositionPlan(),
            readiness: const GenerationReadiness(),
            serviceAssembly: () => ServiceAssemblyPlan.resolve(blueprint),
            canUndo: false,
            canRedo: false,
            onChanged: (_) => fail('视口导航不应提交设计或布局'),
            onServiceSelected: (_) {},
            onOpenReviewIssue: (_) {},
            onOpenForm: (_) {},
            onReview: () {},
            onUndo: () {},
            onRedo: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scene = find.byType(ArchitectureBoardScene);
    final viewer = find.byType(InteractiveViewer);
    final camera = tester
        .widget<InteractiveViewer>(viewer)
        .transformationController!;
    Offset center() =>
        camera.toScene(tester.getSize(viewer).center(Offset.zero));
    await tester.tap(find.byKey(const ValueKey('board-node:$first')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('放大画板'));
    await tester.pumpAndSettle();
    final scale = camera.value.getMaxScaleOnAxis();
    final selected = tester.widget<ArchitectureBoardScene>(scene).selected;
    final before = center();
    final toggle = find.byKey(const ValueKey('board-toggle-minimap'));
    final map = find.byKey(const ValueKey('board-minimap-surface'));
    expect(map, findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    final mapRect = tester.getRect(map);
    await tester.tapAt(mapRect.center + const Offset(30, 23));
    await tester.pumpAndSettle();
    final clicked = center();
    expect(clicked.dx, greaterThan(before.dx));
    expect(clicked.dy, greaterThan(before.dy));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    final keyed = center();
    expect(keyed.dx, lessThan(clicked.dx));
    expect(keyed.dy, closeTo(clicked.dy, 1e-6));
    await tester.dragFrom(
      mapRect.center + const Offset(20, 22),
      const Offset(-56, -38),
    );
    await tester.pumpAndSettle();
    final dragged = center();
    expect(dragged.dx, lessThan(clicked.dx));
    expect(dragged.dy, lessThan(clicked.dy));
    expect(camera.value.getMaxScaleOnAxis(), scale);
    expect(tester.widget<ArchitectureBoardScene>(scene).selected, selected);

    tester.view.devicePixelRatio = 1.5;
    await tester.pumpAndSettle();
    expect(map, findsOneWidget);
    expect(
      tester.getRect(scene).contains(tester.getRect(map).bottomRight),
      isTrue,
    );
    expect(camera.value.getMaxScaleOnAxis(), scale);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(map, findsNothing);
  });

  testWidgets('组拖动吸附一次提交，Escape 取消吸附预览', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const first = 'role.service1';
    const second = 'role.service2';
    const anchor = 'role.service3';
    const initial = {
      first: Offset(0, 0),
      second: Offset(0, 210),
      anchor: Offset(410, 0),
    };
    const services = ServiceDesignEditing();
    var blueprint = const BlueprintDocument(
      project: ProjectSpec(id: 'snap-probe', name: '拖动吸附验收'),
    );
    for (var i = 0; i < 3; i++) {
      blueprint = services.add(blueprint, ServiceRuntimeLocation.server);
    }
    final commits = <BoardSnapshot>[];
    BoardSnapshot snapshot = (
      blueprint: blueprint,
      view: BoardLayout(initial).write(const {}),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: StatefulBuilder(
            builder: (context, setState) => ArchitectureBoard(
              snapshot: snapshot,
              initialTarget: null,
              plan: const CompositionPlan(),
              readiness: const GenerationReadiness(),
              serviceAssembly: () => ServiceAssemblyPlan.resolve(blueprint),
              canUndo: false,
              canRedo: false,
              onChanged: (next) {
                commits.add(next);
                setState(() => snapshot = next);
              },
              onServiceSelected: (_) {},
              onOpenReviewIssue: (_) {},
              onOpenForm: (_) {},
              onReview: () {},
              onUndo: () {},
              onRedo: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final firstNode = find.byKey(const ValueKey('board-node:$first'));
    final secondNode = find.byKey(const ValueKey('board-node:$second'));
    await tester.tap(firstNode);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(secondNode);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    final scene = find.byType(ArchitectureBoardScene);
    expect(tester.widget<ArchitectureBoardScene>(scene).selectedNodes, {
      first,
      second,
    });
    final toggle = find.byKey(const ValueKey('board-toggle-snap'));
    expect(tester.widget<IconButton>(toggle).isSelected, isFalse);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    final viewer = tester.widget<InteractiveViewer>(
      find.byType(InteractiveViewer),
    );
    final scale = viewer.transformationController!.value.getMaxScaleOnAxis();
    final width = tester
        .widget<ArchitectureBoardScene>(scene)
        .graph
        .sizeOf(first)
        .width;
    final guides = find.byKey(const ValueKey('board-snap-guides'));
    final dx = (410 - width) * scale - 4;
    final drag = await tester.startGesture(tester.getCenter(firstNode));
    await drag.moveBy(Offset(dx, 0));
    await tester.pump();
    expect(guides, findsOneWidget);
    expect(commits, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(guides, findsNothing);
    await drag.up();
    await tester.pumpAndSettle();
    expect(commits, isEmpty);

    await tester.drag(firstNode, Offset(dx, 0));
    await tester.pumpAndSettle();
    expect(guides, findsNothing);
    expect(commits, hasLength(1));
    expect(identical(commits.single.blueprint, blueprint), isTrue);
    final positions = BoardLayout.read(commits.single.view)!.positions;
    expect(positions[first], Offset(410 - width, 0));
    expect(positions[second], Offset(410 - width, 210));
    expect(positions[anchor], initial[anchor]);
  });

  testWidgets('同一位置可选择不同端点的关系，单一命中仍直接选中', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const services = ServiceDesignEditing();
    const calls = ServiceCallEditing();
    const positions = {
      'role.a': Offset(0, 0),
      'role.b': Offset(900, 0),
      'role.c': Offset(0, 0),
      'role.d': Offset(900, 0),
      'role.e': Offset(0, 320),
      'role.f': Offset(900, 320),
    };
    var blueprint = const BlueprintDocument(
      project: ProjectSpec(id: 'overlapping-links', name: '重叠关系验收'),
    );
    for (final role in positions.keys) {
      blueprint = services.save(
        blueprint,
        ServiceDesign(
          role: BlueprintObject(
            id: role,
            name: role,
            kind: 'role',
            scope: ScopeKind.role,
          ),
          location: ServiceRuntimeLocation.server,
          features: const [],
        ),
      );
    }
    for (final (from, to, name) in [
      ('role.a', 'role.b', '第一组查询'),
      ('role.c', 'role.d', '第二组查询'),
      ('role.e', 'role.f', '独立查询'),
    ]) {
      blueprint = calls.add(
        blueprint,
        source: from,
        target: to,
        name: name,
        operations: const ['read'],
        semantics: ServiceOperationSemantics.readOnly,
      );
    }
    final [first, second, independent] = blueprint.architecture.links;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ArchitectureBoard(
            snapshot: (
              blueprint: blueprint,
              view: BoardLayout(positions).write(const {}),
            ),
            initialTarget: null,
            plan: const CompositionPlan(),
            readiness: const GenerationReadiness(),
            serviceAssembly: () => ServiceAssemblyPlan.resolve(blueprint),
            canUndo: false,
            canRedo: false,
            onChanged: (_) => fail('选择重叠关系不应提交草稿'),
            onServiceSelected: (_) {},
            onOpenReviewIssue: (_) {},
            onOpenForm: (_) {},
            onReview: () {},
            onUndo: () {},
            onRedo: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    BoardTarget? selected() => tester
        .widget<ArchitectureBoardScene>(find.byType(ArchitectureBoardScene))
        .selected;
    Rect card(String id) =>
        tester.getRect(find.byKey(ValueKey(('board-node-view', id))));
    Offset line(String source, String target) {
      final from = card(source);
      final to = card(target);
      return Offset(from.right + (to.left - from.right) * 0.2, from.center.dy);
    }

    final point = line('role.a', 'role.b');
    final title = find.text('此处的重叠关系');
    final firstResult = find.byKey(ValueKey('board-find:${first.id}'));
    final secondResult = find.byKey(ValueKey('board-find:${second.id}'));
    await tester.tapAt(point);
    await tester.pumpAndSettle();
    expect(title, findsOneWidget);
    expect(firstResult, findsOneWidget);
    expect(secondResult, findsOneWidget);
    expect(find.byKey(ValueKey('board-find:${independent.id}')), findsNothing);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(selected(), isNull);

    await tester.tapAt(point, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看重叠关系（2）'));
    await tester.pumpAndSettle();
    expect(title, findsOneWidget);
    await tester.tap(secondResult);
    await tester.pumpAndSettle();
    expect(selected(), boardTarget(BoardSection.link, second.id));
    await tester.tapAt(line('role.e', 'role.f'));
    await tester.pumpAndSettle();
    expect(title, findsNothing);
    expect(selected(), boardTarget(BoardSection.link, independent.id));
  });

  testWidgets('拉线到空白处确认后创建目标，取消保留设计', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const roleId = 'role.service1';
    const source = ArchitecturePort(
      id: 'port.source',
      name: '请求',
      ownerRef: roleId,
      direction: PortDirection.consume,
    );
    final legacy = const ServiceDesignEditing().add(
      BlueprintDocument(
        project: const ProjectSpec(id: 'drop-target', name: '目标草稿验收'),
        extensions: {
          RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson(),
        },
      ),
      ServiceRuntimeLocation.local,
    );
    final upgraded = const ModuleEditing().previewMigration(legacy).upgraded!;
    final blueprint = const ArchitecturePortEditing().apply(
      upgraded,
      AddArchitecturePort(source),
      base: upgraded,
    );
    final original = (
      blueprint: blueprint,
      view: BoardLayout(
        const {roleId: Offset.zero},
        expandedServices: const {roleId},
      ).write(const {}),
    );
    BoardSnapshot snapshot = original;
    final changes = <BoardSnapshot>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => ArchitectureBoard(
              snapshot: snapshot,
              initialTarget: null,
              plan: const CompositionPlan(),
              readiness: const GenerationReadiness(),
              serviceAssembly: () =>
                  ServiceAssemblyPlan.resolve(snapshot.blueprint),
              canUndo: changes.isNotEmpty,
              canRedo: false,
              onChanged: (next) => setState(() {
                changes.add(next);
                snapshot = next;
              }),
              onServiceSelected: (_) {},
              onOpenReviewIssue: (_) {},
              onOpenForm: (_) {},
              onReview: () {},
              onUndo: () => setState(() {
                changes.removeLast();
                snapshot = original;
              }),
              onRedo: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final connector = find.byKey(const ValueKey('board-port-wire:port.source'));
    final viewer = find.byType(InteractiveViewer);
    final drop = tester.getTopLeft(viewer) + const Offset(660, 205);
    Future<void> dragToBlank() async {
      await tester.dragFrom(
        tester.getCenter(connector),
        drop - tester.getCenter(connector),
      );
      await tester.pumpAndSettle();
      expect(find.text('创建端口关系的目标草稿'), findsOneWidget);
    }

    await dragToBlank();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
    await dragToBlank();
    await tester.enterText(
      find.byKey(const ValueKey('board-port-target-name')),
      '查询目标',
    );
    await tester.tap(find.byKey(const ValueKey('board-port-save')));
    await tester.pumpAndSettle();
    expect(changes, hasLength(1));
    final link = ArchitecturePortLink.read(
      snapshot.blueprint.architecture.links.single,
    )!;
    final target = snapshot.blueprint.architecture.roles.last;
    expect(link.sourcePortRef, source.id);
    expect(snapshot.blueprint.architecture.ports.last.ownerRef, target.id);
    expect(target.name, '查询目标');
    expect(BoardLayout.read(snapshot.view)!.positions[target.id], isNotNull);
    expect(
      tester
          .widget<ArchitectureBoardScene>(find.byType(ArchitectureBoardScene))
          .selected
          ?.id,
      link.object.id,
    );
    await tester.tap(find.byTooltip('撤销画板编辑'));
    await tester.pumpAndSettle();
    expect(identical(snapshot.blueprint, blueprint), isTrue);
    expect(changes, isEmpty);
  });

  testWidgets('无关卡片移到边标签上时重排标签并保留连线命中', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const source = 'role.a';
    const target = 'role.b';
    const blocker = 'role.blocker';
    const services = ServiceDesignEditing();
    var blueprint = const BlueprintDocument(
      project: ProjectSpec(id: 'label-collision', name: 'Label collision'),
    );
    for (final role in [source, target, blocker]) {
      blueprint = services.save(
        blueprint,
        ServiceDesign(
          role: BlueprintObject(
            id: role,
            name: role,
            kind: 'role',
            scope: ScopeKind.role,
          ),
          location: ServiceRuntimeLocation.server,
          features: const [],
        ),
      );
    }
    blueprint = const ServiceCallEditing().add(
      blueprint,
      source: source,
      target: target,
      operations: const ['read'],
      semantics: ServiceOperationSemantics.readOnly,
    );
    final link = blueprint.architecture.links.single;
    var layout = BoardLayout(const {
      source: Offset.zero,
      target: Offset(900, 0),
      blocker: Offset(450, 320),
    });
    final graph = ValueNotifier(
      BoardGraph.project(blueprint.architecture, const [], layout),
    );
    addTearDown(graph.dispose);
    BoardTarget? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: ValueListenableBuilder(
            valueListenable: graph,
            builder: (context, value, _) => ArchitectureBoardScene(
              graph: value,
              selected: null,
              selectedNodes: const {},
              armedSource: null,
              layoutEditable: true,
              onSelect: (target) => selected = target,
              onSelectNodes: (_) {},
              onMove: (positions) {
                layout = layout.withPositions({
                  ...layout.positions,
                  ...positions,
                });
                graph.value = graph.value.withLayout(layout);
              },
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

    final label = find.byKey(ValueKey('board-edge:${link.id}'));
    final blockerHeader = find.byKey(const ValueKey('board-node:$blocker'));
    final blockerView = find.byKey(
      const ValueKey(('board-node-view', blocker)),
    );
    final edgePaint = find
        .descendant(
          of: find.byType(InteractiveViewer),
          matching: find.byWidgetPredicate(
            (widget) => widget is CustomPaint && widget.painter != null,
          ),
        )
        .first;
    final previousPainter = tester.widget<CustomPaint>(edgePaint).painter!;
    final before = tester.getCenter(label);
    final blockerRect = tester.getRect(blockerView);
    final position = before + Offset(0, blockerRect.height * 0.4);
    await tester.drag(blockerHeader, position - blockerRect.center);
    await tester.pumpAndSettle();

    expect(layout.positions[blocker], isNot(const Offset(450, 320)));
    expect(layout.positions[source], Offset.zero);
    expect(layout.positions[target], const Offset(900, 0));
    expect(tester.getRect(blockerView).contains(before), isTrue);
    expect(
      tester.getRect(blockerView).contains(tester.getCenter(label)),
      isFalse,
    );
    expect((tester.getCenter(label) - before).distance, greaterThan(1));
    final painter = tester.widget<CustomPaint>(edgePaint).painter!;
    expect(painter.shouldRepaint(previousPainter), isTrue);
    final paintSize = tester.getSize(edgePaint);
    expect(
      (Canvas canvas) => previousPainter.paint(canvas, paintSize),
      paintsExactlyCountTimes(#drawLine, 2),
    );
    expect(
      (Canvas canvas) => painter.paint(canvas, paintSize),
      paintsExactlyCountTimes(#drawLine, 3),
    );
    await tester.tap(label);
    expect(selected, boardTarget(BoardSection.link, link.id));
  });
}
