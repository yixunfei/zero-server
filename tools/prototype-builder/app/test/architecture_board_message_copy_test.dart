import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/architecture_board.dart';
import 'package:prototype_builder_app/blueprint_editing.dart';
import 'package:prototype_builder_app/blueprint_file_actions.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

const _codec = BlueprintCodec();
const _maxInflight = 'runtime.localCall.maxInflight';

class _DraftFiles
    implements
        BlueprintDraftStorePort,
        BlueprintFilePickerPort,
        JsonFileAccessPort {
  String source;
  String? draft;
  String? reopened;

  _DraftFiles(this.source);

  @override
  Future<BlueprintDocument?> load(String id) async {
    reopened = id;
    return draft == null ? null : _codec.decode(draft!);
  }

  @override
  Future<void> save(BlueprintDocument blueprint) async {
    draft = _codec.encode(blueprint);
  }

  @override
  Future<List<BlueprintDraftInfo>> listDrafts() async {
    if (draft == null) return [];
    final project = _codec.decode(draft!).project;
    return [BlueprintDraftInfo(id: project.id, name: project.name)];
  }

  @override
  Future<String?> chooseBlueprintToOpen() async => 'messages.json';
  @override
  Future<String?> chooseJsonToSave(String name) async => null;
  @override
  Future<String?> chooseOutputDirectory() async => null;
  @override
  Future<String?> chooseRepositoryDirectory() async => null;
  @override
  Future<String> read(String path) async => source;
  @override
  Future<void> write(String path, String contents) async =>
      throw UnsupportedError('只读测试输入');
}

BlueprintDocument _localMessages(
  String projectId,
  PortInteraction interaction,
) {
  const services = ServiceDesignEditing();
  const modules = ModuleEditing();
  const ports = ArchitecturePortEditing();
  final publication = interaction == PortInteraction.publishSubscribe;
  var blueprint = BlueprintDocument(
    schemaVersion: ModuleInstanceSpec.schemaVersion,
    project: ProjectSpec(id: projectId, name: projectId),
    extensions: {
      RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson(),
    },
  );
  for (final (role, module) in [
    ('role.service1', 'module.sender'),
    ('role.service2', 'module.receiver'),
    if (publication) ('role.service3', 'module.another'),
  ]) {
    blueprint = services.add(blueprint, ServiceRuntimeLocation.local);
    blueprint = modules.apply(
      blueprint,
      AddPlanningModule(module, ownerRef: role, name: module),
      base: blueprint,
    );
    blueprint = modules.apply(
      blueprint,
      BindMessagePortModule(module),
      base: blueprint,
    );
  }
  for (final edit in [
    SaveMessagePayloadContract(
      const BlueprintObject(
        id: 'protocol.measure',
        kind: 'protocol',
        name: '计量',
        scope: ScopeKind.project,
        attributes: {
          'kind': MessagePayloadContract.kind,
          'version': 2,
          'message': 'measure',
          'payload': [
            {'name': 'units', 'type': 'integer'},
          ],
        },
      ),
    ),
    AddArchitecturePort(
      const ArchitecturePort(
        id: 'port.out',
        name: '发出',
        ownerRef: 'module.sender',
        direction: PortDirection.consume,
        contractRef: 'protocol.measure',
      ),
    ),
    AddArchitecturePort(
      const ArchitecturePort(
        id: 'port.in',
        name: '接收',
        ownerRef: 'module.receiver',
        direction: PortDirection.provide,
        contractRef: 'protocol.measure',
      ),
    ),
    SaveArchitecturePortLink(
      'link.measure',
      name: '计量',
      sourcePortRef: 'port.out',
      targetPortRef: 'port.in',
      interaction: interaction,
    ),
    ConfigurePortMessage('link.measure', PortMessageBinding(400)),
    if (publication) ...[
      AddArchitecturePort(
        const ArchitecturePort(
          id: 'port.extra',
          name: '另一接收端',
          ownerRef: 'module.another',
          direction: PortDirection.provide,
          contractRef: 'protocol.measure',
        ),
      ),
      const SaveArchitecturePortLink(
        'link.measure.extra',
        name: '第二个订阅',
        sourcePortRef: 'port.out',
        targetPortRef: 'port.extra',
        interaction: PortInteraction.publishSubscribe,
      ),
      ConfigurePortMessage('link.measure.extra', PortMessageBinding(500)),
    ],
  ]) {
    blueprint = ports.apply(blueprint, edit, base: blueprint);
  }
  return BlueprintDocument.fromJson({
    ...blueprint.toJson(),
    'configuration': [
      const ConfigValue(
        path: _maxInflight,
        type: 'int',
        unit: 'request',
        value: 4,
        source: 'project-policy',
        scope: ScopeKind.project,
        allowOverride: true,
      ).toJson(),
      const ConfigValue(
        path: _maxInflight,
        type: 'int',
        unit: 'request',
        value: 1,
        source: 'receiver-policy',
        scope: ScopeKind.role,
        scopeRef: 'role.service2',
      ).toJson(),
    ],
  });
}

void main() {
  for (final interaction in [
    PortInteraction.oneWay,
    PortInteraction.publishSubscribe,
  ]) {
    testWidgets('画板复制及导入同进程${interaction.label}，草稿可撤销重做并重开', (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final publication = interaction == PortInteraction.publishSubscribe;
      final roles = [
        'role.service1',
        'role.service2',
        if (publication) 'role.service3',
      ];
      final relationsPerGroup = publication ? 2 : 1;
      final files = _DraftFiles(
        _codec.encode(_localMessages('message-board', interaction)),
      );
      await tester.pumpWidget(
        PrototypeBuilderApp(
          fileActions: BlueprintFileActions(
            store: files,
            filePicker: files,
            files: files,
          ),
        ),
      );
      await tester.pumpAndSettle();

      Finder key(String value) => find.byKey(ValueKey(value));
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      ArchitectureBoard board() =>
          tester.widget<ArchitectureBoard>(find.byType(ArchitectureBoard));
      BlueprintDocument current() => board().snapshot.blueprint;
      Future<void> openCopy() async {
        await tap(find.byTooltip('画板工具'));
        await tap(key('board-copy-subgraph'));
      }

      void expectRoutes(int count) {
        final assembled = ServiceAssemblyPlan.resolve(current());
        expect(assembled.diagnostics.where((issue) => issue.blocking), isEmpty);
        expect(assembled.messages, hasLength(count * relationsPerGroup));
        expect(
          assembled.messages.map((route) => route.link.sourcePortRef).toSet(),
          hasLength(count),
        );
        expect(
          assembled.messages.map((route) => route.link.targetPortRef).toSet(),
          hasLength(count * relationsPerGroup),
        );
        expect(
          [
            for (final route in assembled.messages)
              assembled.configurations[route.target.id]![_maxInflight],
          ],
          unorderedEquals([
            for (var i = 0; i < count; i++) ...[1, if (publication) 4],
          ]),
        );
      }

      await tap(find.byTooltip('导入蓝图 JSON'));
      await tap(key('workbench-architecture-board'));
      final initial = _codec.encode(current());
      await tap(key('board-node:${roles.first}'));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      for (final role in roles.skip(1)) {
        await tap(key('board-node:$role'));
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await openCopy();
      final route = key('board-subgraph-message:link.call1');
      expect(
        find.descendant(
          of: route,
          matching: find.textContaining('${interaction.label} · 400 毫秒'),
        ),
        findsOneWidget,
      );
      final copiedReceiver = 'role.service${roles.length + 2}';
      final limit = tester.widget<Text>(
        key('board-subgraph-message-budget:$copiedReceiver:$_maxInflight'),
      );
      expect(limit.data, contains('在途上限 1 个 · 禁止覆盖'));
      expect(limit.data, contains('role:$copiedReceiver:receiver-policy'));
      await tap(find.text('取消'));
      expect(_codec.encode(current()), initial);
      await openCopy();
      await tap(key('board-confirm-subgraph-copy'));
      expectRoutes(2);
      final copied = _codec.encode(current());
      await tap(find.byTooltip('撤销画板编辑'));
      expect(_codec.encode(current()), initial);
      await tap(find.byTooltip('重做画板编辑'));
      expect(_codec.encode(current()), copied);

      final imported = _codec.encode(
        _localMessages('message-import-source', interaction),
      );
      files.source = imported;
      await tap(find.byTooltip('画板工具'));
      await tap(key('board-open-import-subgraph'));
      for (final role in roles) {
        await tap(key('board-import-role:$role'));
      }
      await tap(key('board-preview-import-subgraph'));
      expect(
        key('board-subgraph-message:link.call${relationsPerGroup + 1}'),
        findsOneWidget,
      );
      await tap(key('board-confirm-subgraph-copy'));
      expect(files.source, imported);
      expectRoutes(3);
      await tap(find.text('保存草稿').first);
      final saved = files.draft;
      expect(saved, isNotNull);
      await tap(find.byTooltip('打开草稿'));
      await tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(ListTile, 'message-board'),
        ),
      );
      expect(files.reopened, 'message-board');
      if (find.byType(ArchitectureBoard).evaluate().isEmpty) {
        await tap(key('workbench-architecture-board').first);
      }
      expect(
        _codec.encode(
          BlueprintEditing.copy(current(), editorView: board().snapshot.view),
        ),
        saved,
      );
      expectRoutes(3);
    });
  }
}
