import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/composition_review_step.dart';
import 'package:prototype_builder_app/requirement_issue_navigation.dart';
import 'package:prototype_builder_app/service_review_trace.dart';
import 'package:prototype_builder_app/workflow.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

RequirementNode node(String id) =>
    RequirementNode(id: id, description: '需求 $id');
Diagnostic diagnostic(
  String path, {
  List<String> related = const [],
  String message = '原始诊断',
}) => Diagnostic(
  code: 'TEST',
  severity: DiagnosticSeverity.error,
  path: path,
  explanation: message,
  relatedIds: related,
  blocking: true,
);

RequirementIssueNavigation locate(
  RequirementGraph graph, {
  String? id,
  Diagnostic? issue,
}) => RequirementIssueNavigation.resolve(
  graph,
  requirementId: id,
  diagnostic: issue,
);

BlueprintDocument design() => BlueprintDocument(
  project: const ProjectSpec(id: 'navigation', name: '定位'),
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
  requirements: const RequirementGraph(
    nodes: [
      RequirementNode(
        id: 'business.state.view',
        description: '自定义状态需求',
        decision: DecisionState.confirmed,
        attributes: {
          'serviceRequirement': {
            'mode': 'capabilityAcceptance',
            'capability': 'statePush',
          },
        },
      ),
    ],
  ),
);

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  test('显式ID和完整带点路径定位唯一需求，不解析中文消息', () {
    final graph = RequirementGraph(
      nodes: [node('business.state.view'), node('other')],
    );
    expect(
      locate(graph, id: 'business.state.view').requirementId,
      'business.state.view',
    );
    final issue = diagnostic(
      'requirements.nodes.business.state.view.ownerRef',
      related: ['business.state.view'],
      message: '这段文字完全没有标识',
    );
    final result = locate(graph, issue: issue);
    expect(result.requirementId, 'business.state.view');
    expect(result.notice, contains(issue.explanation));
    expect(graph.nodes, hasLength(2));
  });

  test('真实验收案例精确归属，显式ID、路径与related冲突均降到区域', () {
    final graph = RequirementGraph(
      nodes: [node('a'), node('b')],
      acceptanceCases: const [
        AcceptanceCase(id: 'case.state.view', requirementRef: 'a', title: '案例'),
      ],
    );
    final caseIssue = diagnostic(
      'requirements.acceptanceCases.case.state.view.assertions',
    );
    expect(locate(graph, issue: caseIssue).requirementId, 'a');
    for (final result in [
      locate(graph, id: 'b', issue: caseIssue),
      locate(
        graph,
        id: 'a',
        issue: diagnostic('requirements.nodes.b.ownerRef'),
      ),
      locate(
        graph,
        issue: diagnostic('requirements.nodes.a.ownerRef', related: ['b']),
      ),
      locate(graph, issue: diagnostic('requirements', related: ['a', 'b'])),
    ]) {
      expect(result.requirementId, isNull);
      expect(result.notice, contains('区域'));
    }
  });

  test('重复或失效节点案例及路径前缀歧义绝不任选第一或最长匹配', () {
    final prefix = RequirementGraph(nodes: [node('a'), node('a.b')]);
    expect(
      locate(
        prefix,
        issue: diagnostic('requirements.nodes.a.b.ownerRef'),
      ).requirementId,
      isNull,
    );
    expect(
      locate(
        prefix,
        id: 'gone',
        issue: diagnostic('requirements.nodes.a.ownerRef'),
      ).requirementId,
      isNull,
    );
    expect(
      locate(
        prefix,
        issue: diagnostic('requirements.nodes.gone.ownerRef', related: ['a']),
      ).requirementId,
      isNull,
    );
    final duplicate = RequirementGraph(nodes: [node('a'), node('a')]);
    expect(locate(duplicate, id: 'a').requirementId, isNull);
    expect(
      locate(
        duplicate,
        issue: diagnostic('requirements', related: ['a']),
      ).requirementId,
      isNull,
    );
    for (final cases in [
      const <AcceptanceCase>[],
      const [AcceptanceCase(id: 'case', requirementRef: 'gone', title: '孤立')],
      const [
        AcceptanceCase(id: 'case', requirementRef: 'a', title: '甲'),
        AcceptanceCase(id: 'case', requirementRef: 'a', title: '乙'),
      ],
      const [
        AcceptanceCase(id: 'case', requirementRef: 'a', title: '甲'),
        AcceptanceCase(id: 'case.child', requirementRef: 'a', title: '乙'),
      ],
    ]) {
      final path = cases.length == 2 && cases.last.id == 'case.child'
          ? 'requirements.acceptanceCases.case.child.steps'
          : 'requirements.acceptanceCases.case.steps';
      expect(
        locate(
          RequirementGraph(nodes: [node('a')], acceptanceCases: cases),
          issue: diagnostic(path),
        ).requirementId,
        isNull,
      );
    }
  });

  test('非需求诊断不因relatedIds相同冒充文字问题，旧步骤分派保留', () {
    final issue = diagnostic(
      'extensions.runtimeBoundary.networkRequired',
      related: ['a'],
    );
    expect(isTextRequirementDiagnostic(issue), isFalse);
    expect(
      reviewIssueStep(
        GenerationReadinessIssue(
          GenerationReadinessArea.architecture,
          issue.explanation,
          diagnostic: issue,
        ),
      ),
      'requirements',
    );
    expect(
      reviewIssueStep(
        const GenerationReadinessIssue(GenerationReadinessArea.contract, '契约'),
      ),
      'review',
    );
    expect(
      locate(RequirementGraph(nodes: [node('a')]), issue: issue).requirementId,
      isNull,
    );
  });

  testWidgets('审查按钮原样传issue与diagnostic，追踪条目传完整ID；旧回调仍可用', (tester) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final blueprint = design();
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );
    final d = plan.diagnostics.firstWhere(
      (item) => item.path == 'requirements.nodes.business.state.view.ownerRef',
    );
    final issue = GenerationReadinessIssue(
      GenerationReadinessArea.owner,
      '唯一就绪问题',
      requirementId: 'business.state.view',
      diagnostic: d,
    );
    GenerationReadinessIssue? seenIssue;
    Diagnostic? seenDiagnostic;
    String? seenId;
    String? legacyStep;
    Future<void> show({bool detailed = true}) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CompositionReviewStep(
              step: workflowStepById('review'),
              stepIndex: 4,
              blueprint: blueprint,
              plan: plan,
              readiness: GenerationReadiness(blockers: [issue]),
              onGenerate: () {},
              onGeneratePlanOnly: () {},
              onOpenStep: (value) => legacyStep = value,
              onOpenIssue: detailed ? (value) => seenIssue = value : null,
              onOpenDiagnostic: detailed
                  ? (value) => seenDiagnostic = value
                  : null,
              onOpenRequirement: detailed ? (value) => seenId = value : null,
            ),
          ),
        ),
      ),
    );
    await show();
    Finder action(String text) => find.descendant(
      of: find
          .ancestor(of: find.text(text).first, matching: find.byType(Row))
          .first,
      matching: find.widgetWithText(TextButton, '去处理'),
    );
    await tap(tester, action('唯一就绪问题'));
    expect(identical(seenIssue, issue), isTrue);
    await tap(tester, action(d.explanation));
    expect(identical(seenDiagnostic, d), isTrue);
    final row = find.byKey(
      const ValueKey('user-requirement-trace:business.state.view'),
    );
    await tap(
      tester,
      find.descendant(of: row, matching: find.byType(ExpansionTile)),
    );
    await tap(
      tester,
      find.descendant(
        of: row,
        matching: find.widgetWithText(TextButton, '返回需求页修改此条目'),
      ),
    );
    expect(seenId, 'business.state.view');
    expect(legacyStep, isNull);
    await show(detailed: false);
    await tap(tester, action('唯一就绪问题'));
    expect(legacyStep, 'requirements');
    expect(find.byType(ServiceReviewTracePanel), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
