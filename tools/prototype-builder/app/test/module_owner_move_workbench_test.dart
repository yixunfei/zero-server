import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/architecture_board.dart';
import 'package:prototype_builder_app/blueprint_file_actions.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

const _module = 'cache.moving';
const _source = 'role.service1';
const _target = 'role.service2';
const _capacity = 'runtime.cache.local.maxEntries';

class _FixtureStore extends BlueprintFileActions {
  final BlueprintDocument fixture;
  BlueprintDocument? saved;

  _FixtureStore(this.fixture) : super(store: _NoopStore());

  @override
  Future<BlueprintDocument?> importBlueprint() async => fixture;

  @override
  Future<void> saveDraft(BlueprintDocument blueprint) async {
    const codec = BlueprintCodec();
    saved = codec.decode(codec.encode(blueprint));
  }
}

class _NoopStore implements BlueprintStorePort {
  @override
  Future<BlueprintDocument?> load(String id) async => null;

  @override
  Future<void> save(BlueprintDocument blueprint) async {}
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _key(String value) => find.byKey(ValueKey(value));

BlueprintDocument _fixture() {
  const editing = ServiceDesignEditing();
  var document = BlueprintDocument(
    schemaVersion: ModuleInstanceSpec.schemaVersion,
    project: const ProjectSpec(id: 'module-owner-ui', name: '模块归属验收'),
    extensions: {
      RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson(),
    },
  );
  for (final name in ['源职责', '目标职责']) {
    document = editing.add(document, ServiceRuntimeLocation.local, name: name);
  }
  const modules = ModuleEditing();
  for (final role in [_source, _target]) {
    document = modules.apply(
      document,
      AddCacheModule('anchor.$role', ownerRef: role, name: '保留缓存'),
      base: document,
    );
  }
  document = BlueprintDocument.fromJson({
    ...document.toJson(),
    'configuration': [
      for (final (role, value) in [(_source, 2), (_target, 4)])
        ConfigValue(
          path: _capacity,
          type: 'int',
          value: value,
          unit: '条',
          source: 'role-policy',
          scope: ScopeKind.role,
          scopeRef: role,
        ).toJson(),
    ],
  });
  return const ModuleEditing().apply(
    document,
    const AddCacheModule(_module, ownerRef: _source, name: '可移动缓存'),
    base: document,
  );
}

void main() {
  testWidgets('从模块属性预览并移动缓存，保存与撤销保留稳定 ID', (tester) async {
    tester.view.physicalSize = const Size(1480, 980);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final files = _FixtureStore(_fixture());
    await tester.pumpWidget(PrototypeBuilderApp(fileActions: files));
    await _tap(tester, find.byTooltip('导入蓝图 JSON'));
    await _tap(tester, _key('workbench-architecture-board'));
    await _tap(tester, find.byTooltip('查找架构对象'));
    await tester.enterText(_key('board-find-query'), _module);
    await tester.pumpAndSettle();
    await _tap(tester, _key('board-find:$_module'));
    BlueprintDocument current() => tester
        .widget<ArchitectureBoard>(find.byType(ArchitectureBoard))
        .snapshot
        .blueprint;
    ModuleInstanceSpec moving(BlueprintDocument blueprint) => blueprint
        .architecture
        .moduleInstances
        .singleWhere((item) => item.id == _module);
    Future<void> preview() async {
      await _tap(tester, _key('move-module:$_module'));
      await _tap(tester, _key('module-move-owner:$_module'));
      await _tap(tester, find.text('目标职责 · $_target').last);
      expect(find.textContaining('当前 · 2 条'), findsOneWidget);
      expect(find.textContaining('移动后 · 4 条'), findsOneWidget);
    }

    await preview();
    await _tap(tester, find.text('取消'));
    expect(moving(current()).ownerRef, _source);
    await preview();
    await _tap(tester, _key('module-confirm-move:$_module'));
    expect(moving(current()).ownerRef, _target);
    expect(find.text('所属服务 · 目标职责'), findsOneWidget);
    await _tap(tester, find.text('保存草稿').first);
    expect(moving(files.saved!).ownerRef, _target);
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(moving(current()).ownerRef, _source);
    await _tap(tester, find.byTooltip('重做画板编辑'));
    expect(moving(current()).ownerRef, _target);
  });
}
