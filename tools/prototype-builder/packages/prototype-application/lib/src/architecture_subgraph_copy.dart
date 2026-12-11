import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'local_cache_module_plan.dart';
import 'service_assembly_plan.dart';
import 'service_configuration.dart';
import 'service_editing_ids.dart';
import 'service_message_plan.dart';

/// 仅由共享编辑用例创建，确认时要求同一份语义快照。
final class ArchitectureSubgraphCopyPreview {
  final BlueprintDocument _base;
  final BlueprintDocument? _source;
  final BlueprintDocument? _candidate;
  final Map<String, String> idMapping;
  final List<String> disconnectedLinks;
  final List<String> retainedContracts;
  final List<String> importedContracts;
  final Map<String, Map<String, EffectiveServiceParameter>> cacheConfiguration;
  final List<LocalCacheAccessPlan> cacheAccesses;

  /// 已核对端口、职责和契约映射的副本请求。
  final List<ServiceCallLink> requestCalls;

  /// 按实际装配核对的副本消息路由和参与职责的本地预算。
  final List<ServiceMessagePlan> messageRoutes;
  final Map<String, Map<String, EffectiveServiceParameter>>
      messageConfiguration;

  /// 选区断开运行关系后仍保留在草稿里的显式预算。
  final List<ConfigValue> unboundMessageConfiguration;
  final List<String> blockers;

  ArchitectureSubgraphCopyPreview._(
    this._base, {
    BlueprintDocument? source,
    BlueprintDocument? candidate,
    Map<String, String> ids = const {},
    Iterable<String> disconnected = const [],
    Iterable<String> retained = const [],
    Iterable<String> imported = const [],
    Map<String, Map<String, EffectiveServiceParameter>> caches = const {},
    Iterable<LocalCacheAccessPlan> accesses = const [],
    Iterable<ServiceCallLink> requests = const [],
    Iterable<ServiceMessagePlan> messages = const [],
    Map<String, Map<String, EffectiveServiceParameter>> messageSettings =
        const {},
    Iterable<ConfigValue> unboundMessageSettings = const [],
    Iterable<String> blockers = const [],
  })  : _source = source,
        _candidate = candidate,
        idMapping = Map.unmodifiable(ids),
        disconnectedLinks = List.unmodifiable(disconnected),
        retainedContracts = List.unmodifiable(retained),
        importedContracts = List.unmodifiable(imported),
        cacheConfiguration = Map.unmodifiable(caches),
        cacheAccesses = List.unmodifiable(accesses),
        requestCalls = List.unmodifiable(requests),
        messageRoutes = List.unmodifiable(messages),
        messageConfiguration = Map.unmodifiable(messageSettings),
        unboundMessageConfiguration = List.unmodifiable(unboundMessageSettings),
        blockers = List.unmodifiable(blockers);

  bool get canApply => _candidate != null;

  /// 跨蓝图导入还需核对同一份源快照。确认返回候选，输入始终只读。
  BlueprintDocument accept(BlueprintDocument current,
      {BlueprintDocument? source}) {
    if (!identical(current, _base) || !identical(_source, source)) {
      throw const FormatException('设计已变化，请重新预览子图。');
    }
    return _candidate ?? (throw FormatException(blockers.first));
  }
}

/// 复制逻辑职责及其支持的子图，预览与确认共用实际装配校验。
final class ArchitectureSubgraphCopy {
  const ArchitectureSubgraphCopy();

  ArchitectureSubgraphCopyPreview preview(
    BlueprintDocument base,
    Set<String> roleIds, {
    BlueprintDocument? into,
  }) {
    final destination = into ?? base;
    final source = into == null ? null : base;
    if (base.schemaVersion != ModuleInstanceSpec.schemaVersion ||
        destination.schemaVersion != ModuleInstanceSpec.schemaVersion) {
      return ArchitectureSubgraphCopyPreview._(destination,
          source: source, blockers: ['请先预览并接受 schema 2.0.0 升级。']);
    }
    if (roleIds.isEmpty) {
      return ArchitectureSubgraphCopyPreview._(destination,
          source: source, blockers: ['请选择要复制的逻辑职责。']);
    }
    return _Subgraph(base, roleIds, into).preview();
  }
}

final class _Subgraph {
  final BlueprintDocument base;
  final BlueprintDocument? into;
  final Set<String> roleIds;
  final blockers = <String>{};
  final disconnected = <String>{};
  final contracts = <String>{};
  final matchedTargetContracts = <String>{};
  final imports = <BlueprintObject>[];
  final internalLinks = <ArchitecturePortLink>[];
  final messageOverrides = <ConfigValue>[];

  _Subgraph(this.base, this.roleIds, this.into);

  ArchitectureBlueprint get graph => base.architecture;
  BlueprintDocument get destination => into ?? base;
  late final roles =
      graph.roles.where((role) => roleIds.contains(role.id)).toList();
  late final localRoles = {
    for (final role in roles)
      if (role.attributes['runtimeLocation'] ==
          ServiceRuntimeLocation.local.name)
        role.id,
  };
  late final modules = graph.moduleInstances
      .where((module) => roleIds.contains(module.ownerRef))
      .toList();
  late final owners = {...roleIds, ...modules.map((module) => module.id)};
  late final ports =
      graph.ports.where((port) => owners.contains(port.ownerRef)).toList();
  late final portIds = ports.map((port) => port.id).toSet();
  late final sourceAssembly = ServiceAssemblyPlan.resolve(base);
  late final sourceMessageRoutes = {
    for (final route in sourceAssembly.messages.where(_isLocalMessageRoute))
      route.id: route,
  };
  late final sourceMessageRoles = {
    for (final route in sourceMessageRoutes.values) ...[
      route.source.id,
      route.target.id
    ],
  };
  late final caches = modules
      .where((module) =>
          module.definitionRef == LocalCacheModule.definitionRef &&
          module.providerRef == LocalCacheModule.providerRef)
      .toList();

  ArchitectureSubgraphCopyPreview preview() {
    final counts = <String, int>{};
    for (final id in [
      base.project.id,
      ...graph.allObjects.map((object) => object.id),
      ...graph.moduleInstances.map((module) => module.id),
      ...graph.ports.map((port) => port.id),
      ...base.requirements.nodes.map((node) => node.id),
      ...base.requirements.acceptanceCases.map((item) => item.id),
    ]) {
      counts.update(id, (count) => count + 1, ifAbsent: () => 1);
    }
    final knownRoles = roles.map((role) => role.id).toSet();
    for (final id in roleIds) {
      if (!knownRoles.contains(id) || counts[id] != 1) {
        blockers.add('$id 需要对应唯一的逻辑职责。');
      }
    }
    _inspectRoles();
    final cacheModules = caches.toSet();
    for (final module in modules) {
      if (counts[module.id] != 1) {
        blockers.add('${module.id} 需要唯一的模块标识。');
      } else if (!cacheModules.contains(module) &&
          (module.configuration.isNotEmpty ||
              !(module.isPlanningOnly ||
                  module.isPortModule &&
                      localRoles.contains(module.ownerRef)))) {
        blockers.add('${module.id} 的运行配置暂不支持复制。');
      }
    }
    _inspectPorts();
    _inspectLinks();
    final selected = {
      ...owners,
      ...portIds,
      ...internalLinks.map((link) => link.object.id)
    };
    _inspectAttachments(selected);
    for (final issue in validateArchitecturePorts(base)) {
      if (issue.relatedIds.any(selected.contains) ||
          issue.relatedIds.any(contracts.contains)) {
        blockers.add('${issue.path} ${issue.explanation}');
      }
    }
    if (blockers.isNotEmpty) return _result();
    final reserved = ServiceEditingIds.reservedStrings(destination);
    if (into != null) _inspectTargetContracts(reserved);
    return blockers.isEmpty ? _copy(reserved) : _result();
  }

  void _inspectRoles() {
    for (final role in roles) {
      try {
        final design = ServiceDesign.read(role);
        if (design != null &&
            design.features.isEmpty &&
            ModuleInstanceSpec.isValidId(role.id) &&
            role.name.trim().isNotEmpty &&
            role.kind == 'role' &&
            role.scope == ScopeKind.role &&
            role.scopeRef == null &&
            role.refs.isEmpty &&
            role.attributes.keys
                .every(const {'runtimeLocation', 'serviceFeatures'}.contains)) {
          continue;
        }
      } on FormatException {
        // 统一报告对象边界，避免将属性值带入预览。
      }
      blockers.add('${role.id} 含既有职责分配、引用或无法识别的字段。');
    }
  }

  void _inspectPorts() {
    final typedContracts = {
      for (final item in graph.protocols)
        if (OperationContract.isDeclared(item) ||
            MessagePayloadContract.isDeclared(item))
          item.id,
    };
    for (final port in ports) {
      if (port.transportBindingRef != null) {
        blockers.add('${port.id} 已绑定监听端点。');
      }
      if (port.contractRef case final ref?) {
        if (typedContracts.contains(ref)) {
          contracts.add(ref);
        } else {
          blockers.add('${port.id} 引用的 $ref 需要是已有类型化操作或消息契约。');
        }
      }
    }
  }

  void _inspectLinks() {
    final selected = {...owners, ...portIds};
    for (final object in graph.links) {
      if (!_objectTouches(object, selected)) continue;
      final link = ArchitecturePortLink.read(object);
      if (link == null) {
        blockers.add('${object.id} 的关系类型或引用需要先修正。');
        continue;
      }
      final bothInside = portIds.contains(link.sourcePortRef) &&
          portIds.contains(link.targetPortRef);
      if (!bothInside) {
        disconnected.add(object.id);
        continue;
      }
      final localCache = link.resourceBinding == PortResourceBinding.localCache;
      final localRequest = link.viaRef == null &&
          link.requestBinding?.transport == ServiceCallTransport.inProcess &&
          link.requestBinding?.stateOwner == null;
      final localMessage = _isLocalMessageLink(link);
      if (object.scope != ScopeKind.project ||
          object.scopeRef != null ||
          object.refs.length != (link.viaRef == null ? 2 : 3) ||
          !object.attributes.keys.every(
            (key) =>
                const {
                  'kind',
                  'sourcePortRef',
                  'targetPortRef',
                  'interaction',
                  'viaRef',
                }.contains(key) ||
                (localCache && key == PortResourceBinding.field) ||
                (localRequest && key == PortRequestBinding.field) ||
                (localMessage && key == PortMessageBinding.field),
          )) {
        blockers.add('${object.id} 含运行绑定或附加引用。');
        continue;
      }
      if (link.viaRef == null) {
        internalLinks.add(link);
      } else {
        disconnected.add(object.id);
      }
    }
  }

  void _inspectTargetContracts(Set<String> reserved) {
    if (contracts.isEmpty) return;
    final originals = {for (final item in graph.protocols) item.id: item};
    final targetProtocols = destination.architecture.protocols;
    for (final id in contracts) {
      final original = originals[id]!;
      final matches = targetProtocols.where((item) => item.id == id).toList();
      if (matches.isEmpty && reserved.add(id)) {
        imports.add(original.copyWith(status: const ObjectStatus()));
      } else if (matches.length == 1 &&
          _sameJson(original.attributes, matches.single.attributes)) {
        matchedTargetContracts.add(id);
      } else {
        blockers.add('$id 在目标蓝图已占用，或协议定义与源蓝图不一致。');
      }
    }
  }

  void _inspectAttachments(Set<String> selected) {
    final primary = {...roles, ...graph.links};
    for (final item in graph.allObjects) {
      if (!primary.contains(item) && _objectTouches(item, selected)) {
        blockers.add('${item.id} 含选中对象的部署、资源或配置引用。');
      }
    }
    for (final item in base.configuration) {
      if (!selected.contains(item.scopeRef)) continue;
      if (item.scope == ScopeKind.role &&
          item.path.startsWith(serviceLocalCallParameterPrefix) &&
          sourceMessageRoles.contains(item.scopeRef)) {
        final configuration = sourceAssembly.configurations[item.scopeRef]!;
        final issues = configuration.diagnostics.where(
          (issue) =>
              issue.blocking && issue.path == 'configuration.${item.path}',
        );
        if (configuration.values.containsKey(item.path) && issues.isEmpty) {
          messageOverrides.add(item);
          continue;
        }
        for (final issue in issues) {
          blockers.add('${item.scopeRef} ${issue.path} ${issue.explanation}');
        }
      }
      blockers.add('${item.scopeRef} 含独立配置覆盖 ${item.path}。');
    }
    for (final item in base.selections) {
      if (selected.contains(item.scopeRef))
        blockers.add('${item.scopeRef} 含能力选择。');
    }
    for (final item in base.requirements.nodes) {
      if (selected.contains(item.ownerRef))
        blockers.add('${item.id} 已分配给选中的职责。');
    }
    for (final item in base.contracts) {
      if (selected.contains(item.portRef) ||
          selected.contains(item.stateOwnerRef) ||
          selected.contains(item.executionDomainRef)) {
        blockers.add('${item.id} 含现有能力绑定。');
      }
    }
    for (final item in base.bindings) {
      if (selected.contains(item.moduleId))
        blockers.add('${item.moduleId} 含现有提供方绑定。');
    }
  }

  ArchitectureSubgraphCopyPreview _copy(Set<String> reserved) {
    final sourceIds = into == null
        ? const <String>{}
        : ServiceEditingIds.reservedStrings(base);
    final allocation = ServiceEditingIds.allocateBatch(
        destination, {'role': roles.length, 'call': internalLinks.length},
        persist: true, additionallyReserved: sourceIds);
    final ids = <String, String>{
      for (final (index, role) in roles.indexed)
        role.id: allocation.ids['role']![index],
      for (final (index, link) in internalLinks.indexed)
        link.object.id: allocation.ids['call']![index],
    };
    reserved
      ..addAll(sourceIds)
      ..addAll(ids.values);
    final suffixes = <String, int>{};
    String allocate(String stem) {
      var suffix = suffixes[stem] ?? 1;
      while (!reserved.add('$stem.$suffix')) {
        suffix++;
      }
      suffixes[stem] = suffix + 1;
      return '$stem.$suffix';
    }

    for (final module in modules) {
      ids[module.id] = allocate('module.${ids[module.ownerRef]}');
    }
    for (final port in ports) {
      ids[port.id] = allocate('port.${ids[port.ownerRef]}');
    }
    final overrides = [
      for (final value in messageOverrides)
        ConfigValue.fromJson(
            {...value.toJson(), 'scopeRef': ids[value.scopeRef]}),
    ];
    final candidate = _write(ids, allocation.extensions, overrides);
    final copied = ids.values.toSet();
    for (final issue in validateArchitecturePorts(candidate)) {
      if (issue.relatedIds.any(copied.contains) ||
          (into != null && issue.relatedIds.any(contracts.contains))) {
        blockers.add('${issue.path} ${issue.explanation}');
      }
    }
    final caches = _inspectCacheCopies(candidate, ids);
    late final assembly = ServiceAssemblyPlan.resolve(candidate);
    final requestLinks =
        internalLinks.where((link) => link.requestBinding != null);
    final requests = requestLinks.isEmpty || blockers.isNotEmpty
        ? const <ServiceCallLink>[]
        : _inspectRequestCopies(requestLinks, assembly, ids);
    final messageLinks = internalLinks.where(_isLocalMessageLink);
    final messageSettings = <String, Map<String, EffectiveServiceParameter>>{};
    final messages = messageLinks.isEmpty || blockers.isNotEmpty
        ? const <ServiceMessagePlan>[]
        : _inspectMessageCopies(messageLinks, assembly, ids, messageSettings);
    return blockers.isEmpty
        ? _result(
            candidate: candidate,
            ids: ids,
            caches: caches.configuration,
            accesses: caches.accesses,
            requests: requests,
            messages: messages,
            messageSettings: messageSettings,
            unboundMessageSettings: [
              for (final value in overrides)
                if (!assembly.localCallServices.contains(value.scopeRef)) value,
            ],
          )
        : _result();
  }

  void _inspectAssemblyLinks(
    Iterable<ArchitecturePortLink> selected,
    ServiceAssemblyPlan destinationAssembly,
    Map<String, String> ids,
  ) {
    final originalLinks = selected.map((link) => link.object.id).toSet();
    final copiedLinks = originalLinks.map((id) => ids[id]!).toSet();
    for (final (plan, relevant) in [
      (sourceAssembly, originalLinks),
      (destinationAssembly, copiedLinks)
    ]) {
      for (final issue in plan.diagnostics) {
        if (issue.blocking && issue.relatedIds.any(relevant.contains)) {
          blockers.add('${issue.path} ${issue.explanation}');
        }
      }
    }
  }

  List<ServiceCallLink> _inspectRequestCopies(
    Iterable<ArchitecturePortLink> selected,
    ServiceAssemblyPlan after,
    Map<String, String> ids,
  ) {
    _inspectAssemblyLinks(selected, after, ids);
    if (blockers.isNotEmpty) return const [];
    final originalCalls = {
      for (final call in sourceAssembly.calls) call.id: call
    };
    final copiedCalls = {for (final call in after.calls) call.id: call};

    final participants = <String>{};
    final result = <ServiceCallLink>[];
    for (final link in selected) {
      final id = link.object.id;
      final original = originalCalls[id];
      final copy = copiedCalls[ids[id]];
      if (original == null || copy == null) {
        blockers.add('$id 的原关系和副本需要有效的同进程请求装配，请检查运行边界。');
        continue;
      }
      if (ids[original.source] != copy.source ||
          ids[original.target] != copy.target ||
          ids[original.sourceModuleRef] != copy.sourceModuleRef ||
          ids[original.targetModuleRef] != copy.targetModuleRef ||
          ids[link.sourcePortRef] != copy.portLink?.sourcePortRef ||
          ids[link.targetPortRef] != copy.portLink?.targetPortRef ||
          original.operationContract?.id != copy.operationContract?.id ||
          !_sameJson(link.requestBinding!.toJson(),
              copy.portLink?.requestBinding?.toJson())) {
        blockers.add('$id 的请求端口、职责或运行绑定无法重映射。');
        continue;
      }
      participants.addAll([original.source, original.target]);
      result.add(copy);
    }
    for (final role in participants) {
      final original = sourceAssembly.configurations[role];
      final copy = after.configurations[ids[role]];
      if (original == null || copy == null) {
        blockers.add('$role 的原职责和副本需要可解析的同进程调用配置。');
      } else {
        _inspectRequestConfiguration(role, original, copy);
      }
    }
    return result;
  }

  List<ServiceMessagePlan> _inspectMessageCopies(
    Iterable<ArchitecturePortLink> selected,
    ServiceAssemblyPlan after,
    Map<String, String> ids,
    Map<String, Map<String, EffectiveServiceParameter>> settings,
  ) {
    _inspectAssemblyLinks(selected, after, ids);
    if (blockers.isNotEmpty) return const [];
    final copiedRoutes = {
      for (final route in after.messages.where(_isLocalMessageRoute))
        route.id: route,
    };
    final participants = <String>{};
    final result = <ServiceMessagePlan>[];
    for (final link in selected) {
      final id = link.object.id;
      final original = sourceMessageRoutes[id];
      final copy = copiedRoutes[ids[id]];
      if (original == null || copy == null) {
        blockers.add('$id 的原关系和副本需要有效的本地消息装配。');
        continue;
      }
      if (ids[original.source.id] != copy.source.id ||
          ids[original.target.id] != copy.target.id ||
          ids[original.sourceModuleRef] != copy.sourceModuleRef ||
          ids[original.targetModuleRef] != copy.targetModuleRef ||
          ids[link.sourcePortRef] != copy.link.sourcePortRef ||
          ids[link.targetPortRef] != copy.link.targetPortRef ||
          original.contract.wireMessage != copy.contract.wireMessage ||
          copy.link.interaction != link.interaction ||
          !_sameJson(link.messageBinding!.toJson(),
              copy.link.messageBinding!.toJson())) {
        blockers.add('$id 的消息端口、职责、契约或投递策略无法重映射。');
        continue;
      }
      participants.addAll([original.source.id, original.target.id]);
      result.add(copy);
    }
    for (final role in participants) {
      final copy = ids[role]!;
      settings[copy] = _inspectMessageConfiguration(role,
          sourceAssembly.configurations[role]!, after.configurations[copy]!);
    }
    return result;
  }

  Map<String, EffectiveServiceParameter> _inspectMessageConfiguration(
    String role,
    ServiceConfiguration before,
    ServiceConfiguration after,
  ) {
    for (final issue in [...before.diagnostics, ...after.diagnostics]) {
      if (issue.blocking && _isLocalCommunicationSetting(issue.path)) {
        blockers.add('$role ${issue.path} ${issue.explanation}');
      }
    }
    if (before.callTracing != after.callTracing) {
      blockers.add('$role 的有效消息追踪设置会因复制而改变。');
    }
    final result = <String, EffectiveServiceParameter>{};
    for (final entry in before.values.entries) {
      if (!entry.key.startsWith(serviceLocalCallParameterPrefix)) continue;
      final original = entry.value;
      final copy = after.values[entry.key];
      if (copy == null ||
          original.value != copy.value ||
          original.allowsOverride != copy.allowsOverride ||
          !_sameJson(
              _configurationLayers(original), _configurationLayers(copy))) {
        blockers.add('$role 的 ${entry.key} 无法保持有效预算、配置层级或覆盖锁。');
        continue;
      }
      result[entry.key] = copy;
    }
    return Map.unmodifiable(result);
  }

  void _inspectRequestConfiguration(
      String role, ServiceConfiguration before, ServiceConfiguration after) {
    for (final issue in [...before.diagnostics, ...after.diagnostics]) {
      if (issue.blocking && _isLocalCommunicationSetting(issue.path)) {
        blockers.add('${issue.path} ${issue.explanation}');
      }
    }
    final budgets = before.values.entries.where(
        (entry) => entry.key.startsWith(serviceLocalCallParameterPrefix));
    if (before.callTracing != after.callTracing ||
        budgets.any(
            (entry) => after.values[entry.key]?.value != entry.value.value)) {
      blockers.add('$role 的有效同进程调用预算或追踪设置会因复制而改变。');
    }
  }

  ({
    Map<String, Map<String, EffectiveServiceParameter>> configuration,
    List<LocalCacheAccessPlan> accesses,
  }) _inspectCacheCopies(BlueprintDocument candidate, Map<String, String> ids) {
    if (caches.isEmpty) {
      return (
        configuration: const {},
        accesses: _inspectCacheAccesses(candidate, ids, const [], const []),
      );
    }
    final copiedModules = {
      for (final module in candidate.architecture.moduleInstances)
        module.id: module,
    };
    final originalRoles = {for (final role in roles) role.id: role};
    final copiedRoles = {
      for (final role in candidate.architecture.roles) role.id: role,
    };
    final sources = <String, ServiceConfiguration>{};
    final targets = <String, ServiceConfiguration>{};
    const resolver = ServiceConfigurationResolver();
    final result = <String, Map<String, EffectiveServiceParameter>>{};
    final originalPlans = <LocalCacheModulePlan>[];
    final copiedPlans = <LocalCacheModulePlan>[];
    for (final source in caches) {
      final target = copiedModules[ids[source.id]]!;
      final originalOwner = sources.putIfAbsent(
        source.ownerRef,
        () => resolver.resolve(
          base,
          ServiceDesign.read(originalRoles[source.ownerRef]!)!,
        ),
      );
      final newOwner = targets.putIfAbsent(
        target.ownerRef,
        () => resolver.resolve(
          candidate,
          ServiceDesign.read(copiedRoles[target.ownerRef]!)!,
        ),
      );
      final issues = <Diagnostic>[];
      final before = LocalCacheModulePlan.resolve(
        base,
        source,
        originalOwner,
        issues,
      );
      final after = LocalCacheModulePlan.resolve(
        candidate,
        target,
        newOwner,
        issues,
      );
      for (final issue in [
        ...issues,
        ...originalOwner.diagnostics,
        ...newOwner.diagnostics,
      ]) {
        if (issue.blocking) blockers.add('${issue.path} ${issue.explanation}');
      }
      if (before == null || after == null) continue;
      if (before.configuration.entries.any(
        (entry) => after.configuration[entry.key]!.value != entry.value.value,
      )) {
        blockers.add('${source.id} 的有效缓存参数会因归属变化而改变。');
        continue;
      }
      result[target.id] = after.configuration;
      originalPlans.add(before);
      copiedPlans.add(after);
    }
    return (
      configuration: result,
      accesses: _inspectCacheAccesses(
        candidate,
        ids,
        originalPlans,
        copiedPlans,
      ),
    );
  }

  List<LocalCacheAccessPlan> _inspectCacheAccesses(
    BlueprintDocument candidate,
    Map<String, String> ids,
    List<LocalCacheModulePlan> originalPlans,
    List<LocalCacheModulePlan> copiedPlans,
  ) {
    final selected = {
      for (final link in internalLinks)
        if (link.resourceBinding == PortResourceBinding.localCache)
          link.object.id: ids[link.object.id]!,
    };
    if (selected.isEmpty || blockers.isNotEmpty) return const [];

    Map<String, LocalCacheAccessPlan> resolve(
      BlueprintDocument document,
      List<LocalCacheModulePlan> modules,
      Set<String> linkIds,
    ) {
      final issues = <Diagnostic>[];
      final plans = {
        for (final access
            in LocalCacheAccessPlan.resolve(document, modules, issues))
          if (linkIds.contains(access.id)) access.id: access,
      };
      for (final issue in issues) {
        if (linkIds.contains(issue.relatedIds.first)) {
          blockers.add('${issue.path} ${issue.explanation}');
        }
      }
      return plans;
    }

    final originals = resolve(base, originalPlans, selected.keys.toSet());
    final copies = resolve(candidate, copiedPlans, selected.values.toSet());
    final result = <LocalCacheAccessPlan>[];
    for (final entry in selected.entries) {
      final original = originals[entry.key];
      final copy = copies[entry.value];
      if (original == null || copy == null) continue;
      if (ids[original.owner] != copy.owner ||
          ids[original.module.spec.id] != copy.module.spec.id) {
        blockers.add('${original.id} 的缓存借用归属无法重映射。');
      } else {
        result.add(copy);
      }
    }
    if (result.length != selected.length && blockers.isEmpty) {
      blockers.add('本地缓存借用需要有效的原关系和副本关系。');
    }
    return result;
  }

  BlueprintDocument _write(
    Map<String, String> ids,
    Map<String, dynamic> extensions,
    List<ConfigValue> overrides,
  ) {
    final json = destination.toJson();
    final existing = destination.architecture;
    final architecture = json['architecture'] as Map<String, dynamic>;
    architecture['roles'] = [
      ...existing.roles.map((role) => role.toJson()),
      for (final role in roles)
        role
            .copyWith(
              id: ids[role.id],
              name: '${role.name} 副本',
              status: const ObjectStatus(),
            )
            .toJson(),
    ];
    architecture['moduleInstances'] = [
      ...existing.moduleInstances.map((module) => module.toJson()),
      for (final module in modules)
        {
          ...module.toJson(),
          'id': ids[module.id],
          'ownerRef': ids[module.ownerRef],
          'portRefs': [for (final id in module.portRefs) ids[id]!],
        },
    ];
    architecture['ports'] = [
      ...existing.ports.map((port) => port.toJson()),
      for (final port in ports)
        {...port.toJson(), 'id': ids[port.id], 'ownerRef': ids[port.ownerRef]},
    ];
    architecture['links'] = [
      ...existing.links.map((link) => link.toJson()),
      for (final link in internalLinks) _copyLink(link, ids).toJson(),
    ];
    if (imports.isNotEmpty) {
      architecture['protocols'] = [
        ...existing.protocols.map((item) => item.toJson()),
        for (final item in imports) item.toJson(),
      ];
    }
    if (overrides.isNotEmpty) {
      json['configuration'] = [
        ...destination.configuration.map((value) => value.toJson()),
        for (final value in overrides) value.toJson(),
      ];
    }
    json['extensions'] = extensions;
    return BlueprintDocument.fromJson(json);
  }

  BlueprintObject _copyLink(
    ArchitecturePortLink link,
    Map<String, String> ids,
  ) {
    final copy = ArchitecturePortLink.create(
      id: ids[link.object.id]!,
      name: link.object.name,
      sourcePortRef: ids[link.sourcePortRef]!,
      targetPortRef: ids[link.targetPortRef]!,
      interaction: link.interaction,
    );
    return copy.copyWith(attributes: {
      ...copy.attributes,
      if (link.resourceBinding case final binding?)
        PortResourceBinding.field: binding.toJson(),
      if (link.requestBinding case final binding?)
        PortRequestBinding.field: binding.toJson(),
      if (link.messageBinding case final binding?)
        PortMessageBinding.field: binding.toJson(),
    });
  }

  ArchitectureSubgraphCopyPreview _result({
    BlueprintDocument? candidate,
    Map<String, String> ids = const {},
    Map<String, Map<String, EffectiveServiceParameter>> caches = const {},
    List<LocalCacheAccessPlan> accesses = const [],
    List<ServiceCallLink> requests = const [],
    List<ServiceMessagePlan> messages = const [],
    Map<String, Map<String, EffectiveServiceParameter>> messageSettings =
        const {},
    List<ConfigValue> unboundMessageSettings = const [],
  }) =>
      ArchitectureSubgraphCopyPreview._(
        destination,
        source: into == null ? null : base,
        candidate: candidate,
        ids: ids,
        disconnected: disconnected,
        retained: into == null ? contracts : matchedTargetContracts,
        imported: candidate == null ? const [] : imports.map((item) => item.id),
        caches: caches,
        accesses: accesses,
        requests: requests,
        messages: messages,
        messageSettings: messageSettings,
        unboundMessageSettings: unboundMessageSettings,
        blockers: blockers,
      );
}

bool _isLocalMessageLink(ArchitecturePortLink link) =>
    link.viaRef == null &&
    (link.interaction == PortInteraction.oneWay ||
        link.interaction == PortInteraction.publishSubscribe) &&
    link.messageBinding?.viaKafka == false;

bool _isLocalMessageRoute(ServiceMessagePlan route) =>
    _isLocalMessageLink(route.link) &&
    !route.source.remote &&
    !route.target.remote;

bool _isLocalCommunicationSetting(String diagnosticPath) =>
    diagnosticPath
        .startsWith('configuration.$serviceLocalCallParameterPrefix') ||
    diagnosticPath == 'configuration.$serviceTraceEnabledPath';

List<String> _configurationLayers(EffectiveServiceParameter value) =>
    value.sourceChain.map((layer) => layer.split(':').first).toList();

bool _sameJson(Object? first, Object? second) {
  if (first is Map && second is Map) {
    return first.length == second.length &&
        first.keys.every((key) =>
            second.containsKey(key) && _sameJson(first[key], second[key]));
  }
  if (first is List && second is List) {
    return first.length == second.length &&
        first.indexed.every((entry) => _sameJson(entry.$2, second[entry.$1]));
  }
  return first == second;
}

bool _objectTouches(BlueprintObject item, Set<String> ids) =>
    ids.contains(item.scopeRef) ||
    item.refs.any(ids.contains) ||
    _touches(item.attributes, ids);

bool _touches(Object? value, Set<String> ids) => switch (value) {
      String() => ids.contains(value),
      Map() => value.values.any((item) => _touches(item, ids)),
      Iterable() => value.any((item) => _touches(item, ids)),
      _ => false,
    };
