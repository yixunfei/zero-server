import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'generation_outcome.dart';
import 'shared_widgets.dart';
import 'service_review_trace.dart';
import 'service_delivery_panel.dart';
import 'terminology.dart';
import 'workflow.dart';
import 'requirement_issue_navigation.dart';
import 'workbench_appearance.dart';

/// 组合审查：先回答“还缺什么”，再回答“能生成什么”。
class CompositionReviewStep extends StatelessWidget {
  final WorkflowStep step;
  final int stepIndex;
  final CompositionPlan plan;
  final BlueprintDocument blueprint;
  final GenerationReadiness readiness;
  final VoidCallback onGenerate;
  final ({GenerationDirectories directories, VoidCallback generate})?
  repeatGeneration;
  final VoidCallback onGeneratePlanOnly;
  final VoidCallback? onReviewSource;
  final VoidCallback? onConfigureDeployment;
  final ServiceLaunchGuide? guide;
  final GenerationOutcome? outcome;
  final bool sourceReviewRequired;
  final bool sourceReviewOutdated;
  final bool sourceReviewed;
  final ValueChanged<String> onOpenStep;
  final ValueChanged<GenerationReadinessIssue>? onOpenIssue;
  final ValueChanged<Diagnostic>? onOpenDiagnostic;
  final ValueChanged<String>? onOpenRequirement;
  final bool generating;
  final String generationActivity;

  const CompositionReviewStep({
    super.key,
    required this.step,
    required this.stepIndex,
    required this.plan,
    required this.blueprint,
    required this.readiness,
    required this.onGenerate,
    this.repeatGeneration,
    required this.onGeneratePlanOnly,
    this.onReviewSource,
    this.onConfigureDeployment,
    this.guide,
    this.outcome,
    this.sourceReviewRequired = false,
    this.sourceReviewOutdated = false,
    this.sourceReviewed = false,
    required this.onOpenStep,
    this.onOpenIssue,
    this.onOpenDiagnostic,
    this.onOpenRequirement,
    this.generating = false,
    this.generationActivity = '正在生成…',
  });

  @override
  Widget build(BuildContext context) {
    final review = const GenerationReviewExplanationUseCase().explain(
      blueprint: blueprint,
      plan: plan,
      readiness: readiness,
    );
    final serviceTrace = ServiceReviewTraceData.fromBlueprint(
      blueprint,
      plan,
      review,
      assemblyPlan: guide?.plan,
    );
    final nextActions = _nextActions(context, review, serviceTrace);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StepIntro(step: step, stepIndex: stepIndex),
        const SizedBox(height: 24),
        _metrics(review),
        const SizedBox(height: 22),
        _readinessPanel(context, review),
        if (nextActions != null) ...[const SizedBox(height: 24), nextActions],
        if (onConfigureDeployment != null) ...[
          const SizedBox(height: 16),
          OutlinedButton.icon(key: const ValueKey('review-container-deployment'),
            onPressed: generating ? null : onConfigureDeployment,
            icon: const Icon(Icons.view_in_ar), label: const Text('配置容器产物')),
        ],
        const SizedBox(height: 24),
        _requirementTrace(context, review, serviceTrace),
        const SizedBox(height: 24),
        _gapSection(context, review, serviceTrace),
        const SizedBox(height: 24),
        _filePreview(context),
        const SizedBox(height: 24),
        _technicalAppendix(context),
      ],
    );
  }

  Widget _metrics(GenerationReviewExplanation review) => Row(
    children: [
      ReviewMetric(
        title: ServiceAssemblyPlan.applies(blueprint) ? '运行边界' : '需求',
        value: ServiceAssemblyPlan.applies(blueprint)
            ? (_runtimeBoundary == null ? '待修正' : '已记录')
            : '${blueprint.requirements.nodes.length}',
        icon: Icons.alt_route,
      ),
      ReviewMetric(
        title: ServiceAssemblyPlan.applies(blueprint) ? '服务职责' : '已选选项',
        value: ServiceAssemblyPlan.applies(blueprint)
            ? '${blueprint.architecture.roles.length}'
            : '${blueprint.selections.length}',
        icon: Icons.checklist_outlined,
      ),
      ReviewMetric(
        title: '阻断项',
        value: '${readiness.blockers.length}',
        icon: Icons.block_outlined,
        warning: readiness.blockers.isNotEmpty,
      ),
      ReviewMetric(
        title: '生成方案',
        value: readiness.ready && sourceReviewRequired
            ? '待来源审查'
            : review.readinessLabel,
        icon: Icons.output_outlined,
        warning: !readiness.ready,
      ),
    ],
  );

  Widget _readinessPanel(
    BuildContext context,
    GenerationReviewExplanation review,
  ) {
    final colors = Theme.of(context).colorScheme;
    final ready = readiness.ready;
    final accent = ready ? colors.primary : context.workbenchWarning;
    final blockers = readiness.blockers;
    final boundary = _runtimeBoundary;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainer,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: accent.withValues(alpha: .45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                ready
                    ? Icons.verified_outlined
                    : Icons.pending_actions_outlined,
                color: accent,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  ready && sourceReviewRequired
                      ? '设计已准入，待核对实现来源'
                      : review.readinessTitle,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (ready) StatusPill(text: review.profileLabel, color: accent),
            ],
          ),
          const SizedBox(height: 12),
          if (readiness.blockers.firstOrNull case final blocker?)
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                key: const ValueKey('review-locate-next-issue'),
                onPressed: generating ? null : () => _openIssue(blocker),
                icon: const Icon(Icons.my_location),
                label: const Text('定位问题'),
              ),
            ),
          if (sourceReviewOutdated) const Text('装配设计已更新，请重新审查实现来源。'),
          if (guide case final launch?)
            Material(
              color: Colors.transparent,
              child: ExpansionTile(
                key: const ValueKey('review-launch-guide'),
                title: Text('首次验证与启动 · ${launch.materials.length} 项外部材料'),
                children: [SelectableText(launch.summary)],
              ),
            ),
          if (guide case final launch?)
            ServiceDeliveryPanel(assembly: launch.plan, blueprint: blueprint, outcome: outcome,
                reviewed: sourceReviewed),
          _generationActions(),
          if ((ServiceAssemblyPlan.applies(blueprint) ||
                  (readiness.profileId == roomLifecycleProfileId &&
                      blueprint.artifacts.isNotEmpty)) &&
              onReviewSource != null) ...[
            const SizedBox(height: 8),
            (sourceReviewRequired && ready
                ? FilledButton.icon
                : OutlinedButton.icon)(
              key: const ValueKey('review-service-source'),
              onPressed: generating ? null : onReviewSource,
              icon: const Icon(Icons.fact_check_outlined),
              label: Text(blueprint.artifacts.isEmpty ? '审查实现来源' : '重新审查实现来源'),
            ),
            Text(
              '职责或源码变化后，可选择源码并核对绑定差异；应用前保留原记录。',
              style: TextStyle(
                color: context.workbenchColors.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            '计划资料包仅含审阅材料，不包含可运行的 Java 服务端源码。',
            style: TextStyle(
              color: context.workbenchColors.onSurfaceVariant,
              fontSize: 11,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            ready
                ? '先选择 zeroServer 源码目录，再选择工程输出目录。${review.profileDescription}'
                : '需求、方案和生成条件需要先对齐。下面是具体的缺口，处理完即可生成；'
                      '也可以先导出审阅资料包继续讨论。',
            style: TextStyle(
              color: context.workbenchColors.onSurfaceVariant,
              fontSize: 12,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 14),
          _gateRow(
            context,
            icon: Icons.description_outlined,
            title: '需求',
            detail: boundary == null
                ? '${blueprint.requirements.nodes.length} 条需求，'
                      '${blueprint.requirements.nodes.where((node) => node.decision == DecisionState.confirmed).length} 条已确认。'
                : '${boundary.deployment.label}，${boundary.state.label}；'
                      '${boundary.networkRequired ? '需要网络接入' : '仅本地接入'}。'
                      '${boundary.roomRequired || boundary.playersMutuallyVisible ? '保留已有房间或多人可见需求。' : ''}'
                      '${boundary.onlineCapabilities.isEmpty ? '' : '在线需求：${boundary.onlineCapabilities.map((c) => c.label).join('、')}。'}',
            state: boundary != null
                ? '已记录运行边界'
                : blueprint.requirements.nodes.isEmpty
                ? '未编写'
                : '已记录',
            ok: boundary != null || blueprint.requirements.nodes.isNotEmpty,
            stepId: 'requirements',
          ),
          _gateRow(
            context,
            icon: Icons.account_tree_outlined,
            title: '方案',
            detail:
                '${blueprint.selections.length} 项目录选择，'
                '${plan.resolvedConfiguration.length} 个配置字段，'
                '${plan.contracts.length} 条业务契约。',
            state: plan.blocking ? '有阻断诊断' : '无阻断',
            ok: !plan.blocking,
            stepId: null,
          ),
          _gateRow(
            context,
            icon: Icons.build_outlined,
            title: '运行工程',
            detail: ready
                ? review.profileDescription
                : '缺少 ${blockers.length} 项生成条件；功能缺口不会阻止计划资料包导出。',
            state: review.readinessLabel,
            ok: ready && review.profile != null,
            stepId: ready ? null : 'requirements',
          ),
          if (ready)
            _gateRow(
              context,
              icon: Icons.source_outlined,
              title: '来源',
              detail: review.sourceDetail,
              state: review.sourceLabel,
              ok: false,
              stepId: null,
            ),
          if (!ready) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: context.workbenchColors.outlineVariant),
            const SizedBox(height: 12),
            for (final issue in blockers) _blockerRow(context, issue),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: () => onOpenStep('requirements'),
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: const Text('返回需求与运行边界'),
            ),
          ],
        ],
      ),
    );
  }

  RuntimeBoundary? get _runtimeBoundary {
    try {
      return RuntimeBoundary.read(blueprint.extensions);
    } on FormatException {
      return null;
    }
  }

  Color _implementationColor(
    BuildContext context,
    GenerationImplementationStage stage,
  ) => switch (stage) {
    GenerationImplementationStage.gap => context.workbenchWarning,
    GenerationImplementationStage.sourcePending ||
    GenerationImplementationStage.declaredPendingVerification =>
      context.workbenchColors.primary,
    GenerationImplementationStage.unresolved =>
      context.workbenchColors.onSurfaceVariant,
  };

  Widget _gateRow(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String detail,
    required String state,
    required bool ok,
    required String? stepId,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          ok ? Icons.check_circle_outline : Icons.radio_button_unchecked,
          size: 16,
          color: ok
              ? Theme.of(context).colorScheme.primary
              : context.workbenchColors.onSurfaceVariant,
        ),
        const SizedBox(width: 8),
        Icon(icon, size: 14, color: context.workbenchColors.onSurfaceVariant),
        const SizedBox(width: 6),
        SizedBox(
          width: 64,
          child: Text(
            title,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(
          child: Text(
            detail,
            style: TextStyle(
              fontSize: 11,
              color: context.workbenchColors.onSurfaceVariant,
              height: 1.45,
            ),
          ),
        ),
        const SizedBox(width: 8),
        StatusPill(
          text: state,
          color: ok
              ? context.workbenchColors.primary
              : context.workbenchWarning,
        ),
        if (stepId != null) ...[
          const SizedBox(width: 4),
          IconButton(
            tooltip: '前往处理',
            visualDensity: VisualDensity.compact,
            onPressed: () => onOpenStep(stepId),
            icon: const Icon(Icons.arrow_forward, size: 15),
          ),
        ],
      ],
    ),
  );

  Widget _blockerRow(BuildContext context, GenerationReadinessIssue issue) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 14, color: context.workbenchWarning),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              issue.message,
              style: const TextStyle(fontSize: 11, height: 1.45),
            ),
          ),
          TextButton(
            key: ValueKey((
              'review-blocker',
              issue.diagnostic?.path,
              issue.message,
            )),
            onPressed: () => _openIssue(issue),
            child: const Text('去处理'),
          ),
        ],
      ),
    );
  }

  void _openIssue(GenerationReadinessIssue issue) {
    final open = onOpenIssue;
    if (open != null) {
      open(issue);
    } else {
      onOpenStep(reviewIssueStep(issue));
    }
  }

  Widget? _nextActions(
    BuildContext context,
    GenerationReviewExplanation review,
    ServiceReviewTraceData serviceTrace,
  ) {
    final diagnostics = [
      for (final item in plan.diagnostics)
        if (item.blocking) item,
      for (final item in plan.diagnostics)
        if (!item.blocking) item,
    ];
    final rows = <Widget>[
      for (final diagnostic in diagnostics.take(8))
        _diagnosticRow(context, diagnostic),
      for (final row
          in review.gaps
              .where(
                (row) =>
                    row.explanation.stage ==
                        GenerationImplementationStage.gap ||
                    row.explanation.stage ==
                        GenerationImplementationStage.unresolved,
              )
              .take(6))
        _gapRow(context, row.gap, review, serviceTrace),
      if (diagnostics.length > 8)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '另有 ${diagnostics.length - 8} 项诊断；完整内容保留在导出的组合报告中。',
            style: TextStyle(
              color: context.workbenchColors.onSurfaceVariant,
              fontSize: 11,
            ),
          ),
        ),
    ];
    // 来源待绑定已在就绪卡给出操作指引；不再逐能力重复，也不留下空标题。
    if (rows.isEmpty) return null;
    return _Section(
      title: '下一步',
      subtitle: '按影响排序：阻断问题在前，其次是缺口和提示。',
      children: rows,
    );
  }

  Widget _diagnosticRow(BuildContext context, Diagnostic item) {
    final color = item.blocking
        ? context.workbenchColors.error
        : context.workbenchWarning;
    final target = reviewDiagnosticStep(item);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainer,
        borderRadius: BorderRadius.circular(5),
        border: Border(left: BorderSide(color: color, width: 3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusPill(
                      text: severityLabel(item.severity),
                      color: color,
                    ),
                    if (diagnosticTitle(item.code) != item.code)
                      Text(
                        diagnosticTitle(item.code),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  item.explanation,
                  style: const TextStyle(fontSize: 12, height: 1.45),
                ),
                if (item.suggestions.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '建议：${item.suggestions.first}',
                    style: TextStyle(
                      color: context.workbenchColors.onSurfaceVariant,
                      fontSize: 11,
                      height: 1.45,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (target != null)
            TextButton(
              onPressed: () => onOpenDiagnostic != null
                  ? onOpenDiagnostic!(item)
                  : onOpenStep(target),
              child: const Text('去处理'),
            ),
        ],
      ),
    );
  }

  Widget _gapRow(
    BuildContext context,
    GapTask gap,
    GenerationReviewExplanation review,
    ServiceReviewTraceData serviceTrace,
  ) {
    final requirement = _requirementForContract(gap.contractRef);
    final service = serviceTrace.labelForContract(gap.contractRef);
    final explanation = review.forGap(gap);
    final color = _implementationColor(context, explanation.stage);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainer,
        borderRadius: BorderRadius.circular(5),
        border: Border(left: BorderSide(color: color, width: 3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.extension_outlined, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${service ?? requirement?.description ?? '待核对的实现绑定'}：'
                  '${service != null ? serviceSourceLabel(explanation) : explanation.label}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  explanation.detail,
                  style: TextStyle(
                    color: context.workbenchColors.onSurfaceVariant,
                    fontSize: 11,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () =>
                onOpenStep(service == null ? 'requirements' : 'capabilities'),
            child: Text(service == null ? '查看需求' : '查看服务能力'),
          ),
        ],
      ),
    );
  }

  Widget _requirementTrace(
    BuildContext context,
    GenerationReviewExplanation review,
    ServiceReviewTraceData serviceTrace,
  ) {
    final contracts = {
      for (final contract in plan.contracts) contract.requirementRef: contract,
    };
    final ports = {
      for (final port in plan.assembly.ports) port.contractRef: port,
    };
    final gaps = {for (final gap in plan.gaps) gap.contractRef: gap};
    final bindings = {
      for (final binding in plan.bindings) binding.contractRef: binding,
    };
    if (ServiceAssemblyPlan.applies(blueprint)) {
      return _Section(
        title: '需求与实现追踪',
        subtitle: '在线需求来自已记录的运行边界；服务职责、业务契约与来源均读取当前共享装配计划。',
        children: [
          ServiceReviewTracePanel(
            blueprint: blueprint,
            data: serviceTrace,
            onOpenStep: onOpenStep,
            onOpenRequirement: onOpenRequirement,
          ),
        ],
      );
    }
    if (blueprint.requirements.nodes.isEmpty) {
      return _Section(
        title: '需求与实现追踪',
        subtitle: '每条需求最终要落到业务契约、装配位置和实现状态。',
        children: const [
          EmptyState(
            icon: Icons.alt_route_outlined,
            title: '还没有功能需求',
            body: '在“项目与需求”中添加需求后，这里会显示追踪链路。',
          ),
        ],
      );
    }
    return _Section(
      title: '需求与实现追踪',
      subtitle: '需求描述保留在左侧；右侧只说明它当前能走到哪一步。',
      children: [
        for (final requirement in blueprint.requirements.nodes)
          _requirementRow(
            context,
            requirement: requirement,
            review: review,
            contract: contracts[requirement.id],
            port: contracts[requirement.id] == null
                ? null
                : ports[contracts[requirement.id]!.id],
            gap: contracts[requirement.id] == null
                ? null
                : gaps[contracts[requirement.id]!.id],
            binding: contracts[requirement.id] == null
                ? null
                : bindings[contracts[requirement.id]!.id],
          ),
      ],
    );
  }

  Widget _requirementRow(
    BuildContext context, {
    required RequirementNode requirement,
    required GenerationReviewExplanation review,
    required CapabilityContract? contract,
    required AssemblyPort? port,
    required GapTask? gap,
    required ProviderBinding? binding,
  }) {
    final owner = blueprint.architecture.allObjects
        .where((object) => object.id == requirement.ownerRef)
        .firstOrNull;
    final acceptance = blueprint.requirements.acceptanceCases
        .where((item) => item.requirementRef == requirement.id)
        .toList(growable: false);
    final explanation =
        review.requirements[requirement.id] ??
        const GenerationImplementationExplanation(
          GenerationImplementationStage.unresolved,
          '待核对实现绑定',
          '保留需求与契约，先处理生成条件和来源声明。',
        );
    final implementation = explanation.label;
    final color = _implementationColor(context, explanation.stage);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainer,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: context.workbenchColors.outlineVariant),
      ),
      child: Material(
        color: Colors.transparent,
        child: ExpansionTile(
          tilePadding: const EdgeInsets.fromLTRB(14, 4, 12, 4),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 12, 8),
          dense: true,
          title: Text(
            requirement.description,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              height: 1.4,
            ),
          ),
          subtitle: Text(
            '${decisionLabel(requirement.decision)} · '
            '${owner?.name ?? requirement.ownerRef ?? '未指定负责人'} · '
            '验收 ${acceptance.length} 个',
            style: TextStyle(
              fontSize: 11,
              color: context.workbenchColors.onSurfaceVariant,
            ),
          ),
          children: [
            const SizedBox(height: 2),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusPill(text: implementation, color: color),
                if (requirement.attributes['verticalCapabilityRef']
                    case final String capability)
                  StatusPill(
                    text: _capabilityLabel(capability),
                    color: context.workbenchColors.primary,
                  ),
                Text(
                  '验收案例：${acceptance.length} 个',
                  style: TextStyle(
                    fontSize: 11,
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              explanation.detail,
              style: TextStyle(
                fontSize: 11,
                color: context.workbenchColors.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            if (acceptance.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                acceptance.map((item) => '· ${item.title}').join('\n'),
                style: TextStyle(
                  fontSize: 11,
                  color: context.workbenchColors.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ],
            const SizedBox(height: 4),
            Theme(
              data: Theme.of(
                context,
              ).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  '技术标识与契约',
                  style: TextStyle(
                    fontSize: 11,
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
                children: [
                  _keyValue(context, '需求 ID', requirement.id),
                  _keyValue(context, '业务契约', contract?.id ?? '未生成'),
                  _keyValue(context, '装配端口', port?.id ?? '未生成'),
                  if (gap != null) ...[
                    _keyValue(context, '缺口任务', gap.id),
                    _keyValue(context, '原始缺口原因', gap.reason),
                  ],
                  if (binding != null)
                    _keyValue(context, 'provider', binding.providerId),
                  _keyValue(
                    context,
                    '失败行为',
                    contract == null
                        ? '未生成'
                        : contract.failurePolicy.entries
                              .map((entry) => '${entry.key}=${entry.value}')
                              .join('、'),
                  ),
                  _keyValue(
                    context,
                    '资源预算',
                    contract == null || contract.resourceBudget.isEmpty
                        ? '未声明'
                        : contract.resourceBudget.entries
                              .map((entry) => '${entry.key}=${entry.value}')
                              .join('、'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _capabilityLabel(String capability) => switch (capability) {
    roomLifecycleCapabilityId => '双玩家房间生命周期',
    identityAccessCapabilityId => '本地 guest/session',
    _ => capability,
  };

  Widget _keyValue(BuildContext context, String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 88,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10,
              color: context.workbenchColors.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 10,
              fontFamily: 'Consolas',
              height: 1.4,
            ),
          ),
        ),
      ],
    ),
  );

  RequirementNode? _requirementForContract(String contractRef) {
    final contract = plan.contracts
        .where((item) => item.id == contractRef)
        .firstOrNull;
    if (contract == null) return null;
    return blueprint.requirements.nodes
        .where((node) => node.id == contract.requirementRef)
        .firstOrNull;
  }

  String _gapDisplayTitle(
    GenerationReviewedGap row,
    ServiceReviewTraceData serviceTrace,
  ) {
    final service = serviceTrace.labelForContract(row.gap.contractRef);
    final title =
        service ??
        _requirementForContract(row.gap.contractRef)?.description ??
        '待核对的实现绑定';
    return '$title：${service != null ? serviceSourceLabel(row.explanation) : row.explanation.label}';
  }

  Widget _gapSection(
    BuildContext context,
    GenerationReviewExplanation review,
    ServiceReviewTraceData serviceTrace,
  ) => ExpansionTile(
    key: const ValueKey('review-source-details'),
    tilePadding: EdgeInsets.zero,
    expandedCrossAxisAlignment: CrossAxisAlignment.start,
    title: const Text('来源绑定与实现缺口'),
    subtitle: Text(
      '${review.gaps.length} 项完整记录；展开核对来源，契约与验收状态保持不变。',
      style: TextStyle(
        color: context.workbenchColors.onSurfaceVariant,
        fontSize: 11,
      ),
    ),
    children: plan.gaps.isEmpty
        ? [
            EmptyState(
              icon: Icons.info_outline,
              title: '当前计划没有缺口任务',
              body: review.sourceDetail,
            ),
          ]
        : [
            for (final row in review.gaps)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.pending_actions_outlined,
                  size: 17,
                  color: _implementationColor(context, row.explanation.stage),
                ),
                title: Text(
                  _gapDisplayTitle(row, serviceTrace),
                  style: const TextStyle(fontSize: 12),
                ),
                subtitle: Text(
                  row.explanation.detail,
                  style: TextStyle(
                    fontSize: 10,
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
              ),
          ],
  );

  Widget _filePreview(BuildContext context) {
    final files = plan.generation.files;
    final groups = <String, List<FilePlan>>{};
    for (final file in files) {
      final segments = file.path.split('/');
      final key = segments.length > 1 ? segments.first : '根目录';
      groups.putIfAbsent(key, () => []).add(file);
    }
    return _Section(
      title: '计划资料包文件预览',
      subtitle:
          '这里只预览计划资料包，不是运行工程的完整文件清单；文件尚未写入。'
          '运行源码及依赖文件请在生成后通过最近生成结果与输出目录的文件归属报告复核。',
      children: files.isEmpty
          ? const [
              EmptyState(
                icon: Icons.folder_open_outlined,
                title: '还没有文件计划',
                body: '形成计划后，这里会列出资料包准备写入的文件。',
              ),
            ]
          : [
              for (final entry in groups.entries)
                ExpansionTile(
                  key: PageStorageKey<String>('files-${entry.key}'),
                  tilePadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(entry.key, style: const TextStyle(fontSize: 12)),
                  subtitle: Text(
                    '${entry.value.length} 个文件 · '
                    '${entry.value.map((file) => fileOwnerLabel(file.owner)).toSet().join('、')}',
                    style: TextStyle(
                      fontSize: 10,
                      color: context.workbenchColors.onSurfaceVariant,
                    ),
                  ),
                  children: [
                    for (final file in entry.value)
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.only(left: 12),
                        leading: Icon(
                          file.owner == FileOwner.generated
                              ? Icons.auto_awesome_outlined
                              : Icons.person_outline,
                          size: 15,
                          color: context.workbenchColors.onSurfaceVariant,
                        ),
                        title: Text(
                          file.path,
                          style: const TextStyle(
                            fontSize: 10,
                            fontFamily: 'Consolas',
                          ),
                        ),
                        subtitle: Text(
                          '${fileOwnerLabel(file.owner)} · '
                          '${conflictPolicyLabel(file.conflictPolicy)}',
                          style: TextStyle(
                            fontSize: 9,
                            color: context.workbenchColors.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
            ],
    );
  }

  /// 唯一生成入口，复用传入的共享准入结果和原回调；换行不产生第二份判断。
  Widget _generationActions() {
    final repeat = repeatGeneration;
    final disabled = generating || !readiness.ready || sourceReviewRequired;
    final chooseButton = repeat == null
        ? FilledButton.icon
        : FilledButton.tonalIcon;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (repeat != null) ...[
          const Text('上次成功使用的运行工程目录'),
          const SizedBox(height: 4),
          SelectableText('源码  ${repeat.directories.repository}'),
          SelectableText('输出  ${repeat.directories.output}'),
          const SizedBox(height: 8),
        ],
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            if (repeat != null)
              FilledButton.icon(
                key: const ValueKey('review-regenerate-project'),
                onPressed: disabled ? null : repeat.generate,
                icon: const Icon(Icons.refresh, size: 17),
                label: const Text('生成到上次目录'),
              ),
            chooseButton(
              key: const ValueKey('review-generate-project'),
              onPressed: disabled ? null : onGenerate,
              icon: const Icon(Icons.folder_open_outlined, size: 17),
              label: Text(
                generating
                    ? generationActivity
                    : sourceReviewRequired && readiness.ready
                    ? '等待来源审查'
                    : sourceReviewed && readiness.ready
                    ? '生成工程'
                    : readiness.ready
                    ? '选择源码与输出目录'
                    : '生成条件未就绪',
              ),
            ),
            OutlinedButton.icon(
              key: const ValueKey('review-export-plan'),
              onPressed: generating ? null : onGeneratePlanOnly,
              icon: const Icon(Icons.download_outlined, size: 17),
              label: const Text('导出计划资料包'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _technicalAppendix(BuildContext context) => Material(
    color: context.workbenchColors.surfaceContainerLow,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(7),
      side: BorderSide(color: context.workbenchColors.outlineVariant),
    ),
    child: ExpansionTile(
      key: const PageStorageKey<String>('review-appendix'),
      tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      title: const Text(
        '技术附录',
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        '规范化选择、来源、依赖、装配、生命周期和生成任务',
        style: TextStyle(
          fontSize: 11,
          color: context.workbenchColors.onSurfaceVariant,
        ),
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _appendixBlock('业务契约与实现缺口', [
          if (plan.contracts.isEmpty) const Text('没有业务契约。'),
          for (final contract in plan.contracts)
            _keyValue(
              context,
              contract.id,
              '需求：${contract.requirementRef} · '
              '状态负责人：${contract.stateOwnerRef} · 装配端口：${contract.portRef}',
            ),
          for (final gap in plan.gaps)
            _keyValue(
              context,
              gap.id,
              '${gap.title} · 契约：${gap.contractRef} · ${gap.reason}',
            ),
        ]),
        _appendixBlock('诊断定位', [
          if (plan.diagnostics.isEmpty) const Text('没有组合诊断。'),
          for (final diagnostic in plan.diagnostics)
            _keyValue(
              context,
              '${diagnostic.code} · ${diagnostic.path}',
              diagnostic.explanation,
            ),
        ]),
        _appendixBlock('规范化选择', [
          if (plan.resolvedSelections.isEmpty) const Text('没有选择记录。'),
          for (final selection in plan.resolvedSelections)
            _keyValue(
              context,
              selection.optionId,
              '${selection.values.isEmpty ? '待确认' : selection.values.map((value) => catalogCandidateDisplayLabel(selection.optionId, value)).join('、')} · '
              '${scopeLabel(selection.scope)}：${selection.scopeRef} · '
              '来源：${selection.source ?? 'user'}',
            ),
        ]),
        _appendixBlock('配置字段', [
          if (plan.resolvedConfiguration.isEmpty) const Text('没有配置字段。'),
          for (final value in plan.resolvedConfiguration)
            _keyValue(
              context,
              value.path,
              '${configTypeLabel(value.type)} · ${scopeLabel(value.scope)} · '
              '${value.sourceChain.join(' → ')} · ${changeModeLabel(value.changeMode)}'
              '${value.sensitive ? ' · 敏感值只保存引用' : ''}',
            ),
        ]),
        _appendixBlock('来源与依赖', [
          if (blueprint.artifacts.isEmpty && blueprint.repositories.isEmpty)
            const Text('没有声明额外来源。'),
          for (final artifact in blueprint.artifacts)
            _keyValue(
              context,
              artifact.id,
              '${sourceKindLabel(artifact.kind)} · ${artifact.version} · '
              '${artifact.license}',
            ),
          for (final repository in blueprint.repositories)
            _keyValue(
              context,
              repository.id,
              '${repository.url} · ${repository.snapshots ? '允许快照' : '仅发布版'}',
            ),
          for (final node in plan.dependencies.nodes)
            _keyValue(context, node.id, '依赖节点：${node.kind}'),
        ]),
        _appendixBlock('装配与资源', [
          if (plan.assembly.ports.isEmpty) const Text('没有装配端口。'),
          for (final port in plan.assembly.ports)
            _keyValue(
              context,
              port.id,
              '${port.ownerRef} · 输入 ${port.inputs.join('、')} · 输出 ${port.outputs.join('、')}',
            ),
          // 装配边只来自成对端口；消息是否落在边上由 MESSAGE-07 缺口报告。
          for (final link in plan.assembly.links)
            _keyValue(
              context,
              link.id,
              '${link.sourcePortRef} → ${link.targetPortRef}'
              '${link.messageRefs.isEmpty ? '' : ' · 消息 ${link.messageRefs.join('、')}'}',
            ),
          if (plan.assembly.links.isEmpty && plan.assembly.ports.isNotEmpty)
            const Text('装配边尚未建立：承载链路缺少成对端口时不补造端口，只报告 MESSAGE-07 缺口。'),
          if (plan.resources.totals.isNotEmpty)
            for (final entry in plan.resources.totals.entries)
              _keyValue(
                context,
                entry.key,
                '合计 ${entry.value} · 上限 ${plan.resources.limits[entry.key] ?? '未声明'}',
              ),
        ]),
        _appendixBlock('生命周期', [
          if (plan.lifecycle.startOrder.isEmpty) const Text('没有部署生命周期。'),
          if (plan.lifecycle.startOrder.isNotEmpty)
            _keyValue(context, '启动顺序', plan.lifecycle.startOrder.join(' → ')),
          if (plan.lifecycle.readyOrder.isNotEmpty)
            _keyValue(context, '就绪顺序', plan.lifecycle.readyOrder.join(' → ')),
          if (plan.lifecycle.stopOrder.isNotEmpty)
            _keyValue(context, '关闭顺序', plan.lifecycle.stopOrder.join(' → ')),
          if (plan.lifecycle.readyOrder.isEmpty &&
              plan.lifecycle.startOrder.isNotEmpty)
            const Text('未声明独立的服务就绪依赖；启动顺序不代表业务已可接收流量。'),
        ]),
        _appendixBlock('生成任务', [
          _keyValue(context, '任务顺序', plan.generation.taskOrder.join(' → ')),
          _keyValue(
            context,
            '验收命令',
            plan.generation.verificationCommands.isEmpty
                ? '未声明'
                : plan.generation.verificationCommands.join(' ; '),
          ),
          _keyValue(
            context,
            '最小协议客户端',
            'verification/minimal-protocol-client-plan.json',
          ),
        ]),
      ],
    ),
  );

  Widget _appendixBlock(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        if (children.isEmpty) const Text('未记录。'),
        ...children,
      ],
    ),
  );
}

class _Section extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<Widget> children;

  const _Section({
    required this.title,
    required this.subtitle,
    required this.children,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 4),
      Text(
        subtitle,
        style: TextStyle(
          color: context.workbenchColors.onSurfaceVariant,
          fontSize: 12,
          height: 1.45,
        ),
      ),
      const SizedBox(height: 12),
      ...children,
    ],
  );
}
