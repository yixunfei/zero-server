import 'package:prototype_domain/prototype_domain.dart';
import 'data_domain_generation.dart';
import 'generation_profile_details.dart';
import 'generation_readiness.dart';
import 'provider_binding_gap.dart';
import 'service_assembly_plan.dart';

/// 描述来源/实现阶段，不是新的准入规则或验收状态。
enum GenerationImplementationStage {
  sourcePending,
  declaredPendingVerification,
  gap,
  unresolved
}

class GenerationImplementationExplanation {
  final GenerationImplementationStage stage;
  final String label;
  final String detail;
  const GenerationImplementationExplanation(
      this.stage, this.label, this.detail);
}

class GenerationReviewedGap {
  final GapTask gap;
  final GenerationImplementationExplanation explanation;
  const GenerationReviewedGap(this.gap, this.explanation);
}

/// 只增加解释；所有原始计划对象、诊断和缺口仍归调用方持有且不被修改。
class GenerationReviewExplanation {
  final GenerationProfileDetails? profile;
  final String sourceLabel;
  final String readinessTitle;
  final String readinessLabel;
  final String sourceDetail;
  final List<GenerationReviewedGap> gaps;
  final Map<String, GenerationImplementationExplanation> requirements;
  const GenerationReviewExplanation(
      {required this.profile,
      required this.sourceLabel,
      required this.readinessTitle,
      required this.readinessLabel,
      required this.sourceDetail,
      required this.gaps,
      required this.requirements});
  String get profileLabel => profile?.label ?? '运行方案待核对';
  String get profileDescription =>
      profile?.description ?? '当前运行方案缺少展示说明，请核对工具版本和生成条件；不能据此认定已支持或已验收。';
  bool get hasImplementationGaps => gaps
      .any((row) => row.explanation.stage == GenerationImplementationStage.gap);
  GenerationImplementationExplanation forGap(GapTask gap) {
    for (final row in gaps) {
      if (identical(row.gap, gap)) return row.explanation;
    }
    return _unresolvedGap(gap);
  }
}

const _sourcePending = GenerationImplementationExplanation(
    GenerationImplementationStage.sourcePending,
    '已支持，待选择源码绑定/核验',
    '当前设计未保存来源绑定。生成时会读取所选源码快照，为输出工程绑定并核对摘要；构建和运行结果须查看对应证据。');
const _declared = GenerationImplementationExplanation(
    GenerationImplementationStage.declaredPendingVerification,
    '已声明绑定，待本次核验',
    '蓝图已有实现或来源声明；本次生成仍会核对绑定、源码摘要和输出，未表示已构建或已验收。');
GenerationImplementationExplanation _unresolvedGap(GapTask gap) =>
    GenerationImplementationExplanation(
        GenerationImplementationStage.gap, '待完成实现或绑定', gap.reason);

/// 消费同一readiness/profile覆盖事实，仅解释通用计划中的规范未绑定记录。
class GenerationReviewExplanationUseCase {
  const GenerationReviewExplanationUseCase();
  GenerationReviewExplanation explain(
      {required BlueprintDocument blueprint,
      required CompositionPlan plan,
      required GenerationReadiness readiness}) {
    var profile = generationProfileDetails(readiness.profileId);
    if (profile != null &&
        readiness.ready &&
        const DataDomainGenerationResolver().resolve(blueprint).httpEnabled) {
      profile = GenerationProfileDetails(profile.label,
          '${profile.description} 已选择服务身份HTTP API，运行时需外部身份文件及所选provider配置。');
    }
    final supported = readiness.ready && profile != null;
    final sourcePending = supported &&
        blueprint.bindings.isEmpty &&
        plan.bindings.isEmpty &&
        !blueprint.artifacts
            .any((source) => source.id == 'repository.working-tree');
    final covered = {
      ...readiness.requirements.map((node) => node.id),
      if (readiness.ready && readiness.profileId == serviceAssemblyProfileId)
        ...ServiceAssemblyPlan.resolve(blueprint)
            .contracts
            .map((contract) => contract.requirementRef),
    };
    final contracts = {
      for (final contract in plan.contracts) contract.id: contract
    };
    final reviewed = <GenerationReviewedGap>[];
    for (final gap in plan.gaps) {
      final contract = contracts[gap.contractRef];
      final pending = sourcePending &&
          contract != null &&
          covered.contains(contract.requirementRef) &&
          isUnboundProviderGapFor(gap, contract);
      reviewed.add(GenerationReviewedGap(
          gap, pending ? _sourcePending : _unresolvedGap(gap)));
    }
    final requirementStates = <String, GenerationImplementationExplanation>{};
    for (final node in blueprint.requirements.nodes) {
      final matching = plan.contracts
          .where((contract) => contract.requirementRef == node.id)
          .toList();
      final ids = matching.map((contract) => contract.id).toSet();
      final gaps =
          reviewed.where((row) => ids.contains(row.gap.contractRef)).toList();
      final actual = gaps.where(
          (row) => row.explanation.stage == GenerationImplementationStage.gap);
      requirementStates[node.id] = actual.isNotEmpty
          ? actual.first.explanation
          : gaps.isNotEmpty
              ? gaps.first.explanation
              : plan.bindings
                      .any((binding) => ids.contains(binding.contractRef))
                  ? _declared
                  : sourcePending &&
                          covered.contains(node.id) &&
                          matching.isNotEmpty
                      ? _sourcePending
                      : const GenerationImplementationExplanation(
                          GenerationImplementationStage.unresolved,
                          '待核对实现绑定',
                          '保留需求与契约，先处理生成条件和来源声明。');
    }
    return GenerationReviewExplanation(
        profile: profile,
        readinessTitle: supported
            ? '可以生成运行工程'
            : readiness.ready
                ? '运行方案待核对'
                : '还不能生成运行工程',
        readinessLabel: supported
            ? '可生成'
            : readiness.ready
                ? '待核对'
                : '未就绪',
        sourceLabel: !supported
            ? '运行条件待确认'
            : sourcePending
                ? _sourcePending.label
                : _declared.label,
        sourceDetail: !supported
            ? '保留当前诊断与实现缺口；未就绪设计可导出计划资料包。'
            : sourcePending
                ? _sourcePending.detail
                : _declared.detail,
        gaps: List.unmodifiable([
          ...reviewed.where((row) =>
              row.explanation.stage == GenerationImplementationStage.gap),
          ...reviewed.where((row) =>
              row.explanation.stage != GenerationImplementationStage.gap),
        ]),
        requirements: Map.unmodifiable(requirementStates));
  }
}
