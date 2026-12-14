import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'workflow.dart';
import 'blueprint_editing.dart';
import 'terminology.dart';

enum WorkbenchStepState { optional, todo, started, blocked }

class StepProgress {
  final WorkbenchStepState state;
  final String label;

  const StepProgress(this.state, this.label);
}

class StepSelectionStats {
  final Set<String> optionIds;
  final Set<String> selectedOptionIds;
  final int selectionCount;

  const StepSelectionStats({
    required this.optionIds,
    required this.selectedOptionIds,
    required this.selectionCount,
  });

  bool get isEmpty => selectedOptionIds.isEmpty;
}

StepSelectionStats stepSelectionStats({
  required WorkflowStep step,
  required CatalogSnapshot catalog,
  required BlueprintDocument blueprint,
}) {
  final optionIds = <String>{
    for (final category in catalog.categories)
      if (step.topicNumbers.contains(category.number)) ...category.optionIds,
  };
  final selections = blueprint.selections
      .where((selection) => optionIds.contains(selection.optionId))
      .toList(growable: false);
  return StepSelectionStats(
    optionIds: optionIds,
    selectedOptionIds: selections.map((item) => item.optionId).toSet(),
    selectionCount: selections.length,
  );
}

StepProgress stepProgress({
  required WorkflowStep step,
  required BlueprintDocument blueprint,
  required CatalogSnapshot catalog,
  required CompositionPlan plan,
  required GenerationReadiness readiness,
  bool awaitingSource = false,
  ServiceAssemblyPlan? serviceAssembly,
}) {
  final blockingHere = plan.diagnostics.where((diagnostic) {
    if (!diagnostic.blocking) return false;
    final target = stepIdForDiagnosticPath(diagnostic.path);
    if (target == null) return false;
    return step.detailIds.isEmpty
        ? target == step.id
        : workflowStepIndex(target) == workflowStepIndex(step.id);
  }).length;
  if (blockingHere > 0 && step.kind != StepKind.review) {
    return StepProgress(WorkbenchStepState.blocked, '$blockingHere 项待修正');
  }
  switch (step.kind) {
    case StepKind.requirements:
      final count = blueprint.requirements.nodes.length;
      final confirmed = blueprint.requirements.nodes
          .where((node) => node.decision == DecisionState.confirmed)
          .length;
      try {
        if (RuntimeBoundary.read(blueprint.extensions) != null) {
          return StepProgress(
            WorkbenchStepState.started,
            count == 0 ? '已设置运行边界' : '运行边界已设置 · $confirmed/$count 已确认',
          );
        }
      } on FormatException {
        return const StepProgress(WorkbenchStepState.blocked, '运行边界待修正');
      }
      if (count == 0) return const StepProgress(WorkbenchStepState.todo, '待编写');
      return StepProgress(WorkbenchStepState.started, '$confirmed/$count 已确认');
    case StepKind.reference:
      final suggestions = blueprint.extensions['scenarioSuggestions'];
      final count = suggestions is List ? suggestions.length : 0;
      return StepProgress(
        WorkbenchStepState.optional,
        count == 0 ? '可选' : '$count 条参考',
      );
    case StepKind.catalog:
      if (ServiceAssemblyPlan.applies(blueprint)) {
        final serviceProgress = _serviceStepProgress(
          step,
          serviceAssembly ?? ServiceAssemblyPlan.resolve(blueprint),
        );
        if (serviceProgress != null) return serviceProgress;
      }
      final stats = stepSelectionStats(
        step: step,
        catalog: catalog,
        blueprint: blueprint,
      );
      final collections = {
        ...step.collections.map((spec) => spec.collection),
        for (final id in step.detailIds)
          ...?workflowDetailOrNull(
            id,
          )?.collections.map((spec) => spec.collection),
      };
      final objects = collections.fold<int>(
        0,
        (count, collection) =>
            count +
            BlueprintEditing.objects(blueprint.architecture, collection).length,
      );
      final configCount = step.id == 'configuration'
          ? blueprint.configuration.length
          : 0;
      final sourceCount = step.id == 'build' || step.detailIds.contains('build')
          ? blueprint.artifacts.length + blueprint.repositories.length
          : 0;
      if (stats.isEmpty &&
          objects == 0 &&
          configCount == 0 &&
          sourceCount == 0) {
        return const StepProgress(WorkbenchStepState.todo, '未涉及');
      }
      return StepProgress(
        WorkbenchStepState.started,
        [
          if (!stats.isEmpty) '${stats.selectedOptionIds.length} 项已选',
          if (objects > 0) '$objects 个对象',
          if (configCount > 0) '$configCount 项配置',
          if (sourceCount > 0) '$sourceCount 个来源',
        ].join(' · '),
      );
    case StepKind.review:
      if (awaitingSource) return const StepProgress(WorkbenchStepState.todo, '待来源审查');
      if (readiness.ready && !plan.blocking) {
        return const StepProgress(WorkbenchStepState.started, '可生成');
      }
      final blockers = readiness.blockers.length;
      return StepProgress(
        WorkbenchStepState.blocked,
        blockers == 0 ? '有待处理诊断' : '缺 $blockers 项',
      );
  }
}

/// 展示已由共享装配/参数解析器推导的内容；不会把无覆盖误写为没有配置。
StepProgress? _serviceStepProgress(
  WorkflowStep step,
  ServiceAssemblyPlan assembly,
) {
  if (step.id == 'configuration') {
    final values = assembly.configurations.values
        .expand((value) => value.values.values)
        .toList();
    if (values.isEmpty) {
      if (assembly.services.isNotEmpty && assembly.valid) {
        return const StepProgress(WorkbenchStepState.started, '无附加运行参数');
      }
      return const StepProgress(WorkbenchStepState.todo, '选择能力后审查参数');
    }
    final defaults = values
        .where((value) => value.source == 'catalog.default')
        .length;
    return StepProgress(
      WorkbenchStepState.started,
      defaults == values.length
          ? '$defaults 项默认值可审查'
          : '${values.length} 项有效参数 · ${values.length - defaults} 项已覆盖',
    );
  }
  if (step.id == 'capabilities') {
    final features = assembly.services.fold<int>(
      0,
      (count, service) => count + service.features.length,
    );
    final endpoints = assembly.endpoints.values.fold<int>(
      0,
      (count, value) => count + value.length,
    );
    if (features == 0) {
      if (assembly.services.isNotEmpty) {
        return StepProgress(
          WorkbenchStepState.started,
          '自定义业务${endpoints == 0 ? '' : ' · $endpoints 个接入'}',
        );
      }
      return const StepProgress(WorkbenchStepState.todo, '待分配能力');
    }
    return StepProgress(
      WorkbenchStepState.started,
      '$features 项职责${endpoints == 0 ? '' : ' · $endpoints 个接入'}',
    );
  }
  if (step.id == 'roles' && assembly.services.isNotEmpty) {
    return StepProgress(
      WorkbenchStepState.started,
      '${assembly.services.length} 个服务${assembly.dataDomains.isEmpty ? '' : ' · ${assembly.dataDomains.length} 个数据域'}',
    );
  }
  return null;
}
