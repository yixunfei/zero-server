import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';
import '../lib/src/provider_binding_gap.dart';
import 'support/generation_profile_examples.dart';

CompositionPlan compose(BlueprintDocument blueprint) =>
    const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
GenerationReviewExplanation explain(
        BlueprintDocument blueprint, CompositionPlan plan,
        {GenerationReadiness? readiness}) =>
    const GenerationReviewExplanationUseCase().explain(
        blueprint: blueprint,
        plan: plan,
        readiness: readiness ??
            const GenerationReadinessUseCase()
                .check(blueprint: blueprint, plan: plan));

void main() {
  test(
      'all current public profile examples have matching exact readiness and display metadata',
      () {
    final examples = runtimeProfileReviewExamples();
    expect(examples.length, 36);
    final profiles = <String>{};
    for (final item in examples.entries) {
      final plan = compose(item.value);
      final readiness = const GenerationReadinessUseCase()
          .check(blueprint: item.value, plan: plan);
      expect(readiness.ready, isTrue, reason: item.key);
      expect(readiness.profileId, item.key);
      profiles.add(readiness.profileId!);
      final review = explain(item.value, plan, readiness: readiness);
      expect(review.profile, isNotNull, reason: item.key);
      expect(review.profileLabel, isNotEmpty);
      if (item.key != roomLifecycleProfileId) {
        expect(review.profileLabel, isNot('双玩家房间'));
        expect(review.profileDescription, isNot(startsWith('生成方案：双玩家房间。')));
      }
    }
    expect(
        describedGenerationProfileIds, {...profiles, serviceAssemblyProfileId});
    expect(generationProfileDetails('future-unregistered-profile'), isNull);
    expect(generationProfileDetails(planOnlyProfileId), isNull);
  });

  test('任意本地职责的共享装配说明区分待选来源与真实缺口', () {
    const editing = ServiceDesignEditing();
    var blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'local-custom', name: '本地自定义'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson()
      },
    );
    blueprint = editing.save(
        blueprint,
        ServiceDesign(
          role: const BlueprintObject(
              id: 'my.inventory',
              kind: 'role',
              name: '我的道具模块',
              scope: ScopeKind.role),
          location: ServiceRuntimeLocation.local,
          features: [OnlineCapability.userData, OnlineCapability.statePush],
        ));
    blueprint = editing.addDefaultDataDomain(blueprint, 'my.inventory');
    final plan = compose(blueprint);
    final before = jsonEncode(plan.toJson());
    final review = explain(blueprint, plan);
    expect(review.profileLabel, '按服务职责装配');
    expect(review.readinessLabel, '可生成');
    expect(review.sourceLabel, '已支持，待选择源码绑定/核验');
    expect(plan.gaps, hasLength(2));
    expect(review.hasImplementationGaps, isFalse);
    expect(
        review.gaps.every((g) =>
            g.explanation.stage == GenerationImplementationStage.sourcePending),
        isTrue);
    final old = plan.gaps.first;
    final actual = GapTask(
        id: old.id,
        contractRef: old.contractRef,
        title: old.title,
        prerequisites: old.prerequisites,
        reason: '用户规则尚未实现');
    final withActual =
        CompositionPlan(contracts: plan.contracts, gaps: [actual]);
    expect(explain(blueprint, withActual).forGap(actual).stage,
        GenerationImplementationStage.gap);
    expect(jsonEncode(plan.toJson()), before);
  });

  test(
      'ready unbound network plan explains source stage without mutating canonical gap JSON',
      () {
    final blueprint = const NetworkProbeRequirementUseCase().apply(
        const BlueprintDocument(
            project: ProjectSpec(id: 'review', name: 'Review')),
        ['tcp', 'websocket']);
    final plan = compose(blueprint);
    final before = jsonEncode(plan.toJson());
    final readiness = const GenerationReadinessUseCase()
        .check(blueprint: blueprint, plan: plan);
    expect(readiness.ready, isTrue);
    expect(plan.gaps, isNotEmpty);
    final review = explain(blueprint, plan, readiness: readiness);
    expect(review.profileLabel, '本机网络诊断');
    expect(review.sourceLabel, '已支持，待选择源码绑定/核验');
    for (final gap in plan.gaps) {
      expect(review.forGap(gap).stage,
          GenerationImplementationStage.sourcePending);
      expect(review.forGap(gap).detail, contains('当前设计未保存来源绑定'));
      expect(review.forGap(gap).detail, contains('为输出工程绑定并核对摘要'));
      final contract =
          plan.contracts.singleWhere((c) => c.id == gap.contractRef);
      expect(unboundProviderGapFor(contract).toJson(), gap.toJson());
    }
    expect(jsonEncode(plan.toJson()), before);
  });

  test(
      'declared repository source and bindings remain pending this invocation verification',
      () {
    final blueprint = const NetworkProbeRequirementUseCase().apply(
        const BlueprintDocument(
            project: ProjectSpec(id: 'bound', name: 'Bound')),
        ['tcp']);
    final bound = const RepositoryImplementationBinding().bind(
        blueprint,
        ArtifactSource(
            kind: SourceKind.local,
            id: 'repository.working-tree',
            version: '0.1.2-SNAPSHOT',
            digest: '0' * 64,
            license: 'MIT',
            relativeRoot: 'vendor',
            metadata: const {'manifest': 'reports/repository-source.json'}));
    final plan = compose(bound);
    final review = explain(bound, plan);
    expect(
        const GenerationReadinessUseCase()
            .check(blueprint: bound, plan: plan)
            .ready,
        isTrue);
    expect(plan.gaps, isEmpty);
    expect(review.sourceLabel, '已声明绑定，待本次核验');
    expect(review.sourceDetail, contains('本次生成仍会核对'));
    expect(
        review.requirements.values.every((item) =>
            item.stage ==
            GenerationImplementationStage.declaredPendingVerification),
        isTrue);
    expect(review.sourceDetail, isNot(contains('核验通过')));
  });

  test(
      'custom gap reason is not relabelled even when its structural IDs match a ready plan',
      () {
    final blueprint = const NetworkMemoryDataRequirementUseCase().apply(
        const BlueprintDocument(
            project: ProjectSpec(id: 'custom-gap', name: 'Custom')),
        ['tcp']);
    final plan = compose(blueprint);
    final original = plan.gaps.single;
    final actual = GapTask(
        id: original.id,
        contractRef: original.contractRef,
        title: original.title,
        prerequisites: original.prerequisites,
        reason: '真实缺陷：用户扩展尚缺必需行为');
    final changed = CompositionPlan(contracts: plan.contracts, gaps: [actual]);
    final review = explain(blueprint, changed);
    expect(review.forGap(actual).stage, GenerationImplementationStage.gap);
    expect(review.forGap(actual).detail, actual.reason);
    expect(review.requirements.values.single.stage,
        GenerationImplementationStage.gap);
    expect(review.hasImplementationGaps, isTrue);
  });

  test(
      'blocked and plan-only designs retain gaps and diagnostics without source-supported claim',
      () {
    const blueprint = BlueprintDocument(
        project: ProjectSpec(id: 'custom', name: 'Custom'),
        requirements: RequirementGraph(nodes: [
          RequirementNode(
              id: 'custom.feature',
              description: '自定义尚未实现能力',
              decision: DecisionState.pending)
        ]));
    final plan = compose(blueprint);
    final before = jsonEncode(plan.toJson());
    final review = explain(blueprint, plan);
    expect(review.sourceLabel, '运行条件待确认');
    expect(
        review.gaps.map((row) => row.gap).toList(), unorderedEquals(plan.gaps));
    expect(
        review.gaps.every((row) =>
            row.explanation.stage == GenerationImplementationStage.gap),
        isTrue);
    expect(jsonEncode(plan.toJson()), before);
    final unknown = explain(
        const BlueprintDocument(
            project: ProjectSpec(id: 'unknown', name: 'Unknown')),
        const CompositionPlan(),
        readiness: const GenerationReadiness(profileId: 'future-profile'));
    expect(unknown.profileLabel, '运行方案待核对');
    expect(unknown.readinessTitle, '运行方案待核对');
    expect(unknown.readinessLabel, '待核对');
    expect(unknown.sourceLabel, '运行条件待确认');
    expect(unknown.profileDescription, contains('不能据此认定已支持或已验收'));
  });

  test(
      'provider and HTTP descriptions follow actual shared data domain resolution',
      () {
    for (final provider in ['json', 'postgresql', 'mongo', 'redis']) {
      final plain = reviewDataExample(provider, http: false);
      final http = reviewDataExample(provider, http: true);
      final plainReview = explain(plain, compose(plain));
      final httpReview = explain(http, compose(http));
      expect(plainReview.profileLabel, httpReview.profileLabel);
      expect(
          plainReview.profileDescription, isNot(contains('已选择服务身份HTTP API')));
      expect(httpReview.profileDescription, contains('已选择服务身份HTTP API'));
      expect(httpReview.profileDescription, contains('外部身份文件'));
    }
  });
}
