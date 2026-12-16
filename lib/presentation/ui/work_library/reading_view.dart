import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/work_library.dart';
import '../../widgets/navigation/integrated_title_bar.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_inputs.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_text.dart';
import '../kit/ui_popover.dart';
import 'reading_paper.dart';
import 'jacket.dart';
import 'library_actions.dart';

class ReadingView extends StatefulWidget {
  const ReadingView({
    super.key,
    required this.edition,
    required this.actions,
    required this.onExit,
    this.showToc = false,
  });
  final bool showToc;
  final ReadingEdition edition;
  final LibraryActions actions;
  final VoidCallback onExit;
  @override
  State<ReadingView> createState() => _ReadingViewState();
}

class _ReadingViewState extends State<ReadingView> {
  late ReadingEdition edition = widget.edition;
  LibraryActions get actions => widget.actions;
  late int index = edition.chapters
      .indexWhere((c) => c.id == edition.position?.chapter)
      .clamp(0, edition.chapters.length - 1);
  ReadingChapter get chapter => edition.chapters[index];
  late String body = actions.chapterText(edition.work, chapter.id);
  late int offset = edition.position?.offset.toInt() ?? 0;
  final paragraph = GlobalKey();
  final viewport = GlobalKey();
  final scroll = ScrollController();
  late int size = actions.getOption('type') ?? 19;
  late int? paper = actions.getOption('paper');
  ReadingPaper? preview;
  UiPopoverAnchor? anchor;
  String query = '';
  void _closePaper() => setState(() {
    anchor = null;
    preview = null;
  });
  void _toggleToc() => setState(() {
    showToc = !showToc;
    query = '';
  });
  String _excerpt(ReadingChapter ch) {
    final text = actions.chapterText(edition.work, ch.id);
    final start = ch.bookmark!.toInt().clamp(0, text.length);
    return text
        .substring(start, (start + 86).clamp(start, text.length))
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  late bool showToc = widget.showToc || edition.needsLocation;
  bool bookmarks = false;
  bool repositioning = false;
  (double, int, int, double)? layout;

  @override
  void initState() {
    super.initState();
    if (!edition.needsLocation) _save();
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  RenderParagraph get text =>
      paragraph.currentContext!.findRenderObject()! as RenderParagraph;
  double get top => text
      .localToGlobal(
        Offset.zero,
        ancestor: viewport.currentContext!.findRenderObject(),
      )
      .dy;

  // Persist a UTF-16 text position, independent of font size and window width.
  void _save() {
    actions.remember(edition.work, (
      chapter: chapter.id,
      offset: offset.toDouble(),
    ));
  }

  void _restore() {
    repositioning = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final caret = text.getOffsetForCaret(
        TextPosition(offset: offset.clamp(0, body.length)),
        Rect.zero,
      );
      final target = offset == 0 ? 0.0 : scroll.offset + top + caret.dy - 8;
      scroll.jumpTo(target.clamp(0.0, scroll.position.maxScrollExtent));
      repositioning = false;
    });
  }

  void _go(int next, [double? mark]) {
    setState(() {
      index = next;
      offset = mark?.toInt() ?? 0;
      showToc = false;
      body = actions.chapterText(edition.work, chapter.id);
      layout = null;
      _save();
    });
  }

  void _font(int delta) {
    setState(() => size += delta);
    actions.setOption('type', size);
  }

  void _mark() {
    actions.bookmark(
      edition.work,
      chapter.id,
      chapter.bookmark == null ? offset.toDouble() : null,
    );
    setState(() => edition = actions.openBook(edition.work));
  }

  Widget _contents(BuildContext context) {
    final c = context.ui, l = context.l10n;
    final keyword = query.trim().toLowerCase();
    final chapters = edition.chapters.indexed
        .where(
          (entry) =>
              (!bookmarks || entry.$2.bookmark != null) &&
              entry.$2.title.toLowerCase().contains(keyword),
        )
        .toList();
    return Column(
      key: const Key('reading-contents'),
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 5,
            children: [
              UiBtn(
                tone: bookmarks ? UiBtnTone.ghost : UiBtnTone.normal,
                onTap: () => setState(() => bookmarks = false),
                children: [Text(l.wlToc)],
              ),
              UiBtn(
                tone: bookmarks ? UiBtnTone.normal : UiBtnTone.ghost,
                onTap: () => setState(() => bookmarks = true),
                children: [Text(l.wlMarks)],
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: UiSearchField(
            value: query,
            hint: l.wlFindChapter,
            hintColor: c.muted,
            height: 32,
            debounce: Duration.zero,
            onChanged: (value) => setState(() => query = value),
          ),
        ),
        if (edition.needsLocation || chapters.isEmpty)
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              edition.needsLocation ? l.wlLocate : l.wlNoMatch,
              style: UiText.sans(12, color: c.muted),
            ),
          ),
        Expanded(
          child: ListView.builder(
            itemCount: chapters.length,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            itemBuilder: (context, i) {
              final (n, ch) = chapters[i];
              return UiPressable(
                onTap: () => _go(n, bookmarks ? ch.bookmark : null),
                builder: (context, hover) => Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 10,
                    horizontal: 12,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(7),
                    color: n == index
                        ? c.accent.withValues(alpha: c.dark ? .15 : .105)
                        : hover
                        ? c.hover
                        : null,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ch.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                13,
                                color: n == index ? c.accent : c.ink,
                                weight: n == index
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                            if (bookmarks)
                              Text(
                                _excerpt(ch),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: UiText.sans(
                                  11,
                                  color: c.muted,
                                  height: 1.5,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (ch.bookmark != null)
                        UiGlyph(
                          readingRibbon,
                          filled: true,
                          size: 13,
                          color: c.accent,
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    final selected = ReadingPaper.restore(paper, c.dark);
    final sheet = preview ?? selected;
    final ink = sheet.ink;
    final theme = Theme.of(context);
    final surfaceTheme = sheet.themeFor(theme);
    Widget button(
      String path,
      String label,
      VoidCallback? tap, {
      bool marked = false,
    }) => UiBtn(
      tone: UiBtnTone.ghost,
      tooltip: label,
      onTap: tap,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      children: [
        UiGlyph(
          path,
          size: 18,
          filled: marked,
          color: marked ? sheet.accent : sheet.muted,
        ),
      ],
    );
    final last = index + 1 == edition.chapters.length;
    final previous = edition.chapters
        .take(index)
        .fold(0, (words, ch) => words + ch.words);
    final binding = sheet.accent;
    void back() {
      if (anchor != null) {
        _closePaper();
      } else if (showToc) {
        _toggleToc();
      } else {
        widget.onExit();
      }
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): back,
        if (!showToc && anchor == null)
          const SingleActivator(LogicalKeyboardKey.keyB): _mark,
        if (index > 0 && !showToc && anchor == null)
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              _go(index - 1),
        if (!last && !showToc && anchor == null)
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              _go(index + 1),
      },
      child: Focus(
        autofocus: true,
        child: Theme(
          data: surfaceTheme,
          child: WindowChromePage(
            captionHeight: WindowChromeScope.height,
            captionTheme: surfaceTheme,
            child: sheet.surface(
              LayoutBuilder(
                builder: (context, bounds) {
                  final surfaceUi = context.ui;
                  final caption = WindowChromeScope.activeOf(context)
                      ? WindowChromeScope.heightOf(context)
                      : 8.0;
                  final through =
                      bounds.maxWidth >= 1340 &&
                      MediaQuery.textScalerOf(context).scale(13) <= 16;
                  final fullRail = bounds.maxWidth >= 540;
                  final tocRail = showToc && fullRail;
                  final sideLimit = through
                      ? (bounds.maxWidth - 708) / 2 - 82
                      : double.infinity;
                  final footer = Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 9,
                      horizontal: 14,
                    ),
                    child: Row(
                      children: [
                        button(
                          UiGlyphs.chevronLeft,
                          l.wlPrevious,
                          index > 0 ? () => _go(index - 1) : null,
                        ),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: tocRail
                                    ? min(sideLimit, 216.0)
                                    : sideLimit,
                              ),
                              child: GestureDetector(
                                onTap: _toggleToc,
                                child: Text(
                                  chapter.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: UiText.sans(12, color: sheet.muted),
                                ),
                              ),
                            ),
                          ),
                        ),
                        ListenableBuilder(
                          listenable: scroll,
                          builder: (_, _) {
                            final range = scroll.hasClients
                                ? scroll.position.maxScrollExtent
                                : 0;
                            final fraction = range > 0
                                ? (scroll.offset / range).clamp(0.0, 1.0)
                                : 0;
                            final read = previous + chapter.words * fraction;
                            final percent = edition.work.words == 0
                                ? 0
                                : (100 * read / edition.work.words)
                                      .round()
                                      .clamp(0, 100);
                            return Text(
                              '$percent%',
                              key: const Key('reading-progress'),
                              style: UiText.mono(12, color: sheet.muted),
                            );
                          },
                        ),
                        const SizedBox(width: 8),
                        button(
                          UiGlyphs.chevronRight,
                          l.wlNext,
                          last ? null : () => _go(index + 1),
                        ),
                      ],
                    ),
                  );
                  final controls = Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: caption,
                        child: through
                            ? const Row(
                                children: [
                                  Expanded(
                                    child: WindowHeaderDragSurface(
                                      child: SizedBox.expand(),
                                    ),
                                  ),
                                  SizedBox(width: 708),
                                  Expanded(
                                    child: WindowHeaderDragSurface(
                                      child: SizedBox.expand(),
                                    ),
                                  ),
                                ],
                              )
                            : const WindowHeaderDragSurface(
                                child: SizedBox.expand(),
                              ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(15, 7, 15, 11),
                        child: Row(
                          spacing: 6,
                          children: [
                            button(UiGlyphs.arrowLeft, l.wlBack, widget.onExit),
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: tocRail
                                        ? min(sideLimit, 208.0)
                                        : sideLimit,
                                  ),
                                  child: Text(
                                    edition.work.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: literaryType(17, ink),
                                  ),
                                ),
                              ),
                            ),
                            UiBtn(
                              tone: UiBtnTone.ghost,
                              tooltip: l.wlToc,
                              onTap: _toggleToc,
                              color: sheet.muted,
                              children: [
                                const UiGlyph(UiGlyphs.list),
                                if (MediaQuery.sizeOf(context).width > 600)
                                  Text(l.wlToc),
                              ],
                            ),
                            button(
                              UiGlyphs.minus,
                              l.wlSmaller,
                              size > 13 ? () => _font(-1) : null,
                            ),
                            Text(
                              '$size',
                              style: UiText.mono(12, color: sheet.muted),
                            ),
                            button(
                              UiGlyphs.plus,
                              l.wlLarger,
                              size < 36 ? () => _font(1) : null,
                            ),
                            UiPopover(
                              anchor: anchor,
                              onDismiss: _closePaper,
                              builder: (ctx) => Theme(
                                data: selected.themeFor(theme),
                                child: PaperPicker(
                                  selected: selected,
                                  preview: preview,
                                  onPreview: (value) =>
                                      setState(() => preview = value),
                                  onSelect: (value) {
                                    paper = 10 + value.index;
                                    actions.setOption('paper', paper!);
                                    _closePaper();
                                  },
                                ),
                              ),
                              child: Builder(
                                builder: (ctx) =>
                                    button(readingSheet, l.wlPaper, () {
                                      final box =
                                          ctx.findRenderObject()! as RenderBox;
                                      setState(
                                        () => anchor = UiPopoverAnchor(
                                          box.localToGlobal(
                                            box.size.bottomRight(Offset.zero) +
                                                const Offset(0, 7),
                                          ),
                                          alignRight: true,
                                        ),
                                      );
                                    }),
                              ),
                            ),
                            button(
                              readingRibbon,
                              chapter.bookmark == null ? l.wlMark : l.wlUnmark,
                              _mark,
                              marked: chapter.bookmark != null,
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                  return CustomMultiChildLayout(
                    delegate: _ReadingLayoutDelegate(
                      through: through,
                      fullRail: fullRail,
                      tocWidth: 276,
                    ),
                    children: [
                      LayoutId(
                        id: _ReadingSlot.body,
                        child: ColoredBox(
                          color: Colors.transparent,
                          child: LayoutBuilder(
                            builder: (context, area) {
                              final next = (
                                area.maxWidth,
                                size,
                                index,
                                MediaQuery.textScalerOf(
                                  context,
                                ).scale(size.toDouble()),
                              );
                              if (layout != next) {
                                layout = next;
                                _restore();
                              }
                              return NotificationListener<ScrollNotification>(
                                onNotification: (n) {
                                  if (!repositioning && n.depth == 0) {
                                    if (n is ScrollUpdateNotification) {
                                      offset = top >= 0
                                          ? 0
                                          : text
                                                .getPositionForOffset(
                                                  Offset(0, 8 - top),
                                                )
                                                .offset;
                                    } else if (n is ScrollEndNotification) {
                                      _save();
                                    }
                                  }
                                  return false;
                                },
                                child: SingleChildScrollView(
                                  key: viewport,
                                  controller: scroll,
                                  primary: false,
                                  padding: EdgeInsets.fromLTRB(
                                    28,
                                    48 + (through ? caption + 48 : 0),
                                    28,
                                    48,
                                  ),
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 708,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Text(
                                            '${l.wsChapterNumber(index + 1)}   /   ${l.writing_chapters('${edition.chapters.length}')}',
                                            style: UiText.sans(
                                              12,
                                              weight: FontWeight.w600,
                                              color: binding,
                                            ),
                                          ),
                                          const SizedBox(height: 14),
                                          Text(
                                            chapter.title,
                                            style: literaryType(29, ink),
                                          ),
                                          const SizedBox(height: 30),
                                          SelectionArea(
                                            child: Builder(
                                              builder: (ctx) => RichText(
                                                key: paragraph,
                                                selectionRegistrar:
                                                    SelectionContainer.maybeOf(
                                                      ctx,
                                                    ),
                                                selectionColor: sheet.accent
                                                    .withValues(alpha: .28),
                                                textScaler:
                                                    MediaQuery.textScalerOf(
                                                      ctx,
                                                    ),
                                                text: TextSpan(
                                                  text: body,
                                                  style:
                                                      literaryType(
                                                        size.toDouble(),
                                                        ink,
                                                      ).copyWith(
                                                        fontWeight:
                                                            FontWeight.w400,
                                                        height: 1.94,
                                                      ),
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 52),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      if (showToc)
                        LayoutId(
                          id: _ReadingSlot.tocSurface,
                          child: sheet.surface(
                            DecoratedBox(
                              key: const Key('reading-toc-surface'),
                              decoration: BoxDecoration(
                                color: surfaceUi.panel.withValues(alpha: .56),
                                border: Border(
                                  right: BorderSide(color: surfaceUi.line),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (showToc)
                        LayoutId(
                          id: _ReadingSlot.tocBody,
                          child: Builder(builder: _contents),
                        ),
                      LayoutId(id: _ReadingSlot.header, child: controls),
                      LayoutId(id: _ReadingSlot.footer, child: footer),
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

enum _ReadingSlot { body, tocSurface, tocBody, header, footer }

class _ReadingLayoutDelegate extends MultiChildLayoutDelegate {
  _ReadingLayoutDelegate({
    required this.through,
    required this.fullRail,
    required this.tocWidth,
  });

  final bool through;
  final bool fullRail;
  final double tocWidth;

  @override
  void performLayout(Size size) {
    final headerSize = layoutChild(
      _ReadingSlot.header,
      BoxConstraints.tightFor(width: size.width),
    );
    positionChild(_ReadingSlot.header, Offset.zero);

    final footerSize = layoutChild(
      _ReadingSlot.footer,
      BoxConstraints.tightFor(width: size.width),
    );
    final footerTop = (size.height - footerSize.height).clamp(0.0, size.height);
    positionChild(_ReadingSlot.footer, Offset(0, footerTop));

    final middleHeight = (footerTop - headerSize.height).clamp(
      0.0,
      size.height,
    );
    if (through) {
      layoutChild(_ReadingSlot.body, BoxConstraints.tight(size));
      positionChild(_ReadingSlot.body, Offset.zero);
    } else {
      layoutChild(
        _ReadingSlot.body,
        BoxConstraints.tight(Size(size.width, middleHeight)),
      );
      positionChild(_ReadingSlot.body, Offset(0, headerSize.height));
    }

    if (hasChild(_ReadingSlot.tocSurface)) {
      final railWidth = tocWidth.clamp(0.0, size.width);
      final surfaceTop = fullRail ? 0.0 : headerSize.height;
      final surfaceHeight = fullRail ? size.height : middleHeight;
      layoutChild(
        _ReadingSlot.tocSurface,
        BoxConstraints.tight(Size(railWidth, surfaceHeight)),
      );
      positionChild(_ReadingSlot.tocSurface, Offset(0, surfaceTop));
    }
    if (hasChild(_ReadingSlot.tocBody)) {
      final railWidth = tocWidth.clamp(0.0, size.width);
      layoutChild(
        _ReadingSlot.tocBody,
        BoxConstraints.tight(Size(railWidth, middleHeight)),
      );
      positionChild(_ReadingSlot.tocBody, Offset(0, headerSize.height));
    }
  }

  @override
  bool shouldRelayout(_ReadingLayoutDelegate oldDelegate) =>
      through != oldDelegate.through ||
      fullRail != oldDelegate.fullRail ||
      tocWidth != oldDelegate.tocWidth;
}
