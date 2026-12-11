import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'local_cache_module_plan.dart';
import 'service_configuration.dart';

/// 一次模块归属编辑的候选。已解析配置及受影响关系可在确认前检查。
final class ModuleOwnerMovePreview {
  final BlueprintDocument _base;
  final BlueprintDocument? _candidate;
  final ModuleInstanceSpec module;
  final String targetOwner;
  final List<String> affectedLinks;
  final Map<String, EffectiveServiceParameter> before;
  final Map<String, EffectiveServiceParameter> after;
  final List<Diagnostic> diagnostics;

  ModuleOwnerMovePreview._(
    this._base,
    this._candidate,
    this.module,
    this.targetOwner,
    Iterable<String> links,
    LocalCacheModulePlan? original,
    LocalCacheModulePlan? moved,
    Iterable<Diagnostic> diagnostics,
  )   : affectedLinks = List.unmodifiable(links),
        before = original?.configuration ?? const {},
        after = moved?.configuration ?? const {},
        diagnostics = List.unmodifiable(diagnostics);

  bool get canApply => _candidate != null;

  /// 候选只适用于生成预览时的快照。失败保留原设计。
  BlueprintDocument accept(BlueprintDocument current) {
    if (!identical(current, _base)) {
      throw const FormatException('设计已变化，请重新预览模块归属。');
    }
    return _candidate ?? (throw FormatException(diagnostics.first.explanation));
  }
}

/// 调整职责归属，模块及端口身份由原对象保留。
final class ModuleOwnerMove {
  const ModuleOwnerMove();

  static bool supports(ModuleInstanceSpec module) =>
      module.isPlanningOnly || _isLocalCache(module);

  static bool _isLocalCache(ModuleInstanceSpec module) =>
      module.definitionRef == LocalCacheModule.definitionRef &&
      module.providerRef == LocalCacheModule.providerRef;

  ModuleOwnerMovePreview preview(
    BlueprintDocument source,
    String moduleId,
    String targetOwner,
  ) {
    if (source.schemaVersion != ModuleInstanceSpec.schemaVersion) {
      throw const FormatException('请先预览并接受 schema 2.0.0 升级。');
    }
    final graph = source.architecture;
    final instances =
        graph.moduleInstances.where((item) => item.id == moduleId);
    if (instances.length != 1 || _countIdentifier(source, moduleId) != 1) {
      throw const FormatException('请选择唯一的模块。');
    }
    final module = instances.single;
    final beforeOwner = _owner(source, module.ownerRef);
    final afterOwner = _owner(source, targetOwner);
    if (beforeOwner.id == afterOwner.id) {
      throw const FormatException('请选择另一项职责。');
    }
    if (!supports(module)) {
      throw const FormatException('该模块的运行归属尚不支持移动。');
    }
    final isLocalCache = _isLocalCache(module);
    final portIds = {
      ...module.portRefs,
      for (final port in graph.ports)
        if (port.ownerRef == module.id) port.id,
    };
    final owned = {module.id, ...portIds};
    final links = graph.links.where((item) => _refersTo(item, owned)).toList();
    final involved = {...owned, ...links.map((item) => item.id)};
    final issues = _portIssues(source, involved).toList();
    issues.addAll(_attachmentIssues(source, involved, module));
    for (final item in links) {
      final link = ArchitecturePortLink.read(item);
      if (link == null || !_supportsLink(link, isLocalCache)) {
        issues.add(_issue(module.id, '关系 ${item.id} 的运行绑定需要先处理。'));
      }
    }
    if (graph.ports.any((port) =>
        portIds.contains(port.id) && port.transportBindingRef != null)) {
      issues.add(_issue(module.id, '模块端口引用了监听，请先处理监听归属。'));
    }
    final json = source.toJson();
    (json['architecture'] as Map<String, dynamic>)['moduleInstances'] = [
      for (final current in graph.moduleInstances)
        if (current.id == moduleId)
          {...current.toJson(), 'ownerRef': targetOwner}
        else
          current.toJson(),
    ];
    final candidate = BlueprintDocument.fromJson(json);
    final moved = candidate.architecture.moduleInstances
        .singleWhere((item) => item.id == moduleId);
    if (issues.isEmpty) issues.addAll(_portIssues(candidate, involved));
    final before = isLocalCache
        ? _cache(source, module, beforeOwner, involved, issues)
        : null;
    final after = isLocalCache
        ? _cache(candidate, moved, afterOwner, involved, issues)
        : null;
    if (before != null && after != null) {
      issues.addAll(_orphanedCacheConfiguration(candidate, before));
    }
    return ModuleOwnerMovePreview._(
      source,
      issues.isEmpty ? candidate : null,
      module,
      targetOwner,
      links.map((item) => item.id),
      before,
      after,
      issues,
    );
  }

  Iterable<Diagnostic> _orphanedCacheConfiguration(
    BlueprintDocument candidate,
    LocalCacheModulePlan before,
  ) sync* {
    final oldOwner = _owner(candidate, before.spec.ownerRef);
    final scoped = candidate.configuration.where((value) =>
        value.scope == ScopeKind.role &&
        value.scopeRef == oldOwner.id &&
        before.configuration.containsKey(value.path));
    if (scoped.isEmpty) return;
    final remaining =
        const ServiceConfigurationResolver().resolve(candidate, oldOwner);
    for (final value in scoped) {
      if (!remaining.values.containsKey(value.path)) {
        yield Diagnostic(
          code: 'ARCH-MODULE-OWNER-02',
          path: 'configuration.${value.path}',
          severity: DiagnosticSeverity.error,
          relatedIds: [before.spec.id, oldOwner.id],
          explanation: '源职责 ${oldOwner.id} 的缓存覆盖将失去读取方，请先处理该职责的覆盖。',
          blocking: true,
        );
      }
    }
  }

  ServiceDesign _owner(BlueprintDocument source, String id) {
    final graph = source.architecture;
    final matches = graph.roles.where((role) => role.id == id);
    final owner =
        matches.length == 1 ? ServiceDesign.read(matches.single) : null;
    if (owner == null || _countIdentifier(source, id) != 1) {
      throw const FormatException('请选择 ID 唯一且已声明职责的服务。');
    }
    return owner;
  }

  int _countIdentifier(BlueprintDocument source, String id) => [
        source.project.id,
        ...source.architecture.allObjects.map((item) => item.id),
        ...source.architecture.ports.map((item) => item.id),
        ...source.architecture.moduleInstances.map((item) => item.id),
        ...source.requirements.nodes.map((item) => item.id),
        ...source.requirements.acceptanceCases.map((item) => item.id),
      ].where((value) => value == id).length;

  Iterable<Diagnostic> _attachmentIssues(BlueprintDocument source,
      Set<String> involved, ModuleInstanceSpec module) sync* {
    final graph = source.architecture;
    final links = graph.links.toSet();
    for (final object in graph.allObjects) {
      if (!links.contains(object) && _refersTo(object, involved)) {
        yield _issue(module.id, '${object.id} 引用了需重新核对归属的模块或端口。');
      }
    }
    for (final contract in source.contracts) {
      if (involved.contains(contract.portRef) ||
          involved.contains(contract.stateOwnerRef) ||
          involved.contains(contract.executionDomainRef)) {
        yield _issue(module.id, '${contract.id} 引用了需重新核对归属的能力端口。');
      }
    }
    if (source.bindings.any((item) => involved.contains(item.moduleId)) ||
        source.configuration.any((item) => involved.contains(item.scopeRef)) ||
        source.selections.any((item) => involved.contains(item.scopeRef))) {
      yield _issue(module.id, '请先处理模块的提供方绑定、附加配置或能力选择。');
    }
    if (module.isPlanningOnly && module.configuration.isNotEmpty) {
      yield _issue(module.id, '规划模块含未接通的启动参数。');
    }
  }

  bool _refersTo(BlueprintObject object, Set<String> ids) {
    bool contains(Object? value) => switch (value) {
          List() => value.any(contains),
          Map() => value.values.any(contains),
          _ => ids.contains(value),
        };
    return ids.contains(object.scopeRef) ||
        object.refs.any(ids.contains) ||
        contains(object.attributes);
  }

  bool _supportsLink(ArchitecturePortLink link, bool isLocalCache) =>
      link.object.scope == ScopeKind.project &&
      link.object.scopeRef == null &&
      link.object.attributes.keys.every(
        (key) =>
            const {
              'kind',
              'sourcePortRef',
              'targetPortRef',
              'interaction',
              'viaRef'
            }.contains(key) ||
            (isLocalCache &&
                key == PortResourceBinding.field &&
                link.resourceBinding == PortResourceBinding.localCache),
      );

  Iterable<Diagnostic> _portIssues(
          BlueprintDocument document, Set<String> ids) =>
      validateArchitecturePorts(document).where(
          (issue) => issue.blocking && issue.relatedIds.any(ids.contains));

  LocalCacheModulePlan? _cache(
    BlueprintDocument document,
    ModuleInstanceSpec module,
    ServiceDesign owner,
    Set<String> involved,
    List<Diagnostic> issues,
  ) {
    final configuration =
        const ServiceConfigurationResolver().resolve(document, owner);
    issues.addAll(configuration.diagnostics.where((issue) => issue.blocking));
    final modulePlan =
        LocalCacheModulePlan.resolve(document, module, configuration, issues);
    if (modulePlan != null) {
      final accessIssues = <Diagnostic>[];
      // 解析器实际消耗这份列表，包含归属改变后的实例。
      LocalCacheAccessPlan.resolve(document, [modulePlan], accessIssues)
          .toList();
      issues.addAll(accessIssues.where((issue) =>
          issue.relatedIds.isNotEmpty &&
          involved.contains(issue.relatedIds.first)));
    }
    return modulePlan;
  }

  Diagnostic _issue(String moduleId, String explanation) => Diagnostic(
        code: 'ARCH-MODULE-OWNER-01',
        severity: DiagnosticSeverity.error,
        path: 'architecture.moduleInstances.$moduleId.ownerRef',
        relatedIds: [moduleId],
        explanation: explanation,
        blocking: true,
      );
}
