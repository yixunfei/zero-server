import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'generation_default_scheme.dart';
import 'service_assembly_plan.dart';
import 'service_configuration.dart';

typedef GenerationDefaultImpact = ({
  ServiceRuntimeParameter parameter,
  String targetId,
  String? processId,
  EffectiveServiceParameter before,
  EffectiveServiceParameter after,
});

/// 默认层的变更先按真实装配计算影响，显式项目或对象值继续按原覆盖规则解析。
final class GenerationDefaultPreview {
  final BlueprintDocument base;
  final BlueprintDocument _candidate;
  final List<GenerationDefaultImpact> affected;
  final List<GenerationDefaultImpact> preserved;
  final Set<String> changedPaths;
  final List<Diagnostic> blockers;

  GenerationDefaultPreview._(
      this.base,
      this._candidate,
      Iterable<GenerationDefaultImpact> affected,
      Iterable<GenerationDefaultImpact> preserved,
      Set<String> changedPaths,
      List<Diagnostic> blockers)
      : affected = List.unmodifiable(affected),
        preserved = List.unmodifiable(preserved),
        changedPaths = Set.unmodifiable(changedPaths),
        blockers = List.unmodifiable(blockers);

  BlueprintDocument apply(BlueprintDocument current) {
    if (!identical(current, base)) {
      throw const FormatException('当前蓝图已变化，请重新预览默认方案。');
    }
    if (blockers.isNotEmpty) {
      throw FormatException(blockers.first.explanation);
    }
    return _candidate;
  }
}

final class GenerationDefaultEditing {
  const GenerationDefaultEditing();

  GenerationDefaultPreview preview(
      BlueprintDocument base, GenerationDefaultScheme scheme) {
    GenerationDefaultScheme? previous;
    try {
      previous = GenerationDefaultScheme.read(base);
    } on FormatException {
      // 旧快照坏损可以用同一个预览入口显式替换。
    }
    final paths = {
      for (final parameter in GenerationDefaultScheme.definitions.values)
        if (_default(previous, parameter) != _default(scheme, parameter))
          parameter.path,
    };
    final next = scheme.install(base);
    if (!ServiceAssemblyPlan.applies(base)) {
      return GenerationDefaultPreview._(base, next, [], [], paths, []);
    }
    final before = ServiceAssemblyPlan.resolve(base);
    final after = ServiceAssemblyPlan.resolve(next);
    final affected = <GenerationDefaultImpact>[];
    final preserved = <GenerationDefaultImpact>[];
    for (final entry in before.configurations.entries) {
      final nextValues = after.configurations[entry.key]?.values;
      if (nextValues == null) continue;
      for (final path in paths) {
        final a = entry.value.values[path];
        final b = nextValues[path];
        if (a == null || b == null) continue;
        final modules = base.architecture.moduleInstances.where((module) =>
            module.ownerRef == entry.key && _ownsField(module, a.parameter));
        if (modules.isEmpty) {
          _record(entry.key, before.processFor(entry.key), a, b, affected,
              preserved);
        } else {
          for (final module in modules) {
            _record(module.id, before.processFor(entry.key),
                a.forModule(module), b.forModule(module), affected, preserved);
          }
        }
      }
    }
    final existing = before.diagnostics.map(_identity).toSet();
    return GenerationDefaultPreview._(base, next, affected, preserved, paths, [
      for (final issue in after.diagnostics)
        if (issue.blocking && !existing.contains(_identity(issue))) issue,
    ]);
  }

  bool _ownsField(ModuleInstanceSpec module, ServiceRuntimeParameter field) =>
      switch (field.appliesTo) {
        'redisCache' =>
          RedisCacheModule.matches(module.definitionRef, module.providerRef),
        'localCache' =>
          module.definitionRef == LocalCacheModule.definitionRef &&
              module.providerRef == LocalCacheModule.providerRef,
        _ => false,
      };

  GenerationDefaultValue _default(
          GenerationDefaultScheme? scheme, ServiceRuntimeParameter parameter) =>
      scheme?.values[parameter.path] ??
      (
        value: parameter.defaultValue,
        source: GenerationDefaultScheme.catalogSource
      );

  String _identity(Diagnostic issue) =>
      '${issue.code}:${issue.path}:${issue.relatedIds}:${issue.explanation}';

  void _record(
      String target,
      String? process,
      EffectiveServiceParameter before,
      EffectiveServiceParameter after,
      List<GenerationDefaultImpact> affected,
      List<GenerationDefaultImpact> preserved) {
    final impact = (
      parameter: before.parameter,
      targetId: target,
      processId: process,
      before: before,
      after: after
    );
    (before.value != after.value || before.source != after.source
            ? affected
            : preserved)
        .add(impact);
  }
}
