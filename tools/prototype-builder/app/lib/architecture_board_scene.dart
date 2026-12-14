import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_board_minimap.dart';
import 'architecture_board_model.dart';
import 'architecture_board_snap.dart';

/// 画板视口负责坐标换算、移动手势和拉线命中，提交时才改变设计历史。
class ArchitectureBoardScene extends StatefulWidget {
  final BoardGraph graph;
  final BoardTarget? selected;
  final Set<String> selectedNodes;
  final String? armedSource;
  final String? explicitPlacement;
  final Set<String> placedSubgraph;
  final bool layoutEditable;
  final ValueChanged<BoardTarget?> onSelect;
  final ValueChanged<Set<String>> onSelectNodes;
  final VoidCallback? onUndo;
  final VoidCallback? onRedo;
  final VoidCallback? onDelete;
  final ValueChanged<String>? onToggleExpanded;
  final ValueChanged<Map<String, Offset>> onMove;
  final void Function(String, String) onConnect;
  final void Function(String sourcePort, Offset scene)? onDropPortTarget;
  final ValueChanged<String> onArm;
  final void Function(Offset global, Offset scene) onOpenInsertMenu;
  final void Function(String node, Offset global)? onOpenNodeMenu;
  final void Function(
    BoardEdge edge,
    Offset global,
    List<BoardEdge> overlapping,
  )
  onOpenEdgeMenu;
  final ValueChanged<List<BoardEdge>>? onSelectOverlapping;
  final Widget? emptyActions;
  final bool Function()? keepEditorFocus;

  const ArchitectureBoardScene({
    super.key,
    required this.graph,
    required this.selected,
    required this.selectedNodes,
    required this.armedSource,
    this.explicitPlacement,
    this.placedSubgraph = const {},
    required this.layoutEditable,
    required this.onSelect,
    required this.onSelectNodes,
    this.onUndo,
    this.onRedo,
    this.onDelete,
    this.onToggleExpanded,
    required this.onMove,
    required this.onConnect,
    this.onDropPortTarget,
    required this.onArm,
    required this.onOpenInsertMenu,
    this.onOpenNodeMenu,
    required this.onOpenEdgeMenu,
    this.onSelectOverlapping,
    this.emptyActions,
    this.keepEditorFocus,
  });

  @override
  State<ArchitectureBoardScene> createState() => _ArchitectureBoardSceneState();
}

typedef _NodeVisual = ({
  BoardNode node,
  Rect rect,
  bool expanded,
  bool fixed,
  bool selected,
  String? selectedChild,
  String? wireSource,
  bool armed,
  bool canExpand,
  bool layoutEditable,
  BoardCardSize size,
});

class _ArchitectureBoardSceneState extends State<ArchitectureBoardScene> {
  static const _minScale = 0.025;
  static const _maxScale = 2.5;
  static const _edgeClipThreshold = 256;
  static const _minEdgeClipScale = 0.42;
  // 视图原点偏移，允许在旧蓝图原点的左侧和上方继续编辑。
  static const _canvasOrigin = Offset(
    BoardLayout.coordinateLimit,
    BoardLayout.coordinateLimit,
  );
  final _transform = TransformationController();
  final _edgePaintClip = ValueNotifier<Rect?>(null);
  ({Size size, double dpr})? _edgeViewport;
  final _keyboard = FocusNode(debugLabel: 'architecture canvas');
  final _viewportKey = GlobalKey();
  ({int pointer, Offset globalPosition})? _mouseDown;
  ({Map<String, Offset> from, Map<String, Offset> at})? _moving;
  Offset? _dragOrigin;
  bool _snapEnabled = false;
  BoardDragSnap? _snap;
  List<Rect> _snapGuides = const [];
  bool _boxSelection = false;
  bool _showMinimap = false;
  Offset? _boxOrigin;
  Rect? _box;
  ({String source, Offset point})? _wire;
  bool _ignoreWireUntilRelease = false;
  final _childOffsets = <String, double>{};
  final _nodeViews = <String, ({_NodeVisual visual, Widget view})>{};
  final _edgeViews =
      <String, ({_Stroke stroke, Rect bounds, bool selected, Widget view})>{};
  late var _baseRects = _sceneRects();
  late var _baseStrokes = _buildStrokes();

  String? _relation(ArchitectureBoardScene scene) =>
      scene.selected?.section == BoardSection.link ? scene.selected?.id : null;

  List<_Stroke> _buildStrokes() =>
      _strokes(widget.graph, _baseRects, _childOffsets, relation: _relation(widget));

  @override
  void initState() {
    super.initState();
    _transform.addListener(_updateEdgePaintClip);
    _afterLayout(_fit);
  }

  @override
  void didUpdateWidget(covariant ArchitectureBoardScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldRelation = _relation(oldWidget);
    final relation = _relation(widget);
    final changedExpansion = oldRelation != relation &&
        (oldWidget.graph.isAggregated(oldRelation) || widget.graph.isAggregated(relation));
    if (!identical(widget.graph, oldWidget.graph)) {
      _moving = null;
      _dragOrigin = null;
      _snap = null;
      _snapGuides = const [];
      final previousRects = _baseRects;
      _baseRects = _sceneRects();
      _childOffsets.removeWhere((id, _) => !widget.graph.isExpanded(id));
      if (!changedExpansion && identical(widget.graph.displayEdges, oldWidget.graph.displayEdges) &&
          identical(widget.graph.nodes, oldWidget.graph.nodes)) {
        _refreshStrokeGeometry(previousRects);
      } else {
        _baseStrokes = _buildStrokes();
        _edgeViews.clear();
      }
      if (!identical(widget.graph.nodes, oldWidget.graph.nodes)) {
        _nodeViews.clear();
      }
    } else if (changedExpansion) {
      _baseStrokes = _buildStrokes();
      _edgeViews.clear();
    }
    final newlyExpanded = widget.graph.expandedServices
        .difference(oldWidget.graph.expandedServices)
        .firstOrNull;
    final selected = widget.selected;
    if (widget.graph.nodes.length > oldWidget.graph.nodes.length) {
      final subgraph = widget.placedSubgraph;
      final addedSubgraph = subgraph.any(
        (id) => widget.graph.positions.containsKey(id) &&
            !oldWidget.graph.positions.containsKey(id),
      );
      _afterLayout(
        widget.explicitPlacement == null && widget.graph.nodes.length <= 4
            ? _fit
            : addedSubgraph
                ? () => _revealSubgraph(subgraph)
                : _reveal,
      );
    } else if (widget.graph.nodes.length < oldWidget.graph.nodes.length &&
        widget.selectedNodes.isEmpty &&
        (oldWidget.selectedNodes.isNotEmpty ||
            oldWidget.placedSubgraph.any(
              (id) => oldWidget.graph.positions.containsKey(id) &&
                  !widget.graph.positions.containsKey(id),
            ) ||
            (oldWidget.explicitPlacement != null &&
                !widget.graph.positions.containsKey(oldWidget.explicitPlacement)))) {
      _afterLayout(_fit);
    } else if (newlyExpanded != null) {
      _afterLayout(() => _revealContainer(newlyExpanded));
    } else if (selected != oldWidget.selected && selected != null) {
      _afterLayout(_reveal);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _edgeViews.clear();
  }

  void _afterLayout(VoidCallback action) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) action();
      });

  @override
  void dispose() {
    _keyboard.dispose();
    _transform.dispose();
    _edgePaintClip.dispose();
    super.dispose();
  }

  Map<String, Rect> _sceneRects() => {
    for (final entry in widget.graph.positions.entries)
      entry.key: (entry.value + _canvasOrigin) & widget.graph.sizeOf(entry.key),
  };

  Map<String, Rect> get _rects {
    final move = _moving;
    return move == null
        ? _baseRects
        : {
            ..._baseRects,
            for (final entry in move.at.entries)
              entry.key:
                  (entry.value + _canvasOrigin) &
                  widget.graph.sizeOf(entry.key),
          };
  }

  void _refreshStrokeGeometry(Map<String, Rect> previousRects) {
    final updated = <_Stroke>[];
    for (final stroke in _baseStrokes) {
      final edge = stroke.edge;
      final source = _baseRects[edge.source]!;
      final target = _baseRects[edge.target]!;
      if (source == previousRects[edge.source] &&
          target == previousRects[edge.target]) {
        stroke.labelBounds = stroke.defaultLabelBounds;
        updated.add(stroke);
      } else {
        updated.add(
          _drawStroke(
            edge,
            source,
            target,
            stroke.lane,
            widget.graph,
            _childOffsets,
          ),
        );
      }
    }
    // 标签碰撞仍按同一顺序全量求解。几何不变的路径和虚线段可复用。
    _placeStrokeLabels(updated, _baseRects.values);
    _baseStrokes = updated;
  }

  Rect? _bounds(Iterable<Rect> rects) {
    Rect? bounds;
    for (final rect in rects) {
      bounds = bounds?.expandToInclude(rect) ?? rect;
    }
    return bounds;
  }

  RenderBox get _viewport =>
      _viewportKey.currentContext!.findRenderObject()! as RenderBox;
  Offset _point(Offset global) =>
      _transform.toScene(_viewport.globalToLocal(global));

  Size? _lastViewportSize;
  bool _followViewport = true;

  void _center(Offset point, double scale, {double offsetY = 0}) {
    final origin =
        _viewport.size.center(Offset.zero) + Offset(0, offsetY) - point * scale;
    _transform.value = Matrix4.identity()
      ..setEntry(0, 0, scale)
      ..setEntry(1, 1, scale)
      ..setEntry(2, 2, scale)
      ..setTranslationRaw(origin.dx, origin.dy, 0);
  }

  void _rememberMouse(PointerDownEvent event) {
    if (event.kind == PointerDeviceKind.mouse &&
        event.buttons == kPrimaryMouseButton) {
      _mouseDown = (pointer: event.pointer, globalPosition: event.position);
    }
  }

  void _releaseMouse(PointerEvent event) {
    if (_mouseDown?.pointer == event.pointer) _mouseDown = null;
  }

  void _startPan(ScaleStartDetails details) {
    _followViewport = false;
    final down = _mouseDown;
    if (down == null || details.pointerCount != 1) return;
    // 视口赢得手势后补上跨越识别阈值的位移。拖动节点或拉线时不会进入这里。
    final delta =
        _viewport.globalToLocal(details.focalPoint) -
        _viewport.globalToLocal(down.globalPosition);
    final translation = _transform.value.getTranslation();
    _transform.value = _transform.value.clone()
      ..setTranslationRaw(
        translation.x + delta.dx,
        translation.y + delta.dy,
        translation.z,
      );
  }

  void _fit() {
    _followViewport = true;
    final nodes = _bounds(_rects.values);
    if (nodes == null) {
      _center(_canvasOrigin + _viewport.size.center(Offset.zero), 1);
      return;
    }
    var bounds = nodes;
    for (final stroke in _baseStrokes) {
      bounds = bounds
          .expandToInclude(stroke.bounds)
          .expandToInclude(stroke.labelBounds);
    }
    _fitBounds(bounds);
  }

  void _fitBounds(Rect bounds) {
    final available = _viewport.size;
    final scale = math
        .min(
          (available.width - 64) / math.max(1, bounds.width),
          (available.height - 80) / math.max(1, bounds.height),
        )
        .clamp(_minScale, 1.0);
    _center(bounds.center, scale, offsetY: -16);
  }

  void _revealSubgraph(Set<String> ids) {
    final rects = _rects;
    final nodes = _bounds(ids.map((id) => rects[id]).whereType<Rect>());
    if (nodes == null) return;
    var bounds = nodes;
    for (final stroke in _baseStrokes) {
      if (ids.contains(stroke.edge.source) && ids.contains(stroke.edge.target)) {
        bounds = bounds.expandToInclude(stroke.bounds)
            .expandToInclude(stroke.labelBounds);
      }
    }
    _fitBounds(bounds);
  }

  void _reveal() {
    final id = widget.selected?.id;
    final rects = _rects;
    if (widget.selectedNodes.length > 1) {
      final bounds = _bounds(
        widget.selectedNodes.map((id) => rects[id]).whereType<Rect>(),
      );
      if (bounds != null) _fitBounds(bounds);
      return;
    }
    final rect = rects[widget.graph.nodeForTarget(id)?.id];
    if (rect == null) {
      final strokes = _baseStrokes.where((stroke) => stroke.edge.id == id);
      final view = Offset.zero & _viewport.size;
      if (strokes.isNotEmpty &&
          !strokes.any(
            (stroke) => view.contains(
              MatrixUtils.transformPoint(_transform.value, stroke.label),
            ),
          )) {
        final related = <String>{
          for (final stroke in strokes) ...[
            stroke.edge.source,
            stroke.edge.target,
          ],
        };
        var bounds = _bounds(related.map((node) => rects[node]!))!;
        for (final stroke in strokes) {
          bounds = bounds.expandToInclude(stroke.labelBounds);
        }
        _fitBounds(bounds);
      }
      return;
    }
    final scene = rect.center;
    final scaled = MatrixUtils.transformPoint(_transform.value, scene);
    if (!(Offset.zero & _viewport.size).deflate(56).contains(scaled)) {
      _center(scene, _transform.value.getMaxScaleOnAxis());
    }
  }

  void _revealContainer(String id) {
    final rect = _rects[id];
    if (rect == null) return;
    final visible = (Offset.zero & _viewport.size).deflate(16);
    final box = MatrixUtils.transformRect(_transform.value, rect);
    if (visible.contains(box.topLeft) && visible.contains(box.bottomRight)) {
      return;
    }
    if (box.width > visible.width || box.height > visible.height) {
      _fitBounds(rect);
    } else {
      _center(rect.center, _transform.value.getMaxScaleOnAxis());
    }
  }

  void _zoom(double ratio) {
    _followViewport = false;
    final scale = (_transform.value.getMaxScaleOnAxis() * ratio).clamp(
      _minScale,
      _maxScale,
    );
    _center(_transform.toScene(_viewport.size.center(Offset.zero)), scale);
  }

  void _selectNode(BoardNode node) {
    if (widget.graph.ports.containsKey(widget.armedSource)) {
      _explainWire('请在目标卡片中选择兼容的提供端口。');
      return;
    }
    final source = widget.graph.nodeForTarget(widget.armedSource);
    if (source != null) {
      if (source.canWireTo(node)) {
        widget.onConnect(source.id, node.id);
      } else {
        _explainWire('此节点与当前连接点不兼容，请选择可用的接收节点。');
      }
    } else if (HardwareKeyboard.instance.isControlPressed && node.unique) {
      final selection = widget.selected;
      final selected = <String>{
        ...widget.selectedNodes,
        if (selection != null &&
            (selection.section == BoardSection.service ||
                selection.section == BoardSection.dependency) &&
            widget.graph.nodeForTarget(selection.id)?.unique == true)
          selection.id!,
      };
      if (!selected.add(node.id)) selected.remove(node.id);
      widget.onSelectNodes(selected);
    } else {
      widget.onSelect(
        boardTarget(
          node.dependency ? BoardSection.dependency : BoardSection.service,
          node.id,
        ),
      );
    }
  }

  void _selectChild(BoardChild child) {
    final source = widget.armedSource;
    if (source != null &&
        widget.graph.ports.containsKey(source) &&
        child.section == BoardSection.port) {
      _connectPorts(source, child.id);
    } else {
      widget.onSelect(boardTarget(child.section, child.id));
    }
  }

  void _connectPorts(String source, String target) {
    final rejection = widget.graph.portLinkRejection(source, target);
    if (rejection == null) {
      widget.onConnect(source, target);
    } else {
      _explainWire(rejection);
    }
  }

  void _explainWire(String message) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _childOffsetChanged(String id, double offset) {
    if ((_childOffsets[id] ?? 0) == offset) return;
    _afterLayout(() {
      if (!widget.graph.isExpanded(id) || (_childOffsets[id] ?? 0) == offset) {
        return;
      }
      setState(() {
        _childOffsets[id] = offset;
        _baseStrokes = _buildStrokes();
      });
    });
  }

  void _startMove(BoardNode node, DragStartDetails details) {
    if (!widget.layoutEditable) return;
    final ids = widget.selectedNodes.contains(node.id)
        ? widget.selectedNodes
        : {node.id};
    final from = {for (final id in ids) id: widget.graph.positions[id]!};
    _dragOrigin = _point(details.globalPosition);
    _snap = _snapEnabled
        ? BoardDragSnap(_bounds(ids.map((id) => _baseRects[id]!))!, [
            for (final entry in _baseRects.entries)
              if (!ids.contains(entry.key)) entry.value,
          ])
        : null;
    setState(() => _moving = (from: from, at: from));
  }

  void _updateMove(DragUpdateDetails details) {
    final move = _moving;
    if (move == null) return;
    final requested = _point(details.globalPosition) - _dragOrigin!;
    final positions = move.from.values;
    const limit = BoardLayout.coordinateLimit;
    // 所选节点共用同一位移，触及边界也保持彼此间距。
    final minDelta = Offset(
      -limit - positions.map((point) => point.dx).reduce(math.min),
      -limit - positions.map((point) => point.dy).reduce(math.min),
    );
    final maxDelta = Offset(
      limit - positions.map((point) => point.dx).reduce(math.max),
      limit - positions.map((point) => point.dy).reduce(math.max),
    );
    final clamped = Offset(
      requested.dx.clamp(minDelta.dx, maxDelta.dx),
      requested.dy.clamp(minDelta.dy, maxDelta.dy),
    );
    final snap = _snap?.resolve(
      clamped,
      minDelta: minDelta,
      maxDelta: maxDelta,
      scale: _transform.value.getMaxScaleOnAxis(),
    );
    final delta = snap?.delta ?? clamped;
    setState(() {
      _snapGuides = snap?.guides ?? const [];
      _moving = (
        from: move.from,
        at: {
          for (final entry in move.from.entries) entry.key: entry.value + delta,
        },
      );
    });
  }

  void _finishMove({bool cancelled = false}) {
    final move = _moving;
    if (move == null) return;
    setState(() {
      _moving = null;
      _dragOrigin = null;
      _snap = null;
      _snapGuides = const [];
    });
    if (!cancelled) widget.onMove(move.at);
  }

  void _updateWire(String source, Offset position) {
    if (_ignoreWireUntilRelease) return;
    setState(() => _wire = (source: source, point: _point(position)));
  }

  void _abortWire() {
    _ignoreWireUntilRelease = false;
    if (_wire != null) setState(() => _wire = null);
  }

  void _finishWire() {
    _ignoreWireUntilRelease = false;
    final wire = _wire;
    if (wire == null) return;
    setState(() => _wire = null);
    final source = widget.graph.nodeForTarget(wire.source);
    if (source == null) return;
    final rects = _rects;
    if (widget.graph.ports.containsKey(wire.source)) {
      for (final id in widget.graph.ports.keys) {
        final node = widget.graph.nodeForTarget(id);
        final rect = rects[node?.id];
        if (node == null ||
            rect == null ||
            wire.point.dx < rect.left - 12 ||
            wire.point.dx > rect.right + 12) {
          continue;
        }
        final y = _visiblePortY(widget.graph, rect, id, _childOffsets);
        final panelBottom = rect.bottom - BoardNode.portFooterHeight;
        if (y != null &&
            wire.point.dy < panelBottom &&
            wire.point.dy >= panelBottom - node.childPanelHeight &&
            (wire.point.dy - y).abs() <= BoardNode.childHeight / 2) {
          _connectPorts(wire.source, id);
          return;
        }
      }
      final local = MatrixUtils.transformPoint(_transform.value, wire.point);
      if (widget.layoutEditable &&
          (Offset.zero & _viewport.size).contains(local) &&
          !rects.values.any((rect) => rect.contains(wire.point)) &&
          _hitRelationships(_baseStrokes, wire.point, labels: true).isEmpty) {
        widget.onDropPortTarget?.call(wire.source, wire.point - _canvasOrigin);
      } else if (rects.values.any((rect) => rect.contains(wire.point))) {
        _explainWire('请将连线拖到目标卡片中的兼容提供端口。');
      }
      return;
    }
    for (final node in widget.graph.nodes.reversed) {
      final rect = rects[node.id]!;
      if (rect.inflate(12).contains(wire.point)) {
        if (source.canWireTo(node)) {
          widget.onConnect(wire.source, node.id);
        } else {
          _explainWire('此节点与当前连接点不兼容，请选择可用的接收节点。');
        }
        return;
      }
    }
  }

  void _cancelBox() => setState(() {
    _boxSelection = false;
    _boxOrigin = null;
    _box = null;
  });

  void _finishBox() {
    final box = _box;
    _cancelBox();
    if (box == null) return;
    final selected = Rect.fromPoints(
      _transform.toScene(box.topLeft),
      _transform.toScene(box.bottomRight),
    );
    widget.onSelectNodes({
      for (final node in widget.graph.nodes)
        if (node.unique && selected.overlaps(_baseRects[node.id]!)) node.id,
    });
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.keyZ, control: true):
          ?widget.onUndo,
      if (widget.onRedo case final redo?) ...{
        const SingleActivator(LogicalKeyboardKey.keyY, control: true): redo,
        const SingleActivator(
          LogicalKeyboardKey.keyZ,
          control: true,
          shift: true,
        ): redo,
      },
      const SingleActivator(LogicalKeyboardKey.delete, includeRepeats: false):
          ?widget.onDelete,
      if (widget.onOpenNodeMenu != null) ...{
        const SingleActivator(LogicalKeyboardKey.contextMenu): _openKeyboardNodeMenu,
        const SingleActivator(LogicalKeyboardKey.f10, shift: true): _openKeyboardNodeMenu,
      },
      if (_moving != null ||
          _boxSelection ||
          _wire != null ||
          widget.armedSource != null ||
          widget.selected != null ||
          widget.selectedNodes.isNotEmpty)
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_moving != null) {
            _finishMove(cancelled: true);
          } else if (_boxSelection) {
            _cancelBox();
          } else {
            if (_wire != null) {
              _ignoreWireUntilRelease = true;
              setState(() => _wire = null);
            }
            widget.onSelect(null);
          }
        },
    },
    child: Focus(
      focusNode: _keyboard,
      child: Listener(
        onPointerDown: (_) {
          if (widget.keepEditorFocus?.call() != true) _keyboard.requestFocus();
        },
        child: LayoutBuilder(builder: _layoutEdgeViewport),
      ),
    ),
  );

  void _openKeyboardNodeMenu() {
    final node = widget.graph.nodeForTarget(widget.selected?.id) ??
        widget.graph.nodeForTarget(widget.selectedNodes.firstOrNull);
    final rect = _baseRects[node?.id];
    if (node == null || rect == null || _viewportKey.currentContext == null) return;
    final point = MatrixUtils.transformPoint(_transform.value, rect.center);
    final size = _viewport.size;
    widget.onOpenNodeMenu?.call(node.id, _viewport.localToGlobal(Offset(
        point.dx.clamp(0, size.width), point.dy.clamp(0, size.height))));
  }

  Widget _layoutEdgeViewport(BuildContext context, BoxConstraints constraints) {
    final size = constraints.biggest;
    if (_lastViewportSize != null &&
        size != _lastViewportSize &&
        _followViewport) {
      _afterLayout(() {
        if (_followViewport && _moving == null && _wire == null) _fit();
      });
    }
    _lastViewportSize = size;
    if (_baseStrokes.length < _edgeClipThreshold) {
      return _viewportScene(context);
    }
    _edgeViewport = (size: size, dpr: MediaQuery.devicePixelRatioOf(context));
    _updateEdgePaintClip();
    return _viewportScene(context);
  }

  void _updateEdgePaintClip() {
    final viewport = _edgeViewport;
    if (viewport == null || _baseStrokes.length < _edgeClipThreshold) return;
    final scale = _transform.value.getMaxScaleOnAxis();
    if (scale < _minEdgeClipScale || viewport.size.isEmpty) {
      _edgePaintClip.value = null;
      return;
    }
    final visible = MatrixUtils.transformRect(
      Matrix4.inverted(_transform.value),
      Offset.zero & viewport.size,
    ).inflate(2 / scale);
    final pixelsPerUnit = scale * viewport.dpr;
    final width = visible.width * pixelsPerUnit;
    final height = visible.height * pixelsPerUnit;
    // 超大视口仍完整显示，额外绘制面积随可见区受限。
    final budget = math.max(2700000.0, width * height * 1.05);
    final previous = _edgePaintClip.value;
    if (previous != null &&
        previous.left <= visible.left &&
        previous.top <= visible.top &&
        previous.right >= visible.right &&
        previous.bottom >= visible.bottom &&
        previous.width * previous.height * pixelsPerUnit * pixelsPerUnit <=
            budget * 1.005) {
      return;
    }
    _edgePaintClip.value = _edgeClipWithOverlap(
      visible,
      pixelsPerUnit,
      width,
      height,
      budget,
    );
  }

  Rect _edgeClipWithOverlap(
    Rect visible,
    double pixelsPerUnit,
    double width,
    double height,
    double budget,
  ) {
    // 在预算内保留双轴平移余量，跨出旧范围时才重录连线。
    final landscape = width >= height;
    final major = landscape ? width : height;
    final minor = landscape ? height : width;
    final desiredMajor = math.min(360.0, major * 0.46);
    final desiredMinor = math.min(280.0, minor * 0.32);
    final majorMargin = ((budget / (minor + 2 * desiredMinor) - major) / 2)
        .clamp(0.0, desiredMajor);
    final minorMargin = ((budget / (major + 2 * majorMargin) - minor) / 2)
        .clamp(0.0, desiredMinor);
    return Rect.fromCenter(
      center: visible.center,
      width:
          visible.width +
          2 * (landscape ? majorMargin : minorMargin) / pixelsPerUnit,
      height:
          visible.height +
          2 * (landscape ? minorMargin : majorMargin) / pixelsPerUnit,
    );
  }

  Widget _viewportScene(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final rects = _rects;
    final bounds = _bounds(rects.values);
    final strokes = _previewStrokes(rects);
    final wire = _wire;
    final wirePort = wire == null ? null : _wireStart(rects, wire.source);
    return Stack(
      key: _viewportKey,
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: colors.surfaceContainerLowest,
          child: CustomPaint(painter: _GridPainter(colors.outlineVariant)),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onSecondaryTapUp: (details) {
            final point = _point(details.globalPosition);
            final node = rects.entries.where((entry) => entry.value.contains(point)).lastOrNull;
            if (node != null) {
              widget.onOpenNodeMenu?.call(node.key, details.globalPosition);
              return;
            }
            final hits = _hitRelationships(strokes, point, labels: true);
            final edge = hits.values.firstOrNull;
            if (edge != null) {
              if (edge.members.isNotEmpty) {
                _selectRelationship(hits);
                return;
              }
              widget.onOpenEdgeMenu(
                edge,
                details.globalPosition,
                _realEdges(hits.values).values.toList(),
              );
              return;
            }
            widget.onOpenInsertMenu(
              details.globalPosition,
              point - _canvasOrigin,
            );
          },
          child: Listener(
            onPointerDown: _rememberMouse,
            onPointerUp: _releaseMouse,
            onPointerCancel: _releaseMouse,
            child: InteractiveViewer(
              transformationController: _transform,
              onInteractionStart: _startPan,
              constrained: false,
              minScale: _minScale,
              maxScale: _maxScale,
              boundaryMargin: const EdgeInsets.all(double.infinity),
              child: SizedBox(
                width: math.max(
                  _canvasOrigin.dx + 3200,
                  (bounds?.right ?? 0) + 900,
                ),
                height: math.max(
                  _canvasOrigin.dy + 2500,
                  (bounds?.bottom ?? 0) + 900,
                ),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (details) => _selectRelationship(
                          _hitRelationships(strokes, details.localPosition),
                        ),
                        child: _edgeLayer(
                          strokes,
                          colors,
                          wire == null || wirePort == null
                              ? null
                              : (wirePort, wire.point),
                        ),
                      ),
                    ),
                    ..._sceneChunks('labels', [
                      for (final stroke in strokes) _edgeLabel(stroke),
                    ]),
                    ..._sceneChunks('nodes', [
                      for (final node in widget.graph.nodes)
                        _node(node, rects[node.id]!),
                    ]),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (rects.isEmpty)
          Align(
            alignment: const Alignment(0, 0.65),
            child:
                widget.emptyActions ??
                const IgnorePointer(child: Text('添加服务器，或右键空白处在当前位置插入节点。')),
          ),
        if (strokes.isNotEmpty)
          Positioned(left: 12, bottom: 10, child: IgnorePointer(child: _relationshipLegend(context))),
        if (_boxSelection) ...[
          Positioned.fill(
            child: MouseRegion(
              cursor: SystemMouseCursors.precise,
              child: GestureDetector(
                key: const ValueKey('board-selection-surface'),
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down,
                onPanStart: (details) => _boxOrigin = details.localPosition,
                onPanUpdate: (details) {
                  final origin = _boxOrigin;
                  if (origin == null) return;
                  setState(
                    () => _box = Rect.fromPoints(origin, details.localPosition),
                  );
                },
                onPanEnd: (_) => _finishBox(),
                onPanCancel: _cancelBox,
                onTap: _cancelBox,
              ),
            ),
          ),
          if (_box case final box?)
            Positioned.fromRect(
              rect: box,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: 0.13),
                    border: Border.all(color: colors.primary),
                  ),
                ),
              ),
            ),
        ],
        if (_snapGuides.isNotEmpty)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                key: const ValueKey('board-snap-guides'),
                painter: BoardDragSnapPainter(
                  _snapGuides,
                  _transform,
                  colors.primary,
                ),
              ),
            ),
          ),
        if (_showMinimap &&
            bounds != null &&
            !_boxSelection &&
            widget.armedSource == null &&
            wire == null)
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final viewport = constraints.biggest;
                if (viewport.width < 64 || viewport.height < 64) {
                  return const SizedBox.shrink();
                }
                return Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: ArchitectureBoardMinimap(
                      bounds: bounds,
                      nodes: rects,
                      selectedNode: widget.graph
                          .nodeForTarget(widget.selected?.id)
                          ?.id,
                      viewport: viewport,
                      transform: _transform,
                      onCenter: (point) {
                        _followViewport = false;
                        _center(point, _transform.value.getMaxScaleOnAxis());
                      },
                    ),
                  ),
                );
              },
            ),
          ),
        Positioned(
          left: 12,
          bottom: 12,
          child: Material(
            elevation: 1,
            borderRadius: BorderRadius.circular(8),
            child: Row(
              children: [
                IconButton(
                  key: const ValueKey('board-box-selection'),
                  tooltip: _boxSelection ? '取消框选' : '框选节点',
                  isSelected: _boxSelection,
                  onPressed: rects.isEmpty || widget.armedSource != null
                      ? null
                      : _boxSelection
                      ? _cancelBox
                      : () => setState(() => _boxSelection = true),
                  icon: const Icon(Icons.select_all),
                ),
                IconButton(
                  tooltip: '缩小画板',
                  onPressed: () => _zoom(0.8),
                  icon: const Icon(Icons.remove),
                ),
                IconButton(
                  tooltip: '放大画板',
                  onPressed: () => _zoom(1.25),
                  icon: const Icon(Icons.add),
                ),
                IconButton(
                  tooltip: '适配画板视图',
                  onPressed: _fit,
                  icon: const Icon(Icons.fit_screen_outlined),
                ),
                IconButton(
                  key: const ValueKey('board-toggle-minimap'),
                  tooltip: _showMinimap ? '关闭小地图' : '打开小地图',
                  isSelected: _showMinimap,
                  onPressed: bounds == null
                      ? null
                      : () => setState(() => _showMinimap = !_showMinimap),
                  icon: const Icon(Icons.map_outlined),
                ),
                IconButton(
                  key: const ValueKey('board-toggle-snap'),
                  tooltip: _snapEnabled ? '关闭拖动吸附' : '开启拖动吸附',
                  isSelected: _snapEnabled,
                  onPressed: !widget.layoutEditable || rects.length < 2
                      ? null
                      : () => setState(() => _snapEnabled = !_snapEnabled),
                  icon: const Icon(Icons.align_horizontal_left),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _relationshipLegend(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      key: const ValueKey('board-relationship-legend'),
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(6),
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Wrap(spacing: 10, children: [
          for (final (symbol, kind) in const [
            ('↔', BoardRelationshipKind.request),
            ('╍›', BoardRelationshipKind.message),
            ('┈◆', BoardRelationshipKind.access),
          ]) Text('$symbol ${kind.label}', style: theme.textTheme.labelSmall),
        ])),
    );
  }

  Widget _edgeLayer(
    List<_Stroke> strokes,
    ColorScheme colors,
    (Offset, Offset)? guide,
  ) {
    final selected = widget.selected?.id;
    if (strokes.length < _edgeClipThreshold) {
      return CustomPaint(
        painter: _EdgePainter(strokes, selected, colors, guide),
      );
    }
    const batchSize = 64;
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var start = 0; start < strokes.length; start += batchSize)
          _edgeChunk(
            start,
            strokes.sublist(start, math.min(start + batchSize, strokes.length)),
            selected,
            colors,
          ),
        if (guide != null)
          CustomPaint(painter: _EdgePainter(const [], null, colors, guide)),
      ],
    );
  }

  Widget _edgeChunk(
    int start,
    List<_Stroke> strokes,
    String? selected,
    ColorScheme colors,
  ) {
    var bounds = strokes.first.paintBounds;
    for (final stroke in strokes.skip(1)) {
      bounds = bounds.expandToInclude(stroke.paintBounds);
    }
    bounds = bounds.inflate(16);
    return Positioned.fromRect(
      key: ValueKey(('board-edge-chunk', start)),
      rect: bounds,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _EdgePainter(
            strokes,
            strokes.any((stroke) => stroke.edge.id == selected)
                ? selected
                : null,
            colors,
            null,
            origin: bounds.topLeft,
            clipWindow: _edgePaintClip,
          ),
        ),
      ),
    );
  }

  Iterable<Widget> _sceneChunks(String layer, List<Widget> views) sync* {
    if (views.length < 256) {
      yield* views;
      return;
    }
    const count = 32;
    for (var start = 0; start < views.length; start += count) {
      yield Positioned.fill(
        key: ValueKey(('board-scene-chunk', layer, start)),
        child: RepaintBoundary(
          child: Stack(
            children: views.sublist(
              start,
              math.min(start + count, views.length),
            ),
          ),
        ),
      );
    }
  }

  List<_Stroke> _previewStrokes(Map<String, Rect> rects) {
    final move = _moving;
    if (move == null) return _baseStrokes;
    return [
      for (final base in _baseStrokes)
        if (move.at.containsKey(base.edge.source) ||
            move.at.containsKey(base.edge.target))
          _moveStroke(base, rects)
        else
          base,
    ];
  }

  _Stroke _moveStroke(_Stroke base, Map<String, Rect> rects) {
    final edge = base.edge;
    final moved = _drawStroke(
      edge,
      rects[edge.source]!,
      rects[edge.target]!,
      base.lane,
      widget.graph,
      _childOffsets,
    );
    // 拖动预览保留标签的槽位偏移，结束时再对全图消解碰撞。
    moved.labelBounds = base.labelBounds.shift(
      moved.labelAnchor - base.labelAnchor,
    );
    return moved;
  }

  Offset? _wireStart(Map<String, Rect> rects, String source) {
    final owner = widget.graph.nodeForTarget(source);
    final rect = rects[owner?.id];
    if (rect == null) return null;
    if (!widget.graph.ports.containsKey(source)) return _port(rect);
    final y = _visiblePortY(widget.graph, rect, source, _childOffsets);
    return Offset(rect.right - 21, y ?? rect.center.dy);
  }

  Widget _node(BoardNode node, Rect rect) {
    final ownsSelection = identical(
      widget.graph.nodeForTarget(widget.selected?.id),
      node,
    );
    final visual = (
      node: node,
      rect: rect,
      expanded: widget.graph.isExpanded(node.id),
      fixed: widget.graph.fixedNodes.contains(node.id),
      selected: widget.selectedNodes.contains(node.id) || ownsSelection,
      selectedChild: ownsSelection ? widget.selected?.id : null,
      wireSource: _wire?.source ?? widget.armedSource,
      armed: widget.armedSource == node.id,
      canExpand: node.children.isNotEmpty && widget.onToggleExpanded != null,
      layoutEditable: widget.layoutEditable,
      size: widget.graph.cardSize(node.id),
    );
    final cached = _nodeViews[node.id];
    if (cached?.visual == visual) return cached!.view;
    final view = _buildNode(visual);
    _nodeViews[node.id] = (visual: visual, view: view);
    return view;
  }

  Widget _buildNode(_NodeVisual visual) {
    final node = visual.node;
    return Positioned.fromRect(
      key: ValueKey(('board-node-view', node.id)),
      rect: visual.rect,
      child: _NodeCard(
        key: ValueKey(node.id),
        node: node,
        cardSize: visual.size,
        expanded: visual.expanded,
        fixed: visual.fixed,
        selectedChild: visual.selectedChild,
        selected: visual.selected,
        armed: visual.armed,
        candidate:
            widget.graph.nodeForTarget(visual.wireSource)?.canWireTo(node) ==
            true,
        onTap: () => _selectNode(node),
        onModule: (section) => widget.onSelect(boardTarget(section, node.id)),
        onToggleExpanded: visual.canExpand
            ? () => widget.onToggleExpanded!(node.id)
            : null,
        onChild: _selectChild,
        portFor: (id) => widget.graph.ports[id],
        portCandidate: (id) =>
            widget.graph.canLinkPorts(_wire?.source ?? widget.armedSource, id),
        onScroll: node.hasPorts
            ? (offset) => _childOffsetChanged(node.id, offset)
            : null,
        onPortArm: (id) => widget.onArm(id),
        onPortDrag: _updateWire,
        onPortDrop: _finishWire,
        onPortCancel: _abortWire,
        onMoveStart: visual.layoutEditable && visual.wireSource == null
            ? (details) => _startMove(node, details)
            : null,
        onMoveUpdate: _updateMove,
        onMoveEnd: (_) => _finishMove(),
        onMoveCancel: () => _finishMove(cancelled: true),
        onArm: () => widget.onArm(node.id),
        onWireStart: (details) => _updateWire(node.id, details.globalPosition),
        onWireUpdate: (details) => _updateWire(node.id, details.globalPosition),
        onWireEnd: (_) => _finishWire(),
        onWireCancel: _abortWire,
      ),
    );
  }

  Widget _edgeLabel(_Stroke stroke) {
    final edge = stroke.edge;
    final selected = edge.represents(widget.selected?.id);
    final cached = _edgeViews[edge.visualId];
    if (identical(cached?.stroke, stroke) &&
        cached?.bounds == stroke.labelBounds &&
        cached?.selected == selected) {
      return cached!.view;
    }
    final view = _buildEdgeLabel(stroke, selected);
    _edgeViews[edge.visualId] = (
      stroke: stroke,
      bounds: stroke.labelBounds,
      selected: selected,
      view: view,
    );
    return view;
  }

  Widget _buildEdgeLabel(_Stroke stroke, bool selected) {
    final theme = Theme.of(context);
    final edge = stroke.edge;
    final relation = widget.graph.relationships[edge.id];
    final caption = switch (edge.leg) {
      _ when edge.members.isNotEmpty => edge.leg == 'out' ? 'Kafka 出站' : 'Kafka 入站',
      'out'
          when !edge.draft &&
              relation?.object.attributes.containsKey(
                    PortRequestBinding.field,
                  ) ==
                  true =>
        relation?.canvasCaption,
      'out' => edge.draft ? '中介出站' : 'Kafka 出站',
      'in' => edge.draft ? '中介入站' : 'Kafka 入站',
      _ => relation?.canvasCaption,
    };
    final direction =
        relation?.direction ??
        '${widget.graph.nodeForTarget(edge.source)?.name ?? edge.source} → '
            '${widget.graph.nodeForTarget(edge.target)?.name ?? edge.target}';
    final detail = edge.members.isNotEmpty
        ? edge.members.map((member) => widget.graph.relationships[member.id]?.direction ?? member.label).join('\n')
        : relation == null
        ? edge.label
        : '${edge.label} · ${relation.detail}';
    Offset? pointerDown;
    return Positioned(
      key: ValueKey(('board-edge-view', edge.visualId)),
      left: stroke.labelBounds.left,
      top: stroke.labelBounds.top,
      width: stroke.labelBounds.width,
      height: stroke.labelBounds.height,
      child: Center(
        child: Material(
          borderRadius: BorderRadius.circular(6),
          color: selected
              ? theme.colorScheme.primaryContainer
              : theme.colorScheme.surface,
          child: Tooltip(
            message: '$direction\n$detail\n${edge.id}',
            child: InkWell(
              key: ValueKey('board-edge:${edge.visualId}'),
              onTapDown: (details) => pointerDown = details.globalPosition,
              onTapCancel: () => pointerDown = null,
              onTap: () {
                final global = pointerDown;
                pointerDown = null;
                if (global == null) {
                  _selectRelationship({edge.id: edge});
                } else {
                  _selectRelationship(
                    _hitRelationships(
                      _previewStrokes(_rects),
                      _point(global),
                      labels: true,
                      curvesToo: false,
                      first: edge,
                    ),
                  );
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Transform.rotate(
                          angle: stroke.heading,
                          child: Icon(
                            Icons.arrow_forward,
                            size: 13,
                            color: edge.blocked
                                ? theme.colorScheme.error
                                : theme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            '${edge.blocked ? '! ' : ''}${edge.label}',
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium,
                          ),
                        ),
                      ],
                    ),
                    if (caption != null)
                      Text(
                        caption,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _selectRelationship(Map<String, BoardEdge> hits) {
    final candidates = _realEdges(hits.values);
    final choose = widget.onSelectOverlapping;
    if (candidates.length > 1 && choose != null) {
      choose(candidates.values.toList());
    } else {
      widget.onSelect(candidates.values.firstOrNull?.selection);
    }
  }

  Map<String, BoardEdge> _realEdges(Iterable<BoardEdge> edges) => {
    for (final edge in edges)
      if (edge.members.isEmpty) edge.id: edge else
        for (final member in edge.members) member.id: member,
  };

  Map<String, BoardEdge> _hitRelationships(
    List<_Stroke> strokes,
    Offset point, {
    bool labels = false,
    bool curvesToo = true,
    BoardEdge? first,
  }) {
    final radius = 10 / _transform.value.getMaxScaleOnAxis();
    final limit = radius * radius;
    final hits = <String, BoardEdge>{?first?.id: ?first};
    final curves = <String, ({BoardEdge edge, double distance})>{};
    for (final stroke in strokes.reversed) {
      final edge = stroke.edge;
      if (labels && stroke.labelBounds.contains(point)) {
        hits.putIfAbsent(edge.id, () => edge);
        continue;
      }
      if (!curvesToo) continue;
      if (!stroke.bounds.inflate(radius).contains(point)) continue;
      final distance = stroke.distanceSquared(point);
      if (distance < limit && distance < (curves[edge.id]?.distance ?? limit)) {
        curves[edge.id] = (edge: edge, distance: distance);
      }
    }
    // Dart 的排序不保证稳定，相同距离沿用原来的反向绘制顺序。
    final sorted = curves.values.indexed.toList()
      ..sort((a, b) {
        final byDistance = a.$2.distance.compareTo(b.$2.distance);
        return byDistance == 0 ? a.$1.compareTo(b.$1) : byDistance;
      });
    for (final (_, hit) in sorted) {
      hits.putIfAbsent(hit.edge.id, () => hit.edge);
    }
    return hits;
  }
}

class _NodeCard extends StatelessWidget {
  final BoardNode node;
  final BoardCardSize cardSize;
  final bool expanded;
  final bool fixed;
  final String? selectedChild;
  final bool selected;
  final bool armed;
  final bool candidate;
  final VoidCallback onTap;
  final ValueChanged<BoardSection> onModule;
  final VoidCallback? onToggleExpanded;
  final ValueChanged<BoardChild> onChild;
  final ArchitecturePort? Function(String) portFor;
  final bool Function(String) portCandidate;
  final ValueChanged<double>? onScroll;
  final ValueChanged<String> onPortArm;
  final void Function(String, Offset) onPortDrag;
  final VoidCallback onPortDrop;
  final VoidCallback onPortCancel;
  final GestureDragStartCallback? onMoveStart;
  final GestureDragUpdateCallback onMoveUpdate;
  final GestureDragEndCallback onMoveEnd;
  final VoidCallback onMoveCancel;
  final VoidCallback onArm;
  final GestureDragStartCallback onWireStart;
  final GestureDragUpdateCallback onWireUpdate;
  final GestureDragEndCallback onWireEnd;
  final VoidCallback onWireCancel;

  const _NodeCard({
    super.key,
    required this.node,
    required this.cardSize,
    required this.expanded,
    required this.fixed,
    required this.selectedChild,
    required this.selected,
    required this.armed,
    required this.candidate,
    required this.onTap,
    required this.onModule,
    required this.onToggleExpanded,
    required this.onChild,
    required this.portFor,
    required this.portCandidate,
    required this.onScroll,
    required this.onPortArm,
    required this.onPortDrag,
    required this.onPortDrop,
    required this.onPortCancel,
    required this.onMoveStart,
    required this.onMoveUpdate,
    required this.onMoveEnd,
    required this.onMoveCancel,
    required this.onArm,
    required this.onWireStart,
    required this.onWireUpdate,
    required this.onWireEnd,
    required this.onWireCancel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final needsRepair =
        !node.unique || node.issues.any((issue) => issue.blocking);
    final kind = node.kafkaBroker
        ? 'Kafka 集群'
        : node.dependency ? '基础设施'
        : node.design?.remote == false
        ? '本地模块'
        : '逻辑服务';
    final card = Material(
      color: node.dependency ? colors.surfaceContainer : colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selected || armed
              ? colors.primary
              : candidate
              ? colors.tertiary
              : colors.outlineVariant,
          width: selected || armed || candidate ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(theme, kind),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 2),
            child: Text(
              node.contextLabel,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          ),
          if (node.modules.isNotEmpty && cardSize != BoardCardSize.compact)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: [
                      for (final entry in node.modules.entries)
                        _ModuleChip(
                          label: entry.value,
                          onTap: () => onModule(entry.key),
                        ),
                    ],
                  ),
                ),
              ),
            )
          else
            const Spacer(),
          if (cardSize == BoardCardSize.prominent && !expanded && node.children.isNotEmpty)
            Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 4), child: Text(
              '${node.children.where((child) => child.section == BoardSection.port).length} 个端口 · '
              '${node.children.where((child) => child.section != BoardSection.port).length} 个模块或职责项',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall)),
          if (expanded && node.children.isNotEmpty) _children(theme),
          SizedBox(
            height: node.hasPorts ? BoardNode.portFooterHeight : null,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 7, 5),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      needsRepair ? '需要修正' : kind,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: needsRepair
                            ? colors.error
                            : colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (node.canStartWire) _connector(colors),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return MouseRegion(
      cursor: onMoveStart == null
          ? SystemMouseCursors.click
          : SystemMouseCursors.grab,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onTap: onTap,
        onPanStart: onMoveStart,
        onPanUpdate: onMoveStart == null ? null : onMoveUpdate,
        onPanEnd: onMoveStart == null ? null : onMoveEnd,
        onPanCancel: onMoveStart == null ? null : onMoveCancel,
        child: card,
      ),
    );
  }

  Widget _header(ThemeData theme, String kind) => Padding(
    key: ValueKey('board-node:${node.id}'),
    padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
    child: Row(
      children: [
        Icon(node.kafkaBroker ? Icons.hub_outlined : node.dependency ? Icons.storage_outlined :
            node.design?.remote == false ? Icons.memory_outlined : Icons.dns_outlined, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Semantics(
            selected: selected,
            child: Text(
              node.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall,
              semanticsLabel: '$kind ${node.name}',
            ),
          ),
        ),
        if (fixed)
          const Tooltip(
            message: '位置已固定',
            child: Icon(Icons.push_pin_outlined, size: 16),
          ),
        if (onToggleExpanded != null)
          _CardControl(
            child: IconButton(
              key: ValueKey('board-expand:${node.id}'),
              tooltip: expanded ? '折叠 ${node.name}' : '展开 ${node.name}',
              onPressed: onToggleExpanded,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 26, height: 24),
              iconSize: 18,
              icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
            ),
          ),
      ],
    ),
  );

  Widget _children(ThemeData theme) => SizedBox(
    height: node.childPanelHeight,
    child: NotificationListener<ScrollMetricsNotification>(
      onNotification: (notice) {
        onScroll?.call(notice.metrics.pixels);
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notice) {
          onScroll?.call(notice.metrics.pixels);
          return false;
        },
        child: ListView.builder(
          key: ValueKey('board-children:${node.id}'),
          primary: false,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          itemExtent: BoardNode.childHeight,
          itemCount: node.children.length,
          itemBuilder: (context, index) {
            final child = node.children[index];
            final module = child.section == BoardSection.module;
            final port = portFor(child.id);
            final selected = selectedChild == child.id;
            final type = switch (port?.direction) {
              PortDirection.consume => '消费端口',
              PortDirection.provide => '提供端口',
              null => module ? '模块实例' : '监听端点',
            };
            final label = '$type ${child.name} · ${child.id}';
            return Tooltip(
              message: label,
              excludeFromSemantics: true,
              child: Semantics(
                label: label,
                selected: selected,
                button: true,
                child: Material(
                  color: selected
                      ? theme.colorScheme.secondaryContainer
                      : portCandidate(child.id)
                      ? theme.colorScheme.tertiaryContainer
                      : theme.colorScheme.surfaceContainerLow,
                  child: _CardControl(
                    child: InkWell(
                      key: ValueKey('board-child:${child.id}'),
                      onTap: () => onChild(child),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          children: [
                            Icon(
                              module
                                  ? Icons.extension_outlined
                                  : port == null
                                  ? Icons.settings_ethernet
                                  : Icons.adjust,
                              size: 16,
                            ),
                            if (port?.direction == PortDirection.consume)
                              _portConnector(port!),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ExcludeSemantics(
                                child: Text(
                                  '${child.name} · ${child.id}',
                                  style: theme.textTheme.labelMedium,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );

  Widget _portConnector(ArchitecturePort port) => Semantics(
    button: true,
    label: '从 ${port.name} 连接',
    child: GestureDetector(
      key: ValueKey('board-port-wire:${port.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: () => onPortArm(port.id),
      onPanStart: (details) => onPortDrag(port.id, details.globalPosition),
      onPanUpdate: (details) => onPortDrag(port.id, details.globalPosition),
      onPanEnd: (_) => onPortDrop(),
      onPanCancel: onPortCancel,
      child: const SizedBox(
        width: 28,
        height: BoardNode.childHeight,
        child: Icon(Icons.call_made, size: 16),
      ),
    ),
  );

  Widget _connector(ColorScheme colors) => Tooltip(
    message: node.kafkaBroker
        ? '从 Kafka 拖到接收服务，配置入站关系'
        : '拖到服务或 Kafka 组件，配置出站关系',
    child: Semantics(
      button: true,
      label: '从${node.name}连接',
      onTap: onArm,
      child: MouseRegion(
        cursor: SystemMouseCursors.precise,
        child: GestureDetector(
          key: ValueKey('board-port:${node.id}'),
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: onArm,
          onPanStart: onWireStart,
          onPanUpdate: onWireUpdate,
          onPanEnd: onWireEnd,
          onPanCancel: onWireCancel,
          child: SizedBox(
            width: 34,
            height: 28,
            child: Icon(
              Icons.call_made,
              size: 17,
              color: armed ? colors.onPrimaryContainer : colors.primary,
            ),
          ),
        ),
      ),
    ),
  );
}

/// 子控件的拖动留在当前控件，避免越过点击阈值时触发卡片移动。
class _CardControl extends StatelessWidget {
  final Widget child;

  const _CardControl({required this.child});

  @override
  Widget build(BuildContext context) => GestureDetector(
    excludeFromSemantics: true,
    onPanUpdate: (_) {},
    child: child,
  );
}

class _ModuleChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _ModuleChip({required this.label, required this.onTap});
  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    borderRadius: BorderRadius.circular(5),
    child: _CardControl(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ),
      ),
    ),
  );
}

class _Stroke {
  final BoardEdge edge;
  final Offset start;
  final Offset control;
  final Offset end;
  final double lane;
  _Stroke(this.edge, this.start, this.control, this.end, this.lane);

  late final Path path = Path()
    ..moveTo(start.dx, start.dy)
    ..quadraticBezierTo(control.dx, control.dy, end.dx, end.dy);
  late final PathMetric? metric = path.computeMetrics().firstOrNull;
  late final Rect bounds = path.getBounds();
  late final Offset labelAnchor = _pointAt(0.5);
  Offset get label => labelBounds.center;
  Rect get paintBounds =>
      bounds.expandToInclude(Rect.fromPoints(labelAnchor, label));
  late final double heading = math.atan2(end.dy - start.dy, end.dx - start.dx);
  late Rect labelBounds = defaultLabelBounds;
  late final Rect defaultLabelBounds = Rect.fromCenter(
    center: labelAnchor,
    width: 108,
    height: 42,
  );
  late final Path dashed = _dashes();
  late final Path responseArrow = _responseArrow();
  late final List<Offset> _segments = _hitSegments();

  Offset _pointAt(double t) {
    final u = 1 - t;
    return start * (u * u) + control * (2 * u * t) + end * (t * t);
  }

  List<Offset> _hitSegments() {
    // 误差只取决于曲率。长直线仍只有一段，点击中间也能命中。
    final error = (start - control * 2 + end).distance / 4;
    final count = math.sqrt(error / 0.75).ceil().clamp(1, 256);
    return [for (var i = 0; i <= count; i++) _pointAt(i / count)];
  }

  double distanceSquared(Offset point) {
    var distance = double.infinity;
    for (var index = 1; index < _segments.length; index++) {
      final from = _segments[index - 1];
      final delta = _segments[index] - from;
      final relative = point - from;
      final length = delta.distanceSquared;
      final t = length == 0
          ? 0.0
          : ((relative.dx * delta.dx + relative.dy * delta.dy) / length).clamp(
              0.0,
              1.0,
            );
      distance = math.min(distance, (relative - delta * t).distanceSquared);
    }
    return distance;
  }

  Path _dashes() {
    final path = Path();
    final line = metric;
    if (line == null) return path;
    final base = edge.kind == BoardRelationshipKind.access ? 8.0 : 17.0;
    final step = math.max(base, line.length / 512);
    for (var at = 0.0; at < line.length; at += step) {
      path.addPath(
        line.extractPath(at, math.min(at + step * 0.48, line.length)),
        Offset.zero,
      );
    }
    return path;
  }

  Path _responseArrow() {
    final arrow = Path();
    final tail = metric?.getTangentForOffset(0);
    if (tail == null) return arrow;
    final forward = tail.position + tail.vector * 7;
    final side = Offset(-tail.vector.dy, tail.vector.dx) * 3;
    return arrow..moveTo(forward.dx + side.dx, forward.dy + side.dy)
      ..lineTo(tail.position.dx, tail.position.dy)
      ..lineTo(forward.dx - side.dx, forward.dy - side.dy);
  }
}

List<_Stroke> _strokes(
  BoardGraph graph,
  Map<String, Rect> rects,
  Map<String, double> offsets, {
  String? relation,
}
) {
  final groups = <(String, String), List<BoardEdge>>{};
  for (final edge in graph.displayEdgesFor(relation)) {
    final key = edge.source.compareTo(edge.target) < 0
        ? (edge.source, edge.target)
        : (edge.target, edge.source);
    (groups[key] ??= []).add(edge);
  }
  final strokes = [
    for (final entry in groups.entries)
      for (final (index, edge) in entry.value.indexed)
        _drawStroke(
          edge,
          rects[edge.source]!,
          rects[edge.target]!,
          (index - (entry.value.length - 1) / 2) *
              118 *
              (edge.source == entry.key.$1 ? 1 : -1),
          graph,
          offsets,
        ),
  ];
  _placeStrokeLabels(strokes, rects.values);
  return strokes;
}

double? _visiblePortY(
  BoardGraph graph,
  Rect rect,
  String id,
  Map<String, double> offsets,
) {
  final node = graph.nodeForTarget(id);
  final row = graph.portRows[id];
  if (node == null || row == null || !graph.isExpanded(node.id)) return null;
  final height = node.childPanelHeight;
  final local = (row + 0.5) * BoardNode.childHeight - (offsets[node.id] ?? 0);
  if (local < 0 || local >= height) return null;
  return rect.bottom - BoardNode.portFooterHeight - height + local;
}

_Stroke _drawStroke(
  BoardEdge edge,
  Rect source,
  Rect target,
  double lane,
  BoardGraph graph,
  Map<String, double> offsets,
) {
  final from = edge.sourcePortRef;
  final to = edge.targetPortRef;
  if (from == null && to == null) return _stroke(edge, source, target, lane);
  final aligned = (source.center.dx - target.center.dx).abs() < 32;
  final right = source.center.dx <= target.center.dx;
  Offset anchor(Rect rect, String? id, bool rightSide) {
    final x = rightSide ? rect.right + 3 : rect.left - 3;
    if (id == null) return Offset(x, rect.center.dy);
    final node = graph.nodeForTarget(id)!;
    final row = graph.portRows[id]!;
    final proxyY =
        rect.top +
        32 +
        (rect.height - 64) * (row + 1) / (node.children.length + 1);
    return Offset(x, _visiblePortY(graph, rect, id, offsets) ?? proxyY);
  }

  final start = anchor(source, from, aligned || right);
  final end = anchor(target, to, aligned || !right);
  final middle = (start + end) / 2;
  if (aligned) {
    final sideLane = source.center.dy <= target.center.dy ? lane : -lane;
    return _Stroke(
      edge,
      start,
      middle + Offset(88 + sideLane.abs() + sideLane * 0.2, 0),
      end,
      lane,
    );
  }
  return _Stroke(
    edge,
    start,
    middle + Offset(0, right ? lane : -lane),
    end,
    lane,
  );
}

/// 只在标签冲突时尝试附近的槽位。网格限制每次候选所查的局部矩形。
void _placeStrokeLabels(List<_Stroke> strokes, Iterable<Rect> rects) {
  if (strokes.isEmpty) return;
  final occupied = <(int, int), List<Rect>>{};
  Iterable<(int, int)> cells(Rect box) sync* {
    const size = 120;
    for (
      var y = (box.top / size).floor();
      y <= (box.bottom / size).floor();
      y++
    ) {
      for (
        var x = (box.left / size).floor();
        x <= (box.right / size).floor();
        x++
      ) {
        yield (x, y);
      }
    }
  }

  void reserve(Rect box) {
    for (final cell in cells(box)) {
      (occupied[cell] ??= []).add(box);
    }
  }

  for (final rect in rects) {
    reserve(rect.deflate(4));
  }
  const offsets = [
    Offset.zero,
    Offset(0, -48),
    Offset(0, 48),
    Offset(-114, 0),
    Offset(114, 0),
    Offset(0, -96),
    Offset(0, 96),
    Offset(-114, -48),
    Offset(114, -48),
    Offset(-114, 48),
    Offset(114, 48),
  ];
  for (final stroke in strokes) {
    final original = stroke.labelBounds;
    for (final offset in offsets) {
      final candidate = original.shift(offset);
      final taken = cells(
        candidate,
      ).any((cell) => occupied[cell]?.any(candidate.overlaps) ?? false);
      if (taken) continue;
      stroke.labelBounds = candidate;
      break;
    }
    reserve(stroke.labelBounds.inflate(2));
  }
}

_Stroke _stroke(BoardEdge edge, Rect source, Rect target, double lane) {
  final delta = target.center - source.center;
  final direction = delta.distance < 1
      ? const Offset(1, 0)
      : delta / delta.distance;
  double horizontal(Rect rect) => direction.dx.abs() / (rect.width / 2);
  double vertical(Rect rect) => direction.dy.abs() / (rect.height / 2);
  final dx = horizontal(source);
  final dy = vertical(source);
  final targetDx = horizontal(target);
  final targetDy = vertical(target);
  // 出入口与曲线朝同一侧偏移，避免竖直并行线交叉和标签重叠。
  Offset tangent(double x, double y) =>
      x >= y ? Offset(0, direction.dx.sign) : Offset(-direction.dy.sign, 0);
  final travel = lane * 0.45;
  final point = direction / math.max(dx, dy) + tangent(dx, dy) * travel;
  final opposite =
      direction / -math.max(targetDx, targetDy) +
      tangent(targetDx, targetDy) * travel;
  Offset port(Rect node, Offset delta) =>
      node.center +
      Offset(
        delta.dx.clamp(-node.width / 2, node.width / 2),
        delta.dy.clamp(-node.height / 2, node.height / 2),
      );
  final outward = dx >= dy
      ? Offset(direction.dx.sign, 0)
      : Offset(0, direction.dy.sign);
  final start = port(source, point) + outward * 3;
  final targetOutward = targetDx >= targetDy
      ? Offset(direction.dx.sign, 0)
      : Offset(0, direction.dy.sign);
  final end = port(target, opposite) - targetOutward * 3;
  final bend = (start + end) / 2 + Offset(-direction.dy, direction.dx) * lane;
  return _Stroke(edge, start, bend, end, lane);
}

Offset _port(Rect rect) => rect.bottomRight - const Offset(24, 19);

class _EdgePainter extends CustomPainter {
  final List<_Stroke> strokes;
  final List<Rect> labelBounds;
  final String? selected;
  final ColorScheme colors;
  final (Offset, Offset)? guide;
  final Offset origin;
  final ValueListenable<Rect?>? clipWindow;
  _EdgePainter(
    this.strokes,
    this.selected,
    this.colors,
    this.guide, {
    this.origin = Offset.zero,
    this.clipWindow,
  }) : labelBounds = [for (final stroke in strokes) stroke.labelBounds],
       super(repaint: clipWindow);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(-origin.dx, -origin.dy);
    if (clipWindow?.value case final clip?) {
      canvas.clipRect(clip, doAntiAlias: false);
    }
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final endpoint = Paint();
    for (var index = 0; index < strokes.length; index++) {
      final stroke = strokes[index];
      final edge = stroke.edge;
      final isSelected = edge.represents(selected);
      pen.color = edge.blocked
          ? colors.error
          : isSelected
          ? colors.primary
          : switch (edge.kind) {
            BoardRelationshipKind.request => colors.outline,
            BoardRelationshipKind.message => colors.tertiary,
            BoardRelationshipKind.access => colors.secondary,
          };
      pen.strokeWidth = isSelected ? 3.3 : edge.members.isNotEmpty ? 2.8 : 2.2;
      final metric = stroke.metric;
      if (metric == null) continue;
      canvas.drawPath(
        edge.kind != BoardRelationshipKind.request || edge.draft
            ? stroke.dashed
            : stroke.path,
        pen,
      );
      endpoint.color = pen.color;
      if (stroke.edge.sourcePortRef != null) {
        canvas.drawCircle(stroke.start, 3.5, endpoint);
      }
      if (stroke.edge.targetPortRef != null) {
        canvas.drawCircle(stroke.end, 3.5, endpoint);
      }
      final tip = metric.getTangentForOffset(metric.length);
      if (tip != null) {
        final backwards = tip.position - tip.vector * 10;
        final side = Offset(-tip.vector.dy, tip.vector.dx) * 5;
        canvas.drawLine(backwards + side, tip.position, pen);
        canvas.drawLine(backwards - side, tip.position, pen);
      }
      if (edge.kind == BoardRelationshipKind.request) {
        canvas.drawPath(
          stroke.responseArrow,
          Paint()
            ..color = pen.color.withValues(alpha: 0.58)
            ..strokeWidth = pen.strokeWidth * 0.75
            ..style = PaintingStyle.stroke,
        );
      } else if (edge.kind == BoardRelationshipKind.access && tip != null) {
        canvas.drawRect(
          Rect.fromCenter(
            center: tip.position - tip.vector * 11,
            width: 5,
            height: 5,
          ),
          endpoint,
        );
      }
      final label = labelBounds[index].center;
      if (label != stroke.labelAnchor) {
        canvas.drawLine(stroke.labelAnchor, label, pen..strokeWidth = 1.2);
      }
    }
    if (guide case final guide?) {
      canvas.drawLine(
        guide.$1,
        guide.$2,
        pen
          ..color = colors.primary
          ..strokeWidth = 2.5,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _EdgePainter oldDelegate) =>
      oldDelegate.selected != selected ||
      oldDelegate.colors != colors ||
      oldDelegate.guide != guide ||
      oldDelegate.origin != origin ||
      oldDelegate.clipWindow != clipWindow ||
      !listEquals(oldDelegate.strokes, strokes) ||
      !listEquals(oldDelegate.labelBounds, labelBounds);
}

class _GridPainter extends CustomPainter {
  final Color color;
  const _GridPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()..color = color;
    for (var x = 12.0; x < size.width; x += 24) {
      for (var y = 12.0; y < size.height; y += 24) {
        canvas.drawCircle(Offset(x, y), 0.85, pen);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter oldDelegate) =>
      oldDelegate.color != color;
}
