import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/architecture_board.dart';
import 'package:prototype_builder_app/architecture_board_model.dart';
import 'package:prototype_builder_app/architecture_board_scene.dart';
import 'package:prototype_builder_app/blueprint_file_actions.dart';
import 'package:prototype_builder_app/composition_review_step.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_builder_app/project_requirements_step.dart';
import 'package:prototype_builder_app/requirement_editor_step.dart';
import 'package:prototype_builder_app/workflow_chrome.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

class _Store implements BlueprintStorePort {
  @override
  Future<BlueprintDocument?> load(String id) async => null;
  @override
  Future<void> save(BlueprintDocument blueprint) async {}
}

class _Picker implements BlueprintFilePickerPort {
  @override
  Future<String?> chooseBlueprintToOpen() async => 'navigation.json';
  @override
  Future<String?> chooseJsonToSave(String suggestedName) async => null;
  @override
  Future<String?> chooseOutputDirectory() async => null;
  @override
  Future<String?> chooseRepositoryDirectory() async => null;
}

class _Files implements JsonFileAccessPort {
  final BlueprintDocument blueprint;
  _Files(this.blueprint);
  @override
  Future<String> read(String path) async =>
      const BlueprintCodec().encode(blueprint);
  @override
  Future<void> write(String path, String contents) async =>
      throw StateError('not an export');
}

BlueprintDocument design({bool duplicate = false}) {
  final nodes = [
    for (var i = 0; i < 12; i++)
      RequirementNode(
        id: 'requirement.state.${i.toString().padLeft(2, '0')}',
        description: '用户状态需求 $i',
        decision: DecisionState.confirmed,
        ownerRef: i == 11 ? null : 'local',
        acceptanceRefs: ['acceptance.$i'],
        attributes: const {
          'serviceRequirement': {
            'mode': 'capabilityAcceptance',
            'capability': 'statePush',
          },
        },
      ),
  ];
  return BlueprintDocument(
    project: const ProjectSpec(id: 'navigation', name: '精确定位'),
    extensions: {
      RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson(),
    },
    architecture: ArchitectureBlueprint(
      roles: [
        ServiceDesign(
          role: const BlueprintObject(
            id: 'local',
            kind: 'role',
            name: '本地快照',
            scope: ScopeKind.role,
          ),
          location: ServiceRuntimeLocation.local,
          features: const [OnlineCapability.statePush],
        ).toRole(),
      ],
    ),
    requirements: RequirementGraph(
      nodes: [...nodes, if (duplicate) nodes.last],
      acceptanceCases: [
        for (var i = 0; i < 12; i++)
          AcceptanceCase(
            id: 'acceptance.$i',
            requirementRef: nodes[i].id,
            title: '查询 $i',
            steps: const ['读取当前快照'],
            assertions: const ['返回当前状态'],
          ),
      ],
    ),
  );
}

Future<void> tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> show(WidgetTester tester, BlueprintDocument blueprint) async {
  tester.view.physicalSize = const Size(1450, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    PrototypeBuilderApp(
      fileActions: BlueprintFileActions(
        store: _Store(),
        filePicker: _Picker(),
        files: _Files(blueprint),
      ),
    ),
  );
  await tap(tester, find.byTooltip('导入蓝图 JSON'));
}

Future<void> review(WidgetTester tester) => tap(
  tester,
  find.descendant(
    of: find.byType(WorkbenchSidebar),
    matching:
        tester.widget<WorkbenchSidebar>(find.byType(WorkbenchSidebar)).collapsed
        ? find.byTooltip('审查与生成')
        : find.text('审查与生成'),
  ),
);

ProjectRequirementsStep requirements(WidgetTester tester) =>
    tester.widget(find.byType(ProjectRequirementsStep));
CompositionReviewStep reviewWidget(WidgetTester tester) =>
    tester.widget(find.byType(CompositionReviewStep));

void expectVisibleTarget(WidgetTester tester, String id) {
  expect(requirements(tester).focusedRequirementId, id);
  final highlight = find.byKey(
    const ValueKey('requirement-navigation-highlight'),
  );
  expect(highlight, findsOneWidget);
  final rect = tester.getRect(highlight);
  expect(rect.top, greaterThan(0));
  expect(rect.bottom, lessThan(tester.view.physicalSize.height));
  expect(highlight.hitTestable(), findsOneWidget);
}

void main() {
  testWidgets('用户数据诊断定位到实际服务和修复按钮，显式修复后返回审查', (tester) async {
    const owner = 'local.players';
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'private-data', name: '私有数据'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson(),
      },
      architecture: ArchitectureBlueprint(
        roles: [
          for (final id in ['local', owner])
            ServiceDesign(
              role: BlueprintObject(
                id: id,
                kind: 'role',
                name: id == owner ? '玩家数据' : '其他模块',
                scope: ScopeKind.role,
              ),
              location: ServiceRuntimeLocation.local,
              features: id == owner
                  ? const [OnlineCapability.userData]
                  : const [],
            ).toRole(),
        ],
      ),
    );
    await show(tester, blueprint);
    tester.view.physicalSize = const Size(1280, 740);
    await tester.pumpAndSettle();
    await tap(
      tester,
      find.descendant(
        of: find.byType(WorkbenchSidebar),
        matching: find.text('能力与连接'),
      ),
    );
    await tap(tester, find.byKey(const ValueKey('service-selection:null')));
    await tap(tester, find.text('其他模块').last);
    expect(
      find.byKey(const ValueKey('service-selection:local')),
      findsOneWidget,
    );
    await review(tester);
    final issue = reviewWidget(tester).readiness.blockers.firstWhere(
      (item) => item.diagnostic?.path == 'architecture.roles.$owner',
    );
    final action = find.descendant(
      of: find
          .ancestor(
            of: find.text(issue.message).first,
            matching: find.byType(Row),
          )
          .first,
      matching: find.widgetWithText(TextButton, '去处理'),
    );
    await tap(tester, action);
    final selected = find.byKey(const ValueKey('service-selection:$owner'));
    final repair = find.byKey(const ValueKey('service-derive-data'));
    expect(selected, findsOneWidget);
    expect(repair.hitTestable(), findsOneWidget);
    await review(tester);
    expect(reviewWidget(tester).blueprint.architecture.dataDomains, isEmpty);
    reviewWidget(tester).onOpenDiagnostic!(issue.diagnostic!);
    await tester.pumpAndSettle();
    expect(selected, findsOneWidget);
    expect(repair.hitTestable(), findsOneWidget);
    await tap(
      tester,
      find.byKey(const ValueKey('workbench-architecture-board')),
    );
    final board = find.byType(ArchitectureBoard);
    final scene = find.byType(ArchitectureBoardScene);
    final before = tester.widget<ArchitectureBoard>(board).snapshot;
    await tap(tester, find.text('设计问题 1'));
    await tap(tester, find.widgetWithText(ListTile, issue.message));
    expect(board, findsOneWidget);
    expect(tester.widget<ArchitectureBoardScene>(scene).selected?.id, owner);
    expect(
      tester.widget<ArchitectureBoardScene>(scene).selected?.section,
      BoardSection.capabilities,
    );
    expect(tester.widget<ArchitectureBoard>(board).snapshot, before);
    expect(repair.hitTestable(), findsOneWidget);
    await review(tester);
    reviewWidget(tester).onOpenDiagnostic!(issue.diagnostic!);
    await tester.pumpAndSettle();
    expect(board, findsOneWidget);
    expect(tester.widget<ArchitectureBoardScene>(scene).selected?.id, owner);
    expect(tester.widget<ArchitectureBoard>(board).snapshot, before);
    expect(repair.hitTestable(), findsOneWidget);
    await tester.tap(repair);
    await tester.pumpAndSettle();
    await review(tester);
    final after = reviewWidget(tester);
    expect(
      after.blueprint.architecture.dataDomains.single.attributes['ownerRef'],
      owner,
    );
    expect(after.readiness.blockers, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('参数诊断两入口滚到高级输入，返回修改保持同一共享准入', (tester) async {
    const path = 'runtime.rpc.connection.deliveryTimeoutMillis';
    final query = const RpcQueryRequirementUseCase().apply(
      const BlueprintDocument(
        project: ProjectSpec(id: 'query', name: '查询'),
      ),
    );
    final blueprint = BlueprintDocument.fromJson({
      ...query.toJson(),
      'configuration': [
        const ConfigValue(
          path: path,
          type: 'int',
          value: 455,
          unit: '毫秒',
          source: 'test',
          scope: ScopeKind.project,
        ).toJson(),
      ],
    });
    await show(tester, blueprint);
    await review(tester);
    final issue = reviewWidget(tester).readiness.blockers.firstWhere(
      (i) => i.diagnostic?.path == 'configuration.$path',
    );
    reviewWidget(tester).onOpenIssue!(issue);
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('parameter-input:$path'));
    expect(input.hitTestable(), findsOneWidget);
    await review(tester);
    reviewWidget(tester).onOpenDiagnostic!(issue.diagnostic!);
    await tester.pumpAndSettle();
    expect(input.hitTestable(), findsOneWidget);
    await tester.enterText(input, '4550');
    await tester.pumpAndSettle();
    await review(tester);
    expect(
      reviewWidget(tester).readiness.blockers.where(
        (i) => i.diagnostic?.path == 'configuration.$path',
      ),
      isEmpty,
    );
    expect(reviewWidget(tester).blueprint.configuration.single.value, 4550);
    expect(tester.takeException(), isNull);
  });

  testWidgets('真实主界面从审查去处理滚到末尾唯一需求，修改与返回沿共享结果', (tester) async {
    final blueprint = design();
    await show(tester, blueprint);
    await review(tester);
    final widget = reviewWidget(tester);
    final issue = widget.readiness.blockers.firstWhere(
      (item) =>
          item.diagnostic?.path ==
          'requirements.nodes.requirement.state.11.ownerRef',
    );
    final action = find.descendant(
      of: find
          .ancestor(
            of: find.text(issue.message).first,
            matching: find.byType(Row),
          )
          .first,
      matching: find.widgetWithText(TextButton, '去处理'),
    );
    await tap(tester, action);
    expectVisibleTarget(tester, 'requirement.state.11');
    expect(
      find.byKey(const ValueKey('requirement-navigation-notice')).hitTestable(),
      findsOneWidget,
    );
    expect(
      requirements(tester).requirementFocusNotice,
      contains(issue.message),
    );
    expect(requirements(tester).blueprint.toJson(), widget.blueprint.toJson());
    final target = find.byKey(requirements(tester).focusedRequirementKey!);
    await tap(
      tester,
      find.descendant(of: target, matching: find.byTooltip('编辑需求与验收')),
    );
    await tap(tester, find.byKey(const ValueKey('requirement-owner')));
    await tap(tester, find.text('本地快照').last);
    await tap(tester, find.widgetWithText(FilledButton, '保存需求'));
    expect(
      find.byKey(const ValueKey('requirement-navigation-highlight')),
      findsNothing,
    );
    expect(requirements(tester).requirementFocusNotice, contains('设计已更新'));
    await tap(tester, find.widgetWithText(TextButton, '返回审查').last);
    final after = reviewWidget(tester);
    expect(after.blueprint.requirements.nodes.last.ownerRef, 'local');
    expect(
      after.readiness.blockers.where(
        (item) => item.diagnostic?.path == issue.diagnostic!.path,
      ),
      isEmpty,
    );
    expect(after.blueprint.requirements.nodes, hasLength(12));
    expect(after.blueprint.requirements.acceptanceCases, hasLength(12));
    expect(tester.takeException(), isNull);
  });

  testWidgets('重复和失效ID只定位文字区域，不绑定重复GlobalKey或代选首条', (tester) async {
    await show(tester, design(duplicate: true));
    await review(tester);
    reviewWidget(tester).onOpenRequirement!('requirement.state.11');
    await tester.pumpAndSettle();
    expect(requirements(tester).focusedRequirementId, isNull);
    expect(requirements(tester).requirementFocusNotice, contains('标识重复'));
    expect(
      find.byKey(const ValueKey('requirement-navigation-highlight')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('requirement-navigation-notice')).hitTestable(),
      findsOneWidget,
    );
    expect(requirements(tester).blueprint.requirements.nodes, hasLength(13));
    await tap(tester, find.widgetWithText(TextButton, '返回审查'));
    reviewWidget(tester).onOpenRequirement!('deleted.id');
    await tester.pumpAndSettle();
    expect(requirements(tester).requirementFocusNotice, contains('原需求已失效'));
    expect(
      find.byKey(const ValueKey('requirement-navigation-highlight')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('最新导航生效，帧前修改设计或切页取消过期定位', (tester) async {
    await show(tester, design());
    final previousRequirements = requirements(tester);
    await review(tester);
    final screen = reviewWidget(tester);
    screen.onOpenRequirement!('requirement.state.11');
    screen.onOpenRequirement!('requirement.state.00');
    await tester.pumpAndSettle();
    expectVisibleTarget(tester, 'requirement.state.00');
    await tap(tester, find.widgetWithText(TextButton, '返回审查').last);
    final again = reviewWidget(tester);
    again.onOpenRequirement!('requirement.state.11');
    previousRequirements.onRequirementsChanged(
      const RequirementGraph(
        nodes: [
          RequirementNode(id: 'requirement.state.11', description: '同ID的新输入'),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(requirements(tester).focusedRequirementId, isNull);
    expect(requirements(tester).requirementFocusNotice, contains('设计已更新'));
    expect(
      find.byKey(const ValueKey('requirement-navigation-highlight')),
      findsNothing,
    );
    expect(
      requirements(tester).blueprint.requirements.nodes.single.description,
      '同ID的新输入',
    );
    await review(tester);
    final last = reviewWidget(tester);
    last.onOpenRequirement!('requirement.state.11');
    last.onOpenStep('review');
    await tester.pumpAndSettle();
    expect(find.byType(CompositionReviewStep), findsOneWidget);
    expect(find.byType(RequirementGraphEditor), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
