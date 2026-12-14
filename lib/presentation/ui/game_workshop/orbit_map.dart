import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/orbit_style.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_text.dart';
import 'visit_tree.dart';
import 'visit_routes.dart';

/// Uses only visited nodes. View transforms and folding never move a saved game.
class OrbitMap<T extends Object> extends StatefulWidget {
  const OrbitMap({
    super.key,
    required this.tree,
    this.actions,
    this.image,
    this.stamp,
    this.heading,
  });
  final VisitTree<T> tree;
  final OrbitActions? actions;
  final Widget? Function(T id, {required bool thumbnail})? image;
  final String Function(T id)? stamp;
  final String? heading;
  @override
  State<OrbitMap<T>> createState() => _OrbitMapState<T>();
}

class _OrbitMapState<T extends Object> extends State<OrbitMap<T>> {
  VisitTree<T> get tree => widget.tree;
  late OrbitStyle style = widget.actions?.read() ?? const OrbitStyle();
  OrbitStyle? draft;
  bool list = false;
  late bool fold = tree.rows.length > 75;
  _Orbits<T>? chart;
  @override
  void didUpdateWidget(OrbitMap<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tree.rows != tree.rows ||
        oldWidget.tree.current != tree.current ||
        oldWidget.tree.head != tree.head) {
      chart = null;
    }
  }

  double zoom = 1, startScale = 1;
  Offset pan = Offset.zero;
  Size? _viewSize;
  T? hover;
  final _focus = FocusNode();
  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _center() {
    pan = Offset.zero;
    hover = null;
    zoom = 1;
  }

  Widget _toolbar() {
    final l = context.l10n;
    Widget button(String glyph, String title, VoidCallback onTap) => UiBtn(
      tone: UiBtnTone.ghost,
      size: UiBtnSize.normal,
      tooltip: title,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      children: [UiGlyph(glyph, size: 15)],
    );
    void scale(double multiplier) =>
        setState(() => zoom = (zoom * multiplier).clamp(.42, 1.85));
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 4,
        children: [
          button(
            list ? UiGlyphs.spark : UiGlyphs.list,
            list ? l.gwMap : l.gwList,
            () => setState(() {
              list = !list;
              _center();
            }),
          ),
          if (!list) ...[
            button(
              fold ? UiGlyphs.expand : UiGlyphs.layers,
              fold ? l.gwUnfold : l.gwFolds,
              () => setState(() {
                fold = !fold;
                chart = null;
                _center();
              }),
            ),
            button(UiGlyphs.minus, l.tools_zoomOut, () => scale(1 / 1.2)),
            button(UiGlyphs.plus, l.tools_zoomIn, () => scale(1.2)),
            button(UiGlyphs.pin, l.gwLocate, () => setState(_center)),
            button(
              UiGlyphs.palette,
              l.gwSkin,
              () => setState(() => draft = style),
            ),
          ],
        ],
      ),
    );
  }

  Widget _settings(OrbitStyle value) {
    final c = context.ui, l = context.l10n, actions = widget.actions;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 4,
          runSpacing: 3,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final dir in OrbitDirection.values)
              UiBtn(
                key: ValueKey('orbit-${dir.name}'),
                tooltip: l.gwDirection,
                tone: dir == value.direction
                    ? UiBtnTone.accent
                    : UiBtnTone.ghost,
                size: UiBtnSize.small,
                onTap: () => setState(() {
                  draft = OrbitStyle(direction: dir, rgb: value.rgb);
                  _center();
                }),
                children: [
                  UiGlyph(switch (dir) {
                    OrbitDirection.down => UiGlyphs.arrowDown,
                    OrbitDirection.up => UiGlyphs.arrowUp,
                    OrbitDirection.left => UiGlyphs.arrowLeft,
                    OrbitDirection.right => UiGlyphs.arrowRight,
                  }),
                ],
              ),
            for (final rgb in const [0xd5ae73, 0x70b8ae, 0x929ae2, 0xe28786])
              UiPressable(
                onTap: () => setState(
                  () =>
                      draft = OrbitStyle(direction: value.direction, rgb: rgb),
                ),
                builder: (ctx, hover) => Semantics(
                  label: l.gwMarkers,
                  selected: rgb == value.rgb,
                  child: Container(
                    width: 22,
                    height: 22,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: rgb == value.rgb || hover
                            ? c.ink
                            : Colors.transparent,
                      ),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0xff000000 | rgb),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (actions != null) ...[
              UiIconButton(
                glyph: UiGlyphs.download,
                tooltip: l.common_import,
                onPressed: () async {
                  final incoming = await actions.loadFile();
                  if (mounted && incoming != null) {
                    setState(() {
                      draft = incoming;
                      _center();
                    });
                  }
                },
              ),
              UiIconButton(
                glyph: UiGlyphs.upload,
                tooltip: l.common_export,
                onPressed: () => actions.saveFile(value),
              ),
            ],
            UiBtn(
              size: UiBtnSize.small,
              tone: UiBtnTone.ghost,
              onTap: () => setState(() {
                draft = const OrbitStyle();
                _center();
              }),
              children: [Text(l.common_reset)],
            ),
            UiBtn(
              size: UiBtnSize.small,
              tone: UiBtnTone.ghost,
              onTap: () => setState(() {
                draft = null;
                _center();
              }),
              children: [Text(l.common_cancel)],
            ),
            UiBtn(
              size: UiBtnSize.small,
              tone: UiBtnTone.solid,
              onTap: () {
                actions?.save(value);
                setState(() {
                  style = value;
                  draft = null;
                });
              },
              children: [Text(l.common_apply)],
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final value = draft ?? style;
    final ink = Color(0xff000000 | value.rgb);
    final tint = c.dark ? ink : Color.lerp(ink, Colors.black, .38)!;
    final routes = (chart ??= _Orbits(tree, fold));
    final tray = DecoratedBox(
      decoration: BoxDecoration(
        color: c.panel.withValues(alpha: .92),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: c.line),
        boxShadow: const [BoxShadow(color: Color(0x10000000), blurRadius: 12)],
      ),
      child: Padding(
        padding: EdgeInsets.all(draft == null ? 4 : 9),
        child: draft == null ? _toolbar() : _settings(draft!),
      ),
    );
    if (list) {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: Align(alignment: Alignment.centerLeft, child: tray),
          ),
          Expanded(child: tree),
        ],
      );
    }
    return LayoutBuilder(
      builder: (_, bounds) {
        final compact = bounds.maxWidth < 460 || bounds.maxHeight < 365;
        final heading = widget.heading != null && !compact;
        return Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-.07, -.18),
                  radius: 1,
                  colors: c.dark
                      ? const [
                          Color(0xff182f38),
                          Color(0xff0c161c),
                          Color(0xff090f14),
                        ]
                      : const [
                          Color(0xfffffdf7),
                          Color(0xfff5f1e8),
                          Color(0xffede9e0),
                        ],
                ),
              ),
              child: RepaintBoundary(child: CustomPaint(painter: _Dust(tint))),
            ),
            Positioned.fill(
              top: heading ? 76 : 0,
              bottom: compact ? 54 : 68,
              child: LayoutBuilder(
                builder: (_, view) => _graph(view.biggest, routes, tint),
              ),
            ),
            if (heading)
              Positioned(
                left: 26,
                top: 21,
                right: 26,
                child: IgnorePointer(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.heading!,
                        style: UiText.sans(
                          16,
                          color: c.ink,
                          weight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '${tree.rows.length} ${context.l10n.gwVisited}     /     ${routes.index.leaves} ${context.l10n.gwRouteCount}',
                        style: UiText.sans(12, color: c.muted),
                      ),
                    ],
                  ),
                ),
              ),
            if (hover case final id?
                when !compact &&
                    tree.current != id &&
                    draft == null &&
                    routes.index.byId.containsKey(id))
              Positioned(
                top: 16,
                right: 16,
                width: 256,
                child: IgnorePointer(child: _preview(routes.index.byId[id]!)),
              ),
            Positioned(
              left: compact ? 8 : 20,
              right: compact ? 8 : 20,
              bottom: compact ? 9 : 20,
              child: Align(
                alignment: Alignment.bottomLeft,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: draft == null ? 260 : 472,
                    maxHeight: math.max(44, bounds.maxHeight - 15),
                  ),
                  child: draft == null
                      ? tray
                      : SingleChildScrollView(child: tray),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _preview(VisitRow<T> row) {
    final c = context.ui;
    final art = widget.image?.call(row.id, thumbnail: false);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.panel,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [BoxShadow(color: Color(0x20000000), blurRadius: 22)],
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 7,
          children: [
            if (art != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: AspectRatio(aspectRatio: 2.1, child: art),
              ),
            if (row.note.isNotEmpty || widget.stamp != null)
              Text(
                [
                  if (widget.stamp != null) widget.stamp!(row.id),
                  row.note,
                ].join('  '),
                style: UiText.sans(11, color: c.goldInk),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            Text(
              row.title,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: UiText.sans(13, color: c.ink),
            ),
            if (row.action.isNotEmpty)
              Text(
                row.action,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(12, color: c.muted),
              ),
          ],
        ),
      ),
    );
  }

  Widget _graph(Size size, _Orbits<T> chart, Color tint) {
    // Drag offsets are local to the previous map area. Keep scale and selection.
    if (_viewSize != size) {
      _viewSize = size;
      pan = Offset.zero;
      hover = null;
    }
    final c = context.ui, value = draft ?? style;
    final vertical =
        value.direction == OrbitDirection.down ||
        value.direction == OrbitDirection.up;
    final sign =
        value.direction == OrbitDirection.up ||
            value.direction == OrbitDirection.left
        ? -1
        : 1;
    final lane = (vertical ? 164 : 155) * zoom;
    final depth = (vertical ? 146 : 170) * zoom;
    Offset point(T id) {
      final x = chart.lanes[id]! * lane, y = chart.depth[id]! * depth * sign;
      return vertical ? Offset(x, y) : Offset(y, x);
    }

    final focus = point(tree.current);
    final markerScale = zoom.clamp(.52, 1.25);
    double origin(double length, double target, double end, double margin) {
      final low = math.min(0.0, end), high = math.max(0.0, end);
      if (high - low + margin * 2 <= length) {
        return length / 2 - (high + low) / 2;
      }
      return (length / 2 - target).clamp(length - margin - high, margin - low);
    }

    final maxDepth = chart.maxDepth * depth * sign,
        maxLane = chart.maxLane * lane;
    final center =
        Offset(
          origin(
            size.width,
            focus.dx,
            vertical ? maxLane : maxDepth,
            83 * markerScale,
          ),
          origin(
                size.height,
                focus.dy,
                vertical ? maxDepth : maxLane,
                math.min(size.height / 2, 69 * markerScale),
              ) -
              24 * markerScale,
        ) +
        pan;
    final view = (Offset.zero & size).inflate(115);
    final lines = <(Offset, Offset, bool)>[];
    final gaps = <Offset, ({int count, T via})>{};
    final positions = <T, Offset>{};
    final lo =
        ((vertical ? view.top - center.dy : view.left - center.dx) /
        (depth * sign));
    final hi =
        ((vertical ? view.bottom - center.dy : view.right - center.dx) /
        (depth * sign));
    final start = math.max(0, math.min(lo, hi).floor());
    final end = math.min(chart.maxDepth, math.max(lo, hi).ceil());
    for (var level = start; level <= end; level++) {
      for (final id in chart.levels[level]) {
        final b = center + point(id);
        if (view.contains(b)) positions[id] = b;
        final parent = chart.parents[id];
        if (parent == null) continue;
        final a = center + point(parent);
        if (!view.overlaps(Rect.fromPoints(a, b).inflate(2))) continue;
        lines.add((a, b, chart.path.contains(id)));
        if (chart.skips[id] case final gap?) {
          gaps[(a + b) / 2 + (vertical ? Offset(0, 25 * zoom) : Offset.zero)] =
              (count: gap, via: id);
        }
      }
    }
    void move(int delta) {
      final ids = chart.order;
      final next =
          ids[(ids.indexOf(tree.current) + delta).clamp(0, ids.length - 1)];
      setState(_center);
      tree.select(next);
      _focus.requestFocus();
    }

    return CallbackShortcuts(
      bindings: {
        SingleActivator(
          vertical
              ? LogicalKeyboardKey.arrowDown
              : LogicalKeyboardKey.arrowRight,
        ): () => move(
          value.direction == OrbitDirection.up ||
                  value.direction == OrbitDirection.left
              ? -1
              : 1,
        ),
        SingleActivator(
          vertical ? LogicalKeyboardKey.arrowUp : LogicalKeyboardKey.arrowLeft,
        ): () => move(
          value.direction == OrbitDirection.up ||
                  value.direction == OrbitDirection.left
              ? 1
              : -1,
        ),
      },
      child: Focus(
        focusNode: _focus,
        child: Listener(
          onPointerSignal: (event) {
            if (event is PointerScrollEvent) {
              setState(
                () => zoom = (zoom * math.exp(-event.scrollDelta.dy / 650))
                    .clamp(.42, 1.85),
              );
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onScaleStart: (_) {
              startScale = zoom;
              _focus.requestFocus();
            },
            onScaleUpdate: (e) => setState(() {
              zoom = (startScale * e.scale).clamp(.42, 1.85);
              pan += e.focalPointDelta;
            }),
            child: ClipRect(
              child: CustomPaint(
                painter: _Sky(
                  lines,
                  tint,
                  c.dark ? const Color(0xff51626a) : c.strong,
                  vertical,
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    for (final e in positions.entries)
                      _node(
                        chart.index.byId[e.key]!,
                        e.value,
                        tint,
                        c,
                        chart.path.contains(e.key),
                      ),
                    for (final e in gaps.entries)
                      Positioned(
                        left: e.key.dx - 26,
                        top: e.key.dy - 13,
                        width: 52,
                        child: UiBtn(
                          size: UiBtnSize.small,
                          tooltip:
                              '${context.l10n.common_expand} · ${e.value.count}',
                          onTap: () {
                            setState(() {
                              fold = false;
                              this.chart = null;
                              _center();
                            });
                            tree.select(chart.index.byId[e.value.via]!.parent!);
                          },
                          children: [Text('+${e.value.count}')],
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

  Widget _node(VisitRow<T> row, Offset pos, Color tint, UiColors c, bool path) {
    final selected = row.id == tree.current, current = row.id == tree.head;
    final active = selected || hover == row.id;
    final scale = zoom.clamp(.52, 1.25);
    final size = (active || current ? 50 : 43) * scale;
    final width = 146 * scale,
        art = widget.image?.call(row.id, thumbnail: true);
    final stamp = widget.stamp?.call(row.id) ?? '';
    final note = row.note.isNotEmpty
        ? row.note
        : stamp.isNotEmpty
        ? stamp
        : row.action;
    final bg = c.dark ? const Color(0xff101e24) : const Color(0xfff6f1e6);
    return Positioned(
      key: ValueKey(row.id),
      left: pos.dx - width / 2,
      top: pos.dy - size / 2,
      width: width,
      child: MouseRegion(
        onEnter: (_) => setState(() => hover = row.id),
        onExit: (_) {
          if (hover == row.id) setState(() => hover = null);
        },
        child: UiPressable(
          key: ValueKey('orbit-node-${row.id}'),
          onTap: () {
            pan = Offset.zero;
            tree.select(row.id);
            _focus.requestFocus();
          },
          builder: (ctx, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  if (current)
                    Positioned.fill(
                      child: Transform.scale(
                        scale: 1.18,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: tint.withValues(alpha: .5),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Container(
                    width: size,
                    height: size,
                    padding: EdgeInsets.all(3 * scale),
                    decoration: BoxDecoration(
                      color: bg,
                      shape: BoxShape.circle,
                      border: Border.all(
                        width: active ? 1.6 : 1,
                        color: active || current || path
                            ? tint
                            : c.muted.withValues(alpha: .68),
                      ),
                      boxShadow: active || current
                          ? [
                              BoxShadow(
                                color: tint.withValues(alpha: .25),
                                blurRadius: 20,
                                spreadRadius: 1,
                              ),
                            ]
                          : null,
                    ),
                    child: ClipOval(
                      child:
                          art ??
                          Center(
                            child: UiGlyph(
                              current ? UiGlyphs.star : UiGlyphs.spark,
                              size: 17 * scale,
                              color: path || active ? tint : c.muted,
                            ),
                          ),
                    ),
                  ),
                  if (row.note.isNotEmpty)
                    Positioned(
                      top: 0,
                      right: -5,
                      child: Transform.rotate(
                        angle: math.pi / 4,
                        child: Container(
                          width: 12 * scale,
                          height: 12 * scale,
                          decoration: BoxDecoration(
                            color: tint,
                            border: Border.all(color: bg, width: 1.3),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (zoom >= .64 || active || current) ...[
                SizedBox(height: 12 * scale),
                Text(
                  row.title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(
                    13 * scale,
                    color: active
                        ? tint
                        : path
                        ? c.ink
                        : c.muted,
                    weight: active || path ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
                if (note.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: 5 * scale),
                    child: Text(
                      note,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        11.5 * scale,
                        color: row.note.isNotEmpty || stamp.isNotEmpty && path
                            ? tint
                            : c.muted,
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
}

/// Layout is independent of the viewport. Panning does not rebuild the tree
/// or re-read the thumbnail of a visit outside the visible area.
class _Orbits<T extends Object> {
  _Orbits(VisitTree<T> tree, bool fold) : index = VisitRoutes(tree.rows) {
    path.addAll(index.path(tree.head));
    final pending = [
      for (final id in index.children[null]!.reversed)
        (id: id, parent: null as T?, skip: 0),
    ];
    while (pending.isNotEmpty) {
      final (:id, :parent, :skip) = pending.removeLast();
      final row = index.byId[id]!;
      final next = index.children[id] ?? <T>[];
      final keep =
          !fold ||
          id == tree.head ||
          id == tree.current ||
          row.note.isNotEmpty ||
          parent == null ||
          next.length != 1 ||
          index.children[row.parent]!.length != 1;
      if (keep) {
        order.add(id);
        parents[id] = parent;
        depth[id] = (depth[parent] ?? -1) + 1;
        maxDepth = math.max(depth[id]!, maxDepth);
        if (depth[id] == levels.length) levels.add(<T>[]);
        // Children follow their parent. A short branch only occupies
        // the levels it reaches, leaving its lane free for the next fork.
        final level = levels[depth[id]!];
        final lane = math.max(
          lanes[parent] ?? 0,
          level.isEmpty ? 0 : lanes[level.last]! + 1,
        );
        lanes[id] = lane;
        maxLane = math.max(maxLane, lane);
        level.add(id);
        if (skip > 0) skips[id] = skip;
      }
      if (next.isEmpty) continue;
      final first = next.where(path.contains).firstOrNull ?? next.first;
      for (final child in [first, ...next.where((x) => x != first)].reversed) {
        pending.add((
          id: child,
          parent: keep ? id : parent,
          skip: keep ? 0 : skip + 1,
        ));
      }
    }
  }
  final VisitRoutes<T> index;
  final path = <T>{};
  final order = <T>[];
  final levels = <List<T>>[];
  final parents = <T, T?>{};
  final lanes = <T, int>{}, depth = <T, int>{}, skips = <T, int>{};
  int maxDepth = 0, maxLane = 0;
}

class _Dust extends CustomPainter {
  const _Dust(this.tint);
  final Color tint;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint();
    final random = math.Random(13);
    final count = (size.width * size.height / 1300).round();
    for (var i = 0; i < count; i++) {
      p.color = tint.withValues(alpha: .08 + random.nextDouble() * .4);
      final pos = Offset(
        size.width * random.nextDouble(),
        size.height * random.nextDouble(),
      );
      canvas.drawCircle(pos, .34 + random.nextDouble() * .64, p);
      if (i % 23 == 0) {
        p.strokeWidth = .55;
        canvas.drawLine(
          pos - const Offset(2.25, 0),
          pos + const Offset(2.25, 0),
          p,
        );
        canvas.drawLine(
          pos - const Offset(0, 2.25),
          pos + const Offset(0, 2.25),
          p,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Dust old) => old.tint != tint;
}

class _Sky extends CustomPainter {
  const _Sky(this.lines, this.tint, this.muted, this.vertical);
  final List<(Offset, Offset, bool)> lines;
  final Color tint, muted;
  final bool vertical;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (final (a, b, active) in lines) {
      paint.color = active ? tint.withValues(alpha: .9) : muted;
      final mid = (a + b) / 2;
      final path = Path();
      if (vertical) {
        final (top, bottom) = a.dy < b.dy ? (a, b) : (b, a);
        final start = Offset(top.dx, top.dy + (bottom.dy - top.dy) * .56);
        final y = (start.dy + bottom.dy) / 2;
        path.moveTo(start.dx, start.dy);
        path.cubicTo(start.dx, y, bottom.dx, y, bottom.dx, bottom.dy);
      } else {
        path.moveTo(a.dx, a.dy);
        path.cubicTo(mid.dx, a.dy, mid.dx, b.dy, b.dx, b.dy);
      }
      canvas.drawPath(path, paint);
      if (!vertical && (a - b).distance > 120) {
        final ring = Paint()..color = paint.color;
        canvas.drawCircle(mid, 2, ring);
        ring
          ..style = PaintingStyle.stroke
          ..strokeWidth = .6
          ..color = paint.color.withValues(alpha: .46);
        canvas.drawCircle(mid, 5.5, ring);
      }
    }
  }

  @override
  bool shouldRepaint(_Sky oldDelegate) => true;
}
