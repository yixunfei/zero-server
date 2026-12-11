import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/composition_review_step.dart';
import 'package:prototype_builder_app/workflow.dart';
import 'package:prototype_builder_app/workflow_chrome.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

void main() {
  testWidgets('窄工具栏保留直接入口并从菜单执行其他操作', (tester) async {
    const blueprint = BlueprintDocument(
      project: ProjectSpec(id: 'compact-header', name: '窄工具栏'),
    );
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );
    final readiness = const GenerationReadinessUseCase().check(
      blueprint: blueprint,
      plan: plan,
    );
    final actions = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 424,
            child: WorkbenchHeader(
              step: workflowSteps.first,
              stepIndex: 0,
              blueprint: blueprint,
              plan: plan,
              readiness: readiness,
              onPrevious: () => actions.add('previous'),
              onNext: () => actions.add('next'),
              onOverview: () => actions.add('overview'),
              onToggleBoard: () => actions.add('board'),
              onPreview: () => actions.add('preview'),
              onSave: () => actions.add('save'),
              onOpenDraft: () => actions.add('open-draft'),
              onImport: () => actions.add('import'),
              onExportBlueprint: () => actions.add('export-blueprint'),
              onExportCatalog: () => actions.add('export-catalog'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byTooltip('导入蓝图 JSON'));
    await tester.tap(find.byKey(const ValueKey('workbench-architecture-board')));
    await tester.tap(find.byTooltip('保存草稿'));
    expect(actions, ['import', 'board', 'save']);

    final menu = find.byKey(const ValueKey('workbench-compact-actions'));
    PopupMenuItem<VoidCallback> item(String label) =>
        tester.widget<PopupMenuItem<VoidCallback>>(find.ancestor(
          of: find.text(label),
          matching: find.byType(PopupMenuItem<VoidCallback>),
        ));
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(item('打开草稿').enabled, isTrue);
    expect(item('最近生成结果（本次会话）').enabled, isFalse);
    expect(item('上一步').enabled, isFalse);
    expect(item('下一步').enabled, isTrue);
    await tester.tap(find.text('蓝图与组合报告'));
    await tester.pumpAndSettle();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('预览蓝图 JSON'));
    await tester.pumpAndSettle();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开草稿'));
    await tester.pumpAndSettle();
    expect(actions, ['import', 'board', 'save', 'export-blueprint', 'preview', 'open-draft']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('主栏、步骤和审查共用去重计数，普通解释不展示诊断编号', (tester) async {
    tester.view.physicalSize = const Size(1600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'display', name: '无房间在线辅助'),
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
    final catalog = builtInCatalog();
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    final readiness = const GenerationReadinessUseCase().check(
      blueprint: blueprint,
      plan: plan,
    );
    String? opened;
    final step = workflowStepById('review');
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Column(
            children: [
              WorkbenchHeader(
                step: step,
                stepIndex: 4,
                blueprint: blueprint,
                plan: plan,
                readiness: readiness,
                onPrevious: () {},
                onNext: () {},
                onOverview: () {},
                onPreview: () {},
                onSave: () {},
                onImport: () {},
                onExportBlueprint: () {},
                onExportCatalog: () {},
              ),
              Expanded(
                child: Row(
                  children: [
                    WorkbenchSidebar(
                      currentStep: 4,
                      blueprint: blueprint,
                      catalog: catalog,
                      plan: plan,
                      readiness: readiness,
                      onStepSelected: (_) {},
                      onQuickStart: () {},
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        child: CompositionReviewStep(
                          step: step,
                          stepIndex: 4,
                          plan: plan,
                          blueprint: blueprint,
                          readiness: readiness,
                          onGenerate: () {},
                          onGeneratePlanOnly: () {},
                          onOpenStep: (target) => opened = target,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(readiness.blockers, hasLength(4));
    expect(find.text('4'), findsNWidgets(2));
    expect(find.text('缺 4 项'), findsOneWidget);
    expect(find.text('还缺 4 项生成条件'), findsOneWidget);
    expect(find.textContaining('缺少 4 项生成条件'), findsOneWidget);
    expect(find.textContaining('SERVICE-ASSEMBLY-01'), findsNothing);
    expect(find.textContaining('architecture.roles'), findsNothing);
    expect(find.text('已记录运行边界'), findsOneWidget);
    expect(find.textContaining('一个服务进程，按数据分别归属；需要网络接入'), findsOneWidget);
    expect(find.text('添加双玩家房间示例'), findsNothing);
    expect(find.text('添加 guest/session + 房间示例'), findsNothing);

    final roleIssue = readiness.blockers.firstWhere(
      (issue) => issue.diagnostic?.path == 'architecture.roles',
    );
    final row = find
        .ancestor(
          of: find.text(roleIssue.message).first,
          matching: find.byType(Row),
        )
        .first;
    final action = find.descendant(of: row, matching: find.text('去处理'));
    await tester.ensureVisible(action);
    await tester.tap(action);
    expect(opened, 'roles');

    await tester.ensureVisible(find.text('技术附录'));
    await tester.tap(find.text('技术附录'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('SERVICE-ASSEMBLY-01 · architecture.roles'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
