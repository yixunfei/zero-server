import 'dart:convert';

import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_dependency.dart';
import 'architecture_port_editing.dart';
import 'excalidraw_reference.dart';
import 'operations_schema.dart';
import 'service_assembly_plan.dart';

sealed class ReferenceArrowSelection {
  String get linkId;
  String? get sourcePortRef;
  String? get targetPortRef;
  bool get reverse;
}

final class ReferenceExistingRelationSelection implements ReferenceArrowSelection {
  @override
  final String linkId;
  @override
  final String? sourcePortRef;
  @override
  final String? targetPortRef;
  @override
  final bool reverse;

  const ReferenceExistingRelationSelection._(
    this.linkId,
    this.sourcePortRef,
    this.targetPortRef,
    this.reverse,
  );

  factory ReferenceExistingRelationSelection._fromJson(Map input) {
    const allowed = {'existingLinkId', 'sourcePortRef', 'targetPortRef', 'reverse'};
    final id = input['existingLinkId'];
    final reverse = input['reverse'];
    if (id is! String ||
        !ModuleInstanceSpec.isValidId(id) ||
        !input.keys.every(allowed.contains) ||
        (input.containsKey('reverse') && reverse is! bool)) {
      throw const FormatException('登记已有关系需要有效的 existingLinkId，且只能选择端口和方向。');
    }
    _validatePortSelection(input);
    return ReferenceExistingRelationSelection._(
      id,
      input['sourcePortRef'] as String?,
      input['targetPortRef'] as String?,
      reverse == true,
    );
  }
}

final class ReferenceRelationSelection implements ReferenceArrowSelection {
  @override
  final String linkId;
  final String name;
  final PortInteraction interaction;
  final String? viaRef;
  @override
  final String? sourcePortRef;
  @override
  final String? targetPortRef;
  final PortRequestBinding? request;
  final PortIngressSelection? ingress;
  final PortResourceSelection? resource;
  final PortObservationBinding? observation;
  final PortLogExportBinding? logExport;
  final PortLogCollectionBinding? logCollection;
  final PortLogStorageBinding? logStorage;
  final PortLogArchiveBinding? logArchive;
  final PortLogQueryBinding? logQuery;
  @override
  final bool reverse;

  const ReferenceRelationSelection._(
    this.linkId,
    this.name,
    this.interaction,
    this.viaRef,
    this.sourcePortRef,
    this.targetPortRef,
    this.request,
    this.ingress,
    this.resource,
    this.observation,
    this.logExport,
    this.logCollection,
    this.logStorage,
    this.logArchive,
    this.logQuery,
    this.reverse,
  );

  factory ReferenceRelationSelection.fromJson(Object? input) {
    const required = {'linkId', 'name', 'interaction'};
    const allowed = {
      ...required, 'viaRef', 'sourcePortRef', 'targetPortRef',
      'request', 'ingress', 'resource', 'observation', 'logExport',
      'logCollection', 'logStorage', 'logArchive', 'logQuery', 'reverse',
    };
    if (input is! Map ||
        !required.every(input.containsKey) ||
        !input.keys.every(allowed.contains)) {
      throw const FormatException('箭头映射需要明确的关系标识、名称和交互类型。');
    }
    final id = input['linkId'];
    final name = input['name'];
    final via = input['viaRef'];
    final reverse = input['reverse'];
    final interaction = PortInteraction.values
        .where((type) => type.name == input['interaction'])
        .firstOrNull;
    if (id is! String ||
        !ModuleInstanceSpec.isValidId(id) ||
        name is! String ||
        name.trim().isEmpty ||
        name.length > 128 ||
        interaction == null ||
        (input.containsKey('reverse') && reverse is! bool) ||
        (input.containsKey('viaRef') &&
            (via is! String || !ModuleInstanceSpec.isValidId(via)))) {
      throw const FormatException('箭头映射字段格式或取值不合法。');
    }
    if ((input.containsKey('request') &&
            interaction != PortInteraction.requestResponse) ||
        (input.containsKey('resource') &&
            interaction != PortInteraction.resourceAccess)) {
      throw const FormatException('显式请求或资源绑定需要对应的交互类型。');
    }
    _validatePortSelection(input);
    final hasIngress = input.containsKey('ingress');
    if (hasIngress &&
        (interaction != PortInteraction.requestResponse ||
            via != null ||
            input.containsKey('request'))) {
      throw const FormatException('监听入口需要独立的请求应答关系，不能同时配置请求路径或中介。');
    }
    final hasObservation = input.containsKey('observation');
    if (hasObservation &&
        (interaction != PortInteraction.pollWatch || via != null)) {
      throw const FormatException('指标观察需要直连的轮询关系。');
    }
    final hasLogExport = input.containsKey('logExport');
    if (hasLogExport &&
        (interaction != PortInteraction.oneWay || via != null)) {
      throw const FormatException('日志出口需要直连外部 Kafka 的单向关系。');
    }
    final hasCollection = input.containsKey('logCollection');
    final hasStorage = input.containsKey('logStorage');
    final hasArchive = input.containsKey('logArchive');
    final hasLogQuery = input.containsKey('logQuery');
    if (hasLogQuery && (interaction != PortInteraction.requestResponse || via != null ||
        input.containsKey('request') || hasIngress)) {
      throw const FormatException('日志读取需要独立的直连请求应答关系。');
    }
    if ((hasCollection && (interaction != PortInteraction.pollWatch || via != null)) ||
        ((hasStorage || hasArchive) && (interaction != PortInteraction.resourceAccess || via != null))) {
      throw const FormatException('日志采集需要直接轮询，日志存储需要直接资源访问。');
    }
    return ReferenceRelationSelection._(
      id,
      name.trim(),
      interaction,
      via as String?,
      input['sourcePortRef'] as String?,
      input['targetPortRef'] as String?,
      input.containsKey('request')
          ? PortRequestBinding.fromJson(input['request'])
          : null,
      hasIngress ? PortIngressBinding.readSelection(input['ingress']) : null,
      input.containsKey('resource')
          ? PortResourceBinding.readSelection(input['resource'])
          : null,
      hasObservation ? PortObservationBinding.fromJson(input['observation']) : null,
      hasLogExport ? PortLogExportBinding.fromJson(input['logExport']) : null,
      hasCollection ? PortLogCollectionBinding.fromJson(input['logCollection']) : null,
      hasStorage ? PortLogStorageBinding.fromJson(input['logStorage']) : null,
      hasArchive ? PortLogArchiveBinding.fromJson(input['logArchive']) : null,
      hasLogQuery ? PortLogQueryBinding.fromJson(input['logQuery']) : null,
      reverse == true,
    );
  }
}

void _validatePortSelection(Map input) {
  for (final field in ['sourcePortRef', 'targetPortRef']) {
    final ref = input[field];
    if (input.containsKey(field) &&
        (ref is! String || !ModuleInstanceSpec.isValidId(ref))) {
      throw FormatException('箭头映射的 $field 需要有效的端口标识。');
    }
  }
}

typedef ReferenceRouteSegment = ({String id, bool reverse});

final class ReferenceRouteSelection {
  final List<ReferenceRouteSegment> arrows;
  final String? sourcePortRef;
  final String? targetPortRef;

  const ReferenceRouteSelection._(
    this.arrows,
    this.sourcePortRef,
    this.targetPortRef,
  );

  factory ReferenceRouteSelection._fromJson(Object? input) {
    if (input is! Map ||
        !input.keys.every({'arrows', 'sourcePortRef', 'targetPortRef'}.contains) ||
        input['arrows'] is! List ||
        (input['arrows'] as List).length != 2) {
      throw const FormatException('中介路径需要按顺序选择两条原图箭头。');
    }
    _validatePortSelection(input);
    final arrows = <ReferenceRouteSegment>[];
    for (final item in input['arrows'] as List) {
      if (item is! Map ||
          !item.keys.every({'id', 'reverse'}.contains) ||
          !ReferenceMappingProvenance.isElementId(item['id']) ||
          (item.containsKey('reverse') && item['reverse'] is! bool)) {
        throw const FormatException('中介路径的每段需要有效箭头 ID 和可选方向。');
      }
      arrows.add((id: item['id'] as String, reverse: item['reverse'] == true));
    }
    return ReferenceRouteSelection._(
      List.unmodifiable(arrows),
      input['sourcePortRef'] as String?,
      input['targetPortRef'] as String?,
    );
  }
}

final class ReferenceMappingSelection {
  static const maximumBytes = 128 * 1024;

  final Map<String, String> objects;
  final Map<String, ReferenceArrowSelection> arrows;
  final Map<String, ReferenceRouteSelection> routes;
  final Map<String, String> roleContainers;
  final List<String> legendElements;
  final List<String> externalArrowIds;

  const ReferenceMappingSelection._(
      this.objects, this.arrows, this.routes, this.roleContainers, this.legendElements, this.externalArrowIds);

  factory ReferenceMappingSelection.parse(String text) {
    if (text.length > maximumBytes || utf8.encode(text).length > maximumBytes) {
      throw const FormatException('参考映射超过 128 KiB。');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const FormatException('参考映射必须是有效的 JSON。');
    }
    if (LocalOperationsSchema.hasDuplicateKeys(text)) {
      throw const FormatException('参考映射含重复字段。');
    }
    if (decoded is! Map ||
        !decoded.keys.every({'objects', 'arrows', 'routes', 'roleContainers', 'legendElements', 'externalArrows'}.contains) ||
        decoded['objects'] is! Map ||
        decoded['arrows'] is! Map ||
        (decoded.containsKey('routes') && decoded['routes'] is! Map) ||
        (decoded.containsKey('roleContainers') && decoded['roleContainers'] is! Map)) {
      throw const FormatException('映射需要 objects 和 arrows 两个对象。');
    }
    final objects = decoded['objects'] as Map;
    final arrows = decoded['arrows'] as Map;
    final routes = decoded['routes'] as Map? ?? const {};
    final roleContainers = decoded['roleContainers'] as Map? ?? const {};
    final legendElements = decoded.containsKey('legendElements')
        ? ReferenceMappingProvenance.readLegendElements(decoded['legendElements'])
        : const <String>[];
    final externalArrowIds = decoded.containsKey('externalArrows')
        ? ReferenceMappingProvenance.readSourceIds(decoded['externalArrows'], '外部关系需要不重复的原图箭头标识。')
        : const <String>[];
    if ((objects.isEmpty && arrows.isEmpty && routes.isEmpty && roleContainers.isEmpty &&
         legendElements.isEmpty && externalArrowIds.isEmpty) ||
        objects.length + roleContainers.length + arrows.length + routes.length * 2 +
            legendElements.length + externalArrowIds.length >
            ReferenceMappingProvenance.maximumMappings ||
        objects.entries.any(
          (entry) =>
              !ReferenceMappingProvenance.isElementId(entry.key) ||
              entry.value is! String ||
              !ModuleInstanceSpec.isValidId(entry.value as String),
        ) ||
        roleContainers.entries.any((entry) =>
            !ReferenceMappingProvenance.isElementId(entry.key) ||
            !ReferenceMappingProvenance.isElementId(entry.value)) ||
        arrows.keys.any((id) => !ReferenceMappingProvenance.isElementId(id)) ||
        routes.keys.any((id) => id is! String || !ModuleInstanceSpec.isValidId(id))) {
      throw const FormatException('映射标识无效或超过图形数量边界。');
    }
    return ReferenceMappingSelection._(
      Map.unmodifiable(Map<String, String>.from(objects)),
      Map.unmodifiable({
        for (final entry in arrows.entries)
          entry.key as String: switch (entry.value) {
            final Map fields when fields.containsKey('existingLinkId') =>
              ReferenceExistingRelationSelection._fromJson(fields),
            final fields => ReferenceRelationSelection.fromJson(fields),
          },
      }),
      Map.unmodifiable({
        for (final entry in routes.entries)
          entry.key as String: ReferenceRouteSelection._fromJson(entry.value),
      }),
      Map.unmodifiable(Map<String, String>.from(roleContainers)),
      legendElements,
      externalArrowIds,
    );
  }
}

final class ArchitectureReferenceProposal {
  final BlueprintDocument _base;
  final BlueprintDocument _candidate;
  final ReferenceMappingProvenance provenance;
  final Map<String, String> addedObjects;
  final Map<String, String> addedRoleContainers;
  final List<String> addedLegendElements;
  final Map<String, ReferenceExternalArrow> addedExternalArrows;
  final Map<String, ArchitecturePortLink> links;
  final Set<String> reusedArrows;
  final Map<String, ArchitecturePortLink> routeLinks;
  final List<Diagnostic> diagnostics;
  final List<String> remainingObjects;
  final List<String> remainingArrows;

  const ArchitectureReferenceProposal._(
    this._base,
    this._candidate,
    this.provenance,
    this.addedObjects,
    this.addedRoleContainers,
    this.addedLegendElements,
    this.addedExternalArrows,
    this.links,
    this.reusedArrows,
    this.routeLinks,
    this.diagnostics,
    this.remainingObjects,
    this.remainingArrows,
  );

  BlueprintDocument accept(BlueprintDocument current) {
    if (!identical(current, _base)) {
      throw const FormatException('蓝图已变化，请重新预览参考映射。');
    }
    return _candidate;
  }
}

/// 按声明映射具体图形标识，不按坐标、文本或包含关系推导架构。
final class ArchitectureReferencePlanning {
  const ArchitectureReferencePlanning();

  ArchitectureReferenceProposal preview(
    BlueprintDocument base,
    ExcalidrawReference reference,
    ReferenceMappingSelection selection, {
    required String sourceSha256,
  }) {
    if (base.schemaVersion != ModuleInstanceSpec.schemaVersion) {
      throw const FormatException('参考图映射需要先预览并接受 schema 2.0.0 升级。');
    }
    final stored = base.extensions[ReferenceMappingProvenance.extensionKey];
    final previous =
        base.extensions.containsKey(ReferenceMappingProvenance.extensionKey)
            ? ReferenceMappingProvenance.fromJson(stored)
            : null;
    if (previous != null && previous.sourceSha256 != sourceSha256) {
      throw const FormatException('参考图摘要已变化，请在独立草稿中比较新映射。');
    }
    final previousObjects = previous?.objects ?? const <String, String>{};
    final previousArrows = previous?.arrows ?? const <String, String>{};
    final previousRoutes = previous?.routes ?? const <String, List<String>>{};
    final previousRoleContainers = previous?.roleContainers ?? const <String, String>{};
    final previousLegendElements = previous?.legendElements ?? const <String>[];
    final mappedArrows = previous?.mappedArrows ?? const <String>{};
    if (selection.objects.entries.any((entry) =>
            previousObjects.containsKey(entry.key) &&
            previousObjects[entry.key] != entry.value) ||
        selection.roleContainers.entries.any((entry) =>
            previousRoleContainers.containsKey(entry.key) &&
            previousRoleContainers[entry.key] != entry.value) ||
        selection.arrows.keys.any(mappedArrows.contains) ||
        selection.routes.keys.any(previousRoutes.containsKey) ||
        selection.legendElements.any(previousLegendElements.contains) ||
        selection.externalArrowIds.any(mappedArrows.contains)) {
      throw const FormatException('已接受的原图映射不能由导入替换。');
    }
    final addedObjects = {
      for (final entry in selection.objects.entries)
        if (!previousObjects.containsKey(entry.key)) entry.key: entry.value,
    };
    final addedRoleContainers = {
      for (final entry in selection.roleContainers.entries)
        if (!previousRoleContainers.containsKey(entry.key)) entry.key: entry.value,
    };
    if (selection.legendElements.isNotEmpty) {
      _validateLegendElements(reference, selection.legendElements);
    }
    final mappedObjects = {...previousObjects, ...addedObjects};
    final addedExternalArrows = {
      for (final id in selection.externalArrowIds)
        id: _externalClients(base.architecture, reference, mappedObjects, id),
    };
    if (addedObjects.isEmpty && addedRoleContainers.isEmpty &&
        selection.arrows.isEmpty && selection.routes.isEmpty &&
        selection.legendElements.isEmpty && addedExternalArrows.isEmpty) {
      throw const FormatException('参考图映射没有新增对象或关系。');
    }
    final provenance = ReferenceMappingProvenance.fromJson({
      'sourceSha256': sourceSha256,
      'objects': mappedObjects,
      'roleContainers': {...previousRoleContainers, ...addedRoleContainers},
      'legendElements': [...previousLegendElements, ...selection.legendElements],
      'externalArrows': {
        for (final entry in (previous?.externalArrows ?? const <String, ReferenceExternalArrow>{}).entries)
          entry.key: entry.value.toJson(),
        for (final entry in addedExternalArrows.entries) entry.key: entry.value.toJson(),
      },
      'arrows': {
        ...previousArrows,
        for (final entry in selection.arrows.entries)
          entry.key: entry.value.linkId,
      },
      'routes': {
        ...previousRoutes,
        for (final entry in selection.routes.entries)
          entry.key: entry.value.arrows.map((segment) => segment.id).toList(),
      },
    });
    final counts = <String, int>{};
    for (final id in [
      ...base.architecture.allObjects.map((object) => object.id),
      ...base.architecture.ports.map((port) => port.id),
      ...base.architecture.moduleInstances.map((module) => module.id),
    ]) {
      counts.update(id, (count) => count + 1, ifAbsent: () => 1);
    }
    final roles = base.architecture.roles.map((object) => object.id).toSet();
    final eligible = {
      ...roles,
      ...base.architecture.components.map((object) => object.id),
      ...base.architecture.ports.map((port) => port.id),
      ...base.architecture.moduleInstances.map((module) => module.id),
    };
    for (final entry in selection.objects.entries) {
      if (reference.elements[entry.key]?.canMap != true ||
          !eligible.contains(entry.value) ||
          counts[entry.value] != 1) {
        throw FormatException('图形 ${entry.key} 需要映射到唯一现有职责、组件、模块或端口。');
      }
    }
    final ports = {
      for (final port in base.architecture.ports)
        if (counts[port.id] == 1) port.id: port,
    };
    final modules = {
      for (final module in base.architecture.moduleInstances)
        if (counts[module.id] == 1) module.id: module,
    };
    final existingLinks = {
      for (final object in base.architecture.links)
        if (counts[object.id] == 1) object.id: object,
    };

    ArchitecturePortLink? existingLink(String id) {
      final object = existingLinks[id];
      return object == null ? null : ArchitecturePortLink.read(object);
    }

    bool ownsPort(String role, ArchitecturePort port) {
      if (port.ownerRef == role) return true;
      final module = modules[port.ownerRef];
      return module != null && module.ownerRef == role &&
          module.portRefs.contains(port.id);
    }

    String? roleContainerOwner(String id) {
      final original = provenance.roleContainers[id];
      final owner = provenance.objects[original];
      if (!const {'rectangle', 'ellipse', 'diamond'}.contains(reference.elements[id]?.type) ||
          reference.elements[original]?.canMap != true ||
          owner == null || !roles.contains(owner) || counts[owner] != 1) {
        return null;
      }
      final direct = provenance.objects[id];
      if (direct == null) return owner;
      final existing = ports[direct];
      return existing != null && ownsPort(owner, existing) ? owner : null;
    }

    for (final id in selection.roleContainers.keys) {
      if (roleContainerOwner(id) == null) {
        throw FormatException('职责外框 $id 需要是原图形状，并指向已映射的唯一职责。已有映射必须是该职责或直属模块的端口。');
      }
    }

    String? resolvePort(String anchorId, String? selectedRef) {
      final container = roleContainerOwner(anchorId);
      final anchorRef = provenance.objects[anchorId] ?? container;
      if (anchorRef == null || !eligible.contains(anchorRef) ||
          counts[anchorRef] != 1) {
        return null;
      }
      final port = ports[selectedRef ?? anchorRef];
      if (port == null) return null;
      if (port.id == anchorRef) return port.id;
      if (selectedRef == null) return null;
      if (ports.containsKey(anchorRef)) {
        return container != null && ownsPort(container, port) ? port.id : null;
      }
      if (port.ownerRef == anchorRef) return port.id;
      return roles.contains(anchorRef) && ownsPort(anchorRef, port) ? port.id : null;
    }

    const edit = ArchitecturePortEditing();
    var candidate = base;
    final mappedLinks = <String, ArchitecturePortLink>{};
    final reusedArrows = <String>{};
    for (final entry in selection.arrows.entries) {
      final relation = entry.value;
      final (startId, endId) =
          _checkedEndpoints(reference, entry.key, relation.reverse);
      final source = resolvePort(
        startId,
        relation.sourcePortRef,
      );
      final target = resolvePort(
        endId,
        relation.targetPortRef,
      );
      if (source == null || target == null) {
        throw FormatException('箭头 ${entry.key} 的两个原始端点需明确映射到设计端口。'
            '选择的端口须由该端点或其直属模块拥有。');
      }
      if (relation is ReferenceExistingRelationSelection) {
        final link = existingLink(relation.linkId);
        if (link == null) {
          throw FormatException(
            '箭头 ${entry.key} 需要唯一有效的已有端口关系 ${relation.linkId}。',
          );
        }
        if (link.sourcePortRef != source || link.targetPortRef != target) {
          throw FormatException(
            '已有关系 ${relation.linkId} 的端口及方向与箭头 ${entry.key} 不一致。',
          );
        }
        mappedLinks[entry.key] = link;
        reusedArrows.add(entry.key);
        continue;
      }
      final spec = relation as ReferenceRelationSelection;
      candidate = edit.apply(
        candidate,
        SaveArchitecturePortLink(
          spec.linkId,
          name: spec.name,
          sourcePortRef: source,
          targetPortRef: target,
          interaction: spec.interaction,
          viaRef: spec.viaRef,
        ),
        base: candidate,
      );
      if (spec.request case final binding?) {
        candidate = edit.apply(
          candidate,
          ConfigurePortRequest(spec.linkId, binding),
          base: candidate,
        );
      }
      if (spec.ingress case final binding?) {
        candidate = edit.apply(
          candidate,
          ConfigurePortIngress(spec.linkId, binding.binding, http: binding.http),
          base: candidate,
        );
      }
      if (spec.resource case final binding?) {
        candidate = edit.apply(
          candidate,
          ConfigurePortResource(
            spec.linkId,
            binding.binding,
            postgresqlTable: binding.postgresqlTable,
            clickHouseView: binding.clickHouseView,
            nacosCsvSnapshot: binding.nacosCsvSnapshot,
          ),
          base: candidate,
        );
      }
      if (spec.observation case final binding?) {
        candidate = edit.apply(
          candidate,
          ConfigurePortObservation(spec.linkId, binding),
          base: candidate,
        );
      }
      if (spec.logExport case final binding?) {
        candidate = edit.apply(
          candidate,
          ConfigurePortLogExport(spec.linkId, binding),
          base: candidate,
        );
      }
      if (spec.logCollection case final binding?) {
        candidate = edit.apply(candidate, ConfigurePortLogCollection(spec.linkId, binding), base: candidate);
      }
      if (spec.logStorage case final binding?) {
        candidate = edit.apply(candidate, ConfigurePortLogStorage(spec.linkId, binding), base: candidate);
      }
      if (spec.logArchive case final binding?) {
        candidate = edit.apply(candidate, ConfigurePortLogArchive(spec.linkId, binding), base: candidate);
      }
      if (spec.logQuery case final binding?) {
        candidate = edit.apply(candidate, ConfigurePortLogQuery(spec.linkId, binding), base: candidate);
      }
      final link = candidate.architecture.links.last;
      mappedLinks[entry.key] = ArchitecturePortLink.read(link)!;
    }
    final routeLinks = <String, ArchitecturePortLink>{};
    for (final entry in selection.routes.entries) {
      final link = existingLink(entry.key);
      if (link == null || link.viaRef == null) {
        throw FormatException('中介路径 ${entry.key} 需要唯一且已连接中介的端口关系。');
      }
      final spec = entry.value;
      final first = spec.arrows.first;
      final last = spec.arrows.last;
      final (start, firstEnd) = _checkedEndpoints(reference, first.id, first.reverse);
      final (lastStart, end) = _checkedEndpoints(reference, last.id, last.reverse);
      if (firstEnd != lastStart || start == end) {
        throw FormatException('中介路径 ${entry.key} 的两段需共享同一个原图中介端点。');
      }
      final middle = provenance.objects[firstEnd];
      final via = ports[middle]?.ownerRef ?? middle;
      if (via != link.viaRef || counts[via] != 1 ||
          !base.architecture.components.any((object) => object.id == via)) {
        throw FormatException('中介路径 ${entry.key} 的原图中介与关系配置不一致。');
      }
      final source = resolvePort(start, spec.sourcePortRef);
      final target = resolvePort(end, spec.targetPortRef);
      if (source != link.sourcePortRef || target != link.targetPortRef) {
        throw FormatException('中介路径 ${entry.key} 的端口及方向与关系不一致。');
      }
      routeLinks[entry.key] = link;
    }
    final json = candidate.toJson();
    candidate = BlueprintDocument.fromJson({
      ...json,
      'extensions': {
        ...candidate.extensions,
        ReferenceMappingProvenance.extensionKey: provenance.toJson(),
      },
    });
    final diagnostics = ServiceAssemblyPlan.resolve(candidate).diagnostics;
    final legend = provenance.legendElements.toSet();
    final acceptedArrows = {...provenance.mappedArrows, ...legend};
    return ArchitectureReferenceProposal._(
      base,
      candidate,
      provenance,
      Map.unmodifiable(addedObjects),
      Map.unmodifiable(addedRoleContainers),
      selection.legendElements,
      Map.unmodifiable(addedExternalArrows),
      Map.unmodifiable(mappedLinks),
      Set.unmodifiable(reusedArrows),
      Map.unmodifiable(routeLinks),
      diagnostics,
      List.unmodifiable(reference.elements.values
          .where((element) =>
              element.canMap && !provenance.objects.containsKey(element.id) &&
              !provenance.roleContainers.containsKey(element.id) && !legend.contains(element.id))
          .map((element) => element.id)),
      List.unmodifiable(
        reference.arrows.keys.where((id) => !acceptedArrows.contains(id)),
      ),
    );
  }

  static void _validateLegendElements(ExcalidrawReference reference, List<String> ids) {
    final anchoredElements = {
      for (final arrow in reference.arrows.values) ...[
        if (arrow.startId case final start?) start,
        if (arrow.endId case final end?) end,
      ],
    };
    for (final id in ids) {
      final arrow = reference.arrows[id];
      if (arrow != null && arrow.startId == null && arrow.endId == null) continue;
      if (arrow == null && reference.elements[id]?.canMap == true && !anchoredElements.contains(id)) continue;
      throw FormatException('图例元素 $id 需要原图中无绑定的图形，或两个端点均未绑定的箭头。');
    }
  }

  static ReferenceExternalArrow _externalClients(ArchitectureBlueprint graph, ExcalidrawReference reference,
      Map<String, String> objects, String id) {
    final (sourceId, targetId) = _checkedEndpoints(reference, id, false);
    final source = objects[sourceId];
    final target = objects[targetId];
    if (source == null || target == null || source == target ||
        !isExternalReferenceClient(graph, source) || !isExternalReferenceClient(graph, target)) {
      throw FormatException('外部关系 $id 的两个端点需要映射到不同的外部客户端。');
    }
    return ReferenceExternalArrow(source, target, reference.arrows[id]!.hasTwoArrowheads);
  }

  static (String, String) _checkedEndpoints(
    ExcalidrawReference reference,
    String id,
    bool reverse,
  ) {
    final arrow = reference.arrows[id];
    if (arrow == null || !reference.hasExactEndpoints(arrow)) {
      throw FormatException('箭头 $id 缺少两个可核对的真实绑定端点。');
    }
    if (reverse && !arrow.hasTwoArrowheads) {
      throw FormatException('箭头 $id 需要两端均有箭头才可反向映射。');
    }
    return reverse ? (arrow.endId!, arrow.startId!) : (arrow.startId!, arrow.endId!);
  }
}
