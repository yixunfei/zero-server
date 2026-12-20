import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

enum BoardSection {
  service,
  network,
  state,
  capabilities,
  module,
  port,
  parameters,
  relationships,
  link,
  dependency,
  process,
  instanceGroup,
  boundary,
  issues,
}

/// 稳定标识与可选诊断字段用于画板侧栏定位。
typedef BoardTarget = ({String? id, BoardSection section, Diagnostic? issue});
typedef BoardPendingLink = ({
  String? source,
  String? target,
  String? broker,
  ArchitectureInterface? interfaceType,
});

BoardTarget boardTarget(
  BoardSection section, [
  String? id,
  Diagnostic? issue,
]) => (id: id, section: section, issue: issue);

BoardTarget? locateBoardDiagnostic(
  BlueprintDocument blueprint,
  Diagnostic issue,
) {
  final architecture = blueprint.architecture;
  for (final id in issue.relatedIds) {
    if (issue.path == 'architecture.ports.$id' ||
        issue.path.startsWith('architecture.ports.$id.')) {
      return boardTarget(BoardSection.port, id, issue);
    }
  }
  if (issue.code == 'MODULE-CACHE-01' ||
      issue.code == ServiceAssemblyPlan.planningModuleDiagnosticCode) {
    final modules = architecture.moduleInstances
        .where((module) => issue.relatedIds.contains(module.id))
        .toList();
    if (modules.length == 1) {
      return boardTarget(BoardSection.module, modules.single.id, issue);
    }
    final owners = architecture.roles
        .where((role) => issue.relatedIds.contains(role.id))
        .toList();
    if (owners.length == 1) {
      return boardTarget(BoardSection.capabilities, owners.single.id, issue);
    }
    return null;
  }
  if (issue.code == ServiceAssemblyPlan.missingUserDataDomainDiagnosticCode) {
    if (issue.relatedIds.length != 1) return null;
    final roleId = issue.relatedIds.single;
    if (architecture.roles.any((role) => role.id == roleId) &&
        architecture.allObjects.where((object) => object.id == roleId).length ==
            1) {
      return boardTarget(BoardSection.capabilities, roleId, issue);
    }
    return null;
  }
  final groups = [
    (architecture.links, BoardSection.link),
    (architecture.dataDomains, BoardSection.state),
    (architecture.endpoints, BoardSection.network),
    (architecture.components, BoardSection.dependency),
    (architecture.deployments, BoardSection.process),
    (architecture.instanceGroups, BoardSection.instanceGroup),
    (architecture.roles, BoardSection.service),
  ];
  if (issue.path.startsWith('configuration.runtime.')) {
    final roles = architecture.roles
        .where((role) => issue.relatedIds.contains(role.id))
        .toList();
    if (roles.length == 1) {
      return boardTarget(BoardSection.parameters, roles.single.id, issue);
    }
  }
  if (issue.path.startsWith('extensions.runtimeBoundary') ||
      issue.path == 'architecture.deployments') {
    return boardTarget(BoardSection.boundary, null, issue);
  }
  for (final (objects, section) in groups) {
    final matches =
        objects
            .where(
              (object) =>
                  [
                    'architecture.${object.kind}.${object.id}',
                    'architecture.${object.kind}s.${object.id}',
                  ].any(
                    (path) =>
                        issue.path == path || issue.path.startsWith('$path.'),
                  ),
            )
            .toList()
          ..sort((left, right) => right.id.length.compareTo(left.id.length));
    if (matches.isNotEmpty &&
        (matches.length == 1 || matches[0].id.length != matches[1].id.length)) {
      return boardTarget(section, matches.first.id, issue);
    }
  }
  for (final (objects, section) in groups) {
    final matches = objects
        .where((object) => issue.relatedIds.contains(object.id))
        .toList();
    if (matches.length == 1) {
      return boardTarget(section, matches.single.id, issue);
    }
  }
  return null;
}

enum BoardCardSize {
  compact('紧凑', Size(196, 132)),
  standard('标准', Size(238, 174)),
  prominent('突出', Size(288, 210));

  const BoardCardSize(this.label, this.extent);
  final String label;
  final Size extent;
}

enum BoardRelationshipKind {
  request('请求与响应'),
  message('单向消息与事件'),
  access('访问依赖');

  const BoardRelationshipKind(this.label);
  final String label;
}

/// 单独记录画板显示。运行和生成继续从同一蓝图的架构部分取值。
class BoardDisplay {
  final Map<String, BoardCardSize> sizes;
  final BoardRelationshipKind? filter;
  final String? focus;
  final bool aggregateKafka;

  const BoardDisplay({this.sizes = const {}, this.filter, this.focus, this.aggregateKafka = true});

  bool get isDefault => sizes.isEmpty && filter == null && focus == null && aggregateKafka;
  (BoardRelationshipKind?, String?, bool) get edgeMode => (filter, focus, aggregateKafka);

  BoardDisplay withSize(String id, BoardCardSize size) => BoardDisplay(
    sizes: Map.unmodifiable({...sizes, id: size}..removeWhere((_, value) => value == BoardCardSize.standard)),
    filter: filter, focus: focus, aggregateKafka: aggregateKafka,
  );

  static BoardDisplay? read(Object? raw) {
    if (raw is! Map || raw.keys.any((key) => !const {'sizes', 'filter', 'focus', 'aggregateKafka'}.contains(key)) ||
        raw['sizes'] is! Map || raw['aggregateKafka'] is! bool) {
      return null;
    }
    final filter = BoardRelationshipKind.values.where((kind) => kind.name == raw['filter']).firstOrNull;
    final focus = raw['focus'];
    if (raw.containsKey('filter') && filter == null ||
        raw.containsKey('focus') && (focus is! String || focus.isEmpty)) {
      return null;
    }
    final sizes = <String, BoardCardSize>{};
    for (final entry in (raw['sizes'] as Map).entries) {
      final size = BoardCardSize.values.where((item) => item.name == entry.value).firstOrNull;
      if (entry.key is! String || size == null) return null;
      if (size != BoardCardSize.standard) sizes[entry.key as String] = size;
    }
    return BoardDisplay(sizes: Map.unmodifiable(sizes), filter: filter, focus: focus as String?,
        aggregateKafka: raw['aggregateKafka'] as bool);
  }

  Map<String, Object> toJson() => {
    'sizes': {for (final entry in sizes.entries) entry.key: entry.value.name},
    if (filter case final value?) 'filter': value.name,
    'focus': ?focus,
    'aggregateKafka': aggregateKafka,
  };
}

/// 保存画板坐标、固定位置和容器展开状态。不能识别的内容由调用方保留。
class BoardLayout {
  static const viewKey = 'architectureCanvas';
  static const coordinateLimit = 100000.0;
  final Map<String, Offset> positions;
  final Set<String> expandedServices;
  final Set<String> fixedNodes;
  final BoardDisplay display;
  const BoardLayout.empty()
    : positions = const {},
      expandedServices = const {},
      fixedNodes = const {},
      display = const BoardDisplay();
  BoardLayout(
    Map<String, Offset> positions, {
    Set<String> expandedServices = const {},
    Set<String> fixedNodes = const {},
    this.display = const BoardDisplay(),
  }) : positions = Map.unmodifiable(positions),
       expandedServices = Set.unmodifiable(expandedServices),
       fixedNodes = Set.unmodifiable(fixedNodes.where(positions.containsKey));

  BoardLayout withPositions(Map<String, Offset> positions, {
    Set<String>? expanded, Set<String>? fixed, BoardDisplay? presentation,
  }) => BoardLayout(
    positions,
    expandedServices: expanded ?? expandedServices,
    fixedNodes: fixed ?? fixedNodes,
    display: presentation ?? display,
  );

  static BoardLayout? read(Map<String, dynamic> view) {
    if (!view.containsKey(viewKey)) return const BoardLayout.empty();
    final raw = view[viewKey];
    if (raw is! Map) return null;
    final version = raw['version'];
    final length = switch (version) {
      1 => 2,
      2 => 3,
      3 => 4,
      4 => 5,
      _ => 0,
    };
    if (raw.length != length || length == 0) return null;
    final expanded = version == 1
        ? <String>{}
        : _readIds(raw['expandedServices']);
    final fixed = version == 3 || version == 4 ? _readIds(raw['fixedNodes']) : <String>{};
    final display = version == 4 ? BoardDisplay.read(raw['display']) : const BoardDisplay();
    if (expanded == null || fixed == null || display == null) return null;
    final values = raw['positions'];
    if (values is! Map) return null;
    final positions = <String, Offset>{};
    for (final entry in values.entries) {
      final point = entry.value;
      if (entry.key is! String ||
          point is! List ||
          point.length != 2 ||
          point.any(
            (n) => n is! num || !n.isFinite || n.abs() > coordinateLimit,
          )) {
        return null;
      }
      positions[entry.key as String] = Offset(
        (point[0] as num).toDouble(),
        (point[1] as num).toDouble(),
      );
    }
    if (!fixed.every(positions.containsKey)) return null;
    return BoardLayout(positions, expandedServices: expanded, fixedNodes: fixed, display: display);
  }

  static Set<String>? _readIds(Object? value) {
    if (value is! List) return null;
    final ids = <String>{};
    for (final id in value) {
      if (id is! String || id.isEmpty || !ids.add(id)) return null;
    }
    return ids;
  }

  Map<String, dynamic> write(Map<String, dynamic> view) => {
    ...view,
    viewKey: {
      'version': !display.isDefault ? 4 : fixedNodes.isNotEmpty ? 3 : expandedServices.isEmpty ? 1 : 2,
      'positions': {
        for (final entry in positions.entries)
          entry.key: [entry.value.dx, entry.value.dy],
      },
      if (expandedServices.isNotEmpty || fixedNodes.isNotEmpty || !display.isDefault)
        'expandedServices': expandedServices.toList()..sort(),
      if (fixedNodes.isNotEmpty || !display.isDefault) 'fixedNodes': fixedNodes.toList()..sort(),
      if (!display.isDefault) 'display': display.toJson(),
    },
  };
}

typedef BoardChild = ({String id, String name, BoardSection section});

/// 画面节点是蓝图事实的投影，依赖组件与服务节点使用不同类型和连线。
class BoardNode {
  static const size = Size(238, 174);
  static const childHeight = 36.0;
  static const portFooterHeight = 33.0;
  final BlueprintObject object;
  final ServiceDesign? design;
  final bool dependency;
  final bool unique;
  final String contextLabel;
  final Map<BoardSection, String> modules;
  final List<Diagnostic> issues;
  final List<BoardChild> children;

  const BoardNode(
    this.object,
    this.design,
    this.dependency,
    this.unique,
    this.contextLabel,
    this.modules,
    this.issues, [
    this.children = const [],
  ]);
  double get childPanelHeight => math.min(children.length, 2) * childHeight;
  bool get hasPorts =>
      children.any((child) => child.section == BoardSection.port);
  Size sizeFor(bool expanded, [BoardCardSize variant = BoardCardSize.standard]) {
    final base = variant.extent;
    return expanded ? Size(base.width, base.height + childPanelHeight) : base;
  }
  String get id => object.id;
  String get name => object.name.trim().isEmpty ? id : object.name;
  bool get canConnect => unique && design?.remote == true;
  bool get kafkaBroker => dependency && ServiceKafkaBroker.isBroker(object);
  bool get draftDependency =>
      dependency && ArchitectureDependency.read(object) != null;
  bool get canStartWire => canConnect || kafkaBroker || draftDependency;

  bool canWireTo(BoardNode target) =>
      id != target.id &&
      unique &&
      target.unique &&
      ((canConnect && target.canConnect) ||
          (canConnect && target.kafkaBroker) ||
          (kafkaBroker && target.canConnect) ||
          (draftDependency && (target.draftDependency || !target.dependency)) ||
          (target.draftDependency && !dependency));
}

class BoardEdge {
  final String id;
  final String source;
  final String target;
  final String label;
  final bool dependency;
  final bool draft;
  final bool blocked;
  final String? leg;
  final String? sourcePortRef;
  final String? targetPortRef;
  final BoardRelationshipKind kind;
  final String? kafka;
  final PortInteraction? interaction;
  final List<BoardEdge> members;
  const BoardEdge(
    this.id,
    this.source,
    this.target,
    this.label, {
    this.dependency = false,
    this.draft = false,
    this.blocked = false,
    this.leg,
    this.sourcePortRef,
    this.targetPortRef,
    this.kind = BoardRelationshipKind.request,
    this.kafka,
    this.interaction,
    this.members = const [],
  });
  bool represents(String? selection) =>
      id == selection || members.any((edge) => edge.id == selection);
  String get visualId => dependency
      ? '$id:$source:$target'
      : leg == null
      ? id
      : '$id:$leg';
  BoardTarget get selection =>
      boardTarget(dependency ? BoardSection.dependency : BoardSection.link, id);
}

/// 一条逻辑关系的显示与查找信息。Kafka 的两个线段共用同一条记录。
class BoardRelation {
  final BlueprintObject object;
  final String? source;
  final String? target;
  final String sourceName;
  final String targetName;
  final String protocol;
  final String canvasCaption;
  final String request;
  final String operation;
  final bool planned;
  final bool blocked;

  const BoardRelation._(
    this.object,
    this.source,
    this.target,
    this.sourceName,
    this.targetName,
    this.protocol,
    this.canvasCaption,
    this.request,
    this.operation,
    this.planned,
    this.blocked,
  );

  String get id => object.id;
  String get name => object.name.trim().isEmpty ? id : object.name;
  String get direction => '$sourceName → $targetName';
  String get detail => [
    protocol,
    if (request.isNotEmpty) request,
    if (operation.isNotEmpty) operation,
    if (planned) '规划',
    if (blocked) '需处理',
  ].join(' · ');

  factory BoardRelation._project(
    BlueprintObject link,
    Map<String, BoardNode> cards,
    bool blocked,
    Map<String, BoardNode> portCards,
    Map<String, ArchitecturePort> ports,
    Map<String, String> protocols,
  ) {
    if (ArchitecturePortLink.read(link) case final portLink?) {
      final source = ports[portLink.sourcePortRef];
      final target = ports[portLink.targetPortRef];
      final from = portCards[portLink.sourcePortRef];
      final to = portCards[portLink.targetPortRef];
      final observation = portLink.observationBinding;
      final logExport = portLink.logExportBinding;
      final logCollection = portLink.logCollectionBinding;
      final logStorage = portLink.logStorageBinding;
      final logArchive = portLink.logArchiveBinding;
      final logQuery = portLink.logQueryBinding;
      final transport =
          portLink.requestBinding?.label ??
          portLink.ingressBinding?.label ??
          portLink.messageBinding?.label ??
          observation?.label ??
          logExport?.label ?? logCollection?.label ?? logStorage?.label ?? logArchive?.label ?? logQuery?.label;
      final fallback =
          portLink.resourceBinding?.label ?? portLink.interaction.label;
      final operation = protocols[source?.contractRef] ?? '';
      return BoardRelation._(
        link,
        from?.id,
        to?.id,
        source == null
            ? portLink.sourcePortRef
            : '${from!.name} / ${source.name}',
        target == null
            ? portLink.targetPortRef
            : '${to!.name} / ${target.name}',
        transport ?? fallback,
        observation?.label ?? logExport?.label ?? logCollection?.label ?? logStorage?.label ?? logArchive?.label ?? logQuery?.label ??
            (transport == null || operation.isEmpty ? fallback : operation),
        [
          portLink.sourcePortRef,
          if (portLink.viaRef case final via?) cards[via]?.name ?? via,
          portLink.targetPortRef,
        ].join(' → '),
        operation,
        transport == null,
        blocked,
      );
    }
    final attributes = link.attributes;
    final source = attributes['sourceRef'];
    final target = attributes['targetRef'];
    String name(Object? ref) =>
        ref is String ? cards[ref]?.name ?? ref : '失效端点';
    final type = ArchitectureInterface.read(link);
    final protocol = attributes['protocol'];
    final kind = switch ((type, protocol, attributes['transport'])) {
      (ArchitectureInterface.http, 'HTTP' || 'HTTPS', _) => protocol as String,
      (ArchitectureInterface.grpc, 'TLS' || 'h2c', _) => 'gRPC $protocol',
      (final type?, _, _) => type.label,
      (_, _, 'kafka') => 'Kafka RPC',
      (_, _, 'inProcess') => '同进程',
      _ => '关系',
    };
    final method = switch ((type, attributes['method'])) {
      (ArchitectureInterface.http, final String value)
          when ArchitectureInterface.httpMethods.contains(value) =>
        value,
      (ArchitectureInterface.grpc, final String value) => value.trim(),
      _ => '',
    };
    return BoardRelation._(
      link,
      source is String ? source : null,
      target is String ? target : null,
      name(source),
      name(target),
      kind,
      method.isEmpty ? kind : '$method · $kind',
      type?.summary(link) ?? '',
      switch (attributes) {
        {'kind': 'serviceCall', 'operations': final operations} =>
          ServiceCallLink.operationSummary(
            operations,
            stateBound: attributes.containsKey('stateDomainRef'),
          ),
        {'operation': final String operation} => operation,
        _ => '',
      },
      ArchitectureDependency.isDraft(link) &&
          !ServiceDirectRoute.isDeclared(link),
      blocked,
    );
  }
}

class BoardGraph {
  final List<BoardNode> nodes;
  final List<Diagnostic> diagnostics;
  final List<BoardEdge> edges;
  final Map<String, Offset> positions;
  final Set<String> expandedServices;
  final Set<String> fixedNodes;
  final Map<String, BoardNode> _nodesByTarget;
  final Map<String, List<BoardEdge>> _relations;
  final Map<String, BlueprintObject> links;
  final Map<String, BoardRelation> relationships;
  final Map<String, ArchitecturePort> ports;
  final Map<String, int> portRows;
  final BoardDisplay display;
  final List<BoardEdge>? _priorDisplay;
  late final List<BoardEdge> displayEdges = _priorDisplay ?? _projectDisplayEdges();

  Iterable<BlueprintObject> get externalComponents =>
      nodes.where((node) => node.dependency).map((node) => node.object);

  BoardGraph._(
    this.nodes,
    this.diagnostics,
    this.edges,
    this.positions,
    this.expandedServices,
    this.fixedNodes,
    this._nodesByTarget,
    this._relations,
    this.links,
    this.relationships,
    this.ports,
    this.portRows,
    this.display, [this._priorDisplay]
  );

  /// 模块、端点和数据域保留自己的属性选择，在画布上定位到负责服务。
  BoardNode? nodeForTarget(String? id) => _nodesByTarget[id];
  bool isExpanded(String id) => expandedServices.contains(id);
  bool canLinkPorts(String? source, String? target) {
    final from = ports[source];
    final to = ports[target];
    return from?.direction == PortDirection.consume &&
        to?.direction == PortDirection.provide &&
        (from!.contractRef == null ||
            to!.contractRef == null ||
            from.contractRef == to.contractRef);
  }

  String? portLinkRejection(String source, String target) {
    if (canLinkPorts(source, target)) return null;
    if (ports[source]?.direction != PortDirection.consume) {
      return '请从消费端口发起连线。';
    }
    if (ports[target]?.direction != PortDirection.provide) {
      return '请选择提供端口作为连线目标。';
    }
    return '两端的契约标识不一致，请选择兼容的提供端口。';
  }

  BoardCardSize cardSize(String id) => display.sizes[id] ?? BoardCardSize.standard;
  Size sizeOf(String id) => _nodesByTarget[id]!.sizeFor(isExpanded(id), cardSize(id));

  bool isAggregated(String? relation) => relation != null &&
      relationships.containsKey(relation) &&
      displayEdges.any((edge) => edge.members.any((member) => member.id == relation));

  /// 查找、诊断定位到被过滤的关系时，临时显示它的全部线段。保留原筛选。
  bool isFiltered(String? relation) =>
      relation != null &&
      (display.filter != null || display.focus != null) &&
      relationships.containsKey(relation) &&
      !displayEdges.any((edge) => edge.represents(relation));

  List<BoardEdge> displayEdgesFor(String? relation) {
    if (isFiltered(relation)) {
      return [...displayEdges, ...edges.where((edge) => edge.id == relation)];
    }
    if (!isAggregated(relation)) return displayEdges;
    return [
      for (final edge in displayEdges)
        if (edge.members.where((member) => member.id == relation).firstOrNull case final member?) ...[
          _aggregate(edge.members.where((item) => item.id != relation).toList()),
          member,
        ] else edge,
    ];
  }

  BoardEdge _aggregate(List<BoardEdge> members) {
    final first = members.first;
    return members.length == 1 ? first : BoardEdge(
      'aggregate:${first.visualId}', first.source, first.target,
      '${first.kind.label} · ${members.length}', kind: first.kind, leg: first.leg,
      kafka: first.kafka, interaction: first.interaction,
      blocked: members.any((edge) => edge.blocked), members: List.unmodifiable(members),
    );
  }

  List<BoardEdge> _projectDisplayEdges() {
    final focus = display.focus;
    final focusedIds = focus == null || !_nodesByTarget.containsKey(focus) ? null : relationsOf(focus).map((edge) => edge.id).toSet();
    final filter = display.filter;
    final visible = filter == null && focusedIds == null ? edges : edges.where((edge) =>
      (filter == null || edge.kind == filter) && (focusedIds == null || focusedIds.contains(edge.id))).toList();
    if (!display.aggregateKafka) return visible;
    final groups = <(String, String, String?, BoardRelationshipKind, PortInteraction?), List<BoardEdge>>{};
    for (final edge in visible) {
      if (edge.kafka != null) (groups[_groupFor(edge)] ??= []).add(edge);
    }
    if (!groups.values.any((group) => group.length > 1)) return visible;
    return [
      for (final edge in visible)
        if (edge.kafka == null) edge
        else if (groups[_groupFor(edge)] case final members? when identical(edge, members.first))
          _aggregate(members),
    ];
  }

  (String, String, String?, BoardRelationshipKind, PortInteraction?) _groupFor(BoardEdge edge) =>
      (edge.source, edge.target, edge.leg, edge.kind, edge.interaction);
  Iterable<BoardEdge> relationsOf(String id) => _relations[id] ?? const [];
  Iterable<BoardRelation> relationshipsBetween(String first, String second) =>
      relationships.values.where(
        (relation) =>
            (relation.source == first && relation.target == second) ||
            (relation.source == second && relation.target == first),
      );

  BoardLayout autoArrange(BoardLayout layout) {
    final fixed = layout.withPositions({
      for (final id in layout.fixedNodes) id: ?positions[id],
    });
    return fixed.withPositions(
      _positions(nodes, fixed, edges, useExpandedSize: true),
    );
  }

  /// 拖动、撤销布局等纯视图变更复用同一组关系及诊断。
  BoardGraph withLayout(BoardLayout layout) => BoardGraph._(
    nodes,
    diagnostics,
    edges,
    _positions(nodes, layout, edges, useExpandedSize: true),
    layout.expandedServices,
    layout.fixedNodes,
    _nodesByTarget,
    _relations,
    links,
    relationships,
    ports,
    portRows,
    layout.display,
    layout.display.edgeMode == display.edgeMode ? displayEdges : null,
  );

  factory BoardGraph.project(
    ArchitectureBlueprint graph,
    List<Diagnostic> issues,
    BoardLayout layout, {
    ServiceAssemblyPlan? assembly,
  }) {
    // 装配计划和生成准入可能同时报告同一问题，卡片只统计一次。
    final seen = <(String, String, String, String, bool)>{};
    issues = issues
        .where(
          (d) => seen.add((
            d.code,
            d.path,
            d.explanation,
            d.relatedIds.join('\u0000'),
            d.blocking,
          )),
        )
        .toList();
    final counts = <String, int>{};
    for (final object in graph.allObjects) {
      counts.update(object.id, (value) => value + 1, ifAbsent: () => 1);
    }
    final childrenByOwner = _childrenByOwner(graph, counts);
    final nodes =
        [
          for (final id in {for (final role in graph.roles) role.id})
            _service(
              graph,
              graph.roles.firstWhere((role) => role.id == id),
              issues,
              counts[id] == 1,
              childrenByOwner[id] ?? const [],
            ),
          for (final id in {
            for (final component in graph.components)
              if (component.attributes['runtime'] == 'external' &&
                  counts[component.id] == 1)
                component.id,
          })
            _dependency(
              assembly,
              graph.components.firstWhere((component) => component.id == id),
              issues,
              childrenByOwner[id] ?? const [],
            ),
        ]..sort((left, right) {
          if (left.dependency != right.dependency) {
            return left.dependency ? 1 : -1;
          }
          return left.id.compareTo(right.id);
        });
    final cards = {for (final node in nodes) node.id: node};
    final portCards = {
      for (final node in nodes)
        for (final child in node.children)
          if (child.section == BoardSection.port) child.id: node,
    };
    final ports = {
      for (final port in graph.ports)
        if (portCards.containsKey(port.id)) port.id: port,
    };
    final links = {
      for (final link in graph.links)
        if (counts[link.id] == 1) link.id: link,
    };
    final blockedLinks = _blockedLinks(issues, links.values);
    final protocols = <String, String>{};
    for (final protocol in graph.protocols) {
      if (counts[protocol.id] != 1) continue;
      try {
        if (OperationContract.isDeclared(protocol)) {
          final contract = OperationContract.read(protocol);
          protocols[protocol.id] = '${contract.operation} v${contract.version}';
        } else if (MessagePayloadContract.isDeclared(protocol)) {
          final contract = MessagePayloadContract.read(protocol);
          protocols[protocol.id] = '${contract.message} v${contract.version}';
        }
      } on FormatException {
        // 损坏契约由诊断显示，画板仍保留端口和关系。
      }
    }
    final relationships = {
      for (final link in links.values)
        link.id: BoardRelation._project(
          link,
          cards,
          blockedLinks.contains(link.id),
          portCards,
          ports,
          protocols,
        ),
    };
    final edges = [
      for (final relation in relationships.values) ..._link(relation, cards),
      for (final node in nodes.where((node) => node.dependency))
        for (final owner in _owners(graph, node.id))
          if (cards.containsKey(owner))
            BoardEdge(
              node.id,
              owner,
              node.id,
              '状态存储',
              dependency: true,
              kind: BoardRelationshipKind.access,
              blocked: node.issues.any((d) => d.blocking),
            ),
    ];
    final targets = {...cards};
    for (final card in nodes) {
      for (final child in card.children) {
        targets[child.id] = card;
      }
    }
    for (final object in [...graph.dataDomains, ...graph.endpoints]) {
      if (counts[object.id] != 1) continue;
      final owner =
          object.attributes['ownerRef'] ??
          (object.kind == 'endpoint' ? object.scopeRef : null);
      final card = cards[owner];
      if (card != null && !card.dependency && card.unique) {
        targets[object.id] = card;
      }
    }
    final byNode = <String, Map<String, BoardEdge>>{};
    for (final edge in edges) {
      for (final node in {
        edge.source,
        edge.target,
        ?edge.sourcePortRef,
        ?edge.targetPortRef,
      }) {
        (byNode[node] ??= {}).putIfAbsent(
          edge.dependency ? edge.visualId : edge.id,
          () => edge,
        );
      }
    }
    return BoardGraph._(
      nodes,
      List.unmodifiable(issues),
      edges,
      _positions(nodes, layout, edges),
      layout.expandedServices,
      layout.fixedNodes,
      targets,
      {
        for (final entry in byNode.entries)
          entry.key: List.unmodifiable(entry.value.values),
      },
      Map.unmodifiable(links),
      Map.unmodifiable(relationships),
      Map.unmodifiable(ports),
      Map.unmodifiable({
        for (final node in nodes)
          for (final (index, child) in node.children.indexed)
            if (child.section == BoardSection.port) child.id: index,
      }),
      layout.display,
    );
  }

  static Map<String, List<BoardChild>> _childrenByOwner(
    ArchitectureBlueprint graph,
    Map<String, int> counts,
  ) {
    for (final module in graph.moduleInstances) {
      counts.update(module.id, (value) => value + 1, ifAbsent: () => 1);
    }
    for (final port in graph.ports) {
      counts.update(port.id, (value) => value + 1, ifAbsent: () => 1);
    }
    final byOwner = <String, List<BoardChild>>{};
    final services = {for (final role in graph.roles) role.id};
    final external = {
      for (final component in graph.components)
        if (component.attributes['runtime'] == 'external') component.id,
    };
    void add(String owner, String id, String name, BoardSection section) {
      if (counts[id] == 1 &&
          counts[owner] == 1 &&
          (services.contains(owner) ||
              (section == BoardSection.port && external.contains(owner)))) {
        (byOwner[owner] ??= []).add((
          id: id,
          name: name.trim().isEmpty ? id : name,
          section: section,
        ));
      }
    }

    final modules = {
      for (final module in graph.moduleInstances) module.id: module,
    };
    for (final port in graph.ports) {
      if (counts[port.ownerRef] != 1) continue;
      final module = modules[port.ownerRef];
      if (module != null && !module.portRefs.contains(port.id)) continue;
      add(
        module?.ownerRef ?? port.ownerRef,
        port.id,
        module == null ? port.name : '${module.name} / ${port.name}',
        BoardSection.port,
      );
    }

    for (final module in graph.moduleInstances) {
      add(module.ownerRef, module.id, module.name, BoardSection.module);
    }
    for (final endpoint in graph.endpoints) {
      final owner = endpoint.attributes['ownerRef'] ?? endpoint.scopeRef;
      if (owner is String) {
        add(owner, endpoint.id, endpoint.name, BoardSection.network);
      }
    }
    return byOwner;
  }

  static Set<String> _blockedLinks(
    List<Diagnostic> issues,
    Iterable<BlueprintObject> links,
  ) {
    final blockers = issues.where((issue) => issue.blocking).toList();
    if (blockers.isEmpty) return const {};
    final byPath = {
      for (final link in links) ...{
        'architecture.${link.kind}.${link.id}': link.id,
        'architecture.${link.kind}s.${link.id}': link.id,
      },
    };
    final ids = <String>{};
    for (final issue in blockers) {
      ids.addAll(issue.relatedIds);
      // 与诊断定位一致，优先命中包含点号的最具体关系 ID。
      var path = issue.path;
      while (path.startsWith('architecture.')) {
        if (byPath[path] case final String id) {
          ids.add(id);
          break;
        }
        path = path.substring(0, path.lastIndexOf('.'));
      }
    }
    return ids;
  }

  static BoardNode _service(
    ArchitectureBlueprint graph,
    BlueprintObject role,
    List<Diagnostic> issues,
    bool unique,
    List<BoardChild> children,
  ) {
    ServiceDesign? design;
    try {
      design = ServiceDesign.read(role);
    } on FormatException {
      // 保留可选中的原对象，由共享职责编辑器解释并修正。
    }
    final deployments = graph.deployments
        .where((deployment) => deploymentReferencesRole(deployment, role.id))
        .toList();
    final processes = deployments.where(isSimpleServiceProcess).toList();
    String? deploymentNode;
    if (processes.length == 1) {
      try {
        deploymentNode = serviceProcessNodeId(processes.single);
      } on FormatException {
        // 节点诊断定位到进程编辑器，卡片仍显示进程。
      }
    }
    final endpoints = graph.endpoints
        .where(
          (e) => e.attributes['ownerRef'] == role.id || e.scopeRef == role.id,
        )
        .toList();
    final state = graph.dataDomains
        .where((d) => d.attributes['ownerRef'] == role.id)
        .toList();
    final postgres = state.any(
      (d) => d.attributes['purpose'] == ServiceStateDomain.purpose,
    );
    final moduleCount = children
        .where((child) => child.section == BoardSection.module)
        .length;
    final modules = [
      if (design?.localCache == true) '缓存',
      if (moduleCount > 0) '模块 $moduleCount',
      if (design?.nacosDiscovery == true) '发现',
      if (design?.otlpTrace == true) '观测',
      if (design != null && design.features.isNotEmpty)
        '${design.features.length}',
    ];
    final related = [role, ...deployments, ...endpoints, ...state];
    return BoardNode(
      role,
      design,
      false,
      unique,
      design?.remote == false
          ? '用户本地运行'
          : switch (processes.length) {
              0 when deployments.length == 1 =>
                '规划部署 · ${deployments.single.name}',
              0 when deployments.isNotEmpty => '${deployments.length} 个规划部署单元',
              0
                  when design == null &&
                      role.attributes['executionScope'] == 'single-process' =>
                '既有方案 · 单进程',
              0 => '运行进程待确认',
              1 when deploymentNode != null =>
                '$deploymentNode · ${processes.single.name}',
              1 => '进程 · ${processes.single.name}',
              _ => '进程归属冲突',
            },
      {
        BoardSection.network: endpoints.isEmpty
            ? '接入'
            : endpoints
                  .map(
                    (endpoint) =>
                        endpoint.attributes['transport'] == 'websocket'
                        ? 'WebSocket'
                        : endpoint.attributes['transport'] == 'tcp'
                        ? 'TCP'
                        : '接入',
                  )
                  .toSet()
                  .join(' / '),
        BoardSection.state: postgres
            ? 'DB 访问 · PostgreSQL'
            : state.isEmpty
            ? '状态与存储'
            : '数据 · ${state.length}',
        BoardSection.capabilities: modules.isEmpty
            ? '模块'
            : '模块 · ${modules.join('/')}',
        BoardSection.relationships: '出入口',
      },
      issues
          .where(
            (issue) =>
                related.any((object) => _concerns(issue, object)) ||
                children.any((child) => _concernsChild(issue, child)),
          )
          .toList(),
      List.unmodifiable(children),
    );
  }

  static BoardNode _dependency(
    ServiceAssemblyPlan? assembly,
    BlueprintObject object,
    List<Diagnostic> issues,
    List<BoardChild> children,
  ) {
    final type = ArchitectureDependency.read(object);
    final clients = assembly?.externalClients(object.id) ?? const [];
    return BoardNode(
      object,
      null,
      true,
      true,
      ServiceKafkaBroker.isBroker(object)
          ? clients.isEmpty
                ? 'Kafka · RPC 传输组件'
                : 'Kafka · 已绑定 ${clients.length} 个客户端 · 外部待验'
          : type != null
          ? clients.isEmpty
                ? '${type.label} · 规划'
                : '${type.label} · 已绑定 ${clients.length} 个客户端 · 外部待验'
          : object.attributes['provider'] == ServiceStateDomain.provider
          ? 'PostgreSQL · 独立数据库'
          : '外部基础设施',
      const {},
      issues
          .where(
            (issue) =>
                _concerns(issue, object) ||
                children.any((child) => _concernsChild(issue, child)),
          )
          .toList(),
      List.unmodifiable(children),
    );
  }

  static bool _concernsChild(Diagnostic issue, BoardChild child) {
    if (issue.relatedIds.contains(child.id)) return true;
    final group = child.section == BoardSection.port
        ? 'ports'
        : 'moduleInstances';
    final path = 'architecture.$group.${child.id}';
    return issue.path == path || issue.path.startsWith('$path.');
  }

  static bool _concerns(Diagnostic issue, BlueprintObject object) =>
      issue.relatedIds.contains(object.id) ||
      [object.kind, '${object.kind}s'].any((kind) {
        final path = 'architecture.$kind.${object.id}';
        return issue.path == path || issue.path.startsWith('$path.');
      });

  static Set<String> _owners(ArchitectureBlueprint graph, String component) => {
    for (final data in graph.dataDomains)
      if (data.attributes['componentRef'] == component)
        if (data.attributes['ownerRef'] case final String owner) owner,
  };

  static Iterable<BoardEdge> _link(
    BoardRelation relation,
    Map<String, BoardNode> cards,
  ) sync* {
    final link = relation.object;
    final source = relation.source;
    final target = relation.target;
    if (ArchitecturePortLink.isDeclared(link)) {
      final portLink = ArchitecturePortLink.read(link);
      if (portLink != null && source != null && target != null) {
        final interaction = portLink.interaction;
        final kind = switch (interaction) {
          PortInteraction.requestResponse => BoardRelationshipKind.request,
          PortInteraction.oneWay || PortInteraction.publishSubscribe || PortInteraction.serverPush => BoardRelationshipKind.message,
          _ => BoardRelationshipKind.access,
        };
        if (portLink.viaRef case final via?) {
          if (cards[via]?.dependency != true ||
              via == source ||
              via == target) {
            return;
          }
          yield BoardEdge(
            link.id,
            source,
            via,
            relation.name,
            draft: relation.planned,
            blocked: relation.blocked,
            leg: 'out',
            kind: kind, interaction: interaction,
            kafka: cards[via]!.kafkaBroker ? via : null,
            sourcePortRef: portLink.sourcePortRef,
          );
          yield BoardEdge(
            link.id,
            via,
            target,
            relation.name,
            draft: relation.planned,
            blocked: relation.blocked,
            leg: 'in',
            kind: kind, interaction: interaction,
            kafka: cards[via]!.kafkaBroker ? via : null,
            targetPortRef: portLink.targetPortRef,
          );
          return;
        }
        yield BoardEdge(
          link.id,
          source,
          target,
          relation.name,
          draft: relation.planned,
          blocked: relation.blocked,
          kind: kind, interaction: interaction,
          sourcePortRef: portLink.sourcePortRef,
          targetPortRef: portLink.targetPortRef,
        );
      }
      return;
    }
    if (source == null ||
        target == null ||
        source == target ||
        !cards.containsKey(source) ||
        !cards.containsKey(target)) {
      return;
    }
    final blocked = relation.blocked;
    if (link.attributes['brokerRef'] case final String broker
        when link.attributes['transport'] == 'kafka' &&
            cards[broker]?.kafkaBroker == true) {
      yield BoardEdge(
        link.id,
        source,
        broker,
        relation.name,
        leg: 'out',
        kafka: broker,
        blocked: blocked,
      );
      yield BoardEdge(
        link.id,
        broker,
        target,
        relation.name,
        leg: 'in',
        kafka: broker,
        blocked: blocked,
      );
      return;
    }
    yield BoardEdge(
      link.id,
      source,
      target,
      relation.name,
      draft:
          link.attributes['kind'] == ArchitectureDependency.linkKind &&
          !ServiceDirectRoute.isEnabled(link),
      blocked: blocked,
      kind: ArchitectureDependency.isDraft(link) && !ServiceDirectRoute.isEnabled(link)
          ? BoardRelationshipKind.access : BoardRelationshipKind.request,
    );
  }

  static Map<String, Offset> _positions(
    List<BoardNode> nodes,
    BoardLayout layout,
    List<BoardEdge> edges, {
    bool useExpandedSize = false,
  }) {
    final placed = <String, Offset>{
      for (final node in nodes)
        if (layout.positions[node.id] case final Offset position)
          node.id: position,
    };
    if (placed.length == nodes.length) return placed;
    final occupied = <Rect>[
      for (final node in nodes)
        if (placed[node.id] case final position?)
          position &
              node.sizeFor(
                useExpandedSize && layout.expandedServices.contains(node.id),
                layout.display.sizes[node.id] ?? BoardCardSize.standard,
              ),
    ];
    // 多服务图按入口、内部职责和基础设施分列。每列独立避让固定位置和展开卡片。
    if (nodes.length >= 5 &&
        edges.isNotEmpty &&
        nodes.any((n) => n.dependency)) {
      final incoming = <String, int>{};
      final outgoing = <String, int>{};
      for (final edge in edges) {
        incoming.update(edge.target, (v) => v + 1, ifAbsent: () => 1);
        outgoing.update(edge.source, (v) => v + 1, ifAbsent: () => 1);
      }
      final ordered = [...nodes]
        ..sort((a, b) {
          int degree(BoardNode n) =>
              (outgoing[n.id] ?? 0) + (incoming[n.id] ?? 0);
          final order = degree(b).compareTo(degree(a));
          return order != 0 ? order : a.id.compareTo(b.id);
        });
      final lanes = <int, int>{};
      for (final node in ordered) {
        final lane = node.dependency
            ? 2
            : !incoming.containsKey(node.id)
            ? 0
            : 1;
        lanes[lane] = (lanes[lane] ?? 0) + 1;
      }
      final limit = math.max(3, math.sqrt(nodes.length).ceil());
      final widths = [
        for (var i = 0; i < 3; i++) ((lanes[i] ?? 0) / limit).ceil(),
      ];
      final nextY = <int, double>{};
      final count = <int, int>{};
      for (final node in ordered) {
        if (placed.containsKey(node.id)) continue;
        final lane = node.dependency
            ? 2
            : !incoming.containsKey(node.id)
            ? 0
            : 1;
        final column =
            widths.take(lane).fold(0, (a, b) => a + b) +
            (count[lane] ?? 0) % widths[lane];
        count[lane] = (count[lane] ?? 0) + 1;
        final size = node.sizeFor(
          layout.expandedServices.contains(node.id),
          layout.display.sizes[node.id] ?? BoardCardSize.standard,
        );
        var point = Offset(60 + column * 390, nextY[column] ?? 60);
        while (occupied.any((point & size).inflate(24).overlaps)) {
          point += const Offset(0, 68);
        }
        placed[node.id] = point;
        occupied.add(point & size);
        nextY[column] = point.dy + size.height + 90;
      }
      return placed;
    }
    final columns = math.max(2, math.sqrt(nodes.length).ceil());
    var slot = 0;
    for (final node in nodes) {
      if (placed.containsKey(node.id)) continue;
      final size = node.sizeFor(
        useExpandedSize && layout.expandedServices.contains(node.id),
        layout.display.sizes[node.id] ?? BoardCardSize.standard,
      );
      while (true) {
        final point = Offset(
          60 + (slot % columns) * 340,
          60 + (slot ~/ columns) * 254,
        );
        slot++;
        final bounds = point & size;
        if (!occupied.any(bounds.inflate(20).overlaps)) {
          placed[node.id] = point;
          occupied.add(bounds);
          break;
        }
      }
    }
    return placed;
  }
}

typedef BoardSnapshot = ({
  BlueprintDocument blueprint,
  Map<String, dynamic> view,
});

/// 有界内存历史。外部生成与草稿写入继续使用工作台原有操作。
class BoardHistory {
  final _undo = <BoardSnapshot>[];
  final _redo = <BoardSnapshot>[];
  BoardSnapshot? _current;

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  void synchronize(BoardSnapshot snapshot) {
    if (_current == snapshot) return;
    _undo.clear();
    _redo.clear();
    _current = snapshot;
  }

  BoardSnapshot rebase(
    BoardSnapshot snapshot,
    BoardSnapshot Function(BoardSnapshot) convert,
  ) {
    synchronize(snapshot);
    _undo.setAll(0, _undo.map(convert).toList());
    _redo.setAll(0, _redo.map(convert).toList());
    return _current = convert(snapshot);
  }

  void record(BoardSnapshot previous, BoardSnapshot next) {
    synchronize(previous);
    if (previous == next) return;
    _undo.add(previous);
    if (_undo.length > 60) _undo.removeAt(0);
    _redo.clear();
    _current = next;
  }

  BoardSnapshot? undo() {
    if (!canUndo) return null;
    _redo.add(_current!);
    return _current = _undo.removeLast();
  }

  BoardSnapshot? redo() {
    if (!canRedo) return null;
    _undo.add(_current!);
    return _current = _redo.removeLast();
  }
}
