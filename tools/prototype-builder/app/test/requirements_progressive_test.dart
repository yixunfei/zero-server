import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/network_probe_editor.dart';
import 'package:prototype_builder_app/project_requirements_step.dart';
import 'package:prototype_builder_app/quick_start_panel.dart';
import 'package:prototype_builder_app/runtime_boundary_editor.dart';
import 'package:prototype_builder_app/workflow.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'requirements_progressive_helpers.dart';

class _Harness {
  BlueprintDocument blueprint;
  bool showQuickStart = false;
  int applications = 0;
  List<String>? networkSelection;
  late StateSetter rebuild;
  _Harness(this.blueprint);
}

BlueprintDocument _online() => BlueprintDocument(
  project: const ProjectSpec(id: 'online-progressive', name: '无房间资料与推送'),
  extensions: {
    RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline()
        .copyWith(
          onlineCapabilities: [
            OnlineCapability.userData,
            OnlineCapability.statePush,
          ],
        )
        .toJson(),
  },
);

Future<_Harness> _show(WidgetTester tester, BlueprintDocument blueprint) async {
  tester.view.physicalSize = const Size(1400, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final harness = _Harness(blueprint);
  final name = TextEditingController(text: blueprint.project.name);
  final description = TextEditingController(
    text: blueprint.requirements.rawDescription,
  );
  addTearDown(name.dispose);
  addTearDown(description.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: StatefulBuilder(
              builder: (context, setState) {
                harness.rebuild = setState;
                return ProjectRequirementsStep(
                  step: workflowStepById('requirements'),
                  stepIndex: 0,
                  blueprint: harness.blueprint,
                  nameController: name,
                  descriptionController: description,
                  onNameChanged: (_) {},
                  onDescriptionChanged: (_) {},
                  onRequirementsChanged: (_) => harness.applications++,
                  onArchitectureChanged: (_) => harness.applications++,
                  onRuntimeBoundaryChanged: (_) => harness.applications++,
                  onAddRoomLifecycle: () => harness.applications++,
                  onAddIdentityAccess: () => harness.applications++,
                  onNetworkProbe: (value) {
                    harness.applications++;
                    harness.networkSelection = value;
                  },
                  quickStartDraft: const QuickStartRequest(
                    archetype: GameArchetype.turnBasedRoom,
                    scale: ArchitectureScale.singleRegion,
                  ),
                  onQuickStart: (_) => harness.applications++,
                  onQuickStartChanged: (_) {},
                  showQuickStart: harness.showQuickStart,
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('运行边界和可选文字为主体，在线需求有效且展开样例不修改设计', (tester) async {
    final harness = await _show(tester, _online());
    final before = const BlueprintCodec().encode(harness.blueprint);
    expect(find.byType(RuntimeBoundaryEditor), findsOneWidget);
    expect(find.text('文字需求 0 条 · 0 条已确认'), findsOneWidget);
    expect(find.text('文字需求与验收（可选）'), findsOneWidget);
    expect(find.text('没有补充文字需求'), findsOneWidget);
    expect(find.textContaining('运行边界已记录 2 项在线需求，不必重复补写'), findsOneWidget);
    expect(find.textContaining('功能需求 0'), findsNothing);
    expect(find.text('还没有功能需求'), findsNothing);
    expect(find.text('连接两条需求'), findsNothing);
    expect(find.byType(NetworkProbeEditor), findsNothing);
    expect(find.text('本地 guest/session + 房间'), findsNothing);
    await openPrototypeExamples(tester);
    expect(find.byType(NetworkProbeEditor), findsOneWidget);
    expect(find.text('本地 guest/session + 房间'), findsOneWidget);
    expect(harness.applications, 0);
    expect(const BlueprintCodec().encode(harness.blueprint), before);
    await _tap(tester, find.text('本地 guest/session + 房间'));
    expect(harness.applications, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('样例折叠保留未应用输入，再展开仍须显式应用', (tester) async {
    final harness = await _show(tester, _online());
    await openPrototypeExamples(tester);
    await _tap(tester, find.text('WebSocket'));
    await _tap(tester, find.text('已有原型样例（按需展开）'));
    expect(find.byType(NetworkProbeEditor), findsNothing);
    expect(harness.applications, 0);
    await openPrototypeExamples(tester);
    await _tap(tester, find.text('添加诊断需求'));
    expect(harness.networkSelection, ['tcp']);
    expect(harness.applications, 1);
    expect(harness.blueprint.requirements.nodes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('旧导入文字、确认与关系直接保留，样例入口主动展开便于继续编辑', (tester) async {
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'legacy-progressive', name: '原有文字设计'),
      requirements: const RequirementGraph(
        nodes: [
          RequirementNode(
            id: 'one',
            description: '旧规则一',
            decision: DecisionState.confirmed,
          ),
          RequirementNode(id: 'two', description: '旧规则二'),
        ],
        edges: [RequirementEdge(from: 'one', to: 'two', relation: 'then')],
      ),
    );
    final harness = await _show(tester, blueprint);
    expect(find.text('文字需求 2 条 · 1 条已确认'), findsOneWidget);
    expect(find.text('旧规则一'), findsWidgets);
    expect(find.text('旧规则二'), findsWidgets);
    expect(find.text('连接两条需求'), findsOneWidget);
    expect(find.text('流程与关系'), findsOneWidget);
    expect(find.byType(NetworkProbeEditor), findsOneWidget);
    expect(find.text('本地 guest/session + 房间'), findsOneWidget);
    expect(harness.applications, 0);
    expect(harness.blueprint.requirements.edges, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('快速开局完全服从已有受控显示，反复进入不受样例折叠状态阻挡', (tester) async {
    final harness = await _show(tester, _online());
    final before = const BlueprintCodec().encode(harness.blueprint);
    expect(find.byType(QuickStartPanel), findsNothing);
    harness.rebuild(() => harness.showQuickStart = true);
    await tester.pumpAndSettle();
    expect(find.byType(QuickStartPanel), findsOneWidget);
    expect(find.text('生成架构草案'), findsOneWidget);
    expect(find.byType(NetworkProbeEditor), findsNothing);
    harness.rebuild(() => harness.showQuickStart = false);
    await tester.pumpAndSettle();
    expect(find.byType(QuickStartPanel), findsNothing);
    harness.rebuild(() => harness.showQuickStart = true);
    await tester.pumpAndSettle();
    expect(find.byType(QuickStartPanel), findsOneWidget);
    expect(harness.applications, 0);
    expect(const BlueprintCodec().encode(harness.blueprint), before);
    expect(tester.takeException(), isNull);
  });
}
