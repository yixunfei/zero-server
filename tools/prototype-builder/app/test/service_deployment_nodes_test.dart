import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/architecture_board.dart';
import 'package:prototype_builder_app/blueprint_file_actions.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

void main() {
  testWidgets('画板迁移职责前预览关系和进程预算，取消后原位，确认可撤销和重开', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final json = _partialPlacement().toJson();
    json['schemaVersion'] = ModuleInstanceSpec.schemaVersion;
    const path = ServiceProcessNetworkBudget.maxConnections;
    const codec = BlueprintCodec();
    final base = BlueprintDocument.fromJson(json);
    final input = ServiceProcessNetworkBudget.apply(
      base, 'process.worker', const {path: (value: 7, allowOverride: true)}, base: base,
    );
    final files = _Files(codec.encode(input));
    final store = _Store();
    await tester.pumpWidget(PrototypeBuilderApp(
      fileActions: BlueprintFileActions(store: store, filePicker: files, files: files),
    ));
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    final before = _board(tester).snapshot;
    await _tap(tester, _key('board-node:role.service2'));
    await _tap(tester, _key('board-section:network'));
    final chooser = _key('service-process:role.service2:process.worker');
    Future<void> openMove() async {
      await _tap(tester, chooser);
      await _tap(tester, _key('service-process-option:process.main').last);
    }
    await openMove();
    expect(find.text('预览进程迁移'), findsOneWidget);
    expect(find.text('受影响的关系'), findsOneWidget);
    expect(find.textContaining('迁移前 · 7'), findsOneWidget);
    expect(find.textContaining('迁移后 · 256'), findsOneWidget);
    expect(find.text('生成前还需处理的问题'), findsOneWidget);
    expect(_board(tester).snapshot, before);
    await _tap(tester, find.text('取消迁移'));
    expect(tester.widget<DropdownButton<String>>(chooser).value, 'process.worker');
    expect(_board(tester).snapshot, before);
    await openMove();
    await _tap(tester, find.text('确认迁移'));
    final moved = _board(tester).snapshot;
    expect(moved.blueprint.architecture.links.map((item) => item.toJson()),
        before.blueprint.architecture.links.map((item) => item.toJson()));
    expect(ServiceAssemblyPlan.resolve(moved.blueprint).configurations['role.service2']![path], 256);
    expect(ServiceProcessNetworkBudget.processFor(moved.blueprint.architecture, 'role.service2'), 'process.main');
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot, before);
    await _tap(tester, find.byTooltip('重做画板编辑'));
    expect(_board(tester).snapshot, moved);
    await _tap(tester, find.widgetWithText(FilledButton, '保存草稿'));
    final reopened = codec.decode(codec.encode(store.saved!));
    final expected = codec.decode(codec.encode(moved.blueprint)).architecture;
    expect(reopened.architecture.toJson(), expected.toJson());
    await _tap(tester, find.byTooltip('打开草稿'));
    await _tap(tester, find.widgetWithText(ListTile, input.project.name));
    expect(_board(tester).snapshot.blueprint.architecture.toJson(),
        expected.toJson());
    expect(tester.takeException(), isNull);
  });

  testWidgets('画板分配运行环境并预览、保存和撤销环境预算', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final json = _partialPlacement().toJson();
    json['schemaVersion'] = ModuleInstanceSpec.schemaVersion;
    (json['architecture'] as Map)['environments'] = [
      const BlueprintObject(
        id: 'environment.lab',
        kind: 'environment',
        name: '联调',
        scope: ScopeKind.environment,
      ).toJson(),
    ];
    const codec = BlueprintCodec();
    final files = _Files(codec.encode(BlueprintDocument.fromJson(json)));
    await tester.pumpWidget(PrototypeBuilderApp(
      fileActions: BlueprintFileActions(store: _Store(), filePicker: files, files: files),
    ));
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, _key('board-toggle-deployment'));
    await _tap(tester, _key('board-projection-process:process.worker'));
    final before = _board(tester).snapshot;
    await _tap(tester, _key('service-process-environment:process.worker'));
    await _tap(tester, find.text('联调 · environment.lab').last);
    final assigned = _board(tester).snapshot;
    expect(assigned.blueprint.architecture.deployments
        .singleWhere((item) => item.id == 'process.worker')
        .attributes[serviceProcessEnvironmentField], 'environment.lab');
    await _tap(tester, _key('configure-environment-network:environment.lab'));
    const path = 'runtime.network.maxInflight';
    const connections = ServiceProcessNetworkBudget.maxConnections;
    final connectionField = find.byKey(const ValueKey(
        ('environment-budget-field', 'environment.lab', connections)));
    await _tap(tester, connectionField);
    await tester.enterText(connectionField, '11');
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(const ValueKey(
        ('environment-budget-allow', 'environment.lab', connections))));
    final field = find.byKey(const ValueKey(('environment-budget-field', 'environment.lab', path)));
    await tester.enterText(field, '5');
    await tester.pumpAndSettle();
    final preview = find.byKey(const ValueKey(('environment-budget-preview', 'role.service2', path)));
    expect(tester.widget<Text>(preview).data, contains('5个 · 目录默认 → 环境'));
    expect(tester.widget<Text>(find.byKey(const ValueKey(
        ('environment-budget-preview', 'role.service2', connections)))).data,
        contains('11个 · 目录默认 → 环境'));
    expect(_board(tester).snapshot, assigned);
    await _tap(tester, _key('save-environment-network:environment.lab'));
    final after = _board(tester).snapshot;
    final reopened = codec.decode(codec.encode(after.blueprint));
    final plan = ServiceAssemblyPlan.resolve(reopened);
    expect(plan.configurations['role.service1']![path], 64);
    expect(plan.configurations['role.service2']![path], 5);
    expect(plan.configurations['role.service1']![connections], 256);
    expect(plan.configurations['role.service2']![connections], 11);
    expect(plan.configurations['role.service2']!.values[connections]!.allowsOverride, isFalse);
    expect(after.view, before.view);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot, assigned);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot, before);
    await _tap(tester, find.byTooltip('重做画板编辑'));
    await _tap(tester, find.byTooltip('重做画板编辑'));
    expect(_board(tester).snapshot, after);
    expect(tester.takeException(), isNull);
  });

  testWidgets('画板进程预算预览、保存、撤销与蓝图编解码沿用稳定作用域', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final design = BlueprintDocument.fromJson({
      ..._partialPlacement().toJson(),
      'schemaVersion': ModuleInstanceSpec.schemaVersion,
    });
    const codec = BlueprintCodec();
    final files = _Files(codec.encode(design));
    await tester.pumpWidget(PrototypeBuilderApp(
      fileActions: BlueprintFileActions(store: _Store(), filePicker: files, files: files),
    ));
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, _key('board-toggle-deployment'));
    final before = _board(tester).snapshot;
    await _tap(tester, _key('board-projection-process:process.worker'));
    await _tap(tester, _key('configure-process-network:process.worker'));
    const path = 'runtime.network.maxInflight';
    const connections = ServiceProcessNetworkBudget.maxConnections;
    final connectionField = find.byKey(const ValueKey(
        ('process-budget-field', 'process.worker', connections)));
    final save = _key('save-process-network:process.worker');
    await _tap(tester, connectionField);
    await tester.enterText(connectionField, '0');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(connectionField, '7');
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(const ValueKey(
        ('process-budget-allow', 'process.worker', connections))));
    final field = find.byKey(const ValueKey(('process-budget-field', 'process.worker', path)));
    await tester.enterText(field, '0');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(field, '3');
    await tester.pumpAndSettle();
    final preview = find.byKey(const ValueKey(('process-budget-preview', 'role.service2', path)));
    expect(tester.widget<Text>(preview).data, contains('3个 · 目录默认 → 进程'));
    expect(tester.widget<Text>(find.byKey(const ValueKey(
        ('process-budget-preview', 'role.service2', connections)))).data,
        contains('7个 · 目录默认 → 进程'));
    expect(_board(tester).snapshot, before);
    await _tap(tester, save);
    final after = _board(tester).snapshot;
    final override = after.blueprint.configuration.singleWhere((item) => item.path == path);
    expect(override.scope, ScopeKind.deployment);
    expect(override.scopeRef, 'process.worker');
    expect(override.value, 3);
    final reopened = codec.decode(codec.encode(after.blueprint));
    final plan = ServiceAssemblyPlan.resolve(reopened);
    expect(plan.configurations['role.service1']![path], 64);
    expect(plan.configurations['role.service2']![path], 3);
    expect(plan.configurations['role.service1']![connections], 256);
    expect(plan.configurations['role.service2']![connections], 7);
    expect(plan.configurations['role.service2']!.values[connections]!.allowsOverride, isFalse);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot, before);
    await _tap(tester, find.byTooltip('重做画板编辑'));
    expect(_board(tester).snapshot, after);
    expect(tester.takeException(), isNull);
  });

  testWidgets('部署投影按显式归属切换，实例组同名可查找，移动进程可撤销', (tester) async {
    tester.view.physicalSize = const Size(1600, 1350);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final json = _partialPlacement().toJson();
    final architecture = json['architecture'] as Map<String, dynamic>;
    architecture['instanceGroups'] = [
      for (final (id, owner, count) in [
        ('replicas.main', 'process.main', 2),
        ('replicas.worker', 'process.worker', 3),
        ('replicas.orphan', 'process.missing', 4),
      ])
        BlueprintObject(
          id: id,
          kind: 'instanceGroup',
          name: '同名副本组',
          scope: ScopeKind.instanceGroup,
          scopeRef: owner,
          refs: [owner],
          attributes: {'deploymentRef': owner, 'count': count},
        ).toJson(),
    ];
    final design = BlueprintDocument.fromJson(json);
    final files = _Files(const BlueprintCodec().encode(design));
    await tester.pumpWidget(
      PrototypeBuilderApp(
        fileActions: BlueprintFileActions(
          store: _Store(),
          filePicker: files,
          files: files,
        ),
      ),
    );
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    final initial = _board(tester).snapshot;
    final toggle = _key('board-toggle-deployment');
    await _tap(tester, toggle);
    expect(_board(tester).snapshot, initial);

    final edge = _key('board-host:id:edge-a');
    final pending = _key('board-host:unassigned');
    final worker = _key('board-projection-process:process.worker');
    final workerGroup = _key('board-projection-group:replicas.worker');
    expect(
      find.descendant(
        of: edge,
        matching: _key('board-projection-process:process.main'),
      ),
      findsOneWidget,
    );
    expect(find.descendant(of: pending, matching: worker), findsOneWidget);
    expect(find.descendant(of: pending, matching: workerGroup), findsOneWidget);
    expect(find.text('部署归属待核对的实例组'), findsOneWidget);

    await _tap(tester, toggle);
    await _tap(tester, find.byTooltip('查找架构对象'));
    await tester.enterText(_key('board-find-query'), 'replicas.worker');
    await tester.pumpAndSettle();
    await _tap(tester, _key('board-find:replicas.worker'));
    expect(tester.widget<ListTile>(workerGroup).selected, isTrue);
    expect(find.text('声明 3 个实例'), findsOneWidget);
    expect(_board(tester).snapshot, initial);

    await _tap(tester, worker);
    await _tap(tester, _key('service-deployment-node:process.worker'));
    await _tap(tester, find.widgetWithText(ActionChip, 'edge-a'));
    await _tap(tester, find.text('保存部署节点'));
    expect(find.descendant(of: edge, matching: worker), findsOneWidget);
    expect(find.descendant(of: edge, matching: workerGroup), findsOneWidget);
    expect(pending, findsNothing);
    final updated = _board(tester).snapshot;
    expect(updated.view, initial.view);
    expect(
      updated.blueprint.architecture.instanceGroups.map(
        (item) => item.toJson(),
      ),
      initial.blueprint.architecture.instanceGroups.map(
        (item) => item.toJson(),
      ),
    );

    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot, initial);
    expect(find.descendant(of: pending, matching: worker), findsOneWidget);
    await _tap(tester, toggle);
    expect(_key('board-node:role.service2'), findsOneWidget);
    expect(_board(tester).snapshot, initial);
    expect(tester.takeException(), isNull);
  });

  testWidgets('部署诊断直达节点配置，同端口冲突可撤销和重做', (tester) async {
    tester.view.physicalSize = const Size(1600, 1020);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final design = _partialPlacement();
    final files = _Files(const BlueprintCodec().encode(design));
    await tester.pumpWidget(
      PrototypeBuilderApp(
        fileActions: BlueprintFileActions(
          store: _Store(),
          filePicker: files,
          files: files,
        ),
      ),
    );
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    final issues = _board(tester).readiness.blockers;
    final missing = issues.singleWhere(
      (item) =>
          item.diagnostic?.code ==
          ServiceAssemblyPlan.processNodeDiagnosticCode,
    );
    expect(missing.diagnostic!.relatedIds, ['process.worker']);
    expect(issues.any((item) => item.message.contains('监听地址重叠')), isTrue);
    await _tap(tester, find.text('设计问题 ${issues.length}'));
    await _tap(tester, find.widgetWithText(ListTile, missing.message));
    await _tap(tester, _key('service-deployment-node:process.worker'));
    final field = _key('service-deployment-node-id');
    final save = find.text('保存部署节点');
    await tester.enterText(field, 'invalid/node');
    await _tap(tester, save);
    expect(find.textContaining('部署节点标识须为'), findsOneWidget);
    expect(
      _board(tester).snapshot.blueprint.architecture.toJson(),
      design.architecture.toJson(),
    );
    expect(find.widgetWithText(ActionChip, 'edge-a'), findsOneWidget);
    await tester.enterText(field, ' Worker-B ');
    await _tap(tester, save);
    final updated = _board(tester);
    expect(updated.readiness.ready, isTrue);
    expect(find.text('部署节点 · worker-b'), findsOneWidget);
    expect(find.textContaining('worker-b ·'), findsWidgets);
    final edited = updated.snapshot.blueprint;
    expect(
      edited.architecture.links.map((link) => link.toJson()),
      design.architecture.links.map((link) => link.toJson()),
    );
    expect(
      edited.architecture.deployments.last.attributes[serviceProcessNodeField],
      'worker-b',
    );

    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).readiness.ready, isFalse);
    expect(
      _board(tester).snapshot.blueprint.architecture.toJson(),
      design.architecture.toJson(),
    );
    await _tap(tester, find.byTooltip('重做画板编辑'));
    expect(_board(tester).readiness.ready, isTrue);
    await _tap(tester, _key('board-node:role.service2'));
    await _tap(tester, _key('board-section:network'));
    await _tap(tester, _key('service-deployment-node:process.worker'));
    await _tap(tester, find.widgetWithText(ActionChip, 'edge-a'));
    await _tap(tester, find.widgetWithText(TextButton, '取消'));
    expect(
      _board(tester).snapshot.blueprint.architecture.toJson(),
      edited.architecture.toJson(),
    );
    expect(tester.takeException(), isNull);
  });
}

BlueprintDocument _partialPlacement() {
  final started = RuntimeStarter.distributed.create(
    const BlueprintDocument(
      project: ProjectSpec(id: 'placement-widget', name: '两台部署机器'),
    ),
  );
  final base = const ServiceCallEditing().remove(
    started,
    started.architecture.links.single.id,
  );
  const edit = ArchitectureDependencyEditing();
  final forward = edit.saveInterface(
    base,
    type: ArchitectureInterface.http,
    source: 'role.service1',
    target: 'role.service2',
    name: '出站 HTTPS',
    protocol: 'HTTPS',
    method: 'GET',
    path: '/status',
    port: 28443,
    listenAddress: '0.0.0.0',
    destination: 'worker.test',
    operation: 'inspect',
    assemble: true,
    returnDirectly: true,
  );
  final reverse = edit.saveInterface(
    forward,
    type: ArchitectureInterface.grpc,
    source: 'role.service2',
    target: 'role.service1',
    name: '反向 gRPC',
    protocol: 'TLS',
    method: 'Inspect',
    service: 'game.v1.Status',
    port: 28443,
    listenAddress: '0.0.0.0',
    destination: 'edge.test',
    operation: 'inspect',
    assemble: true,
    returnDirectly: true,
  );
  final multi = BlueprintDocument.fromJson({
    ...reverse.toJson(),
    'extensions': {
      ...reverse.extensions,
      RuntimeBoundary.extensionKey: RuntimeBoundary.read(
        reverse.extensions,
      )!.copyWith(deployment: ServerDeployment.multipleNodes).toJson(),
    },
  });
  return const ServiceDesignEditing().setProcessNode(
    multi,
    processId: 'process.main',
    nodeId: 'edge-a',
  );
}

Finder _key(String key) => find.byKey(ValueKey(key));
ArchitectureBoard _board(WidgetTester tester) =>
    tester.widget(find.byType(ArchitectureBoard));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

class _Store implements BlueprintDraftStorePort {
  BlueprintDocument? saved;

  @override
  Future<List<BlueprintDraftInfo>> listDrafts() async => [
    if (saved case final draft?)
      BlueprintDraftInfo(id: draft.project.id, name: draft.project.name),
  ];

  @override
  Future<BlueprintDocument?> load(String id) async =>
      saved?.project.id == id ? saved : null;
  @override
  Future<void> save(BlueprintDocument blueprint) async =>
      saved = const BlueprintCodec().decode(const BlueprintCodec().encode(blueprint));
}

class _Files implements BlueprintFilePickerPort, JsonFileAccessPort {
  final String contents;
  const _Files(this.contents);
  @override
  Future<String?> chooseBlueprintToOpen() async => 'deployment.json';
  @override
  Future<String?> chooseJsonToSave(String name) async => null;
  @override
  Future<String?> chooseOutputDirectory() async => null;
  @override
  Future<String?> chooseRepositoryDirectory() async => null;
  @override
  Future<String> read(String path) async => contents;
  @override
  Future<void> write(String path, String value) async =>
      throw UnsupportedError('read-only fixture');
}
