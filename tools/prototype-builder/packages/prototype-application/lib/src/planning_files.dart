import 'package:prototype_domain/prototype_domain.dart';

/// 设计资料包标识；不表示存在服务端实现。
const planOnlyProfileId = 'plan-only-composition-v1';

/// 组合预览和计划包渲染共用的文件定义，不包含运行源码。
class PlanningFilePlanner {
  const PlanningFilePlanner();

  /// [contracts] 用于追踪需求；同步纯计算，不修改输入。
  /// 返回不可变、有序、非空的相对文件清单，线程间无共享可变状态。
  List<FilePlan> files(List<CapabilityContract> contracts) {
    final requirements =
        contracts.map((item) => item.requirementRef).toSet().toList()..sort();
    final files = [
      for (final entry in _reports.entries)
        FilePlan(
          path: entry.key,
          owner: FileOwner.generated,
          sourceRef: entry.value,
          requirementRefs: List.unmodifiable(requirements),
        ),
    ]..sort((a, b) => a.path.compareTo(b.path));
    return List.unmodifiable(files);
  }

  /// 固定报告路径不由用户 ID 拼接，草稿重复或不安全 ID 不会逃逸为文件路径。
  static const _reports = {
    'README.md': 'plan.bundle.readme',
    'bundle.json': 'plan.bundle.metadata',
    'catalog/catalog-snapshot.json': 'catalog.snapshot',
    'plans/blueprint.json': 'blueprint.input',
    'plans/requirement-graph.json': 'blueprint.requirements',
    'plans/architecture-blueprint.json': 'blueprint.architecture',
    'plans/assembly-graph.json': 'composition.assembly',
    'plans/composition.json': 'composition.plan',
    'plans/capability-contracts.json': 'composition.contracts',
    'reports/diagnostics.json': 'composition.diagnostics',
    'reports/dependencies.json': 'composition.dependencies',
    'reports/lifecycle.json': 'composition.lifecycle',
    'reports/resources.json': 'composition.resources',
    'reports/source-report.json': 'composition.sources',
    'reports/file-ownership.json': 'composition.file-ownership',
    'reports/gaps.json': 'composition.gaps',
    'reports/generation-plan.json': 'composition.generation',
    'verification/minimal-protocol-client-plan.json':
        'generated.protocol-client-plan',
  };
}
