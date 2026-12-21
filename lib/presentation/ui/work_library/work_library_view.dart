import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/work_library.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../data/models/game_project.dart';
import '../game_workshop/scene_player.dart';
import '../writing_studio/writing_studio_contract.dart'
    show WritingArchivistPalette;
import '../../widgets/navigation/integrated_title_bar.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../kit/ui_anchored_menu.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_inputs.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import 'jacket.dart';
import 'jacket_designer.dart';
import 'library_actions.dart';
import 'reading_view.dart';

enum _Filter { all, recent, favorites, hidden }

class WorkLibraryView extends StatefulWidget {
  const WorkLibraryView({
    super.key,
    required this.books,
    required this.actions,
    this.sourceRevision,
  });
  final bool books;
  final LibraryActions actions;
  final Object? sourceRevision;
  @override
  State<WorkLibraryView> createState() => _WorkLibraryViewState();
}

class _WorkLibraryViewState extends State<WorkLibraryView> {
  LibraryActions get actions => widget.actions;
  bool get books => widget.books;
  String get scope => books ? 'books' : 'games';
  late List<LibraryWork> works = actions.load();
  late int density = actions.getOption('$scope.density') ?? 1;
  late bool spines = books && actions.getOption('spines') == 1;
  late int order =
      actions.getOption('$scope.order') ??
      (actions.getOption('$scope.title') == 1 ? 1 : 0);
  bool decorating = false;
  String query = '';
  String? group, selected;
  final search = FocusNode();
  final covers = <String, JacketArt>{};
  final banners = <String, Uint8List?>{};
  _Filter filter = _Filter.all;
  ReadingEdition? reading;
  bool showToc = false;
  GameSession? playing, _inspected;
  GameEntry _entry = GameEntry.play;
  String? _chosenSave;

  LibrarySave? _currentSave(List<LibrarySave> saves) =>
      saves.where((s) => s.id == _chosenSave).firstOrNull ?? saves.firstOrNull;

  GameSession _read(String id) {
    if (_inspected?.id != id) _inspected = actions.resume(id);
    return _inspected!;
  }

  void _play(GameSession run, [GameEntry entry = GameEntry.play]) {
    if (entry == GameEntry.play) actions.visit(run);
    setState(() {
      playing = run;
      _entry = entry;
    });
  }

  final _grid = ScrollController();
  (int, double, String?)? _gridLayout;
  Color _headerTint(BuildContext context) {
    final c = context.ui;
    return (books ? c.goldInk : c.accent).withValues(
      alpha: c.dark ? .052 : .06,
    );
  }

  PointerDownEvent? _down;
  PointerDownEvent? _lastSelection;

  // Opening the inspector can reflow the grid under the cursor. Resolve the
  // second click against the first selection before dispatching to a new tile.
  void _pointer(PointerDownEvent event, LibraryWork? current) {
    final previous = _lastSelection;
    _lastSelection = null;
    _down = event;
    if (previous == null ||
        current == null ||
        !current.listed ||
        event.buttons != kPrimaryButton ||
        event.timeStamp - previous.timeStamp > kDoubleTapTimeout ||
        (event.position - previous.position).distance > kDoubleTapSlop) {
      return;
    }
    GestureBinding.instance.cancelPointer(event.pointer);
    _open(current);
  }

  @override
  void didUpdateWidget(covariant WorkLibraryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sourceRevision != widget.sourceRevision) {
      works = actions.load();
    }
  }

  @override
  void dispose() {
    search.dispose();
    _grid.dispose();
    super.dispose();
  }

  void _refresh() {
    setState(() {
      works = actions.load();
      if (!works.any((w) => w.group == group)) group = null;
    });
  }

  void _filter(VoidCallback change) {
    setState(() {
      selected = null;
      decorating = false;
      change();
    });
    if (_grid.hasClients) _grid.jumpTo(0);
  }

  bool _useHost(LibraryWork work, HostedGame host) =>
      host.requiresHost ||
      host.enabled && (actions.getOption('host.${work.id}') ?? 1) == 1;

  Future<void> _launchHost(LibraryWork work, HostedGame host) async {
    if (work.stageRp) {
      await actions.openHost(work, null, false);
      return;
    }
    final l = context.l10n, c = context.ui;
    var director = false;
    final confirmed = await showStudioDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, set) => StudioDialogFrame(
          title: work.title,
          subtitle: '${l.gwHostMode} · v${work.edition}',
          glyph: UiGlyphs.book,
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(
                host.model ?? l.modelSettings_noModelSelected,
                style: UiText.sans(14, color: c.ink, weight: FontWeight.w600),
              ),
              Text(l.gwHostReady, style: UiText.sans(13, color: c.muted)),
              if (host.director && host.model != null)
                UiPressable(
                  onTap: () => set(() => director = !director),
                  builder: (_, hover) => Row(
                    spacing: 12,
                    children: [
                      Expanded(
                        child: Text(
                          l.gwCuePermit,
                          style: UiText.sans(
                            12,
                            color: hover ? c.ink : c.muted,
                          ),
                        ),
                      ),
                      UiSwitch(value: director, activeColor: c.goldInk),
                    ],
                  ),
                ),
            ],
          ),
          actions: [
            UiBtn(
              tone: UiBtnTone.ghost,
              onTap: () => Navigator.pop(ctx),
              children: [Text(l.common_cancel)],
            ),
            UiBtn(
              tone: UiBtnTone.solid,
              onTap: host.model == null ? null : () => Navigator.pop(ctx, true),
              children: [Text(l.gwHostStart)],
            ),
          ],
        ),
      ),
    );
    if (confirmed == true && mounted) {
      await actions.openHost(work, null, director);
    }
  }

  Future<void> _import() async {
    final result = await actions.importGame();
    if (result == null || !mounted) return;
    final work = result.work;
    _filter(() {
      query = '';
      group = null;
      filter = _Filter.all;
      works = actions.load();
      selected = work.id;
      covers.remove(work.id);
      banners.remove(work.id);
      if (result.play) playing = actions.start(work);
    });
  }

  void _open(LibraryWork work) {
    if (!work.listed) return;
    if (books) {
      setState(() => reading = actions.openBook(work));
    } else if (work.edition > 0) {
      final host = actions.hosted(work);
      if (_useHost(work, host)) {
        final saved = _currentSave(host.sessions);
        if (saved == null) {
          _launchHost(work, host);
        } else {
          actions.openHost(work, saved.id, false);
        }
        return;
      }
      final last = _currentSave(actions.plays(work.id));
      if (last == null) {
        setState(() => playing = actions.start(work));
      } else {
        _play(_read(last.id));
      }
    } else {
      actions.onPlay(work);
    }
  }

  Future<void> _pick(LibraryWork work, LibraryArt slot, bool reset) async {
    await actions.changeArt(work.id, slot, reset);
    if (!mounted) return;
    setState(() {
      covers.remove(work.id);
      banners.remove(work.id);
    });
  }

  JacketArt _image(LibraryWork work) =>
      covers.putIfAbsent(work.id, () => actions.jacket(work.id));

  @override
  Widget build(BuildContext context) {
    final reader = reading;
    // Keep the shelf mounted while the reading surface owns the caption colors.
    return Stack(
      fit: StackFit.expand,
      children: [
        Visibility(
          visible: reader == null,
          maintainState: true,
          child: WindowChromePage(
            captionHeight: WindowChromeScope.height,
            child: Builder(builder: _buildLibrary),
          ),
        ),
        if (reader != null)
          ReadingView(
            edition: reader,
            showToc: showToc,
            actions: actions,
            onExit: () {
              reading = null;
              showToc = false;
              _refresh();
            },
          ),
      ],
    );
  }

  Widget _buildLibrary(BuildContext context) {
    final c = context.ui;
    final groups =
        works
            .where(
              (w) =>
                  w.listed == (filter != _Filter.hidden) && w.group.isNotEmpty,
            )
            .map((w) => w.group)
            .toSet()
            .toList()
          ..sort();
    final visible = works
        .where(
          (w) =>
              w.listed == (filter != _Filter.hidden) &&
              (filter != _Filter.favorites || w.favorite) &&
              (filter != _Filter.recent ||
                  w.opened != null ||
                  w.edition == 0) &&
              (group == null || group == w.group) &&
              [w.title, w.imprint.author, w.imprint.subtitle, w.group].any(
                (field) =>
                    field.toLowerCase().contains(query.trim().toLowerCase()),
              ),
        )
        .toList();
    if (filter == _Filter.recent || order == 2) {
      visible.sort(
        (a, b) => (b.opened ?? b.lastUsed).compareTo(a.opened ?? a.lastUsed),
      );
    } else if (order == 1) {
      visible.sort((a, b) => a.title.compareTo(b.title));
    } else {
      visible.sort((a, b) => b.accession.compareTo(a.accession));
    }
    final current = visible.where((w) => w.id == selected).firstOrNull;
    final dragHeight = WindowChromeScope.activeOf(context)
        ? WindowChromeScope.heightOf(context)
        : 8.0;
    return ColoredBox(
      color: c.page,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (playing == null)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: dragHeight,
              child: ColoredBox(
                color: works.isEmpty ? c.page : _headerTint(context),
              ),
            ),
          Visibility(
            visible: playing == null,
            maintainState: true,
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () {
                  if (search.hasFocus) {
                    search.unfocus();
                  } else {
                    setState(() => selected = null);
                  }
                },
                if (works.isNotEmpty) ...{
                  const SingleActivator(LogicalKeyboardKey.keyF, control: true):
                      search.requestFocus,
                  const SingleActivator(LogicalKeyboardKey.slash):
                      search.requestFocus,
                },
              },
              child: Focus(
                autofocus: true,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final narrow = box.maxWidth < 980;
                    final width = box.maxWidth.clamp(0.0, 396.0);
                    final docked = !narrow && current != null;
                    return Listener(
                      onPointerDown: (event) => _pointer(event, current),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Padding(
                            padding: EdgeInsets.only(
                              top: dragHeight,
                              right: docked ? width : 0,
                            ),
                            child: _shelves(
                              context,
                              visible,
                              groups,
                              current,
                              box.maxWidth - (docked ? width : 0),
                              box.maxWidth,
                            ),
                          ),
                          if (current != null) ...[
                            if (narrow)
                              Positioned.fill(
                                top: dragHeight,
                                child: GestureDetector(
                                  onTap: () => setState(() => selected = null),
                                  child: const ColoredBox(
                                    color: Colors.black38,
                                  ),
                                ),
                              ),
                            Positioned(
                              key: ValueKey('detail-${current.id}'),
                              top: 0,
                              bottom: 0,
                              right: 0,
                              width: width,
                              child: _details(current, groups, dragHeight),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          if (playing case final session?)
            ScenePlayer(
              sounds: actions.sounds,
              session: session,
              entry: _entry,
              onEnter: actions.visit,
              readLayout: (key) =>
                  actions.getOption('layout.${session.work}.$key'),
              saveLayout: (key, value) =>
                  actions.setOption('layout.${session.work}.$key', value),
              orbit: actions.orbit,
              artwork: actions.artwork,
              advance: actions.advance,
              adjustPanel: actions.adjustPanel,
              advanceProgram: actions.advanceProgram,
              surface: actions.surface,
              annotate: actions.annotate,
              onExit: () {
                _inspected = playing = null;
                _entry = GameEntry.play;
                _refresh();
              },
            ),
          if (playing == null)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: dragHeight,
              child: const WindowHeaderDragSurface(child: SizedBox.expand()),
            ),
        ],
      ),
    );
  }

  Widget _gameActions(
    BuildContext context, {
    bool narrow = false,
    bool compact = false,
  }) {
    final l = context.l10n;
    final empty = works.isEmpty;
    final size = empty ? UiBtnSize.large : UiBtnSize.normal;
    final archives = UiBtn(
      tone: UiBtnTone.ghost,
      onTap: actions.onArchives,
      tooltip: compact ? l.wlArchives : null,
      children: [
        const UiGlyph(UiGlyphs.clock),
        if (!compact) Text(l.wlArchives),
      ],
    );
    final buttons = Wrap(
      spacing: compact ? 4 : 10,
      runSpacing: 8,
      alignment: empty ? WrapAlignment.center : WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        UiAnchoredMenu(
          right: true,
          trigger: (open) => UiBtn(
            key: const ValueKey('game-import'),
            size: size,
            tone: empty ? UiBtnTone.normal : UiBtnTone.ghost,
            tooltip: narrow ? l.common_import : null,
            onTap: open,
            children: [
              const UiGlyph(UiGlyphs.upload),
              if (!narrow) Text(l.common_import),
            ],
          ),
          items: [
            UiMenuItem(
              key: const Key('game-import-package'),
              label: l.gwShareReceive,
              subtitle: '.wofgame',
              glyph: UiGlyphs.archive,
              onTap: _import,
            ),
            UiMenuItem(
              key: const Key('game-import-story'),
              label: l.rpImportStory,
              subtitle: l.rpImportStoryHint,
              wrapSubtitle: true,
              glyph: UiGlyphs.book,
              onTap: actions.importStory,
            ),
          ],
        ),
        if (!empty) archives,
        UiBtn(
          size: size,
          tone: UiBtnTone.solid,
          onTap: actions.onCreate,
          children: [const UiGlyph(UiGlyphs.plus), Text(l.wlRP)],
        ),
      ],
    );
    if (!empty) return buttons;
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [buttons, archives],
    );
  }

  Widget _shelves(
    BuildContext context,
    List<LibraryWork> visible,
    List<String> groups,
    LibraryWork? current,
    double width,
    double shelfWidth,
  ) {
    final l = context.l10n, c = context.ui;
    if (works.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              JacketFan(books: books),
              const SizedBox(height: 18),
              Text(
                books ? l.wlBooks : l.wlGames,
                style: literaryType(29, c.ink),
              ),
              const SizedBox(height: 9),
              Text(
                books ? l.wlEmptyBooks : l.wlEmptyGames,
                style: UiText.sans(14, color: c.muted),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              if (books)
                UiBtn(
                  size: UiBtnSize.large,
                  tone: UiBtnTone.solid,
                  onTap: actions.onCreate,
                  children: [const UiGlyph(UiGlyphs.pencil), Text(l.gwWriting)],
                )
              else
                _gameActions(context),
            ],
          ),
        ),
      );
    }
    final narrow = width < 840;
    final compact = width < 475;
    final tint = books ? c.goldInk : c.accent;
    final pad = shelfWidth < 840 ? 18.0 : 48.0;
    Widget tab(_Filter option, String title) {
      final on = filter == option;
      return Semantics(
        selected: on,
        button: true,
        child: UiPressable(
          onTap: () => _filter(() {
            filter = option;
            group = null;
          }),
          builder: (_, hover) {
            final ink = on
                ? tint
                : hover
                ? c.ink
                : c.muted;
            return Container(
              height: 38,
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: on ? tint : Colors.transparent,
                    width: 2,
                  ),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  if (option == _Filter.favorites)
                    UiGlyph(UiGlyphs.star, size: 13, color: ink),
                  Text(
                    title,
                    style: UiText.sans(
                      13,
                      color: ink,
                      weight: on ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: EdgeInsets.fromLTRB(pad, 17, pad, 0),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.line)),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [_headerTint(context), tint.withValues(alpha: .018)],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 14,
                runSpacing: 10,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 13,
                    children: [
                      Text(
                        books ? l.wlBooks : l.wlGames,
                        style: literaryType(26, c.ink),
                      ),
                      Text(
                        '${visible.length} ${books ? l.wlBookCount : l.wlGameCount}',
                        style: UiText.sans(12, color: c.muted),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: compact ? 4 : 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: compact
                            ? (width - 260).clamp(96.0, 175.0)
                            : narrow
                            ? 175
                            : 215,
                        child: UiSearchField(
                          showSlashHint: true,
                          value: query,
                          focusNode: search,
                          height: 34,
                          debounce: Duration.zero,
                          hint: l.wlSearch,
                          onChanged: (v) => _filter(() => query = v),
                        ),
                      ),
                      if (books)
                        UiSegmented<bool>(
                          values: const [false, true],
                          selected: spines,
                          labelOf: (s) => s ? l.wlSpines : l.wlCovers,
                          onChanged: (v) {
                            _filter(() => spines = v);
                            actions.setOption('spines', v ? 1 : 0);
                          },
                        )
                      else
                        _gameActions(context, narrow: narrow, compact: compact),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 17),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                runSpacing: 5,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: narrow ? 14 : 23,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      tab(_Filter.all, l.wlAll),
                      tab(_Filter.recent, l.wlRecentTab),
                      tab(_Filter.favorites, l.wlFavorites),
                      if (works.any((w) => !w.listed))
                        tab(_Filter.hidden, l.wlHidden),
                      if (groups.isNotEmpty)
                        SizedBox(
                          width: 128,
                          child: StudioSelect<String>(
                            height: 28,
                            compact: true,
                            value: group ?? '',
                            options: [
                              StudioSelectOption(value: '', label: l.wlGroup),
                              for (final g in groups)
                                StudioSelectOption(value: g, label: g),
                            ],
                            onChanged: (v) =>
                                _filter(() => group = v.isEmpty ? null : v),
                          ),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (filter != _Filter.recent)
                        UiBtn(
                          tone: UiBtnTone.ghost,
                          onTap: () {
                            _filter(() => order = (order + 1) % 3);
                            actions.setOption('$scope.order', order);
                          },
                          children: [
                            const UiGlyph(UiGlyphs.sort, size: 14),
                            Text([l.wlOrder, l.wlTitle, l.wlRecent][order]),
                          ],
                        ),
                      UiIconButton(
                        glyph: UiGlyphs.sizes,
                        tooltip: l.wlDensity,
                        onPressed: () {
                          _filter(() => density = (density + 1) % 3);
                          actions.setOption('$scope.density', density);
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: _covers(context, visible, current, shelfWidth),
          ),
        ),
      ],
    );
  }

  Widget _covers(
    BuildContext context,
    List<LibraryWork> visible,
    LibraryWork? current,
    double shelfWidth,
  ) {
    final l = context.l10n, c = context.ui;
    return visible.isEmpty
        ? Center(
            child: Text(
              l.wlNoMatch,
              style: UiText.sans(14, color: c.muted),
              textAlign: TextAlign.center,
            ),
          )
        : LayoutBuilder(
            builder: (context, area) {
              final spacing = spines ? 2.0 : (shelfWidth >= 840 ? 22.0 : 15.0);
              final requested = spines
                  ? [60, 82, 101][density]
                  : [158, books ? 218 : 240, 289][density];
              final columns =
                  ((area.maxWidth + spacing) / (requested + spacing))
                      .floor()
                      .clamp(1, 100);
              final width = requested.toDouble().clamp(0.0, area.maxWidth);
              final height = spines
                  ? (width * 4.45).clamp(180.0, 390.0)
                  : width * 1.5;
              final extent =
                  height +
                  (spines
                      ? 48
                      : books
                      ? 38
                      : 22);
              final gridLayout = (columns, height, current?.id);
              if (_gridLayout != gridLayout) {
                _gridLayout = gridLayout;
                if (current != null) {
                  final top = 27 + visible.indexOf(current) ~/ columns * extent;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted ||
                        !_grid.hasClients ||
                        _gridLayout != gridLayout) {
                      return;
                    }
                    final pos = _grid.position;
                    final target = pos.pixels
                        .clamp(
                          top -
                              (pos.viewportDimension - height).clamp(
                                0.0,
                                double.infinity,
                              ),
                          top,
                        )
                        .clamp(0.0, pos.maxScrollExtent);
                    if (target != pos.pixels) _grid.jumpTo(target);
                  });
                }
              }
              Widget tile(LibraryWork work) => SizedBox(
                width: width,
                height: height - (spines ? (jacketPrint(work) % 4) * 9.0 : 0),
                child: _CoverTile(
                  key: ValueKey(work.id),
                  work: work,
                  cover: spines
                      ? BookSpine(work: work)
                      : WorkJacket(work: work, image: _image(work)),
                  spines: spines,
                  selected: work.id == current?.id,
                  onSelect: () => setState(() {
                    decorating = false;
                    _chosenSave = null;
                    selected = work.id == selected ? null : work.id;
                    _lastSelection = _down;
                  }),
                  onOpen: () => _open(work),
                ),
              );
              return ListView.builder(
                key: PageStorageKey('work-library-$scope'),
                controller: _grid,
                padding: const EdgeInsets.only(top: 27, bottom: 20),
                itemExtent: extent,
                itemCount: (visible.length / columns).ceil(),
                itemBuilder: (context, row) => Column(
                  children: [
                    SizedBox(
                      height: height,
                      child: Row(
                        spacing: spacing,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final work
                              in visible.skip(row * columns).take(columns))
                            tile(work),
                        ],
                      ),
                    ),
                    if (books)
                      Container(
                        margin: EdgeInsets.only(top: spines ? 0 : 10),
                        height: spines ? 9 : 4,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(2),
                          color: c.amber.withValues(alpha: spines ? .32 : .16),
                          boxShadow: spines
                              ? const [
                                  BoxShadow(
                                    color: Colors.black12,
                                    offset: Offset(0, 3),
                                    blurRadius: 6,
                                  ),
                                ]
                              : null,
                        ),
                      ),
                  ],
                ),
              );
            },
          );
  }

  Future<void> _newGroup(LibraryWork work) async {
    final l = context.l10n;
    var name = '';
    final next = await showStudioDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, refresh) => StudioDialogFrame(
          title: l.explore_newGroup,
          subtitle: work.title,
          glyph: UiGlyphs.folder,
          width: 372,
          body: UiTextInput(
            key: const Key('shelf-group-name'),
            autofocus: true,
            value: name,
            hint: l.explore_groupName,
            onChanged: (v) => refresh(() => name = v),
            submitOnBlur: false,
            onSubmitted: (v) {
              if (v.trim().isNotEmpty) Navigator.pop(ctx, v);
            },
          ),
          actions: [
            StudioDialogBtn(
              label: l.common_cancel,
              onPressed: () => Navigator.pop(ctx),
            ),
            StudioDialogBtn(
              label: l.common_confirm,
              tone: StudioDialogBtnTone.primary,
              onPressed: name.trim().isEmpty
                  ? null
                  : () => Navigator.pop(ctx, name),
            ),
          ],
        ),
      ),
    );
    if (next != null && mounted) _regroup(work, next);
  }

  void _regroup(LibraryWork work, String name) {
    actions.group(work.id, name);
    _refresh();
  }

  Widget _shelfGroup(LibraryWork work, List<String> groups) {
    final l = context.l10n;
    return UiAnchoredMenu(
      trigger: (open) => UiBtn(
        key: const Key('shelf-group'),
        tone: UiBtnTone.ghost,
        onTap: open,
        children: [
          const UiGlyph(UiGlyphs.folder, size: 14),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 132),
            child: Text(
              work.group.isEmpty ? l.wlGroup : work.group,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      items: [
        for (final name in ['', ...groups])
          UiMenuItem(
            label: name.isEmpty ? l.wlUngrouped : name,
            checked: name == work.group,
            onTap: () => _regroup(work, name),
          ),
        UiMenuItem(
          label: l.explore_newGroup,
          glyph: UiGlyphs.plus,
          divider: true,
          onTap: () => _newGroup(work),
        ),
      ],
    );
  }

  Widget _details(LibraryWork work, List<String> groups, double dragHeight) {
    final c = context.ui, l = context.l10n;
    final edition = books ? actions.openBook(work) : null;
    final game = !books && work.edition > 0;
    final host = game ? actions.hosted(work) : null;
    final hosted = host != null && _useHost(work, host);
    final local = game ? actions.plays(work.id) : const <LibrarySave>[];
    final saves = hosted ? host.sessions : local;
    final save = _currentSave(saves);
    final original = books || work.importedGame
        ? null
        : actions.story(work.source.project);
    final story = !game
        ? original
        : hosted && save != null
        ? actions.story(save.id)
        : null;
    final run = !hosted && save != null ? _read(save.id) : null;
    final place = edition?.position;
    final chapter = edition?.chapters
        .where((ch) => ch.id == place?.chapter)
        .firstOrNull;
    final image = _image(work);
    final banner = banners.putIfAbsent(work.id, () => actions.banner(work.id));
    final description = books
        ? work.imprint.synopsis
        : host?.description ?? original?.subtitle ?? '';
    final tint = Color.alphaBlend(_headerTint(context), c.page);
    final content = ColoredBox(
      color: c.panel,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          SizedBox(
            key: const Key('library-detail-banner'),
            height: 250 + dragHeight,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (banner ?? image.cover case final cover?)
                  Image.memory(
                    cover,
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                  )
                else
                  printImage(jacketPrint(work), width: 760),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black54,
                        Colors.transparent,
                        c.panel.withValues(alpha: .30),
                        c.panel,
                      ],
                      stops: const [0, .32, .55, 1],
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 0,
                  width: 115,
                  height: 105,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment.topLeft,
                          radius: 1,
                          colors: [tint, tint.withValues(alpha: 0)],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 15,
                  right: 15,
                  top: dragHeight + 12,
                  child: Row(
                    spacing: 4,
                    children: [
                      UiIconBox(
                        glyph: UiGlyphs.close,
                        tone: UiIconBoxTone.media,
                        tooltip: l.wlClose,
                        onTap: () => setState(() => selected = null),
                      ),
                      const Spacer(),
                      UiIconBox(
                        glyph: UiGlyphs.palette,
                        tone: UiIconBoxTone.media,
                        color: decorating ? c.amber : null,
                        tooltip: l.wlDesign,
                        onTap: () => setState(() => decorating = !decorating),
                      ),
                      UiIconBox(
                        glyph: UiGlyphs.star,
                        tone: UiIconBoxTone.media,
                        color: work.favorite ? c.amber : null,
                        filled: work.favorite,
                        tooltip: work.favorite ? l.wlUnfavorite : l.wlFavorites,
                        onTap: () {
                          actions.favorite(work.id, !work.favorite);
                          _refresh();
                        },
                      ),
                      if (work.listed)
                        UiAnchoredMenu(
                          right: true,
                          trigger: (open) => UiIconBox(
                            glyph: UiGlyphs.more,
                            tone: UiIconBoxTone.media,
                            tooltip: l.gwShelfIcon,
                            onTap: open,
                          ),
                          items: [
                            if (game && save != null && !work.stageRp)
                              UiMenuItem(
                                glyph: UiGlyphs.plus,
                                label: '${l.gwRestart} · v${work.edition}',
                                onTap: () {
                                  if (hosted) {
                                    _launchHost(work, host);
                                  } else {
                                    setState(() {
                                      _chosenSave = null;
                                      playing = actions.start(work);
                                    });
                                  }
                                },
                              ),
                            if (game && original != null)
                              UiMenuItem(
                                glyph: UiGlyphs.book,
                                label: l.wlViewStory,
                                onTap: () => actions.onPlay(work),
                              ),
                            UiMenuItem(
                              glyph: UiGlyphs.archive,
                              label: l.wlRemove,
                              onTap: () {
                                actions.listed(work.id, false);
                                _refresh();
                              },
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                Positioned(
                  bottom: 8,
                  left: 24,
                  right: 24,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (image.logo case final logo?)
                        Semantics(
                          label: work.title,
                          child: Image.memory(
                            logo,
                            height: 65,
                            fit: BoxFit.contain,
                          ),
                        )
                      else
                        Text(
                          work.title,
                          style: literaryType(29, c.ink),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      const SizedBox(height: 6),
                      Text(
                        [
                          work.imprint.author,
                          work.imprint.subtitle,
                          if (work.edition > 0) 'v${work.edition}' else l.wlRP,
                        ].where((s) => s.isNotEmpty).join('   /   '),
                        style: UiText.sans(12, color: c.muted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (decorating)
                  JacketDesigner(
                    jacket: image,
                    work: work,
                    apply: (info) {
                      actions.imprint(work.id, info);
                      _refresh();
                    },
                    done: () => setState(() => decorating = false),
                    commission: actions.commission == null
                        ? null
                        : () async {
                            await actions.commission!(work.id);
                            if (!mounted) return;
                            setState(() {
                              covers.remove(work.id);
                              banners.remove(work.id);
                            });
                          },
                    banner: banner,
                    pick: (slot, reset) => _pick(work, slot, reset),
                    toggle: () {
                      actions.overlay(work.id, !image.overlay);
                      setState(() => covers.remove(work.id));
                    },
                  )
                else ...[
                  if (chapter != null || edition?.needsLocation == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Text(
                        chapter?.title ?? l.wlLocate,
                        textAlign: TextAlign.center,
                        style: UiText.sans(13, color: c.muted),
                      ),
                    ),
                  if (host != null && host.enabled && !work.stageRp) ...[
                    const SizedBox(height: 12),
                    if (!host.requiresHost)
                      StudioSelect<bool>(
                        compact: true,
                        value: hosted,
                        options: [
                          StudioSelectOption(value: true, label: l.gwHostMode),
                          StudioSelectOption(
                            value: false,
                            label: l.gwLocalMode,
                          ),
                        ],
                        onChanged: (mode) => setState(
                          () => actions.setOption(
                            'host.${work.id}',
                            mode ? 1 : 0,
                          ),
                        ),
                      ),
                    const SizedBox(height: 6),
                    Text(
                      host.requiresHost ? l.gwHostHint : l.gwHostOptional,
                      textAlign: TextAlign.center,
                      style: UiText.sans(12, color: c.muted),
                    ),
                  ],
                  const SizedBox(height: 18),
                  UiBtn(
                    tone: UiBtnTone.solid,
                    size: UiBtnSize.large,
                    expand: true,
                    onTap: work.listed
                        ? () => _open(work)
                        : () {
                            actions.listed(work.id, true);
                            _refresh();
                          },
                    children: [
                      UiGlyph(books ? UiGlyphs.book : UiGlyphs.play),
                      Text(
                        !work.listed
                            ? l.wlRestore
                            : books
                            ? place == null
                                  ? l.wlRead
                                  : l.wlResume
                            : game && saves.isEmpty
                            ? l.gwStart
                            : l.wlContinue,
                      ),
                    ],
                  ),
                  if (work.stageRp &&
                      work.edition > 0 &&
                      actions.onCollection != null)
                    UiBtn(
                      key: const Key('rp-collection'),
                      tone: UiBtnTone.ghost,
                      onTap: () => actions.onCollection!(work),
                      children: [Text(l.rpwCollections)],
                    ),
                  if (work.stageRp && save != null)
                    UiPressable(
                      onTap: () {
                        actions.setOption(
                          'recap.${work.id}',
                          actions.getOption('recap.${work.id}') == 0 ? 1 : 0,
                        );
                        _refresh();
                      },
                      builder: (_, hover) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                l.rpwMark,
                                style: UiText.sans(12, color: c.muted),
                              ),
                            ),
                            UiSwitch(
                              value: actions.getOption('recap.${work.id}') != 0,
                              activeColor: c.goldInk,
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (work.stageRp && work.listed && save != null)
                    UiBtn(
                      key: const Key('rp-new-run'),
                      tone: UiBtnTone.ghost,
                      onTap: () => _launchHost(work, host!),
                      children: [
                        const UiGlyph(UiGlyphs.plus),
                        Text(l.stageRpStartNew),
                      ],
                    ),
                  if (game && work.listed) ...[
                    if (saves.length > 1) ...[
                      const SizedBox(height: 10),
                      StudioSelect<String>(
                        compact: true,
                        value: save!.id,
                        options: [
                          for (final item in saves)
                            StudioSelectOption(
                              value: item.id,
                              label:
                                  '${l.gwSaves} ${item.number} · v${item.edition}',
                            ),
                        ],
                        onChanged: (id) => setState(() => _chosenSave = id),
                      ),
                    ],
                    if (host != null &&
                        !host.enabled &&
                        host.sessions.isNotEmpty)
                      for (final older in host.sessions)
                        UiBtn(
                          tone: UiBtnTone.ghost,
                          onTap: () => actions.openHost(work, older.id, false),
                          children: [
                            Text('${l.gwHostMode} · v${older.edition}'),
                          ],
                        ),
                    if (host != null && host.requiresHost && local.isNotEmpty)
                      for (final older in local)
                        UiBtn(
                          tone: UiBtnTone.ghost,
                          onTap: () => _play(_read(older.id)),
                          children: [
                            Text('${l.gwLocalMode} · v${older.edition}'),
                          ],
                        ),
                  ],
                  const SizedBox(height: 12),
                  if (description.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Text(
                      description,
                      style: UiText.sans(13, color: c.muted, height: 1.8),
                    ),
                  ],
                  if (edition != null) ..._contents(edition),
                  if (work.listed &&
                      (run != null || story?.blocks.isNotEmpty == true))
                    ..._journey(work, save, run, story),
                  const SizedBox(height: 16),
                  ColoredBox(color: c.line, child: const SizedBox(height: 1)),
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    runSpacing: 6,
                    children: [
                      _shelfGroup(work, groups),
                      if (!work.importedGame)
                        UiBtn(
                          tone: UiBtnTone.ghost,
                          onTap: () => actions.onSource(work),
                          children: [
                            const UiGlyph(UiGlyphs.pencil, size: 14),
                            Text(books ? l.wlOpenSource : l.gwEdit),
                          ],
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
    // Keep the window controls readable as the artwork scrolls underneath.
    return Stack(
      fit: StackFit.expand,
      children: [
        content,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: dragHeight + 12,
          child: IgnorePointer(
            child: DecoratedBox(
              key: const Key('library-detail-fade'),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    tint,
                    tint.withValues(alpha: .89),
                    tint.withValues(alpha: .53),
                    tint.withValues(alpha: 0),
                  ],
                  stops: const [0, .24, .58, 1],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 1,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [c.border.withValues(alpha: 0), c.border],
                  stops: const [0, .2],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _metrics(List<(String, String)> fields) {
    final c = context.ui;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(
        border: Border.symmetric(horizontal: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          for (final info in fields)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 7,
                children: [
                  Text(info.$1, style: UiText.sans(12, color: c.muted)),
                  Text(
                    info.$2,
                    style: UiText.sans(
                      14,
                      color: c.ink,
                      weight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _journey(
    LibraryWork work,
    LibrarySave? save,
    GameSession? run,
    TextStory? story,
  ) {
    final c = context.ui, l = context.l10n;
    final data = <(String, String)>[];
    if (run != null) {
      final visited = run.visits.map((v) => v.scene).toSet();
      final endings = run.project.scenes.where(run.project.isEnding).toList();
      final found = endings.where((s) => visited.contains(s.id)).length;
      final undiscovered = endings.any(
        (s) => s.secretEnding && !visited.contains(s.id),
      );
      data.addAll([
        (l.wlVisited, '${run.visits.length}'),
        (l.gwArchived, '${run.visits.where((v) => v.note.isNotEmpty).length}'),
        if (endings.isNotEmpty)
          (l.wlEndings, undiscovered ? '$found' : '$found / ${endings.length}')
        else
          (
            l.wlVisitedPictures,
            '${run.visits.where((v) => run.at(v.id).illustrated).length}',
          ),
      ]);
    } else if (story != null) {
      final points = story.timeline.edges(story).values.where((edge) {
        final block = edge.block;
        return !block.source.isUserMessage ||
            block.illustration != null ||
            block.id == story.blocks.last.id;
      });
      data.addAll([
        (l.wlVisited, '${points.length}'),
        (l.gwArchived, '${story.timeline.notes.length}'),
        (l.wlVisitedPictures, '${story.albumEntries.length}'),
      ]);
    }
    void view(bool album) {
      if (story != null) {
        actions.inspectStory(work, story, album);
      } else {
        _play(run!, album ? GameEntry.album : GameEntry.map);
      }
    }

    return [
      const SizedBox(height: 18),
      _metrics(data),
      const SizedBox(height: 14),
      if (run != null && run.visit(run.head).scene.isNotEmpty)
        Text(
          '${l.wlLastVisit}　${run.at(run.head).name}',
          style: UiText.sans(13, color: c.ink),
        ),
      if (save != null && save.edition != work.edition) ...[
        const SizedBox(height: 6),
        Text(
          '${l.wlPlayingOn} v${save.edition}　·　${l.wlNewOn} v${work.edition}',
          style: UiText.sans(12, color: WritingArchivistPalette.text(c)),
        ),
      ],
      const SizedBox(height: 12),
      Row(
        spacing: 8,
        children: [
          Expanded(
            child: UiBtn(
              key: const Key('shelf-worldline'),
              expand: true,
              onTap: () => view(false),
              children: [const UiGlyph(UiGlyphs.branch), Text(l.wlViewHistory)],
            ),
          ),
          UiBtn(
            key: const Key('shelf-album'),
            onTap: () => view(true),
            children: [const UiGlyph(UiGlyphs.image), Text(l.rpLineAlbum)],
          ),
        ],
      ),
    ];
  }

  List<Widget> _contents(ReadingEdition edition) {
    final l = context.l10n, c = context.ui;
    final marks = edition.chapters.where((ch) => ch.bookmark != null).length;
    const excerpt = 6;
    final lines = edition.chapters;
    void open(ReadingChapter ch) {
      setState(
        () => reading = ReadingEdition(edition.work, lines, (
          chapter: ch.id,
          offset: ch.bookmark ?? 0,
        ), needsLocation: false),
      );
    }

    return [
      const SizedBox(height: 18),
      _metrics([
        (l.wlLength, '${edition.work.words} ${l.csWord}'),
        (l.wlToc, '${lines.length} ${l.csChapter}'),
        (l.wlMarks, '$marks'),
      ]),
      if (edition.work.listed && lines.isNotEmpty) ...[
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Text(
                l.wlToc,
                style: UiText.sans(14, color: c.ink, weight: FontWeight.w600),
              ),
            ),
            if (lines.length > excerpt)
              UiBtn(
                tone: UiBtnTone.ghost,
                onTap: () {
                  setState(() => reading = edition);
                  showToc = true;
                },
                children: [
                  Text(l.wlMoreChapters),
                  const UiGlyph(UiGlyphs.chevronRight),
                ],
              ),
          ],
        ),
        const SizedBox(height: 9),
        for (final (i, ch) in lines.take(excerpt).indexed)
          UiPressable(
            key: ValueKey('shelf-chapter-${ch.id}'),
            onTap: () => open(ch),
            builder: (_, over) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              decoration: BoxDecoration(
                color: over ? c.hover : null,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Row(
                spacing: 14,
                children: [
                  Text(
                    (i + 1).toString().padLeft(2, '0'),
                    style: UiText.mono(11, color: c.faint),
                  ),
                  Expanded(
                    child: Text(
                      ch.title,
                      style: UiText.sans(
                        13,
                        color: ch.id == edition.position?.chapter
                            ? c.goldInk
                            : c.ink,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  UiGlyph(
                    ch.bookmark != null ? UiGlyphs.book : UiGlyphs.chevronRight,
                    color: ch.bookmark != null ? c.goldInk : c.muted,
                    size: 13,
                  ),
                ],
              ),
            ),
          ),
      ],
    ];
  }
}

class _CoverTile extends StatefulWidget {
  const _CoverTile({
    super.key,
    required this.work,
    required this.cover,
    required this.spines,
    required this.selected,
    required this.onSelect,
    required this.onOpen,
  });
  final LibraryWork work;
  final Widget cover;
  final bool spines, selected;
  final VoidCallback onSelect, onOpen;
  @override
  State<_CoverTile> createState() => _CoverTileState();
}

class _CoverTileState extends State<_CoverTile> {
  @override
  Widget build(BuildContext context) {
    final c = context.ui, w = widget.work;
    return Semantics(
      button: true,
      label: w.title,
      selected: widget.selected,
      child: FocusableActionDetector(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.selected ? widget.onOpen() : widget.onSelect();
              return null;
            },
          ),
        },
        onShowFocusHighlight: (v) => setState(() => focused = v),
        child: UiPressable(
          onTap: widget.onSelect,
          builder: (context, hover) {
            final active = hover || focused || widget.selected;
            final book = w.kind == WorkKind.book;
            final tint = book ? c.goldInk : c.accent;
            return Tooltip(
              message: w.title,
              waitDuration: const Duration(milliseconds: 600),
              child: AnimatedContainer(
                curve: Curves.easeOutCubic,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 155),
                transform: Matrix4.translationValues(
                  0,
                  active ? (widget.spines ? -20 : -5) : 0,
                  0,
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(book ? 4 : 7),
                  border: Border.all(
                    color: focused || widget.selected
                        ? tint
                        : Colors.transparent,
                    width: 1.6,
                  ),
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(book ? 4 : 7),
                  boxShadow: [
                    BoxShadow(
                      color: hover && widget.spines
                          ? jacketInk(w).withValues(alpha: .47)
                          : Colors.black.withValues(alpha: active ? .25 : .14),
                      blurRadius: active
                          ? 16
                          : widget.spines
                          ? 3
                          : 9,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    widget.cover,
                    if (widget.spines && w.favorite)
                      const Positioned(
                        left: 6,
                        top: 0,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Color(0xffbf4839),
                            borderRadius: BorderRadius.vertical(
                              bottom: Radius.circular(2),
                            ),
                          ),
                          child: SizedBox(width: 8, height: 24),
                        ),
                      )
                    else if (w.favorite || (!book && w.edition == 0))
                      Positioned(
                        bottom: 9,
                        left: 10,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 4,
                              children: [
                                if (w.favorite)
                                  UiGlyph(
                                    UiGlyphs.star,
                                    color: c.goldInk,
                                    filled: true,
                                    size: 12,
                                  ),
                                if (!book && w.edition == 0)
                                  Text(
                                    'RP',
                                    style: UiText.mono(10, color: Colors.white),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  bool focused = false;
}
