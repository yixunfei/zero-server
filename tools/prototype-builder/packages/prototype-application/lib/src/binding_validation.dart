import 'dart:convert';

import 'package:prototype_domain/prototype_domain.dart';

/// 校验实现绑定的引用完整性；保留原输入，返回可参与依赖规划的绑定。
class BindingValidator {
  const BindingValidator();

  /// 同步纯计算，不修改蓝图；诊断追加到本次组合的 [diagnostics]。
  /// 返回不可变、有序、可为空的有效绑定；不代表 provider 已通过运行验收。
  List<ProviderBinding> validate(
    BlueprintDocument blueprint,
    List<CapabilityContract> contracts,
    List<Diagnostic> diagnostics,
  ) {
    final contractIds = contracts.map((item) => item.id).toSet();
    final artifactIds = blueprint.artifacts.map((item) => item.id).toSet();
    final duplicateArtifacts =
        _duplicates(blueprint.artifacts.map((e) => e.id));
    final duplicateRepositories =
        _duplicates(blueprint.repositories.map((e) => e.id));
    for (final id in duplicateArtifacts) {
      _error(diagnostics, 'artifacts.$id', [id], '来源 ID 重复，无法唯一解析 artifact。');
    }
    for (final id in duplicateRepositories) {
      _error(
          diagnostics, 'repositories.$id', [id], '仓库 ID 重复，无法唯一解析 repository。');
    }
    final duplicates =
        _duplicates(blueprint.bindings.map((e) => e.contractRef));
    final conflictingProviders = _conflictingProviders(blueprint.bindings);
    final valid = <ProviderBinding>[];
    final bindings = blueprint.bindings.toList()
      ..sort(
          (a, b) => jsonEncode(a.toJson()).compareTo(jsonEncode(b.toJson())));
    for (final binding in bindings) {
      final reasons = <String>[
        if (!contractIds.contains(binding.contractRef)) '引用了不存在的业务契约',
        if (duplicates.contains(binding.contractRef)) '同一契约存在重复或多个 provider 绑定',
        if (binding.providerId.trim().isEmpty) 'provider ID 为空',
        if (binding.moduleId != null && binding.moduleId!.trim().isEmpty)
          'module ID 为空',
        if (binding.templateRef != null && binding.templateRef!.trim().isEmpty)
          'template ID 为空',
        if (conflictingProviders.contains(binding.providerId))
          '同一 provider ID 声明了冲突的模块、来源或模板',
        if (binding.artifactRef != null &&
            !artifactIds.contains(binding.artifactRef))
          '引用了未声明的 artifact',
        if (binding.artifactRef != null &&
            duplicateArtifacts.contains(binding.artifactRef))
          'artifact 引用不唯一',
      ];
      if (reasons.isEmpty) {
        valid.add(binding);
      } else {
        _error(
            diagnostics,
            'bindings.${binding.contractRef}',
            [
              binding.contractRef,
              binding.providerId,
              if (binding.artifactRef != null) binding.artifactRef!,
            ],
            '${reasons.join('；')}。');
      }
    }
    valid.sort(
      (a, b) => '${a.contractRef}:${a.providerId}'.compareTo(
        '${b.contractRef}:${b.providerId}',
      ),
    );
    return List.unmodifiable(valid);
  }

  Set<String> _duplicates(Iterable<String> ids) {
    final seen = <String>{};
    return {
      for (final id in ids)
        if (!seen.add(id)) id
    };
  }

  Set<String> _conflictingProviders(List<ProviderBinding> bindings) {
    final definitions = <String, Set<String>>{};
    for (final binding in bindings) {
      definitions.putIfAbsent(binding.providerId, () => {}).add(jsonEncode([
            binding.moduleId,
            binding.artifactRef,
            binding.templateRef,
          ]));
    }
    return {
      for (final entry in definitions.entries)
        if (entry.value.length > 1) entry.key,
    };
  }

  void _error(
      List<Diagnostic> out, String path, List<String> ids, String reason) {
    out.add(Diagnostic(
      code: 'RULE-13',
      severity: DiagnosticSeverity.error,
      path: path,
      relatedIds: ids.toSet().toList()..sort(),
      explanation: reason,
      suggestions: const ['修正引用或重复定义；未修复前保留需求与补全任务。'],
      blocking: true,
    ));
  }
}
