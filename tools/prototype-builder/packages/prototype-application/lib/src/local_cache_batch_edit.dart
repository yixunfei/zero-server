import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'local_cache_module_plan.dart';
import 'service_configuration.dart';

/// 一个选中缓存的当前值、修改后值与各自来源。
typedef LocalCacheBatchImpact = ({
  String ownerRef,
  Map<String, EffectiveServiceParameter> before,
  Map<String, EffectiveServiceParameter> after,
});

/// 所有选中实例共享一个候选，由原始蓝图快照保护确认。
final class LocalCacheBatchPreview {
  final BlueprintDocument _base;
  final BlueprintDocument? _candidate;
  final Map<String, LocalCacheBatchImpact> instances;
  final List<Diagnostic> diagnostics;

  LocalCacheBatchPreview._(
    this._base,
    this._candidate,
    Map<String, LocalCacheBatchImpact> instances,
    Iterable<Diagnostic> diagnostics,
  )   : instances = Map.unmodifiable(instances),
        diagnostics = List.unmodifiable(diagnostics);

  bool get canApply => _candidate != null;

  bool currentValuesDiffer(String path) =>
      instances.values.map((item) => item.before[path]?.value).toSet().length >
      1;

  BlueprintDocument accept(BlueprintDocument current) {
    if (!identical(current, _base)) {
      throw const FormatException('设计已变化，请重新预览批量配置。');
    }
    return _candidate ??
        (throw FormatException(
            diagnostics.firstOrNull?.explanation ?? '没有启动参数变更。'));
  }
}

/// 只更新请求中显式列出的字段，null 恢复该字段的继承。
final class LocalCacheBatchEdit {
  const LocalCacheBatchEdit();

  LocalCacheBatchPreview preview(
    BlueprintDocument source,
    List<String> ids,
    Map<String, int?> patch,
  ) {
    if (source.schemaVersion != ModuleInstanceSpec.schemaVersion) {
      throw const FormatException('请先预览并接受 schema 2.0.0 升级。');
    }
    final selected = ids.toSet();
    if (selected.isEmpty || selected.length != ids.length) {
      throw const FormatException('请选择有效且不重复的缓存实例。');
    }
    for (final entry in patch.entries) {
      final field = LocalCacheModule.fields[entry.key];
      if (field == null) {
        throw const FormatException('选择的字段需要是共同的本地缓存启动参数。');
      }
      if (entry.value case final value? when !field.accepts(value)) {
        throw FormatException('${field.label}需要${field.valueDescription}。');
      }
    }
    final modules = source.architecture.moduleInstances;
    final targets =
        modules.where((item) => selected.contains(item.id)).toList();
    if (targets.length != ids.length ||
        targets.map((item) => item.id).toSet().length != ids.length ||
        targets.any((item) =>
            item.definitionRef != LocalCacheModule.definitionRef ||
            item.providerRef != LocalCacheModule.providerRef)) {
      throw const FormatException('选区需要唯一的本地缓存实例。');
    }
    var changed = false;
    final updates = <String, ModuleInstanceSpec>{};
    for (final item in targets) {
      final values = {...item.configuration};
      for (final entry in patch.entries) {
        if (values[entry.key] != entry.value) changed = true;
        if (entry.value case final value?) {
          values[entry.key] = value;
        } else {
          values.remove(entry.key);
        }
      }
      updates[item.id] = item.withConfiguration(values);
    }
    final candidate = changed ? _write(source, updates) : null;
    final issues = <Diagnostic>[];
    final before = _resolve(source, targets, candidate == null ? issues : []);
    final after = candidate == null
        ? before
        : _resolve(candidate, updates.values, issues);
    return LocalCacheBatchPreview._(
      source,
      issues.isEmpty ? candidate : null,
      {
        for (final item in targets)
          item.id: (
            ownerRef: item.ownerRef,
            before: before[item.id]?.configuration ?? const {},
            after: after[item.id]?.configuration ?? const {},
          ),
      },
      issues,
    );
  }

  BlueprintDocument _write(
      BlueprintDocument source, Map<String, ModuleInstanceSpec> updates) {
    final json = source.toJson();
    (json['architecture'] as Map<String, dynamic>)['moduleInstances'] = [
      for (final item in source.architecture.moduleInstances)
        (updates[item.id] ?? item).toJson(),
    ];
    return BlueprintDocument.fromJson(json);
  }

  Map<String, LocalCacheModulePlan> _resolve(
    BlueprintDocument document,
    Iterable<ModuleInstanceSpec> modules,
    List<Diagnostic> issues,
  ) {
    final configurations = <String, ServiceConfiguration?>{};
    final plans = <String, LocalCacheModulePlan>{};
    for (final module in modules) {
      final configuration = configurations.putIfAbsent(module.ownerRef, () {
        final roles = document.architecture.roles
            .where((role) => role.id == module.ownerRef);
        final owner =
            roles.length == 1 ? ServiceDesign.read(roles.single) : null;
        if (owner == null) return null;
        final resolved =
            const ServiceConfigurationResolver().resolve(document, owner);
        issues.addAll(resolved.diagnostics.where((issue) => issue.blocking));
        return resolved;
      });
      final plan =
          LocalCacheModulePlan.resolve(document, module, configuration, issues);
      if (plan != null) plans[module.id] = plan;
    }
    return plans;
  }
}
