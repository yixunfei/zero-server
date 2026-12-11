import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/composition_review_step.dart';
import 'package:prototype_builder_app/architecture_overview.dart';
import 'package:prototype_builder_app/configuration_editor_step.dart';
import 'package:prototype_builder_app/quick_start_panel.dart';
import 'package:prototype_builder_app/workflow.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 检查实际渲染的包内动态文案，避免只扫描 app/lib 而漏掉目录与诊断。
void _expectNaturalCopy(WidgetTester tester) {
  final discouraged = RegExp('配方|票据|证明|兑换|能力|家庭组织关联|频道');
  final texts = tester
      .widgetList<Text>(find.byType(Text))
      .map((widget) => widget.data ?? widget.textSpan?.toPlainText() ?? '');
  expect(texts.where(discouraged.hasMatch), isEmpty);
}

/// 提供足够宽的滚动容器，同时让全部选中项进入真实组件树。
Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1440, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'overview uses display labels while retaining stable selection values',
    (tester) async {
      const blueprint = BlueprintDocument(
        project: ProjectSpec(id: 'overview-copy', name: '概览文案'),
        architecture: ArchitectureBlueprint(
          endpoints: [
            BlueprintObject(
              id: 'endpoint.client',
              kind: 'endpoint',
              name: '客户端接入',
              scope: ScopeKind.endpoint,
            ),
          ],
        ),
        selections: [
          Selection(
            id: 'selection.client-access',
            optionId: 'AUTH.TICKET',
            scope: ScopeKind.endpoint,
            scopeRef: 'endpoint.client',
            relation: SelectionRelation.repeatMulti,
            values: ['一次性接入票据'],
          ),
        ],
      );
      final catalog = builtInCatalog();
      final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: catalog),
      );
      await _pump(
        tester,
        ArchitectureOverviewDialog(
          blueprint: blueprint,
          catalog: catalog,
          plan: plan,
          readiness: const GenerationReadinessUseCase().check(
            blueprint: blueprint,
            plan: plan,
          ),
          onOpenStep: (_) {},
          onOpenReview: () {},
        ),
      );
      expect(find.textContaining('一次性接入令牌'), findsOneWidget);
      expect(blueprint.selections.single.values, ['一次性接入票据']);
      _expectNaturalCopy(tester);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('selected business modules render natural dynamic descriptions', (
    tester,
  ) async {
    await _pump(
      tester,
      QuickStartPanel(
        initialRequest: QuickStartRequest(
          archetype: GameArchetype.turnBasedRoom,
          scale: ArchitectureScale.singleRegion,
          capabilities: [for (final item in serviceCapabilities) item.id],
        ),
        onChanged: (_) {},
        onApply: (_) {},
      ),
    );
    expect(find.textContaining('同一聊天会话按顺序写入消息'), findsWidgets);
    expect(find.textContaining('只移除仍在排队的请求'), findsWidgets);
    _expectNaturalCopy(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('configuration dictionary shows account verification guidance', (
    tester,
  ) async {
    await _pump(
      tester,
      ConfigurationEditor(
        values: const [],
        dictionary: builtInCatalog().configurationFields,
        onChanged: (_) {},
      ),
    );
    await tester.tap(find.text('浏览字段目录'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      'auth.accounts.linkPolicyRef',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('auth.accounts.linkPolicyRef').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('明确账号归属核验、绑定冲突、解绑和资产合并'), findsOneWidget);
    _expectNaturalCopy(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('review renders generation blockers and diagnostics naturally', (
    tester,
  ) async {
    const blueprint = BlueprintDocument(
      project: ProjectSpec(id: 'copy', name: '文案检查'),
      requirements: RequirementGraph(
        nodes: [RequirementNode(id: 'ranking', description: '玩家跨区排行榜')],
      ),
      selections: [
        Selection(
          id: 'selection.client-copy',
          optionId: 'AUTH.TICKET',
          relation: SelectionRelation.repeatMulti,
          scope: ScopeKind.endpoint,
          scopeRef: 'endpoint.client',
          values: ['一次性接入票据'],
        ),
      ],
    );
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );
    final readiness = const GenerationReadinessUseCase().check(
      blueprint: blueprint,
      plan: plan,
    );
    await _pump(
      tester,
      CompositionReviewStep(
        step: workflowSteps.firstWhere((step) => step.id == 'review'),
        stepIndex: 0,
        plan: plan,
        blueprint: blueprint,
        readiness: readiness,
        onGenerate: () {},
        onGeneratePlanOnly: () {},
        onOpenStep: (_) {},
      ),
    );
    expect(find.textContaining('尚未关联具体业务功能'), findsWidgets);
    await tester.ensureVisible(find.text('技术附录'));
    await tester.tap(find.text('技术附录'));
    await tester.pumpAndSettle();
    expect(find.textContaining('一次性接入令牌'), findsOneWidget);
    _expectNaturalCopy(tester);
    expect(tester.takeException(), isNull);
  });
}
