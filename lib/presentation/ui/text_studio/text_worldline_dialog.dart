import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/orbit_style.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../game_workshop/visit_tree.dart';
import '../game_workshop/visit_routes.dart';
import '../game_workshop/orbit_map.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_inputs.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import '../work_library/jacket.dart';
import 'text_studio_contract.dart' show StoryWorldlineActions;

Future<bool> showStoryWorldline(
  BuildContext context,
  TextStory story,
  StoryWorldlineActions actions, {
  OrbitActions? orbit,
  TextStoryBlock? focus,
  bool fromLibrary = false,
  bool startAlbum = false,
}) async {
  final changes = <String, ({TextStoryBlock point, String note})>{};
  var moved = false;
  actions.viewing(true);
  try {
    await showStudioDialog<void>(
      context: context,
      builder: (_) => TextWorldlineDialog(
        orbit: orbit,
        story: story,
        focus: focus,
        onPlay: fromLibrary ? () => moved = true : null,
        startAlbum: startAlbum,
        onRename: (point, name) =>
            actions.mark(story.id, point, name, route: true),
        onMark: (point, note) {
          changes[TextWorldline.key(point)] = (point: point, note: note);
        },
        resume: (point) async {
          moved = await actions.resume(story.id, point);
          return moved;
        },
      ),
    );
  } finally {
    for (final item in changes.values) {
      actions.mark(story.id, item.point, item.note);
    }
    actions.viewing(false);
  }
  return moved;
}

/// The dialogue only reads the captured graph. The live transcript stays put
/// until the player explicitly resumes a recoverable turn.
class TextWorldlineDialog extends StatefulWidget {
  const TextWorldlineDialog({
    super.key,
    this.orbit,
    required this.story,
    this.focus,
    this.onPlay,
    this.startAlbum = false,
    required this.onMark,
    required this.onRename,
    required this.resume,
  });

  final OrbitActions? orbit;
  final TextStory story;
  final TextStoryBlock? focus;
  final VoidCallback? onPlay;
  final bool startAlbum;
  final void Function(TextStoryBlock, String) onMark, onRename;
  final Future<bool> Function(TextStoryBlock) resume;

  @override
  State<TextWorldlineDialog> createState() => _TextWorldlineDialogState();
}

class _TextWorldlineDialogState extends State<TextWorldlineDialog> {
  TextStory get story => widget.story;
  late final gallery = story.copyWith(blocks: story.illustratedBlocks);
  late final graph = story.timeline.edges(gallery);
  late final notes = {...story.timeline.notes};
  late final names = {...story.timeline.routes};
  late final routes = VisitRoutes(_rows({}, filtered: false));
  late final head = gallery.blocks.last;
  late TextStoryBlock point = graph[widget.focus?.id]?.block ?? head;
  int location = 0;
  TextStoryBlock? compare;
  late bool album = widget.startAlbum;
  bool marked = false, busy = false, failed = false;
  String query = '';

  String _caption(TextStoryBlock block) {
    final value = block.activeText.trim();
    return value.isEmpty
        ? block.illustration?.title ?? context.l10n.rpLineAction
        : value;
  }

  final _reader = FocusNode();

  @override
  void dispose() {
    _reader.dispose();
    super.dispose();
  }

  void _select(TextStoryBlock next) {
    _reader.requestFocus();
    setState(() {
      point = next;
      failed = false;
    });
  }

  String _memo(TextStoryBlock block) => notes[TextWorldline.key(block)] ?? '';

  List<VisitRow<String>> _rows(
    Map<String, TextStoryBlock> visible, {
    bool filtered = true,
  }) {
    final result = <VisitRow<String>>[];
    final needle = query.trim().toLowerCase();
    for (final edge in graph.values) {
      var b = edge.block;
      if (b.source.isUserMessage &&
          b.illustration == null &&
          b.id != head.id &&
          b.id != point.id) {
        continue;
      }
      var parent = edge.parent;
      final before = graph[parent];
      var label = '';
      if (before != null && before.block.source.isUserMessage) {
        label = before.block.activeText;
      }
      // An interrupted legacy conversation can contain consecutive actions.
      while (parent != null && graph.containsKey(parent)) {
        final edge = graph[parent]!;
        if (!edge.block.source.isUserMessage ||
            edge.block.illustration != null) {
          break;
        }
        parent = edge.parent;
      }
      if (b.id == point.id) b = point;
      if (filtered && (marked || needle.isNotEmpty)) {
        final hit = b.branches.asMap().keys.where((index) {
          final variant = b.copyWith(branchIndex: index);
          return (!marked || _memo(variant).isNotEmpty) &&
              [
                label,
                variant.activeText,
                _memo(variant),
                names[b.id] ?? '',
              ].any((text) => text.toLowerCase().contains(needle));
        }).firstOrNull;
        if (hit == null) continue;
        b = b.copyWith(branchIndex: hit);
      }
      visible[b.id] = b;
      result.add((
        id: b.id,
        parent: marked || needle.isNotEmpty ? null : parent,
        action: filtered && names[b.id]?.isNotEmpty == true
            ? names[b.id]!
            : label.trim(),
        title: _caption(b),
        note: _memo(b),
      ));
    }
    return result;
  }

  Widget _routes() {
    final c = context.ui, l = context.l10n;
    final visible = <String, TextStoryBlock>{};
    final rows = _rows(visible);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(15, 12, 12, 8),
          child: Row(
            spacing: 6,
            children: [
              Expanded(
                child: UiSearchField(
                  key: const Key('rp-search'),
                  value: query,
                  hint: l.rpLineSearch,
                  height: 32,
                  debounce: Duration.zero,
                  onChanged: (s) => setState(() => query = s),
                ),
              ),
              UiIconButton(
                glyph: marked ? UiGlyphs.branch : UiGlyphs.pin,
                tooltip: marked ? l.rpLineAll : l.rpLineMarked,
                onPressed: () => setState(() => marked = !marked),
              ),
            ],
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    l.rpLineNoMatch,
                    style: UiText.sans(13, color: c.muted),
                  ),
                )
              : _map(rows, visible),
        ),
      ],
    );
  }

  Widget _map(
    List<VisitRow<String>> rows,
    Map<String, TextStoryBlock> visible,
  ) {
    final tree = VisitTree<String>(
      key: ValueKey((marked, query, location)),
      rows: rows,
      current: point.id,
      head: head.id,
      select: (id) {
        if (marked || query.isNotEmpty) {
          marked = false;
          query = '';
          location++;
        }
        _select(visible[id]!);
      },
    );
    if (marked || query.trim().isNotEmpty) return tree;
    return OrbitMap<String>(
      key: ValueKey(location),
      tree: tree,
      actions: widget.orbit,
      heading: story.title,
      image: (id, {required thumbnail}) {
        final path = visible[id]?.illustration?.imagePath;
        if (path == null) return null;
        return Image.file(
          File(path),
          fit: BoxFit.cover,
          cacheWidth: thumbnail ? 136 : 520,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        );
      },
    );
  }

  Widget _album() {
    final c = context.ui, l = context.l10n;
    final pages = story.albumEntries.toList();
    if (pages.isEmpty) {
      return Center(
        child: Text(l.rpLineEmptyAlbum, style: UiText.sans(13, color: c.muted)),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.all(14),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 176,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 1.18,
      ),
      itemCount: pages.length,
      itemBuilder: (_, index) {
        final b = pages[index];
        final art = b.illustration!;
        final path = art.imagePath;
        final blank = Center(
          child: UiGlyph(UiGlyphs.image, size: 22, color: c.faint),
        );
        return UiPressable(
          onTap: () {
            album = false;
            location++;
            _select(b);
          },
          builder: (context, hover) => Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: hover || point.id == b.id ? c.control : c.page,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: path == null
                        ? blank
                        : Image.file(
                            File(path),
                            fit: BoxFit.cover,
                            cacheWidth: 360,
                            errorBuilder: (_, _, _) => blank,
                          ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(5),
                  child: Text(
                    art.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(12, color: c.muted),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _page(TextStoryBlock block, {bool pinned = false}) {
    final c = context.ui, l = context.l10n;
    final same = TextWorldline.key(head) == TextWorldline.key(block);
    final action = graph[graph[block.id]?.parent]?.block;
    final route = routes.start[block.id];
    final routeLabel = route == null ? '' : routes.title(route, l.gwMainRoute);
    final name = names[route] ?? '';
    final time = block.createdAt.toLocal();
    String two(int i) => i.toString().padLeft(2, '0');
    final stamp =
        '${two(time.month)}/${two(time.day)}   ${two(time.hour)}:${two(time.minute)}';
    final count = block.branches.length;
    void move(int by) {
      final next = block.copyWith(
        branchIndex: (block.branchIndex + by) % count,
      );
      if (pinned) {
        setState(() => compare = next);
      } else {
        _select(next);
      }
    }

    return ListView(
      key: ValueKey((pinned, TextWorldline.key(block))),
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 20),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Text(stamp, style: UiText.mono(12, color: c.faint)),
            if (same)
              Text(l.rpLineCurrent, style: UiText.sans(12, color: c.accent)),
            if (count > 1)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  UiIconButton(
                    glyph: UiGlyphs.chevronLeft,
                    tooltip: l.wlPrevious,
                    onPressed: () => move(-1),
                  ),
                  Text(
                    '${block.branchIndex + 1} / $count',
                    style: UiText.mono(12, color: c.muted),
                  ),
                  UiIconButton(
                    glyph: UiGlyphs.chevronRight,
                    tooltip: l.wlNext,
                    onPressed: () => move(1),
                  ),
                ],
              ),
          ],
        ),
        if (route != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: pinned
                ? RouteCaption(title: routeLabel, saved: name)
                : _routeName(route, routeLabel),
          ),
        if (action?.source.isUserMessage == true &&
            action!.activeText.trim().isNotEmpty &&
            action.activeText.trim() != (name.isEmpty ? routeLabel : name)) ...[
          const SizedBox(height: 19),
          Text(
            action.activeText,
            style: UiText.sans(13, color: c.muted, height: 1.6),
          ),
        ],
        const SizedBox(height: 15),
        if (block.illustration?.imagePath case final path?)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: Image.file(
                File(path),
                fit: BoxFit.contain,
                cacheWidth: 1000,
                errorBuilder: (_, _, _) => Text(
                  l.onlineGallery_imageUnavailable,
                  style: UiText.sans(12, color: c.faint),
                ),
              ),
            ),
          ),
        SelectableText(
          _caption(block),
          style: literaryType(
            17,
            c.ink,
          ).copyWith(height: 1.88, fontWeight: FontWeight.w400),
        ),
        if (pinned && _memo(block).isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(_memo(block), style: UiText.sans(13, color: c.goldInk)),
        ],
      ],
    );
  }

  Widget _routeName(String id, String title) {
    final edge = routes.byId[id]!;
    return RouteCaption(
      key: ValueKey(id),
      title: title,
      saved: names[id] ?? '',
      onRename: (text) {
        setState(() => names[id] = text);
        widget.onRename(graph[id]!.block, text);
      },
      onFork: edge.parent == null
          ? null
          : () {
              marked = album = false;
              query = '';
              location++;
              _select(graph[edge.parent]!.block);
            },
    );
  }

  Widget _article(bool wide) {
    final c = context.ui, l = context.l10n;
    final key = TextWorldline.key(point);
    final active =
        key == TextWorldline.key(head) &&
        !story.timeline.notes.containsKey(key);
    final allowed = story.timeline.frames.containsKey(key);
    return ColoredBox(
      color: c.page,
      child: Column(
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (wide && compare != null) ...[
                  Expanded(child: _page(compare!, pinned: true)),
                  ColoredBox(color: c.line, child: const SizedBox(width: 1)),
                ],
                Expanded(child: _page(point)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              spacing: 8,
              children: [
                UiGlyph(UiGlyphs.pin, color: c.muted, size: 15),
                Expanded(
                  child: UiTextInput(
                    key: ValueKey('memo-$key'),
                    hint: l.gwMemo,
                    value: _memo(point),
                    submitOnBlur: false,
                    onChanged: (s) {
                      widget.onMark(point, s);
                      setState(() => notes[key] = s);
                    },
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (wide)
                  UiBtn(
                    tone: UiBtnTone.ghost,
                    onTap: () => setState(
                      () => compare = compare == null ? point : null,
                    ),
                    children: [
                      const UiGlyph(UiGlyphs.layers),
                      Text(
                        compare == null ? l.rpLineCompare : l.rpLineCompareEnd,
                      ),
                    ],
                  ),
                if (failed)
                  Text(l.rpLineMissing, style: UiText.sans(12, color: c.error)),
                if (!active && !allowed)
                  Text(l.rpLineReadonly, style: UiText.sans(12, color: c.muted))
                else
                  UiBtn(
                    tone: UiBtnTone.solid,
                    onTap: busy
                        ? null
                        : () async {
                            if (active) {
                              widget.onPlay?.call();
                              Navigator.of(context).pop();
                              return;
                            }
                            setState(() => busy = true);
                            final ok = await widget.resume(point);
                            if (!mounted) return;
                            if (ok) {
                              Navigator.of(context).pop();
                            } else {
                              setState(() {
                                busy = false;
                                failed = true;
                              });
                            }
                          },
                    children: [
                      const UiGlyph(UiGlyphs.arrowRight),
                      Text(
                        active
                            ? widget.onPlay == null
                                  ? l.wlBack
                                  : l.wlContinue
                            : l.rpLineContinue,
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    return PopScope(
      canPop: !busy,
      child: IgnorePointer(
        ignoring: busy,
        child: StudioDialogFrame(
          title: l.gwWorlds,
          glyph: UiGlyphs.branch,
          width: 1520,
          maxHeight: 1050,
          bodyPadding: EdgeInsets.zero,
          headerTrailing: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              UiIconButton(
                glyph: UiGlyphs.clock,
                tooltip: l.rpLineCurrent,
                onPressed: () {
                  marked = album = false;
                  query = '';
                  location++;
                  _select(head);
                },
              ),
              UiIconButton(
                glyph: album ? UiGlyphs.book : UiGlyphs.image,
                tooltip: album ? l.rpLineProse : l.rpLineAlbum,
                onPressed: () => setState(() => album = !album),
              ),
            ],
          ),
          body: Focus(
            autofocus: true,
            focusNode: _reader,
            child: SizedBox(
              height: (MediaQuery.sizeOf(context).height - 145).clamp(360, 955),
              child: LayoutBuilder(
                builder: (context, box) {
                  final routes = album ? _album() : _routes();
                  if (box.maxWidth < 660) {
                    return Column(
                      children: [
                        Expanded(flex: 2, child: routes),
                        ColoredBox(
                          color: c.line,
                          child: const SizedBox(
                            height: 1,
                            width: double.infinity,
                          ),
                        ),
                        Expanded(flex: 3, child: _article(false)),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: (box.maxWidth * (compare != null ? .39 : .66))
                            .clamp(294, box.maxWidth - 320),
                        child: routes,
                      ),
                      ColoredBox(
                        color: c.line,
                        child: const SizedBox(width: 1),
                      ),
                      Expanded(child: _article(box.maxWidth >= 860)),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
