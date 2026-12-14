import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_inputs.dart';
import '../kit/ui_text.dart';
import 'visit_tree.dart';

/// Each arm takes its name from the first already played action after a
/// fork. Notes belong to a particular save and never determine its route.
class VisitRoutes<T extends Object> {
  VisitRoutes(List<VisitRow<T>> rows) {
    for (final row in rows) {
      byId[row.id] = row;
      (children[row.parent] ??= []).add(row.id);
    }
    final pending = [...?children[null]];
    while (pending.isNotEmpty) {
      final id = pending.removeLast();
      final parent = byId[id]!.parent;
      start[id] = parent == null || children[parent]!.length > 1
          ? id
          : start[parent]!;
      final next = children[id];
      if (next == null) {
        leaves++;
      } else {
        pending.addAll(next);
      }
    }
  }

  final byId = <T, VisitRow<T>>{};
  final children = <T?, List<T>>{};
  final start = <T, T>{};
  int leaves = 0;

  List<T> path(T id) {
    final result = <T>[];
    for (T? current = id; current != null; current = byId[current]!.parent) {
      result.add(current);
    }
    return result.reversed.toList();
  }

  String title(T id, String origin) {
    final row = byId[start[id]]!;
    final text = row.parent == null
        ? origin
        : row.action.isNotEmpty
        ? row.action
        : row.title;
    return text.split('\n').first.trim();
  }
}

class RouteCaption extends StatefulWidget {
  const RouteCaption({
    super.key,
    required this.title,
    required this.saved,
    this.onRename,
    this.onFork,
  });
  final String title, saved;
  final ValueChanged<String>? onRename;
  final VoidCallback? onFork;
  @override
  State<RouteCaption> createState() => _RouteCaptionState();
}

class _RouteCaptionState extends State<RouteCaption> {
  bool editing = false;
  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    if (editing) {
      return UiTextInput(
        key: const Key('route-name'),
        autofocus: true,
        selectAll: true,
        height: 30,
        value: widget.saved.isEmpty ? widget.title : widget.saved,
        hint: l.gwRouteName,
        onSubmitted: (name) {
          if (!editing) return;
          setState(() => editing = false);
          widget.onRename!(name.trim());
        },
      );
    }
    return SizedBox(
      height: 30,
      child: Row(
        spacing: 7,
        children: [
          UiGlyph(UiGlyphs.branch, color: c.goldInk, size: 14),
          Expanded(
            child: Text(
              widget.saved.isEmpty ? widget.title : widget.saved,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: UiText.sans(12, color: c.muted),
            ),
          ),
          if (widget.onRename != null)
            UiIconButton(
              glyph: UiGlyphs.pencil,
              tooltip: l.gwRenameRoute,
              onPressed: () => setState(() => editing = true),
            ),
          if (widget.onFork != null)
            UiIconButton(
              glyph: UiGlyphs.branch,
              tooltip: l.gwForkPoint,
              onPressed: widget.onFork,
            ),
        ],
      ),
    );
  }
}
