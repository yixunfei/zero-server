import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/blueprint_editing.dart';
import 'package:prototype_builder_app/step_progress.dart';
import 'package:prototype_builder_app/terminology.dart';
import 'package:prototype_builder_app/workflow.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

void main() {
  test('workflow steps are unique and cover the documented topics', () {
    expect(workflowSteps, hasLength(5));
    expect(workflowDetails, hasLength(18));
    expect(
      workflowSteps.map((step) => step.id).toSet(),
      hasLength(workflowSteps.length),
    );
    expect(workflowSteps.first.kind, StepKind.requirements);
    expect(workflowSteps.last.kind, StepKind.review);

    final topics = workflowSteps.expand((step) => step.topicNumbers).toSet();
    for (var index = 1; index <= 21; index++) {
      expect(
        topics,
        contains(index.toString().padLeft(2, '0')),
        reason: '主题 $index 必须有可达页面',
      );
    }
    expect(topics, isNot(contains('22')));
    expect(topicToStepIds()['21'], ['roles']);
    expect(topicToStepIds()['18'], ['configuration']);
    expect(stepIdForTopic('13'), 'business');
    expect(workflowStepIndex('review'), 4);
    expect(workflowStepOrNull('missing'), isNull);
    for (final detail in workflowDetails) {
      expect(
        workflowStepIndex(detail.id),
        inInclusiveRange(0, 4),
        reason: detail.id,
      );
      expect(workflowDetailOrNull(detail.id), same(detail));
    }
    expect(
      workflowStepIndex('communication'),
      workflowStepIndex('capabilities'),
    );
    expect(workflowStepIndex('deployment'), workflowStepIndex('roles'));
    expect(workflowStepIndex('build'), workflowStepIndex('configuration'));
    final assigned = workflowSteps.expand((step) => step.detailIds).toList();
    expect(assigned.toSet(), hasLength(assigned.length), reason: '每个详情只有一个主阶段');
  });

  test('workflow selections keep catalog order instead of sorting labels', () {
    final catalog = builtInCatalog();
    final step = catalog.option('AUTH.STEP')!;
    expect(step.candidateKind, CatalogCandidateKind.workflow);

    final ordered = BlueprintEditing.orderedSelectionValues(step, {
      '接入票据',
      '凭据验证',
      '选角',
    });
    expect(ordered, ['凭据验证', '选角', '接入票据']);

    final implementation = catalog.option('NET.TRANSPORT')!;
    final sorted = BlueprintEditing.orderedSelectionValues(implementation, {
      'TCP',
      'HTTP/1.1',
      'WebSocket',
    });
    expect(sorted, ['HTTP/1.1', 'TCP', 'WebSocket']);
  });

  test('every diagnostic path maps to a declared workflow step', () {
    const paths = [
      'requirements.nodes.x',
      'architecture.regions.x',
      'architecture.roles.x',
      'architecture.deployments.x',
      'architecture.instanceGroups.x',
      'architecture.environments.x',
      'architecture.links.x',
      'architecture.endpoints.x',
      'architecture.protocols.x',
      'architecture.configSets.x',
      'architecture.dataDomains.x',
      'architecture.executionDomains.x',
      'architecture.pools.x',
      'architecture.tasks.x',
      'architecture.integrations.x',
      'configuration.values.x',
      'selections.x',
      'artifacts.x',
      'repositories.x',
      'bindings.x',
      'resources.x',
      'dependencies.x',
      'lifecycle.x',
    ];
    for (final path in paths) {
      final stepId = stepIdForDiagnosticPath(path);
      expect(stepId, isNotNull, reason: path);
      expect(workflowStepOrNull(stepId!), isNotNull, reason: path);
      expect(workflowStepIndex(stepId), inInclusiveRange(0, 4), reason: path);
    }
  });

  test('terminology covers every domain enum value', () {
    for (final value in SelectionRelation.values) {
      expect(relationLabel(value), isNotEmpty);
      expect(relationHint(value), isNotEmpty);
    }
    for (final value in ScopeKind.values) {
      expect(scopeLabel(value), isNotEmpty);
      expect(scopeObjectLabel(value), isNotEmpty);
      expect(workflowStepOrNull(stepIdForScope(value)), isNotNull);
    }
    for (final value in DecisionState.values) {
      expect(decisionLabel(value), isNotEmpty);
    }
    for (final value in ToolCapabilityState.values) {
      expect(toolCapabilityLabel(value), isNotEmpty);
    }
    for (final value in ImplementationState.values) {
      expect(implementationLabel(value), isNotEmpty);
    }
    for (final value in VerificationState.values) {
      expect(verificationLabel(value), isNotEmpty);
    }
    for (final value in DiagnosticSeverity.values) {
      expect(severityLabel(value), isNotEmpty);
    }
    for (final value in SourceKind.values) {
      expect(sourceKindLabel(value), isNotEmpty);
    }
    for (final value in FileOwner.values) {
      expect(fileOwnerLabel(value), isNotEmpty);
    }
    for (final kind in const [
      'positive',
      'invalid',
      'duplicate',
      'timeout',
      'overload',
      'recovery',
      'unknownResult',
    ]) {
      expect(acceptanceKindLabel(kind), isNotEmpty);
    }
    for (final entry in glossaryEntries.entries) {
      expect(entry.value, isNotEmpty, reason: entry.key);
    }
  });

  test(
    'step progress distinguishes optional reference from untouched work',
    () {
      final catalog = builtInCatalog();
      const blueprint = BlueprintDocument(
        project: ProjectSpec(id: 'progress', name: 'Progress'),
      );
      final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: catalog),
      );
      final readiness = const GenerationReadinessUseCase().check(
        blueprint: blueprint,
        plan: plan,
      );

      final reference = stepProgress(
        step: workflowStepById('reference'),
        blueprint: blueprint,
        catalog: catalog,
        plan: plan,
        readiness: readiness,
      );
      expect(reference.state, WorkbenchStepState.optional);
      expect(reference.label, '可选');

      final identity = stepProgress(
        step: workflowStepById('identity'),
        blueprint: blueprint,
        catalog: catalog,
        plan: plan,
        readiness: readiness,
      );
      expect(identity.state, WorkbenchStepState.todo);
      expect(identity.label, '未涉及');

      final review = stepProgress(
        step: workflowStepById('review'),
        blueprint: blueprint,
        catalog: catalog,
        plan: plan,
        readiness: readiness,
      );
      expect(review.state, WorkbenchStepState.blocked);
      expect(review.label, contains('缺'));
    },
  );

  test('category titles in the catalog are unique and human readable', () {
    final catalog = builtInCatalog();
    final titles = catalog.categories
        .map((category) => category.title)
        .toList();
    expect(titles.toSet(), hasLength(titles.length));
    expect(titles, isNot(contains('topic.01')));
    expect(
      catalog.categories.map((category) => category.number),
      hasLength(22),
    );
  });

  test(
    'stage progress includes modeled objects and locates blocking diagnostics',
    () {
      final catalog = builtInCatalog();
      const blueprint = BlueprintDocument(
        project: ProjectSpec(id: 'progress', name: 'Progress'),
        architecture: ArchitectureBlueprint(
          roles: [
            BlueprintObject(
              id: 'role.data',
              kind: 'role',
              name: '用户数据',
              scope: ScopeKind.role,
            ),
          ],
        ),
      );
      final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: catalog),
      );
      final progress = stepProgress(
        step: workflowStepById('roles'),
        blueprint: blueprint,
        catalog: catalog,
        plan: plan,
        readiness: const GenerationReadiness(),
      );
      expect(progress.state, WorkbenchStepState.started);
      expect(progress.label, '1 个对象');

      const blockedPlan = CompositionPlan(
        diagnostics: [
          Diagnostic(
            code: 'RULE-01',
            severity: DiagnosticSeverity.error,
            path: 'architecture.dataDomains.missing',
            explanation: '数据负责人不存在',
            blocking: true,
          ),
        ],
      );
      final blocked = stepProgress(
        step: workflowStepById('roles'),
        blueprint: blueprint,
        catalog: catalog,
        plan: blockedPlan,
        readiness: const GenerationReadiness(),
      );
      expect(blocked.state, WorkbenchStepState.blocked);
      expect(blocked.label, '1 项待修正');
    },
  );
}
