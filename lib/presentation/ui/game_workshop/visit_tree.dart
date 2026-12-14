import 'package:flutter/material.dart';

import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_text.dart';

typedef VisitRow<T> = ({
  T id,
  T? parent,
  String title,
  String action,
  String note,
});

/// A linear sequence stays in one lane. Only a fork creates an indentation.
class VisitTree<T extends Object> extends StatefulWidget {
  const VisitTree({
    super.key,
    required this.rows,
    required this.head,
    required this.current,
    required this.select,
  });
  final List<VisitRow<T>> rows;
  final T head, current;
  final ValueChanged<T> select;
  @override
  State<VisitTree<T>> createState() => _VisitTreeState<T>();
}

class _VisitTreeState<T extends Object> extends State<VisitTree<T>> {
  T get current => widget.current;
  ScrollController? _scroll;
  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final children = <T?, List<VisitRow<T>>>{};
    for (final v in widget.rows) {
      (children[v.parent] ??= []).add(v);
    }
    final rows = <({VisitRow<T> visit, List<bool> lanes, bool fork})>[];
    final pending = [
      for (final root in children[null]?.reversed ?? <VisitRow<T>>[])
        (visit: root, lanes: const <bool>[], fork: false),
    ];
    while (pending.isNotEmpty) {
      final row = pending.removeLast();
      rows.add(row);
      final next = children[row.visit.id] ?? <VisitRow<T>>[];
      for (var i = next.length - 1; i >= 0; i--) {
        final branch = next.length > 1;
        pending.add((
          visit: next[i],
          lanes: branch ? [...row.lanes, i != next.length - 1] : row.lanes,
          fork: branch,
        ));
      }
    }
    final offset = rows.indexWhere((r) => r.visit.id == current);
    const height = 76.0;
    return ListView.builder(
      controller: _scroll ??= ScrollController(
        initialScrollOffset: ((offset - 3).clamp(0, rows.length)) * height,
        keepScrollOffset: false,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      itemExtent: height,
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final row = rows[i], v = row.visit;
        final active = v.id == current;
        final indent = row.lanes.length.clamp(0, 6) * 16.0;
        return CustomPaint(
          painter: _Thread(
            row.lanes,
            row.fork,
            children.containsKey(v.id),
            active,
            c.strong,
            c.accent,
          ),
          child: Padding(
            padding: EdgeInsets.only(left: indent + 26, top: 3, bottom: 3),
            child: UiPressable(
              onTap: () => widget.select(v.id),
              builder: (context, hover) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: active || hover ? c.control : null,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (v.action.isNotEmpty)
                      Text(
                        v.action,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(11, color: c.faint),
                      ),
                    Row(
                      spacing: 7,
                      children: [
                        Expanded(
                          child: Text(
                            v.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.sans(
                              14,
                              color: active ? c.accent : c.ink,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (v.id == widget.head)
                          UiGlyph(UiGlyphs.play, color: c.accent, size: 13),
                      ],
                    ),
                    if (v.note.isNotEmpty)
                      Text(
                        v.note,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(11.5, color: c.goldInk),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Thread extends CustomPainter {
  const _Thread(
    this.lanes,
    this.fork,
    this.continues,
    this.active,
    this.line,
    this.accent,
  );
  final List<bool> lanes;
  final bool fork, continues, active;
  final Color line, accent;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = line
      ..strokeWidth = 1.1
      ..style = PaintingStyle.stroke;
    final depth = lanes.length.clamp(0, 6);
    final x = 10 + depth * 16.0, y = size.height / 2;
    for (var i = 0; i < depth; i++) {
      final start = Offset(10 + i * 16.0, 0);
      if (lanes[i]) {
        canvas.drawLine(start, Offset(start.dx, size.height), pen);
      }
    }
    if (fork) {
      canvas.drawPath(
        Path()
          ..moveTo(x - 16, 0)
          ..lineTo(x - 16, y - 10)
          ..quadraticBezierTo(x - 16, y, x - 6, y)
          ..lineTo(x - 4, y),
        pen,
      );
    } else {
      canvas.drawLine(Offset(x, 0), Offset(x, y - 4), pen);
    }
    if (continues) {
      canvas.drawLine(Offset(x, y + 4), Offset(x, size.height), pen);
    }
    if (active) {
      pen
        ..color = accent
        ..style = PaintingStyle.fill;
    }
    canvas.drawCircle(Offset(x, y), active ? 4.3 : 3.3, pen);
  }

  @override
  bool shouldRepaint(_Thread old) =>
      old.lanes != lanes ||
      old.fork != fork ||
      old.continues != continues ||
      old.active != active ||
      old.line != line ||
      old.accent != accent;
}
