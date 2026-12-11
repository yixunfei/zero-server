import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/service_design_editor.dart';
import 'package:prototype_domain/prototype_domain.dart';

BlueprintObject role(
  String id,
  String name, {
  Iterable<OnlineCapability> features = const [],
  ServiceRuntimeLocation location = ServiceRuntimeLocation.server,
}) => ServiceDesign(
  role: BlueprintObject(
    id: id,
    kind: 'role',
    name: name,
    scope: ScopeKind.role,
  ),
  location: location,
  features: features,
).toRole();

BlueprintDocument design({
  List<BlueprintObject> roles = const [],
  Iterable<OnlineCapability> needs = OnlineCapability.values,
}) => BlueprintDocument(
  project: const ProjectSpec(id: 'blank', name: '空白创建'),
  extensions: {
    RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline()
        .copyWith(onlineCapabilities: needs)
        .toJson(),
  },
  architecture: ArchitectureBlueprint(roles: roles),
);

Future<void> showEditor(
  WidgetTester tester,
  ValueNotifier<BlueprintDocument> source, {
  String? selected,
  ServiceEditorSection section = ServiceEditorSection.capabilities,
  Size size = const Size(1100, 1500),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(source.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ValueListenableBuilder<BlueprintDocument>(
            valueListenable: source,
            builder: (context, value, child) => ServiceDesignEditor(
              blueprint: value,
              selectedServiceId: selected,
              section: section,
              onChanged: (next) => source.value = next,
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('空白明确创建服务后一次分配六需求，随后单项自定义仍可撤销', (tester) async {
    final source = ValueNotifier(design());
    await showEditor(tester, source, section: ServiceEditorSection.complete);
    await tap(tester, find.byKey(const ValueKey('service-add-server')));
    expect(
      ServiceDesign.read(source.value.architecture.roles.single)!.features,
      isEmpty,
    );
    expect(find.text('接收服务：在线服务1（远端）'), findsOneWidget);
    expect(find.text('将这 6 项分配给在线服务1'), findsOneWidget);
    expect(
      find.textContaining('尚未分配：聊天、状态推送、好友关系、排行、世界 Boss 验证、用户数据'),
      findsOneWidget,
    );
    await tap(tester, find.byKey(const ValueKey('service-assign-unassigned')));
    expect(
      ServiceDesign.read(source.value.architecture.roles.single)!.features,
      OnlineCapability.values.toSet(),
    );
    expect(source.value.architecture.endpoints, isEmpty);
    expect(source.value.architecture.dataDomains, isEmpty);
    expect(source.value.architecture.deployments, isEmpty);
    expect(
      find.byKey(const ValueKey('service-assign-unassigned')),
      findsNothing,
    );
    expect(ServiceAssemblyPlan.resolve(source.value).valid, isFalse);
    await tap(tester, find.byKey(const ValueKey('service-feature:chat')));
    expect(
      ServiceDesign.read(source.value.architecture.roles.single)!.features,
      isNot(contains(OnlineCapability.chat)),
    );
    expect(find.text('将这 1 项分配给在线服务1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('多个服务先明确选择，只分配剩余需求而不抢其他服务', (tester) async {
    final source = ValueNotifier(
      design(
        roles: [
          role('town', '镇民服务'),
          role('chat', '频道服务', features: [OnlineCapability.chat]),
        ],
      ),
    );
    await showEditor(tester, source);
    expect(
      find.byKey(const ValueKey('service-assign-unassigned')),
      findsNothing,
    );
    await tap(tester, find.byKey(const ValueKey('service-selection:null')));
    await tap(tester, find.text('镇民服务').last);
    expect(find.text('将这 5 项分配给镇民服务'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('service-assign-unassigned')));
    expect(
      ServiceDesign.read(source.value.architecture.roles.first)!.features,
      OnlineCapability.values.toSet()..remove(OnlineCapability.chat),
    );
    expect(ServiceDesign.read(source.value.architecture.roles.last)!.features, {
      OnlineCapability.chat,
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('重复标识导入不崩不任选，修复原输入后才能显示明确预览', (tester) async {
    final duplicate = design(roles: [role('town', '甲'), role('town', '乙')]);
    final source = ValueNotifier(duplicate);
    await showEditor(
      tester,
      source,
      selected: 'town',
      size: const Size(400, 900),
    );
    expect(find.text('标识重复，无法确定服务（town）'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('service-assign-unassigned')),
      findsNothing,
    );
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(source.value.toJson(), duplicate.toJson());
    expect(
      const BlueprintValidator()
          .validate(source.value)
          .any((d) => d.blocking && d.code == 'RULE-01'),
      isTrue,
    );
    expect(tester.takeException(), isNull);
    source.value = design(roles: [role('town', '已修复的服务')]);
    await tester.pumpAndSettle();
    expect(find.text('将这 6 项分配给已修复的服务'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('已失效选择不会退回首个服务，本地服务不接收在线需求', (tester) async {
    final source = ValueNotifier(
      design(
        roles: [role('local', '本地存档', location: ServiceRuntimeLocation.local)],
      ),
    );
    await showEditor(tester, source, selected: 'deleted');
    expect(find.text('原服务已失效，请重新选择；引用保留'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
    await tap(tester, find.byKey(const ValueKey('service-selection:deleted')));
    await tap(tester, find.text('本地存档').last);
    expect(find.text('本地模块不能承担在线需求，请选择在线服务。'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('service-assign-unassigned')),
      findsNothing,
    );
    expect(source.value.architecture.roles.single.id, 'local');
    expect(tester.takeException(), isNull);
  });

  testWidgets('其他服务未知声明保留且阻断批量推导，接入和进程重复不构造歧义控件', (tester) async {
    final initial = design(
      roles: [
        role('town', '镇民服务'),
        role('unknown', '未知服务').copyWith(
          attributes: const {
            'runtimeLocation': 'server',
            'serviceFeatures': ['future'],
          },
        ),
      ],
    );
    final source = ValueNotifier(initial);
    await showEditor(tester, source, selected: 'town');
    expect(find.textContaining('“未知服务”的职责声明无法识别'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('service-assign-unassigned')),
      findsNothing,
    );
    expect(source.value.toJson(), initial.toJson());
    final raw = design(roles: [role('town', '镇民服务')]).toJson();
    const process = BlueprintObject(
      id: 'process.main',
      kind: 'deployment',
      name: '重复进程',
      scope: ScopeKind.deployment,
      attributes: {
        'roleRefs': ['town'],
      },
    );
    (raw['architecture'] as Map)['deployments'] = [
      process.toJson(),
      process.toJson(),
    ];
    source.value = BlueprintDocument.fromJson(raw);
    await tester.pumpAndSettle();
    expect(find.textContaining('接入或进程标识重复'), findsOneWidget);
    expect(find.byKey(const ValueKey('service-default-process')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
