import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_text.dart';
import 'writing_studio_contract.dart';
import 'writing_studio_icons.dart';

/// 显示本轮实际附带的目录，不能引用当前作品的新快照。
class WritingWorkspaceMap extends StatefulWidget {
  const WritingWorkspaceMap({super.key, required this.tree});
  final String tree;

  @override
  State<WritingWorkspaceMap> createState() => _WritingWorkspaceMapState();
}

class _WritingWorkspaceMapState extends State<WritingWorkspaceMap> {
  static final header = RegExp(
    r'^<workspace_tree project="(.*)" active_book="(.*)">',
  );
  static final chapters = RegExp(r'^\[正文区 · .* \((\d+)章', multiLine: true);
  static final entry = RegExp(r'^( *)- (?:\[([\w:]+)\] )?(.*)$');
  bool open = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.ui;
    final accent = WritingArchivistPalette.accent(c);
    final meta = header.firstMatch(widget.tree);
    final count = chapters.firstMatch(widget.tree)?.group(1);
    final summary = <String>{
      if (meta != null) ...[meta[1]!, meta[2]!.isEmpty ? l.wsWhole : meta[2]!],
      if (count != null) l.writing_chapters(count),
    }.where((s) => s.isNotEmpty).join(' · ');
    return Container(
      constraints: const BoxConstraints(maxWidth: 420),
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(10),
        color: c.card,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            key: const Key('writing-map-toggle'),
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => open = !open),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(Icons.account_tree_outlined, size: 18, color: accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.writing_map,
                          style: UiText.sans(
                            13,
                            weight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                        if (summary.isNotEmpty)
                          Text(
                            summary,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.sans(11.5, color: c.muted),
                          ),
                      ],
                    ),
                  ),
                  Icon(
                    open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                    size: 18,
                    color: c.muted,
                  ),
                ],
              ),
            ),
          ),
          if (open) ...[
            Divider(height: 1, color: c.border),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: _contents(context),
            ),
          ],
        ],
      ),
    );
  }

  Widget _contents(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final lines = widget.tree.split(RegExp(r'\r?\n'));
    return ListView.builder(
      key: const Key('writing-map-contents'),
      primary: false,
      shrinkWrap: true,
      padding: const EdgeInsets.all(10),
      itemCount: lines.length - 2,
      itemBuilder: (context, i) {
        final line = lines[i + 1];
        final match = entry.firstMatch(line);
        if (match == null) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              line == '[自由资料区]'
                  ? l.writing_resources
                  : line.startsWith('[正文区 · ')
                  ? l.writing_body
                  : line,
              style: UiText.sans(11.5, color: c.faint, weight: FontWeight.w600),
            ),
          );
        }
        final type = match[2];
        final active = type == 'book:active';
        final icon = switch (type) {
          'folder' => Icons.folder_outlined,
          'index' => Icons.library_books_outlined,
          'scratchpad' => Icons.note_alt_outlined,
          _ => Icons.description_outlined,
        };
        return Padding(
          padding: EdgeInsets.fromLTRB(
            (match[1]!.length * 7.0).clamp(0, 56),
            4,
            0,
            4,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (active || type == 'book')
                UiGlyph(
                  WritingGlyphs.volume,
                  size: 15,
                  color: active ? WritingArchivistPalette.accent(c) : c.faint,
                )
              else
                Icon(
                  icon,
                  size: 15,
                  color: type == 'index'
                      ? WritingArchivistPalette.accent(c)
                      : c.faint,
                ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  match[3]!,
                  style: UiText.sans(
                    12,
                    color: active ? WritingArchivistPalette.text(c) : c.muted,
                    weight: active ? FontWeight.w600 : FontWeight.w400,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
