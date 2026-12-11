import 'dart:convert';

import 'package:prototype_domain/prototype_domain.dart';

import 'config_csv_schema.dart' show configCsvSame;
import 'project_generation.dart';
import 'service_assembly_plan.dart';
import 'service_configuration.dart';
import 'service_design_editing.dart';

typedef ProcessParameterChange = ({
  EffectiveServiceParameter? before,
  EffectiveServiceParameter? after,
});

/// 可审查的放置变更。候选仍是草稿，装配诊断由正式生成准入处理。
final class ServiceProcessMovePreview {
  final BlueprintDocument _base;
  final BlueprintDocument _candidate;
  final String roleId;
  final List<BlueprintObject> sources;
  final BlueprintObject target;
  final List<String> affectedLinks;
  final Map<String, ProcessParameterChange> parameters;
  final List<Diagnostic> newBlockers;

  ServiceProcessMovePreview._(
    this._base,
    this._candidate,
    this.roleId,
    Iterable<BlueprintObject> sources,
    this.target,
    Iterable<String> affectedLinks,
    Map<String, ProcessParameterChange> parameters,
    Iterable<Diagnostic> newBlockers,
  )   : sources = List.unmodifiable(sources),
        affectedLinks = List.unmodifiable(affectedLinks),
        parameters = Map.unmodifiable(parameters),
        newBlockers = List.unmodifiable(newBlockers);

  bool get changed => !identical(_base, _candidate);

  BlueprintDocument accept(BlueprintDocument current) {
    if (!identical(current, _base)) {
      throw const FormatException('设计已变化，请重新预览进程迁移。');
    }
    return _candidate;
  }
}

/// 画板和回放共用现有放置及有效值解析，保留职责与依附对象的 ID。
final class ServiceProcessMove {
  const ServiceProcessMove();

  ServiceProcessMovePreview preview(
    BlueprintDocument source, {
    required String roleId,
    required String processId,
    String processName = '服务进程',
  }) {
    final architecture = source.architecture;
    final role =
        architecture.roles.where((role) => role.id == roleId).singleOrNull;
    if (role == null || ServiceDesign.read(role)?.remote != true) {
      throw const ProjectGenerationException('请选择唯一的服务器职责以配置运行进程。');
    }
    final sources = architecture.deployments
        .where(isSimpleServiceProcess)
        .where((process) => deploymentReferencesRole(process, roleId))
        .toList();
    final edited = const ServiceDesignEditing().placeInProcess(
      source,
      roleId: roleId,
      processId: processId,
      processName: processName,
    );
    final changed = sources.singleOrNull?.id != processId;
    final target = edited.architecture.deployments
        .singleWhere((item) => item.id == processId);
    final affected =
        changed ? _affectedLinks(architecture, roleId) : const <String>[];
    final parameters = <String, ProcessParameterChange>{};
    final blockers = <Diagnostic>[];
    if (changed) {
      final before = ServiceAssemblyPlan.resolve(source);
      final after = ServiceAssemblyPlan.resolve(edited);
      parameters.addAll(_changedParameters(before, after, roleId));
      final existing = before.diagnostics
          .where((item) => item.blocking)
          .map((item) => jsonEncode(item.toJson()))
          .toSet();
      blockers.addAll(after.diagnostics.where(
        (item) =>
            item.blocking && !existing.contains(jsonEncode(item.toJson())),
      ));
    }
    return ServiceProcessMovePreview._(
      source,
      changed ? edited : source,
      roleId,
      sources,
      target,
      affected,
      parameters,
      blockers,
    );
  }

  Iterable<String> _affectedLinks(
      ArchitectureBlueprint architecture, String roleId) {
    final owners = {
      roleId,
      for (final module in architecture.moduleInstances)
        if (module.ownerRef == roleId) module.id,
    };
    final related = {
      ...owners,
      for (final port in architecture.ports)
        if (owners.contains(port.ownerRef)) port.id,
      for (final endpoint in architecture.endpoints)
        if (endpoint.attributes['ownerRef'] == roleId) endpoint.id,
    };
    return architecture.links
        .where((item) =>
            related.contains(item.scopeRef) ||
            item.refs.any(related.contains) ||
            const ['sourceRef', 'targetRef', 'sourcePortRef', 'targetPortRef']
                .any((field) => related.contains(item.attributes[field])))
        .map((item) => item.id);
  }

  Map<String, ProcessParameterChange> _changedParameters(
      ServiceAssemblyPlan before, ServiceAssemblyPlan after, String roleId) {
    final original = before.configurations[roleId]?.values ?? const {};
    final moved = after.configurations[roleId]?.values ?? const {};
    return {
      for (final path in {...original.keys, ...moved.keys})
        if (!configCsvSame(original[path]?.toJson(), moved[path]?.toJson()) ||
            original[path]?.allowsOverride != moved[path]?.allowsOverride)
          path: (before: original[path], after: moved[path]),
    };
  }
}
