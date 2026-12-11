import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:prototype_builder_app/composition_review_step.dart';
import 'package:prototype_builder_app/workflow.dart';
import '../../packages/prototype-application/test/support/generation_profile_examples.dart';

const reviewStep = WorkflowStep(
  id: 'review',
  title: '组合审查',
  purpose: '核对运行方案',
  guidance: '核对来源和真实缺口',
  icon: Icons.fact_check_outlined,
  phase: WorkflowPhase.review,
  kind: StepKind.review,
);

CompositionPlan compose(BlueprintDocument blueprint) =>
    const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );
Future<void> pumpReview(
  WidgetTester tester,
  BlueprintDocument blueprint, {
  CompositionPlan? plan,
  GenerationReadiness? reportedReadiness,
  bool generating = false,
  String generationActivity = '正在生成…',
}) async {
  final actual = plan ?? compose(blueprint);
  final readiness =
      reportedReadiness ??
      const GenerationReadinessUseCase().check(
        blueprint: blueprint,
        plan: actual,
      );
  tester.view.physicalSize = const Size(1280, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: CompositionReviewStep(
              step: reviewStep,
              stepIndex: 0,
              plan: actual,
              blueprint: blueprint,
              readiness: readiness,
              onGenerate: () {},
              onGeneratePlanOnly: () {},
              onOpenStep: (_) {},
              generating: generating,
              generationActivity: generationActivity,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class CaptureReviewWriter implements ProjectWriterPort {
  GeneratedProject? project;
  @override
  Future<ProjectWriteReport> write(
    String outputDirectory,
    GeneratedProject project,
  ) async {
    this.project = project;
    return ProjectWriteReport(outputDirectory: outputDirectory);
  }
}

void main() {
  testWidgets('只读来源核对不显示写入且保留同一个生成互斥门', (tester) async {
    await pumpReview(
      tester,
      const BlueprintDocument(
        project: ProjectSpec(id: 'review', name: 'Review'),
      ),
      generating: true,
      generationActivity: '正在核对来源…',
    );
    expect(find.text('正在核对来源…'), findsOneWidget);
    expect(find.text('正在写入…'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('review-generate-project')),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<OutlinedButton>(
            find.byKey(const ValueKey('review-export-plan')),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets(
    'network diagnostic review uses its actual profile and pending-source explanation',
    (tester) async {
      final blueprint = const NetworkProbeRequirementUseCase().apply(
        const BlueprintDocument(
          project: ProjectSpec(id: 'desktop-network', name: 'Desktop network'),
        ),
        ['tcp', 'websocket'],
      );
      final plan = compose(blueprint);
      final before = jsonEncode(plan.toJson());
      expect(plan.gaps, isNotEmpty);
      expect(
        const GenerationReadinessUseCase()
            .check(blueprint: blueprint, plan: plan)
            .ready,
        isTrue,
      );
      await pumpReview(tester, blueprint, plan: plan);
      expect(find.text('本机网络诊断'), findsOneWidget);
      expect(
        find.text(
          '先选择 zeroServer 源码目录，再选择工程输出目录。'
          '${generationProfileDetails(networkProbeProfileId)!.description}',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Instance of'), findsNothing);
      expect(find.textContaining('生成方案：本机网络诊断'), findsWidgets);
      expect(find.textContaining('已支持，待选择源码绑定/核验'), findsWidgets);
      expect(find.textContaining('还没有实现提供方'), findsNothing);
      expect(find.textContaining('当前生成方案不包含'), findsNothing);
      expect(find.text('双玩家房间'), findsNothing);
      expect(jsonEncode(plan.toJson()), before);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unknown profile has no room fallback or supported-generation claim',
    (tester) async {
      await pumpReview(
        tester,
        const BlueprintDocument(
          project: ProjectSpec(id: 'unknown-profile', name: 'Unknown profile'),
        ),
        reportedReadiness: const GenerationReadiness(
          profileId: 'future-unregistered-profile',
        ),
      );
      expect(find.text('双玩家房间'), findsNothing);
      expect(find.text('可以生成运行工程'), findsNothing);
      expect(find.textContaining('运行方案已支持'), findsNothing);
      expect(find.textContaining('不能据此认定已支持或已验收'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'declared source review says pending current verification and does not promise acceptance',
    (tester) async {
      final plain = const NetworkProbeRequirementUseCase().apply(
        const BlueprintDocument(
          project: ProjectSpec(id: 'declared-source', name: 'Declared source'),
        ),
        ['tcp'],
      );
      final blueprint = const RepositoryImplementationBinding().bind(
        plain,
        ArtifactSource(
          kind: SourceKind.local,
          id: 'repository.working-tree',
          version: '0.1.2-SNAPSHOT',
          digest: '0' * 64,
          license: 'MIT',
          relativeRoot: 'vendor',
          metadata: const {'manifest': 'reports/repository-source.json'},
        ),
      );
      await pumpReview(tester, blueprint);
      expect(find.textContaining('已声明绑定，待本次核验'), findsWidgets);
      expect(find.textContaining('本次生成仍会核对'), findsWidgets);
      expect(find.textContaining('核验通过'), findsNothing);
      expect(find.textContaining('当前业务契约都已绑定 provider。'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'real custom gap retains its reason instead of being hidden by supported-profile source hint',
    (tester) async {
      final blueprint = const NetworkMemoryDataRequirementUseCase().apply(
        const BlueprintDocument(
          project: ProjectSpec(id: 'real-gap', name: 'Real gap'),
        ),
        ['tcp'],
      );
      final original = compose(blueprint);
      final gap = original.gaps.single;
      final custom = GapTask(
        id: gap.id,
        contractRef: gap.contractRef,
        title: gap.title,
        prerequisites: gap.prerequisites,
        reason: '真实缺陷：继续开发入口尚有必需行为未完成',
      );
      final plan = CompositionPlan(
        contracts: original.contracts,
        gaps: [custom],
      );
      await pumpReview(tester, blueprint, plan: plan);
      expect(find.textContaining(custom.reason), findsWidgets);
      expect(find.textContaining('待完成实现或绑定'), findsWidgets);
      expect(plan.gaps.single, same(custom));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'blocked plan keeps its diagnostic and does not claim supported source stage',
    (tester) async {
      const blueprint = BlueprintDocument(
        project: ProjectSpec(id: 'blocked', name: 'Blocked'),
        requirements: RequirementGraph(
          nodes: [
            RequirementNode(
              id: 'user.custom',
              description: '自定义未接入业务',
              decision: DecisionState.pending,
            ),
          ],
        ),
      );
      final plan = compose(blueprint);
      final before = jsonEncode(plan.toJson());
      await pumpReview(tester, blueprint, plan: plan);
      expect(find.text('还不能生成运行工程'), findsOneWidget);
      expect(find.textContaining('已支持，待选择源码绑定/核验'), findsNothing);
      expect(find.textContaining('当前目录尚未绑定对应的实现'), findsWidgets);
      expect(jsonEncode(plan.toJson()), before);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'data HTTP review names actual provider and selected authenticated HTTP boundary',
    (tester) async {
      final blueprint = reviewDataExample('mongo', http: true);
      await pumpReview(tester, blueprint);
      expect(find.text('MongoDB文档'), findsOneWidget);
      expect(find.textContaining('已选择服务身份HTTP API'), findsWidgets);
      expect(find.text('双玩家房间'), findsNothing);
      expect(find.textContaining('还没有实现提供方'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  final examples = runtimeProfileReviewExamples();
  for (final item in <String, String>{
    ownerStateStaticProfileId: '静态有主资源',
    ownerStateNacosProfileId: 'Nacos有主资源',
    walletLedgerProfileId: 'Mongo货币账本',
    walletOutboxDeliveryProfileId: '钱包Outbox投递',
    accountRoomProfileId: '账号登录与房间',
    rpcQueryProfileId: 'Kafka只读RPC',
    configCsvProfileId: 'CSV启动配置',
  }.entries) {
    testWidgets('review label names exact promised profile ${item.key}', (
      tester,
    ) async {
      await pumpReview(tester, examples[item.key]!);
      expect(find.text(item.value), findsOneWidget);
      expect(find.text('双玩家房间'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  // 每项实际经过RepositoryGenerationService的注册/来源/renderer链；不做Java构建或运行声明。
  for (final item in examples.entries) {
    test(
      'registered repository profile and shared readiness/display agree: ${item.key}',
      () async {
        final writer = CaptureReviewWriter();
        await RepositoryGenerationService(writer: writer).generate(
          repositoryRoot: Directory('../../..').absolute.path,
          outputDirectory:
              '${Directory.systemTemp.path}/zero-review-${item.key}',
          blueprint: item.value,
          catalog: builtInCatalog(),
        );
        final generated = writer.project!;
        expect(generated.profileId, item.key);
        final review = const GenerationReviewExplanationUseCase().explain(
          blueprint: item.value,
          plan: compose(item.value),
          readiness: const GenerationReadinessUseCase().check(
            blueprint: item.value,
            plan: compose(item.value),
          ),
        );
        expect(generationProfileDetails(generated.profileId), isNotNull);
        expect(
          review.profileLabel,
          generationProfileDetails(generated.profileId)!.label,
        );
        if (item.key != roomLifecycleProfileId) {
          expect(review.profileLabel, isNot('双玩家房间'));
        }
      },
    );
  }
}
