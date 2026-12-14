import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/game_project.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/ui_anchored_menu.dart';
import '../kit/ui_block_pill.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_inputs.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import '../text_studio/text_studio_v2_dialogs.dart';
import '../work_library/jacket.dart';
import 'world_shelf.dart';

part 'world_cards.dart';
part 'world_editing.dart';
part 'world_links.dart';
part 'world_test.dart';

/// The project and the original book share display, filters and editing.
/// The caller owns persistence. Only project pages can mount other books.
class WorldDesk extends StatefulWidget {
  const WorldDesk({
    super.key,
    required this.world,
    required this.title,
    required this.change,
    required this.artwork,
    required this.attach,
    this.shelf,
    this.original,
    this.loose = false,
    this.exportWorldInfo,
    this.convert,
    this.banner,
    this.pictures = const {},
  });
  final GameWorld world;
  final String title;
  final ValueChanged<VoidCallback> change;
  final WorldShelf? shelf;
  final TextLorebookGroup? original;
  final bool loose;
  final VoidCallback? exportWorldInfo;
  final ValueChanged<String>? convert;
  final String? banner;
  final Set<String> pictures;
  final ImageProvider Function(String id) artwork;
  final Future<String?> Function() attach;

  @override
  State<WorldDesk> createState() => _WorldDeskState();
}

class _WorldDeskState extends State<WorldDesk> {
  GameWorld get book => widget.world;
  bool get local => widget.original == null && !widget.loose;
  WorldShelf? get shelf => widget.shelf;
  late bool dense = book.entries.length > 36;
  final checked = <String>{};
  final focus = FocusNode();
  String query = '';
  String? category;
  String? filter;
  String message = '';
  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  void _refresh(VoidCallback callback) => setState(callback);

  void change(VoidCallback action) {
    if (!mounted) return;
    widget.change(action);
    setState(() {
      message = '';
      checked.retainAll(book.entries.map((e) => e.id));
    });
  }

  bool _accept(TextLorebookEntry e) {
    if (category != null && e.category != category) return false;
    final fits = switch (filter) {
      null => true,
      'here' => e.groupId == null,
      'linked' => e.groupId != null,
      'on' => book.enabled(e),
      'off' => !book.enabled(e),
      _ => e.triggerMode.name == filter,
    };
    return fits &&
        (query.trim().isEmpty ||
            [
              e.name,
              e.content,
              ...e.keys,
              ...e.secondaryKeys,
            ].any((s) => s.toLowerCase().contains(query.trim().toLowerCase())));
  }

  Widget _bookMenu(bool compact) {
    final l = context.l10n;
    return UiAnchoredMenu(
      right: true,
      trigger: (open) => compact
          ? UiIconBox(
              key: const Key('world-tools'),
              tooltip: l.gwWorldBooks,
              glyph: UiGlyphs.book,
              onTap: open,
            )
          : UiBtn(
              key: const Key('world-tools'),
              tone: UiBtnTone.ghost,
              onTap: open,
              children: [
                const UiGlyph(UiGlyphs.book, size: 14),
                Text(l.gwWorldBooks),
                const UiGlyph(UiGlyphs.chevronDown, size: 11),
              ],
            ),
      items: [
        if (shelf != null) ...[
          UiMenuItem(
            label: l.gwWorldImport,
            glyph: UiGlyphs.upload,
            onTap: _import,
          ),
          UiMenuItem(
            label: l.textStudio_exportLorebook,
            glyph: UiGlyphs.download,
            enabled: book.entries.isNotEmpty,
            onTap: () => shelf!.exportFile(widget.title, book),
          ),
          if (widget.exportWorldInfo != null)
            UiMenuItem(
              label: 'SillyTavern · World Info',
              glyph: UiGlyphs.download,
              enabled: book.entries.isNotEmpty,
              onTap: widget.exportWorldInfo!,
            ),
          if (local) ...[
            UiMenuItem(
              label: l.gwWorldLink,
              glyph: UiGlyphs.link,
              divider: true,
              onTap: _mount,
            ),
            UiMenuItem(
              label: l.gwWorldStore,
              glyph: UiGlyphs.copy,
              enabled: book.entries.isNotEmpty,
              onTap: _store,
            ),
          ],
        ],
        if (!local && widget.original != null && shelf != null)
          UiMenuItem(
            label: l.gwWorldCreate,
            glyph: UiGlyphs.dice,
            divider: true,
            onTap: () => shelf!.create(widget.original!),
          ),
      ],
    );
  }

  Widget _header(double width) {
    final l = context.l10n, c = context.ui;
    final count = book.entries.where(book.isActor).length;
    final narrow = width < 470;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 3,
            children: [
              Text(
                local ? l.gwWorld : widget.title,
                style: literaryType(narrow ? 21 : 24, c.ink),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                '$count ${l.gwWorldCast}   ·   ${book.entries.length} ${l.gwWorldCount}',
                style: UiText.sans(12, color: c.muted),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        if (shelf != null) _bookMenu(narrow),
        const SizedBox(width: 8),
        UiBtn(
          key: const Key('world-new'),
          onTap: () => _edit(),
          tone: UiBtnTone.solid,
          tooltip: l.gwWorldAdd,
          children: [
            const UiGlyph(UiGlyphs.plus, size: 14),
            if (width > 330) Text(l.gwWorldAdd),
          ],
        ),
      ],
    );
  }

  Widget _filters(double width) {
    final l = context.l10n, c = context.ui;
    final names = {
      for (final v in LorebookTriggerMode.values)
        v.name: lorebookTriggerModeLabel(v),
      'on': l.rpGameStarted,
      'off': l.rpGameStopped,
      if (local) 'here': l.gwWorldMine,
      if (local) 'linked': l.gwWorldLinked,
    };
    final labels = [
      ...book.labels,
      if (book.entries.any((e) => e.category.isEmpty)) '',
    ];
    void setFilter(String? key) => setState(() {
      filter = key;
      checked.clear();
    });
    return Column(
      spacing: 12,
      children: [
        Row(
          spacing: 6,
          children: [
            Expanded(
              child: UiSearchField(
                showSlashHint: true,
                key: const Key('world-search'),
                value: query,
                focusNode: focus,
                debounce: const Duration(milliseconds: 90),
                hint: l.gwWorldHint,
                onChanged: (s) => setState(() {
                  query = s;
                  checked.clear();
                }),
              ),
            ),
            UiAnchoredMenu(
              right: true,
              trigger: (open) => width < 460
                  ? UiIconBox(
                      key: const Key('world-filter'),
                      glyph: UiGlyphs.bolt,
                      tooltip: l.gwWorldTrigger,
                      onTap: open,
                      color: filter != null ? c.accent : null,
                    )
                  : UiBtn(
                      key: const Key('world-filter'),
                      tone: UiBtnTone.ghost,
                      onTap: open,
                      color: filter != null ? c.accent : null,
                      children: [
                        Text(names[filter] ?? l.gwWorldTrigger),
                        const UiGlyph(UiGlyphs.chevronDown, size: 10),
                      ],
                    ),
              items: [
                UiMenuItem(
                  label: l.wlAll,
                  checked: filter == null,
                  onTap: () => setFilter(null),
                ),
                for (final item in names.entries)
                  UiMenuItem(
                    label: item.value,
                    checked: filter == item.key,
                    divider: item.key == 'here' || item.key == 'on',
                    onTap: () => setFilter(item.key),
                  ),
                UiMenuItem(
                  key: const Key('world-test'),
                  label: l.gwWorldTest,
                  glyph: UiGlyphs.bolt,
                  divider: true,
                  onTap: () => showWorldTest(
                    context,
                    book,
                    shelf?.recent(),
                    change,
                    saveSettings: local,
                  ),
                ),
              ],
            ),
            UiIconBox(
              key: const Key('world-mode'),
              glyph: dense ? UiGlyphs.grid : UiGlyphs.list,
              tooltip: dense ? l.gwWorldViews : l.gwWorldRows,
              onTap: () => setState(() {
                dense = !dense;
                checked.clear();
              }),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final key in [null, ...labels])
                    UiFilterChip(
                      key: ValueKey('world-cat-$key'),
                      label: key == null ? l.wlAll : lorebookCategoryLabel(key),
                      selected: key == category,
                      onTap: () => setState(() {
                        category = key;
                        checked.clear();
                      }),
                    ),
                  UiIconBox(
                    key: const Key('world-categories'),
                    glyph: UiGlyphs.pencil,
                    tooltip: l.gwWorldType,
                    glyphSize: 12,
                    size: 26,
                    color: c.faint,
                    onTap: _manage,
                  ),
                ],
              ),
            ),
            if (local && shelf != null)
              UiIconBox(
                key: const Key('world-cast'),
                glyph: UiGlyphs.userPlus,
                tooltip: l.gwWorldChoose,
                onTap: _cast,
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final l = context.l10n, c = context.ui, width = constraints.maxWidth;
      final list = book.entries.where(_accept).toList();
      final cast = list.where(book.isActor).toList();
      final illustrated =
          cast.any((e) => e.illustration != null) || widget.banner != null;
      final settings = list.where((e) => !book.isActor(e)).toList();
      final changes = _updates();
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.slash): focus.requestFocus,
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 18,
          children: [
            _header(width),
            if (widget.original case final original?
                when original.description.trim().isNotEmpty)
              _CodexExpandableDescription(
                key: ValueKey(original.id),
                text: original.description,
              ),
            if (book.entries.isNotEmpty ||
                query.isNotEmpty ||
                category != null ||
                !local)
              _filters(width),
            if (changes.isNotEmpty)
              UiBtn(
                tone: UiBtnTone.ghost,
                color: c.amber,
                onTap: _mount,
                children: [
                  const UiGlyph(UiGlyphs.refresh, size: 14),
                  Flexible(
                    child: Text(
                      '${l.gwWorldChanged} · ${changes.join('、')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            if (message.isNotEmpty)
              Text(message, style: UiText.sans(12, color: c.muted)),
            if (list.isEmpty)
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 55),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 10,
                    children: [
                      UiGlyph(
                        book.entries.isEmpty ? UiGlyphs.globe : UiGlyphs.search,
                        size: 28,
                        color: c.faint,
                      ),
                      Text(
                        book.entries.isEmpty
                            ? l.gwWorldNone
                            : l.localGallery_noMatchingResults,
                        style: UiText.sans(
                          15,
                          color: c.ink,
                          weight: FontWeight.w600,
                        ),
                      ),
                      if (book.entries.isEmpty && local && shelf != null) ...[
                        Text(
                          l.gwWorldStart,
                          style: UiText.sans(12.5, color: c.muted),
                          textAlign: TextAlign.center,
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          alignment: WrapAlignment.center,
                          children: [
                            UiBtn(
                              onTap: _cast,
                              children: [
                                const UiGlyph(UiGlyphs.userPlus, size: 14),
                                Text(l.gwWorldChoose),
                              ],
                            ),
                            UiBtn(
                              onTap: _mount,
                              children: [
                                const UiGlyph(UiGlyphs.book, size: 14),
                                Text(l.gwWorldLink),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              )
            else if (dense) ...[
              _bulk(list),
              Column(children: [for (final e in list) _entry(e, true, width)]),
            ] else ...[
              if (cast.isNotEmpty)
                _grid(
                  width,
                  cast,
                  !illustrated
                      ? (width >= 640 ? 2 : 1)
                      : width >= 660
                      ? 3
                      : width >= 425
                      ? 2
                      : 1,
                  illustrated,
                ),
              if (settings.isNotEmpty) ...[
                if (cast.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      spacing: 8,
                      children: [
                        Text(
                          l.gwWorldScene,
                          style: UiText.sans(
                            14,
                            color: c.ink,
                            weight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${settings.length}',
                          style: UiText.mono(11, color: c.faint),
                        ),
                      ],
                    ),
                  ),
                _grid(width, settings, width >= 638 ? 2 : 1, false),
              ],
            ],
            const SizedBox(height: 12),
          ],
        ),
      );
    },
  );
}

class _CodexExpandableDescription extends StatefulWidget {
  const _CodexExpandableDescription({super.key, required this.text});

  final String text;

  @override
  State<_CodexExpandableDescription> createState() =>
      _CodexExpandableDescriptionState();
}

class _CodexExpandableDescriptionState
    extends State<_CodexExpandableDescription> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final trimmed = widget.text.trim();
    if (trimmed.isEmpty) return const SizedBox.shrink();
    final c = context.ui;
    final style = UiText.sans(12.5, color: c.muted, height: 1.55);
    final isZh = Localizations.localeOf(context).languageCode.startsWith('zh');

    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: trimmed, style: style),
          maxLines: 3,
          textScaler: MediaQuery.textScalerOf(context),
          textDirection: Directionality.of(context),
        )..layout(maxWidth: constraints.maxWidth);
        final overflows = painter.didExceedMaxLines;
        painter.dispose();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(
              trimmed,
              key: const Key('codex-header-description'),
              maxLines: _expanded ? null : 3,
              overflow: _expanded
                  ? TextOverflow.visible
                  : TextOverflow.ellipsis,
              style: style,
            ),
            if (overflows)
              InkWell(
                key: const Key('codex-header-description-toggle'),
                onTap: () => setState(() => _expanded = !_expanded),
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 1,
                  ),
                  child: Text(
                    _expanded
                        ? (isZh ? '收起简介' : 'Show less')
                        : (isZh ? '展开全部' : 'Show more'),
                    style: UiText.sans(
                      11.5,
                      weight: FontWeight.w500,
                      color: c.accent,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
