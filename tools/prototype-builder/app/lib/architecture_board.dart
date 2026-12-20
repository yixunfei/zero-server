import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_board_deployment.dart';
import 'architecture_board_description.dart';
import 'architecture_board_data_scopes.dart';
import 'architecture_board_scope_migration.dart';
import 'architecture_board_inspector.dart';
import 'architecture_board_find.dart';
import 'architecture_board_model.dart';
import 'architecture_board_node_menu.dart';
import 'architecture_board_node_style.dart';
import 'architecture_board_overview.dart';
import 'architecture_board_quick_edit.dart';
import 'draft_session.dart';
import 'architecture_board_operation_editor.dart';
import 'architecture_board_port_editor.dart';
import 'architecture_board_reference.dart';
import 'architecture_board_scene.dart';
import 'architecture_board_arrangement.dart';
import 'architecture_board_selection.dart';
import 'architecture_board_subgraph_copy.dart';
import 'architecture_relationship_editor.dart';
import 'blueprint_editing.dart';
import 'local_cache_capacity_editor.dart';
import 'workbench_panel_controls.dart';

enum _EdgeAction {
  configure,
  relationships,
  overlapping,
  source,
  target,
  parallel,
  reverse,
  remove,
}

/// 五阶段工作台中的编辑模式。节点、模块和连线始终提交到同一蓝图。
class ArchitectureBoard extends StatefulWidget {
  final BoardSnapshot snapshot;
  final BoardTarget? initialTarget;
  final CompositionPlan plan;
  final GenerationReadiness readiness;
  final ServiceAssemblyPlan Function() serviceAssembly;
  final bool canUndo;
  final bool canRedo;
  final ValueChanged<BoardSnapshot> onChanged;
  final ValueChanged<String> onServiceSelected;
  final ValueChanged<GenerationReadinessIssue> onOpenReviewIssue;
  final ValueChanged<String> onOpenForm;
  final VoidCallback onReview;
  final bool returningToReview;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final VoidCallback? onCreateRuntimeDraft;
  final Future<BlueprintDocument?> Function()? loadSubgraphSource;

  const ArchitectureBoard({
    super.key,
    required this.snapshot,
    required this.initialTarget,
    required this.plan,
    required this.readiness,
    required this.serviceAssembly,
    required this.canUndo,
    required this.canRedo,
    required this.onChanged,
    required this.onServiceSelected,
    required this.onOpenReviewIssue,
    required this.onOpenForm,
    required this.onReview,
    this.returningToReview = false,
    required this.onUndo,
    required this.onRedo,
    this.onCreateRuntimeDraft,
    this.loadSubgraphSource,
  });

  @override
  ArchitectureBoardState createState() => ArchitectureBoardState();
}

class ArchitectureBoardState extends State<ArchitectureBoard> {
  late BoardTarget? _selected = _existingTarget(widget.initialTarget);
  Set<String> _selectedNodes = const {};
  int _locateRequest = 0;
  String? _locateMember;
  final _menu = MenuController();
  final _menuAnchor = GlobalKey();
  String? _contextId;
  bool _showDeployment = false;
  bool? _inspectorOpen;
  double _inspectorWidth = 350;
  String? _armed;
  String? _explicitPlacement;
  Set<String> _placedSubgraph = const {};
  BoardPendingLink? _pending;
  final _relationshipEditor = GlobalKey<ArchitectureRelationshipEditorState>();
  final _cacheEditor = GlobalKey<LocalCacheCapacityEditorState>();
  (ArchitectureBlueprint, CompositionPlan, GenerationReadiness)? _graphInput;
  Map<String, dynamic>? _graphView;
  late BoardGraph _cachedGraph;

  BlueprintDocument get _design => widget.snapshot.blueprint;
  BoardLayout? get _layout => BoardLayout.read(widget.snapshot.view);

  bool get hasUncommittedRelationship =>
      _relationshipEditor.currentState?.hasUncommittedRelationship ?? false;
  bool get hasUncommittedChanges =>
      hasUncommittedRelationship ||
      (_cacheEditor.currentState?.hasUncommittedChanges ?? false);

  bool _showInspector(double width) =>
      _inspectorOpen ?? (width >= 920 || _selected != null || _pending != null);

  void _revealInspector() {
    if (_inspectorOpen != true) setState(() => _inspectorOpen = true);
  }

  bool canWriteBlueprint() {
    if (hasUncommittedChanges) _revealInspector();
    if (_cacheEditor.currentState?.hasUncommittedChanges == true) return false;
    return _relationshipEditor.currentState?.canWriteBlueprint() ?? true;
  }

  /// 工作台与画板导航共用当前属性的应用、放弃及离开确认。
  void afterDiscard(VoidCallback action) {
    if (!hasUncommittedChanges) {
      action();
      return;
    }
    unawaited(
      confirmLeave().then((leave) {
        if (mounted && leave) action();
      }),
    );
  }

  Future<bool> confirmLeave() async {
    if (hasUncommittedChanges) _revealInspector();
    final editor = _relationshipEditor.currentState;
    final cache = _cacheEditor.currentState;
    if (cache != null && cache.hasUncommittedChanges) {
      return cache.confirmLeave();
    }
    if (editor == null || !editor.hasUncommittedRelationship) return true;
    if (!await editor.confirmDiscard(offerApply: true) || !mounted) {
      return false;
    }
    if (_pending != null) setState(() => _pending = null);
    return true;
  }

  BoardTarget? _existingTarget(BoardTarget? target) {
    final id = target?.id;
    if (target?.section == BoardSection.port) {
      return _design.architecture.ports.any((port) => port.id == id)
          ? target
          : null;
    }
    if (target?.section == BoardSection.module) {
      return _design.architecture.moduleInstances.any(
            (module) => module.id == id,
          )
          ? target
          : null;
    }
    if (id != null && !_design.architecture.allObjects.any((o) => o.id == id)) {
      return null;
    }
    return target;
  }

  @override
  void didUpdateWidget(covariant ArchitectureBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.snapshot.blueprint.project.id != _design.project.id) {
      _placedSubgraph = const {};
    }
    if (oldWidget.initialTarget != widget.initialTarget &&
        widget.initialTarget != null) {
      _selected = _existingTarget(widget.initialTarget);
      if (_selected != null) _inspectorOpen = true;
      _selectedNodes = const {};
      _pending = null;
      _armed = null;
    }
    _selected = _existingTarget(_selected);
    if (_pending case final link?) {
      final ids = _design.architecture.allObjects
          .map((object) => object.id)
          .toSet();
      if ([
        link.source,
        link.target,
        link.broker,
      ].whereType<String>().any((id) => !ids.contains(id))) {
        _pending = null;
      }
    }
    if (_armed != null &&
        !_design.architecture.allObjects.any((object) => object.id == _armed) &&
        !_design.architecture.ports.any((port) => port.id == _armed)) {
      _armed = null;
    }
  }

  void _select(
    BoardTarget? target, {
    Set<String> nodes = const {},
    bool reveal = true,
  }) {
    setState(() {
      if (reveal && (target != null || nodes.isNotEmpty)) {
        _inspectorOpen = true;
      }
      _selected = target;
      _selectedNodes = Set.unmodifiable(nodes);
      _pending = null;
      _armed = null;
    });
    final id = target?.id;
    if (id != null && _design.architecture.roles.any((role) => role.id == id)) {
      widget.onServiceSelected(id);
    }
  }

  void _navigate(BoardTarget? target) {
    if (_pending == null &&
        target == _selected &&
        _armed == null &&
        _selectedNodes.isEmpty) {
      if (target != null) _revealInspector();
      return;
    }
    afterDiscard(() {
      if (target?.section == BoardSection.link) {
        ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
      }
      _select(target);
    });
  }

  void _requestLocation([String? member]) {
    _locateMember = member;
    _locateRequest++;
  }

  void _selectNodes(Set<String> ids, BoardGraph graph, {bool locate = false}) {
    afterDiscard(() {
      if (locate) {
        _showDeployment = false;
        _requestLocation();
      }
      if (ids.length == 1) {
        final node = graph.nodeForTarget(ids.single)!;
        _select(
          boardTarget(
            node.dependency ? BoardSection.dependency : BoardSection.service,
            node.id,
          ),
        );
      } else {
        _select(null, nodes: ids);
      }
    });
  }

  void _startLink({
    String? source,
    String? target,
    String? broker,
    ArchitectureInterface? interfaceType,
  }) {
    ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
    setState(() {
      _selected = null;
      _selectedNodes = const {};
      _armed = null;
      _inspectorOpen = true;
      _pending = (
        source: source,
        target: target,
        broker: broker,
        interfaceType: interfaceType,
      );
    });
  }

  void _connect(String source, String target, BoardGraph graph) {
    if (graph.ports.containsKey(source) || graph.ports.containsKey(target)) {
      if (!graph.canLinkPorts(source, target)) return;
      final base = _design;
      setState(() => _armed = null);
      unawaited(
        editBoardPortLink(
          context,
          ports: graph.ports.values,
          externalComponents: graph.externalComponents,
          source: source,
          target: target,
          onSave: (command) => _editPort(base, command),
        ),
      );
      return;
    }
    final from = graph.nodeForTarget(source);
    final to = graph.nodeForTarget(target);
    if (from?.draftDependency == true || to?.draftDependency == true) {
      try {
        final next = const ArchitectureDependencyEditing().connect(
          _design,
          source,
          target,
        );
        _select(
          boardTarget(BoardSection.link, next.architecture.links.last.id),
        );
        _applyDesign(next, graph);
      } on ProjectGenerationException catch (failure) {
        _report(failure.message);
      }
      return;
    }
    _startLink(
      source: from?.kafkaBroker == true ? null : source,
      target: to?.kafkaBroker == true ? null : target,
      broker: from?.kafkaBroker == true
          ? source
          : to?.kafkaBroker == true
          ? target
          : null,
    );
  }

  void _createPortTarget(String portId, Offset at, BoardGraph graph) {
    final source = graph.ports[portId];
    if (source?.direction != PortDirection.consume) return;
    if (_design.schemaVersion != ModuleInstanceSpec.schemaVersion) {
      _report('请先预览并接受 schema 2.0.0 升级。');
      return;
    }
    final snapshot = widget.snapshot;
    final role = graph.nodeForTarget(portId)?.object;
    final location =
        (role == null ? null : ServiceDesign.read(role)?.location) ??
        ServiceRuntimeLocation.local;
    unawaited(
      editBoardPortTarget(
        context,
        source: source!,
        initialLocation: location,
        onSave: (name, location, interaction) {
          if (!mounted || widget.snapshot != snapshot) {
            throw const FormatException('设计已变化，请重新拉线。');
          }
          try {
            final next = const ArchitecturePortEditing().createTarget(
              _design,
              base: snapshot.blueprint,
              sourcePortRef: portId,
              targetName: name,
              location: location,
              interaction: interaction,
            );
            _select(boardTarget(BoardSection.link, next.linkId));
            _applyDesign(
              next.blueprint,
              graph,
              insertedId: next.roleId,
              at: at,
            );
          } on ProjectGenerationException catch (failure) {
            throw FormatException(failure.message);
          }
        },
      ),
    );
  }

  void _openIssue(GenerationReadinessIssue issue) {
    final diagnostic = issue.diagnostic;
    final target = diagnostic == null
        ? null
        : locateBoardDiagnostic(_design, diagnostic);
    if (target == null || issue.requirementId != null) {
      afterDiscard(() => widget.onOpenReviewIssue(issue));
    } else {
      _navigate(target);
    }
  }

  void _report(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  void _applyDesign(
    BlueprintDocument next,
    BoardGraph graph, {
    String? insertedId,
    Offset? at,
  }) {
    _explicitPlacement = at == null ? null : insertedId;
    _placedSubgraph = const {};
    var view = widget.snapshot.view;
    final layout = _layout;
    if (layout != null) {
      final before = graph.positions;
      final after = BoardGraph.project(
        next.architecture,
        const [],
        layout.withPositions({
          ...before,
          if (insertedId != null && at != null)
            insertedId: Offset(
              at.dx.clamp(
                -BoardLayout.coordinateLimit,
                BoardLayout.coordinateLimit,
              ),
              at.dy.clamp(
                -BoardLayout.coordinateLimit,
                BoardLayout.coordinateLimit,
              ),
            ),
        }),
      ).positions;
      if (after.isNotEmpty &&
          (before.length != after.length ||
              !after.keys.every(before.containsKey))) {
        view = layout.withPositions(
          after,
          expanded: layout.expandedServices.intersection(
            after.keys.toSet(),
          ),
          presentation: BoardDisplay(
            sizes: {for (final entry in layout.display.sizes.entries) if (after.containsKey(entry.key)) entry.key: entry.value},
            filter: layout.display.filter,
            focus: after.containsKey(layout.display.focus) ? layout.display.focus : null,
            aggregateKafka: layout.display.aggregateKafka,
          ),
        ).write(view);
      } else if (before.isNotEmpty && after.isEmpty) {
        view = {...view}..remove(BoardLayout.viewKey);
      }
    }
    widget.onChanged((blueprint: next, view: view));
  }

  void _add(ServiceRuntimeLocation location, BoardGraph graph, {Offset? at}) {
    try {
      var design = _design;
      var boundary = RuntimeBoundary.read(design.extensions);
      if (boundary == null) {
        if (design.architecture.allObjects.any(
              (object) =>
                  !ArchitectureDependency.isDraft(object) &&
                  !ServiceKafkaBroker.isBroker(object),
            ) ||
            design.selections.isNotEmpty ||
            design.configuration.isNotEmpty ||
            design.extensions.keys.any((key) => key != GenerationDefaultScheme.extensionKey)) {
          _select(boardTarget(BoardSection.boundary));
          _report('已有方案保留原装配。请先明确运行边界，再添加新的逻辑服务。');
          return;
        }
        boundary = location == ServiceRuntimeLocation.server
            ? RuntimeBoundary.serverOnly()
            : RuntimeBoundary.offline();
        design = BlueprintEditing.copy(
          design,
          extensions: {
            ...design.extensions,
            RuntimeBoundary.extensionKey: boundary.toJson(),
          },
        );
      }
      const editing = ServiceDesignEditing();
      var next = editing.add(design, location);
      final role = next.architecture.roles.last;
      final processes = next.architecture.deployments
          .where(isSimpleServiceProcess)
          .toList();
      if (location == ServiceRuntimeLocation.server &&
          boundary.deployment == ServerDeployment.singleProcess &&
          processes.length <= 1) {
        final process = processes.firstOrNull;
        if (process != null ||
            !next.architecture.allObjects.any(
              (item) => item.id == 'process.main',
            )) {
          next = editing.placeInProcess(
            next,
            roleId: role.id,
            processId: process?.id ?? 'process.main',
            processName: process?.name ?? '服务进程',
          );
        }
      }
      _select(boardTarget(BoardSection.service, role.id));
      _applyDesign(next, graph, insertedId: role.id, at: at);
      widget.onServiceSelected(role.id);
    } on ProjectGenerationException catch (failure) {
      _report(failure.message);
    } on FormatException catch (failure) {
      _report(failure.message);
    }
  }

  void _addDependency(
    ArchitectureDependency type,
    BoardGraph graph, {
    Offset? at,
  }) {
    final next = const ArchitectureDependencyEditing().add(_design, type);
    final node = next.architecture.components.last;
    _select(boardTarget(BoardSection.dependency, node.id));
    _applyDesign(next, graph, insertedId: node.id, at: at);
  }

  void _addKafka(BoardGraph graph, {Offset? at}) {
    final next = const ServiceKafkaEditing().add(_design);
    final node = next.architecture.components.last;
    _select(boardTarget(BoardSection.dependency, node.id));
    _applyDesign(next, graph, insertedId: node.id, at: at);
  }

  Future<void> _previewReference(BoardGraph graph) async {
    final snapshot = widget.snapshot;
    final proposal = await showDialog<ArchitectureReferenceProposal>(
      context: context,
      builder: (context) => ArchitectureBoardReference(blueprint: _design),
    );
    if (!mounted || proposal == null) return;
    if (widget.snapshot != snapshot) {
      _report('设计已变化，请重新预览参考映射。');
      return;
    }
    try {
      _applyDesign(proposal.accept(_design), graph);
    } on FormatException catch (failure) {
      _report(failure.message);
    }
  }

  void describeArchitecture() =>
      afterDiscard(() => _previewDescription(_cachedGraph));

  Future<void> _previewDescription(BoardGraph graph) async {
    final snapshot = widget.snapshot;
    final proposal = await showDialog<ArchitectureDraftProposal>(
      context: context,
      builder: (context) => ArchitectureBoardDescription(blueprint: _design),
    );
    if (!mounted || proposal == null) return;
    if (widget.snapshot != snapshot) {
      _report('设计已变化，请重新预览文字描述。');
      return;
    }
    try {
      _applyDesign(proposal.accept(_design), graph);
    } on FormatException catch (failure) {
      _report(failure.message);
    }
  }

  Future<void> _previewScopeMigration() async {
    final plan = ServiceAssemblyPlan.resolve(_design);
    if (!plan.valid) {
      _report(
        plan.diagnostics.firstWhere((issue) => issue.blocking).explanation,
      );
      return;
    }
    if (plan.scopeMigrations.isEmpty) {
      _report('先在蓝图声明源、目标和预期检查点，再预览迁移。');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) =>
          ArchitectureBoardScopeMigration(plans: plan.scopeMigrations),
    );
  }

  Future<void> _editDataScopes(BoardGraph graph) async {
    final snapshot = widget.snapshot;
    final next = await showDialog<BlueprintDocument>(
      context: context,
      builder: (context) => ArchitectureBoardDataScopes(blueprint: _design),
    );
    if (!mounted || next == null || widget.snapshot != snapshot) return;
    if (!identical(next, _design)) _applyDesign(next, graph);
  }

  Future<void> _bindPostgresql(BoardGraph graph) async {
    final owners = graph.nodes.where((node) => node.canConnect).toList();
    if (owners.isEmpty) {
      _report('先添加在线服务，再选择由它负责 PostgreSQL 持久状态。');
      return;
    }
    final snapshot = widget.snapshot;
    final owner = await showDialog<BoardNode>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('选择持久状态的负责服务'),
        children: [
          for (final node in owners)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, node),
              child: Text(node.name),
            ),
        ],
      ),
    );
    if (!mounted || owner == null || widget.snapshot != snapshot) return;
    final scopes = _design.architecture.dataScopes;
    final scope = scopes.isEmpty
        ? ''
        : await showDialog<String>(
            context: context,
            builder: (context) => SimpleDialog(
              title: const Text('选择新持久状态的数据作用域'),
              children: [
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, ''),
                  child: const Text('不绑定作用域'),
                ),
                for (final scope in scopes)
                  SimpleDialogOption(
                    key: ValueKey('state-scope-${scope.id}'),
                    onPressed: () => Navigator.pop(context, scope.id),
                    child: Text(
                      '${scope.name} · ${scope.attributes['namespace']}',
                    ),
                  ),
              ],
            ),
          );
    if (!mounted || scope == null || widget.snapshot != snapshot) return;
    try {
      final next = const ServiceStateEditing().add(
        _design,
        owner: owner.id,
        name: '${owner.name}持久状态',
        dataScopeRef: scope.isEmpty ? null : scope,
      );
      _select(
        boardTarget(
          BoardSection.dependency,
          next.architecture.components.last.id,
        ),
      );
      _applyDesign(next, graph);
    } on ProjectGenerationException catch (failure) {
      _report(failure.message);
    } on FormatException catch (failure) {
      _report(failure.message);
    }
  }

  Future<void> _insertAt(Offset global, Offset at, BoardGraph graph) async {
    final box = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final point = box.globalToLocal(global);
    final snapshot = widget.snapshot;
    final action = await showMenu<Object>(
      context: context,
      position: RelativeRect.fromSize(point & Size.zero, box.size),
      items: [
        const PopupMenuItem(
          value: ServiceRuntimeLocation.server,
          child: Text('在此添加服务器'),
        ),
        const PopupMenuItem(
          value: ServiceRuntimeLocation.local,
          child: Text('在此添加本地模块'),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'kafka', child: Text('在此添加 Kafka 集群')),
        for (final type in ArchitectureDependency.values)
          PopupMenuItem(value: type, child: Text('${type.label} · 规划')),
      ],
    );
    if (!mounted || widget.snapshot != snapshot) return;
    if (action == null) return;
    afterDiscard(() {
      if (action is ServiceRuntimeLocation) _add(action, graph, at: at);
      if (action is ArchitectureDependency) {
        _addDependency(action, graph, at: at);
      }
      if (action == 'kafka') _addKafka(graph, at: at);
    });
  }

  Future<void> _edgeMenu(
    BoardEdge edge,
    Offset global,
    BoardGraph graph,
    List<BoardEdge> overlapping,
  ) async {
    final box = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final point = box.globalToLocal(global);
    final snapshot = widget.snapshot;
    final link = graph.links[edge.id];
    final portLink = link == null ? null : ArchitecturePortLink.read(link);
    final portEdge = portLink != null;
    final source = graph.nodeForTarget(
      portLink?.sourcePortRef ??
          link?.attributes['sourceRef'] as String? ??
          edge.source,
    )!;
    final target = graph.nodeForTarget(
      portLink?.targetPortRef ??
          link?.attributes['targetRef'] as String? ??
          edge.target,
    )!;
    final editable = link != null && _canRemoveLink(link);
    final pairCount = graph.relationshipsBetween(source.id, target.id).length;
    final action = await showMenu<_EdgeAction>(
      context: context,
      position: RelativeRect.fromSize(point & Size.zero, box.size),
      items: [
        PopupMenuItem(
          value: _EdgeAction.configure,
          child: Text(edge.dependency ? '配置关联组件' : '配置关系与方式'),
        ),
        if (overlapping.length > 1)
          PopupMenuItem(
            value: _EdgeAction.overlapping,
            child: Text('查看重叠关系（${overlapping.length}）'),
          ),
        if (pairCount > 1)
          PopupMenuItem(
            value: _EdgeAction.relationships,
            child: Text('查看两端的关系（$pairCount）'),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: _EdgeAction.source,
          child: Text('定位起点 · ${source.name}'),
        ),
        PopupMenuItem(
          value: _EdgeAction.target,
          child: Text('定位终点 · ${target.name}'),
        ),
        if (!portEdge && source.canConnect && target.canConnect) ...[
          const PopupMenuItem(
            value: _EdgeAction.parallel,
            child: Text('新建同方向关系'),
          ),
          const PopupMenuItem(
            value: _EdgeAction.reverse,
            child: Text('新建反向关系'),
          ),
        ],
        if (editable) ...[
          const PopupMenuDivider(),
          const PopupMenuItem(value: _EdgeAction.remove, child: Text('删除这条关系')),
        ],
      ],
    );
    if (!mounted || action == null || snapshot != widget.snapshot) return;
    switch (action) {
      case _EdgeAction.configure:
        final editor = _relationshipEditor.currentState;
        if (_selected?.id == edge.id && editor != null) {
          ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
          editor.revealConfiguration();
        } else {
          _navigate(edge.selection);
        }
      case _EdgeAction.relationships:
        await _find(graph, between: (source.id, target.id));
      case _EdgeAction.overlapping:
        await _find(graph, overlapping: overlapping);
      case _EdgeAction.source:
      case _EdgeAction.target:
        final node = action == _EdgeAction.source ? source : target;
        if (portEdge) {
          final id = action == _EdgeAction.source
              ? portLink.sourcePortRef
              : portLink.targetPortRef;
          _navigate(boardTarget(BoardSection.port, id));
          return;
        }
        _navigate(
          boardTarget(
            node.dependency
                ? BoardSection.dependency
                : BoardSection.relationships,
            node.id,
          ),
        );
      case _EdgeAction.parallel:
        afterDiscard(() => _startLink(source: source.id, target: target.id));
      case _EdgeAction.reverse:
        afterDiscard(
          () => _startLink(
            source: target.id,
            target: source.id,
            interfaceType: link == null
                ? null
                : ArchitectureInterface.read(link),
          ),
        );
      case _EdgeAction.remove:
        if (link != null) {
          afterDiscard(() {
            if (portEdge) {
              try {
                _editPort(_design, RemoveArchitecturePortLink(link.id));
              } on FormatException catch (failure) {
                _report(failure.message);
              }
            } else {
              unawaited(_remove(link, graph, link: true));
            }
          });
        }
    }
  }

  void _openNodeMenu(String id, Offset global) => afterDiscard(() {
    final node = _cachedGraph.nodeForTarget(id);
    if (node == null || node.id != id) return;
    if (_menu.isOpen) _menu.close();
    // 浏览菜单时保持当前可用空间，选择编辑操作后才呈现表单。
    _inspectorOpen ??= _showInspector(context.size!.width);
    if (_selectedNodes.contains(id)) {
      setState(() => _contextId = id);
    } else {
      _contextId = id;
      _select(
        boardTarget(
          node.dependency ? BoardSection.dependency : BoardSection.service,
          id,
        ),
        reveal: false,
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _contextId != id || _showDeployment) return;
      final box = _menuAnchor.currentContext?.findRenderObject() as RenderBox?;
      if (box != null) _menu.open(position: box.globalToLocal(global));
    });
  });

  void _runNodeAction(
    BoardNode node,
    Object action,
    BoardGraph graph,
    BoardLayout? layout,
  ) {
    final id = node.id;
    switch (action) {
      case BoardSection section:
        _navigate(boardTarget(section, id));
      case BoardCardSize size when layout != null:
        _resizeNode(node, size, graph, layout);
      case BoardArrangement arrangement when layout != null:
        _arrange(graph, layout, arrangement);
      case NodeAction.quick:
        _quickEdit(node);
      case NodeAction.edit:
        _requestLocation();
        _select(
          boardTarget(
            node.dependency ? BoardSection.dependency : BoardSection.service,
            id,
          ),
        );
      case NodeAction.focus:
        _updateDisplay(focus: id, changeFocus: true);
      case NodeAction.pin:
        _toggleFixed(graph);
      case NodeAction.expand when layout != null:
        _toggleExpanded(layout, id);
      case NodeAction.copy:
        _copySelection(graph);
      case NodeAction.remove:
        _remove(node.object, graph, link: false);
      case NodeAction.connect:
        _startLink(source: id);
      case NodeAction.locate:
        setState(() => _requestLocation());
      case NodeAction.related:
        _related(node);
      case NodeAction.issues:
        _nodeIssues(node);
    }
  }

  Future<void> _quickEdit(BoardNode node) async {
    if (!node.canQuickEdit) return;
    if (hasUncommittedChanges) {
      if (!await confirmLeave() || !mounted) return;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final current = _cachedGraph.nodeForTarget(node.id);
      if (current == null || !current.canQuickEdit) return;
      node = current;
    }
    final base = widget.snapshot;
    void apply(BlueprintDocument next) {
      if (!mounted || identical(base.blueprint, next)) return;
      if (widget.snapshot != base) {
        _report('设计已经变化，请重新打开快速编辑。');
        return;
      }
      _applyDesign(next, _cachedGraph);
    }

    if (node.design case final service?) {
      final next = await quickEditService(context, base.blueprint, service);
      if (next != null) apply(next);
    } else {
      await ArchitectureBoardInspector.editDependency(
        context,
        base.blueprint,
        node.object,
        ArchitectureDependency.read(node.object),
        apply,
      );
    }
  }

  Future<void> _related(BoardNode node) async {
    final base = widget.snapshot;
    final result = await browseBoardRelations(context, _cachedGraph, node);
    if (!mounted || result == null || base != widget.snapshot) return;
    afterDiscard(() {
      _requestLocation();
      _select(result);
    });
  }

  Future<void> _nodeIssues(BoardNode node) async {
    final base = widget.snapshot;
    final result = await browseBoardIssues(context, node);
    if (!mounted || result == null || base != widget.snapshot) return;
    afterDiscard(() {
      final target = locateBoardDiagnostic(_design, result);
      _showDeployment =
          target?.section == BoardSection.process ||
          target?.section == BoardSection.instanceGroup;
      if (target != null && !_showDeployment) _requestLocation();
      _select(target ?? boardTarget(BoardSection.issues));
    });
  }

  void _resizeNode(BoardNode node, BoardCardSize size, BoardGraph graph, BoardLayout layout) {
    if (graph.cardSize(node.id) == size) return;
    final positions = {...graph.positions};
    final display = layout.display.withSize(node.id, size);
    final bounds = positions[node.id]! & node.sizeFor(layout.expandedServices.contains(node.id), size);
    final overlaps = positions.entries.any((entry) => entry.key != node.id &&
        bounds.overlaps(entry.value & graph.sizeOf(entry.key)));
    if (overlaps && layout.fixedNodes.contains(node.id)) {
      _report('新尺寸会与另一节点重叠。请取消固定位置后再修改尺寸。');
      return;
    }
    if (overlaps) positions.remove(node.id);
    var next = layout.withPositions(positions, presentation: display);
    if (overlaps) next = next.withPositions(graph.withLayout(next).positions);
    widget.onChanged((blueprint: _design, view: next.write(widget.snapshot.view)));
  }

  void _updateDisplay({BoardRelationshipKind? filter, bool changeFilter = false,
      String? focus, bool changeFocus = false, bool toggleAggregate = false}) {
    final layout = _layout;
    if (layout == null) return;
    final previous = layout.display;
    final next = layout.withPositions(layout.positions, presentation: BoardDisplay(
      sizes: previous.sizes,
      filter: changeFilter ? filter : previous.filter,
      focus: changeFocus ? (focus == previous.focus ? null : focus) : previous.focus,
      aggregateKafka: toggleAggregate ? !previous.aggregateKafka : previous.aggregateKafka,
    ));
    widget.onChanged((blueprint: _design, view: next.write(widget.snapshot.view)));
  }

  void _editPort(BlueprintDocument base, PortEdit command) {
    if (!mounted) throw const FormatException('画板已关闭。');
    final next = const ArchitecturePortEditing().apply(
      _design,
      command,
      base: base,
    );
    _select(switch (command) {
      RemoveArchitecturePort() || RemoveArchitecturePortLink() => null,
      SaveArchitecturePortLink() ||
      ConfigurePortRequest() ||
      ConfigurePortIngress() ||
      ConfigurePortObservation() ||
      ConfigurePortLogExport() ||
      ConfigurePortLogCollection() ||
      ConfigurePortLogStorage() ||
      ConfigurePortLogArchive() ||
      ConfigurePortLogQuery() ||
      ConfigurePortMessage() ||
      ConfigurePortResource() => boardTarget(BoardSection.link, command.id),
      SaveOperationContract() ||
      RemoveOperationContract() ||
      SaveMessagePayloadContract() ||
      RemoveMessagePayloadContract() => _selected,
      AddArchitecturePort() ||
      ConfigureArchitecturePort() => boardTarget(BoardSection.port, command.id),
    });
    _applyDesign(next, _cachedGraph);
  }

  void _openOperations() {
    final base = _design;
    unawaited(
      editBoardOperations(
        context,
        base.architecture.protocols,
        (command) => _editPort(base, command),
      ),
    );
  }

  Future<void> _find(
    BoardGraph graph, {
    (String, String)? between,
    List<BoardEdge>? overlapping,
    String? heading,
  }) async {
    final snapshot = widget.snapshot;
    final result = await findBoardObject(
      context,
      graph,
      deployment: between == null && overlapping == null
          ? BoardDeploymentProjection(_design.architecture)
          : null,
      between: between,
      overlapping: overlapping,
      heading: heading,
      selectedId: _selected?.id,
      selectedNodes: _layoutSelection(graph),
    );
    if (!mounted || result == null || widget.snapshot != snapshot) return;
    final target = result.target;
    if (target == null) {
      _selectNodes(result.nodes, graph, locate: true);
      return;
    }
    afterDiscard(() {
      final showDeployment =
          target.section == BoardSection.process ||
          target.section == BoardSection.instanceGroup;
      _showDeployment = showDeployment;
      if (!showDeployment) _requestLocation();
      _select(target);
    });
  }

  void _saveLink(BlueprintDocument next, BoardGraph graph) {
    final id = _pending == null
        ? _selected?.id
        : next.architecture.links.last.id;
    _select(boardTarget(BoardSection.link, id));
    if (!identical(next, _design)) _applyDesign(next, graph);
  }

  VoidCallback? _deleteShortcut(BoardGraph graph) {
    if (_showDeployment || _selectedNodes.isNotEmpty || _armed != null) {
      return null;
    }
    final target = _selected;
    if (target == null || target.id == null) return null;
    final id = target.id!;
    final node = graph.nodeForTarget(id);
    final object = switch (target.section) {
      BoardSection.service || BoardSection.dependency
          when node != null && node.id == id && node.unique =>
        node.object,
      BoardSection.link => graph.relationships[id]?.object,
      _ => null,
    };
    if (object == null) return null;
    final link = target.section == BoardSection.link;
    final editable = link
        ? _canRemoveLink(object)
        : target.section == BoardSection.service ||
              ServiceKafkaBroker.isBroker(object) ||
              ArchitectureDependency.isDraft(object);
    return editable
        ? () =>
              afterDiscard(() => unawaited(_remove(object, graph, link: link)))
        : null;
  }

  bool _canRemoveLink(BlueprintObject link) =>
      ArchitecturePortLink.isDeclared(link) ||
      link.attributes['kind'] == 'serviceCall' ||
      ArchitectureDependency.isDraft(link);

  Future<void> _remove(
    BlueprintObject object,
    BoardGraph graph, {
    required bool link,
  }) async {
    final snapshot = widget.snapshot;
    final source = snapshot.blueprint;
    try {
      final draft = ArchitectureDependency.isDraft(object);
      final broker = ServiceKafkaBroker.isBroker(object);
      final portLink = link && ArchitecturePortLink.isDeclared(object);
      final next = portLink
          ? const ArchitecturePortEditing().apply(
              source,
              RemoveArchitecturePortLink(object.id),
              base: source,
            )
          : broker
          ? const ServiceKafkaEditing().remove(source, object.id)
          : draft
          ? const ArchitectureDependencyEditing().remove(source, object.id)
          : link
          ? const ServiceCallEditing().remove(source, object.id)
          : const ServiceDesignEditing().remove(source, object.id);
      final impact = ArchitectureRemovalImpact.between(source, next);
      final deployments = ServiceContainerSettings.removedResources(source, next);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('删除“${object.name}”？'),
          content: SizedBox(
            width: 470,
            child: SingleChildScrollView(
              child: Text(
                [
                  if (broker)
                    '从设计移除此外部 Kafka 节点。'
                  else if (draft)
                    '从设计移除此规划项及关联的规划连线。'
                  else if (portLink)
                    '从设计移除这条端口关系。'
                  else if (link)
                    '从设计移除这项调用。'
                  else
                    '从设计移除服务、它的标准监听，并解除简单进程归属。',
                  if (impact.removed.length > 1)
                    '同时移除：${impact.removed.where((item) => item.id != object.id).map((item) => item.name).join('、')}。',
                  if (deployments.isNotEmpty)
                    '同时撤出本地部署选项：${deployments.join('、')}。',
                  if (impact.referenced.isNotEmpty)
                    '以下引用保留，审查会提示修复：${impact.referenced.map((item) => item.name).join('、')}。',
                  if (impact.requirements.isNotEmpty)
                    '以下需求继续保留，审查会定位失效引用：${impact.requirements.map((node) => node.id).join('、')}。',
                  '已有工程、业务代码和外部数据继续保留。服务级覆盖仍可在审查中查看。',
                ].join('\n\n'),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('删除设计对象'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true || snapshot != widget.snapshot) return;
      _select(null);
      _applyDesign(next, graph);
    } on ProjectGenerationException catch (failure) {
      _report(failure.message);
    } on FormatException catch (failure) {
      _report(failure.message);
    }
  }

  Future<void> _autoArrange(BoardGraph graph) async {
    final snapshot = widget.snapshot;
    if (_layout == null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('替换当前布局记录？'),
          content: const Text('这个版本无法读取原布局。选择自动排布会替换布局记录，运行设计继续保留。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('使用自动排布'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true || snapshot != widget.snapshot) return;
    }
    final layout = _layout;
    final arranged = graph.autoArrange(layout ?? const BoardLayout.empty());
    final current = snapshot.view;
    if (layout != null &&
        layout.positions.length == arranged.positions.length &&
        arranged.positions.entries.every(
          (entry) => layout.positions[entry.key] == entry.value,
        ) &&
        layout.fixedNodes.length == arranged.fixedNodes.length) {
      return;
    }
    final view = arranged.positions.isEmpty && arranged.expandedServices.isEmpty
        ? ({...current}..remove(BoardLayout.viewKey))
        : arranged.write(current);
    widget.onChanged((blueprint: _design, view: view));
  }

  Set<String> _layoutSelection(BoardGraph graph) {
    if (_showDeployment) return const {};
    if (_selectedNodes.isNotEmpty) return _selectedNodes;
    final id = _selected?.id;
    final node = graph.nodeForTarget(id);
    return node != null && node.unique && node.id == id ? {node.id} : const {};
  }

  Future<void> _copySelection(BoardGraph graph) async {
    final layout = _layout;
    final selected = _layoutSelection(graph);
    if (layout == null || selected.isEmpty) return;
    await _previewSubgraph(graph, layout, selected, widget.snapshot);
  }

  Future<void> _importSubgraph(BoardGraph graph) async {
    final layout = _layout;
    if (layout == null || _showDeployment) return;
    final snapshot = widget.snapshot;
    final source = await widget.loadSubgraphSource?.call();
    if (!mounted || source == null) return;
    if (widget.snapshot != snapshot) {
      _report('设计已变化，请重新打开源蓝图。');
      return;
    }
    final selected = await selectBoardSubgraph(context, source);
    if (!mounted || selected == null) return;
    await _previewSubgraph(graph, layout, selected, snapshot, source: source);
  }

  Future<void> _previewSubgraph(
    BoardGraph graph,
    BoardLayout layout,
    Set<String> selected,
    BoardSnapshot snapshot, {
    BlueprintDocument? source,
  }) async {
    if (widget.snapshot != snapshot) {
      _report('设计已变化，请重新预览子图。');
      return;
    }
    try {
      final preview = const ArchitectureSubgraphCopy().preview(
        source ?? _design,
        selected,
        into: source == null ? null : _design,
      );
      final sourceLayout = source == null
          ? null
          : BoardLayout.read(source.editorView) ?? const BoardLayout.empty();
      final placement = preview.canApply
          ? placeBoardSubgraphCopy(
              graph,
              layout,
              selected,
              preview.idMapping,
              sourceLayout: sourceLayout,
              sourceGraph: source == null
                  ? null
                  : BoardGraph.project(
                      source.architecture,
                      const [],
                      sourceLayout!,
                    ),
            )
          : null;
      final accepted = await showBoardSubgraphCopy(
        context,
        preview,
        placement,
        importing: source != null,
      );
      if (!mounted || accepted != true || placement == null) return;
      if (widget.snapshot != snapshot) {
        _report('设计已变化，请重新预览子图。');
        return;
      }
      final blueprint = preview.accept(_design, source: source);
      final copies = {for (final id in selected) preview.idMapping[id]!};
      final view = placement.write(snapshot.view);
      _explicitPlacement = null;
      _placedSubgraph = copies;
      widget.onChanged((blueprint: blueprint, view: view));
      _select(
        copies.length == 1 ? boardTarget(BoardSection.service, copies.single) : null,
        nodes: copies.length == 1 ? const {} : copies,
      );
    } on ProjectGenerationException catch (failure) {
      _report(failure.message);
    } on FormatException catch (failure) {
      _report(failure.message);
    }
  }

  void _toggleFixed(BoardGraph graph) {
    final layout = _layout;
    final nodes = _layoutSelection(graph);
    if (layout == null || nodes.isEmpty) return;
    final selected = {...layout.fixedNodes};
    if (nodes.every(selected.contains)) {
      selected.removeAll(nodes);
    } else {
      selected.addAll(nodes);
    }
    final next = layout.withPositions(
      {
        ...layout.positions,
        for (final id in nodes) id: graph.positions[id]!,
      },
      fixed: selected,
    );
    widget.onChanged((
      blueprint: _design,
      view: next.write(widget.snapshot.view),
    ));
  }

  PopupMenuItem<String>? _fixedMenuItem(BoardGraph graph) {
    final nodes = _layoutSelection(graph);
    if (nodes.isEmpty || _layout == null) return null;
    final fixed = nodes.every(graph.fixedNodes.contains);
    return PopupMenuItem(
      key: const ValueKey('board-toggle-fixed'),
      value: 'fixed',
      child: Text(fixed ? '取消固定位置' : '固定节点位置'),
    );
  }

  void _toggleExpanded(BoardLayout layout, String id) {
    final expanded = {...layout.expandedServices};
    if (!expanded.remove(id)) expanded.add(id);
    widget.onChanged((
      blueprint: _design,
      view: layout.withPositions(
        layout.positions,
        expanded: expanded,
      ).write(widget.snapshot.view),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final layout = _layout;
    final view = widget.snapshot.view;
    final input = (_design.architecture, widget.plan, widget.readiness);
    if (_graphInput != input) {
      _cachedGraph = BoardGraph.project(
        _design.architecture,
        [
          ...widget.plan.diagnostics,
          for (final issue in widget.readiness.blockers) ?issue.diagnostic,
        ],
        layout ?? const BoardLayout.empty(),
        assembly: _design.architecture.components.isEmpty
            ? null
            : widget.serviceAssembly(),
      );
      if (_selectedNodes.isNotEmpty) {
        final valid = _selectedNodes
            .where(
              (id) =>
                  _cachedGraph.nodeForTarget(id)?.unique == true &&
                  _cachedGraph.positions.containsKey(id),
            )
            .toSet();
        _selectedNodes = valid.length < 2 ? const {} : valid;
      }
      _graphInput = input;
    } else if (!identical(_graphView, view)) {
      _cachedGraph = _cachedGraph.withLayout(
        layout ?? const BoardLayout.empty(),
      );
    }
    _graphView = view;
    DraftEditNotification.check(context);
    final graph = _cachedGraph;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f1): _shortcutHelp,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
            _find(graph),
        if (_armed != null)
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              _select(_selected),
      },
      child: Focus(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, constraints) =>
                  _toolbar(context, graph, _showInspector(constraints.maxWidth)),
            ),
            if (layout == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  '已保留无法识别的布局记录。可查看自动排布，或在画板工具中替换原布局。',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (_armed != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    const Expanded(child: Text('点击接收节点的名称完成连线。Esc 取消。')),
                    TextButton(
                      onPressed: () => _select(_selected),
                      child: const Text('取消连线'),
                    ),
                  ],
                ),
              ),
            const Divider(height: 1),
            Expanded(child: _workspace(graph, layout)),
          ],
        ),
      ),
    );
  }

  Widget _toolbar(BuildContext context, BoardGraph graph, bool open) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    child: Wrap(
      spacing: 7,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          key: const ValueKey('board-toggle-deployment'),
          onPressed: () => afterDiscard(() {
            _showDeployment = !_showDeployment;
            _select(_selected);
          }),
          icon: Icon(_showDeployment ? Icons.hub_outlined : Icons.dns_outlined),
          label: Text(_showDeployment ? '逻辑视图' : '部署视图'),
        ),
        if (!_showDeployment)
          FilledButton.icon(
            key: const ValueKey('board-add-server'),
            onPressed: () =>
                afterDiscard(() => _add(ServiceRuntimeLocation.server, graph)),
            icon: const Icon(Icons.add),
            label: const Text('添加服务器'),
          ),
        if (!_showDeployment)
          OutlinedButton.icon(
            key: const ValueKey('board-add-relation'),
            onPressed: graph.nodes.where((node) => node.canConnect).length < 2
                ? null
                : () => afterDiscard(
                    () => _startLink(
                      source:
                          graph.nodeForTarget(_selected?.id)?.canConnect == true
                          ? graph.nodeForTarget(_selected?.id)?.id
                          : null,
                    ),
                  ),
            icon: const Icon(Icons.add_link),
            label: const Text('添加关系'),
          ),
        IconButton(
          tooltip: '查找架构对象',
          onPressed: () => _find(graph),
          icon: const Icon(Icons.search),
        ),
        if (!_showDeployment && _layout != null)
          PopupMenuButton<Object>(key: const ValueKey('board-display-options'),
            tooltip: '画布显示与关系筛选', icon: const Icon(Icons.filter_alt_outlined),
            onSelected: (action) => afterDiscard(() {
              if (action == 'aggregate') { _updateDisplay(toggleAggregate: true); }
              else if (action == 'clearFocus') { _updateDisplay(changeFocus: true); }
              else { _updateDisplay(filter: action is BoardRelationshipKind ? action : null, changeFilter: true); }
            }),
            itemBuilder: (context) => [
              CheckedPopupMenuItem(value: 'all', checked: graph.display.filter == null, child: const Text('全部关系')),
              for (final kind in BoardRelationshipKind.values)
                CheckedPopupMenuItem(value: kind, checked: graph.display.filter == kind, child: Text(kind.label)),
              const PopupMenuDivider(),
              CheckedPopupMenuItem(value: 'aggregate', checked: graph.display.aggregateKafka, child: const Text('聚合重合的 Kafka 连线')),
              if (graph.display.focus != null) const PopupMenuItem(value: 'clearFocus', child: Text('取消节点聚焦')),
            ],
          ),
        if (!_showDeployment)
          PopupMenuButton<Object>(
            tooltip: '添加组件',
            onSelected: (value) => afterDiscard(() {
              if (value is ArchitectureDependency) {
                _addDependency(value, graph);
              } else if (value == 'kafka') {
                _addKafka(graph);
              } else if (value == 'dataScopes') {
                _editDataScopes(graph);
              } else if (value == 'scopeMigration') {
                _previewScopeMigration();
              } else {
                _bindPostgresql(graph);
              }
            }),
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'kafka',
                child: Text('添加 Kafka 集群'),
              ),
              const PopupMenuItem(value: 'dataScopes', child: Text('管理数据作用域')),
              if (_design.extensions.containsKey(
                ScopeMigrationSpec.extensionKey,
              ))
                const PopupMenuItem(
                  value: 'scopeMigration',
                  child: Text('预览作用域迁移'),
                ),
              const PopupMenuItem(
                value: 'bind',
                child: Text('绑定 PostgreSQL 持久状态'),
              ),
              const PopupMenuDivider(),
              for (final type in ArchitectureDependency.values)
                PopupMenuItem(value: type, child: Text('${type.label} · 规划')),
            ],
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add_box_outlined, size: 17),
                  SizedBox(width: 6),
                  Text('添加组件'),
                ],
              ),
            ),
          ),
        OutlinedButton(
          onPressed: () => _navigate(boardTarget(BoardSection.boundary)),
          child: const Text('运行边界'),
        ),
        if (widget.onCreateRuntimeDraft != null)
          OutlinedButton(
            onPressed: () => afterDiscard(widget.onCreateRuntimeDraft!),
            child: const Text('从规划创建运行草稿'),
          ),
        IconButton(
          tooltip: '撤销画板编辑',
          onPressed: widget.canUndo ? () => afterDiscard(widget.onUndo) : null,
          icon: const Icon(Icons.undo),
        ),
        IconButton(
          tooltip: '重做画板编辑',
          onPressed: widget.canRedo ? () => afterDiscard(widget.onRedo) : null,
          icon: const Icon(Icons.redo),
        ),
        TextButton.icon(
          onPressed: () => _navigate(boardTarget(BoardSection.issues)),
          icon: Icon(widget.readiness.ready ? Icons.rule : Icons.info_outline),
          label: Text(
            widget.readiness.ready
                ? '设计已准入'
                : '设计问题 ${widget.readiness.blockers.length}',
          ),
        ),
        FilledButton.icon(
          key: const ValueKey('board-open-review'),
          onPressed: () => afterDiscard(widget.onReview),
          icon: const Icon(Icons.fact_check_outlined),
          label: Text(widget.returningToReview ? '返回审查' : '审查设计'),
        ),
        IconButton(
          key: const ValueKey('board-toggle-inspector'),
          tooltip: open ? '收起属性栏' : '展开属性栏',
          onPressed: () => setState(() => _inspectorOpen = !open),
          isSelected: open,
          icon: const Icon(Icons.view_sidebar_outlined),
          selectedIcon: const Icon(Icons.view_sidebar),
        ),
        PopupMenuButton<String>(
          tooltip: '画板工具',
          onSelected: (action) => action == 'shortcuts' ? _shortcutHelp() : afterDiscard(
            () => switch (action) {
              'layout' => _autoArrange(graph),
              'fixed' => _toggleFixed(graph),
              'copy' => _copySelection(graph),
              'importSubgraph' => _importSubgraph(graph),
              'deployment' => widget.onOpenForm('deployment'),
              'operations' => _openOperations(),
              'description' => _previewDescription(graph),
              'reference' => _previewReference(graph),
              _ => _add(ServiceRuntimeLocation.local, graph),
            },
          ),
          itemBuilder: (context) => [
            const PopupMenuItem(value: 'local', child: Text('添加本地模块')),
            const PopupMenuItem(
              value: 'deployment',
              child: Text('部署与实例组'),
            ),
            const PopupMenuItem(
              key: ValueKey('board-open-operations'),
              value: 'operations',
              child: Text('操作与消息契约'),
            ),
            const PopupMenuItem(
              value: 'description',
              child: Text('从文字预览架构'),
            ),
            const PopupMenuItem(value: 'reference', child: Text('参考图显式映射')),
            ?_fixedMenuItem(graph),
            if (_layoutSelection(graph).isNotEmpty)
              PopupMenuItem(
                key: const ValueKey('board-copy-subgraph'),
                value: 'copy',
                enabled: _layout != null,
                child: const Text('复制选中子图'),
              ),
            if (widget.loadSubgraphSource != null && !_showDeployment)
              PopupMenuItem(
                key: const ValueKey('board-open-import-subgraph'),
                value: 'importSubgraph',
                enabled: _layout != null,
                child: const Text('从蓝图导入子图'),
              ),
            const PopupMenuItem(
              key: ValueKey('board-auto-arrange'),
              value: 'layout',
              child: Text('自动排布'),
            ),
            const PopupMenuItem(value:'shortcuts',child:Text('快捷键与读图说明   F1')),
          ],
        ),
      ],
    ),
  );

  void _shortcutHelp() {
    showDialog<void>(context: context, builder: (context) => AlertDialog(
      title: const Text('画板快捷键'),
      content: const SingleChildScrollView(child: SizedBox(width:430, child:Text(
        'Ctrl+S　保存草稿（先应用属性修改）\n'
        'Ctrl+F　查找节点、端口或关系，输入完整 ID 后按 Enter 定位\n'
        'F　定位选中对象或选区　　0　适配全图\n'
        '+ / −　放大或缩小画板\n'
        '方向键　移动 1 个画板单位，按住 Shift 移动 10 个单位\n'
        'Ctrl+A　全选节点　　Ctrl+单击　增减选区\n'
        '查找时可批量选中匹配的节点，或加入已有选区。\n'
        '多选后可排成行、列或网格，按 Ctrl+Z 整组撤销。\n'
        '点击选区列表中的节点可单独查看，按 F 回到整组。\n'
        'Shift+F10　打开节点菜单\n'
        'F2　快速编辑选中的服务或可配置组件\n'
        '拖动面板分隔线调整宽度，双击可恢复默认宽度。\n'
        'Ctrl+Z / Ctrl+Y　撤销 / 重做画板修改\n'
        'Delete　删除选中对象\n'
        'Esc　取消连线、框选或选中\n\n'
        '在画板上使用编辑快捷键。输入框中的撤销和删除只处理文字。\n\n'
        '箭头指向接收方，请求的浅色反向箭头表示响应。密集图缩小时只保留选中关系的标签。点击右下角的关系数量可定位具体连线。',
        style:TextStyle(height:1.6),
      ))),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('关闭'))],
    ));
  }

  Widget _workspace(BoardGraph graph, BoardLayout? layout) {
    Widget topology(double inset) => ArchitectureBoardScene(
      graph: graph,
      locateRequest: _locateRequest,
      locateMember: _locateMember,
      rightInset: inset,
      keepEditorFocus: () => hasUncommittedChanges,
      emptyActions: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.tonal(
            key: const ValueKey('board-empty-add-server'),
            onPressed: () =>
                afterDiscard(() => _add(ServiceRuntimeLocation.server, graph)),
            child: const Text('添加第一个服务'),
          ),
          OutlinedButton(
            key: const ValueKey('board-empty-add-local'),
            onPressed: () =>
                afterDiscard(() => _add(ServiceRuntimeLocation.local, graph)),
            child: const Text('添加本地执行模块'),
          ),
        ],
      ),
      selected: _selected,
      selectedNodes: _selectedNodes,
      armedSource: _armed,
      explicitPlacement: _explicitPlacement,
      placedSubgraph: _placedSubgraph,
      layoutEditable: layout != null,
      onSelect: _navigate,
      onSelectNodes: (ids) => _selectNodes(ids, graph),
      onUndo: widget.canUndo ? () => afterDiscard(widget.onUndo) : null,
      onRedo: widget.canRedo ? () => afterDiscard(widget.onRedo) : null,
      onDelete: _deleteShortcut(graph),
      onToggleExpanded: layout == null
          ? null
          : (id) => _toggleExpanded(layout, id),
      onMove: (positions) => _moveNodes(graph, layout!, positions),
      onConnect: (source, target) =>
          afterDiscard(() => _connect(source, target, graph)),
      onDropPortTarget: (source, at) =>
          afterDiscard(() => _createPortTarget(source, at, graph)),
      onOpenInsertMenu: (global, at) => _insertAt(global, at, graph),
      onOpenNodeMenu: _openNodeMenu,
      onQuickEdit: _quickEdit,
      onNodeIssues: _nodeIssues,
      onOpenEdgeMenu: (edge, global, overlapping) =>
          _edgeMenu(edge, global, graph, overlapping),
      onSelectOverlapping: (ids) => _find(graph, overlapping: ids),
      onBrowseKind: (edges) => _find(graph, overlapping: edges, heading: edges.first.kind.label),
      onArm: (source) => afterDiscard(
        () => setState(() {
          _armed = source;
          _pending = null;
          _selectedNodes = const {};
        }),
      ),
    );
    Widget scene(double inset) => Stack(
      fit: StackFit.expand,
      children: [
        Visibility(
          visible: !_showDeployment,
          maintainState: true,
          child: topology(inset),
        ),
        if (_showDeployment)
          ArchitectureBoardDeployment(
            projection: BoardDeploymentProjection(_design.architecture),
            selected: _selected,
            onSelect: _navigate,
          ),
      ],
    );
    final inspector = _selectedNodes.isNotEmpty
        ? _layoutInspector(graph, layout)
        : ArchitectureBoardInspector(
            blueprint: _design,
            graph: graph,
            selection: _selected,
            serviceAssembly: widget.serviceAssembly,
            pendingLink: _pending,
            relationshipEditor: _relationshipEditor,
            cacheEditor: _cacheEditor,
            readiness: widget.readiness,
            onChanged: (next) => _applyDesign(next, graph),
            onEditPort: _editPort,
            onSelect: _navigate,
            onIssue: _openIssue,
            onOpenForm: (step) => afterDiscard(() => widget.onOpenForm(step)),
            onCancelLink: () => _select(null),
            onNewOutgoing: (source) =>
                afterDiscard(() => _startLink(source: source)),
            onSaveLink: (next) => _saveLink(next, graph),
            onRemoveService: (role) => _remove(role, graph, link: false),
            onRemoveLink: (link) =>
                afterDiscard(() => _remove(link, graph, link: true)),
            onRemoveDependency: (object) => _remove(object, graph, link: false),
            onQuickEdit: _quickEdit,
            onRelated: _related,
            onIssues: _nodeIssues,
            onLocate: () => setState(() => _requestLocation()),
          );
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 920;
        final open = _showInspector(constraints.maxWidth);
        final maxPanel = (constraints.maxWidth - (wide ? 492 : 172)).clamp(
          300.0,
          580.0,
        );
        final panel = _inspectorWidth.clamp(300.0, maxPanel);
        final relation = _showDeployment
            ? graph.relationships[_selected?.id]
            : null;
        final menuNode = graph.nodeForTarget(_contextId);
        return MenuAnchor(
          key: _menuAnchor,
          controller: _menu,
          onClose: () => _contextId = null,
          menuChildren: menuNode == null
              ? const []
              : boardNodeMenu(
                  node: menuNode,
                  graph: graph,
                  editable: layout != null,
                  selection: _selectedNodes,
                  invoke: (action) =>
                      _runNodeAction(menuNode, action, graph, layout),
                ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                right: wide && open ? panel + 1 : 0,
                child: scene(!wide && open ? panel : 0),
              ),
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: panel,
                child: Visibility(
                  visible: open,
                  maintainState: true,
                  child: Material(
                    elevation: wide ? 0 : 8,
                    child: Column(
                      children: [
                        if (relation != null)
                          TextButton.icon(
                            onPressed: () =>
                                setState(() => _showDeployment = false),
                            icon: const Icon(Icons.hub_outlined),
                            label: Text('回到逻辑图 · ${relation.direction}'),
                          ),
                        Expanded(child: inspector),
                      ],
                    ),
                  ),
                ),
              ),
              if (open)
                Positioned(
                  right: panel - 6,
                  top: 0,
                  bottom: 0,
                  child: WorkbenchPanelDivider(
                    key: const ValueKey('board-resize-inspector'),
                    label: '属性栏',
                    width: panel,
                    onReset: () => setState(() => _inspectorWidth = 350),
                    onResize: (value) => setState(
                      () => _inspectorWidth = value.clamp(300.0, maxPanel),
                    ),
                  ),
                )
              else
                Positioned(
                  top: 16,
                  right: 0,
                  child: WorkbenchPanelTab(
                    key: const ValueKey('board-reopen-inspector'),
                    label: '属性',
                    pending: hasUncommittedChanges || _pending != null,
                    onPressed: _revealInspector,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  void _moveNodes(
    BoardGraph graph,
    BoardLayout layout,
    Map<String, Offset> positions,
  ) {
    if (positions.entries.every(
      (entry) => graph.positions[entry.key] == entry.value,
    )) {
      return;
    }
    widget.onChanged((
      blueprint: _design,
      view: layout
          .withPositions({...graph.positions, ...positions})
          .write(widget.snapshot.view),
    ));
  }

  Widget _layoutInspector(BoardGraph graph, BoardLayout? layout) =>
      BoardSelectionInspector(
        graph: graph,
        selected: _selectedNodes,
        onFind: () => _find(graph),
        onLocate: (id) => setState(() => _requestLocation(id)),
        onSelect: (ids) => _selectNodes(ids, graph),
        onCopy: layout == null ? null : () => _copySelection(graph),
        onToggleFixed: layout == null ? null : () => _toggleFixed(graph),
        onArrange: layout == null
            ? null
            : (action) => _arrange(graph, layout, action),
      );

  void _arrange(BoardGraph graph, BoardLayout layout, BoardArrangement action) {
    final positions = arrangeBoardSelection(graph, _selectedNodes, action);
    if (positions == null) {
      _report('画板上没有足够的空间。请减少选中的节点或换一种排列方式。');
      return;
    }
    if (action.packs) setState(() => _requestLocation());
    _moveNodes(graph, layout, positions);
  }
}
