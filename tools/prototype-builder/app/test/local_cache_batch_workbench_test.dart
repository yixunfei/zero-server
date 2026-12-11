import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/architecture_board.dart';
import 'package:prototype_builder_app/blueprint_file_actions.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

const _first = 'cache.first';
const _second = 'cache.second';
const _other = 'cache.other';
const _capacity = 'runtime.cache.local.maxEntries';
const _ttl = 'runtime.cache.local.ttlMillis';

class _Drafts implements BlueprintStorePort {
  BlueprintDocument? current;

  @override
  Future<BlueprintDocument?> load(String id) async => current;

  @override
  Future<void> save(BlueprintDocument blueprint) async {
    const codec = BlueprintCodec();
    current = codec.decode(codec.encode(blueprint));
  }
}

class _Files extends BlueprintFileActions {
  final BlueprintDocument input;

  _Files(this.input, _Drafts drafts) : super(store: drafts);

  @override
  Future<BlueprintDocument?> importBlueprint() async => input;
}

BlueprintDocument _fixture({bool lockSecond = false}) {
  const editing = ServiceDesignEditing();
  const modules = ModuleEditing();
  var blueprint = BlueprintDocument(
    schemaVersion: ModuleInstanceSpec.schemaVersion,
    project: const ProjectSpec(id: 'cache-batch-ui', name: '缓存批量配置验收'),
    extensions: {
      RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson(),
    },
  );
  for (final name in ['职责甲', '职责乙']) {
    blueprint = editing.add(
      blueprint,
      ServiceRuntimeLocation.local,
      name: name,
    );
  }
  for (final (id, owner) in const [
    (_first, 'role.service1'),
    (_second, 'role.service2'),
    (_other, 'role.service2'),
  ]) {
    blueprint = modules.apply(
      blueprint,
      AddCacheModule(id, ownerRef: owner, name: '同名缓存'),
      base: blueprint,
    );
  }
  for (final (id, ttl) in const [(_first, 60000), (_second, 120000)]) {
    blueprint = modules.apply(
      blueprint,
      ConfigureModule(id, {_ttl: ttl}),
      base: blueprint,
    );
  }
  return BlueprintDocument.fromJson({
    ...blueprint.toJson(),
    'configuration': [
      for (final (role, value, allowed) in [
        ('role.service1', 4, true),
        ('role.service2', 2, !lockSecond),
      ])
        ConfigValue(
          path: _capacity,
          type: 'int',
          value: value,
          unit: '条',
          source: 'role-policy',
          scope: ScopeKind.role,
          scopeRef: role,
          allowOverride: allowed,
        ).toJson(),
    ],
  });
}

Finder _key(String value) => find.byKey(ValueKey(value));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

BlueprintDocument _current(WidgetTester tester) => tester
    .widget<ArchitectureBoard>(find.byType(ArchitectureBoard))
    .snapshot
    .blueprint;

Map<String, Object?> _configuration(BlueprintDocument blueprint, String id) =>
    blueprint.architecture.moduleInstances
        .singleWhere((module) => module.id == id)
        .configuration;

Future<void> _openBoard(WidgetTester tester, _Files files) async {
  tester.view.physicalSize = const Size(1480, 980);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(PrototypeBuilderApp(fileActions: files));
  await _tap(tester, find.byTooltip('导入蓝图 JSON'));
  await _tap(tester, _key('workbench-architecture-board'));
  await _tap(tester, _key('board-expand:role.service1'));
  await _tap(tester, _key('board-child:$_first'));
}

Future<void> _chooseBoth(WidgetTester tester) async {
  await _tap(tester, _key('configure-cache-batch:$_first'));
  expect(
    tester.widget<CheckboxListTile>(_key('cache-batch-select:$_first')).value,
    isTrue,
  );
  await _tap(tester, _key('cache-batch-select:$_second'));
}

Future<void> _changeCapacity(WidgetTester tester, String action) async {
  await _tap(tester, _key('cache-batch-action:$_capacity'));
  await _tap(tester, find.text(action).last);
}

void main() {
  testWidgets('画板批量配置跨职责缓存，支持预览、取消、撤销和恢复继承', (tester) async {
    final drafts = _Drafts();
    await _openBoard(tester, _Files(_fixture(), drafts));
    final before = _current(tester);
    await _chooseBoth(tester);
    expect(find.text('所选实例的当前值不同'), findsNWidgets(2));
    await _changeCapacity(tester, '设为同一个值');
    final value = _key('cache-batch-value:$_capacity');
    await tester.enterText(value, '0');
    await _tap(tester, _key('cache-batch-preview'));
    expect(find.text('请输入1–4096条的启动整数值'), findsOneWidget);
    await tester.enterText(value, '8');
    await _tap(tester, _key('cache-batch-preview'));
    expect(find.textContaining('当前 · 4 条'), findsOneWidget);
    expect(find.textContaining('当前 · 2 条'), findsOneWidget);
    expect(find.textContaining('应用后 · 8 条'), findsNWidgets(2));
    expect(_key('cache-batch-impact:$_other'), findsNothing);
    expect(_current(tester), same(before));
    await _tap(tester, _key('cache-batch-back'));
    expect(tester.widget<TextFormField>(value).initialValue, '8');
    await _tap(tester, _key('cache-batch-preview'));
    await _tap(tester, find.widgetWithText(TextButton, '取消'));
    expect(_current(tester), same(before));

    await _chooseBoth(tester);
    await _changeCapacity(tester, '设为同一个值');
    await tester.enterText(value, '8');
    await _tap(tester, _key('cache-batch-preview'));
    await _tap(tester, _key('cache-batch-apply'));
    final changed = _current(tester);
    expect(_configuration(changed, _first), {_capacity: 8, _ttl: 60000});
    expect(_configuration(changed, _second), {_capacity: 8, _ttl: 120000});
    expect(_configuration(changed, _other), _configuration(before, _other));
    await _tap(tester, find.text('保存草稿').first);
    final savedView = tester
        .widget<ArchitectureBoard>(find.byType(ArchitectureBoard))
        .snapshot
        .view;
    const codec = BlueprintCodec();
    expect(
      codec.encode(drafts.current!),
      codec.encode(
        BlueprintDocument.fromJson({
          ...changed.toJson(),
          'editorView': savedView,
        }),
      ),
    );
    await _tap(tester, find.byTooltip('撤销画板编辑'));
    expect(_current(tester), same(before));
    await _tap(tester, find.byTooltip('重做画板编辑'));
    expect(_current(tester), same(changed));

    await _chooseBoth(tester);
    await _changeCapacity(tester, '恢复继承');
    await _tap(tester, _key('cache-batch-preview'));
    expect(find.textContaining('应用后 · 4 条'), findsOneWidget);
    expect(find.textContaining('应用后 · 2 条'), findsOneWidget);
    await _tap(tester, _key('cache-batch-apply'));
    expect(_current(tester).toJson(), before.toJson());
  });

  testWidgets('有职责禁止覆盖时，画板拒绝确认全批', (tester) async {
    await _openBoard(tester, _Files(_fixture(lockSecond: true), _Drafts()));
    final before = _current(tester);
    await _chooseBoth(tester);
    await _changeCapacity(tester, '设为同一个值');
    await tester.enterText(_key('cache-batch-value:$_capacity'), '8');
    await _tap(tester, _key('cache-batch-preview'));
    expect(find.textContaining('禁止覆盖'), findsAtLeastNWidgets(1));
    expect(
      tester.widget<FilledButton>(_key('cache-batch-apply')).onPressed,
      isNull,
    );
    await _tap(tester, find.widgetWithText(TextButton, '取消'));
    expect(_current(tester), same(before));
  });
}
