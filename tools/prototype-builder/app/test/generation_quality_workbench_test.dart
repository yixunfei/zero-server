import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/architecture_board.dart';
import 'package:prototype_builder_app/architecture_board_model.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_builder_app/service_call_editor.dart';
import 'package:prototype_builder_app/workbench_generation_defaults.dart';
import 'package:prototype_domain/prototype_domain.dart';

import '../../packages/prototype-application/test/support/service_process_blueprint.dart'
    show twoProcesses;

const _ttl = 'runtime.cache.redis.ttlMillis';

void main() {
  testWidgets('紧凑工作台从设置菜单进入生成默认方案', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const PrototypeBuilderApp());
    final defaults = find.byKey(const ValueKey('workbench-generation-defaults'));
    expect(defaults, findsNothing);
    await _tap(tester, find.byKey(const ValueKey('workbench-appearance')));
    await _tap(tester, defaults);
    expect(find.byKey(const ValueKey('generation-default:$_ttl')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('本机默认方案可以更新和重新读取', () async {
    final root = await Directory.systemTemp.createTemp('zero-default-scheme-');
    final store = WorkbenchGenerationDefaultsStore(root);
    addTearDown(() async {
      if (await store.file.exists()) await store.file.delete();
      await root.delete();
    });
    await store.save(GenerationDefaultScheme.fromOverrides({_ttl: 120000}));
    expect((await store.load()).values[_ttl]?.value, 120000);
    await store.save(GenerationDefaultScheme.fromOverrides({}));
    expect((await store.load()).values[_ttl]?.value, 60000);
  });

  testWidgets('已有蓝图的默认方案须确认应用，并可通过画板撤销', (tester) async {
    _viewport(tester);
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _tap(tester, find.text('从空白开始'));
    await _tap(tester, find.byKey(const ValueKey('board-empty-add-local')));
    final board = find.byType(ArchitectureBoard);
    BoardSnapshot snapshot() =>
        tester.widget<ArchitectureBoard>(board).snapshot;
    final before = snapshot();
    expect(before.blueprint.architecture.roles, hasLength(1));
    final settings = find.byKey(
      const ValueKey('workbench-generation-defaults'),
    );
    final settingsMenu = find.byKey(const ValueKey('workbench-appearance'));
    final field = find.byKey(const ValueKey('generation-default:$_ttl'));
    await _tap(tester, settingsMenu);
    await _tap(tester, settings);
    await tester.enterText(field, '120000');
    await _tap(tester, find.text('预览应用到当前蓝图'));
    expect(find.text('预览当前蓝图的默认方案'), findsOneWidget);
    expect(snapshot(), before);
    await _tap(tester, find.text('取消').last);
    expect(snapshot(), before);
    await _tap(tester, settingsMenu);
    await _tap(tester, settings);
    await tester.enterText(field, '120000');
    await _tap(tester, find.text('预览应用到当前蓝图'));
    await _tap(tester, find.text('应用到当前蓝图'));
    expect(
      GenerationDefaultScheme.read(snapshot().blueprint)?.values[_ttl]?.value,
      120000,
    );
    final undo = find.byTooltip('撤销画板编辑');
    await _tap(tester, undo);
    expect(snapshot(), before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('首次打开空白画板保留已确认的默认方案和撤销记录', (tester) async {
    _viewport(tester);
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _tap(tester, find.byKey(const ValueKey('workbench-appearance')));
    await _tap(tester, find.byKey(const ValueKey('workbench-generation-defaults')));
    await tester.enterText(
      find.byKey(const ValueKey('generation-default:$_ttl')),
      '120000',
    );
    await _tap(tester, find.text('预览应用到当前蓝图'));
    await _tap(tester, find.text('应用到当前蓝图'));

    await _tap(tester, find.text('从空白开始'));
    final board = find.byType(ArchitectureBoard);
    BlueprintDocument design() =>
        tester.widget<ArchitectureBoard>(board).snapshot.blueprint;
    Object? ttl() => GenerationDefaultScheme.read(design())?.values[_ttl]?.value;
    expect(design().schemaVersion, ModuleInstanceSpec.schemaVersion);
    expect(ttl(), 120000);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(design().schemaVersion, ModuleInstanceSpec.schemaVersion);
    expect(ttl(), 60000);
    expect(tester.takeException(), isNull);
  });

  testWidgets('本机默认方案用于尚未开始的新蓝图', (tester) async {
    _viewport(tester);
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _tap(tester, find.byKey(const ValueKey('workbench-appearance')));
    await _tap(tester, find.byKey(const ValueKey('workbench-generation-defaults')));
    await tester.enterText(
      find.byKey(const ValueKey('generation-default:$_ttl')),
      '120000',
    );
    await _tap(tester, find.text('保存为新蓝图默认'));
    await _tap(tester, find.text('从空白开始'));
    final design = tester.widget<ArchitectureBoard>(
      find.byType(ArchitectureBoard),
    ).snapshot.blueprint;
    expect(GenerationDefaultScheme.read(design)?.values[_ttl]?.value, 120000);
    expect(tester.takeException(), isNull);
  });

  testWidgets('关系表单能搜索接收端、声明新操作并一次保存两条请求', (tester) async {
    _viewport(tester);
    const edit = ServiceOperationLinkEditing();
    final upgraded = const ModuleEditing()
        .previewMigration(twoProcesses())
        .upgraded!;
    final declared = edit.declare(
      upgraded,
      'role.beta',
      SaveOperationContract(
        const BlueprintObject(
          id: 'protocol.first',
          name: '读取索引',
          kind: 'protocol',
          scope: ScopeKind.project,
          attributes: {
            'kind': OperationContract.kind,
            'version': 2,
            'operation': 'index',
            'semantics': 'readOnly',
            'request': [],
            'response': [],
            'errors': [],
          },
        ),
      ),
    );
    BlueprintDocument? next;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ServiceCallFields(
              blueprint: declared.blueprint,
              source: 'role.alpha',
              target: 'role.beta',
              onSaved: (value) => next = value,
            ),
          ),
        ),
      ),
    );
    final legacy = find.byKey(const ValueKey('service-call-semantics'));
    await _tap(tester, legacy);
    await _tap(tester, find.text(ServiceOperationSemantics.singleAttemptWrite.label).last);
    expect(find.textContaining(ServiceOperationSemantics.singleAttemptWrite.description), findsOneWidget);
    final search = find.byKey(const ValueKey('service-call-operation-search'));
    await tester.ensureVisible(search);
    await tester.enterText(search, 'protocol.first');
    await tester.pumpAndSettle();
    await _tap(
      tester,
      find.byKey(ValueKey('service-call-typed:${declared.providePortId}')),
    );
    expect(legacy, findsNothing);
    expect(find.textContaining(ServiceOperationSemantics.singleAttemptWrite.description), findsNothing);
    expect(find.textContaining(ServiceOperationSemantics.readOnly.description), findsOneWidget);
    await _tap(
      tester,
      find.byKey(const ValueKey('service-call-declare-contract')),
    );
    for (final (field, value) in [
      ('id', 'protocol.second'),
      ('name', '读取快照'),
      ('operation', 'snapshot'),
    ]) {
      final input = find.byKey(ValueKey('board-operation-$field'));
      await tester.ensureVisible(input);
      await tester.enterText(input, value);
    }
    await _tap(tester, find.byKey(const ValueKey('board-operation-semantics')));
    await _tap(tester, find.text('只读查询').last);
    await _tap(tester, find.text('保存').last);
    expect(find.textContaining('将保存 2 条关系'), findsOneWidget);
    await _tap(tester, find.text('保存调用'));
    final plan = ServiceAssemblyPlan.resolve(next!);
    expect(plan.calls.map((call) => call.semantics).toSet(), {ServiceOperationSemantics.readOnly});
    expect(plan.calls.map((call) => call.operations.single).toSet(), {
      'protocol.first:2:index',
      'protocol.second:1:snapshot',
    });
    expect(declared.blueprint.architecture.links, isEmpty);
  });

  testWidgets('类型化状态写入按契约显示，保存时绑定提交操作', (tester) async {
    _viewport(tester);
    final base = const ServiceStateEditing().add(
      const ModuleEditing().previewMigration(twoProcesses()).upgraded!,
      owner: 'role.beta',
      name: '写入目标',
    );
    final domain = base.architecture.dataDomains.single;
    final declared = const ServiceOperationLinkEditing().declare(
      base,
      'role.beta',
      SaveOperationContract(BlueprintObject(
        id: 'protocol.writeProbe',
        name: '保存状态',
        kind: 'protocol',
        scope: ScopeKind.project,
        attributes: {
          'kind': OperationContract.kind,
          'version': 1,
          'operation': 'commit',
          'semantics': 'idempotentWrite',
          'request': [
            for (final field in ServiceCallPlan.stateRequestFields.entries)
              {'name': field.key, 'type': field.value.name},
          ],
          'response': [
            for (final field in ServiceCallPlan.stateResponseFields.entries)
              {'name': field.key, 'type': field.value.name},
          ],
          'errors': [],
        },
      )),
    );
    BlueprintDocument? saved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: ServiceCallFields(
        blueprint: declared.blueprint,
        source: 'role.alpha',
        target: 'role.beta',
        onSaved: (value) => saved = value,
      ))),
    ));
    await _tap(tester, find.byKey(const ValueKey('service-call-state')));
    await _tap(tester, find.text(domain.name).last);
    await _tap(tester, find.byKey(ValueKey('service-call-typed:${declared.providePortId}')));
    expect(find.byKey(const ValueKey('service-call-semantics')), findsNothing);
    expect(find.byKey(const ValueKey('service-call-retry-read')), findsNothing);
    expect(find.textContaining(ServiceOperationSemantics.idempotentWrite.description), findsOneWidget);
    await _tap(tester, find.text('保存调用'));
    final call = ServiceAssemblyPlan.resolve(saved!).calls.single;
    expect(call.semantics, ServiceOperationSemantics.idempotentWrite);
    expect(call.typedStateOwner?.operation, PortStateOperation.commit);
    expect(call.typedStateOwner?.domainRef, domain.id);
  });

  testWidgets('确认删除最后的 Kafka 调用时展示部署影响，撤销同时恢复', (tester) async {
    _viewport(tester);
    final linked = const ServiceCallEditing().add(twoProcesses(),
      source: 'role.alpha', target: 'role.beta', operations: ['lookup'],
      transport: ServiceCallTransport.kafka,
      semantics: ServiceOperationSemantics.readOnly);
    final broker = linked.architecture.components.single.id;
    final relation = linked.architecture.links.single.id;
    final base = ServiceContainerSettings(resources: {
      broker: LocalContainerResource(LocalContainerProvider.kafka, port: 29492),
    }).install(linked);
    final initial = (blueprint: base, view: const <String, dynamic>{});
    var snapshot = initial;
    final history = BoardHistory()..synchronize(initial);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, update) => ArchitectureBoard(
        snapshot: snapshot,
        initialTarget: boardTarget(BoardSection.link, relation),
        plan: const CompositionPlan(),
        readiness: const GenerationReadiness(),
        serviceAssembly: () => ServiceAssemblyPlan.resolve(snapshot.blueprint),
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
    ))));
    Future<void> openDelete() async {
      await _tap(tester, find.byKey(const ValueKey('board-remove-link')));
      expect(find.textContaining('同时撤出本地部署选项：$broker'), findsOneWidget);
    }
    await openDelete();
    await _tap(tester, find.text('取消').last);
    expect(snapshot.blueprint, same(base));
    await openDelete();
    await _tap(tester, find.text('删除设计对象'));
    expect(snapshot.blueprint.architecture.links, isEmpty);
    expect(ServiceContainerSettings.read(snapshot.blueprint).resources, isEmpty);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(snapshot.blueprint, same(base));
    expect(ServiceContainerSettings.read(snapshot.blueprint).resources.keys, [broker]);
  });

  for (final ratio in [1.0, 1.5, 2.0]) {
    testWidgets('鼠标及键盘节点菜单和尺寸在 ${(ratio * 96).round()} DPI 布局中正确', (
      tester,
    ) async {
      _viewport(tester, ratio: ratio);
      final base = twoProcesses();
      var layout = (
        blueprint: base,
        view: BoardLayout({
          'role.alpha': const Offset(0, 0),
          'role.beta': const Offset(410, 0),
        }).write({}),
      );
      final before = layout;
      final history = BoardHistory()..synchronize(layout);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => ArchitectureBoard(
                snapshot: layout,
                initialTarget: null,
                plan: const CompositionPlan(),
                readiness: const GenerationReadiness(),
                serviceAssembly: () => ServiceAssemblyPlan.resolve(base),
                canUndo: history.canUndo,
                canRedo: history.canRedo,
                onChanged: (next) {
                  history.record(layout, next);
                  update(() => layout = next);
                },
                onServiceSelected: (_) {},
                onOpenReviewIssue: (_) {},
                onOpenForm: (_) {},
                onReview: () {},
                onUndo: () => update(() => layout = history.undo()!),
                onRedo: () => update(() => layout = history.redo()!),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final beta = find.byKey(const ValueKey('board-node:role.beta'));
      final anchor = tester.getCenter(beta);
      await tester.tapAt(
        anchor,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      final prominent = find.byKey(
        const ValueKey('board-context-size:prominent'),
      );
      final menuCenter = tester.getCenter(prominent);
      expect((menuCenter - anchor).distance, lessThan(320));
      expect(
        const Rect.fromLTWH(0, 0, 1450, 1000).contains(menuCenter),
        isTrue,
      );
      await _tap(tester, prominent);
      final restored = BoardLayout.read(layout.view)!;
      expect(restored.display.sizes, {'role.beta': BoardCardSize.prominent});
      expect(layout.blueprint, same(base));
      await tester.tap(beta);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f10);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('board-context-edit')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await _tap(tester, find.byTooltip('撤销画板编辑'));
      expect(layout, before);
      expect(tester.takeException(), isNull);
    });
  }

  test('Kafka 重合段保留各关系端点，筛选只改变视图', () {
    const calls = ServiceCallEditing();
    var design = twoProcesses();
    for (final operation in ['lookup', 'snapshot']) {
      design = calls.add(
        design,
        source: 'role.alpha',
        target: 'role.beta',
        operations: [operation],
        transport: ServiceCallTransport.kafka,
        semantics: ServiceOperationSemantics.readOnly,
      );
    }
    final graph = BoardGraph.project(
      design.architecture,
      [],
      const BoardLayout.empty(),
    );
    expect(graph.edges, hasLength(4));
    expect(graph.displayEdges, hasLength(2));
    expect(
      graph.displayEdges.first.members.map((edge) => edge.id).toSet(),
      design.architecture.links.map((link) => link.id).toSet(),
    );
    final expanded = graph.displayEdgesFor(design.architecture.links.first.id);
    expect(expanded, hasLength(4));
    expect(expanded.every((edge) => edge.members.isEmpty), isTrue);
    expect(graph.displayEdges, hasLength(2));
    final filtered = graph.withLayout(
      BoardLayout(
        graph.positions,
        display: const BoardDisplay(filter: BoardRelationshipKind.message),
      ),
    );
    expect(filtered.displayEdges, isEmpty);
    expect(filtered.edges, same(graph.edges));
    expect(filtered.relationships, same(graph.relationships));
  });
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void _viewport(WidgetTester tester, {double ratio = 1}) {
  tester.view.physicalSize = const Size(1450, 1000) * ratio;
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}
