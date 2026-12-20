import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/architecture_board.dart';
import 'package:prototype_builder_app/architecture_board_model.dart';
import 'package:prototype_builder_app/architecture_board_scene.dart';
import 'package:prototype_builder_app/blueprint_file_actions.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

class _Store implements BlueprintStorePort {
  BlueprintDocument? saved;

  @override
  Future<BlueprintDocument?> load(String id) async => saved;

  @override
  Future<void> save(BlueprintDocument blueprint) async {
    const codec = BlueprintCodec();
    saved = codec.decode(codec.encode(blueprint));
  }
}

class _Files implements BlueprintFilePickerPort, JsonFileAccessPort {
  String? exported;
  bool cancelSave = false;
  bool failWrite = false;

  @override
  Future<String?> chooseBlueprintToOpen() async => 'canvas.json';
  @override
  Future<String?> chooseJsonToSave(String name) async =>
      cancelSave ? null : 'canvas.json';
  @override
  Future<String?> chooseOutputDirectory() async => null;
  @override
  Future<String?> chooseRepositoryDirectory() async => null;
  @override
  Future<String> read(String path) async => exported!;
  @override
  Future<void> write(String path, String contents) async {
    if (failWrite) throw StateError('测试写入失败');
    exported = contents;
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _key(String value) => find.byKey(ValueKey(value));

Iterable<String?> _enabledChoices(WidgetTester tester, String label) => tester
    .widget<DropdownButton<String>>(
      find.descendant(
        of: _key(label),
        matching: find.byType(DropdownButton<String>),
      ),
    )
    .items!
    .where((item) => item.enabled)
    .map((item) => item.value);

Future<void> _rightClick(WidgetTester tester, Offset at) async {
  final mouse = await tester.startGesture(
    at,
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  await mouse.up();
  await tester.pumpAndSettle();
}

ArchitectureBoard _board(WidgetTester tester) =>
    tester.widget<ArchitectureBoard>(find.byType(ArchitectureBoard));

BlueprintDocument _relationshipDirectoryDesign({bool sharedHttps = false}) {
  const from = 'role.service1';
  const to = 'role.service2';
  const services = ServiceDesignEditing();
  const interfaces = ArchitectureDependencyEditing();
  var draft = RuntimeStarter.distributed.create(
    const BlueprintDocument(
      project: ProjectSpec(id: 'directory', name: '关系目录'),
    ),
  );
  draft = interfaces.saveInterface(
    draft,
    type: ArchitectureInterface.http,
    source: from,
    target: to,
    name: '并行目录读取接口',
    protocol: sharedHttps ? 'HTTPS' : 'HTTP',
    method: 'GET',
    path: '/catalog',
    port: sharedHttps ? 18559 : 18558,
    assemble: true,
    operation: 'inspect',
  );
  draft = interfaces.saveInterface(
    draft,
    type: ArchitectureInterface.http,
    source: from,
    target: to,
    name: '并行目录读取接口',
    protocol: 'HTTPS',
    method: 'POST',
    path: '/status',
    port: 18559,
    assemble: true,
    operation: 'snapshot',
  );
  draft = interfaces.saveInterface(
    draft,
    type: ArchitectureInterface.grpc,
    source: to,
    target: from,
    name: '回查接入状态',
    protocol: 'TLS',
    method: 'Inspect',
    service: 'game.v1.Gateway',
    port: 18560,
    assemble: true,
    operation: 'inspect',
    returnDirectly: true,
  );
  draft = services.add(draft, ServiceRuntimeLocation.server);
  final local = draft.architecture.roles.last.id;
  draft = services.placeInProcess(
    draft,
    roleId: local,
    processId: 'process.main',
  );
  return const ServiceCallEditing().add(
    draft,
    source: from,
    target: local,
    name: '只在另一对节点出现',
    operations: ['metrics'],
    semantics: ServiceOperationSemantics.readOnly,
  );
}

BlueprintDocument _referenceMappingDraft({required bool ingress}) {
  const editing = ArchitecturePortEditing();
  const services = ServiceDesignEditing();
  const modules = ModuleEditing();
  final boundary = ingress
      ? RuntimeBoundary.localOnline().copyWith(
          gameplay: GameplayLocation.none, state: StateBoundary.remote)
      : RuntimeBoundary.offline();
  var draft = services.add(
    BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: const ProjectSpec(id: 'reference-board', name: '参考图画板'),
      extensions: {RuntimeBoundary.extensionKey: boundary.toJson()},
    ),
    ingress ? ServiceRuntimeLocation.server : ServiceRuntimeLocation.local,
  );
  final service = draft.architecture.roles.single.id;
  final target = ingress ? 'module.reference' : 'cache.reference';
  draft = modules.apply(
    draft,
    ingress
        ? AddPlanningModule(target, ownerRef: service, name: '入口模块')
        : AddCacheModule(target, ownerRef: service, name: 'Cache'),
    base: draft,
  );
  String? contract;
  String? endpoint;
  var source = service;
  if (ingress) {
    draft = services.placeInProcess(
      draft, roleId: service, processId: 'process.main',
    );
    draft = services.configureEndpoint(
      draft, roleId: service, transport: 'kcp', enabled: true,
    );
    endpoint = draft.architecture.endpoints.single.id;
    draft = const ArchitectureDependencyEditing().add(
      draft, ArchitectureDependency.externalClient,
    );
    source = draft.architecture.components.single.id;
    const protocol = BlueprintObject(
      id: 'protocol.reference',
      kind: 'protocol',
      name: '入口协议',
      scope: ScopeKind.project,
      attributes: {
        'kind': OperationContract.kind,
        'version': 2,
        'operation': 'inspect',
        'semantics': 'readOnly',
        'request': [{'name': 'value', 'type': 'integer'}],
        'response': [{'name': 'count', 'type': 'integer'}],
        'errors': ['OUT_OF_RANGE'],
      },
    );
    contract = protocol.id;
    draft = editing.apply(draft, SaveOperationContract(protocol),
      base: draft);
  }
  for (final port in [
    ArchitecturePort(id: 'port.out', name: 'Out',
      ownerRef: source, direction: PortDirection.consume, contractRef: contract),
    ArchitecturePort(id: 'port.in', name: 'In',
      ownerRef: target, direction: PortDirection.provide, contractRef: contract,
      transportBindingRef: endpoint),
  ]) {
    draft = editing.apply(draft, AddArchitecturePort(port), base: draft);
  }
  if (ingress) {
    draft = modules.apply(draft, BindRequestPortModule(target), base: draft);
  }
  return draft;
}

void main() {
  testWidgets('画板迁移 Nacos 后保留端点、材料键和选路', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const edit = ServiceDesignEditing();
    const codec = BlueprintCodec();
    const owner = 'role.service1';
    var legacy = BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: const ProjectSpec(id: 'nacos-migration', name: '发现迁移'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.serverOnly()
            .copyWith(deployment: ServerDeployment.singleMachine).toJson(),
      },
    );
    for (final process in ['process.gate', 'process.query']) {
      legacy = edit.add(legacy, ServiceRuntimeLocation.server);
      final id = legacy.architecture.roles.last.id;
      legacy = edit.placeInProcess(legacy, roleId: id, processId: process);
      legacy = edit.configureEndpoint(legacy, roleId: id, transport: 'tcp', enabled: true);
      legacy = edit.configureNacosDiscovery(legacy, roleId: id, enabled: true);
    }
    legacy = edit.setMaterialAlias(legacy, roleId: owner,
        field: ServiceMaterialReference.discoveryField, alias: 'gate-nacos');
    legacy = const ServiceCallEditing().add(legacy,
        source: owner, target: 'role.service2', operations: ['lookup'],
        transport: ServiceCallTransport.kafka, discoverTarget: true,
        semantics: ServiceOperationSemantics.readOnly);
    final expected = const ServiceFrameworkMigration()
        .preview(legacy, owner, LegacyServiceModule.nacos).accept(legacy);
    final files = _Files()..exported = codec.encode(legacy);
    await tester.pumpWidget(PrototypeBuilderApp(fileActions: BlueprintFileActions(
      store: _Store(), filePicker: files, files: files,
    )));
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, _key('board-node:$owner'));
    await _tap(tester, _key('board-section:capabilities'));
    await _tap(tester, _key('preview-nacos-module-migration:$owner'));
    expect(find.text('材料键 material.gate-nacos'), findsOneWidget);
    expect(find.text('发布端点 endpoint.$owner.tcp'), findsOneWidget);
    expect(find.text('Kafka 选路关系 ${legacy.architecture.links.single.id}'), findsOneWidget);
    await _tap(tester, _key('confirm-nacos-module-migration'));
    expect(_board(tester).snapshot.blueprint.toJson(), expected.toJson());
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot.blueprint.architecture.moduleInstances, isEmpty);
    await _tap(tester, find.byTooltip('重做画板编辑'));
    await _tap(tester, find.byTooltip('导出蓝图或目录'));
    await _tap(tester, find.text('蓝图与组合报告'));
    final reopened = codec.decode(files.exported!);
    final plan = ServiceAssemblyPlan.resolve(reopened);
    expect(plan.discoveryServices, [owner, 'role.service2']);
    expect(plan.discoveredCallTargets, {'role.service2'});
    expect(plan.materialKey('$owner.discovery.credentialsFile'), 'material.gate-nacos');
  });

  testWidgets('画板添加 Nacos 发现并用参考图选择发布节点', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const owner = 'role.service1';
    const module = 'discover';
    const codec = BlueprintCodec();
    const edit = ServiceDesignEditing();
    const dependencies = ArchitectureDependencyEditing();
    var seed = edit.add(
      BlueprintDocument(
        schemaVersion: ModuleInstanceSpec.schemaVersion,
        project: const ProjectSpec(id: 'nacos-publication', name: '发布节点'),
        extensions: {RuntimeBoundary.extensionKey: RuntimeBoundary.serverOnly().toJson()},
      ),
      ServiceRuntimeLocation.server,
    );
    seed = edit.placeInProcess(seed, roleId: owner, processId: 'process.main');
    seed = edit.configureEndpoint(seed, roleId: owner, transport: 'tcp', enabled: true);
    seed = dependencies.add(seed, ArchitectureDependency.nacos);
    final node = seed.architecture.components.single.id;
    seed = dependencies.configureNacosDirectoryTarget(seed, node,
      NacosDirectoryTarget.read({'serverAddr': '127.0.0.1:29848', 'namespace': 'public'}));
    seed = const ArchitecturePortEditing().apply(seed, AddArchitecturePort(
      ArchitecturePort(id: 'port.registry', name: '注册中心',
        ownerRef: node, direction: PortDirection.provide),
    ), base: seed);
    final store = _Store();
    final files = _Files()..exported = codec.encode(seed);
    await tester.pumpWidget(PrototypeBuilderApp(fileActions: BlueprintFileActions(
      store: store, filePicker: files, files: files,
    )));
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, _key('board-node:$owner'));
    await _tap(tester, _key('board-section:capabilities'));
    await _tap(tester, _key('add-nacos-discovery-module:$owner'));
    await tester.enterText(_key('field:new:id'), module);
    await tester.enterText(_key('field:new:name'), '发现');
    await _tap(tester, _key('nacos-discovery-module-save'));
    expect(_board(tester).snapshot.blueprint.architecture.moduleInstances.single.isNacosDiscovery, isTrue);
    await _tap(tester, find.byTooltip('查找架构对象'));
    await tester.enterText(_key('board-find-query'), module);
    await tester.pumpAndSettle();
    await _tap(tester, _key('board-find:$module'));
    await _tap(tester, _key('add-board-port:$module'));
    await tester.enterText(_key('board-port-id'), 'port.publish');
    await tester.enterText(_key('board-port-name'), '发布');
    await _tap(tester, _key('board-port-save'));
    final draft = _board(tester).snapshot.blueprint;
    expect(ServiceAssemblyPlan.resolve(draft).valid, isFalse);

    await _tap(tester, find.byTooltip('画板工具'));
    await _tap(tester, find.text('参考图显式映射'));
    const bounds = {'x': 0, 'y': 0, 'width': 10, 'height': 10};
    final source = jsonEncode({
      'type': 'excalidraw', 'version': 2, 'elements': [
        {...bounds, 'id': 'publisher', 'type': 'text', 'text': 'nacos module'},
        {...bounds, 'id': 'registry', 'type': 'text', 'text': 'Nacos'},
        {...bounds, 'id': 'arrow', 'type': 'arrow',
          'startBinding': {'elementId': 'publisher'},
          'endBinding': {'elementId': 'registry'}},
      ],
    });
    final mapping = jsonEncode({
      'objects': {'publisher': module, 'registry': 'port.registry'},
      'arrows': {'arrow': {
        'linkId': 'link.discovery', 'name': '发布关系', 'interaction': 'resourceAccess',
        'sourcePortRef': 'port.publish', 'resource': {'kind': 'nacosPublication'},
      }},
    });
    await tester.enterText(_key('board-reference-source'), source);
    await _tap(tester, find.text('读取元素'));
    await tester.enterText(_key('board-reference-mapping'), mapping);
    await _tap(tester, find.text('预览参考映射'));
    await _tap(tester, find.text('将写入的对象和关系'));
    expect(find.textContaining('Nacos 发布节点'), findsOneWidget);
    await _tap(tester, find.text('接受参考映射'));
    final selected = _board(tester).snapshot.blueprint;
    final plan = ServiceAssemblyPlan.resolve(selected);
    expect(plan.diagnostics, isEmpty);
    expect(plan.nacosPublications[owner]!.toJson(), {
      'linkRef': 'link.discovery', 'nodeRef': node,
      'serverAddr': '127.0.0.1:29848', 'namespace': 'public',
    });
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot.blueprint, same(draft));
    await _tap(tester, find.byTooltip('重做画板编辑'));
    await _tap(tester, find.text('保存草稿').first);
    expect(codec.encode(store.saved!), codec.encode(selected));
  });

  testWidgets('画板迁移本机 OTLP 后可撤销、导出和重新导入', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const codec = BlueprintCodec();
    const edit = ServiceDesignEditing();
    const owner = 'role.service1';
    final base = const BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: ProjectSpec(id: 'trace-migration', name: '追踪迁移'),
    );
    var legacy = BlueprintDocument.fromJson({
      ...base.toJson(),
      'extensions': {
        RuntimeBoundary.extensionKey: RuntimeBoundary.serverOnly().toJson(),
      },
    });
    for (final name in ['发起职责', '接收职责']) {
      legacy = edit.add(legacy, ServiceRuntimeLocation.server, name: name);
      legacy = edit.placeInProcess(legacy,
          roleId: legacy.architecture.roles.last.id, processId: 'process.main');
    }
    legacy = edit.configureEndpoint(legacy,
        roleId: owner, transport: 'tcp', enabled: true);
    legacy = const ServiceCallEditing().add(legacy,
        source: owner, target: 'role.service2', operations: ['inspect'],
        semantics: ServiceOperationSemantics.readOnly);
    legacy = edit.configureOtlpTrace(legacy, roleId: owner, enabled: true);
    legacy = BlueprintDocument.fromJson({
      ...legacy.toJson(),
      'configuration': [
        const ConfigValue(
          path: serviceTraceEnabledPath,
          type: 'bool',
          value: true,
          source: 'widget',
          scope: ScopeKind.role,
          scopeRef: owner,
        ).toJson(),
      ],
    });
    final expected = const ServiceFrameworkMigration().preview(legacy, owner, LegacyServiceModule.otlp).accept(legacy);
    final original = codec.encode(legacy);
    final files = _Files()..exported = original;
    final store = _Store();
    await tester.pumpWidget(PrototypeBuilderApp(fileActions: BlueprintFileActions(
      store: store, filePicker: files, files: files,
    )));
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, _key('board-node:$owner'));
    await _tap(tester, _key('board-section:capabilities'));

    final open = _key('preview-otlp-module-migration:$owner');
    await _tap(tester, open);
    expect(find.text('$owner.otlpTrace → $owner.otlp-trace'), findsOneWidget);
    expect(find.textContaining('role:$owner:widget'), findsOneWidget);
    await _tap(tester, find.widgetWithText(TextButton, '取消'));
    expect(_board(tester).snapshot.blueprint.architecture.moduleInstances, isEmpty);
    await _tap(tester, open);
    await _tap(tester, _key('confirm-otlp-module-migration'));
    expect(_board(tester).snapshot.blueprint.toJson(), expected.toJson());
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot.blueprint.architecture.moduleInstances, isEmpty);
    await _tap(tester, find.byTooltip('重做画板编辑'));
    expect(_board(tester).snapshot.blueprint.toJson(), expected.toJson());
    expect(files.exported, original);

    await _tap(tester, find.text('保存草稿'));
    expect(store.saved!.architecture.moduleInstances.single.isOtlpTrace, isTrue);
    await _tap(tester, find.byTooltip('导出蓝图或目录'));
    await _tap(tester, find.text('蓝图与组合报告'));
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    final restored = _board(tester).snapshot.blueprint;
    expect(restored.toJson(), expected.toJson());
    expect(ServiceAssemblyPlan.resolve(restored).otlpServices, [owner]);
  });

  Future<void> verifyImportedSubgraph(WidgetTester tester,
      {required bool widelySpaced}) async {
    tester.view.physicalSize = const Size(1400, 980);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const codec = BlueprintCodec();
    const editing = ServiceDesignEditing();
    var destination = editing.add(
      const BlueprintDocument(
        schemaVersion: ModuleInstanceSpec.schemaVersion,
        project: ProjectSpec(id: 'target-board', name: '目标蓝图'),
      ),
      ServiceRuntimeLocation.local,
      name: '原有职责',
    );
    if (widelySpaced) {
      for (var index = 2; index <= 5; index++) {
        destination = editing.add(destination, ServiceRuntimeLocation.local);
      }
      destination = BlueprintDocument.fromJson({
        ...destination.toJson(),
        'editorView': BoardLayout({
          for (var index = 1; index <= 5; index++)
            'role.service$index': Offset(2000.0 * index, 60),
        }).write(const {}),
      });
    }
    final importedId = widelySpaced ? 'role.service6' : 'role.service3';
    var source = const BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: ProjectSpec(id: 'source-board', name: '源蓝图'),
    );
    for (final name in ['导入职责', '略过职责']) {
      source = editing.add(source, ServiceRuntimeLocation.local, name: name);
    }
    source = const ModuleEditing().apply(
      source,
      const AddCacheModule('cache.original',
          ownerRef: 'role.service1', name: '缓存'),
      base: source,
    );
    const ports = ArchitecturePortEditing();
    for (final (id, owner, direction) in const [
      ('port.borrow', 'role.service1', PortDirection.consume),
      ('port.cache', 'cache.original', PortDirection.provide),
    ]) {
      source = ports.apply(
        source,
        AddArchitecturePort(ArchitecturePort(
            id: id, name: id, ownerRef: owner, direction: direction)),
        base: source,
      );
    }
    source = ports.apply(
      source,
      const SaveArchitecturePortLink('link.cache',
          name: '借用缓存',
          sourcePortRef: 'port.borrow',
          targetPortRef: 'port.cache',
          interaction: PortInteraction.resourceAccess),
      base: source,
    );
    source = ports.apply(
      source,
      const ConfigurePortResource('link.cache', PortResourceBinding.localCache),
      base: source,
    );
    final store = _Store();
    final files = _Files()..exported = codec.encode(destination);
    await tester.pumpWidget(PrototypeBuilderApp(
      fileActions: BlueprintFileActions(store: store, filePicker: files, files: files),
    ));
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    final initial = _board(tester).snapshot;
    final sourceText = codec.encode(source);
    files.exported = sourceText;

    Future<void> preview() async {
      await _tap(tester, find.byTooltip('画板工具'));
      await _tap(tester, _key('board-open-import-subgraph'));
      expect(find.text('选择职责 · 源蓝图'), findsOneWidget);
      await _tap(tester, _key('board-import-role:role.service1'));
      await _tap(tester, _key('board-preview-import-subgraph'));
      expect(find.text('role.service1 → $importedId'), findsOneWidget);
    }

    await preview();
    await _tap(tester, find.text('取消'));
    expect(_board(tester).snapshot, initial);
    await preview();
    await _tap(tester, find.text('导入到当前蓝图'));
    final applied = _board(tester).snapshot;
    expect(applied.blueprint.project.id, destination.project.id);
    expect(applied.blueprint.architecture.roles.map((role) => role.name),
        [...destination.architecture.roles.map((role) => role.name), '导入职责 副本']);
    final positions = BoardLayout.read(applied.view)!.positions;
    expect(positions[importedId]!.dx, greaterThan(positions['role.service1']!.dx));
    void expectVisibleSubgraph() {
      final viewport = tester.getRect(find.byType(InteractiveViewer));
      for (final key in [
        if (!widelySpaced) 'board-node:role.service1',
        'board-node:$importedId',
        'board-edge:link.call1',
      ]) {
        final element = _key(key);
        expect(element, findsOneWidget);
        final bounds = tester.getRect(element);
        expect(viewport.contains(bounds.topLeft), isTrue, reason: key);
        expect(viewport.contains(bounds.bottomRight), isTrue, reason: key);
      }
      if (widelySpaced) {
        expect(_key('board-node:role.service1').hitTestable(), findsNothing);
      }
    }
    expectVisibleSubgraph();
    await _tap(tester, find.text('保存草稿').first);
    expect(store.saved?.project.id, 'target-board');
    expect(store.saved?.architecture.roles.map((role) => role.id),
        [...destination.architecture.roles.map((role) => role.id), importedId]);
    expect(files.exported, sourceText);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot, initial);
    await _tap(tester, find.byTooltip('重做画板编辑'));
    expect(_board(tester).snapshot, applied);
    expectVisibleSubgraph();
  }

  testWidgets('从另一份蓝图导入选中的职责，小图显示原职责和导入关系',
      (tester) => verifyImportedSubgraph(tester, widelySpaced: false));
  testWidgets('从另一份蓝图导入选中的职责，大图定位副本和内部关系',
      (tester) => verifyImportedSubgraph(tester, widelySpaced: true));

  Future<void> verifyReferenceMapping(
    WidgetTester tester, {
    required bool ingress,
  }) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const codec = BlueprintCodec();
    final draft = _referenceMappingDraft(ingress: ingress);
    const bounds = {'x': 0, 'y': 0, 'width': 10, 'height': 10};
    final reference = jsonEncode({
      'type': 'excalidraw',
      'version': 2,
      'elements': [
        for (final id in ['source', 'target'])
          {...bounds, 'id': id, 'type': 'text', 'text': id},
        {...bounds, 'id': 'wire', 'type': 'arrow',
          'startBinding': {'elementId': 'source'},
          'endBinding': {'elementId': 'target'}},
        {...bounds, 'id': 'legend', 'type': 'arrow'},
      ],
    });
    final mapping = jsonEncode({
      'objects': {'source': 'port.out', 'target': 'port.in'},
      'arrows': {
        'wire': {
          'linkId': 'link.ref',
          'name': 'Review',
          'interaction': ingress ? 'requestResponse' : 'resourceAccess',
          if (ingress) 'ingress': {'kind': 'listener'}
          else 'resource': {'kind': 'localCache'},
        },
      },
    });
    final store = _Store();
    final files = _Files()..exported = codec.encode(draft);
    await tester.pumpWidget(
      PrototypeBuilderApp(fileActions: BlueprintFileActions(
        store: store, filePicker: files, files: files)),
    );
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    final before = _board(tester).snapshot.blueprint;
    Future<void> preview() async {
      await _tap(tester, find.byTooltip('画板工具'));
      await _tap(tester, find.text('参考图显式映射'));
      await tester.enterText(_key('board-reference-source'), reference);
      await _tap(tester, find.text('读取元素'));
      await tester.enterText(_key('board-reference-mapping'), mapping);
      await _tap(tester, find.text('预览参考映射'));
    }

    await preview();
    expect(find.text('元素 4 · 双端绑定 1 · 待确认 1'), findsOneWidget);
    expect(find.text('保留 1 条待映射箭头'), findsOneWidget);
    await _tap(tester, find.text('将写入的对象和关系'));
    expect(find.text('wire → link.ref'), findsOneWidget);
    if (ingress) {
      expect(find.textContaining(PortIngressBinding.listener.label), findsOneWidget);
      await tester.enterText(_key('board-reference-mapping'),
        mapping.replaceFirst('listener', 'invalid'));
      await _tap(tester, find.text('预览参考映射'));
      expect(find.text('入口绑定需要明确选择监听。'), findsOneWidget);
      expect(tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '接受参考映射'),
      ).onPressed, isNull);
    }
    await _tap(tester, find.text('取消'));
    expect(_board(tester).snapshot.blueprint, same(before));

    await preview();
    final accept = find.widgetWithText(FilledButton, '接受参考映射');
    await tester.enterText(_key('board-reference-source'), '$reference ');
    await tester.pump();
    expect(tester.widget<FilledButton>(accept).onPressed, isNull);
    await _tap(tester, find.text('读取元素'));
    await _tap(tester, find.text('预览参考映射'));
    await tester.enterText(_key('board-reference-mapping'), '$mapping ');
    await tester.pump();
    expect(tester.widget<FilledButton>(accept).onPressed, isNull);
    await _tap(tester, find.text('预览参考映射'));
    await _tap(tester, accept);
    final result = _board(tester).snapshot.blueprint;
    final savedLink = ArchitecturePortLink.read(result.architecture.links.last)!;
    expect((savedLink.object.id, savedLink.sourcePortRef, savedLink.targetPortRef),
      ('link.ref', 'port.out', 'port.in'));
    if (ingress) {
      expect(savedLink.ingressBinding, PortIngressBinding.listener);
      final route = ServiceAssemblyPlan.resolve(result).ingress.single;
      expect((route.service, route.targetModuleRef, route.endpoint.id, route.transport),
        ('role.service1', 'module.reference', 'endpoint.role.service1.kcp', 'kcp'));
    } else {
      expect(savedLink.resourceBinding, PortResourceBinding.localCache);
    }
    final provenance = ReferenceMappingProvenance.fromJson(
      result.extensions[ReferenceMappingProvenance.extensionKey],
    );
    expect(provenance.arrows, {'wire': 'link.ref'});
    expect(provenance.sourceSha256,
      ArchitectureReferenceSource.parse('$reference ').sha256Digest);
    await _tap(tester, find.text('保存草稿').first);
    expect(codec.encode(store.saved!), codec.encode(result));
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(codec.encode(_board(tester).snapshot.blueprint), codec.encode(before));
  }

  testWidgets('画板参考图映射按原始端点一次接受保存和撤销',
    (tester) => verifyReferenceMapping(tester, ingress: false));
  testWidgets('画板参考图映射明确绑定模块的 KCP 监听入口',
    (tester) => verifyReferenceMapping(tester, ingress: true));

  testWidgets('画板将原图箭头登记到既有资源关系并保留绑定', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const codec = BlueprintCodec();
    const edit = ArchitecturePortEditing();
    var draft = _referenceMappingDraft(ingress: false);
    draft = edit.apply(
      draft,
      const SaveArchitecturePortLink(
        'link.cache',
        name: '缓存访问',
        sourcePortRef: 'port.out',
        targetPortRef: 'port.in',
        interaction: PortInteraction.resourceAccess,
      ),
      base: draft,
    );
    draft = edit.apply(
      draft,
      const ConfigurePortResource('link.cache', PortResourceBinding.localCache),
      base: draft,
    );
    const bounds = {'x': 0, 'y': 0, 'width': 10, 'height': 10};
    final reference = jsonEncode({
      'type': 'excalidraw',
      'version': 2,
      'elements': [
        for (final id in ['consumer', 'cache'])
          {...bounds, 'id': id, 'type': 'text', 'text': id},
        {
          ...bounds,
          'id': 'cache-wire',
          'type': 'arrow',
          'startBinding': {'elementId': 'consumer'},
          'endBinding': {'elementId': 'cache'},
          'startArrowhead': 'triangle_outline',
          'endArrowhead': 'triangle_outline',
        },
      ],
    });
    final fields = {
      'existingLinkId': 'link.cache',
      'sourcePortRef': 'port.out',
    };
    final mapping = {
      'objects': {
        'consumer': draft.architecture.ports.singleWhere(
          (port) => port.id == 'port.out',
        ).ownerRef,
        'cache': 'port.in',
      },
      'arrows': {'cache-wire': fields},
    };
    final store = _Store();
    final files = _Files()..exported = codec.encode(draft);
    await tester.pumpWidget(
      PrototypeBuilderApp(fileActions: BlueprintFileActions(
        store: store, filePicker: files, files: files)),
    );
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    final before = _board(tester).snapshot.blueprint;
    await _tap(tester, find.byTooltip('画板工具'));
    await _tap(tester, find.text('参考图显式映射'));
    await tester.enterText(_key('board-reference-source'), reference);
    await _tap(tester, find.text('读取元素'));
    final input = _key('board-reference-mapping');
    final preview = find.text('预览参考映射');
    final accept = find.widgetWithText(FilledButton, '接受参考映射');
    fields['name'] = '改名';
    await tester.enterText(input, jsonEncode(mapping));
    await _tap(tester, preview);
    expect(find.textContaining('只能选择端口和方向'), findsOneWidget);
    expect(tester.widget<FilledButton>(accept).onPressed, isNull);
    fields.remove('name');
    fields['existingLinkId'] = 'link.missing';
    await tester.enterText(input, jsonEncode(mapping));
    await _tap(tester, preview);
    expect(find.textContaining('需要唯一有效的已有端口关系 link.missing'),
      findsOneWidget);
    expect(tester.widget<FilledButton>(accept).onPressed, isNull);
    fields['existingLinkId'] = 'link.cache';
    await tester.enterText(input, jsonEncode(mapping));
    await _tap(tester, preview);
    await _tap(tester, find.text('将写入的对象和关系'));
    final row = _key('board-reference-arrow:cache-wire');
    expect(find.descendant(of: row, matching: find.text('cache-wire → link.cache')),
      findsOneWidget);
    expect(find.descendant(of: row, matching: find.textContaining('仅登记已有关系')),
      findsOneWidget);
    await _tap(tester, accept);
    final result = _board(tester).snapshot.blueprint;
    expect(result.toJson()['architecture'], before.toJson()['architecture']);
    expect(ReferenceMappingProvenance.fromJson(
      result.extensions[ReferenceMappingProvenance.extensionKey],
    ).arrows, {'cache-wire': 'link.cache'});
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(codec.encode(_board(tester).snapshot.blueprint), codec.encode(before));
    await _tap(tester, find.byTooltip('重做画板编辑'));
    expect(codec.encode(_board(tester).snapshot.blueprint), codec.encode(result));
    await _tap(tester, find.text('保存草稿').first);
    expect(codec.encode(store.saved!), codec.encode(result));
    expect(tester.takeException(), isNull);
  });

  testWidgets('画板为外部观察端配置模块指标读取', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const codec = BlueprintCodec();
    const services = ServiceDesignEditing();
    const ports = ArchitecturePortEditing();
    final boundary = RuntimeBoundary.localOnline().copyWith(
      gameplay: GameplayLocation.none, state: StateBoundary.remote,
    );
    var draft = services.add(BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: const ProjectSpec(id: 'status-board', name: '指标观察'),
      extensions: {RuntimeBoundary.extensionKey: boundary.toJson()},
    ), ServiceRuntimeLocation.server);
    final owner = draft.architecture.roles.single.id;
    draft = services.placeInProcess(draft, roleId: owner, processId: 'process.main');
    draft = services.configureEndpoint(draft, roleId: owner, transport: 'tcp', enabled: true);
    draft = const ModuleEditing().apply(draft,
      AddLocalMetricsModule('module.status', ownerRef: owner, name: '指标'),
      base: draft,
    );
    draft = const ArchitectureDependencyEditing().add(draft, ArchitectureDependency.externalClient);
    final observer = draft.architecture.components.single.id;
    for (final command in [
      AddArchitecturePort(ArchitecturePort(id: 'port.observer', name: '读取',
        ownerRef: observer, direction: PortDirection.consume)),
      AddArchitecturePort(const ArchitecturePort(id: 'port.metrics', name: '指标',
        ownerRef: 'module.status', direction: PortDirection.provide)),
      const SaveArchitecturePortLink('link.status', name: '读取指标',
        sourcePortRef: 'port.observer', targetPortRef: 'port.metrics',
        interaction: PortInteraction.pollWatch),
    ]) {
      draft = ports.apply(draft, command, base: draft);
    }
    final store = _Store();
    final files = _Files()..exported = codec.encode(draft);
    await tester.pumpWidget(PrototypeBuilderApp(fileActions: BlueprintFileActions(
      store: store, filePicker: files, files: files,
    )));
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    final before = _board(tester).snapshot.blueprint;
    await _tap(tester, _key('board-edge:link.status'));
    BoardRelation relation() => tester
        .widget<ArchitectureBoardScene>(find.byType(ArchitectureBoardScene))
        .graph.relationships['link.status']!;
    expect(relation().planned, isTrue);
    expect(find.text('轮询 / 监听 · 规划关系'), findsOneWidget);
    await _tap(tester, _key('configure-board-observation:link.status'));
    await _tap(tester, _key('board-observation-enabled'));
    await tester.enterText(_key('board-port-observation-port'), '-1');
    await _tap(tester, _key('board-port-save'));
    expect(find.text('观察监听端口需要 0–65535。'), findsOneWidget);
    expect(_board(tester).snapshot.blueprint, same(before));
    await tester.enterText(_key('board-port-observation-port'), '0');
    await _tap(tester, _key('board-port-save'));
    final result = _board(tester).snapshot.blueprint;
    final observation = ServiceAssemblyPlan.resolve(codec.decode(codec.encode(result))).metricObservations.single;
    expect((observation.module, observation.service, observation.observer, observation.port),
      ('module.status', owner, observer, 0));
    expect(relation().planned, isFalse);
    expect(relation().blocked, isFalse);
    expect(relation().canvasCaption, 'Prometheus HTTP');
    expect(relation().detail, contains('Prometheus HTTP'));
    expect(find.text('轮询 / 监听 · Prometheus HTTP'), findsOneWidget);
    expect(find.text('127.0.0.1 · 运行时分配端口 · /metrics'), findsOneWidget);
    await _tap(tester, find.text('保存草稿').first);
    expect(codec.encode(store.saved!), codec.encode(result));
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(codec.encode(_board(tester).snapshot.blueprint), codec.encode(before));
    expect(relation().planned, isTrue);
  });

  testWidgets('画板编辑 Kafka 日志出口并保留主题与预算', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const codec = BlueprintCodec();
    const services = ServiceDesignEditing();
    const ports = ArchitecturePortEditing();
    var draft = services.add(BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: const ProjectSpec(id: 'log-board', name: '日志出口'),
      extensions: {RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline().toJson()},
    ), ServiceRuntimeLocation.server);
    final owner = draft.architecture.roles.single.id;
    draft = services.placeInProcess(draft, roleId: owner, processId: 'process.main');
    draft = services.configureEndpoint(draft, roleId: owner, transport: 'tcp', enabled: true);
    draft = const ModuleEditing().apply(draft,
      AddLocalLogModule('module.log', ownerRef: owner, name: '日志'), base: draft);
    draft = const ServiceKafkaEditing().add(draft);
    for (final command in [
      AddArchitecturePort(const ArchitecturePort(id: 'port.log', name: '发送日志',
        ownerRef: 'module.log', direction: PortDirection.consume)),
      AddArchitecturePort(const ArchitecturePort(id: 'port.broker', name: '接收日志',
        ownerRef: 'component.kafka1', direction: PortDirection.provide)),
      const SaveArchitecturePortLink('link.log', name: '日志出口',
        sourcePortRef: 'port.log', targetPortRef: 'port.broker',
        interaction: PortInteraction.oneWay),
    ]) {
      draft = ports.apply(draft, command, base: draft);
    }
    final files = _Files()..exported = codec.encode(draft);
    await tester.pumpWidget(PrototypeBuilderApp(fileActions: BlueprintFileActions(
      store: _Store(), filePicker: files, files: files,
    )));
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, _key('board-edge:link.log'));
    await _tap(tester, _key('configure-board-log-export:link.log'));
    await _tap(tester, _key('board-log-export-enabled'));
    await tester.enterText(_key('board-port-log-export-topic'), '../bad/topic');
    await _tap(tester, _key('board-port-save'));
    expect(find.textContaining('Kafka 日志主题需要'), findsOneWidget);
    expect(_board(tester).snapshot.blueprint.architecture.links.single.attributes,
      isNot(contains(PortLogExportBinding.field)));
    await tester.enterText(_key('board-port-log-export-topic'), 'probe.logs');
    await _tap(tester, _key('board-port-save'));
    final selected = _board(tester).snapshot.blueprint;
    final assembly = ServiceAssemblyPlan.resolve(codec.decode(codec.encode(selected)));
    expect(assembly.logExports.single.binding.topic, 'probe.logs');
    expect(assembly.logExports.single.binding.queueCapacity, 128);
    expect(assembly.diagnostics.where((issue) => issue.blocking), isEmpty);
    expect(find.text('Kafka 主题 · probe.logs'), findsOneWidget);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(codec.encode(_board(tester).snapshot.blueprint), codec.encode(draft));
  });

  testWidgets('画板分别配置采集与存储，撤销后恢复生成阻断', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const codec = BlueprintCodec();
    const services = ServiceDesignEditing();
    const ports = ArchitecturePortEditing();
    var draft = services.add(BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: const ProjectSpec(id: 'collector-board', name: '日志采集'),
      extensions: {RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline().toJson()},
    ), ServiceRuntimeLocation.server);
    final owner = draft.architecture.roles.single.id;
    draft = services.placeInProcess(draft, roleId: owner, processId: 'process.collector');
    draft = const ModuleEditing().apply(draft,
      AddLogCollectorModule('module.collector', ownerRef: owner, name: '采集端'), base: draft);
    draft = const ServiceKafkaEditing().add(draft);
    draft = const ArchitectureDependencyEditing().add(draft, ArchitectureDependency.clickhouse);
    for (final command in [
      AddArchitecturePort(const ArchitecturePort(id: 'port.collect', name: '采集',
        ownerRef: 'module.collector', direction: PortDirection.consume)),
      AddArchitecturePort(const ArchitecturePort(id: 'port.store', name: '写入',
        ownerRef: 'module.collector', direction: PortDirection.consume)),
      AddArchitecturePort(const ArchitecturePort(id: 'port.broker', name: '日志主题',
        ownerRef: 'component.kafka1', direction: PortDirection.provide)),
      AddArchitecturePort(const ArchitecturePort(id: 'port.table', name: '日志表',
        ownerRef: 'component.draft1', direction: PortDirection.provide)),
      const SaveArchitecturePortLink('link.collect', name: '采集日志',
        sourcePortRef: 'port.collect', targetPortRef: 'port.broker',
        interaction: PortInteraction.pollWatch),
      const SaveArchitecturePortLink('link.store', name: '存储日志',
        sourcePortRef: 'port.store', targetPortRef: 'port.table',
        interaction: PortInteraction.resourceAccess),
    ]) {
      draft = ports.apply(draft, command, base: draft);
    }
    final files = _Files()..exported = codec.encode(draft);
    await tester.pumpWidget(PrototypeBuilderApp(fileActions: BlueprintFileActions(
      store: _Store(), filePicker: files, files: files,
    )));
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, _key('board-edge:link.collect'));
    await _tap(tester, _key('configure-board-log-collection:link.collect'));
    await _tap(tester, _key('board-log-collection-enabled'));
    await tester.enterText(_key('board-port-log-collection-topic'), 'probe.logs');
    await tester.enterText(_key('board-port-log-collection-group'), 'probe.reader');
    await _tap(tester, _key('board-port-save'));
    final collectOnly = _board(tester).snapshot.blueprint;
    expect(ServiceAssemblyPlan.resolve(collectOnly).valid, isFalse);
    await _tap(tester, _key('board-edge:link.store'));
    await _tap(tester, _key('configure-board-log-storage:link.store'));
    await _tap(tester, _key('board-log-storage-enabled'));
    await tester.enterText(_key('board-port-log-storage-endpoint'), 'http://127.0.0.1:28123');
    await tester.enterText(_key('board-port-log-storage-database'), 'probe');
    await tester.enterText(_key('board-port-log-storage-table'), 'logs');
    await _tap(tester, _key('board-port-save'));
    final selected = _board(tester).snapshot.blueprint;
    final assembly = ServiceAssemblyPlan.resolve(codec.decode(codec.encode(selected)));
    expect(assembly.logCollectors.single.input.group, 'probe.reader');
    expect(assembly.logCollectors.single.output!.table, 'logs');
    expect(assembly.diagnostics.where((issue) => issue.blocking), isEmpty);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(codec.encode(_board(tester).snapshot.blueprint), codec.encode(collectOnly));
  });

  testWidgets('画板配置 Hadoop 归档并拒绝明文 NameNode', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const codec = BlueprintCodec();
    const services = ServiceDesignEditing();
    const ports = ArchitecturePortEditing();
    var draft = services.add(BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: const ProjectSpec(id: 'hadoop-board', name: 'Hadoop 归档'),
      extensions: {RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline().toJson()},
    ), ServiceRuntimeLocation.server);
    final owner = draft.architecture.roles.single.id;
    draft = services.placeInProcess(draft, roleId: owner, processId: 'process.collector');
    draft = const ModuleEditing().apply(draft,
      AddLogCollectorModule('module.collector', ownerRef: owner, name: '采集端'), base: draft);
    draft = const ArchitectureDependencyEditing().add(draft, ArchitectureDependency.hadoop);
    for (final command in [
      AddArchitecturePort(const ArchitecturePort(id: 'port.archive', name: '归档',
        ownerRef: 'module.collector', direction: PortDirection.consume)),
      AddArchitecturePort(const ArchitecturePort(id: 'port.hdfs', name: '目录',
        ownerRef: 'component.draft1', direction: PortDirection.provide)),
      const SaveArchitecturePortLink('link.archive', name: 'HDFS 目录写入',
        sourcePortRef: 'port.archive', targetPortRef: 'port.hdfs',
        interaction: PortInteraction.resourceAccess),
    ]) {
      draft = ports.apply(draft, command, base: draft);
    }
    final files = _Files()..exported = codec.encode(draft);
    await tester.pumpWidget(PrototypeBuilderApp(fileActions: BlueprintFileActions(
      store: _Store(), filePicker: files, files: files,
    )));
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, _key('board-edge:link.archive'));
    await _tap(tester, _key('configure-board-log-archive:link.archive'));
    await _tap(tester, _key('board-log-archive-enabled'));
    final node = _key('board-port-log-archive-name-node');
    await tester.enterText(node, 'http://127.0.0.1:29970');
    await tester.enterText(_key('board-port-log-archive-data-nodes'), 'datanode:29975');
    await tester.enterText(_key('board-port-log-archive-directory'), '/probe/archive');
    await _tap(tester, _key('board-port-save'));
    expect(find.textContaining('需要 HTTPS NameNode'), findsOneWidget);
    await tester.enterText(node, 'https://127.0.0.1:29970');
    await _tap(tester, _key('board-port-save'));
    final current = _board(tester).snapshot.blueprint;
    final link = ArchitecturePortLink.read(codec.decode(codec.encode(current)).architecture.links.single)!;
    expect(link.logArchiveBinding!.directory, '/probe/archive');
    expect(link.logArchiveBinding!.dataNodes, ['datanode:29975']);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(codec.encode(_board(tester).snapshot.blueprint), codec.encode(draft));
  });

  testWidgets('画板配置日志读取主体及预算并支持撤销', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const codec = BlueprintCodec();
    const services = ServiceDesignEditing();
    const ports = ArchitecturePortEditing();
    var draft = services.add(BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: const ProjectSpec(id: 'log-query-board', name: '日志查询'),
      extensions: {RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline().toJson()},
    ), ServiceRuntimeLocation.server);
    final owner = draft.architecture.roles.single.id;
    draft = services.placeInProcess(draft, roleId: owner, processId: 'process.collector');
    draft = services.configureEndpoint(draft, roleId: owner, transport: 'tcp',
      enabled: true, security: ServiceEndpointSecurity.tls);
    final endpoint = draft.architecture.endpoints.single.id;
    draft = const ModuleEditing().apply(draft,
      AddLogCollectorModule('module.collector', ownerRef: owner, name: '采集端'), base: draft);
    draft = const ArchitectureDependencyEditing().add(draft, ArchitectureDependency.externalClient);
    for (final command in [
      AddArchitecturePort(ArchitecturePort(id: 'port.client.query', name: '读取',
        ownerRef: draft.architecture.components.single.id, direction: PortDirection.consume)),
      AddArchitecturePort(ArchitecturePort(id: 'port.collector.query', name: '日志',
        ownerRef: 'module.collector', direction: PortDirection.provide, transportBindingRef: endpoint)),
      const SaveArchitecturePortLink('link.query', name: '日志读取',
        sourcePortRef: 'port.client.query', targetPortRef: 'port.collector.query',
        interaction: PortInteraction.requestResponse),
    ]) {
      draft = ports.apply(draft, command, base: draft);
    }
    final files = _Files()..exported = codec.encode(draft);
    await tester.pumpWidget(PrototypeBuilderApp(fileActions: BlueprintFileActions(
      store: _Store(), filePicker: files, files: files,
    )));
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, _key('board-edge:link.query'));
    await _tap(tester, _key('configure-board-log-query:link.query'));
    await _tap(tester, _key('board-log-query-enabled'));
    final subjects = _key('board-port-log-query-subjects');
    await tester.enterText(subjects, 'reader, reader');
    await _tap(tester, _key('board-port-save'));
    expect(find.textContaining('不同的有效认证主体'), findsOneWidget);
    await tester.enterText(subjects, 'reader, auditor');
    await tester.enterText(_key('board-port-log-query-page'), '4');
    await _tap(tester, _key('board-port-save'));
    final current = codec.decode(codec.encode(_board(tester).snapshot.blueprint));
    final binding = ArchitecturePortLink.read(current.architecture.links.single)!.logQueryBinding!;
    expect(binding.subjects, ['reader', 'auditor']);
    expect(binding.maxPageSize, 4);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(codec.encode(_board(tester).snapshot.blueprint), codec.encode(draft));
  });

  testWidgets('画板文字提议可取消并作为一次编辑接受撤销', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const codec = BlueprintCodec();
    final base = BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: const ProjectSpec(id: 'description-board', name: '描述画板'),
      requirements: const RequirementGraph(rawDescription: '原始记录'),
    );
    const text = 'runtime online singleProcess\n'
        'service role.alpha server 接入探针\n'
        'service role.beta server 目标探针\n'
        'place role.alpha process.main\n'
        'place role.beta process.main\n'
        'listen role.alpha tcp plaintext 0\n'
        'call role.alpha role.beta inProcess readOnly inspect\n'
        '目录方案仍需确认。';
    final store = _Store();
    final files = _Files()..exported = codec.encode(base);
    await tester.pumpWidget(
      PrototypeBuilderApp(fileActions: BlueprintFileActions(
        store: store, filePicker: files, files: files)),
    );
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    final before = _board(tester).snapshot.blueprint;
    Future<void> preview() async {
      await _tap(tester, find.byTooltip('画板工具'));
      await _tap(tester, find.text('从文字预览架构'));
      await tester.enterText(_key('board-description-source'), text);
      await _tap(tester, find.text('预览结构'));
    }

    await preview();
    expect(find.text('可接受 7 条结构 · 待确认 1 行'), findsOneWidget);
    expect(find.textContaining('第 8 行待确认'), findsOneWidget);
    expect(find.text('接入探针 → 目标探针'),findsOneWidget);
    expect(find.text('服务 0 → 2　进程 0 → 1'),findsOneWidget);
    await _tap(tester, find.text('取消'));
    expect(_board(tester).snapshot.blueprint, same(before));

    await preview();
    await tester.enterText(_key('board-description-source'), '$text\n新问题');
    await tester.pump();
    final accept = find.widgetWithText(FilledButton, '接受结构提议');
    expect(tester.widget<FilledButton>(accept).onPressed, isNull);
    await tester.enterText(_key('board-description-source'), text);
    await _tap(tester, find.text('预览结构'));
    await _tap(tester, accept);
    final result = _board(tester).snapshot.blueprint;
    expect(result.architecture.roles.map((role) => role.id), ['role.alpha', 'role.beta']);
    expect(result.architecture.links.single.attributes['operations'], ['inspect']);
    expect(result.requirements.rawDescription, '原始记录\n\n$text');
    await _tap(tester, find.text('保存草稿').first);
    expect(store.saved?.requirements.rawDescription, result.requirements.rawDescription);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(codec.encode(_board(tester).snapshot.blueprint), codec.encode(before));
  });

  testWidgets('画板迁移预览检查点并保持蓝图原样', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const services = ServiceDesignEditing();
    const scopes = DataScopeEditing();
    const state = ServiceStateEditing();
    const codec = BlueprintCodec();
    var draft = BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: const ProjectSpec(id: 'scope-preview', name: '迁移画板'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline().copyWith(
          gameplay: GameplayLocation.none,
          state: StateBoundary.remote,
          deployment: ServerDeployment.singleMachine,
        ).toJson(),
      },
    );
    for (final name in ['source', 'target']) {
      draft = services.add(draft, ServiceRuntimeLocation.server);
      final owner = draft.architecture.roles.last.id;
      draft = services.placeInProcess(
        draft, roleId: owner, processId: 'process.$name');
      draft = services.configureEndpoint(
        draft, roleId: owner, transport: 'tcp', enabled: true);
      draft = scopes.add(draft,
        id: 'scope.$name', name: name, kind: DataScopeKind.parallelCluster,
        namespace: name);
      draft = state.add(draft,
        owner: owner, name: '$name state', dataScopeRef: 'scope.$name');
    }
    final spec = ScopeMigrationSpec.fromJson({
      'id': 'migration.probe',
      'sourceDomainRef': 'data.state1',
      'targetDomainRef': 'data.state2',
      'sourceRoutingEpoch': 4,
      'targetRoutingEpoch': 7,
      'sourceCheckpointVersion': 3,
      'targetCheckpointVersion': 2,
      'schemaVersion': 'v1',
      'codecVersion': 'utf8',
      'ruleRef': 'extension.probe',
    });
    draft = const ScopeMigrationEditing().save(draft, spec);
    final files = _Files()..exported = codec.encode(draft);
    await tester.pumpWidget(
      PrototypeBuilderApp(fileActions: BlueprintFileActions(
        store: _Store(), filePicker: files, files: files)),
    );
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    final before = _board(tester).snapshot.blueprint;
    await _tap(tester, find.byTooltip('添加组件'));
    await _tap(tester, find.text('预览作用域迁移'));
    expect(find.textContaining('目标路由 7 → 8'), findsOneWidget);

    Map<String, Object> checkpoint(String id, String scope, int epoch, int version) => {
      'projectId': 'scope-preview',
      'domainRef': id,
      'namespace': scope,
      'generation': 0,
      'routingEpoch': epoch,
      'checkpointVersion': version,
      'schemaVersion': 'v1',
      'codecVersion': 'utf8',
      'historyComplete': true,
    };
    final evidence = {
      'source': checkpoint('data.state1', 'source', 4, 3),
      'target': checkpoint('data.state2', 'target', 7, 2),
    };
    final field = _key('scope-migration-checkpoint');
    await tester.enterText(field, jsonEncode(evidence));
    await _tap(tester, find.text('核对检查点'));
    expect(find.text('可供审查'), findsOneWidget);
    evidence['target']!['checkpointVersion'] = 1;
    await tester.enterText(field, jsonEncode(evidence));
    await _tap(tester, find.text('核对检查点'));
    expect(find.textContaining('CHECKPOINT_VERSION_MISMATCH'), findsOneWidget);
    await _tap(tester, find.text('关闭'));
    expect(_board(tester).snapshot.blueprint, same(before));
  });

  testWidgets('画板声明平行数据作用域并绑定新持久状态', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const services = ServiceDesignEditing();
    var draft = services.add(
      BlueprintDocument(
        schemaVersion: ModuleInstanceSpec.schemaVersion,
        project: const ProjectSpec(id: 'scope-canvas', name: '作用域画板'),
        extensions: {
          RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline().copyWith(
            gameplay: GameplayLocation.none,
            state: StateBoundary.remote,
            deployment: ServerDeployment.singleMachine,
          ).toJson(),
        },
      ),
      ServiceRuntimeLocation.server,
    );
    final owner = draft.architecture.roles.single;
    draft = services.placeInProcess(
      draft, roleId: owner.id, processId: 'process.scope');
    draft = services.configureEndpoint(
      draft, roleId: owner.id, transport: 'tcp', enabled: true);
    final store = _Store();
    final files = _Files()..exported = const BlueprintCodec().encode(draft);
    await tester.pumpWidget(
      PrototypeBuilderApp(
        fileActions: BlueprintFileActions(
          store: store,
          filePicker: files,
          files: files,
        ),
      ),
    );
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));

    await _tap(tester, find.byTooltip('添加组件'));
    await _tap(tester, find.text('管理数据作用域'));
    await tester.enterText(_key('data-scope-name'), '平行一服');
    await tester.enterText(_key('data-scope-namespace'), 'parallel-one');
    await _tap(tester, find.text('添加作用域'));
    await _tap(tester, find.text('保存作用域'));
    final declared = _board(tester).snapshot.blueprint;
    expect(DataScope.read(declared.architecture.dataScopes.single).namespace,
        'parallel-one');

    await _tap(tester, find.byTooltip('添加组件'));
    await _tap(tester, find.text('绑定 PostgreSQL 持久状态'));
    final picker = find.byType(SimpleDialog);
    await _tap(tester, find.descendant(of: picker, matching: find.text(owner.name)));
    await _tap(tester, _key('state-scope-scope.parallel-one'));
    final result = _board(tester).snapshot.blueprint;
    final state = result.architecture.dataDomains.map(ServiceStateDomain.read)
        .whereType<ServiceStateDomain>().single;
    expect(state.dataScopeRef, 'scope.parallel-one');
    expect(state.owner, owner.id);
    await _tap(tester, find.text('保存草稿').first);
    expect(
      store.saved,
      isNotNull,
      reason: tester
          .widgetList<Text>(find.descendant(
            of: find.byType(SnackBar), matching: find.byType(Text)))
          .map((text) => text.data).join(' '),
    );
    expect(store.saved!.architecture.dataScopes.single.id, state.dataScopeRef);

    await _tap(tester, find.byTooltip('撤销画板编辑'));
    final restored = _board(tester).snapshot.blueprint;
    expect(restored.architecture.dataScopes.single.id, state.dataScopeRef);
    expect(restored.architecture.dataDomains.where((d) => d.id == state.id), isEmpty);
  });

  for (final (interaction, label, kafka) in [
    (PortInteraction.oneWay, '同进程单向消息', false),
    (PortInteraction.oneWay, '模块端口同进程单向消息', false),
    (PortInteraction.publishSubscribe, '同进程发布订阅', false),
    (PortInteraction.publishSubscribe, '模块端口同进程发布订阅', false),
    (PortInteraction.oneWay, 'Kafka 单向消息', true),
    (PortInteraction.oneWay, '模块端口 Kafka 单向消息', true),
    (PortInteraction.publishSubscribe, 'Kafka 发布订阅', true),
    (PortInteraction.publishSubscribe, '模块端口 Kafka 发布订阅', true),
  ]) {
    testWidgets('画板声明版本化载荷并启用$label', (tester) async {
      final modulePorts = label.startsWith('模块端口');
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const services = ServiceDesignEditing();
      const ports = ArchitecturePortEditing();
      const codec = BlueprintCodec();
      var draft = BlueprintDocument(
        schemaVersion: ModuleInstanceSpec.schemaVersion,
        project: const ProjectSpec(id: 'message-canvas', name: '消息画板'),
        extensions: {
          RuntimeBoundary.extensionKey: (kafka
              ? RuntimeBoundary.localOnline().copyWith(
                  gameplay: GameplayLocation.none,
                  state: StateBoundary.remote,
                  deployment: ServerDeployment.singleMachine,
                )
              : RuntimeBoundary.offline()).toJson(),
        },
      );
      for (final id in ['role.sender', 'role.receiver']) {
        draft = services.save(
          draft,
          ServiceDesign(
            role: BlueprintObject(
              id: id,
              kind: 'role',
              name: id,
              scope: ScopeKind.role,
            ),
            location: kafka ? ServiceRuntimeLocation.server : ServiceRuntimeLocation.local,
            features: const [],
          ),
        );
        if (kafka) {
          draft = services.placeInProcess(draft,
            roleId: id, processId: id.replaceFirst('role.', 'process.'));
        }
      }
      if (kafka) {
        draft = const ServiceKafkaEditing().add(draft);
        draft = services.configureEndpoint(draft,
          roleId: 'role.sender', transport: 'tcp', enabled: true);
      }
      if (modulePorts) {
        const modules = ModuleEditing();
        for (final (module, role) in [
          ('module.sender', 'role.sender'),
          ('module.receiver', 'role.receiver'),
        ]) {
          draft = modules.apply(
            draft,
            AddPlanningModule(module, ownerRef: role, name: module),
            base: draft,
          );
        }
      }
      for (final command in [
        AddArchitecturePort(
          ArchitecturePort(
            id: 'port.output',
            name: '发送',
            ownerRef: modulePorts ? 'module.sender' : 'role.sender',
            direction: PortDirection.consume,
          ),
        ),
        AddArchitecturePort(
          ArchitecturePort(
            id: 'port.input',
            name: '接收',
            ownerRef: modulePorts ? 'module.receiver' : 'role.receiver',
            direction: PortDirection.provide,
          ),
        ),
        SaveArchitecturePortLink(
          'link.measure',
          name: '投递量测',
          sourcePortRef: 'port.output',
          targetPortRef: 'port.input',
          interaction: interaction,
        ),
      ]) {
        draft = ports.apply(draft, command, base: draft);
      }
      final files = _Files()..exported = codec.encode(draft);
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
      if (modulePorts) {
        for (final module in ['module.sender', 'module.receiver']) {
          await _tap(tester, find.byTooltip('查找架构对象'));
          await tester.enterText(_key('board-find-query'), module);
          await tester.pumpAndSettle();
          await _tap(tester, _key('board-find:$module'));
          await _tap(tester, _key('bind-message-port-module:$module'));
        }
      }
      await _tap(tester, find.byTooltip('画板工具'));
      await _tap(tester, _key('board-open-operations'));
      await _tap(tester, _key('board-add-message'));

      Future<void> fill(String key, String value) async {
        final field = _key(key);
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
        await tester.pump();
      }

      await fill('board-message-id', 'protocol.measure');
      await fill('board-message-name', '量测事件');
      await fill('board-message-message', 'measure');
      await fill('board-message-version', '2');
      await fill('board-message-payload', 'units:integer\nverified:boolean');
      await _tap(tester, _key('board-port-save'));
      final edge = _key('board-edge:link.measure');
      for (final (label, id) in [('起点', 'port.output'), ('终点', 'port.input')]) {
        await _tap(tester, edge);
        await _tap(tester, find.text('$label · $id'));
        await _tap(tester, _key('configure-board-port:$id'));
        await fill('board-port-contract', 'protocol.measure');
        await _tap(tester, _key('board-port-save'));
      }
      await _tap(tester, edge);
      await _tap(tester, _key('configure-board-message:link.measure'));
      await _tap(tester, _key('board-message-enabled:link.measure'));
      if (kafka) {
        await _tap(tester, _key('board-message-transport:link.measure'));
        await _tap(tester, find.text('Kafka · 可重新交付').last);
        await _tap(tester, _key('board-message-broker:link.measure'));
        await _tap(tester, find.textContaining('component.kafka1').last);
      }
      await fill('board-port-message-deadline', '450');
      await _tap(tester, _key('board-port-save'));
      final selected = _board(tester).snapshot.blueprint;
      final plan = ServiceAssemblyPlan.resolve(
        codec.decode(codec.encode(selected)),
      );
      expect(plan.diagnostics.map((issue) => issue.toJson()), isEmpty);
      expect(plan.calls, isEmpty);
      expect(
        plan.messages.single.subscription,
        interaction == PortInteraction.publishSubscribe,
      );
      expect(plan.messages.single.deadlineMillis, 450);
      expect(plan.messages.single.broker?.id, kafka ? 'component.kafka1' : null);
      if (modulePorts) {
        final route = plan.messages.single;
        expect(route.sourceModuleRef, 'module.sender');
        expect(route.targetModuleRef, 'module.receiver');
        expect(route.link.targetPortRef, 'port.input');
        expect(
          kafka
              ? ServiceCallPlan.kafkaCandidates(selected.architecture)
              : ServiceCallPlan.nonKafkaTraceCandidates(selected.architecture),
          {'role.sender', 'role.receiver'},
        );
        if (!kafka) {
          expect(
            ServiceCallPlan.localOperationCandidates(selected.architecture),
            {'role.sender', 'role.receiver'},
          );
        }
      }
      expect(
        plan.messages.single.contract.wireMessage,
        'protocol.measure:2:measure',
      );
      if (kafka) {
        expect(_key('board-edge:link.measure:out'), findsOneWidget);
        expect(_key('board-edge:link.measure:in'), findsOneWidget);
        expect(find.textContaining('Kafka 异步消息 · 可重新交付'), findsOneWidget);
      } else {
        expect(find.text('measure v2'), findsOneWidget);
      }
      await _tap(tester, find.byTooltip('撤销画板编辑'));
      expect(
        ServiceAssemblyPlan.resolve(_board(tester).snapshot.blueprint).messages,
        isEmpty,
      );
    });
  }

  Future<void> verifyClientIngress(
    WidgetTester tester, {
    required bool modulePort,
    String transport = 'websocket',
  }) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const services = ServiceDesignEditing();
    const editing = ArchitecturePortEditing();
    const codec = BlueprintCodec();
    var draft = BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: const ProjectSpec(id: 'ingress-canvas', name: '监听入口'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline()
            .copyWith(
              gameplay: GameplayLocation.none,
              state: StateBoundary.remote,
            )
            .toJson(),
      },
    );
    draft = services.add(draft, ServiceRuntimeLocation.server);
    final service = draft.architecture.roles.single.id;
    draft = services.placeInProcess(
      draft,
      roleId: service,
      processId: 'process.main',
    );
    draft = services.configureEndpoint(
      draft,
      roleId: service,
      transport: transport,
      enabled: true,
    );
    final endpoint = draft.architecture.endpoints.single;
    const moduleId = 'module.ingress';
    if (modulePort) {
      const modules = ModuleEditing();
      draft = modules.apply(
        draft,
        AddPlanningModule(moduleId, ownerRef: service, name: '客户端入口'),
        base: draft,
      );
    }
    draft = const ArchitectureDependencyEditing().add(
      draft,
      ArchitectureDependency.externalClient,
    );
    final client = draft.architecture.components.single.id;
    const protocol = BlueprintObject(
      id: 'protocol.ingress',
      kind: 'protocol',
      name: '入口协议',
      scope: ScopeKind.project,
      attributes: {
        'kind': OperationContract.kind,
        'version': 2,
        'operation': 'inspect',
        'semantics': 'readOnly',
        'request': [
          {'name': 'value', 'type': 'integer'},
        ],
        'response': [
          {'name': 'count', 'type': 'integer'},
        ],
        'errors': ['OUT_OF_RANGE'],
      },
    );
    for (final command in <PortEdit>[
      SaveOperationContract(protocol),
      AddArchitecturePort(
        ArchitecturePort(
          id: 'port.client',
          name: '客户端',
          ownerRef: client,
          direction: PortDirection.consume,
          contractRef: protocol.id,
        ),
      ),
      AddArchitecturePort(
        ArchitecturePort(
          id: 'port.service',
          name: '接收端',
          ownerRef: modulePort ? moduleId : service,
          direction: PortDirection.provide,
          contractRef: protocol.id,
        ),
      ),
      const SaveArchitecturePortLink(
        'link.entry',
        name: '查询入口',
        sourcePortRef: 'port.client',
        targetPortRef: 'port.service',
        interaction: PortInteraction.requestResponse,
      ),
    ]) {
      draft = editing.apply(draft, command, base: draft);
    }
    if (modulePort) {
      draft = const ModuleEditing().apply(
        draft,
        const BindRequestPortModule(moduleId),
        base: draft,
      );
    }
    final files = _Files()..exported = codec.encode(draft);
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
    final edge = _key('board-edge:link.entry');
    await _tap(tester, edge);
    await _tap(tester, find.text('终点 · port.service'));
    await _tap(tester, _key('configure-board-port:port.service'));
    await _tap(tester, _key('board-port-binding'));
    await _tap(tester, find.text('${endpoint.name} · ${endpoint.id}').last);
    await _tap(tester, _key('board-port-save'));
    await _tap(tester, edge);
    await _tap(tester, _key('configure-board-ingress:link.entry'));
    await _tap(tester, _key('board-ingress-enabled'));
    await _tap(tester, _key('board-port-save'));
    final selected = _board(tester).snapshot.blueprint;
    final plan = ServiceAssemblyPlan.resolve(
      codec.decode(codec.encode(selected)),
    );
    expect(plan.diagnostics.map((issue) => issue.toJson()), isEmpty);
    expect(plan.ingress.single.endpoint.id, endpoint.id);
    expect(plan.ingress.single.service, service);
    expect(plan.ingress.single.transport, transport);
    expect(plan.ingress.single.targetModuleRef, modulePort ? moduleId : null);
    expect(
      plan.ingress.single.contract.wireOperation,
      'protocol.ingress:2:inspect',
    );
    expect(find.text('inspect v2'), findsOneWidget);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(
      ServiceAssemblyPlan.resolve(_board(tester).snapshot.blueprint).ingress,
      isEmpty,
    );
  }

  testWidgets('职责客户端入口从提供端口选择 WebSocket 监听',
      (tester) => verifyClientIngress(tester, modulePort: false));
  testWidgets('模块客户端入口从提供端口选择所属职责的 WebSocket 监听',
      (tester) => verifyClientIngress(tester, modulePort: true));
  testWidgets('模块客户端入口选择所属职责的 KCP 监听',
      (tester) => verifyClientIngress(tester, modulePort: true, transport: 'kcp'));

  for (final (transport, local, synchronous, routing, label) in [
    (ServiceCallTransport.inProcess, false, false, PortRequestRouting.fixed, '同进程异步'),
    (ServiceCallTransport.inProcess, false, false, PortRequestRouting.fixed, '同进程权威状态'),
    (ServiceCallTransport.inProcess, false, false, PortRequestRouting.fixed, '模块端口同进程权威状态'),
    (ServiceCallTransport.http, false, false, PortRequestRouting.fixed, 'HTTP POST 异步'),
    (ServiceCallTransport.https, false, false, PortRequestRouting.fixed, 'HTTPS POST 异步'),
    (ServiceCallTransport.https, false, false, PortRequestRouting.fixed, '模块端口 HTTPS POST 异步'),
    (ServiceCallTransport.grpc, false, false, PortRequestRouting.fixed, 'gRPC h2c 异步'),
    (ServiceCallTransport.grpc, false, false, PortRequestRouting.fixed, '模块端口 gRPC h2c 异步'),
    (ServiceCallTransport.grpcTls, false, false, PortRequestRouting.fixed, 'gRPC TLS 异步'),
    (ServiceCallTransport.grpcTls, false, false, PortRequestRouting.fixed, '模块端口 gRPC TLS 异步'),
    (ServiceCallTransport.tcp, false, false, PortRequestRouting.fixed, '回环 TCP 异步'),
    (ServiceCallTransport.tcp, false, false, PortRequestRouting.staticDirectory, '静态目录回环 TCP 异步'),
    (ServiceCallTransport.tcp, false, false, PortRequestRouting.staticDirectory, '模块端口静态目录回环 TCP 异步'),
    (ServiceCallTransport.tcp, false, false, PortRequestRouting.nacosDirectory, 'Nacos 目录回环 TCP 异步'),
    (ServiceCallTransport.tcp, false, false, PortRequestRouting.nacosDirectory, '模块端口 Nacos 目录回环 TCP 异步'),
    (ServiceCallTransport.tcp, false, false, PortRequestRouting.leaseDirectory, '自定义租约目录回环 TCP 异步'),
    (ServiceCallTransport.tcp, false, false, PortRequestRouting.leaseDirectory, '模块端口自定义租约目录回环 TCP 异步'),
    (ServiceCallTransport.websocket, false, false, PortRequestRouting.fixed, '回环 WebSocket 异步'),
    (ServiceCallTransport.websocket, false, false, PortRequestRouting.fixed, '模块端口回环 WebSocket 异步'),
    (ServiceCallTransport.kafka, false, false, PortRequestRouting.fixed, 'Kafka RPC 异步'),
    (ServiceCallTransport.kafka, false, false, PortRequestRouting.fixed, '模块端口 Kafka RPC 异步'),
    (ServiceCallTransport.kafka, false, false, PortRequestRouting.fixed, 'Kafka 权威状态'),
    (ServiceCallTransport.kafka, false, false, PortRequestRouting.fixed, '模块端口 Kafka 权威状态'),
    (ServiceCallTransport.inProcess, true, false, PortRequestRouting.fixed, '纯本地异步'),
    (ServiceCallTransport.inProcess, true, true, PortRequestRouting.fixed, '纯本地同步'),
    (ServiceCallTransport.inProcess, true, false, PortRequestRouting.fixed, '模块端口纯本地异步'),
    (ServiceCallTransport.inProcess, true, true, PortRequestRouting.fixed, '模块端口纯本地同步'),
    (ServiceCallTransport.inProcess, false, false, PortRequestRouting.fixed, '模块端口在线职责同进程异步'),
  ]) {
    testWidgets('画板声明操作契约并启用$label请求', (tester) async {
      final typedState = label.endsWith('权威状态');
      final modulePorts = label.startsWith('模块端口');
      final staticDirectory = routing == PortRequestRouting.staticDirectory;
      final nacos = routing == PortRequestRouting.nacosDirectory;
      final leased = routing == PortRequestRouting.leaseDirectory;
      final direct = transport.direct;
      final tls = transport.encrypted;
      final kafka = transport == ServiceCallTransport.kafka;
      final crossProcess = direct || kafka;
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const services = ServiceDesignEditing();
      const editing = ArchitecturePortEditing();
      const codec = BlueprintCodec();
      var fixture = BlueprintDocument(
        schemaVersion: ModuleInstanceSpec.schemaVersion,
        project: const ProjectSpec(id: 'typed-canvas', name: '自定义操作'),
        extensions: {
          RuntimeBoundary.extensionKey:
              (local
                      ? RuntimeBoundary.offline()
                      : RuntimeBoundary.localOnline().copyWith(
                          gameplay: GameplayLocation.none,
                          state: StateBoundary.remote,
                          deployment: crossProcess
                              ? ServerDeployment.singleMachine
                              : ServerDeployment.singleProcess,
                        ))
                  .toJson(),
        },
      );
      for (final id in ['role.alpha', 'role.beta']) {
        fixture = services.save(
          fixture,
          ServiceDesign(
            role: BlueprintObject(
              id: id,
              kind: 'role',
              name: id,
              scope: ScopeKind.role,
            ),
            location: local
                ? ServiceRuntimeLocation.local
                : ServiceRuntimeLocation.server,
            features: const [],
          ),
        );
        if (!local) {
          fixture = services.placeInProcess(
            fixture,
            roleId: id,
            processId: crossProcess && id == 'role.beta'
                ? 'process.peer'
                : 'process.probe',
          );
        }
      }
      if (!local) {
        fixture = services.configureEndpoint(
          fixture,
          roleId: 'role.alpha',
          transport: 'tcp',
          enabled: true,
        );
      }
      if (kafka) fixture = const ServiceKafkaEditing().add(fixture);
      if (typedState) {
        fixture = const ServiceStateEditing().add(
          fixture,
          owner: 'role.beta',
          name: '状态探针',
        );
      }
      if (nacos || leased) {
        fixture = const ArchitectureDependencyEditing().add(
          fixture,
          nacos ? ArchitectureDependency.nacos : ArchitectureDependency.leaseRegistry,
        );
      }
      if (modulePorts) {
        for (final (id, owner) in [
          ('module.sender', 'role.alpha'),
          ('module.receiver', 'role.beta'),
        ]) {
          fixture = const ModuleEditing().apply(
            fixture,
            AddRequestPortModule(id, ownerRef: owner, name: id),
            base: fixture,
          );
        }
      }
      for (final command in <PortEdit>[
        AddArchitecturePort(
          ArchitecturePort(
            id: 'port.output',
            name: '调用端',
            ownerRef: modulePorts ? 'module.sender' : 'role.alpha',
            direction: PortDirection.consume,
          ),
        ),
        AddArchitecturePort(
          ArchitecturePort(
            id: 'port.input',
            name: '接收端',
            ownerRef: modulePorts ? 'module.receiver' : 'role.beta',
            direction: PortDirection.provide,
          ),
        ),
        const SaveArchitecturePortLink(
          'link.measure',
          name: '量测关系',
          sourcePortRef: 'port.output',
          targetPortRef: 'port.input',
          interaction: PortInteraction.requestResponse,
        ),
      ]) {
        fixture = editing.apply(fixture, command, base: fixture);
      }
      final files = _Files()..exported = codec.encode(fixture);
      final store = _Store();
      await tester.pumpWidget(
        PrototypeBuilderApp(
          fileActions: BlueprintFileActions(
            store: store,
            filePicker: files,
            files: files,
          ),
        ),
      );
      await _tap(tester, find.byTooltip('导入蓝图 JSON'));
      await _tap(tester, _key('workbench-architecture-board'));
      Future<void> fill(String key, String value) async {
        final field = _key(key);
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
        await tester.pump();
      }

      if (nacos) {
        await _tap(tester, _key('board-node:component.draft1'));
        await _tap(tester, find.text('配置组件'));
        await fill('nacos-serverAddr:component.draft1', '127.0.0.1:29748');
        await fill('nacos-namespace:component.draft1', 'plan027-canvas');
        await _tap(tester, find.text('保存配置'));
        expect(find.text('127.0.0.1:29748 · plan027-canvas'), findsOneWidget);
      }
      if (leased) {
        await _tap(tester, _key('board-node:component.draft1'));
        await _tap(tester, _key('configure-board-lease-directory:component.draft1'));
        await fill('lease-serverAddr:component.draft1', '127.0.0.1:29848');
        await fill('lease-heartbeatMillis:component.draft1', '2000');
        await _tap(tester, _key('board-port-save'));
        expect(find.textContaining('请检查回环地址、租期'), findsOneWidget);
        await fill('lease-heartbeatMillis:component.draft1', '1000');
        await fill('lease-watchCapacity:component.draft1', '33');
        await fill('lease-minRefreshMillis:component.draft1', '1800');
        await _tap(tester, _key('board-port-save'));
        expect(find.textContaining('请检查回环地址、租期'), findsOneWidget);
        await fill('lease-watchCapacity:component.draft1', '2');
        await _tap(tester, _key('board-port-save'));
        expect(find.text('127.0.0.1:29848 · 租期 4500 ms'), findsOneWidget);
        expect(find.text('快照等待上限 2'), findsOneWidget);
        expect(find.text('显式刷新最小间隔 1800 ms'), findsOneWidget);
        final configured = _board(tester).snapshot.blueprint.architecture.components
            .singleWhere((item) => item.id == 'component.draft1');
        final target = LeaseRegistryTarget.read(
            configured.attributes[LeaseRegistryTarget.field]);
        expect(target?.watchCapacity, 2);
        expect(target?.minRefreshMillis, 1800);
      }
      await _tap(tester, find.byTooltip('画板工具'));
      await _tap(tester, _key('board-open-operations'));
      await _tap(tester, _key('board-add-operation'));
      await fill('board-operation-id', 'protocol.measure');
      await fill('board-operation-name', '量测');
      await fill('board-operation-operation', 'measure');
      await fill('board-operation-version', '3');
      await _tap(tester, _key('board-operation-semantics'));
      await _tap(tester, find.text(typedState ? '幂等写入' : '只读查询').last);
      await fill('board-operation-request', typedState
          ? 'action:text\nrequestId:text\ninput:text\nexpectedVersion:integer'
          : 'label:text\nunits:integer');
      await fill('board-operation-response',
          typedState ? 'status:text\nversion:integer\nresponse:text' : 'count:integer');
      if (!typedState) await fill('board-operation-errors', 'OUT_OF_RANGE');
      await _tap(tester, _key('board-port-save'));
      final contract = OperationContract.read(
        _board(tester).snapshot.blueprint.architecture.protocols.single,
      );
      expect(contract.version, 3);
      expect(contract.request.last.type, OperationFieldType.integer);
      final edge = _key('board-edge:link.measure');
      for (final (label, id) in [('起点', 'port.output'), ('终点', 'port.input')]) {
        await _tap(tester, edge);
        await _tap(tester, find.text('$label · $id'));
        await _tap(tester, _key('configure-board-port:$id'));
        await fill('board-port-contract', contract.id);
        await _tap(tester, _key('board-port-save'));
      }
      await _tap(tester, edge);
      if (kafka) {
        await _tap(tester, _key('configure-board-port-link:link.measure'));
        await _tap(tester, _key('board-port-link-via'));
        await _tap(tester, find.text('Kafka 1 · component.kafka1').last);
        await _tap(tester, _key('board-port-save'));
      }
      await _tap(tester, _key('configure-board-request:link.measure'));
      await _tap(tester, _key('board-request-enabled'));
      if (typedState) {
        final domain = fixture.architecture.dataDomains.single.id;
        await _tap(tester, _key('board-request-state-domain'));
        await _tap(tester, find.text('状态探针 · $domain').last);
        expect(find.text('提交原意图'), findsOneWidget);
      }
      if (synchronous) {
        await _tap(tester, _key('board-request-execution'));
        await _tap(tester, find.text('同步等待').last);
      }
      await fill('board-port-request-deadline', '250');
      if (direct) {
        await _tap(tester, _key('board-request-transport'));
        final option = switch (transport) {
          ServiceCallTransport.http => '回环 HTTP POST',
          ServiceCallTransport.https => 'HTTPS POST',
          ServiceCallTransport.grpc => 'gRPC h2c',
          ServiceCallTransport.tcp => '回环 TCP',
          ServiceCallTransport.websocket => '回环 WebSocket',
          _ => 'gRPC TLS',
        };
        await _tap(tester, find.text(option).last);
        if (staticDirectory) {
          await _tap(tester, _key('board-request-routing'));
          await _tap(tester, find.text('从静态目录查找目标').last);
        }
        if (nacos || leased) {
          await _tap(tester, _key('board-request-routing'));
          await _tap(tester, find.text(nacos ? '从 Nacos 目录查找目标' : '从自定义租约目录查找目标').last);
          await _tap(tester, find.byKey(ValueKey(
            ('board-request-discovery-node', routing),
          )));
          await _tap(tester, find.text(nacos ? 'Nacos · component.draft1' : '自定义租约目录 · component.draft1').last);
        }
        if (transport.httpFamily) {
          await fill('board-port-request-path', '/technical/measure');
        } else if (transport.frameFamily) {
          await fill('board-port-request-channel', 'technical.measure');
        } else {
          await fill('board-port-request-service', 'technical.Measure');
          await fill('board-port-request-method', 'Read');
        }
        if (tls) {
          await fill('board-port-request-listen', '127.0.0.1');
          await fill('board-port-request-destination', 'localhost');
        }
        await fill('board-port-request-port', '0');
        await _tap(tester, _key('board-port-save'));
        expect(find.textContaining('需要固定接收端端口'), findsOneWidget);
        await fill('board-port-request-port', '18083');
        if (tls) {
          await fill('board-port-request-destination', 'https://localhost');
          await _tap(tester, _key('board-port-save'));
          expect(find.textContaining('证书覆盖的主机名'), findsOneWidget);
          await fill('board-port-request-destination', 'LOCALHOST');
        }
        await fill('board-port-request-outbound', 'caller.measure');
        if (staticDirectory) {
          await fill('board-port-request-governance-maxInFlight', '0');
          await _tap(tester, _key('board-port-save'));
          expect(find.textContaining('关系在途上限需要'), findsOneWidget);
          await fill('board-port-request-governance-maxInFlight', '2');
          await fill('board-port-request-governance-perSecond', '3');
          await fill('board-port-request-governance-burst', '4');
          await fill('board-port-request-governance-failureThreshold', '5');
          await fill('board-port-request-governance-openMillis', '600');
          await _tap(tester, _key('board-request-read-retry'));
          await _tap(tester, _key('board-port-save'));
          expect(find.textContaining('单次期限不得超过关系期限'), findsOneWidget);
          await fill('board-port-request-read-retry-attemptTimeoutMillis', '120');
        }
      }
      await _tap(tester, _key('board-port-save'));
      final selected = _board(tester).snapshot.blueprint;
      final assembled = ServiceAssemblyPlan.resolve(selected);
      expect(assembled.diagnostics, isEmpty);
      if (local) {
        expect(assembled.network, isFalse);
        expect(assembled.localCallServices, {'role.alpha', 'role.beta'});
        expect(
          assembled
              .configurations['role.beta']!['runtime.localCall.maxInflight'],
          64,
        );
      }
      expect(
        assembled.calls.single.portLink!.requestBinding!.deadlineMillis,
        250,
      );
      expect(assembled.calls.single.operationContract!.id, contract.id);
      expect(assembled.calls.single.waitsSynchronously, synchronous);
      expect(assembled.calls.single.transport, transport);
      if (modulePorts) {
        final reopened = ServiceAssemblyPlan.resolve(
          codec.decode(codec.encode(selected)),
        );
        expect(reopened.calls.single.sourceModuleRef, 'module.sender');
        expect(reopened.calls.single.targetModuleRef, 'module.receiver');
        expect(reopened.calls.single.portLink!.targetPortRef, 'port.input');
      }
      if (typedState) {
        final domain = fixture.architecture.dataDomains.single.id;
        expect(assembled.calls.single.typedStateOwner?.domainRef, domain);
        expect(assembled.calls.single.commitsState, isTrue);
        expect(assembled.calls.single.needsUserPortHandler, isFalse);
        if (kafka) {
          expect(ServiceCallPlan.stateQueryCandidates(selected.architecture),
              {'role.alpha'});
        }
        expect(find.text('提交原意图 · $domain'), findsOneWidget);
      }
      expect(
        assembled.calls.single.staticDirectoryKey,
        staticDirectory ? 'role.alpha.discovery.staticFile' : null,
      );
      if (staticDirectory) {
        expect(find.text('调用目标 · 静态目录'), findsOneWidget);
        expect(assembled.calls.single.governance?.toJson(), {
          'maxInFlight': 2,
          'rate': {'perSecond': 3, 'burst': 4},
          'circuit': {'failureThreshold': 5, 'openMillis': 600},
        });
        expect(find.text('关系实际在途上限 2'), findsOneWidget);
        expect(assembled.calls.single.directReadRetry?.attemptTimeoutMillis, 120);
        expect(find.text('只读重试 · 总尝试 2 次'), findsOneWidget);
      }
      if (nacos) {
        expect(assembled.calls.single.nacosDirectoryRef, 'component.draft1');
        expect(assembled.calls.single.portLink!.viaRef, isNull);
        expect(assembled.nacosDirectDirectories.keys, unorderedEquals(['role.alpha', 'role.beta']));
        expect(find.byKey(const ValueKey('inspect-link-discovery:component.draft1')), findsOneWidget);
      }
      if (leased) {
        expect(assembled.calls.single.leaseDirectoryRef, 'component.draft1');
        expect(assembled.calls.single.portLink!.viaRef, isNull);
        expect(assembled.leaseDirectories.single.target.leaseMillis, 4500);
        expect(assembled.leaseDirectories.single.receiverProcess, 'process.peer');
        expect(find.byKey(const ValueKey('inspect-link-discovery:component.draft1')), findsOneWidget);
      }
      if (kafka) {
        expect(assembled.calls.single.brokerRef, 'component.kafka1');
        expect(assembled.calls.single.portLink!.viaRef, 'component.kafka1');
        expect(ServiceCallPlan.kafkaCandidates(selected.architecture),
            unorderedEquals(['role.alpha', 'role.beta']));
      }
      if (direct) {
        final route = assembled.directCalls.single.direct!;
        final path = switch (transport) {
          _ when transport.frameFamily => '/technical.measure',
          _ when transport.httpFamily => '/technical/measure',
          _ => '/technical.Measure/Read',
        };
        expect(route.path, path);
        expect(route.port, 18083);
        expect(route.outboundAlias, 'caller.measure');
        if (tls) expect(route.destination, 'localhost');
        final address = switch (transport) {
          ServiceCallTransport.http => '127.0.0.1:18083',
          ServiceCallTransport.https => 'https://localhost:18083',
          ServiceCallTransport.grpc => 'grpc://127.0.0.1:18083',
          _ when transport.frameFamily => '127.0.0.1:18083 · 帧通道 ',
          _ => 'grpcs://localhost:18083',
        };
        final label = transport.frameFamily
            ? '$address${path.substring(1)}'
            : '$address$path';
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('measure v3'), findsOneWidget);
      await _tap(tester, find.byTooltip('撤销画板编辑'));
      expect(
        ServiceAssemblyPlan.resolve(_board(tester).snapshot.blueprint).valid,
        isFalse,
      );
      await _tap(tester, find.byTooltip('重做画板编辑'));
      expect(_board(tester).snapshot.blueprint, same(selected));
      if (staticDirectory || nacos || leased) {
        await _tap(tester, _key('board-toggle-deployment'));
        await _tap(tester, _key('board-projection-process:process.peer'));
        await _tap(tester, _key('add-board-replica-group:process.peer'));
        await fill('board-port-replica-id', 'instanceGroup.peer');
        await fill('board-port-replica-name', '接收副本');
        if (nacos || leased) {
          await _tap(tester, _key('board-replica-routing'));
          await _tap(tester, find.text(leased ? '租约目录轮询' : 'Nacos 目录轮询').last);
        }
        await fill('board-replica-members', 'peer-a\npeer-a');
        await _tap(tester, _key('board-port-save'));
        expect(find.textContaining('互不重复的稳定成员 ID'), findsOneWidget);
        await fill('board-replica-members', 'peer-a\npeer-b');
        if (staticDirectory) {
          await fill('board-replica-weights', 'peer-a=0\npeer-b=0');
          await _tap(tester, _key('board-port-save'));
          expect(find.textContaining('至少一个成员权重为正'), findsOneWidget);
          await fill('board-replica-weights', 'peer-a=0\npeer-b=3');
        }
        await _tap(tester, _key('board-port-save'));
        final grouped = _board(tester).snapshot.blueprint;
        final groupPlan = ServiceAssemblyPlan.resolve(grouped);
        expect(groupPlan.valid, isTrue);
        expect(groupPlan.replicasByService['role.beta']!.group.members, [
          'peer-a', 'peer-b',
        ]);
        expect(groupPlan.nacosReplicas.isNotEmpty, nacos);
        expect(groupPlan.leaseReplicas.isNotEmpty, leased);
        if (leased) {
          expect(groupPlan.leaseDirectories.single.replica?.group.id,
              'instanceGroup.peer');
        }
        expect(groupPlan.replicasByService['role.beta']!.group.memberWeights,
            staticDirectory ? {'peer-a': 0, 'peer-b': 3} : isEmpty);
        await _tap(tester, _key('board-projection-group:instanceGroup.peer'));
        final strategy = groupPlan.replicasByService['role.beta']!.group.routing;
        expect(find.text('${strategy.shortLabel} · peer-a、peer-b'), findsOneWidget);
        if (staticDirectory) {
          const limit = 'runtime.network.maxInflight';
          const drain = 'runtime.network.drainMillis';
          const connections = ServiceProcessNetworkBudget.maxConnections;
          final memberMenu = _key('configure-board-replica-network:instanceGroup.peer');
          Future<void> openMember() async {
            await _tap(tester, memberMenu);
            await _tap(tester, _key('board-replica-network-member:peer-b'));
          }

          await openMember();
          final limitField = find.byKey(const ValueKey(('replica-network-field', 'peer-b', limit)));
          final drainField = find.byKey(const ValueKey(('replica-network-field', 'peer-b', drain)));
          final connectionField = find.byKey(const ValueKey(
              ('replica-network-field', 'peer-b', connections)));
          await tester.enterText(limitField, '0');
          await _tap(tester, _key('board-port-save'));
          expect(_board(tester).snapshot.blueprint, same(grouped));
          await tester.enterText(limitField, '5');
          await tester.enterText(drainField, '260');
          await _tap(tester, connectionField);
          await tester.enterText(connectionField, '9');
          await tester.pumpAndSettle();
          expect(
            tester.widget<Text>(find.byKey(const ValueKey(('replica-network-preview', 'peer-b', limit)))).data,
            contains('5个 · catalog.default → replica:instanceGroup.peer:peer-b'),
          );
          await _tap(tester, _key('board-port-save'));
          final budgeted = _board(tester).snapshot.blueprint;
          final budget = ServiceAssemblyPlan.resolve(budgeted).replicasByService['role.beta']!;
          expect(budget.group.memberNetworkBudgets,
              {'peer-b': {limit: 5, drain: 260, connections: 9}});
          final reopened = codec.decode(codec.encode(budgeted));
          expect(
            StatelessReplicaGroup.read(reopened.architecture.instanceGroups.single).memberNetworkBudgets,
            budget.group.memberNetworkBudgets,
          );
          expect(budget.effectiveMemberBudget('peer-a', {})[limit]!.value, 64);
          expect(budget.effectiveMemberBudget('peer-a', {})[connections]!.value, 256);
          expect(budget.effectiveMemberBudget('peer-b',
              budget.group.memberNetworkBudgets['peer-b']!)[connections]!.source,
              'replica:instanceGroup.peer:peer-b');
          await _tap(tester, find.byTooltip('撤销画板编辑'));
          expect(_board(tester).snapshot.blueprint, same(grouped));
          await _tap(tester, find.byTooltip('重做画板编辑'));
          expect(_board(tester).snapshot.blueprint, same(budgeted));
          await openMember();
          await tester.enterText(limitField, '');
          await tester.enterText(drainField, '');
          await tester.enterText(connectionField, '');
          await _tap(tester, _key('board-port-save'));
          expect(codec.encode(_board(tester).snapshot.blueprint), codec.encode(grouped));
          await _tap(tester, find.byTooltip('撤销画板编辑'));
          await _tap(tester, find.byTooltip('撤销画板编辑'));
        }
        await _tap(tester, _key('remove-board-replica-group:instanceGroup.peer'));
        expect(_board(tester).snapshot.blueprint.architecture.instanceGroups, isEmpty);
        await _tap(tester, find.byTooltip('撤销画板编辑'));
        expect(_board(tester).snapshot.blueprint, same(grouped));
      }
      final saved = _board(tester).snapshot.blueprint;
      await _tap(tester, find.text('保存草稿').first);
      expect(codec.encode(store.saved!), codec.encode(saved));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('端口关系经外部组件投影为两段，编辑和撤销操作同一关系', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const services = ServiceDesignEditing();
    const ports = ArchitecturePortEditing();
    var fixture = BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: const ProjectSpec(id: 'mediated-test', name: '设计中介关系'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson(),
      },
    );
    fixture = services.add(fixture, ServiceRuntimeLocation.local);
    fixture = services.add(fixture, ServiceRuntimeLocation.local);
    fixture = const ArchitectureDependencyEditing().add(
      fixture,
      ArchitectureDependency.kafka,
    );
    final via = fixture.architecture.components.single.id;
    for (final command in <PortEdit>[
      AddArchitecturePort(
        const ArchitecturePort(
          id: 'port.client',
          name: '请求',
          ownerRef: 'role.service1',
          direction: PortDirection.consume,
        ),
      ),
      AddArchitecturePort(
        const ArchitecturePort(
          id: 'port.server',
          name: '响应',
          ownerRef: 'role.service2',
          direction: PortDirection.provide,
        ),
      ),
      const SaveArchitecturePortLink(
        'link.one',
        name: '请求响应',
        sourcePortRef: 'port.client',
        targetPortRef: 'port.server',
        interaction: PortInteraction.requestResponse,
      ),
    ]) {
      fixture = ports.apply(fixture, command, base: fixture);
    }
    final files = _Files()..exported = const BlueprintCodec().encode(fixture);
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
    final direct = _key('board-edge:link.one');
    await _tap(tester, direct);
    final config = _key('configure-board-port-link:link.one');
    await _tap(tester, config);
    await _tap(tester, _key('board-port-link-via'));
    await _tap(tester, find.text('Kafka · $via').last);
    await _tap(tester, _key('board-port-save'));

    final mediated = _board(tester).snapshot.blueprint;
    final link = ArchitecturePortLink.read(mediated.architecture.links.single)!;
    expect(link.viaRef, via);
    expect(link.object.refs, ['port.client', 'port.server', via]);
    final graph = tester
        .widget<ArchitectureBoardScene>(find.byType(ArchitectureBoardScene))
        .graph;
    expect(graph.edges.map((edge) => edge.id), ['link.one', 'link.one']);
    expect(graph.edges.first.sourcePortRef, 'port.client');
    expect(graph.edges.last.targetPortRef, 'port.server');
    expect(direct, findsNothing);
    for (final leg in ['out', 'in']) {
      await _tap(tester, _key('board-edge:link.one:$leg'));
      expect(config, findsOneWidget);
      expect(_key('inspect-link-via:$via'), findsOneWidget);
    }
    await _tap(tester, config);
    await _tap(tester, _key('board-port-link-via'));
    await _tap(tester, find.text('直连').last);
    await _tap(tester, _key('board-port-save'));
    expect(direct, findsOneWidget);
    expect(
      ArchitecturePortLink.read(
        _board(tester).snapshot.blueprint.architecture.links.single,
      )!.viaRef,
      isNull,
    );
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot.blueprint, same(mediated));
    expect(_key('board-edge:link.one:in'), findsOneWidget);

    await _tap(tester, _key('board-edge:link.one:in'));
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(_board(tester).snapshot.blueprint, same(mediated));
    await _tap(tester, find.text('删除设计对象'));
    expect(_board(tester).snapshot.blueprint.architecture.links, isEmpty);
    expect(_board(tester).snapshot.blueprint.architecture.ports.length, 2);
    expect(_key('board-edge:link.one:out'), findsNothing);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot.blueprint, same(mediated));
    expect(tester.takeException(), isNull);
  });

  testWidgets('画板资源关系连接真实缓存模块并持久化借用绑定', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const owner = 'role.service1';
    const module = 'cache.canvas';
    const link = 'link.borrow';
    const codec = BlueprintCodec();
    const modules = ModuleEditing();
    final base = modules
        .previewMigration(
          const ServiceDesignEditing().add(
            BlueprintDocument(
              project: const ProjectSpec(id: 'cache-canvas', name: '资源端口'),
              extensions: {
                RuntimeBoundary.extensionKey: RuntimeBoundary.offline()
                    .toJson(),
              },
            ),
            ServiceRuntimeLocation.local,
          ),
        )
        .upgraded!;
    final fixture = modules.apply(
      base,
      const AddCacheModule(module, ownerRef: owner, name: '画板缓存'),
      base: base,
    );
    final files = _Files()..exported = codec.encode(fixture);
    final store = _Store();
    await tester.pumpWidget(
      PrototypeBuilderApp(
        fileActions: BlueprintFileActions(
          store: store,
          filePicker: files,
          files: files,
        ),
      ),
    );
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, _key('board-node:$owner'));
    await _tap(tester, _key('add-board-port:$owner'));
    await tester.enterText(_key('board-port-id'), 'port.borrow');
    await tester.enterText(_key('board-port-name'), '缓存消费');
    await _tap(tester, _key('board-port-save'));
    await _tap(tester, find.byTooltip('查找架构对象'));
    await tester.enterText(_key('board-find-query'), module);
    await tester.pumpAndSettle();
    await _tap(tester, _key('board-find:$module'));
    await _tap(tester, _key('add-board-port:$module'));
    await tester.enterText(_key('board-port-id'), 'port.cache');
    await tester.enterText(_key('board-port-name'), '缓存提供');
    await _tap(tester, _key('board-port-direction'));
    await _tap(tester, find.text('提供端口').last);
    await _tap(tester, _key('board-port-save'));

    await _tap(tester, _key('board-expand:$owner'));
    final gesture = await tester.startGesture(
      tester.getCenter(_key('board-port-wire:port.borrow')),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(_key('board-child:port.cache')));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.enterText(_key('board-port-link-id'), link);
    await tester.enterText(_key('board-port-link-name'), '缓存借用');
    await _tap(tester, _key('board-port-interaction'));
    await _tap(tester, find.text('资源访问').last);
    await _tap(tester, _key('board-port-save'));
    final planned = _board(tester).snapshot.blueprint;
    expect(ServiceAssemblyPlan.resolve(planned).valid, isFalse);
    await _tap(tester, _key('board-edge:$link'));
    await _tap(tester, _key('configure-board-resource:$link'));
    await _tap(tester, _key('board-resource-local-cache:$link'));
    await _tap(tester, _key('board-port-save'));
    final selected = _board(tester).snapshot.blueprint;
    final assembled = ServiceAssemblyPlan.resolve(selected);
    expect(assembled.diagnostics, isEmpty);
    final access = assembled.localCacheAccesses.single;
    expect(
      (access.id, access.owner, access.module.spec.id),
      (link, owner, module),
    );
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot.blueprint, same(planned));
    await _tap(tester, find.byTooltip('重做画板编辑'));
    expect(_board(tester).snapshot.blueprint, same(selected));
    await _tap(tester, find.text('保存草稿').first);
    expect(store.saved!.toJson()..remove('editorView'), selected.toJson());
    expect(BoardLayout.read(store.saved!.editorView)!.expandedServices, {
      owner,
    });
    files.exported = codec.encode(store.saved!);
    await _tap(tester, _key('workbench-architecture-board'));
    expect(find.byType(ArchitectureBoard), findsNothing);
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    final reopened = ServiceAssemblyPlan.resolve(
      _board(tester).snapshot.blueprint,
    );
    expect(reopened.localCacheAccesses.single.toJson(), access.toJson());
    expect(tester.takeException(), isNull);
  });

  testWidgets('规划模块和设计端口可从画板创建并拖线，折叠和重开保留引用', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const owner = 'role.service1';
    const codec = BlueprintCodec();
    final fixture = const ModuleEditing()
        .previewMigration(
          const ServiceDesignEditing().add(
            BlueprintDocument(
              project: const ProjectSpec(id: 'port-canvas', name: '端口画板'),
              extensions: {
                RuntimeBoundary.extensionKey: RuntimeBoundary.offline()
                    .toJson(),
              },
            ),
            ServiceRuntimeLocation.local,
          ),
        )
        .upgraded!;
    final files = _Files()..exported = codec.encode(fixture);
    final store = _Store();
    await tester.pumpWidget(
      PrototypeBuilderApp(
        fileActions: BlueprintFileActions(
          store: store,
          filePicker: files,
          files: files,
        ),
      ),
    );
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    final node = _key('board-node:$owner');
    await _tap(tester, node);
    await _tap(tester, _key('board-section:capabilities'));
    await _tap(tester, _key('add-planning-module:$owner'));
    await tester.enterText(_key('field:new:id'), 'web.canvas');
    await tester.enterText(_key('field:new:name'), 'Web 模块');
    await _tap(tester, _key('planning-module-save'));
    final declared = _board(tester).snapshot.blueprint;
    expect(declared.architecture.moduleInstances.single.isPlanningOnly, isTrue);
    expect(
      _board(tester).readiness.blockers.map((issue) => issue.diagnostic?.code),
      contains(ServiceAssemblyPlan.planningModuleDiagnosticCode),
    );
    await _tap(tester, node);
    await _tap(tester, _key('add-board-port:$owner'));
    await tester.enterText(_key('board-port-id'), 'port.client');
    await tester.enterText(_key('board-port-name'), '缓存请求');
    await _tap(tester, _key('board-port-save'));

    await _tap(tester, find.byTooltip('查找架构对象'));
    await tester.enterText(_key('board-find-query'), 'web.canvas');
    await tester.pumpAndSettle();
    await _tap(tester, _key('board-find:web.canvas'));
    await _tap(tester, _key('add-board-port:web.canvas'));
    await tester.enterText(_key('board-port-id'), 'port.cache');
    await tester.enterText(_key('board-port-name'), '缓存访问');
    await _tap(tester, _key('board-port-direction'));
    await _tap(tester, find.text('提供端口').last);
    await _tap(tester, _key('board-port-save'));
    expect(
      _board(
        tester,
      ).snapshot.blueprint.architecture.moduleInstances.single.portRefs,
      ['port.cache'],
    );
    final beforeRename = _board(tester).snapshot.blueprint;
    await _tap(tester, find.text('归属 · web.canvas'));
    await _tap(tester, _key('configure-module:web.canvas'));
    expect(
      _key('field:web.canvas:runtime.cache.local.maxEntries'),
      findsNothing,
    );
    await tester.enterText(_key('field:web.canvas:name'), 'Web 接入');
    await _tap(tester, _key('planning-module-save'));
    expect(
      _board(
        tester,
      ).snapshot.blueprint.architecture.moduleInstances.single.name,
      'Web 接入',
    );
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot.blueprint, same(beforeRename));
    await _tap(tester, find.byTooltip('重做画板编辑'));
    final beforeBinding = _board(tester).snapshot.blueprint;
    await _tap(tester, _key('bind-request-port-module:web.canvas'));
    final bound = _board(tester).snapshot.blueprint;
    final requestModule = bound.architecture.moduleInstances.single;
    expect(requestModule.isRequestPortModule, isTrue);
    expect(requestModule.ownerRef, owner);
    expect(requestModule.portRefs, ['port.cache']);
    expect(
      _board(tester).readiness.blockers.map((issue) => issue.diagnostic?.path),
      contains('architecture.moduleInstances.web.canvas.portRefs'),
    );
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot.blueprint, same(beforeBinding));
    await _tap(tester, _key('remove-module:web.canvas'));
    expect(find.textContaining('请先解除引用'), findsOneWidget);
    expect(
      _board(
        tester,
      ).snapshot.blueprint.architecture.moduleInstances.single.portRefs,
      ['port.cache'],
    );

    final toggle = _key('board-expand:$owner');
    await _tap(tester, toggle);
    final wire = _key('board-port-wire:port.client');
    final provider = _key('board-child:port.cache');
    final from = tester.getCenter(wire);
    final to = tester.getCenter(provider);
    final mouse = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(-30, 0));
    await tester.pump();
    await mouse.moveTo(to);
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
    expect(find.text('添加端口关系').last, findsOneWidget);
    await tester.enterText(_key('board-port-link-id'), 'link.canvas.read');
    await tester.enterText(_key('board-port-link-name'), '读取缓存');
    await _tap(tester, _key('board-port-save'));
    await _tap(tester, wire);
    await _tap(tester, provider);
    await tester.enterText(
      _key('board-port-link-id'),
      'link.canvas.invalidate',
    );
    await tester.enterText(_key('board-port-link-name'), '清理缓存');
    await _tap(tester, _key('board-port-interaction'));
    await _tap(tester, find.text('单向消息').last);
    await _tap(tester, _key('board-port-save'));
    final design = _board(tester).snapshot.blueprint;
    final link = ArchitecturePortLink.read(design.architecture.links.first)!;
    expect(
      (link.sourcePortRef, link.targetPortRef),
      ('port.client', 'port.cache'),
    );
    expect(_board(tester).readiness.ready, isFalse);

    final edge = _key('board-edge:link.canvas.read');
    final secondEdge = _key('board-edge:link.canvas.invalidate');
    expect(secondEdge, findsOneWidget);
    expect(tester.getCenter(secondEdge), isNot(tester.getCenter(edge)));
    final expandedEdge = tester.getCenter(edge) - tester.getCenter(node);
    await _tap(tester, toggle);
    expect(_board(tester).snapshot.blueprint, same(design));
    expect(wire, findsNothing);
    expect(edge, findsOneWidget);
    expect(secondEdge, findsOneWidget);
    expect(
      tester.getCenter(edge) - tester.getCenter(node),
      isNot(expandedEdge),
    );
    await _tap(tester, edge);
    expect(_key('configure-board-port-link:link.canvas.read'), findsOneWidget);
    await _tap(tester, _key('remove-board-port-link:link.canvas.read'));
    expect(
      _board(tester).snapshot.blueprint.architecture.links.single.id,
      'link.canvas.invalidate',
    );
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot.blueprint, same(design));
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(wire, findsOneWidget);
    expect(edge, findsOneWidget);

    await _tap(tester, find.text('保存草稿'));
    expect(store.saved!.architecture.links.first.refs, [
      'port.client',
      'port.cache',
    ]);
    expect(store.saved!.architecture.moduleInstances.single.name, 'Web 接入');
    expect(BoardLayout.read(store.saved!.editorView)!.expandedServices, {
      owner,
    });
    await _tap(tester, find.byTooltip('导出蓝图或目录'));
    await _tap(tester, find.text('蓝图与组合报告'));
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    expect(_board(tester).snapshot.blueprint.architecture.links.first.refs, [
      'port.client',
      'port.cache',
    ]);
    expect(wire, findsOneWidget);
    expect(edge, findsOneWidget);
    expect(secondEdge, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('画板分别配置 Redis 外部地址和两个模块草稿', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const codec = BlueprintCodec();
    final service = const ServiceDesignEditing().add(
      BlueprintDocument(
        schemaVersion: ModuleInstanceSpec.schemaVersion,
        project: const ProjectSpec(id: 'redis-board', name: 'Redis modules'),
        extensions: {RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson()},
      ),
      ServiceRuntimeLocation.local,
    );
    final draft = const ArchitectureDependencyEditing().add(service, ArchitectureDependency.redis);
    final backend = draft.architecture.components.single.id;
    final files = _Files()..exported = codec.encode(draft);
    await tester.pumpWidget(PrototypeBuilderApp(fileActions: BlueprintFileActions(
      store: _Store(), filePicker: files, files: files,
    )));
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, _key('board-node:$backend'));
    await _tap(tester, find.text('配置组件'));
    final endpoint = _key('redis-endpoint:$backend');
    await tester.enterText(endpoint, '127.0.0.1:65536');
    await _tap(tester, find.text('保存配置'));
    expect(find.text('Redis 地址使用 host:port，端口须为 1–65535。'), findsOneWidget);
    await tester.enterText(endpoint, '127.0.0.1:29479');
    await _tap(tester, find.text('保存配置'));

    await _tap(tester, _key('board-node:role.service1'));
    await _tap(tester, _key('board-section:capabilities'));
    const ttl = 'runtime.cache.redis.ttlMillis';
    for (final (id, value) in [('redis-a', '1200'), ('redis-b', '30000')]) {
      await _tap(tester, _key('add-redis-cache-module:role.service1'));
      await tester.enterText(_key('field:new:id'), id);
      await tester.enterText(_key('field:new:name'), 'Redis cache');
      await _tap(tester, _key('cache-module-save'));
      await _tap(tester, _key('module:$id'));
      await tester.enterText(_key('field:$id:$ttl'), value);
      await _tap(tester, _key('cache-module-save'));
    }
    final reopened = codec.decode(codec.encode(_board(tester).snapshot.blueprint));
    expect(reopened.architecture.components.single.attributes[ArchitectureDependency.redisEndpointField], '127.0.0.1:29479');
    expect(reopened.architecture.moduleInstances.map((module) => module.configuration[ttl]), [1200, 30000]);
    expect(ServiceAssemblyPlan.resolve(reopened).valid, isFalse);
    expect(tester.takeException(), isNull);
  });

  for (final mongo in [false, true]) {
    final provider = mongo ? 'MongoDB' : 'PostgreSQL';
    final keyPrefix = mongo ? 'mongo' : 'postgresql';
    testWidgets('画板配置 $provider 公开目标、模块预算和资源绑定', (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const codec = BlueprintCodec();
      const owner = 'role.service1';
      const module = 'db-a';
      const link = 'link.postgresql';
      final timeout = 'runtime.repository.$keyPrefix.operationTimeoutMillis';
      var draft = const ServiceDesignEditing().add(
        BlueprintDocument(
          schemaVersion: ModuleInstanceSpec.schemaVersion,
          project: ProjectSpec(id: '$keyPrefix-board', name: 'Repository modules'),
          extensions: {RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson()},
        ),
        ServiceRuntimeLocation.local,
      );
      draft = const ArchitectureDependencyEditing().add(draft,
          mongo ? ArchitectureDependency.mongo : ArchitectureDependency.postgresql);
      final backend = draft.architecture.components.single.id;
      draft = const ModuleEditing().apply(draft, mongo
          ? const AddMongoRepositoryModule(module, ownerRef: owner, name: 'Repository A')
          : const AddPostgresqlRepositoryModule(module, ownerRef: owner, name: 'Repository A'), base: draft);
      for (final command in <PortEdit>[
        AddArchitecturePort(ArchitecturePort(id: 'port.db.consume', name: 'Consume', ownerRef: module, direction: PortDirection.consume)),
        AddArchitecturePort(ArchitecturePort(id: 'port.db.provide', name: 'Provide', ownerRef: backend, direction: PortDirection.provide)),
        const SaveArchitecturePortLink(link, name: 'PostgreSQL backend', sourcePortRef: 'port.db.consume',
            targetPortRef: 'port.db.provide', interaction: PortInteraction.resourceAccess),
      ]) {
        draft = const ArchitecturePortEditing().apply(draft, command, base: draft);
      }
      final files = _Files()..exported = codec.encode(draft);
      final store = _Store();
      await tester.pumpWidget(PrototypeBuilderApp(fileActions: BlueprintFileActions(
        store: store, filePicker: files, files: files,
      )));
      await _tap(tester, find.byTooltip('导入蓝图 JSON'));
      await _tap(tester, _key('workbench-architecture-board'));
      await _tap(tester, _key('board-node:$backend'));
      await _tap(tester, find.text('配置组件'));
      final database = mongo ? 'repo_mongo_a' : 'repo_a';
      await tester.enterText(_key('$keyPrefix-endpoint:$backend'), mongo ? '127.0.0.1:29617' : '127.0.0.1:29543');
      await tester.enterText(_key('$keyPrefix-database:$backend'), mongo ? 'admin' : database);
      if (!mongo) await tester.enterText(_key('postgresql-table:$backend'), 'schema.records');
      await _tap(tester, find.text('保存配置'));
      expect(find.text(mongo ? '需要回环地址和业务数据库名。' : '需要回环地址、数据库名和表名。'), findsOneWidget);
      if (mongo) {
        await tester.enterText(_key('mongo-database:$backend'), database);
      } else {
        await tester.enterText(_key('postgresql-table:$backend'), 'records');
      }
      await _tap(tester, find.text('保存配置'));

      await _tap(tester, _key('board-edge:$link'));
      await _tap(tester, _key('configure-board-resource:$link'));
      await _tap(tester, _key('board-resource-$keyPrefix-repository:$link'));
      final table = _key('board-port-postgresql-resource-table:$link');
      if (!mongo) {
        final before = _board(tester).snapshot;
        await tester.enterText(table, 'public.records_login');
        await _tap(tester, _key('board-port-save'));
        expect(find.textContaining('PostgreSQL 表名需要'), findsOneWidget);
        expect(_board(tester).snapshot, same(before));
        await tester.enterText(table, 'records_login');
      } else {
        expect(table, findsNothing);
      }
      await _tap(tester, _key('board-port-save'));
      await _tap(tester, _key('board-node:$owner'));
      await _tap(tester, _key('board-section:capabilities'));
      await _tap(tester, _key('module:$module'));
      await tester.enterText(_key('field:$module:$timeout'), '1800');
      await _tap(tester, _key('cache-module-save'));
      await _tap(tester, find.text('保存草稿').first);
      final selected = ServiceAssemblyPlan.resolve(codec.decode(codec.encode(store.saved!)));
      expect(selected.diagnostics, isEmpty);
      if (mongo) {
        expect(selected.mongoRepositoryModules.single.target.database, database);
        expect(selected.mongoRepositoryModules.single.configuration[timeout]!.value, 1800);
      } else {
        final repository = selected.postgresqlRepositoryModules.single;
        expect(repository.target.database, database);
        expect(repository.target.table, 'records_login');
        expect(repository.configuration[timeout]!.value, 1800);
        await _tap(tester, _key('board-edge:$link'));
        await _tap(tester, _key('configure-board-resource:$link'));
        expect(tester.widget<TextFormField>(table).initialValue, 'records_login');
        await tester.enterText(table, '');
        await _tap(tester, _key('board-port-save'));
        final fallback = ServiceAssemblyPlan.resolve(_board(tester).snapshot.blueprint);
        expect(fallback.postgresqlRepositoryModules.single.target.table, 'records');
        await _tap(tester, find.byTooltip('撤销画板编辑'));
        final restored = ServiceAssemblyPlan.resolve(_board(tester).snapshot.blueprint);
        expect(restored.postgresqlRepositoryModules.single.target.table, 'records_login');
        await _tap(tester, _key('board-node:$owner'));
        await _tap(tester, _key('board-section:capabilities'));
      }

      await _tap(tester, _key('add-$keyPrefix-repository-module:$owner'));
      await tester.enterText(_key('field:new:id'), 'db-b');
      await tester.enterText(_key('field:new:name'), 'Repository B');
      await _tap(tester, _key('cache-module-save'));
      expect(_board(tester).snapshot.blueprint.architecture.moduleInstances.map((module) => module.id), ['db-a', 'db-b']);
      expect(ServiceAssemblyPlan.resolve(_board(tester).snapshot.blueprint).valid, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (kind, label, parameter, invalid, selected, diagnostic) in [
    ('local-actor', '本地 Actor', 'runtime.execution.actor.threads', '0', 3, '工作线程需要'),
    ('local-periodic-task', '周期维护任务', 'runtime.maintenance.periodic.intervalMillis', '9', 30, '触发间隔需要'),
    ('quartz-task', 'Quartz 调度', 'runtime.maintenance.quartz.second', '60', 30, 'UTC 秒需要'),
    ('startup-config', '启动配置', 'runtime.configuration.properties.maxFileBytes', '0', 2048, '配置文件大小上限需要'),
    ('csv-config', 'CSV 启动表', 'runtime.configuration.csv.maxFileBytes', '0', 2048, '单表文件大小上限需要'),
    ('csv-reload', 'CSV 热重载', 'runtime.configuration.csv.drainMillis', '99', 1500, '刷新关闭期限需要'),
    ('local-log', '本地日志', 'runtime.observability.log.recordCapacity', '0', 17, '日志记录保留容量需要'),
    ('local-metrics', '本地指标', 'runtime.observability.metrics.sampleCapacity', '0', 17, '指标样本保留容量需要'),
  ]) {
    testWidgets('画板显式添加$label并保存独立执行预算', (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const codec = BlueprintCodec();
      const owner = 'role.service1';
      final module = '$kind-test';
      final draft = const ServiceDesignEditing().add(
        BlueprintDocument(
          schemaVersion: ModuleInstanceSpec.schemaVersion,
          project: const ProjectSpec(id: 'actor-board', name: 'Actor module'),
          extensions: {RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson()},
        ),
        ServiceRuntimeLocation.local,
      );
      final files = _Files()..exported = codec.encode(draft);
      final store = _Store();
      await tester.pumpWidget(PrototypeBuilderApp(fileActions: BlueprintFileActions(
        store: store, filePicker: files, files: files,
      )));
      await _tap(tester, find.byTooltip('导入蓝图 JSON'));
      await _tap(tester, _key('workbench-architecture-board'));
      await _tap(tester, _key('board-node:$owner'));
      await _tap(tester, _key('board-section:capabilities'));
      if (kind == 'csv-config' || kind == 'csv-reload') {
        await _tap(tester, _key('edit-service-csv-schema:$owner'));
        await tester.enterText(_key('service-csv-schema-json'), '{"tables":[]}');
        await _tap(tester, _key('service-csv-schema-save'));
        expect(find.textContaining('需要 1–16 张表'), findsOneWidget);
        await tester.enterText(_key('service-csv-schema-json'),
            '{"tables":[{"name":"entry","file":"entry.csv","primary":"key","fields":[{"name":"key","type":"int32"}]}]}');
        await _tap(tester, _key('service-csv-schema-save'));
      }
      await _tap(tester, _key('add-$kind-module:$owner'));
      await tester.enterText(_key('field:new:id'), module);
      await tester.enterText(_key('field:new:name'), label);
      await _tap(tester, _key('cache-module-save'));
      if (kind == 'quartz-task') {
        final plan = ServiceAssemblyPlan.resolve(_board(tester).snapshot.blueprint);
        expect(plan.valid, isFalse);
        expect(plan.diagnostics.any((issue) => issue.explanation.contains('固定一个 UTC 时间字段')), isTrue);
      }
      await _tap(tester, _key('module:$module'));
      final field = _key('field:$module:$parameter');
      await tester.enterText(field, invalid);
      await _tap(tester, _key('cache-module-save'));
      expect(find.textContaining(diagnostic), findsOneWidget);
      await tester.enterText(field, selected.toString());
      await _tap(tester, _key('cache-module-save'));
      await _tap(tester, find.text('保存草稿').first);
      final plan = ServiceAssemblyPlan.resolve(codec.decode(codec.encode(store.saved!)));
      expect(plan.diagnostics, isEmpty);
      final (spec, configuration) = switch (kind) {
        'local-actor' => (plan.localActorModules.single.spec, plan.localActorModules.single.configuration),
        'local-periodic-task' || 'quartz-task' =>
          (plan.localPeriodicTaskModules.single.spec, plan.localPeriodicTaskModules.single.configuration),
        'startup-config' => (plan.startupConfigModules.single.spec, plan.startupConfigModules.single.configuration),
        'local-metrics' => (plan.localMetricsModules.single.spec, plan.localMetricsModules.single.configuration),
        'local-log' => (plan.localLogModules.single.spec, plan.localLogModules.single.configuration),
        _ => (plan.csvConfigModules.single.spec, plan.csvConfigModules.single.configuration),
      };
      expect(spec.ownerRef, owner);
      if (kind == 'csv-reload') expect(plan.csvConfigModules.single.reload, isTrue);
      expect(configuration[parameter]!.value, selected);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('旧 Kafka 调用升级由画板预览节点后明确接受', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const codec = BlueprintCodec();
    const editing = ServiceDesignEditing();
    var source = BlueprintDocument(
      project: const ProjectSpec(id: 'legacy-kafka', name: 'Legacy Kafka'),
      extensions: {RuntimeBoundary.extensionKey: RuntimeBoundary.serverOnly()
          .copyWith(deployment: ServerDeployment.singleMachine).toJson()},
    );
    for (final (role, process) in [('role.service1', 'process.a'), ('role.service2', 'process.b')]) {
      source = editing.add(source, ServiceRuntimeLocation.server);
      source = editing.placeInProcess(source, roleId: role, processId: process);
      source = editing.configureEndpoint(source, roleId: role, transport: 'tcp', enabled: true);
    }
    source = const ServiceCallEditing().add(source,
        source: 'role.service1', target: 'role.service2', operations: ['lookup'],
        transport: ServiceCallTransport.kafka, semantics: ServiceOperationSemantics.readOnly);
    final json = source.toJson();
    final graph = json['architecture'] as Map;
    final link = source.architecture.links.single;
    graph['components'] = [];
    graph['links'] = [
      link.copyWith(refs: link.refs.take(2).toList(),
          attributes: {...link.attributes}..remove('brokerRef')).toJson(),
    ];
    final original = BlueprintDocument.fromJson(json);
    final store = _Store();
    final files = _Files()..exported = codec.encode(original);
    await tester.pumpWidget(PrototypeBuilderApp(
      fileActions: BlueprintFileActions(store: store, filePicker: files, files: files),
    ));
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('board-node:role.service1'));
    await _tap(tester, _key('board-section:capabilities'));
    await _tap(tester, _key('cache-module-preview-upgrade'));
    expect(_key('cache-module-accept-upgrade'), findsNothing);
    await _tap(tester, _key('cache-module-preview-kafka-upgrade'));
    expect(find.textContaining('添加外部节点'), findsOneWidget);
    expect(codec.encode(_board(tester).snapshot.blueprint), codec.encode(original));
    await _tap(tester, _key('cache-module-accept-upgrade'));
    final upgraded = _board(tester).snapshot.blueprint;
    expect(upgraded.schemaVersion, '2.0.0');
    expect(upgraded.architecture.links.single.id, link.id);
    expect(upgraded.architecture.links.single.attributes['brokerRef'],
        upgraded.architecture.components.single.id);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(codec.encode(_board(tester).snapshot.blueprint), codec.encode(original));
  });

  testWidgets('画板模块编辑、撤销和重开保留双缓存的独立有效值', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = _Store();
    final files = _Files();
    await tester.pumpWidget(
      PrototypeBuilderApp(
        fileActions: BlueprintFileActions(
          store: store,
          filePicker: files,
          files: files,
        ),
      ),
    );
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, find.byTooltip('画板工具'));
    await _tap(tester, find.text('添加本地模块'));
    await _tap(tester, _key('board-section:capabilities'));
    expect(_board(tester).snapshot.blueprint.schemaVersion,
        ModuleInstanceSpec.schemaVersion);
    expect(_key('cache-module-preview-upgrade'), findsNothing);
    expect(find.text('按需添加现成能力'), findsNothing);
    for (final id in ['cache-fast', 'cache-reference']) {
      await _tap(tester, _key('add-cache-module:role.service1'));
      await tester.enterText(_key('field:new:id'), id);
      await tester.enterText(_key('field:new:name'), '同名缓存');
      await _tap(tester, _key('cache-module-save'));
    }
    final collapsed = _board(tester).snapshot;
    final toggle = _key('board-expand:role.service1');
    await _tap(tester, toggle);
    expect(_board(tester).snapshot.blueprint, same(collapsed.blueprint));
    final expanded = BoardLayout.read(_board(tester).snapshot.view)!;
    expect(expanded.positions, BoardLayout.read(collapsed.view)!.positions);
    expect(expanded.expandedServices, {'role.service1'});
    await _tap(tester, _key('board-child:cache-fast'));
    expect(_key('module:cache-fast'), findsOneWidget);
    expect(_key('module:cache-reference'), findsNothing);
    await _tap(tester, _key('configure-module:cache-fast'));
    final capacity = _key('field:cache-fast:runtime.cache.local.maxEntries');
    await tester.enterText(capacity, '0');
    await _tap(tester, _key('cache-module-save'));
    expect(find.text('需要1–4096条的启动整数值。'), findsOneWidget);
    await tester.enterText(capacity, '2');
    await _tap(tester, _key('cache-module-save'));

    final configured = _board(tester).snapshot.blueprint;
    final plan = ServiceAssemblyPlan.resolve(configured);
    expect(plan.valid, isTrue);
    final modules = {
      for (final cache in plan.localCacheModules) cache.spec.id: cache,
    };
    expect(
      modules['cache-fast']!
          .configuration['runtime.cache.local.maxEntries']!
          .value,
      2,
    );
    expect(
      modules['cache-reference']!
          .configuration['runtime.cache.local.maxEntries']!
          .value,
      1024,
    );
    expect(plan.services.single.features, isEmpty);
    expect(plan.network, isFalse);

    await _tap(tester, _key('remove-module:cache-fast'));
    expect(
      _board(tester).snapshot.blueprint.architecture.moduleInstances,
      hasLength(1),
    );
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot.blueprint, same(configured));
    await _tap(tester, find.byTooltip('重做画板编辑'));
    expect(
      _board(tester).snapshot.blueprint.architecture.moduleInstances,
      hasLength(1),
    );
    await _tap(tester, find.byTooltip('撤销画板编辑'));

    await _tap(tester, toggle);
    expect(_board(tester).snapshot.blueprint, same(configured));
    expect(_key('board-child:cache-fast'), findsNothing);
    await _tap(tester, find.byTooltip('查找架构对象'));
    await tester.enterText(_key('board-find-query'), '同名缓存 cache-reference');
    await tester.pumpAndSettle();
    expect(_key('board-find:cache-fast'), findsNothing);
    await _tap(tester, _key('board-find:cache-reference'));
    expect(_key('module:cache-reference'), findsOneWidget);
    expect(_key('module:cache-fast'), findsNothing);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_key('board-child:cache-fast'), findsOneWidget);
    await _tap(tester, find.byTooltip('重做画板编辑'));
    expect(_key('board-child:cache-fast'), findsNothing);
    await _tap(tester, find.byTooltip('撤销画板编辑'));

    await _tap(tester, find.text('保存草稿'));
    await _tap(tester, find.byTooltip('导出蓝图或目录'));
    await _tap(tester, find.text('蓝图与组合报告'));
    const codec = BlueprintCodec();
    expect(
      codec.encode(codec.decode(files.exported!)),
      codec.encode(store.saved!),
    );
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    expect(
      codec.normalize(_board(tester).snapshot.blueprint)['architecture'],
      codec.normalize(configured)['architecture'],
    );
    expect(_key('board-child:cache-fast'), findsOneWidget);
    expect(_key('board-child:cache-reference'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final export in [false, true]) {
    final action = export ? '导出蓝图' : '保存草稿';
    testWidgets('$action 必须先提交画板关系设置', (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const codec = BlueprintCodec();
      final store = _Store();
      final files = _Files();
      await tester.pumpWidget(
        PrototypeBuilderApp(
          fileActions: BlueprintFileActions(
            store: store,
            filePicker: files,
            files: files,
          ),
        ),
      );
      await _tap(tester, _key('workbench-architecture-board'));
      await _tap(tester, _key('board-add-server'));
      await _tap(tester, _key('board-add-server'));
      await _tap(tester, _key('board-port:role.service1'));
      await _tap(tester, _key('board-node:role.service2'));

      Future<void> persist() async {
        if (export) {
          await _tap(tester, find.byTooltip('导出蓝图或目录'));
          await _tap(tester, find.text('蓝图与组合报告'));
        } else {
          await _tap(tester, find.text('保存草稿'));
        }
      }

      // 连线已在侧栏待提交，尚未编辑表单字段。
      await persist();
      expect(store.saved, isNull);
      expect(files.exported, isNull);
      expect(find.textContaining('取消新建关系'), findsOneWidget);
      await tester.enterText(_key('service-call-operations'), 'measure');

      await persist();
      expect(store.saved, isNull);
      expect(files.exported, isNull);
      expect(find.textContaining('请先保存关系设置'), findsOneWidget);
      expect(
        tester.widget<TextField>(_key('service-call-operations')).controller!.text,
        'measure',
      );
      expect(_board(tester).snapshot.blueprint.architecture.links, isEmpty);

      await _tap(tester, find.text('保存调用'));
      await persist();
      final saved = export ? codec.decode(files.exported!) : store.saved!;
      expect(ServiceCallLink.read(saved.architecture.links.single)!.operations, {
        'measure',
      });
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('新连线在进入审查或表单前需要确认放弃', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const PrototypeBuilderApp());
    final board = _key('workbench-architecture-board');
    await _tap(tester, board);
    await _tap(tester, _key('board-add-server'));
    await _tap(tester, _key('board-add-server'));
    await _tap(tester, _key('board-port:role.service1'));
    await _tap(tester, _key('board-node:role.service2'));
    final initial = _board(tester).snapshot;
    final discard = find.text('放弃未保存的关系设置？');

    await _tap(tester, _key('board-open-review'));
    expect(discard, findsOneWidget);
    await _tap(tester, find.text('继续编辑'));
    expect(_board(tester).snapshot, initial);
    expect(find.text('新建调用'), findsOneWidget);

    await _tap(tester, board);
    expect(discard, findsOneWidget);
    await _tap(tester, find.text('放弃修改'));
    expect(find.byType(ArchitectureBoard), findsNothing);
    await _tap(tester, board);
    expect(_board(tester).snapshot, initial);
    expect(find.text('新建调用'), findsNothing);
  });

  testWidgets('导入替换前保留尚未填字段的新连线', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const codec = BlueprintCodec();
    final store = _Store();
    final files = _Files()
      ..exported = codec.encode(
        const BlueprintDocument(
          project: ProjectSpec(id: 'next-project', name: '待打开项目'),
        ),
      );
    await tester.pumpWidget(
      PrototypeBuilderApp(
        fileActions: BlueprintFileActions(
          store: store,
          filePicker: files,
          files: files,
        ),
      ),
    );
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, _key('board-add-server'));
    await _tap(tester, _key('board-add-server'));
    await _tap(tester, find.text('保存草稿'));
    final existing = codec.encode(store.saved!);
    await _tap(tester, _key('board-port:role.service1'));
    await _tap(tester, _key('board-node:role.service2'));
    final importButton = find.byTooltip('导入蓝图 JSON');
    final confirm = find.text('放弃未保存的关系设置？');
    await _tap(tester, importButton);
    expect(confirm, findsOneWidget);
    expect(find.text('应用并继续'), findsOneWidget);
    await _tap(tester, find.text('继续编辑'));
    expect(find.text('新建调用'), findsOneWidget);
    expect(codec.encode(store.saved!), existing);
    await _tap(tester, importButton);
    await _tap(tester, find.text('放弃修改'));
    expect(confirm, findsNothing);
    expect(_board(tester).snapshot.blueprint.project.id, 'next-project');
    expect(find.text('新建调用'), findsNothing);
    expect(codec.encode(store.saved!), existing);
  });

  testWidgets('Kafka 出站与入站分段，同一节点对可分别编辑多条关系', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _tap(tester, find.text('其他可运行起点'));
    await _tap(tester, _key('runtime-example:distributed'));
    await _tap(tester, _key('use-runtime-example'));
    final initial = _board(tester).snapshot.blueprint;
    final broker = initial.architecture.components.single.id;
    final first = initial.architecture.links.single.id;
    expect(_key('board-edge:$first:out'), findsOneWidget);
    expect(_key('board-edge:$first:in'), findsOneWidget);

    await _tap(tester, _key('board-port:role.service1'));
    await _tap(tester, _key('board-node:$broker'));
    await _tap(
      tester,
      find.widgetWithText(DropdownButtonFormField<String>, '处理服务'),
    );
    await _tap(tester, find.text('业务服务').last);
    await tester.enterText(_key('service-call-name'), '查询副本配置');
    await tester.enterText(_key('service-call-operations'), 'getConfig');
    await _tap(tester, find.text('保存调用'));
    final current = _board(tester);
    expect(current.readiness.ready, isTrue);
    expect(current.snapshot.blueprint.architecture.links, hasLength(2));
    final second = current.snapshot.blueprint.architecture.links.last.id;
    expect(_key('board-edge:$second:out'), findsOneWidget);
    expect(_key('board-edge:$second:in'), findsOneWidget);
    expect(
      (tester.getCenter(_key('board-edge:$second:out')) -
              tester.getCenter(_key('board-edge:$first:out')))
          .distance,
      greaterThan(108),
    );

    await _tap(tester, _key('board-node:$broker'));
    await _tap(tester, _key('board-relation:$broker:$first'));
    expect(
      tester.widget<TextField>(_key('service-call-name')).controller!.text,
      '接入服务调用业务服务',
    );
    await _rightClick(tester, tester.getCenter(_key('board-edge:$second:in')));
    await _tap(tester, find.text('配置关系与方式'));
    expect(
      tester.widget<TextField>(_key('service-call-name')).controller!.text,
      '查询副本配置',
    );
    await _tap(tester, find.byTooltip('交换调用方向'));
    await _tap(tester, find.text('保存调用'));
    final reversed = ServiceCallLink.read(
      _board(tester).snapshot.blueprint.architecture.links.last,
    )!;
    expect(
      (reversed.id, reversed.source, reversed.target, reversed.brokerRef),
      (second, 'role.service2', 'role.service1', broker),
    );
    expect(reversed.operations, {'getConfig'});
    final cycleIds = _board(tester).readiness.blockers
        .where((issue) => issue.message.contains('参与服务调用循环'))
        .expand((issue) => issue.diagnostic!.relatedIds);
    expect(cycleIds, unorderedEquals([first, second]));
    await _tap(tester, _key('service-call-return-directly'));
    await _tap(tester, find.text('保存调用'));
    final terminal = ServiceCallLink.read(
      _board(tester).snapshot.blueprint.architecture.links.last,
    )!;
    expect(terminal.id, second);
    expect(terminal.returnsDirectly, isTrue);
    expect(_board(tester).readiness.ready, isTrue);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).readiness.blockers, hasLength(2));
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).readiness.ready, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('右键新建反向接口，明确直接返回后两条调用都可装配', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final starter = RuntimeStarter.distributed.create(
      const BlueprintDocument(
        project: ProjectSpec(id: 'reverse-link', name: '反向关系'),
      ),
    );
    final base = const ServiceCallEditing().remove(
      starter,
      starter.architecture.links.single.id,
    );
    final forward = const ArchitectureDependencyEditing().saveInterface(
      base,
      type: ArchitectureInterface.http,
      source: 'role.service1',
      target: 'role.service2',
      name: '查询目录',
      protocol: 'HTTP',
      method: 'GET',
      path: '/catalog',
      port: 18551,
      assemble: true,
      operation: 'inspect',
    );
    final original = forward.architecture.links.single;
    final files = _Files()..exported = const BlueprintCodec().encode(forward);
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
    await _rightClick(
      tester,
      tester.getCenter(_key('board-edge:${original.id}')),
    );
    await _tap(tester, find.text('新建反向关系'));
    expect(find.text('出站 · 业务服务 → 入站 · 接入服务'), findsOneWidget);
    expect(tester.widget<TextFormField>(_key('接口路径')).initialValue, isEmpty);
    await tester.enterText(_key('名称'), '查询状态');
    await tester.enterText(_key('接口路径'), '/status');
    await _tap(tester, _key('board-interface-http-runtime'));
    await tester.enterText(_key('接收方只读业务操作'), 'inspect');
    await _tap(tester, _key('board-interface-return-directly'));
    await tester.enterText(_key('接收端端口'), '18552');
    await tester.pumpAndSettle();
    await _tap(tester, find.widgetWithText(FilledButton, '保存接口关系'));
    final board = _board(tester);
    final links = board.snapshot.blueprint.architecture.links;
    expect(links, hasLength(2));
    expect(links.first.toJson(), original.toJson());
    final reverse = ServiceCallLink.read(links.last)!;
    expect(reverse.source, 'role.service2');
    expect(reverse.target, 'role.service1');
    expect(reverse.returnsDirectly, isTrue);
    expect(board.readiness.ready, isTrue);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot.blueprint.architecture.links, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('并行接口的监听修改可一次同步并整体撤销', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final starter = RuntimeStarter.distributed.create(
      const BlueprintDocument(
        project: ProjectSpec(id: 'shared-listener', name: '共享接收端'),
      ),
    );
    final base = const ServiceCallEditing().remove(
      starter,
      starter.architecture.links.single.id,
    );
    BlueprintDocument withPath(BlueprintDocument design, String path) =>
        const ArchitectureDependencyEditing().saveInterface(
          design,
          type: ArchitectureInterface.http,
          source: 'role.service1',
          target: 'role.service2',
          name: path,
          protocol: 'HTTPS',
          method: 'GET',
          path: path,
          port: 18555,
          assemble: true,
          operation: 'inspect',
        );
    final fixture = withPath(withPath(base, '/catalog'), '/status');
    final original = fixture.architecture.links;
    final files = _Files()..exported = const BlueprintCodec().encode(fixture);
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
    expect(find.textContaining('已导入蓝图'), findsOneWidget);
    await _tap(tester, _key('workbench-architecture-board'));
    expect(find.textContaining('已导入蓝图'), findsNothing);
    await _rightClick(
      tester,
      tester.getCenter(_key('board-edge:${original.first.id}')),
    );
    await _tap(tester, find.text('配置关系与方式'));
    await tester.ensureVisible(_key('接收端端口'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('接收端端口'), '18556');
    await tester.pumpAndSettle();
    await _tap(tester, _key('board-sync-direct-listener'));
    expect(
      tester.widget<CheckboxListTile>(_key('board-sync-direct-listener')).value,
      isTrue,
    );
    await _tap(tester, find.widgetWithText(FilledButton, '保存接口关系'));
    final board = _board(tester);
    final links = board.snapshot.blueprint.architecture.links;
    expect(links.map((link) => link.id), original.map((link) => link.id));
    expect(links.map((link) => ServiceDirectRoute.read(link).port), [
      18556,
      18556,
    ]);
    expect(links.map((link) => ServiceDirectRoute.read(link).path), [
      '/catalog',
      '/status',
    ]);
    expect(board.readiness.ready, isTrue);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(
      _board(
        tester,
      ).snapshot.blueprint.architecture.links.map((link) => link.toJson()),
      original.map((link) => link.toJson()),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('直连诊断可对照同组关系和导入入口，逐组修复', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final starter = RuntimeStarter.distributed.create(
      const BlueprintDocument(
        project: ProjectSpec(id: 'route-conflicts', name: '直连诊断'),
      ),
    );
    final base = const ServiceCallEditing().remove(
      starter,
      starter.architecture.links.single.id,
    );
    BlueprintDocument withRoute(BlueprintDocument b, String name, int port) =>
        const ArchitectureDependencyEditing().saveInterface(
          b,
          type: ArchitectureInterface.http,
          source: 'role.service1',
          target: 'role.service2',
          name: name,
          protocol: 'HTTPS',
          method: 'GET',
          path: '/v1/inspect',
          port: port,
          assemble: true,
          operation: 'inspect',
        );
    final routes = withRoute(withRoute(base, '目录查询', 18568), '详情查询', 18569);
    final [first, second] = routes.architecture.links;
    final withIngress = const ServiceDesignEditing().configureEndpoint(
      routes,
      roleId: 'role.service1',
      transport: 'tcp',
      enabled: true,
      port: 18568,
    );
    final data = withIngress.toJson();
    final ingress = (data['architecture'] as Map)['endpoints'].single as Map;
    const ingressId = 'endpoint.imported-gateway';
    ingress['id'] = ingressId;
    ingress['name'] = '导入的接入端口';
    final design = BlueprintDocument.fromJson(data);
    final files = _Files()..exported = const BlueprintCodec().encode(design);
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
    final scene = find.byType(ArchitectureBoardScene);
    String? selection() =>
        tester.widget<ArchitectureBoardScene>(scene).selected?.id;
    final blockers = _board(tester).readiness.blockers;
    expect(blockers, hasLength(3));
    final duplicate = blockers.singleWhere(
      (item) => item.message.contains('GET /v1/inspect'),
    );
    final diagnostic = duplicate.diagnostic!;
    await _tap(tester, find.text('设计问题 3'));
    await _tap(tester, find.widgetWithText(ListTile, duplicate.message));
    expect(selection(), first.id);
    final compare = find.byKey(
      ValueKey((diagnostic.code, diagnostic.path, diagnostic.explanation)),
    );
    await _tap(
      tester,
      find.descendant(of: compare, matching: find.text('对照关联配置（2）')),
    );
    final peer = find.descendant(
      of: compare,
      matching: _key('board-issue-related:${second.id}'),
    );
    expect(
      (tester.widget<ListTile>(peer).subtitle as Text).data,
      allOf(
        contains('接入服务 → 业务服务'),
        contains('GET /v1/inspect'),
        contains('18569'),
      ),
    );
    final path = _key('接口路径');
    await tester.ensureVisible(path);
    await tester.enterText(path, '/unsaved');
    await _tap(tester, peer);
    expect(find.text('放弃未保存的关系设置？'), findsOneWidget);
    await _tap(tester, find.text('继续编辑'));
    expect(selection(), first.id);
    await _tap(tester, peer);
    await _tap(tester, find.text('放弃修改'));
    expect(selection(), second.id);
    expect(
      _board(tester).snapshot.blueprint.architecture.links.first.toJson(),
      first.toJson(),
    );

    await tester.ensureVisible(path);
    await tester.enterText(path, '/v1/details');
    final port = _key('接收端端口');
    await tester.ensureVisible(port);
    await tester.enterText(port, '18568');
    await tester.pumpAndSettle();
    await _tap(tester, _key('board-sync-direct-listener'));
    expect(
      tester.widget<CheckboxListTile>(_key('board-sync-direct-listener')).value,
      isTrue,
    );
    await _tap(tester, find.widgetWithText(FilledButton, '保存接口关系'));
    final remaining = _board(tester).readiness.blockers.single.diagnostic!;
    expect(remaining.relatedIds, [first.id, second.id, ingressId]);
    await _tap(tester, find.text('对照关联配置（3）'));
    await _tap(tester, _key('board-issue-related:$ingressId'));
    expect(selection(), ingressId);
    expect(find.text('正在定位：导入的接入端口'), findsOneWidget);
    final ingressAddress = _key('service-host:tcp');
    await tester.enterText(ingressAddress, '::1');
    await tester.pumpAndSettle();
    final ready = _board(tester);
    expect(ready.readiness.ready, isTrue);
    final savedIngress = ready.snapshot.blueprint.architecture.endpoints.single;
    expect(savedIngress.id, ingressId);
    expect(savedIngress.attributes['bind'], {
      'address': '::1',
      'port': 18568,
      'transport': 'tcp',
    });
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(
      _board(tester).readiness.blockers.single.diagnostic!.relatedIds,
      remaining.relatedIds,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('服务器间 HTTP 接口保留有向方法路径和两端材料', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _tap(tester, find.text('其他可运行起点'));
    await _tap(tester, _key('runtime-example:distributed'));
    await _tap(tester, _key('use-runtime-example'));
    await _tap(tester, _key('board-port:role.service1'));
    await _tap(tester, _key('board-node:role.service2'));
    expect(find.text('跨进程调用（Kafka）'), findsOneWidget);
    await _tap(tester, find.text('改为 HTTP 接口规划'));
    expect(_board(tester).snapshot.blueprint.architecture.links, hasLength(1));
    expect(find.text('出站 · 接入服务 → 入站 · 业务服务'), findsOneWidget);
    await _tap(tester, find.text('保存接口关系'));
    expect(find.textContaining('以 / 开头'), findsOneWidget);
    expect(_board(tester).snapshot.blueprint.architecture.links, hasLength(1));

    await _tap(
      tester,
      find.widgetWithText(DropdownButtonFormField<String>, '请求方法'),
    );
    await _tap(tester, find.text('HEAD').last);
    await tester.enterText(
      find.widgetWithText(TextFormField, '接口路径'),
      '/v1/rooms/{id}',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, '出站调用材料别名'),
      'api.client',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, '入站鉴权材料别名'),
      'api.listener',
    );
    await _tap(tester, find.text('保存接口关系'));
    final board = _board(tester);
    final link = board.snapshot.blueprint.architecture.links.last;
    expect(ArchitectureDependency.isHttpRequest(link), isTrue);
    expect(link.refs, ['role.service1', 'role.service2']);
    expect(link.attributes, containsPair('method', 'HEAD'));
    expect(link.attributes, containsPair('path', '/v1/rooms/{id}'));
    expect(link.attributes, containsPair('outboundMaterial', 'api.client'));
    expect(link.attributes, containsPair('inboundMaterial', 'api.listener'));
    expect(board.readiness.ready, isFalse);
    await _rightClick(tester, tester.getCenter(_key('board-edge:${link.id}')));
    await _tap(tester, find.text('配置关系与方式'));
    final runtime = _key('board-interface-http-runtime');
    await _tap(tester, runtime);
    final pathIssue = ServiceDirectRoute.httpPathIssue('/v1/rooms/{id}')!;
    expect(find.text(pathIssue), findsOneWidget);
    expect(find.text('HEAD · 原选择'), findsOneWidget);
    expect(_enabledChoices(tester, '请求方法'), ServiceDirectRoute.httpMethods);
    await _tap(tester, runtime);
    expect(find.text(pathIssue), findsNothing);
    expect(find.text('HEAD'), findsOneWidget);
    expect(_enabledChoices(tester, '请求方法'), ArchitectureInterface.httpMethods);
    await _tap(tester, runtime);
    await _tap(tester, _key('请求方法'));
    await _tap(tester, find.text('POST').last);
    await _tap(
      tester,
      find.widgetWithText(DropdownButtonFormField<String>, '请求协议'),
    );
    await _tap(tester, find.text('HTTP').last);
    await tester.enterText(_key('接口路径'), '/v1/rooms');
    await tester.enterText(_key('接收方只读业务操作'), 'inspect');
    await _tap(tester, find.text('保存接口关系'));
    expect(find.textContaining('固定接收端端口'), findsOneWidget);
    expect(
      _board(tester).snapshot.blueprint.architecture.links.last.id,
      link.id,
    );
    await tester.enterText(_key('接收端端口'), '18541');
    await _tap(tester, find.text('保存接口关系'));
    final assembled = _board(tester);
    final call = ServiceCallLink.read(
      assembled.snapshot.blueprint.architecture.links.last,
    )!;
    expect(
      (call.id, call.transport, call.direct?.port),
      (link.id, ServiceCallTransport.http, 18541),
    );
    expect(call.operations, {'inspect'});
    expect(call.direct?.method, 'POST');
    expect(assembled.readiness.ready, isTrue);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(
      _board(tester).snapshot.blueprint.architecture.links.last.toJson(),
      link.toJson(),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('已有 Kafka 与直连可原位互换，失败、放弃及撤销保留原关系', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _tap(tester, find.text('其他可运行起点'));
    await _tap(tester, _key('runtime-example:distributed'));
    await _tap(tester, _key('use-runtime-example'));
    BlueprintDocument blueprint() => _board(tester).snapshot.blueprint;
    ServiceCallLink relationship() =>
        ServiceCallLink.read(blueprint().architecture.links.single)!;
    final before = blueprint();
    final original = relationship();
    await _rightClick(
      tester,
      tester.getCenter(_key('board-edge:${original.id}:out')),
    );
    await _tap(tester, find.text('配置关系与方式'));
    await _tap(tester, find.text('改为 HTTP / HTTPS 直连'));
    expect(_key('board-relationship-conversion'), findsOneWidget);
    expect(find.text('有未保存的关系设置'), findsOneWidget);
    expect(
      tester.widget<TextFormField>(_key('名称')).initialValue,
      original.name,
    );
    expect(
      tester.widget<TextFormField>(_key('接收方只读业务操作')).initialValue,
      original.operations.single,
    );
    expect(
      tester.widget<DropdownButtonFormField<String>>(_key('请求方法')).initialValue,
      'POST',
    );
    final saveInterface = find.widgetWithText(FilledButton, '保存接口关系');
    await _tap(tester, saveInterface);
    expect(identical(blueprint(), before), isTrue);
    expect(find.textContaining('请填写以 / 开头'), findsOneWidget);
    await _tap(tester, _key('board-node:${original.source}'));
    expect(find.text('放弃未保存的关系设置？'), findsOneWidget);
    await _tap(tester, find.text('继续编辑'));
    expect(_key('board-relationship-conversion'), findsOneWidget);
    await _tap(tester, find.text('还原更改'));
    expect(relationship().object.toJson(), original.object.toJson());

    await _tap(tester, find.text('改为 HTTP / HTTPS 直连'));
    await tester.enterText(_key('接口路径'), '/inspect');
    await tester.enterText(_key('接收端端口'), '18557');
    await _tap(tester, saveInterface);
    final direct = relationship();
    expect(
      (direct.id, direct.source, direct.target, direct.transport),
      (
        original.id,
        original.source,
        original.target,
        ServiceCallTransport.https,
      ),
    );
    expect(direct.direct?.port, 18557);
    expect(blueprint().architecture.components, isEmpty);
    expect(_board(tester).readiness.ready, isTrue);
    expect(_key('board-edge:${original.id}'), findsOneWidget);

    await _tap(tester, find.text('改为同进程或 Kafka 调用'));
    expect(
      tester
          .widget<TextField>(_key('service-call-operations'))
          .controller!
          .text,
      original.operations.single,
    );
    await _tap(tester, find.text('保存调用'));
    final reverted = relationship();
    expect(reverted.id, original.id);
    expect(reverted.transport, ServiceCallTransport.kafka);
    expect(reverted.operations, original.operations);
    expect(_board(tester).readiness.ready, isTrue);
    expect(_key('board-edge:${original.id}:out'), findsOneWidget);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(relationship().object.toJson(), direct.object.toJson());
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(blueprint().toJson(), before.toJson());
    expect(tester.takeException(), isNull);
  });

  testWidgets('右键关系目录按协议和路径筛选，反向查找与 Kafka 两段去重', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final design = _relationshipDirectoryDesign();
    final [kafka, http, https, grpc, local] = design.architecture.links;
    final files = _Files()..exported = const BlueprintCodec().encode(design);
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
    expect(_board(tester).readiness.ready, isTrue);
    final imported = _board(tester).snapshot.blueprint;
    final edge = _key('board-edge:${kafka.id}:in');
    expect(
      tester
          .getRect(_key('board-edge:${grpc.id}'))
          .overlaps(tester.getRect(_key('board-edge:${kafka.id}:out'))),
      isFalse,
    );
    expect(
      find.descendant(of: edge, matching: find.text('Kafka 入站')),
      findsOneWidget,
    );
    await _rightClick(tester, tester.getCenter(edge));
    await _tap(tester, find.text('查看两端的关系（4）'));
    Finder row(BlueprintObject link) => _key('board-find:${link.id}');
    expect(find.text('接入服务 ↔ 业务服务'), findsOneWidget);
    for (final link in [kafka, http, https]) {
      expect(row(link), findsOneWidget);
    }
    expect(row(local), findsNothing);
    expect(find.textContaining('HTTP · GET /catalog'), findsOneWidget);
    expect(find.textContaining('HTTPS · POST /status'), findsOneWidget);
    await tester.scrollUntilVisible(
      row(grpc),
      80,
      scrollable: find.descendant(
        of: _key('board-find-results'),
        matching: find.byType(Scrollable),
      ),
    );

    await _tap(tester, _key('board-find-protocol'));
    await _tap(tester, find.text('HTTPS').last);
    expect(row(http), findsNothing);
    expect(row(https), findsOneWidget);
    final query = _key('board-find-query');
    await tester.enterText(query, 'GET /catalog');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的对象'), findsOneWidget);
    await tester.enterText(query, 'POST /status snapshot');
    await tester.pumpAndSettle();
    expect(row(https), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(_key('接口路径')).initialValue, '/status');

    await _tap(tester, find.byTooltip('查找架构对象'));
    await tester.enterText(query, '业务服务 → 接入服务');
    await tester.pumpAndSettle();
    expect(row(grpc), findsOneWidget);
    expect(row(kafka), findsNothing);
    expect(row(https), findsNothing);
    await _tap(tester, row(grpc));
    expect(
      tester.widget<TextFormField>(_key('gRPC 服务全名')).initialValue,
      'game.v1.Gateway',
    );
    expect(find.text('出站 · 业务服务 → 入站 · 接入服务'), findsOneWidget);
    expect(_board(tester).snapshot.blueprint, same(imported));
    expect(tester.takeException(), isNull);
  });

  testWidgets('同名 HTTPS 直连显示各自方法，右键准确打开请求配置', (tester) async {
    tester.view.physicalSize = const Size(1426, 893);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final design = _relationshipDirectoryDesign(sharedHttps: true);
    final [_, get, post, grpc, _] = design.architecture.links;
    final files = _Files()..exported = const BlueprintCodec().encode(design);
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
    expect(_board(tester).readiness.ready, isTrue);
    final imported = _board(tester).snapshot.blueprint;
    Finder caption(BlueprintObject link, String text) => find.descendant(
      of: _key('board-edge:${link.id}'),
      matching: find.text(text),
    );

    for (final (link, method, path) in [
      (get, 'GET', '/catalog'),
      (post, 'POST', '/status'),
    ]) {
      final label = caption(link, '$method · HTTPS');
      expect(label, findsOneWidget);
      await _rightClick(tester, tester.getCenter(label));
      await _tap(tester, find.text('配置关系与方式'));
      final requestMethod = find.descendant(
        of: _key('请求方法'),
        matching: find.byType(DropdownButton<String>),
      );
      expect(
        tester.widget<DropdownButton<String>>(requestMethod).value,
        method,
      );
      expect(tester.widget<TextFormField>(_key('接口路径')).initialValue, path);
      expect(find.text('出站 · 接入服务 → 入站 · 业务服务'), findsOneWidget);
    }

    final reverse = caption(grpc, 'Inspect · gRPC TLS');
    expect(reverse, findsOneWidget);
    await _rightClick(tester, tester.getCenter(reverse));
    await _tap(tester, find.text('配置关系与方式'));
    expect(
      tester.widget<TextFormField>(_key('gRPC 方法')).initialValue,
      'Inspect',
    );
    expect(find.text('出站 · 业务服务 → 入站 · 接入服务'), findsOneWidget);
    expect(_board(tester).snapshot.blueprint, same(imported));
    expect(tester.takeException(), isNull);
  });

  testWidgets('gRPC 直连可从工具栏创建并右键编辑，交换方向可撤销', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final files = _Files()..exported = 'invalid blueprint';
    await tester.pumpWidget(
      PrototypeBuilderApp(
        fileActions: BlueprintFileActions(
          store: _Store(),
          filePicker: files,
          files: files,
        ),
      ),
    );
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, _key('board-add-server'));
    await _tap(tester, _key('board-add-server'));
    final roles = _board(tester).snapshot.blueprint.architecture.roles;
    await _tap(tester, _key('board-add-relation'));
    await _tap(tester, find.text('改为 gRPC 接口规划'));
    await _tap(
      tester,
      find.widgetWithText(DropdownButtonFormField<String>, '处理服务'),
    );
    await _tap(tester, find.text(roles.first.name).last);
    await tester.enterText(_key('gRPC 服务全名'), 'game.v1.RoomService');
    await tester.enterText(_key('gRPC 方法'), 'Inspect');
    await _tap(tester, find.text('保存接口关系'));

    final original = _board(
      tester,
    ).snapshot.blueprint.architecture.links.single;
    expect(ArchitectureInterface.read(original), ArchitectureInterface.grpc);
    expect(original.refs, ['role.service2', 'role.service1']);
    expect(original.attributes['rpcMode'], 'unary');
    final edge = _key('board-edge:${original.id}');
    expect(edge, findsOneWidget);
    await tester.ensureVisible(_key('请求期限（毫秒）'));
    await tester.pumpAndSettle();
    await _rightClick(tester, tester.getCenter(edge) + const Offset(27, 0));
    await _tap(tester, find.text('配置关系与方式'));
    expect(find.byTooltip('交换调用方向').hitTestable(), findsOneWidget);
    await _tap(tester, find.byTooltip('交换调用方向'));
    expect(
      _board(tester).snapshot.blueprint.architecture.links.single.refs,
      original.refs,
    );
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    expect(find.textContaining('导入失败'), findsOneWidget);
    expect(find.text('替换未保存的设计？'), findsNothing);
    expect(find.text('有未保存的关系设置'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await _tap(tester, _key('board-open-review'));
    await _tap(tester, find.text('继续编辑'));
    expect(find.byType(ArchitectureBoard), findsOneWidget);
    expect(
      find.text('出站 · ${roles.first.name} → 入站 · ${roles.last.name}'),
      findsOneWidget,
    );
    await _tap(tester, find.text('保存接口关系'));
    final edited = _board(tester).snapshot.blueprint.architecture.links.single;
    expect(edited.id, original.id);
    expect(edited.refs, ['role.service1', 'role.service2']);
    expect(edited.attributes['service'], 'game.v1.RoomService');
    expect(edited.attributes['method'], 'Inspect');
    expect(
      _board(tester).readiness.blockers.any(
        (issue) =>
            issue.diagnostic?.code == ArchitectureInterface.diagnosticCode,
      ),
      isTrue,
    );
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(
      _board(tester).snapshot.blueprint.architecture.links.single.toJson(),
      original.toJson(),
    );
    await _tap(tester, _key('board-node:role.service1'));
    await _tap(tester, find.byTooltip('查找架构对象'));
    final search = _key('board-find-query');
    await tester.enterText(search, 'grpc ${original.id}');
    await tester.pumpAndSettle();
    await _tap(tester, _key('board-find:${original.id}'));
    expect(_key('gRPC 方法'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('gRPC 右键配置可装配一元调用并切换到 TLS', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _tap(tester, find.text('其他可运行起点'));
    await _tap(tester, _key('runtime-example:distributed'));
    await _tap(tester, _key('use-runtime-example'));
    await _tap(tester, _key('board-port:role.service1'));
    await _tap(tester, _key('board-node:role.service2'));
    await _tap(tester, find.text('改为 gRPC 接口规划'));
    await tester.enterText(_key('gRPC 服务全名'), 'game.v1.InspectionService');
    await tester.enterText(_key('gRPC 方法'), 'Inspect');
    await _tap(tester, _key('RPC 流模式'));
    await _tap(tester, find.text('双向流').last);
    await _tap(tester, find.text('保存接口关系'));
    final planned = _board(tester).snapshot.blueprint.architecture.links.last;
    expect(planned.attributes['rpcMode'], 'bidirectionalStreaming');
    await _rightClick(
      tester,
      tester.getCenter(_key('board-edge:${planned.id}')),
    );
    await _tap(tester, find.text('配置关系与方式'));
    await _tap(tester, _key('board-interface-grpc-runtime'));
    expect(find.text('双向流 · 原选择'), findsOneWidget);
    expect(_enabledChoices(tester, 'RPC 流模式'), [
      ServiceDirectRoute.grpcUnaryMode,
    ]);
    await _tap(tester, find.text('保存接口关系'));
    expect(find.text(ServiceDirectRoute.grpcModeRequirement), findsWidgets);
    expect(
      _board(tester).snapshot.blueprint.architecture.links.last.toJson(),
      planned.toJson(),
    );
    await _tap(tester, _key('RPC 流模式'));
    await _tap(tester, find.text('一元调用').last);
    await _tap(
      tester,
      find.widgetWithText(DropdownButtonFormField<String>, '传输保护'),
    );
    await _tap(tester, find.text('h2c').last);
    await tester.enterText(_key('接收方只读业务操作'), 'inspect');
    await tester.enterText(_key('接收端端口'), '18542');
    await _tap(tester, find.text('保存接口关系'));
    final board = _board(tester);
    final call = ServiceCallLink.read(
      board.snapshot.blueprint.architecture.links.last,
    )!;
    expect(
      (call.id, call.transport, call.direct?.path),
      (
        planned.id,
        ServiceCallTransport.grpc,
        '/game.v1.InspectionService/Inspect',
      ),
    );
    expect(board.readiness.ready, isTrue);

    await _rightClick(tester, tester.getCenter(_key('board-edge:${call.id}')));
    await _tap(tester, find.text('配置关系与方式'));
    expect(_key('调用目标'), findsNothing);
    await _tap(
      tester,
      find.widgetWithText(DropdownButtonFormField<String>, '传输保护'),
    );
    await _tap(tester, find.text('TLS').last);
    await tester.enterText(_key('接收端监听地址'), '192.0.2.42');
    await tester.enterText(_key('调用目标'), 'Room-2.Example');
    await _tap(tester, find.text('保存接口关系'));
    final tls = ServiceCallLink.read(
      _board(tester).snapshot.blueprint.architecture.links.last,
    )!;
    expect(
      (tls.id, tls.source, tls.target),
      (call.id, call.source, call.target),
    );
    expect(tls.transport, ServiceCallTransport.grpcTls);
    expect(tls.direct!.listenAddress, '192.0.2.42');
    expect(tls.direct!.destination, 'room-2.example');
    expect(_board(tester).readiness.ready, isTrue);

    await _rightClick(tester, tester.getCenter(_key('board-edge:${tls.id}')));
    await _tap(tester, find.text('新建同方向关系'));
    await _tap(tester, find.text('改为 gRPC 接口规划'));
    await _tap(tester, _key('board-interface-grpc-runtime'));
    await _tap(tester, _key('board-use-direct-listener'));
    expect(
      tester.widget<TextFormField>(_key('接收端监听地址')).initialValue,
      '192.0.2.42',
    );
    expect(
      tester.widget<TextFormField>(_key('调用目标')).initialValue,
      'room-2.example',
    );
    expect(tester.widget<TextFormField>(_key('接收端端口')).initialValue, '18542');
    expect(tester.widget<TextFormField>(_key('gRPC 方法')).initialValue, isEmpty);
    expect(
      _board(tester).snapshot.blueprint.architecture.links.length,
      board.snapshot.blueprint.architecture.links.length,
    );
    await _tap(tester, find.text('取消'));
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(
      _board(tester).snapshot.blueprint.architecture.links.last.toJson(),
      call.object.toJson(),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('快速开局进入同一画板，规划组件与连线可编辑和撤销', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _tap(tester, _key('runtime-example:custom'));
    await _tap(tester, _key('use-runtime-example'));
    expect(_board(tester).readiness.ready, isTrue);

    final view = tester.getRect(find.byType(ArchitectureBoardScene));
    await tester.tapAt(
      view.topCenter + const Offset(0, 24),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.text('MongoDB · 规划'));
    final architecture = _board(tester).snapshot.blueprint.architecture;
    final id = architecture.components.single.id;
    final role = architecture.roles.single.id;
    expect(
      BoardLayout.read(_board(tester).snapshot.view)!.positions[id]!.dy,
      lessThan(0),
    );
    expect(_board(tester).readiness.ready, isFalse);

    await _tap(tester, _key('board-port:$role'));
    await _tap(tester, _key('board-node:$id'));
    await _tap(tester, find.text('配置协议与用途'));
    await tester.enterText(find.byType(TextFormField).first, 'MongoDB / TLS');
    await _tap(tester, find.text('保存配置'));
    expect(
      _board(tester).snapshot.blueprint.architecture.links.single.name,
      'MongoDB / TLS',
    );
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(
      _board(tester).snapshot.blueprint.architecture.links.single.name,
      'MongoDB wire protocol',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('商业规划导出成功后才切换到独立的运行草稿', (tester) async {
    tester.view.physicalSize = const Size(1500, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const codec = BlueprintCodec();
    final original = const ArchitectureStarterUseCase().apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'planning-room', name: '房间规划'),
      ),
      catalog: builtInCatalog(),
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
      ),
    );
    final input = codec.encode(original);
    final store = _Store();
    final files = _Files()..exported = input;
    await tester.pumpWidget(
      PrototypeBuilderApp(
        fileActions: BlueprintFileActions(
          store: store,
          filePicker: files,
          files: files,
        ),
      ),
    );
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    expect(find.textContaining('规划部署'), findsWidgets);
    await _tap(tester, find.byTooltip('画板工具'));
    await _tap(tester, find.text('部署与实例组'));
    expect(find.textContaining('实例组描述同类副本'), findsOneWidget);
    await _tap(tester, _key('workbench-architecture-board'));

    Future<void> create() async {
      await _tap(tester, find.text('从规划创建运行草稿'));
      await _tap(tester, find.byType(DropdownButton<String>));
      await _tap(tester, find.text('大厅 · role.lobby').last);
      await _tap(tester, find.text('导出原规划并创建'));
    }

    files.cancelSave = true;
    await create();
    expect(store.saved, isNull);
    expect(files.exported, input);
    expect(_board(tester).snapshot.blueprint.project.id, 'planning-room');

    files.cancelSave = false;
    files.failWrite = true;
    await create();
    expect(store.saved, isNull);
    expect(files.exported, input);
    expect(_board(tester).snapshot.blueprint.project.id, 'planning-room');

    files.failWrite = false;
    await create();
    final saved = store.saved!;
    expect(saved.project.id, isNot('planning-room'));
    expect(
      codec.normalize(codec.decode(files.exported!)),
      codec.normalize(original),
    );
    expect(_board(tester).snapshot.blueprint.project.id, saved.project.id);
    expect(saved.architecture.roles.single.id, 'role.lobby');
    expect(find.text('从规划创建运行草稿'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('审查阻断定位缺失的 Kafka 绑定，修复后返回审查', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const codec = BlueprintCodec();
    final original = RuntimeStarter.distributed.create(
      const BlueprintDocument(
        schemaVersion: ModuleInstanceSpec.schemaVersion,
        project: ProjectSpec(id: 'review-kafka', name: 'Kafka 审查'),
      ),
    );
    const editing = ArchitecturePortEditing();
    final withContract = editing.apply(
      original,
      SaveOperationContract(const BlueprintObject(
        id: 'protocol.inspect',
        kind: 'protocol',
        name: '读取状态',
        scope: ScopeKind.project,
        attributes: {
          'kind': OperationContract.kind,
          'version': 1,
          'operation': 'inspect',
          'semantics': 'readOnly',
          'request': [],
          'response': [{'name': 'value', 'type': 'integer'}],
          'errors': [],
        },
      )),
      base: original,
    );
    final typed = const LegacyReadOnlyCallMigration().preview(
      withContract,
      linkId: original.architecture.links.single.id,
      contractId: 'protocol.inspect',
    ).accept(withContract);
    final relation = ArchitecturePortLink.read(typed.architecture.links.single)!;
    final blocked = editing.apply(
      typed,
      SaveArchitecturePortLink(
        relation.object.id,
        name: relation.object.name,
        sourcePortRef: relation.sourcePortRef,
        targetPortRef: relation.targetPortRef,
        interaction: relation.interaction,
        replace: true,
      ),
      base: typed,
    );
    expect(ServiceAssemblyPlan.resolve(blocked).valid, isFalse);
    final files = _Files()..exported = codec.encode(blocked);
    await tester.pumpWidget(
      PrototypeBuilderApp(
        fileActions: BlueprintFileActions(
          store: _Store(),
          filePicker: files,
          files: files,
        ),
      ),
    );
    await _tap(tester, find.text('打开蓝图'));
    await _tap(tester, _key('board-open-review'));
    await _tap(tester, _key('review-locate-next-issue'));
    final field = _key('board-kafka-intermediary:${relation.object.id}');
    expect(field, findsOneWidget);
    expect(
      tester.widget<DropdownButtonFormField<String>>(field).initialValue,
      isNull,
    );
    await _tap(tester, field);
    await _tap(
      tester,
      find.text(original.architecture.components.single.name).last,
    );
    expect(
      ServiceAssemblyPlan.resolve(_board(tester).snapshot.blueprint).valid,
      isTrue,
    );
    expect(find.text('返回审查'), findsOneWidget);
    await _tap(tester, _key('board-open-review'));
    expect(find.text('等待来源审查'), findsOneWidget);
    expect(_key('review-locate-next-issue'), findsNothing);
    expect(_key('review-service-source'), findsOneWidget);
  });

  testWidgets('入口在窄窗也显示文字，导航和概览可分别收起、拖动并保持宽度', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      PrototypeBuilderApp(fileActions: BlueprintFileActions(store: _Store())),
    );
    final entry = _key('workbench-architecture-board');
    expect(
      find.descendant(of: entry, matching: find.text('架构画板')).hitTestable(),
      findsOneWidget,
    );
    final nav = _key('workbench-resize-navigation');
    final navToggle = _key('workbench-toggle-navigation');
    final side = _key('workbench-resize-overview');
    final sideToggle = _key('workbench-toggle-overview');
    final position = tester.getCenter(nav).dx;
    await tester.drag(nav, const Offset(-58, 0));
    await tester.pumpAndSettle();
    expect(tester.getCenter(nav).dx, closeTo(position - 58, 1));
    await _tap(tester, navToggle);
    expect(nav, findsNothing);
    await _tap(tester, navToggle);
    expect(tester.getCenter(nav).dx, closeTo(position - 58, 1));
    tester.view.physicalSize = const Size(1500, 950);
    await tester.pumpAndSettle();
    await _tap(tester, entry);
    expect(nav, findsNothing);
    await _tap(tester, _key('board-empty-add-server'));
    final before = _board(tester).snapshot;
    await _tap(tester, entry);
    expect(tester.getCenter(nav).dx, closeTo(position - 58, 1));
    final right = tester.getCenter(side).dx;
    await tester.drag(side, const Offset(-65, 0));
    await tester.pumpAndSettle();
    expect(tester.getCenter(side).dx, closeTo(right - 65, 1));
    await _tap(tester, sideToggle);
    expect(side, findsNothing);
    await _tap(tester, sideToggle);
    expect(tester.getCenter(side).dx, closeTo(right - 65, 1));
    await _tap(tester, _key('resume-architecture-board'));
    expect(_board(tester).snapshot, before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('画板在桌面和窄窗连续缩放，收起属性保留输入和布局', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      PrototypeBuilderApp(fileActions: BlueprintFileActions(store: _Store())),
    );
    await _tap(tester, _key('runtime-example:localCaches'));
    await _tap(tester, _key('use-runtime-example'));
    final snapshot = _board(tester).snapshot;
    final scene = find.byType(ArchitectureBoardScene);
    final capacity = _key('cache-capacity:cache-fast');
    await tester.enterText(capacity, '96');
    await tester.pumpAndSettle();
    for (final size in const [
      Size(1440, 900),
      Size(1146, 720),
      Size(1145, 720),
      Size(800, 600),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      final rect = tester.getSize(scene);
      if (size.width == 1440) {
        expect(
          rect.width * rect.height / (1440 * 900),
          greaterThanOrEqualTo(.55),
        );
      }
      expect(rect.height, greaterThan(size.height * .58));
      expect(tester.takeException(), isNull);
    }
    await _tap(tester, _key('board-toggle-inspector'));
    expect(capacity, findsNothing);
    expect(tester.getSize(scene).width, greaterThan(700));
    final viewport = tester.getRect(scene);
    for (final node
        in tester.widget<ArchitectureBoardScene>(scene).graph.nodes) {
      expect(
        viewport.contains(tester.getCenter(_key('board-node:${node.id}'))),
        isTrue,
      );
    }
    await _tap(tester, _key('board-toggle-inspector'));
    expect(tester.widget<TextField>(capacity).controller!.text, '96');
    await _tap(tester, _key('board-toggle-inspector'));
    await _tap(tester, find.byTooltip('保存草稿'));
    expect(tester.widget<TextField>(capacity).controller!.text, '96');
    expect(_board(tester).snapshot, snapshot);
  });

  testWidgets('双缓存示例预览和侧栏复用容量编辑并保留其他实例', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = _Store();
    await tester.pumpWidget(
      PrototypeBuilderApp(fileActions: BlueprintFileActions(store: store)),
    );
    await _tap(tester, _key('runtime-example:localCaches'));
    final capacity = _key('cache-capacity:cache-fast');
    await tester.enterText(capacity, '96');
    await tester.enterText(_key('example-service-name'), '输入保留');
    await _tap(tester, _key('runtime-example:custom'));
    await _tap(tester, _key('runtime-example:localCaches'));
    expect(tester.widget<TextField>(capacity).controller!.text, '96');
    expect(
      tester.widget<TextField>(_key('example-service-name')).controller!.text,
      '输入保留',
    );
    final apply = _key('apply-cache-capacity:cache-fast');
    await tester.enterText(capacity, '96');
    await tester.pump();
    await _tap(tester, apply);
    await tester.enterText(_key('example-service-name'), '模拟服务');
    await _tap(tester, _key('use-runtime-example'));
    expect(find.byType(ArchitectureBoard), findsOneWidget);
    expect(BoardLayout.read(_board(tester).snapshot.view)?.expandedServices,
      {'role.service1'},
    );
    expect(_key('board-child:cache-fast'), findsOneWidget);
    expect(_key('board-child:cache-reference'), findsOneWidget);
    expect(
      _board(tester).snapshot.blueprint.architecture.roles.single.name,
      '模拟服务',
    );
    Map<String, Object> capacities() => {
      for (final item in ServiceAssemblyPlan.resolve(
        _board(tester).snapshot.blueprint,
      ).localCacheModules)
        item.spec.id:
            item.configuration['runtime.cache.local.maxEntries']!.value,
    };
    expect(capacities(), {'cache-fast': 96, 'cache-reference': 2048});
    await tester.enterText(capacity, '0');
    await tester.pump();
    await _tap(tester, apply);
    expect(find.textContaining('1–4096'), findsWidgets);
    await _tap(tester, _key('board-child:cache-reference'));
    await _tap(tester, find.text('继续编辑'));
    expect(tester.widget<TextField>(capacity).controller!.text, '0');
    await _tap(tester, find.widgetWithText(TextButton, '开始'));
    await _tap(tester, _key('runtime-example:local'));
    await _tap(tester, find.text('取消预览'));
    await _tap(tester, _key('workbench-architecture-board'));
    expect(tester.widget<TextField>(capacity).controller!.text, '0');
    expect(capacities(), {'cache-fast': 96, 'cache-reference': 2048});
    await tester.enterText(capacity, '64');
    await tester.pump();
    await _tap(tester, apply);
    expect(capacities(), {'cache-fast': 64, 'cache-reference': 2048});
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(capacities(), {'cache-fast': 96, 'cache-reference': 2048});
    await _tap(tester, find.byTooltip('重做画板编辑'));
    expect(capacities(), {'cache-fast': 64, 'cache-reference': 2048});
    await _tap(tester, _key('board-open-review'));
    await _tap(tester, _key('workbench-architecture-board'));
    expect(tester.widget<TextField>(capacity).controller!.text, '64');
    await _tap(tester, find.widgetWithText(FilledButton, '保存草稿'));
    expect(
      store.saved!.architecture.moduleInstances.first.configuration.values,
      contains(64),
    );
  });

  testWidgets('标题、说明、留白和页脚均可选择卡片，抖动只提交选择', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, _key('board-add-server'));
    await _tap(tester, _key('board-add-server'));
    const id = 'role.service1';
    final scene = find.byType(ArchitectureBoardScene);
    final card = find.byKey(const ValueKey(('board-node-view', id)));
    final title = _key('board-node:$id');
    final snapshot = _board(tester).snapshot;

    await _tap(tester, title);
    for (final y in [0.37, 0.62, 0.94]) {
      await _tap(tester, _key('board-node:role.service2'));
      final rect = tester.getRect(card);
      final point = Offset(
        rect.left + rect.width * 0.13,
        rect.top + rect.height * y,
      );
      final mouse = await tester.startGesture(
        point,
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(const Offset(1, 0));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(
        tester.widget<ArchitectureBoardScene>(scene).selected?.id,
        id,
        reason: '卡面纵向比例 $y',
      );
      expect(_board(tester).snapshot, snapshot);
    }

    final rect = tester.getRect(card);
    await tester.dragFrom(
      Offset(rect.left + rect.width * 0.13, rect.top + rect.height * 0.62),
      const Offset(38, 24),
    );
    await tester.pumpAndSettle();
    expect(_board(tester).snapshot.view, isNot(snapshot.view));
    expect(_board(tester).snapshot.blueprint, same(snapshot.blueprint));
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot, snapshot);

    final wire = await tester.startGesture(
      tester.getCenter(_key('board-port:$id')),
      kind: PointerDeviceKind.mouse,
    );
    await wire.moveBy(const Offset(32, 0));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await wire.moveTo(tester.getCenter(_key('board-node:role.service2')));
    await wire.up();
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, '保存调用'), findsNothing);
    expect(_board(tester).snapshot, snapshot);
  });

  testWidgets('画布多选、框选和对齐只提交布局，批量移动一次撤销', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const PrototypeBuilderApp());
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, _key('board-add-server'));
    await _tap(tester, _key('board-add-server'));

    const source = 'role.service1';
    const target = 'role.service2';
    final left = _key('board-node:$source');
    final right = _key('board-node:$target');
    final multi = _key('board-multi-selection');
    BoardGraph graph() => tester
        .widget<ArchitectureBoardScene>(find.byType(ArchitectureBoardScene))
        .graph;
    await tester.drag(right, const Offset(0, 44));
    await tester.pumpAndSettle();
    final initial = _board(tester).snapshot;
    final positions = graph().positions;
    final readiness = _board(tester).readiness;
    expect(positions[source]!.dy, isNot(positions[target]!.dy));

    await _tap(tester, left);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await _tap(tester, right);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(multi, findsOneWidget);
    expect(_board(tester).snapshot, initial);

    await tester.drag(left, const Offset(38, 26));
    await tester.pumpAndSettle();
    final moved = graph().positions;
    final first = moved[source]! - positions[source]!;
    final second = moved[target]! - positions[target]!;
    expect(first.distance, greaterThan(1));
    expect(first.dx, closeTo(second.dx, 1e-8));
    expect(first.dy, closeTo(second.dy, 1e-8));
    expect(_board(tester).snapshot.blueprint, same(initial.blueprint));
    expect(_board(tester).readiness, same(readiness));

    Future<void> shortcut(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await shortcut(LogicalKeyboardKey.keyZ);
    expect(graph().positions, positions);
    expect(_board(tester).snapshot, initial);
    await shortcut(LogicalKeyboardKey.keyY);
    expect(graph().positions, moved);

    await _tap(tester, _key('board-align-top'));
    final aligned = graph().positions;
    expect(aligned[source]!.dy, aligned[target]!.dy);
    expect(aligned[source]!.dx, moved[source]!.dx);
    expect(aligned[target]!.dx, moved[target]!.dx);
    expect(_board(tester).snapshot.blueprint, same(initial.blueprint));
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(graph().positions, moved);

    await _tap(tester, _key('board-align-left'));
    expect(graph().positions[source]!.dx, graph().positions[target]!.dx);
    expect(graph().positions[source]!.dy, moved[source]!.dy);
    expect(graph().positions[target]!.dy, moved[target]!.dy);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(graph().positions, moved);

    await _tap(tester, find.byTooltip('查找架构对象'));
    await tester.enterText(_key('board-find-query'), '输入焦点');
    await shortcut(LogicalKeyboardKey.keyZ);
    expect(graph().positions, moved);
    await _tap(tester, find.widgetWithText(TextButton, '关闭'));

    await _tap(tester, find.byTooltip('适配画板视图'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(multi, findsNothing);
    final box = tester
        .getRect(left)
        .expandToInclude(tester.getRect(right))
        .inflate(6);
    await _tap(tester, _key('board-box-selection'));
    await tester.dragFrom(box.topLeft, box.bottomRight - box.topLeft);
    await tester.pumpAndSettle();
    expect(multi, findsOneWidget);
    expect(graph().positions, moved);
    expect(_board(tester).snapshot.blueprint, same(initial.blueprint));
    expect(tester.takeException(), isNull);
  });

  testWidgets('空白画板拉线进入共享装配，布局撤销、导出导入不改变设计', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = _Store();
    final files = _Files();
    await tester.pumpWidget(
      PrototypeBuilderApp(
        fileActions: BlueprintFileActions(
          store: store,
          filePicker: files,
          files: files,
        ),
      ),
    );
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, _key('board-add-server'));
    await _tap(tester, _key('board-add-server'));
    const source = 'role.service1';
    const target = 'role.service2';
    expect(
      _board(tester).snapshot.blueprint.architecture.deployments.single.refs,
      [source, target],
    );

    await _tap(tester, _key('board-section:state'));
    await _tap(tester, _key('service-state-add'));
    await _tap(tester, find.text('保存数据域'));
    expect(find.text('PostgreSQL · 独立数据库'), findsOneWidget);
    final graph = tester
        .widget<ArchitectureBoardScene>(find.byType(ArchitectureBoardScene))
        .graph;
    expect(graph.nodeForTarget('data.state1')?.id, target);

    final from = tester.getCenter(_key('board-port:$source'));
    final to = tester.getCenter(_key('board-node:$target'));
    await tester.dragFrom(from, to - from);
    await tester.pumpAndSettle();
    expect(find.text('新建调用'), findsOneWidget);
    expect(_board(tester).snapshot.blueprint.architecture.links, isEmpty);
    await _tap(tester, _key('service-call-semantics'));
    await _tap(
      tester,
      find.text(ServiceOperationSemantics.idempotentWrite.label).last,
    );
    await _tap(tester, _key('service-call-state'));
    await _tap(tester, find.text('服务状态').last);
    await _tap(tester, _key('service-call-operation-commit'));
    await _tap(tester, _key('service-call-operation-receipt'));
    await _tap(tester, find.text('保存调用'));
    final design = _board(tester).snapshot.blueprint;
    final link = ServiceCallLink.read(design.architecture.links.single)!;
    expect(
      (link.source, link.target, link.stateDomainRef),
      (source, target, 'data.state1'),
    );
    expect(link.operations, {'commit', 'receipt'});
    expect(
      ServiceAssemblyPlan.resolve(design).requiredModules,
      contains('zero-ownership-postgresql'),
    );
    expect(
      ServiceAssemblyPlan.resolve(design).requiredModules,
      isNot(contains('zero-rpc-kafka')),
    );

    final beforeMove = _board(tester).snapshot.view;
    final readiness = _board(tester).readiness;
    BoardGraph visibleGraph() => tester
        .widget<ArchitectureBoardScene>(find.byType(ArchitectureBoardScene))
        .graph;
    final topology = visibleGraph();
    await tester.drag(_key('board-node:$source'), const Offset(40, -55));
    await tester.pumpAndSettle();
    final afterMove = _board(tester).snapshot.view;
    expect(afterMove, isNot(equals(beforeMove)));
    expect(_board(tester).snapshot.blueprint, same(design));
    expect(_board(tester).readiness, same(readiness));
    expect(visibleGraph().relationships, same(topology.relationships));
    expect(visibleGraph().edges, same(topology.edges));
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot.view, beforeMove);
    await _tap(tester, find.byTooltip('重做画板编辑'));
    expect(_board(tester).snapshot.view, afterMove);

    final node = _key('board-node:$source');
    final canvas = tester.getRect(find.byType(ArchitectureBoardScene));
    final nodeCenter = tester.getCenter(node);
    const pan = Offset(-28, 65);
    final mouse = await tester.startGesture(
      canvas.topRight + const Offset(-18, 24),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(pan);
    await tester.pump();
    expect(tester.getCenter(node), nodeCenter + pan);
    await mouse.up();
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('适配画板视图'));
    final width = tester.getRect(node).width;
    await _tap(tester, find.byTooltip('缩小画板'));
    expect(tester.getRect(node).width, closeTo(width * 0.8, 0.01));
    await _tap(tester, find.byTooltip('缩小画板'));
    expect(tester.getRect(node).width, closeTo(width * 0.64, 0.01));
    await _tap(tester, find.byTooltip('适配画板视图'));
    expect(tester.getRect(node).width, closeTo(width, 0.01));
    expect(_board(tester).snapshot.view, afterMove);
    expect(_board(tester).snapshot.blueprint, same(design));

    await _tap(tester, find.text('保存草稿'));
    expect(store.saved!.editorView, afterMove);
    await _tap(tester, find.byTooltip('导出蓝图或目录'));
    await _tap(tester, find.text('蓝图与组合报告'));
    final exported = const BlueprintCodec().decode(files.exported!);
    expect(exported.editorView, afterMove);
    await _tap(tester, _key('workbench-architecture-board'));
    expect(find.byType(ArchitectureBoard), findsNothing);
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    expect(_board(tester).snapshot.view, afterMove);
    expect(_board(tester).snapshot.blueprint.editorView, isEmpty);
    expect(_board(tester).snapshot.blueprint.toJson(), design.toJson());
    expect(tester.takeException(), isNull);
  });

  testWidgets('数据标签编辑当前服务的私有域，持久状态新增限定到在线卡片', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const edit = ServiceDesignEditing();
    var design = const BlueprintDocument(
      project: ProjectSpec(id: 'scoped-data', name: '数据作用域'),
    );
    design = edit.add(design, ServiceRuntimeLocation.server);
    design = edit.add(design, ServiceRuntimeLocation.server);
    design = edit.add(design, ServiceRuntimeLocation.local);
    final files = _Files()..exported = const BlueprintCodec().encode(design);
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
    await _tap(tester, _key('board-node:role.service3'));
    final initial = _board(tester).snapshot.blueprint;
    await _tap(tester, _key('board-section:state'));
    expect(_board(tester).snapshot.blueprint, same(initial));
    expect(_key('service-feature:userData'), findsOneWidget);
    expect(_key('service-state-add'), findsNothing);

    await _tap(tester, _key('service-feature:userData'));
    expect(_board(tester).snapshot.blueprint.architecture.dataDomains, isEmpty);
    await _tap(tester, _key('service-derive-data'));
    final domain = _board(
      tester,
    ).snapshot.blueprint.architecture.dataDomains.single;
    expect(domain.attributes['ownerRef'], 'role.service3');
    expect(domain.attributes['provider'], 'bounded-memory');
    expect(_key('service-derive-data'), findsNothing);
    await _tap(tester, _key('board-section:service'));
    await _tap(tester, find.text('数据 · 1'));
    expect(find.text('本地模块3的用户数据'), findsOneWidget);
    expect(_key('service-state-add'), findsNothing);
    await _tap(tester, _key('service-feature:userData'));
    expect(
      _board(tester).snapshot.blueprint.architecture.dataDomains.single.id,
      domain.id,
    );
    expect(find.textContaining('相应职责已取消'), findsOneWidget);

    await _tap(tester, _key('board-node:role.service2'));
    await _tap(tester, _key('board-section:state'));
    await _tap(tester, _key('service-state-add'));
    await _tap(tester, _key('service-state-owner'));
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is DropdownMenuItem<String> &&
            widget.value == 'role.service1',
      ),
      findsNothing,
    );
    await _tap(tester, find.text('在线服务2').last);
    await _tap(tester, find.text('保存数据域'));
    final durable = _board(tester).snapshot.blueprint.architecture.dataDomains
        .singleWhere(
          (entry) => entry.attributes['purpose'] == ServiceStateDomain.purpose,
        );
    expect(durable.attributes['ownerRef'], 'role.service2');
    expect(tester.takeException(), isNull);
  });

  testWidgets('画板 Delete 复用服务删除确认、引用校验和撤销', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const services = ServiceDesignEditing();
    const ports = ArchitecturePortEditing();
    var fixture = BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: const ProjectSpec(id: 'keyboard-delete', name: '键盘删除'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson(),
      },
    );
    fixture = services.add(fixture, ServiceRuntimeLocation.local);
    fixture = services.add(fixture, ServiceRuntimeLocation.local);
    const first = 'role.service1';
    const second = 'role.service2';
    fixture = ports.apply(
      fixture,
      AddArchitecturePort(
        const ArchitecturePort(
          id: 'port.keep',
          name: '保留端口',
          ownerRef: second,
          direction: PortDirection.provide,
        ),
      ),
      base: fixture,
    );
    final files = _Files()..exported = const BlueprintCodec().encode(fixture);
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
    final before = _board(tester).snapshot;

    Future<void> delete() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
    }

    await _tap(tester, _key('board-node:$first'));
    await _tap(tester, find.byTooltip('查找架构对象'));
    final query = _key('board-find-query');
    await tester.enterText(query, 'abc');
    final editor = find.descendant(of: query, matching: find.byType(EditableText));
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await delete();
    expect(tester.widget<EditableText>(editor).controller.text, 'bc');
    expect(find.text('删除设计对象'), findsNothing);
    await _tap(tester, find.widgetWithText(TextButton, '关闭'));
    expect(_board(tester).snapshot, before);

    await _tap(tester, _key('board-node:$second'));
    await delete();
    expect(find.textContaining('仍有关联的设计端口'), findsOneWidget);
    expect(find.text('删除设计对象'), findsNothing);
    expect(_board(tester).snapshot, before);

    await _tap(tester, _key('board-node:$first'));
    await delete();
    expect(_board(tester).snapshot, before);
    await _tap(tester, find.widgetWithText(TextButton, '取消'));
    expect(_board(tester).snapshot, before);
    await _tap(tester, _key('board-node:$first'));
    await delete();
    await _tap(tester, find.text('删除设计对象'));
    expect(_board(tester).snapshot.blueprint.architecture.roles.single.id, second);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_board(tester).snapshot, before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('删除旧房间服务器前展示需求，重进画板清除已删除的选中项', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final example = const RoomLifecycleRequirementUseCase().addTo(
      BlueprintDocument(
        project: const ProjectSpec(id: 'room-preset', name: '房间样例'),
        editorView: const {'unrelatedEditorView': true},
      ),
    );
    expect(example.editorView, {'unrelatedEditorView': true});
    final files = _Files()..exported = const BlueprintCodec().encode(example);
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
    await _tap(tester, _key('board-node:role.room-owner'));
    expect(find.text('既有方案 · 单进程'), findsWidgets);
    await _tap(tester, _key('board-remove-service'));
    expect(find.textContaining('审查会定位失效引用：room.lifecycle'), findsOneWidget);
    await _tap(tester, find.text('删除设计对象'));
    expect(_board(tester).snapshot.blueprint.architecture.roles, isEmpty);
    expect(
      _board(tester).snapshot.blueprint.requirements.nodes.single.ownerRef,
      'role.room-owner',
    );
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, _key('workbench-architecture-board'));
    expect(find.text('选择服务器或连线'), findsOneWidget);
    expect(find.textContaining('原服务引用已失效'), findsNothing);
  });

  testWidgets('接入诊断定位负责服务和对应的端口编辑块', (tester) async {
    tester.view.physicalSize = const Size(1500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const editing = ServiceDesignEditing();
    var design = editing.add(
      BlueprintDocument(
        project: const ProjectSpec(id: 'invalid-endpoint', name: '接入诊断'),
        extensions: {
          RuntimeBoundary.extensionKey: RuntimeBoundary.serverOnly().toJson(),
        },
      ),
      ServiceRuntimeLocation.server,
    );
    final role = design.architecture.roles.single.id;
    design = editing.placeInProcess(
      design,
      roleId: role,
      processId: 'process.main',
    );
    design = editing.configureEndpoint(
      design,
      roleId: role,
      transport: 'tcp',
      enabled: true,
    );
    design = editing.configureEndpoint(
      design,
      roleId: role,
      transport: 'websocket',
      enabled: true,
      port: 70000,
    );
    final files = _Files()..exported = const BlueprintCodec().encode(design);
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
    final endpoint = design.architecture.endpoints.last.id;
    await _tap(tester, _key('board-expand:$role'));
    await _tap(tester, _key('board-child:$endpoint'));
    expect(find.text('正在定位：websocket 业务入口'), findsOneWidget);
    await _tap(tester, _key('board-expand:$role'));
    final board = _board(tester);
    final issue = board.readiness.blockers.firstWhere(
      (issue) => issue.diagnostic?.path == 'architecture.endpoints.$endpoint',
    );
    final scene = find.byType(ArchitectureBoardScene);
    final canvas = tester.getRect(scene);
    final node = _key('board-node:$role');
    final width = tester.getSize(node).width;
    final mouse = await tester.startGesture(
      canvas.topRight + const Offset(-18, 24),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(Offset(-canvas.width, 0));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(canvas.contains(tester.getCenter(node)), isFalse);

    await _tap(tester, find.text('设计问题 ${board.readiness.blockers.length}'));
    await _tap(tester, find.widgetWithText(ListTile, issue.message));
    expect(tester.widget<ArchitectureBoardScene>(scene).selected?.id, endpoint);
    expect(find.text('正在定位：websocket 业务入口'), findsOneWidget);
    expect(canvas.contains(tester.getCenter(node)), isTrue);
    final card = tester.widget<Material>(
      find.ancestor(of: node, matching: find.byType(Material)).first,
    );
    expect((card.shape as OutlinedBorder).side.width, 2);
    expect(tester.getSize(node).width, width);
    expect(_board(tester).snapshot, board.snapshot);
    final port = _key('service-port:websocket');
    final scroll = find
        .ancestor(of: port, matching: find.byType(SingleChildScrollView))
        .first;
    expect(tester.getRect(scroll).contains(tester.getCenter(port)), isTrue);
    final input = find.descendant(
      of: port,
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(input).focusNode.hasFocus, isFalse);
    await tester.enterText(port, '0');
    await tester.pumpAndSettle();
    final repaired = _board(tester);
    expect(repaired.readiness.ready, isTrue);
    expect(repaired.snapshot.view, board.snapshot.view);
    expect(
      repaired.snapshot.blueprint.architecture.endpoints.first.toJson(),
      design.architecture.endpoints.first.toJson(),
    );
    expect(tester.getRect(scroll).contains(tester.getCenter(port)), isTrue);
  });

  test('冲突标记使用完整关系 ID 和最具体的诊断路径', () {
    const issue = Diagnostic(
      code: ServiceCallLink.diagnosticCode,
      severity: DiagnosticSeverity.error,
      path: 'architecture.links.link.read.detail.port',
      relatedIds: ['link.parallel'],
      explanation: '监听冲突',
      blocking: true,
    );
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'group-ids', name: '冲突标识'),
      architecture: ArchitectureBlueprint(
        links: [
          for (final id in ['link.read', 'link.read.detail', 'link.parallel'])
            BlueprintObject(
              id: id,
              kind: 'link',
              name: id,
              scope: ScopeKind.project,
            ),
        ],
      ),
    );
    final graph = BoardGraph.project(blueprint.architecture, [
      issue,
    ], const BoardLayout.empty());
    expect(locateBoardDiagnostic(blueprint, issue)?.id, 'link.read.detail');
    expect(
      graph.relationships.values
          .where((relation) => relation.blocked)
          .map((relation) => relation.id),
      unorderedEquals(['link.read.detail', 'link.parallel']),
    );
  });

  test('缺失或未知布局不阻断旧蓝图，自动排布不改稳定标识', () {
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'old', name: '旧工程'),
      architecture: const ArchitectureBlueprint(
        roles: [
          BlueprintObject(
            id: 'role.old',
            kind: 'role',
            name: '原服务',
            scope: ScopeKind.role,
          ),
        ],
      ),
      editorView: const {
        'architectureCanvas': {'version': 2, 'positions': {}},
      },
    );
    const codec = BlueprintCodec();
    final restored = codec.decode(codec.encode(blueprint));
    expect(restored.editorView, blueprint.editorView);
    expect(BoardLayout.read(restored.editorView), isNull);
    final graph = BoardGraph.project(
      restored.architecture,
      const [],
      const BoardLayout.empty(),
    );
    expect(graph.positions.keys, ['role.old']);
    expect(restored.architecture.toJson(), blueprint.architecture.toJson());
  });
}
