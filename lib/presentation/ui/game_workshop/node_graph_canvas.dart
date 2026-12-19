import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../data/models/game_project.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import 'node_stage_runtime.dart';
import 'node_workshop_pages.dart';

/// Interactive visual node-graph canvas supporting:
/// - Pan/zoom dot-grid world & auto-fit (`全图` + auto-fit on `联调` split)
/// - Node dragging, typed port drag-to-wire & click-to-wire, edge disconnect
/// - Live execution pulse glow along triggered nodes & bezier paths
/// - Recursive Subgraph drill-in with breadcrumb stack & pack-as-subgraph
/// - Collapsible bottom node inspector with custom JS editor
class NodeGraphCanvasView extends StatefulWidget {
  const NodeGraphCanvasView({
    super.key,
    required this.session,
    required this.artwork,
    required this.onMutate,
    required this.onNavigate,
    this.focusNodeId,
  });

  final GameNodeSession session;
  final ImageProvider Function(String) artwork;
  final VoidCallback onMutate;
  final ValueChanged<NodeWorkshopPage> onNavigate;
  final String? focusNodeId;

  @override
  State<NodeGraphCanvasView> createState() => _NodeGraphCanvasViewState();
}

class _NodeGraphCanvasViewState extends State<NodeGraphCanvasView> {
  static const double _nodeWidth = 224.0;
  static const double _headerHeight = 34.0;
  static const double _portRowHeight = 24.0;

  final List<({String title, GameNodeGraph graph})> _drillStack = [];
  String? _selectedNodeId;
  String? _selectedEdgeId;
  bool _splitLive = false;
  bool _inspectorOpen = true;
  double _zoom = 1.0;
  Offset _pan = const Offset(28, 36);
  Size _viewportSize = const Size(900, 560);
  bool _needsAutoFit = true;

  // Wire dragging state
  ({String nodeId, String portId, NodePortType type, Offset startWorld})? _wireDraft;
  Offset? _wireCursorWorld;

  // Add-node popover anchor
  UiPopoverAnchor? _paletteAnchor;
  final GlobalKey _addBtnKey = GlobalKey();
  final GlobalKey _canvasKey = GlobalKey();

  GameProject get p => widget.session.project;
  GameNodeEngine get e => widget.session.engine;
  GameNodeGraph get _activeGraph =>
      _drillStack.isEmpty ? e.graph : _drillStack.last.graph;

  GameGraphNode? get _selectedNode => _selectedNodeId == null
      ? null
      : _activeGraph.nodeById(_selectedNodeId!);

  @override
  void initState() {
    super.initState();
    _selectedNodeId = widget.focusNodeId ?? _activeGraph.nodes.firstOrNull?.id;
  }

  @override
  void didUpdateWidget(covariant NodeGraphCanvasView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session.project.id != widget.session.project.id) {
      _drillStack.clear();
      _selectedNodeId = _activeGraph.nodes.firstOrNull?.id;
      _selectedEdgeId = null;
      _needsAutoFit = true;
    } else if (widget.focusNodeId != null &&
        widget.focusNodeId != oldWidget.focusNodeId) {
      _drillStack.clear();
      _selectedNodeId = widget.focusNodeId;
      _needsAutoFit = true;
    }
  }

  double _nodeHeight(GameGraphNode node) {
    final rows = math.max(node.kind.inPorts.length, node.kind.outPorts.length);
    return _headerHeight + 28 + math.max(1, rows) * _portRowHeight + 12;
  }

  Offset _portWorldPos(
    GameGraphNode node,
    String portId, {
    required bool output,
  }) {
    final list = output ? node.kind.outPorts : node.kind.inPorts;
    final idx = list.indexWhere((pt) => pt.id == portId);
    final row = idx < 0 ? 0 : idx;
    final x = output ? node.x + _nodeWidth : node.x;
    final y = node.y + _headerHeight + 28 + row * _portRowHeight + 12;
    return Offset(x, y);
  }

  Offset _screenToWorld(Offset local) => (local - _pan) / _zoom;

  void _fitGraphView([Size? overrideSize]) {
    final size = overrideSize ?? _viewportSize;
    if (size.width <= 40 || size.height <= 40 || _activeGraph.nodes.isEmpty) {
      return;
    }
    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;
    for (final n in _activeGraph.nodes) {
      final h = _nodeHeight(n);
      if (n.x < minX) minX = n.x;
      if (n.y < minY) minY = n.y;
      if (n.x + _nodeWidth > maxX) maxX = n.x + _nodeWidth;
      if (n.y + h > maxY) maxY = n.y + h;
    }
    final contentW = math.max(240.0, maxX - minX);
    final contentH = math.max(160.0, maxY - minY);
    const padX = 56.0;
    const padTop = 76.0;
    const padBottom = 56.0;
    final availW = math.max(120.0, size.width - padX * 2);
    final availH = math.max(120.0, size.height - padTop - padBottom);
    final nextZoom = math.min(availW / contentW, availH / contentH).clamp(0.45, 1.15);
    final nextPan = Offset(
      (size.width - contentW * nextZoom) / 2 - minX * nextZoom,
      padTop + (availH - contentH * nextZoom) / 2 - minY * nextZoom,
    );
    setState(() {
      _zoom = nextZoom;
      _pan = nextPan;
      _needsAutoFit = false;
    });
  }

  void _drillInto(GameGraphNode node) {
    if (node.kind != NodePrimitiveKind.subgraph) return;
    node.internal ??= GameNodeGraph(
      nodes: [
        GameGraphNode(id: 'sg_in', kind: NodePrimitiveKind.input, title: '子图入口', x: 50, y: 100),
        GameGraphNode(id: 'sg_out', kind: NodePrimitiveKind.mutate, title: '子图结算', x: 340, y: 100),
      ],
      edges: const [
        GameGraphEdge(id: 'sg_e1', fromNode: 'sg_in', fromPort: 'exec', toNode: 'sg_out', toPort: 'exec', dtype: NodePortType.exec),
      ],
    );
    setState(() {
      _drillStack.add((title: node.title, graph: node.internal!));
      _selectedNodeId = _activeGraph.nodes.firstOrNull?.id;
      _selectedEdgeId = null;
      _needsAutoFit = true;
    });
  }

  void _exitSubgraph(int depth) {
    setState(() {
      if (depth <= 0) {
        _drillStack.clear();
      } else if (depth < _drillStack.length) {
        _drillStack.removeRange(depth, _drillStack.length);
      }
      _selectedNodeId = _activeGraph.nodes.firstOrNull?.id;
      _selectedEdgeId = null;
      _needsAutoFit = true;
    });
  }

  void _addNode(NodePrimitiveKind kind) {
    final centerWorld = _screenToWorld(
      Offset(_viewportSize.width * 0.45, _viewportSize.height * 0.42),
    );
    final offset = (_activeGraph.nodes.length % 5) * 24.0;
    final node = GameGraphNode(
      id: 'n_${const Uuid().v4().substring(0, 8)}',
      kind: kind,
      title: kind.displayName,
      x: centerWorld.dx - _nodeWidth / 2 + offset,
      y: centerWorld.dy - 60 + offset,
      code: kind == NodePrimitiveKind.script
          ? 'function run(ctx) {\n  return { ok: true };\n}'
          : '',
      internal: kind == NodePrimitiveKind.subgraph
          ? GameNodeGraph(
              nodes: [
                GameGraphNode(id: 'sg_in', kind: NodePrimitiveKind.input, title: '子图入口', x: 40, y: 90),
                GameGraphNode(id: 'sg_out', kind: NodePrimitiveKind.mutate, title: '子图输出', x: 320, y: 90),
              ],
              edges: const [
                GameGraphEdge(id: 'sg_e1', fromNode: 'sg_in', fromPort: 'exec', toNode: 'sg_out', toPort: 'exec', dtype: NodePortType.exec),
              ],
            )
          : null,
    );
    setState(() {
      _activeGraph.nodes.add(node);
      _selectedNodeId = node.id;
      _paletteAnchor = null;
    });
    widget.onMutate();
  }

  void _packSelectedSubgraph() {
    final sel = _selectedNode;
    if (sel == null) return;
    final neighborIds = <String>{sel.id};
    for (final edge in _activeGraph.edges) {
      if (edge.fromNode == sel.id) neighborIds.add(edge.toNode);
    }
    final packed = _activeGraph.packSubgraph(
      name: '${sel.title} 封装',
      genre: e.genre.label,
      nodeIds: neighborIds.toList(),
    );
    setState(() {
      e.subgraphs.insert(0, packed.template);
      _selectedNodeId = packed.node.id;
    });
    widget.onMutate();
  }

  void _completeWireAtWorld(Offset worldPos) {
    final draft = _wireDraft;
    if (draft == null) return;
    for (final node in _activeGraph.nodes) {
      if (node.id == draft.nodeId) continue;
      for (final port in node.kind.inPorts) {
        final pos = _portWorldPos(node, port.id, output: false);
        if ((pos - worldPos).distance <= 22.0) {
          final created = _activeGraph.connect(
            fromNode: draft.nodeId,
            fromPort: draft.portId,
            toNode: node.id,
            toPort: port.id,
          );
          if (created != null) {
            widget.onMutate();
          }
          break;
        }
      }
    }
    setState(() {
      _wireDraft = null;
      _wireCursorWorld = null;
    });
  }

  void _hitTestEdge(Offset localPos) {
    final world = _screenToWorld(localPos);
    String? hitId;
    var bestDist = 14.0 / _zoom;
    for (final edge in _activeGraph.edges) {
      final fn = _activeGraph.nodeById(edge.fromNode);
      final tn = _activeGraph.nodeById(edge.toNode);
      if (fn == null || tn == null) continue;
      final p0 = _portWorldPos(fn, edge.fromPort, output: true);
      final p3 = _portWorldPos(tn, edge.toPort, output: false);
      final dx = math.max(54.0, (p3.dx - p0.dx).abs() * 0.45);
      final p1 = Offset(p0.dx + dx, p0.dy);
      final p2 = Offset(p3.dx - dx, p3.dy);
      for (var t = 0.05; t <= 0.95; t += 0.05) {
        final pt = _evalCubic(p0, p1, p2, p3, t);
        final d = (pt - world).distance;
        if (d < bestDist) {
          bestDist = d;
          hitId = edge.id;
        }
      }
    }
    setState(() {
      _selectedEdgeId = hitId;
      if (hitId != null) _selectedNodeId = null;
    });
  }

  static Offset _evalCubic(Offset p0, Offset p1, Offset p2, Offset p3, double t) {
    final u = 1.0 - t;
    return p0 * (u * u * u) +
        p1 * (3 * u * u * t) +
        p2 * (3 * u * t * t) +
        p3 * (t * t * t);
  }

  void _openPalette() {
    final box = _addBtnKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    setState(() {
      _paletteAnchor = UiPopoverAnchor(
        box.localToGlobal(Offset(0, box.size.height + 6)),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: _splitLive ? 6 : 10,
                child: LayoutBuilder(
                  builder: (ctx, box) {
                    final nextSize = Size(box.maxWidth, box.maxHeight);
                    if (_needsAutoFit && nextSize.width > 60 && nextSize.height > 60) {
                      _viewportSize = nextSize;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _fitGraphView(nextSize);
                      });
                    } else {
                      _viewportSize = nextSize;
                    }
                    return _buildCanvasSurface(c);
                  },
                ),
              ),
              if (_splitLive) ...[
                VerticalDivider(width: 1, thickness: 1, color: c.line),
                Expanded(
                  flex: 4,
                  child: Container(
                    color: c.page,
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        Row(
                          children: [
                            UiGlyph(UiGlyphs.play, size: 14, color: c.goldInk),
                            const SizedBox(width: 6),
                            Text(
                              '实时联调预览（点击运行将点亮左侧信号路径）',
                              style: UiText.sans(
                                12,
                                color: c.ink,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        Expanded(
                          child: NodeLiveRuntimeSurface(
                            session: widget.session,
                            artwork: widget.artwork,
                            compact: true,
                            onChanged: () {
                              setState(() {});
                              widget.onMutate();
                            },
                            onOpenWorldline: () =>
                                widget.onNavigate(NodeWorkshopPage.worldline),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (_inspectorOpen && _selectedNode != null)
          _buildBottomInspector(c, _selectedNode!),
      ],
    );
  }

  Widget _buildCanvasSurface(UiColors c) {
    final pulse = widget.session.lastPulse;

    return Listener(
      onPointerSignal: (ev) {
        if (ev is PointerScrollEvent) {
          final factor = ev.scrollDelta.dy > 0 ? 0.90 : 1.11;
          final nextZoom = (_zoom * factor).clamp(0.42, 1.75);
          final focal = ev.localPosition;
          final worldFocal = _screenToWorld(focal);
          setState(() {
            _zoom = nextZoom;
            _pan = focal - worldFocal * nextZoom;
          });
        }
      },
      child: ClipRect(
        key: _canvasKey,
        child: Stack(
          children: [
            // Background dot-grid + pan + edge hit-test
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _hitTestEdge(d.localPosition),
                onPanUpdate: (d) => setState(() => _pan += d.delta),
                child: CustomPaint(
                  painter: _DotGridPainter(
                    pan: _pan,
                    zoom: _zoom,
                    bgColor: c.page,
                    dotColor: c.dark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.09),
                  ),
                ),
              ),
            ),

            // Edges layer (cubic beziers + draft wire)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GraphEdgesPainter(
                    graph: _activeGraph,
                    pan: _pan,
                    zoom: _zoom,
                    colors: c,
                    portPos: _portWorldPos,
                    selectedEdgeId: _selectedEdgeId,
                    pulsedEdgeIds: pulse.edgeIds,
                    draftStart: _wireDraft?.startWorld,
                    draftEnd: _wireCursorWorld,
                    draftType: _wireDraft?.type,
                  ),
                ),
              ),
            ),

            // Screen-space Positioned Nodes Layer (guarantees 100% hit-testing at any pan/zoom/split)
            for (final node in _activeGraph.nodes)
              Positioned(
                left: node.x * _zoom + _pan.dx,
                top: node.y * _zoom + _pan.dy,
                child: Transform.scale(
                  scale: _zoom,
                  alignment: Alignment.topLeft,
                  child: _buildNodeCard(
                    node,
                    c,
                    selected: _selectedNodeId == node.id,
                    pulsed: pulse.nodeIds.contains(node.id),
                  ),
                ),
              ),

            // Top Floating Glass Island (Add Node + Subgraph Breadcrumb + Split Toggle)
            Positioned(
              left: 14,
              right: 14,
              top: 12,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  // Left island: Breadcrumb & Add Node
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: c.card.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: c.border),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: c.dark ? 0.35 : 0.08,
                          ),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        UiPopover(
                          anchor: _paletteAnchor,
                          onDismiss: () => setState(() => _paletteAnchor = null),
                          builder: (_) => _buildAddPalette(c),
                          child: UiBtn(
                            key: _addBtnKey,
                            tone: UiBtnTone.solid,
                            size: UiBtnSize.small,
                            onTap: _openPalette,
                            children: const [
                              UiGlyph(UiGlyphs.plus, size: 13),
                              Text('添加节点'),
                            ],
                          ),
                        ),
                        const SizedBox(width: 4),
                        UiPressable(
                          key: const Key('graph-breadcrumb-root'),
                          onTap: _drillStack.isEmpty
                              ? null
                              : () => _exitSubgraph(0),
                          builder: (_, hover) => Text(
                            '节点画布',
                            style: UiText.sans(
                              12.5,
                              color: _drillStack.isEmpty
                                  ? c.ink
                                  : (hover ? c.goldInk : c.muted),
                              weight: _drillStack.isEmpty
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                        for (var i = 0; i < _drillStack.length; i++) ...[
                          Text(' / ', style: UiText.sans(12, color: c.faint)),
                          UiPressable(
                            onTap: i == _drillStack.length - 1
                                ? null
                                : () => _exitSubgraph(i + 1),
                            builder: (_, hover) => Text(
                              _drillStack[i].title,
                              style: UiText.sans(
                                12.5,
                                color: i == _drillStack.length - 1
                                    ? c.goldInk
                                    : (hover ? c.ink : c.muted),
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        if (_drillStack.isNotEmpty) ...[
                          const SizedBox(width: 4),
                          UiBtn(
                            key: const Key('graph-exit-subgraph'),
                            tone: UiBtnTone.ghost,
                            size: UiBtnSize.small,
                            onTap: () => _exitSubgraph(_drillStack.length - 1),
                            children: const [
                              UiGlyph(UiGlyphs.arrowLeft, size: 12),
                              Text('返回上级'),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Right island: Split toggle & edge delete
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: c.card.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: c.border),
                    ),
                    child: Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (_selectedEdgeId != null)
                          UiBtn(
                            tone: UiBtnTone.ghost,
                            size: UiBtnSize.small,
                            onTap: () {
                              setState(() {
                                _activeGraph.disconnect(_selectedEdgeId!);
                                _selectedEdgeId = null;
                              });
                              widget.onMutate();
                            },
                            children: [
                              UiGlyph(UiGlyphs.trash, size: 13, color: c.error),
                              Text('断开连线', style: TextStyle(color: c.error)),
                            ],
                          ),
                        UiSegmented<bool>(
                          values: const [false, true],
                          selected: _splitLive,
                          labelOf: (v) => v ? '联调' : '画布',
                          onChanged: (v) {
                            setState(() {
                              _splitLive = v;
                              _needsAutoFit = true;
                            });
                          },
                          height: 28,
                        ),
                        UiIconBox(
                          glyph: _inspectorOpen
                              ? UiGlyphs.chevronDown
                              : UiGlyphs.chevronUp,
                          tooltip: _inspectorOpen ? '收起节点属性栏' : '展开节点属性栏',
                          onTap: () =>
                              setState(() => _inspectorOpen = !_inspectorOpen),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Bottom-Right Floating Zoom Pill
            Positioned(
              right: 14,
              bottom: 14,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  color: c.card.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: c.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    UiIconBox(
                      glyph: UiGlyphs.minus,
                      tooltip: '缩小',
                      onTap: () => setState(
                        () => _zoom = (_zoom * 0.85).clamp(0.42, 1.75),
                      ),
                    ),
                    Text(
                      '${(_zoom * 100).round()}%',
                      style: UiText.mono(11, color: c.muted),
                    ),
                    UiIconBox(
                      glyph: UiGlyphs.plus,
                      tooltip: '放大',
                      onTap: () => setState(
                        () => _zoom = (_zoom * 1.15).clamp(0.42, 1.75),
                      ),
                    ),
                    UiBtn(
                      key: const Key('graph-fit-all'),
                      tone: UiBtnTone.ghost,
                      size: UiBtnSize.small,
                      onTap: _fitGraphView,
                      children: const [Text('全图')],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNodeCard(
    GameGraphNode node,
    UiColors c, {
    required bool selected,
    required bool pulsed,
  }) {
    final groupCol = NodeWorkshopPalette.groupColor(node.kind.group, c);
    final rows = math.max(node.kind.inPorts.length, node.kind.outPorts.length);
    final cardH = _nodeHeight(node);

    return Listener(
      onPointerDown: (_) => setState(() {
        _selectedNodeId = node.id;
        _selectedEdgeId = null;
      }),
      child: GestureDetector(
        key: ValueKey('graph-node-${node.id}'),
        onDoubleTap: node.kind == NodePrimitiveKind.subgraph
            ? () => _drillInto(node)
            : null,
        child: Container(
        width: _nodeWidth,
        height: cardH,
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            width: selected ? 1.8 : 1.0,
            color: selected
                ? c.goldInk
                : pulsed
                ? groupCol
                : c.border,
          ),
          boxShadow: [
            BoxShadow(
              color: pulsed
                  ? groupCol.withValues(alpha: 0.30)
                  : Colors.black.withValues(alpha: c.dark ? 0.36 : 0.08),
              blurRadius: pulsed ? 18 : 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Draggable Header
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (d) {
                    setState(() {
                      node.x += d.delta.dx / _zoom;
                      node.y += d.delta.dy / _zoom;
                      _selectedNodeId = node.id;
                    });
                  },
                  onPanEnd: (_) => widget.onMutate(),
                  child: Container(
                    height: _headerHeight,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: groupCol.withValues(alpha: c.dark ? 0.14 : 0.10),
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(9),
                      ),
                      border: Border(bottom: BorderSide(color: c.line)),
                    ),
                    child: Row(
                      spacing: 6,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: groupCol,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            node.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.sans(
                              12,
                              color: c.ink,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          node.kind.shortLabel,
                          style: UiText.mono(10, color: groupCol),
                        ),
                      ],
                    ),
                  ),
                ),
                // Summary strip
                SizedBox(
                  height: 28,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        node.summary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.mono(10.5, color: c.muted),
                      ),
                    ),
                  ),
                ),
                // Port rows
                for (var r = 0; r < math.max(1, rows); r++)
                  SizedBox(
                    height: _portRowHeight,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          if (r < node.kind.inPorts.length)
                            Text(
                              node.kind.inPorts[r].label,
                              style: UiText.sans(11, color: c.muted),
                            ),
                          const Spacer(),
                          if (r < node.kind.outPorts.length)
                            Text(
                              node.kind.outPorts[r].label,
                              style: UiText.sans(11, color: c.muted),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),

            // Centered 12px Input Port Pins (Left Edge)
            for (var r = 0; r < node.kind.inPorts.length; r++)
              Positioned(
                left: -6,
                top: _headerHeight + 28 + r * _portRowHeight + 6,
                child: _portPin(
                  node: node,
                  port: node.kind.inPorts[r],
                  output: false,
                  colors: c,
                ),
              ),

            // Centered 12px Output Port Pins (Right Edge)
            for (var r = 0; r < node.kind.outPorts.length; r++)
              Positioned(
                right: -6,
                top: _headerHeight + 28 + r * _portRowHeight + 6,
                child: _portPin(
                  node: node,
                  port: node.kind.outPorts[r],
                  output: true,
                  colors: c,
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _portPin({
    required GameGraphNode node,
    required NodePortDef port,
    required bool output,
    required UiColors colors,
  }) {
    final pinColor = NodeWorkshopPalette.portColor(port.type, colors);
    final isCompatibleTarget = !output &&
        _wireDraft != null &&
        _wireDraft!.nodeId != node.id &&
        _wireDraft!.type == port.type;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: output
          ? (_) {
              final start = _portWorldPos(node, port.id, output: true);
              setState(() {
                _wireDraft = (
                  nodeId: node.id,
                  portId: port.id,
                  type: port.type,
                  startWorld: start,
                );
                _wireCursorWorld = start;
              });
            }
          : null,
      onPanUpdate: output
          ? (d) {
              if (_wireCursorWorld == null) return;
              setState(() {
                _wireCursorWorld = _wireCursorWorld! + (d.delta / _zoom);
              });
            }
          : null,
      onPanEnd: output
          ? (_) {
              if (_wireCursorWorld != null) {
                _completeWireAtWorld(_wireCursorWorld!);
              }
            }
          : null,
      child: Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isCompatibleTarget ? pinColor : colors.card,
          border: Border.all(
            width: isCompatibleTarget ? 2.5 : 2.0,
            color: pinColor,
          ),
        ),
      ),
    );
  }

  Widget _buildAddPalette(UiColors c) {
    const groups = [
      ('event', '事件与时钟'),
      ('data', '数据、分支与随机'),
      ('render', '画面与交互输出'),
      ('ext', 'AI、脚本与子图封装'),
    ];
    return UiPopoverSurface(
      width: 310,
      padding: const EdgeInsets.all(10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 420),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              for (final (gKey, gTitle) in groups) ...[
                Text(
                  gTitle,
                  style: UiText.sans(11, color: c.muted, weight: FontWeight.w600),
                ),
                for (final kind in NodePrimitiveKind.values.where(
                  (k) => k.group == gKey,
                ))
                  UiPressable(
                    onTap: () => _addNode(kind),
                    builder: (_, hover) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: hover ? c.hover : c.panel,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: c.line),
                      ),
                      child: Row(
                        spacing: 8,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: NodeWorkshopPalette.groupColor(gKey, c),
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 2,
                              children: [
                                Text(
                                  kind.displayName,
                                  style: UiText.sans(
                                    12.5,
                                    color: c.ink,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  kind.description,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: UiText.sans(11, color: c.muted),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomInspector(UiColors c, GameGraphNode node) {
    return Container(
      height: node.kind == NodePrimitiveKind.script ? 210 : 148,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: c.card,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          // Left column: Title + Summary
          SizedBox(
            width: 300,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Row(
                    spacing: 8,
                    children: [
                      NodeTagPill(
                        label: node.kind.displayName,
                        color: NodeWorkshopPalette.groupColor(node.kind.group, c),
                      ),
                      Text(
                        node.id,
                        style: UiText.mono(11, color: c.faint),
                      ),
                    ],
                  ),
                  StudioTextField(
                    key: ValueKey('node-title-${node.id}'),
                    initialValue: node.title,
                    hint: '节点标题',
                    onChanged: (v) {
                      node.title = v;
                      setState(() {});
                      widget.onMutate();
                    },
                  ),
                  StudioTextField(
                    key: ValueKey('node-summary-${node.id}'),
                    initialValue: node.summary,
                    hint: '摘要说明',
                    onChanged: (v) {
                      node.summary = v;
                      setState(() {});
                      widget.onMutate();
                    },
                  ),
                ],
              ),
            ),
          ),

          // Middle column: JS Script Editor OR Subgraph / Quick Asset Jumps
          Expanded(
            child: node.kind == NodePrimitiveKind.script
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      Row(
                        children: [
                          Text(
                            '自定义 JS 节点逻辑${node.hook.isNotEmpty ? " (Hook: ${node.hook})" : ""}',
                            style: UiText.sans(
                              12,
                              color: c.ink,
                              weight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '沙盒执行 · 语法将随诊断实时校验',
                            style: UiText.sans(11, color: c.muted),
                          ),
                        ],
                      ),
                      Expanded(
                        child: StudioTextField(
                          key: ValueKey('node-code-${node.id}'),
                          initialValue: node.code,
                          hint: 'function run(ctx) { return {}; }',
                          minLines: 4,
                          maxLines: 8,
                          onChanged: (v) {
                            node.code = v;
                            widget.onMutate();
                          },
                        ),
                      ),
                    ],
                  )
                : SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        Text(
                          '节点说明与资产跳转',
                          style: UiText.sans(
                            12,
                            color: c.ink,
                            weight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          node.kind.description,
                          style: UiText.sans(12, color: c.muted, height: 1.5),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            if (node.kind == NodePrimitiveKind.subgraph)
                              UiBtn(
                                key: const Key('inspector-drill-subgraph'),
                                tone: UiBtnTone.solid,
                                size: UiBtnSize.small,
                                onTap: () => _drillInto(node),
                                children: const [
                                  UiGlyph(UiGlyphs.layers, size: 13),
                                  Text('钻入内部子图'),
                                ],
                              ),
                            UiBtn(
                              tone: UiBtnTone.ghost,
                              size: UiBtnSize.small,
                              onTap: _packSelectedSubgraph,
                              children: const [
                                UiGlyph(UiGlyphs.stack, size: 13),
                                Text('打包为可复用子图'),
                              ],
                            ),
                            UiBtn(
                              tone: UiBtnTone.ghost,
                              size: UiBtnSize.small,
                              onTap: () =>
                                  widget.onNavigate(NodeWorkshopPage.stage),
                              children: const [Text('打开舞台与声场')],
                            ),
                            UiBtn(
                              tone: UiBtnTone.ghost,
                              size: UiBtnSize.small,
                              onTap: () =>
                                  widget.onNavigate(NodeWorkshopPage.assetTables),
                              children: const [Text('打开数据与道具')],
                            ),
                            if (_activeGraph.nodes.length > 1)
                              UiBtn(
                                tone: UiBtnTone.ghost,
                                size: UiBtnSize.small,
                                onTap: () {
                                  setState(() {
                                    _activeGraph.removeNode(node.id);
                                    _selectedNodeId =
                                        _activeGraph.nodes.firstOrNull?.id;
                                  });
                                  widget.onMutate();
                                },
                                children: [
                                  UiGlyph(UiGlyphs.trash, size: 13, color: c.error),
                                  Text('删除节点', style: TextStyle(color: c.error)),
                                ],
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _DotGridPainter extends CustomPainter {
  const _DotGridPainter({
    required this.pan,
    required this.zoom,
    required this.bgColor,
    required this.dotColor,
  });

  final Offset pan;
  final double zoom;
  final Color bgColor;
  final Color dotColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = bgColor);
    final step = (24.0 * zoom).clamp(12.0, 48.0);
    final ox = pan.dx % step;
    final oy = pan.dy % step;
    final paint = Paint()..color = dotColor;
    for (double x = ox; x < size.width; x += step) {
      for (double y = oy; y < size.height; y += step) {
        canvas.drawCircle(Offset(x, y), 1.1, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGridPainter oldDelegate) =>
      oldDelegate.pan != pan ||
      oldDelegate.zoom != zoom ||
      oldDelegate.bgColor != bgColor ||
      oldDelegate.dotColor != dotColor;
}

class _GraphEdgesPainter extends CustomPainter {
  const _GraphEdgesPainter({
    required this.graph,
    required this.pan,
    required this.zoom,
    required this.colors,
    required this.portPos,
    this.selectedEdgeId,
    required this.pulsedEdgeIds,
    this.draftStart,
    this.draftEnd,
    this.draftType,
  });

  final GameNodeGraph graph;
  final Offset pan;
  final double zoom;
  final UiColors colors;
  final Offset Function(GameGraphNode, String, {required bool output}) portPos;
  final String? selectedEdgeId;
  final Set<String> pulsedEdgeIds;
  final Offset? draftStart;
  final Offset? draftEnd;
  final NodePortType? draftType;

  Offset _toScreen(Offset w) => w * zoom + pan;

  void _drawBezier(
    Canvas canvas,
    Offset startWorld,
    Offset endWorld,
    Paint paint,
  ) {
    final p0 = _toScreen(startWorld);
    final p3 = _toScreen(endWorld);
    final dx = math.max(46.0 * zoom, (p3.dx - p0.dx).abs() * 0.45);
    final path = Path()
      ..moveTo(p0.dx, p0.dy)
      ..cubicTo(p0.dx + dx, p0.dy, p3.dx - dx, p3.dy, p3.dx, p3.dy);
    canvas.drawPath(path, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final edge in graph.edges) {
      final fn = graph.nodeById(edge.fromNode);
      final tn = graph.nodeById(edge.toNode);
      if (fn == null || tn == null) continue;
      final start = portPos(fn, edge.fromPort, output: true);
      final end = portPos(tn, edge.toPort, output: false);
      final base = NodeWorkshopPalette.portColor(edge.dtype, colors);
      final isSel = edge.id == selectedEdgeId;
      final isPulsed = pulsedEdgeIds.contains(edge.id);

      if (isPulsed || isSel) {
        _drawBezier(
          canvas,
          start,
          end,
          Paint()
            ..color = base.withValues(alpha: 0.28)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 6.5
            ..strokeCap = StrokeCap.round,
        );
      }
      _drawBezier(
        canvas,
        start,
        end,
        Paint()
          ..color = isSel
              ? colors.goldInk
              : base.withValues(alpha: isPulsed ? 1.0 : 0.72)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSel || isPulsed ? 2.6 : 1.9
          ..strokeCap = StrokeCap.round,
      );
    }

    if (draftStart != null && draftEnd != null && draftType != null) {
      _drawBezier(
        canvas,
        draftStart!,
        draftEnd!,
        Paint()
          ..color = NodeWorkshopPalette.portColor(draftType!, colors)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GraphEdgesPainter oldDelegate) => true;
}
