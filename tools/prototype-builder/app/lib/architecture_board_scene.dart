import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PathMetric, PointMode;

import 'package:flutter/foundation.dart' show ValueListenable, listEquals, setEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_board_minimap.dart';
import 'architecture_board_model.dart';
import 'architecture_board_node_style.dart';
import 'architecture_board_shape.dart';
import 'architecture_board_snap.dart';

part 'architecture_board_edges.dart';

/// 画板视口负责坐标换算、移动手势和拉线命中，提交时才改变设计历史。
class ArchitectureBoardScene extends StatefulWidget {
  final BoardGraph graph;
  /// 查找或整理选区时递增。即使选区没有变化也需要定位。
  final int locateRequest;
  /// 只在定位请求变化时读取。查看单张卡片不会缩小当前选区。
  final String? locateMember;
  /// 窄窗口中由浮动属性栏遮挡的宽度。
  final double rightInset;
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
  final ValueChanged<BoardNode>? onQuickEdit;
  final ValueChanged<BoardNode>? onNodeIssues;
  final void Function(
    BoardEdge edge,
    Offset global,
    List<BoardEdge> overlapping,
  )
  onOpenEdgeMenu;
  final ValueChanged<List<BoardEdge>>? onSelectOverlapping;
  final ValueChanged<List<BoardEdge>>? onBrowseKind;
  final Widget? emptyActions;
  final bool Function()? keepEditorFocus;

  const ArchitectureBoardScene({
    super.key,
    required this.graph,
    this.locateRequest = 0,
    this.locateMember,
    this.rightInset = 0,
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
    this.onQuickEdit,
    this.onNodeIssues,
    required this.onOpenEdgeMenu,
    this.onSelectOverlapping,
    this.onBrowseKind,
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
  bool related,
  int relationCount,
  String? selectedChild,
  String? wireSource,
  bool armed,
  bool canExpand,
  bool layoutEditable,
  BoardCardSize size,
  bool overview,
  bool distant,
});

enum _Framing { all, selection, manual }

class _ArchitectureBoardSceneState extends State<ArchitectureBoardScene> {
  static const _minScale = 0.025;
  static const _maxScale = 2.5;
  static const _edgeClipThreshold = 256;
  static const _nodeClipThreshold = 100;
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
  ({String anchor, Map<String, Offset> from, Map<String, Offset> at})? _moving;
  Offset? _dragOrigin;
  bool _snapEnabled = false;
  BoardDragSnap? _snap;
  List<Rect> _snapGuides = const [];
  bool _boxSelection = false;
  bool _showMinimap = false;
  bool _zoomedOut = false;
  bool _distant = false;
  bool get _manyNodes => widget.graph.nodes.length >= _nodeClipThreshold;
  bool get _denseScene => _manyNodes || _baseStrokes.length >= _edgeClipThreshold;
  bool get _overview => _zoomedOut && (_manyNodes || _baseStrokes.length >= 8);

  void _scaleChanged() {
    final scale = _transform.value.getMaxScaleOnAxis();
    // 在分级边界留出回差，避免触控板缩放反复重建标签。
    final far = scale < (_zoomedOut ? 1 : .92);
    final distant = scale < (_distant ? .26 : .21);
    if (far != _zoomedOut || distant != _distant) {
      setState(() {
        _zoomedOut = far;
        _distant = distant;
      });
    }
  }

  bool _showLabel(BoardEdge edge) =>
      !_overview || edge.represents(widget.selected?.id);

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
    // 首帧还没有视口尺寸。大图先用概览，适配后再决定是否需要展开标签。
    _zoomedOut = _denseScene;
    _distant = _zoomedOut && widget.graph.nodes.length >= 256;
    _transform.addListener(_updateEdgePaintClip);
    _transform.addListener(_scaleChanged);
    _afterLayout(_fit);
  }

  @override
  void didUpdateWidget(covariant ArchitectureBoardScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldRelation = _relation(oldWidget);
    final relation = _relation(widget);
    final changedExpansion = oldRelation != relation &&
        (oldWidget.graph.isAggregated(oldRelation) ||
            oldWidget.graph.isFiltered(oldRelation) ||
            widget.graph.isAggregated(relation) ||
            widget.graph.isFiltered(relation));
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
    if (_framing == _Framing.selection &&
        widget.selectedNodes.isEmpty &&
        (selected == null || selected.id != oldWidget.selected?.id)) {
      _framing = _Framing.manual;
    }
    if (widget.locateRequest != oldWidget.locateRequest) {
      _afterLayout(() {
        final member = widget.locateMember;
        final rect = _baseRects[member];
        if (rect != null && widget.selectedNodes.contains(member)) {
          _framing = _Framing.manual;
          _fitBounds(rect);
        } else {
          _centerSelection();
        }
        if (widget.keepEditorFocus?.call() != true) _keyboard.requestFocus();
      });
    } else if (widget.graph.nodes.length > oldWidget.graph.nodes.length) {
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
    } else if (_framing == _Framing.selection &&
        !identical(widget.graph, oldWidget.graph) &&
        widget.selectedNodes.any(
          (id) => widget.graph.positions[id] != oldWidget.graph.positions[id],
        )) {
      // 撤销或重做批量排列后，原来的选区可能已经不在视口内。
      _afterLayout(_refit);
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
  _Framing _framing = _Framing.all;
  double _lastInset = 0;

  Size get _visibleSize {
    final size = _viewport.size;
    final width = size.width - widget.rightInset;
    return width >= 120 ? Size(width, size.height) : size;
  }

  void _center(Offset point, double scale, {double offsetY = 0}) {
    final origin =
        _visibleSize.center(Offset.zero) + Offset(0, offsetY) - point * scale;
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
    _framing = _Framing.manual;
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

  void _refit() {
    if (_gestureActive) return;
    if (_framing == _Framing.all) _fit();
    if (_framing == _Framing.selection) _centerSelection();
  }

  void _fit() {
    _framing = _Framing.all;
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
    final available = _visibleSize;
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
      final view = Offset.zero & _visibleSize;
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
    // 全图边缘的卡片可能比安全边距还小。只要卡片可见，普通点击就不移动视口。
    final view = Offset.zero & _visibleSize;
    final card = MatrixUtils.transformRect(_transform.value, rect);
    if (view.contains(card.topLeft) && view.contains(card.bottomRight)) return;
    if (!view.deflate(56).contains(scaled)) {
      _center(scene, _transform.value.getMaxScaleOnAxis());
    }
  }

  void _centerSelection() {
    final owner = widget.graph.nodeForTarget(widget.selected?.id);
    final selected = <String>{...widget.selectedNodes, if (owner != null) owner.id};
    if (selected.isEmpty) {
      Rect? bounds;
      for (final stroke in _baseStrokes) {
        if (stroke.edge.represents(widget.selected?.id)) {
          final segment = stroke.paintBounds
              .expandToInclude(stroke.labelBounds)
              .expandToInclude(_baseRects[stroke.edge.source]!)
              .expandToInclude(_baseRects[stroke.edge.target]!);
          bounds = bounds?.expandToInclude(segment) ?? segment;
        }
      }
      if (bounds == null) return;
      _framing = _Framing.manual;
      _fitBounds(bounds);
      return;
    }
    // 显式定位的单个节点也应在缩窄窗口时避开浮动属性栏，手动平移缩放后停止跟随。
    _framing = _Framing.selection;
    _revealSubgraph(selected);
  }

  void _revealContainer(String id) {
    final rect = _rects[id];
    if (rect == null) return;
    final visible = (Offset.zero & _visibleSize).deflate(16);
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

  void _zoom(double ratio) => _zoomTo(_transform.value.getMaxScaleOnAxis() * ratio);

  void _zoomTo(double scale) {
    _framing = _Framing.manual;
    _center(
      _transform.toScene(_visibleSize.center(Offset.zero)),
      scale.clamp(_minScale, _maxScale),
    );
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
    setState(() => _moving = (anchor: node.id, from: from, at: from));
  }

  void _updateMove(DragUpdateDetails details) {
    final move = _moving;
    if (move == null) return;
    final requested = _point(details.globalPosition) - _dragOrigin!;
    final limits = _movementLimits(move.from.values);
    final clamped = _clampDelta(requested, limits);
    final snap = _snap?.resolve(
      clamped,
      minDelta: limits.topLeft,
      maxDelta: limits.bottomRight,
      scale: _transform.value.getMaxScaleOnAxis(),
    );
    final delta = snap?.delta ?? clamped;
    setState(() {
      _snapGuides = snap?.guides ?? const [];
      _moving = (
        anchor: move.anchor,
        from: move.from,
        at: _translated(move.from, delta),
      );
    });
  }

  Rect _movementLimits(Iterable<Offset> positions) {
    const limit = BoardLayout.coordinateLimit;
    // 所选节点共用同一位移，触及边界也保持彼此间距。
    return Rect.fromLTRB(
      -limit - positions.map((point) => point.dx).reduce(math.min),
      -limit - positions.map((point) => point.dy).reduce(math.min),
      limit - positions.map((point) => point.dx).reduce(math.max),
      limit - positions.map((point) => point.dy).reduce(math.max),
    );
  }

  Offset _clampDelta(Offset delta, Rect limits) => Offset(
    delta.dx.clamp(limits.left, limits.right),
    delta.dy.clamp(limits.top, limits.bottom),
  );

  Map<String, Offset> _translated(Map<String, Offset> from, Offset delta) => {
    for (final entry in from.entries) entry.key: entry.value + delta,
  };

  bool get _gestureActive =>
      _moving != null || _boxSelection || _wire != null || widget.armedSource != null;

  KeyEventResult _nudge(FocusNode focus, KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if (!focus.hasPrimaryFocus || event is KeyUpEvent || _gestureActive ||
        !widget.layoutEditable || widget.keepEditorFocus?.call() == true ||
        keys.isControlPressed || keys.isAltPressed || keys.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => const Offset(-1, 0),
      LogicalKeyboardKey.arrowRight => const Offset(1, 0),
      LogicalKeyboardKey.arrowUp => const Offset(0, -1),
      LogicalKeyboardKey.arrowDown => const Offset(0, 1),
      _ => null,
    };
    if (direction == null) return KeyEventResult.ignored;
    final ids = widget.selectedNodes.isNotEmpty
        ? widget.selectedNodes
        : <String>{?widget.selected?.id};
    final graph = widget.graph;
    if (ids.isEmpty || ids.any((id) =>
        !graph.positions.containsKey(id) || graph.nodeForTarget(id)?.unique != true)) {
      return KeyEventResult.ignored;
    }
    final from = {for (final id in ids) id: graph.positions[id]!};
    final delta = _clampDelta(
      direction * (keys.isShiftPressed ? 10 : 1),
      _movementLimits(from.values),
    );
    if (delta != Offset.zero) {
      if (_framing == _Framing.selection) _framing = _Framing.manual;
      widget.onMove(_translated(from, delta));
    }
    return KeyEventResult.handled;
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
    if (!cancelled) {
      if (_framing == _Framing.selection) _framing = _Framing.manual;
      widget.onMove(move.at);
    }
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

  void _selectAll() {
    if (widget.keepEditorFocus?.call() == true) return;
    final ids = {
      for (final node in widget.graph.nodes)
        if (node.unique) node.id,
    };
    if (ids.isNotEmpty) widget.onSelectNodes(ids);
  }

  void _quickEdit() {
    if (widget.keepEditorFocus?.call() == true) return;
    final id = widget.selected?.id;
    final node = widget.graph.nodeForTarget(id);
    if (node != null && node.canQuickEdit) {
      widget.onQuickEdit?.call(node);
    }
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      if (!_gestureActive) ...{
        if (widget.onQuickEdit != null && widget.selectedNodes.isEmpty)
          const SingleActivator(LogicalKeyboardKey.f2, includeRepeats: false): _quickEdit,
        const SingleActivator(
          LogicalKeyboardKey.keyA,
          control: true,
          includeRepeats: false,
        ): _selectAll,
        const SingleActivator(LogicalKeyboardKey.digit0): _fit,
        const SingleActivator(LogicalKeyboardKey.keyF): _centerSelection,
        const SingleActivator(LogicalKeyboardKey.equal): () => _zoom(1.25),
        const SingleActivator(LogicalKeyboardKey.equal, shift: true): () => _zoom(1.25),
        const SingleActivator(LogicalKeyboardKey.numpadAdd): () => _zoom(1.25),
        const SingleActivator(LogicalKeyboardKey.minus): () => _zoom(.8),
        const SingleActivator(LogicalKeyboardKey.numpadSubtract): () => _zoom(.8),
      },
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
      onKeyEvent: _nudge,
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
        (size != _lastViewportSize || widget.rightInset != _lastInset) &&
        _framing != _Framing.manual) {
      _afterLayout(_refit);
    }
    _lastViewportSize = size;
    _lastInset = widget.rightInset;
    if (!_denseScene) {
      _edgeViewport = null;
      return _viewportScene(context);
    }
    _edgeViewport = (size: size, dpr: MediaQuery.devicePixelRatioOf(context));
    _updateEdgePaintClip();
    return _viewportScene(context);
  }

  void _updateEdgePaintClip() {
    final viewport = _edgeViewport;
    if (viewport == null) return;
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
    final visibleWidth = (_lastViewportSize?.width ?? 0) - widget.rightInset;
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
                    Positioned.fill(child: _objects(strokes, rects)),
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
        if (strokes.isNotEmpty && visibleWidth >= 320 && !_boxSelection && wire == null)
          Positioned(
            right: widget.rightInset + 12,
            bottom: visibleWidth >= 690 ? 12 : 62,
            child: _relationshipLegend(context, strokes),
          ),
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
            visibleWidth >= 64 &&
            bounds != null &&
            !_boxSelection &&
            widget.armedSource == null &&
            wire == null)
          Positioned.fill(
            right: widget.rightInset,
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
                        _framing = _Framing.manual;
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
                if (visibleWidth >= 430)
                  SizedBox(
                    width: 62,
                    child: Tooltip(
                      message: '恢复到 100%',
                      child: TextButton(
                        key: const ValueKey('board-zoom-percent'),
                        style: TextButton.styleFrom(padding: EdgeInsets.zero),
                        onPressed: () => _zoomTo(1),
                        child: ValueListenableBuilder(
                          valueListenable: _transform,
                          builder: (_, matrix, _) =>
                              Text('${(matrix.getMaxScaleOnAxis() * 100).round()}%'),
                        ),
                      ),
                    ),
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
                if (widget.selected != null || widget.selectedNodes.isNotEmpty)
                  IconButton(
                    key: const ValueKey('board-center-selection'),
                    tooltip: '回到选中对象',
                    onPressed: _centerSelection,
                    icon: const Icon(Icons.center_focus_strong_outlined),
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

  Widget _relationshipLegend(BuildContext context, List<_Stroke> strokes) {
    final theme = Theme.of(context);
    final byKind = <BoardRelationshipKind, Map<String, BoardEdge>>{};
    for (final stroke in strokes) {
      final edge = stroke.edge;
      final bucket = byKind[edge.kind] ??= {};
      if (edge.members.isEmpty) {
        bucket[edge.id] = edge;
      } else {
        for (final member in edge.members) {
          bucket[member.id] = member;
        }
      }
    }
    return Material(
      key: const ValueKey('board-relationship-legend'),
      color: theme.colorScheme.surface,
      elevation: 1,
      borderRadius: BorderRadius.circular(8),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final (symbol, kind, title) in const [
          ('→', BoardRelationshipKind.request, '请求'),
          ('⇢', BoardRelationshipKind.message, '消息'),
          ('┈◆', BoardRelationshipKind.access, '依赖'),
        ])
          if (byKind[kind] case final entries?)
            TextButton(
              key: ValueKey('board-kind:${kind.name}'),
              onPressed: () {
                if (entries.length > 1 && widget.onBrowseKind != null) {
                  widget.onBrowseKind!(entries.values.toList());
                } else {
                  _selectRelationship(entries);
                }
              },
              child: Text('$symbol $title ${entries.length}',
                semanticsLabel:'查看${entries.length}条${kind.label}关系'),
            ),
      ]),
    );
  }

  Widget _edgeLayer(
    List<_Stroke> strokes,
    ColorScheme colors,
    (Offset, Offset)? guide,
  ) {
    final selected = _relation(widget);
    final owner = widget.graph.nodeForTarget(widget.selected?.id);
    final adjacent = owner == null
        ? const <String>{}
        : {for (final edge in widget.graph.relationsOf(owner.id))
            edge.dependency ? edge.visualId : edge.id};
    if (strokes.length < _edgeClipThreshold) {
      return CustomPaint(
        painter: _EdgePainter(
          strokes, selected, colors, guide,
          overview: _overview, adjacent: adjacent,
        ),
      );
    }

    // 大图按块缓存底图。选择节点只更新一跳高亮，避免连带重画整批曲线。
    final highlights = [
      if (selected != null || adjacent.isNotEmpty)
        for (final stroke in strokes)
          if (stroke.edge.represents(selected) ||
              _nearby(stroke.edge, adjacent))
            stroke,
    ];
    const batchSize = 64;
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var start = 0; start < strokes.length; start += batchSize)
          _edgeChunk(
            ValueKey(('board-edge-chunk', start)),
            strokes.sublist(start, math.min(start + batchSize, strokes.length)),
            colors,
          ),
        if (highlights.isNotEmpty)
          _edgeChunk(
            const ValueKey('board-edge-highlight'),
            highlights,
            colors,
            selected: selected,
            adjacent: adjacent,
          ),
        if (guide != null)
          CustomPaint(painter: _EdgePainter(const [], null, colors, guide)),
      ],
    );
  }

  Widget _edgeChunk(
    Key key,
    List<_Stroke> strokes,
    ColorScheme colors, {
    String? selected,
    Set<String> adjacent = const {},
  }) {
    var bounds = strokes.first.paintBounds;
    for (final stroke in strokes.skip(1)) {
      bounds = bounds.expandToInclude(stroke.paintBounds);
    }
    bounds = bounds.inflate(16);
    return Positioned.fromRect(
      key: key,
      rect: bounds,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _EdgePainter(
            strokes,
            selected,
            colors,
            null,
            origin: bounds.topLeft,
            overview: _overview,
            distant: _distant,
            adjacent: adjacent,
            clipWindow: _edgePaintClip,
          ),
        ),
      ),
    );
  }

  // 近景沿用连线的带余量裁剪区。跨区才更新可见集合，平移不必每帧重建。
  // 节点保留在固定分块里，避免展开列表在相邻节点进出视口时丢失滚动位置。
  Widget _objects(List<_Stroke> strokes, Map<String, Rect> rects) {
    final ownerId = widget.graph.nodeForTarget(widget.selected?.id)?.id;
    final relation = _relation(widget);
    final related = <String>{};
    if (ownerId != null || relation != null) {
      final incident = <String>{
        if (ownerId != null)
          for (final edge in widget.graph.relationsOf(ownerId))
            edge.dependency ? edge.visualId : edge.id,
      };
      for (final stroke in strokes) {
        final edge = stroke.edge;
        if (edge.represents(relation) || _nearby(edge, incident)) {
          related.add(edge.source);
          related.add(edge.target);
        }
      }
      related.remove(ownerId);
    }
    Widget layer(Rect? clip) {
      final selected = widget.selected?.id;
      final owner = widget.graph.nodeForTarget(selected);
      bool include(BoardNode node) =>
          clip == null ||
          clip.overlaps(rects[node.id]!) ||
          node == owner ||
          widget.graph.isExpanded(node.id) ||
          // 多选保留全部坐标。只常驻发起拖动的卡片，防止手势在视口外中断。
          _moving?.anchor == node.id ||
          _wire?.source == node.id;
      if (clip != null) {
        _edgeViews.removeWhere(
          (_, entry) => !entry.selected && !clip.overlaps(entry.bounds),
        );
        _nodeViews.removeWhere((_, entry) => !include(entry.visual.node));
      }
      return Stack(
        children: [
          ..._sceneChunks('labels', [
            for (final stroke in strokes)
              if (_showLabel(stroke.edge) &&
                  (clip == null ||
                      clip.overlaps(stroke.labelBounds) ||
                      stroke.edge.represents(selected)))
                _edgeLabel(stroke),
          ]),
          ..._sceneChunks('nodes', [
            for (final node in widget.graph.nodes)
              include(node)
                  ? _node(node, rects[node.id]!, related.contains(node.id))
                  : null,
          ]),
        ],
      );
    }

    if (!_denseScene) return layer(null);
    return ValueListenableBuilder<Rect?>(
      valueListenable: _edgePaintClip,
      child: _overview ? layer(null) : null,
      builder: (_, clip, overview) => overview ?? layer(clip),
    );
  }

  Iterable<Widget> _sceneChunks(String layer, List<Widget?> views) sync* {
    if (views.length < 256) {
      yield* views.nonNulls;
      return;
    }
    const count = 32;
    for (var start = 0; start < views.length; start += count) {
      final children = views
          .sublist(start, math.min(start + count, views.length))
          .nonNulls.toList();
      if (children.isEmpty) continue;
      yield Positioned.fill(
        key: ValueKey(('board-scene-chunk', layer, start)),
        child: RepaintBoundary(
          child: Stack(children: children),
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
    if (owner == null) return null;
    final rect = rects[owner.id];
    if (rect == null) return null;
    if (!widget.graph.ports.containsKey(source)) {
      final outline = BoardSilhouette.of(owner);
      return _port(rect) -
          Offset(
            outline.inset,
            outline == BoardSilhouette.terminal && !owner.hasPorts ? 11 : 0,
          );
    }
    final y = _visiblePortY(widget.graph, rect, source, _childOffsets);
    return Offset(rect.right - 21, y ?? rect.center.dy);
  }

  Widget _node(BoardNode node, Rect rect, bool related) {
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
      related: related,
      relationCount: widget.graph.relationsOf(node.id).length,
      selectedChild: ownsSelection ? widget.selected?.id : null,
      wireSource: _wire?.source ?? widget.armedSource,
      armed: widget.armedSource == node.id,
      canExpand: node.children.isNotEmpty && widget.onToggleExpanded != null,
      layoutEditable: widget.layoutEditable,
      size: widget.graph.cardSize(node.id),
      overview: _overview && !ownsSelection && !widget.graph.isExpanded(node.id),
      distant: _distant && _manyNodes,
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
        overview: visual.overview,
        distant: visual.distant,
        expanded: visual.expanded,
        fixed: visual.fixed,
        selectedChild: visual.selectedChild,
        selected: visual.selected,
        related: visual.related,
        relationCount: visual.relationCount,
        armed: visual.armed,
        candidate:
            widget.graph.nodeForTarget(visual.wireSource)?.canWireTo(node) ==
            true,
        onTap: () => _selectNode(node),
        onIssues: () => widget.onNodeIssues?.call(node),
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
      if (labels && _showLabel(edge) && stroke.labelBounds.contains(point)) {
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
  final bool overview;
  final bool distant;
  final bool expanded;
  final bool fixed;
  final String? selectedChild;
  final bool selected;
  final bool related;
  final int relationCount;
  final bool armed;
  final bool candidate;
  final VoidCallback onTap;
  final VoidCallback onIssues;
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
    required this.overview,
    required this.distant,
    required this.expanded,
    required this.fixed,
    required this.selectedChild,
    required this.selected,
    required this.related,
    required this.relationCount,
    required this.armed,
    required this.candidate,
    required this.onTap,
    required this.onIssues,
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
    final style = node.styleOf(colors);
    final kind = style.label;
    final outline = BoardSilhouette.of(node);
    final inset = outline.inset;
    final compact = distant && !selected && !armed && !candidate;
    final card = compact && !expanded
        ? _distantCard(theme, kind, needsRepair)
        : Material(
            color: Color.alphaBlend(
              style.accent.withValues(
                alpha: related
                    ? .13
                    : node.dependency
                    ? .07
                    : .025,
              ),
              colors.surface,
            ),
            key: ValueKey('board-shape:${node.id}'),
            animationDuration: Duration.zero,
            shape: BoardNodeBorder(
              outline,
              style.accent,
              side: BorderSide(
                color: selected || armed
                    ? colors.primary
                    : needsRepair
                    ? colors.error
                    : related
                    ? style.accent
                    : candidate
                    ? colors.tertiary
                    : style.accent.withValues(
                        alpha: node.dependency ? .78 : .45,
                      ),
                width: distant && selected
                    ? 12
                    : selected || armed || candidate || related || needsRepair
                    ? 2
                    : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(theme, kind, outline),
                Padding(
                  padding: EdgeInsets.fromLTRB(12 + inset, 0, 12 + inset, 2),
                  child: Text(
                    node.contextLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                if (!overview &&
                    node.modules.isNotEmpty &&
                    cardSize != BoardCardSize.compact)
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
                else if (node.dependency)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Icon(
                          style.icon,
                          key: ValueKey('board-kind:${node.id}'),
                          size: 46,
                          color: style.accent.withValues(alpha: .58),
                        ),
                      ),
                    ),
                  )
                else
                  const Spacer(),
                if (!overview &&
                    cardSize == BoardCardSize.prominent &&
                    !expanded &&
                    node.children.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                    child: Text(
                      '${node.children.where((child) => child.section == BoardSection.port).length} 个端口 · '
                      '${node.children.where((child) => child.section != BoardSection.port).length} 个模块或职责项',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                if (expanded && node.children.isNotEmpty) _children(theme),
                SizedBox(
                  height: node.hasPorts ? BoardNode.portFooterHeight : null,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      12 + inset,
                      0,
                      7 + inset,
                      switch (outline) {
                        BoardSilhouette.chip => 12,
                        BoardSilhouette.terminal when !node.hasPorts => 16,
                        _ => 5,
                      },
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            !node.unique
                                ? '标识重复'
                                : needsRepair
                                ? '待修复 ${node.blockingCount}'
                                : node.dependency
                                ? '$relationCount 条关联'
                                : relationCount > 0
                                ? '$kind · 关联 $relationCount'
                                : kind,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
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
        // 远景不绘制几乎不可读的端口列表，但保留展开状态和滚动位置。
        child: expanded
            ? Stack(
                fit: StackFit.expand,
                children: [
                  Offstage(offstage: compact, child: card),
                  if (compact) _distantCard(theme, kind, needsRepair),
                ],
              )
            : card,
      ),
    );
  }

  // 全图缩到卡片只有几十个像素宽时，突出节点名称、类型和异常状态。
  // 展开和拉线仍走同一组控件；选中后还原卡片内容。
  Widget _distantCard(ThemeData theme, String kind, bool needsRepair) {
    final colors = theme.colorScheme;
    final accent = needsRepair ? colors.error : node.styleOf(colors).accent;
    final outline = BoardSilhouette.of(node);
    return Tooltip(
      message:
          '${node.name} · ${node.id}\n${needsRepair ? '需要修正' : node.contextLabel}',
      child: DecoratedBox(
        key: ValueKey('board-shape:${node.id}'),
        decoration: ShapeDecoration(
          color: Color.alphaBlend(
            accent.withValues(alpha: related ? .3 : .09),
            colors.surfaceContainerHigh,
          ),
          shape: BoardNodeBorder(
            outline,
            accent,
            side: BorderSide(color: accent, width: related ? 9 : 5),
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              left: 14 + outline.inset,
              right: 14 + outline.inset,
              child: Semantics(
                selected: selected,
                child: Text(
                  key: ValueKey('board-node:${node.id}'),
                  node.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                  semanticsLabel:
                      '$kind ${node.name}${needsRepair ? ' 需要修正' : ''}',
                ),
              ),
            ),
            if (fixed)
              const Positioned(
                top: 8,
                left: 8,
                child: Icon(Icons.push_pin_outlined),
              ),
            if (onToggleExpanded != null)
              Positioned(
                top: 5,
                right: 5,
                child: _CardControl(
                  child: IconButton(
                    key: ValueKey('board-expand:${node.id}'),
                    tooltip: expanded ? '折叠 ${node.name}' : '展开 ${node.name}',
                    onPressed: onToggleExpanded,
                    icon: Icon(
                      expanded ? Icons.expand_less : Icons.expand_more,
                    ),
                  ),
                ),
              ),
            if (node.canStartWire)
              Positioned(
                bottom: 5,
                right: 7 + outline.inset,
                child: _connector(colors),
              ),
          ],
        ),
      ),
    );
  }

  Widget _header(
    ThemeData theme,
    String kind,
    BoardSilhouette outline,
  ) => Container(
    key: ValueKey('board-node:${node.id}'),
    color: node.dependency ? Colors.transparent : null,
    padding: EdgeInsets.fromLTRB(
      12 + outline.inset,
      12 + outline.topSpace,
      outline == BoardSilhouette.document ? 30 : 12 + outline.inset,
      6,
    ),
    child: Row(
      children: [
        if (!node.dependency) ...[
          Icon(
            node.styleOf(theme.colorScheme).icon,
            key: ValueKey('board-kind:${node.id}'),
            color: node.styleOf(theme.colorScheme).accent,
            size: 20,
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Semantics(
            selected: selected,
            child: Text(
              node.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: overview
                  ? theme.textTheme.titleLarge
                  : theme.textTheme.titleSmall,
              semanticsLabel: '$kind ${node.name}',
            ),
          ),
        ),
        if (node.issues.isNotEmpty)
          _CardControl(
            child: IconButton(
              key: ValueKey('board-problem:${node.id}'),
              tooltip: [
                node.issues.first.explanation,
                ...node.issues.first.suggestions,
              ].join('\n'),
              onPressed: onIssues,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 30, height: 30),
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: Icon(
                node.blockingCount > 0
                    ? Icons.error_outline
                    : Icons.info_outline,
                size: 17,
                color: node.blockingCount > 0
                    ? theme.colorScheme.error
                    : theme.colorScheme.tertiary,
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
