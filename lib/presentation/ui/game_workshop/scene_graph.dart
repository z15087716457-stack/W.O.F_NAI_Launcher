part of 'game_workshop_view.dart';

/// Unlike a worldline, this graph can contain joins, cycles, and unlinked pages.
class _SceneGraph extends StatefulWidget {
  const _SceneGraph({
    required this.project,
    required this.active,
    required this.open,
    required this.artwork,
    this.compact = false,
  });
  final bool compact;
  final GameProject project;
  final GameScene? active;
  final ValueChanged<GameScene> open;
  final ImageProvider Function(String) artwork;
  @override
  State<_SceneGraph> createState() => _SceneGraphState();
}

class _SceneGraphState extends State<_SceneGraph> {
  final camera = TransformationController();
  String search = '';
  int match = 0;
  Size? viewport;
  String? framed;
  @override
  void dispose() {
    camera.dispose();
    super.dispose();
  }

  void _at(Offset point, double scale) {
    final center = viewport!.center(Offset.zero);
    camera.value = Matrix4.identity()
      ..translateByDouble(
        center.dx - point.dx * scale,
        center.dy - point.dy * scale,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, scale, 1);
  }

  bool listing = false;
  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, box) => _body(context, box.maxWidth));

  Widget _body(BuildContext context, double availableWidth) {
    final p = widget.project, l = context.l10n, c = context.ui;
    final compact = widget.compact;
    final graph = _GraphLayout(
      p,
      compact: compact,
      availableWidth: availableWidth,
    );
    Iterable<GameScene> matching() => p.scenes.where(
      (s) => [
        s.name,
        s.body,
        ...s.choices.map((e) => e.label),
      ].any((part) => part.toLowerCase().contains(search.toLowerCase())),
    );
    final matches = search.isEmpty ? <GameScene>[] : matching().toList();
    final found = matches.isNotEmpty ? matches[match % matches.length] : null;
    final pointing = found?.id ?? widget.active?.id ?? p.entry;
    void fit() {
      final zoom = math.min(
        viewport!.width / graph.size.width,
        viewport!.height / graph.size.height,
      );
      _at(
        graph.size.center(Offset.zero),
        zoom.clamp(.12, compact ? 1.06 : 1.12),
      );
    }

    void updateView(Size size) {
      final resized = viewport != size;
      if (!resized && framed == pointing) return;
      viewport = size;
      framed = pointing;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final node = graph.nodes[pointing];
        final fits =
            graph.size.width <= size.width * 1.6 &&
            graph.size.height <= size.height * 1.6;
        if (node == null || (resized && fits)) {
          fit();
          return;
        }
        var scale = camera.value.getMaxScaleOnAxis();
        if (resized) {
          scale = compact
              ? .89
              : (size.width / graph.pairWidth).clamp(.82, .94);
        } else {
          // A choice can jump to an off-screen scene. Only pan when needed.
          final visible = Rect.fromPoints(
            camera.toScene(Offset.zero),
            camera.toScene(size.bottomRight(Offset.zero)),
          );
          if (visible.contains(node.topLeft) &&
              visible.contains(node.bottomRight)) {
            return;
          }
        }
        final inset = math.min(
          graph.size.width / 2,
          size.width / (scale * 2) + (compact ? 19 : 0),
        );
        final x = node.center.dx.clamp(inset, graph.size.width - inset);
        _at(Offset(x, node.center.dy), scale);
      });
    }

    void zoom(double factor) => _at(
      camera.toScene(viewport!.center(Offset.zero)),
      (camera.value.getMaxScaleOnAxis() * factor).clamp(.12, 2.2),
    );
    void locate(GameScene s) => _at(graph.nodes[s.id]!.center, 1);
    Widget control(String icon, String label, VoidCallback? tap) =>
        UiIconBox(glyph: icon, tooltip: label, onTap: tap);
    String icon(bool list) => list ? UiGlyphs.list : UiGlyphs.branch;
    String label(bool list) => list ? l.gwScenes : l.gwChain;
    void switchView(bool list) => setState(() => listing = list);
    final results = search.isEmpty ? p.scenes : matches;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        border: Border.all(color: c.line),
        color: c.panel,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!compact)
            LayoutBuilder(
              builder: (_, box) {
                final narrow = box.maxWidth < 618;
                final field = Row(
                  spacing: 6,
                  children: [
                    Expanded(
                      child: UiSearchField(
                        key: const Key('scene-search'),
                        hint: l.gwSearchScenes,
                        value: search,
                        height: 30,
                        debounce: Duration.zero,
                        onChanged: (text) => setState(() {
                          search = text;
                          match = 0;
                          if (listing) return;
                          if (search.isEmpty) {
                            fit();
                            return;
                          }
                          final result = matching().firstOrNull;
                          if (result != null) locate(result);
                        }),
                        onSubmitted: (_) {
                          if (found != null) widget.open(found);
                        },
                      ),
                    ),
                    if (search.isNotEmpty && !listing) ...[
                      Text(
                        matches.isEmpty
                            ? '0'
                            : '${match % matches.length + 1}/${matches.length}',
                        style: UiText.mono(11, color: c.muted),
                      ),
                      control(
                        UiGlyphs.chevronRight,
                        l.gwNextOption,
                        found == null
                            ? null
                            : () => setState(
                                () => locate(matches[++match % matches.length]),
                              ),
                      ),
                    ],
                  ],
                );
                return Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    spacing: 10,
                    children: [
                      Row(
                        children: [
                          if (narrow)
                            UiSeg<bool>(
                              values: const [false, true],
                              selected: listing,
                              glyphOf: icon,
                              tooltipOf: label,
                              onChanged: switchView,
                            )
                          else
                            UiSegmented<bool>(
                              values: const [false, true],
                              selected: listing,
                              labelOf: label,
                              iconOf: (v) => UiGlyph(icon(v), size: 13),
                              onChanged: switchView,
                            ),
                          if (narrow)
                            const Spacer()
                          else ...[
                            const SizedBox(width: 16),
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 300,
                                  ),
                                  child: field,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          if (!listing) ...[
                            control(
                              UiGlyphs.minus,
                              l.gwZoomOut,
                              () => zoom(.8),
                            ),
                            ValueListenableBuilder(
                              valueListenable: camera,
                              builder: (_, value, _) => SizedBox(
                                width: 46,
                                child: Text(
                                  '${(value.getMaxScaleOnAxis() * 100).round()}%',
                                  textAlign: TextAlign.center,
                                  style: UiText.mono(11.5, color: c.muted),
                                ),
                              ),
                            ),
                            control(
                              UiGlyphs.plus,
                              l.gwZoomIn,
                              () => zoom(1.25),
                            ),
                            Container(
                              margin: const EdgeInsets.symmetric(horizontal: 5),
                              width: 1,
                              height: 14,
                              color: c.line,
                            ),
                            control(UiGlyphs.expand, l.gwFit, fit),
                          ],
                        ],
                      ),
                      if (narrow) field,
                    ],
                  ),
                );
              },
            ),
          if (!compact) SizedBox(height: 1, child: ColoredBox(color: c.line)),
          if (listing) ...[
            if (results.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  l.wlNoMatch,
                  style: UiText.sans(13, color: c.muted),
                ),
              ),
            for (final s in results) _listItem(s, s == widget.active),
          ] else
            SizedBox(
              height: compact
                  ? 198
                  : math.min(
                      graph.size.height + 24,
                      MediaQuery.sizeOf(context).height.clamp(645, 1000) * .39,
                    ),
              child: LayoutBuilder(
                builder: (ctx, box) {
                  updateView(box.biggest);
                  return CustomPaint(
                    painter: _DotField(c),
                    child: InteractiveViewer(
                      constrained: false,
                      transformationController: camera,
                      minScale: .12,
                      maxScale: 2.2,
                      boundaryMargin: const EdgeInsets.all(double.infinity),
                      child: SizedBox.fromSize(
                        size: graph.size,
                        child: CustomPaint(
                          painter: _Edges(graph, c, pointing),
                          child: Stack(
                            children: [
                              for (final (i, s) in p.scenes.indexed)
                                Positioned.fromRect(
                                  rect: graph.nodes[s.id]!,
                                  child: _node(
                                    s,
                                    i,
                                    pointing == s.id,
                                    graph.loose.contains(s.id),
                                  ),
                                ),
                              if (!compact)
                                for (final edge in graph.tags.entries)
                                  _connector(
                                    graph,
                                    edge.key,
                                    edge.value,
                                    pointing,
                                  ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _listItem(GameScene page, bool active) {
    final c = context.ui;
    return UiPressable(
      key: ValueKey('scene-list-${page.id}'),
      onTap: () => widget.open(page),
      builder: (_, over) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: active
              ? c.control
              : over
              ? c.hover
              : null,
          border: Border(top: BorderSide(color: c.line)),
        ),
        child: Row(
          spacing: 14,
          children: [
            _preview(page, 64, 40),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    page.name,
                    style: UiText.sans(
                      14,
                      color: c.ink,
                      weight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    page.body,
                    style: UiText.sans(12, color: c.muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (page.hidden) UiGlyph(UiGlyphs.eyeOff, color: c.muted, size: 13),
            UiGlyph(
              active ? UiGlyphs.check : UiGlyphs.chevronRight,
              color: active ? c.accent : c.muted,
              size: 14,
            ),
          ],
        ),
      ),
    );
  }

  Widget _connector(
    _GraphLayout graph,
    (String, String) ids,
    List<String> labels,
    String active,
  ) {
    final center = graph.labelCenter(ids);
    final c = context.ui, l = context.l10n;
    final color = active == ids.$1 || active == ids.$2 ? c.accent : c.muted;
    final title = labels.length == 1
        ? labels.first
        : '${labels.length} ${l.gwPathCount}';
    return Positioned(
      left: center.dx - 46,
      top: center.dy - 13,
      width: 92,
      height: 26,
      child: Align(
        child: Tooltip(
          message: labels.join(' · '),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c.card,
              border: Border.all(color: color.withValues(alpha: .44)),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Text(
                title,
                style: UiText.sans(
                  13.5,
                  height: 1.25,
                  color: color,
                  weight: FontWeight.w500,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _preview(GameScene s, double width, double height) {
    final c = context.ui;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: width,
        height: height,
        child: s.illustrated
            ? _picture(s)
            : ColoredBox(
                color: c.control,
                child: Center(
                  child: UiGlyph(UiGlyphs.image, size: 15, color: c.muted),
                ),
              ),
      ),
    );
  }

  Widget _picture(GameScene s) => StagePicture(
    backdrop: s.art,
    portrait: s.portrait,
    expression: s.expression,
    image: widget.artwork,
    cover: true,
  );

  Widget _node(GameScene s, int index, bool selected, bool loose) {
    final c = context.ui, l = context.l10n;
    final compact = widget.compact;
    final accent = loose ? c.amber : c.accent;
    final ending = widget.project.isEnding(s);
    final start = s.id == widget.project.entry;
    final label = loose
        ? l.gwUnreachable
        : start
        ? l.gwEntry
        : ending
        ? l.gwEnd
        : l.gwScene;
    final number = (index + 1).toString().padLeft(2, '0');
    final title = s.name.isEmpty ? l.gwScene : s.name;
    final onArt = !compact && s.illustrated;
    final fg = onArt ? Colors.white : c.ink;
    return Tooltip(
      message: [
        title,
        ...s.choices.where((e) => e.enabled).map((e) => e.label),
      ].join('　·　'),
      child: Semantics(
        button: true,
        selected: selected,
        child: UiPressable(
          key: ValueKey('scene-${s.id}'),
          onTap: () => widget.open(s),
          builder: (_, over) => Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: over ? c.hover : c.card,
              borderRadius: BorderRadius.circular(10),
              boxShadow: selected || over
                  ? [
                      BoxShadow(
                        color: accent.withValues(alpha: c.dark ? .24 : .14),
                        blurRadius: 24,
                        spreadRadius: 2,
                      ),
                    ]
                  : null,
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected || over
                    ? accent
                    : onArt
                    ? Colors.white24
                    : c.line,
                width: selected ? 1.8 : 1,
              ),
            ),
            child: compact
                ? Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(
                      spacing: 10,
                      children: [
                        _preview(s, 48, 48),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            spacing: 3,
                            children: [
                              Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: UiText.sans(
                                  12,
                                  color: loose ? c.goldInk : c.muted,
                                ),
                              ),
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: UiText.sans(
                                  14.5,
                                  color: c.ink,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      if (onArt) ...[
                        _picture(s),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color(0xB3000000),
                                Color(0x05000000),
                                Color(0xEF000000),
                              ],
                              stops: [0, .42, 1],
                            ),
                          ),
                        ),
                      ],
                      Padding(
                        padding: const EdgeInsets.all(11),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              spacing: 8,
                              children: [
                                Text(number, style: UiText.mono(13, color: fg)),
                                SizedBox(
                                  height: 11,
                                  width: 1,
                                  child: ColoredBox(
                                    color: fg.withValues(alpha: .33),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: UiText.sans(
                                      13,
                                      color: loose
                                          ? c.amber
                                          : onArt
                                          ? const Color(0xffe5c995)
                                          : c.muted,
                                    ),
                                  ),
                                ),
                                if (s.hidden)
                                  UiGlyph(UiGlyphs.eyeOff, color: fg, size: 13),
                                if (selected)
                                  UiGlyph(
                                    UiGlyphs.check,
                                    color: onArt ? Colors.white : accent,
                                    size: 14,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 5,
                                children: [
                                  Text(
                                    title,
                                    maxLines: onArt ? 2 : 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: literaryType(17, fg),
                                  ),
                                  if (!onArt && s.body.isNotEmpty)
                                    Flexible(
                                      child: Text(
                                        s.body.trim(),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: UiText.sans(
                                          12.5,
                                          color: c.muted,
                                          height: 1.45,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _DotField extends CustomPainter {
  const _DotField(this.c);
  final UiColors c;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Color.lerp(c.bg, c.panel, .45)!,
    );
    final ink = Paint()..color = c.muted.withValues(alpha: c.dark ? .19 : .23);
    for (double y = 10; y < size.height; y += 18) {
      for (double x = 10; x < size.width; x += 18) {
        canvas.drawCircle(Offset(x, y), .93, ink);
      }
    }
  }

  @override
  bool shouldRepaint(_DotField old) => c != old.c;
}

class _GraphLayout {
  _GraphLayout(
    GameProject p, {
    required bool compact,
    required double availableWidth,
  }) {
    final pages = {for (final s in p.scenes) s.id: s};
    final columns = <List<String>>[];
    final level = <String, int>{};
    void traverse(String root) {
      if (!pages.containsKey(root) || level.containsKey(root)) return;
      final queue = [root];
      level[root] = columns.length;
      for (var i = 0; i < queue.length; i++) {
        final key = queue[i], depth = level[key]!;
        if (depth == columns.length) columns.add([]);
        columns[depth].add(key);
        for (final choice in pages[key]!.choices.where((e) => e.enabled)) {
          final target = choice.target;
          if (!pages.containsKey(target)) continue;
          edges.putIfAbsent((key, target), () => []).add(choice.label);
          if (level.containsKey(target)) continue;
          level[target] = depth + 1;
          queue.add(target);
        }
      }
    }

    traverse(p.entry);
    loose.addAll(GameInspection(p).unreachable);
    for (final id in pages.keys) {
      traverse(id);
    }
    final rows = columns.fold<int>(1, (n, list) => math.max(n, list.length));
    // Give up image width before shrinking type. Keep the space for a choice
    // between adjacent columns, even with the designer pane open.
    final count = math.max(1, columns.length);
    final gap = compact ? 58.0 : 106.0;
    final inset = compact ? 39.0 : 16.0;
    final width = compact
        ? 180.0
        : ((availableWidth - inset * 2 - (count - 1) * gap) / count).clamp(
            148.0,
            212.0,
          );
    final height = compact ? 66.0 : 56 + .36 * (width - 12);
    final dx = width + gap, dy = height + (compact ? 28 : 36);
    pairWidth = width + dx + (compact ? 40 : 2 * inset);
    size = Size(
      dx * (count - 1) + width + 2 * inset,
      dy * (rows - 1) + height + 68,
    );
    for (final (depth, keys) in columns.indexed) {
      for (final (i, key) in keys.indexed) {
        nodes[key] = Rect.fromLTWH(
          inset + depth * dx,
          (size.height - height) / 2 + (i - (keys.length - 1) / 2) * dy,
          width,
          height,
        );
      }
    }
  }
  final nodes = <String, Rect>{};
  final edges = <(String, String), List<String>>{};
  Offset labelCenter((String, String) ids) {
    final a = nodes[ids.$1]!, b = nodes[ids.$2]!;
    final point = (a.centerRight + b.centerLeft) / 2;
    if (b.left > a.right) return point;
    return Offset(point.dx, a == b ? a.top - 18 : 16);
  }

  Map<(String, String), List<String>> get tags {
    final labels = <(String, String), List<String>>{};
    final placed = <Offset>[];
    for (final entry in edges.entries) {
      final a = nodes[entry.key.$1]!, b = nodes[entry.key.$2]!;
      if (b.left - a.right > 130 || entry.value.first.trim().isEmpty) {
        continue;
      }
      final point = labelCenter(entry.key);
      if (placed.any(
        (p) => (p.dx - point.dx).abs() < 96 && (p.dy - point.dy).abs() < 28,
      )) {
        continue;
      }
      placed.add(point);
      labels[entry.key] = entry.value;
    }
    return labels;
  }

  final loose = <String>{};
  late final Size size;
  late final double pairWidth;
}

class _Edges extends CustomPainter {
  const _Edges(this.graph, this.c, this.active);
  final _GraphLayout graph;
  final UiColors c;
  final String active;
  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final (from, to) in graph.edges.keys) {
      final left = graph.nodes[from]!, right = graph.nodes[to]!;
      final selected = active == from || active == to;
      ink
        ..color = selected ? c.accent : c.muted.withValues(alpha: .68)
        ..strokeWidth = selected ? 1.7 : 1.15;
      final path = Path()..moveTo(left.right, left.center.dy);
      if (right.left > left.right) {
        final x = (left.right + right.left) / 2;
        path.cubicTo(
          x,
          left.center.dy,
          x,
          right.center.dy,
          right.left,
          right.center.dy,
        );
      } else {
        final y = graph.labelCenter((from, to)).dy;
        path.cubicTo(
          left.right + 37,
          left.center.dy,
          left.right + 33,
          y,
          left.right,
          y,
        );
        path.lineTo(right.left, y);
        path.cubicTo(
          right.left - 32,
          y,
          right.left - 37,
          right.center.dy,
          right.left,
          right.center.dy,
        );
      }
      path.relativeMoveTo(-6, -4);
      path.relativeLineTo(6, 4);
      path.relativeLineTo(-6, 4);
      canvas.drawPath(path, ink);
      final joint = Paint()..color = ink.color;
      canvas.drawCircle(left.centerRight, selected ? 3 : 2.4, joint);
      canvas.drawCircle(right.centerLeft, selected ? 3 : 2.4, joint);
    }
  }

  @override
  bool shouldRepaint(_Edges old) =>
      graph != old.graph || active != old.active || c != old.c;
}
