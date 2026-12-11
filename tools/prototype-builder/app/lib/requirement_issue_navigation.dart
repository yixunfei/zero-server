import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'terminology.dart';

/// 仅解析现有问题的导航目标，不判定需求有效、实现状态或生成准入。
String reviewIssueStep(GenerationReadinessIssue issue) =>
    (issue.diagnostic == null
        ? null
        : reviewDiagnosticStep(issue.diagnostic!)) ??
    switch (issue.area) {
      GenerationReadinessArea.contract ||
      GenerationReadinessArea.architecture => 'review',
      _ => 'requirements',
    };

String? reviewDiagnosticStep(Diagnostic diagnostic) =>
    switch (diagnostic.code) {
      ServiceCallLink.diagnosticCode ||
      ServiceAssemblyPlan.missingUserDataDomainDiagnosticCode => 'capabilities',
      _ => stepIdForDiagnosticPath(diagnostic.path),
    };

bool isTextRequirementDiagnostic(Diagnostic diagnostic) =>
    diagnostic.path == 'requirements' ||
    diagnostic.path.startsWith('requirements.');

/// 只保存唯一目标 ID 和可读提示；没有唯一目标时到文字需求区域说明原因。
class RequirementIssueNavigation {
  final String? requirementId;
  final String notice;

  const RequirementIssueNavigation._(this.requirementId, this.notice);

  factory RequirementIssueNavigation.resolve(
    RequirementGraph graph, {
    String? requirementId,
    Diagnostic? diagnostic,
    String? message,
  }) {
    final explanation =
        message ?? diagnostic?.explanation ?? '请检查这条需求的关联与验收计划。';
    RequirementIssueNavigation area(String reason) =>
        RequirementIssueNavigation._(null, '$explanation\n$reason');
    final counts = <String, int>{};
    for (final node in graph.nodes) {
      counts.update(node.id, (n) => n + 1, ifAbsent: () => 1);
    }
    final candidates = <String>{};
    if (requirementId != null) {
      if (!counts.containsKey(requirementId)) {
        return area('原需求已失效；已定位到文字需求区域，请核对当前设计。');
      }
      if (counts[requirementId] != 1) {
        return area('需求标识重复，无法唯一定位；原输入保留，请先修正。');
      }
      candidates.add(requirementId);
    }
    if (diagnostic != null && isTextRequirementDiagnostic(diagnostic)) {
      final path = diagnostic.path;
      if (path.startsWith('requirements.nodes.')) {
        final matches = graph.nodes.where(
          (node) => _matches(path, 'requirements.nodes.${node.id}'),
        );
        if (matches.length != 1) {
          return area('需求路径已失效或有歧义，无法唯一定位；请核对文字需求区域。');
        }
        candidates.add(matches.single.id);
      } else if (path.startsWith('requirements.acceptanceCases.')) {
        final matches = graph.acceptanceCases.where(
          (item) => _matches(path, 'requirements.acceptanceCases.${item.id}'),
        );
        if (matches.length != 1 || counts[matches.single.requirementRef] != 1) {
          return area('验收案例或所属需求已失效、有歧义；已定位到文字需求区域。');
        }
        candidates.add(matches.single.requirementRef);
      }
      candidates.addAll(diagnostic.relatedIds.where(counts.containsKey));
    }
    if (candidates.length != 1 || counts[candidates.single] != 1) {
      return area('问题涉及多个条目或没有唯一关联；已定位到文字需求区域，不代选条目。');
    }
    return RequirementIssueNavigation._(
      candidates.single,
      '$explanation\n已定位对应需求；修改后请返回审查确认实际结果。',
    );
  }

  // Stable IDs may contain dots. Match complete IDs, then reject ambiguous
  // prefix matches; never split a path or choose its longest prefix.
  static bool _matches(String path, String base) =>
      path == base || path.startsWith('$base.') || path.startsWith('$base[');
}
