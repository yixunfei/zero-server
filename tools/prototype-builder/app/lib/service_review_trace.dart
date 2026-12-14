import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'blueprint_requirement_summary.dart';
import 'terminology.dart';
import 'workbench_appearance.dart';

/// 来源阶段仅作展示；待源码绑定不能被写成构建、运行或验收通过。
String serviceSourceLabel(GenerationImplementationExplanation explanation) =>
    explanation.stage == GenerationImplementationStage.sourcePending
    ? '待源码绑定'
    : explanation.label;

enum ServiceTraceOrigin {
  onlineRequirement,
  localCapability,
  unconfirmedOnline,
}

/// 从真实需求和共享契约关联派生的只读行，不持久化或构造 RequirementNode。
class ServiceReviewTraceEntry {
  final OnlineCapability feature;
  final ServiceTraceOrigin origin;
  final ServiceCapabilityContract? declaration;
  final CapabilityContract? contract;
  final List<AssemblyPort> ports;
  final List<ProviderBinding> bindings;
  final List<GapTask> gaps;
  final GenerationImplementationExplanation source;

  const ServiceReviewTraceEntry({
    required this.feature,
    required this.origin,
    required this.declaration,
    required this.contract,
    required this.ports,
    required this.bindings,
    required this.gaps,
    required this.source,
  });

  ServiceDesign? get service => declaration?.service;
  String get key =>
      '${origin.name}:${service?.id ?? 'unassigned'}:${feature.name}';
  String get title =>
      '${switch (origin) {
        ServiceTraceOrigin.onlineRequirement => '在线需求',
        ServiceTraceOrigin.localCapability => '本地能力',
        ServiceTraceOrigin.unconfirmedOnline => '服务已选、在线需求待确认',
      }}：${feature.label}';

  String get chain => service == null
      ? '尚未分配给远端服务 → 尚无对应业务契约或来源绑定'
      : '“${service!.name}”（${service!.location.label}） → '
            '${contract == null ? '业务契约待核对' : '已形成业务契约'} → ${serviceSourceLabel(source)}';
}

/// UI只连接已有事实：boundary需求 → 共享声明 → 实际plan契约/绑定/缺口。
class ServiceReviewTraceData {
  final RuntimeBoundary? boundary;
  final String? boundaryError;
  final List<ServiceCapabilityContract> declarations;
  final List<ServiceReviewTraceEntry> entries;
  final List<ServiceRequirementEntry> requirements;
  final List<ServiceDesign> customServices;

  const ServiceReviewTraceData._(
    this.boundary,
    this.boundaryError,
    this.declarations,
    this.entries,
    this.requirements,
    this.customServices,
  );

  factory ServiceReviewTraceData.fromBlueprint(
    BlueprintDocument blueprint,
    CompositionPlan plan,
    GenerationReviewExplanation review, {
    ServiceAssemblyPlan? assemblyPlan,
  }) {
    if (!ServiceAssemblyPlan.applies(blueprint)) {
      return const ServiceReviewTraceData._(null, null, [], [], [], []);
    }
    RuntimeBoundary? boundary;
    String? boundaryError;
    try {
      boundary = RuntimeBoundary.read(blueprint.extensions);
    } on FormatException catch (error) {
      boundaryError = error.message.toString();
    }
    final assembly = assemblyPlan ?? ServiceAssemblyPlan.resolve(blueprint);
    final declarations = assembly.serviceContracts;
    final entries = <ServiceReviewTraceEntry>[];
    final online = boundary?.onlineCapabilities ?? const <OnlineCapability>{};
    for (final feature in online) {
      final assigned = declarations.where(
        (entry) => entry.service.remote && entry.feature == feature,
      );
      if (assigned.isEmpty) {
        entries.add(
          _traceEntry(
            feature,
            ServiceTraceOrigin.onlineRequirement,
            null,
            plan,
            review,
          ),
        );
      } else {
        for (final declaration in assigned) {
          entries.add(
            _traceEntry(
              feature,
              ServiceTraceOrigin.onlineRequirement,
              declaration,
              plan,
              review,
            ),
          );
        }
      }
    }
    for (final declaration in declarations) {
      if (!declaration.service.remote ||
          !online.contains(declaration.feature)) {
        entries.add(
          _traceEntry(
            declaration.feature,
            declaration.service.remote
                ? ServiceTraceOrigin.unconfirmedOnline
                : ServiceTraceOrigin.localCapability,
            declaration,
            plan,
            review,
          ),
        );
      }
    }
    return ServiceReviewTraceData._(
      boundary,
      boundaryError,
      List.unmodifiable(declarations),
      List.unmodifiable(entries),
      assembly.requirementResolution.entries,
      List.unmodifiable(
        assembly.services.where((service) => service.features.isEmpty),
      ),
    );
  }

  String? labelForContract(String contractRef) {
    for (final service in customServices) {
      if (contractRef == 'contract.service.${service.id}.customBusiness') {
        return '${service.name} · 自定义业务扩展入口';
      }
    }
    final matching = declarations
        .where((entry) => entry.contract.id == contractRef)
        .toList();
    if (matching.length != 1) return null;
    return '${matching.single.service.name} · ${matching.single.feature.label}';
  }
}

ServiceReviewTraceEntry _traceEntry(
  OnlineCapability feature,
  ServiceTraceOrigin origin,
  ServiceCapabilityContract? declaration,
  CompositionPlan plan,
  GenerationReviewExplanation review,
) {
  final contractId = declaration?.contract.id;
  final matching = plan.contracts
      .where((contract) => contract.id == contractId)
      .toList();
  final contract = matching.length == 1 ? matching.single : null;
  final bindings = plan.bindings
      .where((binding) => binding.contractRef == contractId)
      .toList();
  final gaps = plan.gaps.where((gap) => gap.contractRef == contractId).toList();
  final explanations = gaps.map(review.forGap).toList();
  final source =
      explanations
          .where((value) => value.stage == GenerationImplementationStage.gap)
          .firstOrNull ??
      explanations.firstOrNull ??
      (bindings.isNotEmpty
          ? GenerationImplementationExplanation(
              GenerationImplementationStage.declaredPendingVerification,
              review.sourceLabel,
              review.sourceDetail,
            )
          : const GenerationImplementationExplanation(
              GenerationImplementationStage.unresolved,
              '来源状态待核对',
              '当前计划尚未说明实现来源；请核对契约、装配和来源声明。',
            ));
  return ServiceReviewTraceEntry(
    feature: feature,
    origin: origin,
    declaration: declaration,
    contract: contract,
    ports: List.unmodifiable(
      plan.assembly.ports.where((port) => port.contractRef == contractId),
    ),
    bindings: List.unmodifiable(bindings),
    gaps: List.unmodifiable(gaps),
    source: source,
  );
}

/// 普通区域显示中文链路，内部稳定ID和原始缺口保留在每行技术详情中。
class ServiceReviewTracePanel extends StatelessWidget {
  final ServiceReviewTraceData data;
  final BlueprintDocument blueprint;
  final ValueChanged<String> onOpenStep;
  final ValueChanged<String>? onOpenRequirement;

  const ServiceReviewTracePanel({
    super.key,
    required this.data,
    required this.blueprint,
    required this.onOpenStep,
    this.onOpenRequirement,
  });

  String _customServiceLine(ServiceDesign service) {
    final modules = serviceModuleLabels(blueprint, service.id);
    return '“${service.name}”（${service.location.label}） 自定义业务扩展入口。'
        '${modules.isEmpty ? '' : '已声明模块 $modules。'}具体业务由开发者实现。';
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (data.boundaryError != null) ...[
        Text('运行边界需要修正：${data.boundaryError}'),
        TextButton(
          onPressed: () => onOpenStep('requirements'),
          child: const Text('修正运行边界'),
        ),
      ],
      if (data.boundary != null)
        Text(
          '${data.boundary!.onlineCapabilities.length} 项在线需求；'
          '本地运行能力单独列出。契约存在不代表实现已接通或完成验收。',
          style: const TextStyle(fontSize: 12, height: 1.5),
        ),
      for (final service in data.customServices)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(_customServiceLine(service)),
        ),
      if (data.entries.isEmpty &&
          data.customServices.isEmpty &&
          data.boundaryError == null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            data.boundary?.networkRequired == true
                ? '已记录联网边界，尚未选择在线能力或分配服务职责。请继续确认需要运行的能力。'
                : '当前未声明在线需求，也未选择本地运行能力；不会因此生成远端服务器。',
          ),
        ),
      for (final entry in data.entries)
        _ServiceTraceRow(
          entry: entry,
          blueprint: blueprint,
          onOpenStep: onOpenStep,
        ),
      if (data.requirements.isNotEmpty) ...[
        const SizedBox(height: 16),
        const Text('文字需求关联与用户验收计划'),
        for (final entry in data.requirements)
          _UserRequirementTraceRow(
            entry: entry,
            source: entry.declaration == null
                ? null
                : data.entries
                      .where(
                        (trace) =>
                            trace.declaration?.contract.id ==
                            entry.declaration?.contract.id,
                      )
                      .firstOrNull
                      ?.source,
            onOpenStep: onOpenStep,
            onOpenRequirement: onOpenRequirement,
          ),
      ],
    ],
  );
}

class _UserRequirementTraceRow extends StatelessWidget {
  final ServiceRequirementEntry entry;
  final GenerationImplementationExplanation? source;
  final ValueChanged<String> onOpenStep;
  final ValueChanged<String>? onOpenRequirement;
  const _UserRequirementTraceRow({
    required this.entry,
    required this.source,
    required this.onOpenStep,
    this.onOpenRequirement,
  });

  @override
  Widget build(BuildContext context) {
    final declaration = entry.declaration;
    return Card(
      key: ValueKey('user-requirement-trace:${entry.requirement.id}'),
      child: ExpansionTile(
        title: Text(entry.requirement.description),
        subtitle: Text(
          '${entry.valid ? '已关联所选能力' : '关联待修正'} · '
          '用户验收：${entry.acceptanceExecution == 'notRun' ? '尚未执行' : '状态待核对'}\n'
          '${declaration == null ? '服务与能力待关联' : '${declaration.service.name} · ${declaration.feature.label}'}'
          ' → 来源：${source == null ? '待核对' : serviceSourceLabel(source!)}',
        ),
        childrenPadding: const EdgeInsets.all(12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '需求用途：${entry.intent == null ? '尚未明确' : serviceRequirementModeLabel(entry.intent!.mode)}',
          ),
          Text(
            '${entry.textImplementationClaim == 'notEvaluated' ? '文字规则尚未核验实现' : '文字实现状态待核对'}；'
            '${entry.requirementSatisfied ? '需求满足状态待核对' : '需求是否满足尚未证实'}。',
          ),
          Text(
            '计划案例 ${entry.acceptanceCases.length} 项；'
            '覆盖情况：${entry.missingAcceptanceKinds.isEmpty ? '五类均已列出（仍未执行）' : '尚未列出${entry.missingAcceptanceKinds.map(acceptanceKindLabel).join('、')}'}',
          ),
          for (final diagnostic in entry.diagnostics)
            Text(diagnostic.explanation),
          for (final example in entry.acceptanceCases)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${example.title} · ${acceptanceKindLabel(example.kind)}\n'
                '步骤：${example.steps.join('；')}\n断言：${example.assertions.join('；')}',
              ),
            ),
          TextButton(
            onPressed: () => onOpenRequirement != null
                ? onOpenRequirement!(entry.requirement.id)
                : onOpenStep('requirements'),
            child: const Text('返回需求页修改此条目'),
          ),
          ExpansionTile(
            title: const Text('关联技术详情', style: TextStyle(fontSize: 11)),
            children: [
              Text(
                '需求标识：${entry.requirement.id}\n服务引用：${entry.requirement.ownerRef ?? '未指定'}\n'
                '实际契约：${declaration?.contract.id ?? '未关联'}',
              ),
              for (final diagnostic in entry.diagnostics)
                Text('${diagnostic.code} · ${diagnostic.path}'),
            ],
          ),
        ],
      ),
    );
  }
}

class _ServiceTraceRow extends StatelessWidget {
  final ServiceReviewTraceEntry entry;
  final BlueprintDocument blueprint;
  final ValueChanged<String> onOpenStep;
  const _ServiceTraceRow({
    required this.entry,
    required this.blueprint,
    required this.onOpenStep,
  });

  @override
  Widget build(BuildContext context) => Container(
    key: ValueKey('service-trace:${entry.key}'),
    margin: const EdgeInsets.only(top: 10),
    child: Material(
      color: context.workbenchColors.surfaceContainer,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: context.workbenchColors.outlineVariant),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              entry.title,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              entry.chain,
              style: const TextStyle(fontSize: 12, height: 1.5),
            ),
            if (entry.service != null) ...[
              const SizedBox(height: 5),
              Text(
                entry.source.detail,
                style: TextStyle(
                  fontSize: 11,
                  color: context.workbenchColors.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
            TextButton(
              key: ValueKey('service-trace-open:${entry.key}'),
              onPressed: () => onOpenStep(
                entry.origin == ServiceTraceOrigin.unconfirmedOnline
                    ? 'requirements'
                    : 'capabilities',
              ),
              child: Text(
                entry.origin == ServiceTraceOrigin.unconfirmedOnline
                    ? '确认在线需求'
                    : entry.service == null
                    ? '分配到服务'
                    : '修改能力分配',
              ),
            ),
            if (entry.declaration != null)
              ExpansionTile(
                key: ValueKey('service-trace-details:${entry.key}'),
                tilePadding: EdgeInsets.zero,
                childrenPadding: EdgeInsets.zero,
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                dense: true,
                title: Text(
                  '技术追踪详情',
                  style: TextStyle(
                    fontSize: 11,
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
                children: _details(),
              ),
          ],
        ),
      ),
    ),
  );

  List<Widget> _details() => [
    _detail('服务稳定标识', entry.service!.id),
    _detail('派生需求引用', entry.declaration!.contract.requirementRef),
    _detail('业务契约', entry.contract?.id ?? '当前计划未形成唯一匹配契约'),
    _detail('状态负责人', entry.contract?.stateOwnerRef ?? '待核对'),
    _detail(
      '装配端口',
      entry.ports.isEmpty
          ? '当前计划未声明'
          : entry.ports.map((port) => port.id).join('、'),
    ),
    for (final binding in entry.bindings) ...[
      _detail('实现绑定', '${binding.providerId} · ${binding.moduleId ?? '未声明模块'}'),
      _detail('来源引用', binding.artifactRef ?? '未声明来源引用'),
      for (final source in blueprint.artifacts.where(
        (source) => source.id == binding.artifactRef,
      ))
        _detail('已声明来源摘要（未核验）', source.digest),
    ],
    for (final gap in entry.gaps) ...[
      _detail('缺口任务', gap.id),
      _detail('原始缺口标题', gap.title),
      _detail('原始缺口原因', gap.reason),
    ],
    if (entry.contract != null) ...[
      _detail(
        '失败行为',
        entry.contract!.failurePolicy.entries
            .map((item) => '${item.key}=${item.value}')
            .join('、'),
      ),
      _detail(
        '资源预算',
        entry.contract!.resourceBudget.entries
            .map((item) => '${item.key}=${item.value}')
            .join('、'),
      ),
    ],
  ];

  Widget _detail(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Text(
      '$label：$value',
      style: const TextStyle(fontSize: 11, height: 1.4),
    ),
  );
}
