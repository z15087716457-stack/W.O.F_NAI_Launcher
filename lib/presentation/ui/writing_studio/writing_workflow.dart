part of 'writing_studio_view.dart';

enum _Find { quick, book, chapter, cite }

Widget _smallIcon(String key, IconData icon, String label, VoidCallback? tap) =>
    IconButton(
      key: Key(key),
      tooltip: label,
      onPressed: tap,
      icon: Icon(icon, size: 16),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
    );

InputDecoration _writingField(BuildContext context, [String? hint]) {
  final c = context.ui;
  OutlineInputBorder border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(8),
    borderSide: BorderSide(color: color),
  );
  return InputDecoration(
    hintText: hint,
    hintStyle: UiText.sans(13, color: c.muted),
    prefixIcon: hint == null
        ? null
        : Icon(Icons.search_rounded, size: 17, color: c.muted),
    contentPadding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
    prefixIconConstraints: const BoxConstraints(minWidth: 36),
    isDense: true,
    filled: true,
    fillColor: c.control,
    enabledBorder: border(c.border),
    focusedBorder: border(WritingArchivistPalette.border(c)),
  );
}

String _chapterLabel(BuildContext context, String path) {
  final name = _leaf(path);
  final match = RegExp(r'^(\d+)[_ -]+(.+)$').firstMatch(name);
  if (match == null || !path.startsWith('正文/')) return name;
  final label = context.l10n.wsChapterNumber(int.parse(match[1]!));
  return '$label　${match[2]}';
}

ButtonStyle _goldButton(UiColors c) => FilledButton.styleFrom(
  backgroundColor: WritingArchivistPalette.landscape(c),
  foregroundColor: c.bg,
  padding: const EdgeInsets.symmetric(horizontal: 14),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
);

class _Sheet extends StatelessWidget {
  const _Sheet(
    this.title, {
    required this.child,
    this.header,
    this.width = 540,
    this.height = 480,
  });
  final String title;
  final Widget? header;
  final Widget child;
  final double width, height;
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Dialog(
      backgroundColor: c.panel,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: c.strong),
      ),
      child: SizedBox(
        width: width,
        height: height,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child:
                        header ??
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(
                            15,
                            weight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                  ),
                  _smallIcon(
                    'writing-close-sheet',
                    Icons.close_rounded,
                    context.l10n.common_close,
                    () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

String _dateLabel(BuildContext context, DateTime at) {
  final local = at.toLocal(), fmt = MaterialLocalizations.of(context);
  return '${fmt.formatShortDate(local)}  ${fmt.formatTimeOfDay(TimeOfDay.fromDateTime(local), alwaysUse24HourFormat: true)}';
}

String _leaf(String path) => path
    .split('/')
    .last
    .replaceFirst(RegExp(r'\.md$', caseSensitive: false), '');

class _RevisionLines extends StatelessWidget {
  const _RevisionLines(this.lines, {super.key});
  final List<WritingDiffLine> lines;
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return SelectionArea(
      child: ListView.builder(
        itemCount: lines.length,
        padding: const EdgeInsets.symmetric(vertical: 12),
        itemBuilder: (context, i) {
          final line = lines[i], added = line.kind == WritingDiffLineKind.added;
          final clean = line.kind == WritingDiffLineKind.context;
          final color = clean
              ? c.ink
              : added
              ? (c.dark ? const Color(0xffafd4b9) : const Color(0xff285f3f))
              : (c.dark ? const Color(0xffdba7a1) : const Color(0xff984f49));
          return Container(
            padding: EdgeInsets.symmetric(
              horizontal: clean ? 0 : 12,
              vertical: 8,
            ),
            decoration: clean
                ? null
                : BoxDecoration(
                    color: color.withValues(alpha: .08),
                    border: Border(
                      left: BorderSide(
                        color: color.withValues(alpha: .6),
                        width: 2,
                      ),
                    ),
                  ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!clean)
                  Text(
                    added ? '+  ' : '−  ',
                    style: UiText.mono(14, color: color, height: 1.85),
                  ),
                Expanded(
                  child: Text(
                    line.text,
                    style: UiText.sans(15, height: 1.8, color: color).copyWith(
                      decoration: line.kind == WritingDiffLineKind.removed
                          ? TextDecoration.lineThrough
                          : null,
                      decorationColor: color.withValues(alpha: .6),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

extension _WritingWorkflow on _WritingStudioViewState {
  void _message(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _switchSafely(VoidCallback run) async {
    final l = context.l10n;
    if (widget.data.writerRunning) {
      final confirm = await showStudioDialog<bool>(
        context: context,
        builder: (ctx) => StudioDialogFrame(
          title: l.wsSwitch,
          glyph: UiGlyphs.alert,
          width: 420,
          closeTooltip: l.common_close,
          body: Text(
            l.wsStopAsk,
            style: UiText.sans(13, color: ctx.ui.muted, height: 1.55),
          ),
          actions: [
            StudioDialogBtn(
              label: l.common_cancel,
              tone: StudioDialogBtnTone.ghost,
              onPressed: () => Navigator.pop(ctx, false),
            ),
            StudioDialogBtn(
              label: l.wsSwitch,
              tone: StudioDialogBtnTone.primary,
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
    }
    run();
  }

  void _newSession() => _switchSafely(() {
    _mutate(() {
      _ridge = _nextRidge(_ridge);
      _sky = _chooseSky();
    });
    widget.actions.onStartNewWriterSession();
  });

  void _openReview(String? id) {
    _mutate(() {
      _reviewId = id;
      _treeOverlay = false;
    });
    widget.actions.onSetStageMode(WritingStageMode.diff);
  }

  WritingPendingDiff? get _selectedProposal {
    final d = widget.data;
    final items = d.proposals.followedBy(d.reviewed.keys);
    return items.where((p) => p.id == _reviewId).firstOrNull ??
        items.firstOrNull;
  }

  Widget _reviewPage() {
    final c = context.ui, l = context.l10n, d = widget.data;
    final items = [...d.proposals, ...d.reviewed.keys]
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final selected = _selectedProposal!;
    final gold = WritingArchivistPalette.text(c), path = selected.relativePath;
    final status = d.reviewed[selected], stale = selected.id == d.staleProposal;
    final reason = switch (status) {
      true => l.wsAccepted,
      false => l.wsDeclined,
      null => stale ? l.wsStale : selected.reason,
    };
    final plain = TextButton.styleFrom(
      foregroundColor: c.muted,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      minimumSize: const Size(40, 34),
    );
    Future<void> decide(bool accept) async {
      if (_deciding) return;
      _mutate(() => _deciding = true);
      try {
        await widget.actions.onDecide!(selected.id, accept);
      } finally {
        if (mounted) _mutate(() => _deciding = false);
      }
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 756),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  TextButton.icon(
                    key: const Key('writing-review-back'),
                    style: plain,
                    icon: const Icon(Icons.arrow_back_rounded, size: 16),
                    label: Text(
                      l.wsWriterChat,
                      style: UiText.sans(12.5, color: c.muted),
                    ),
                    onPressed: () =>
                        widget.actions.onSetStageMode(WritingStageMode.writer),
                  ),
                  Expanded(
                    child: Text(
                      '  /  ${d.activeWorld.isEmpty ? l.wsWhole : d.activeWorld}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(12.5, color: c.muted),
                    ),
                  ),
                  TextButton.icon(
                    style: plain,
                    onPressed: () => _versions(path),
                    icon: const Icon(Icons.history, size: 16),
                    label: Text(
                      l.wsVersions,
                      style: UiText.sans(12.5, color: c.muted),
                    ),
                  ),
                ],
              ),
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final item in items)
                      Container(
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: item == selected ? gold : c.border,
                              width: item == selected ? 2 : 1,
                            ),
                          ),
                        ),
                        child: TextButton(
                          key: ValueKey('review-${item.id}'),
                          style: plain,
                          onPressed: () => _mutate(() => _reviewId = item.id),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 150,
                                ),
                                child: Text(
                                  _leaf(
                                    item.relativePath,
                                  ).replaceFirst('_', '  '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: UiText.sans(
                                    13,
                                    color: item == selected ? gold : c.muted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              if (d.reviewed[item] case final accepted?)
                                Icon(
                                  accepted
                                      ? Icons.check_rounded
                                      : Icons.close_rounded,
                                  size: 13,
                                  color: accepted ? gold : c.muted,
                                )
                              else
                                Icon(Icons.circle, size: 5, color: gold),
                              const SizedBox(width: 6),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                _chapterLabel(context, path),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(22, weight: FontWeight.w600, color: c.ink),
              ),
              const SizedBox(height: 8),
              Text(
                reason,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(13, color: stale ? gold : c.muted),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: _RevisionLines(
                  selected.diffLines,
                  key: ValueKey(selected.id),
                ),
              ),
              if (status == null && !stale && d.lastNotice != null)
                Text(
                  d.lastNotice!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(12, color: c.muted),
                ),
              Divider(color: c.border),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 48,
                        height: 4,
                        child: Row(
                          children: [
                            for (final item in items)
                              Expanded(
                                child: Container(
                                  margin: EdgeInsets.only(
                                    right: items.length < 12 ? 2 : 0,
                                  ),
                                  color: switch (d.reviewed[item]) {
                                    true => gold,
                                    false => c.muted,
                                    null => c.strong,
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        d.proposals.isEmpty
                            ? l.wsFinished
                            : '${l.wsReview} ${d.proposals.length}',
                        style: UiText.sans(12, color: c.muted),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (status == null)
                        TextButton(
                          key: const Key('writing-review-reject'),
                          style: plain,
                          onPressed: _deciding ? null : () => decide(false),
                          child: Text(l.wsReject),
                        )
                      else if (!status)
                        TextButton(
                          key: const Key('writing-review-revisit'),
                          style: plain,
                          onPressed: () =>
                              widget.actions.onRevisit?.call(selected),
                          child: Text(l.wsRevisit),
                        ),
                      if (status == null && !stale)
                        FilledButton.icon(
                          key: const Key('writing-review-accept'),
                          style: _goldButton(c),
                          onPressed:
                              _deciding ||
                                  d.writePermission ==
                                      WritingWritePermission.discuss
                              ? null
                              : () => decide(true),
                          icon: const Icon(Icons.check_rounded, size: 16),
                          label: Text(l.wsApprove),
                        )
                      else
                        TextButton.icon(
                          key: const Key('writing-review-open'),
                          style: plain,
                          onPressed: () => widget.actions.onOpenDocument(path),
                          label: Text(l.wsReading),
                          icon: const Icon(Icons.menu_book_outlined, size: 16),
                        ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _versions(String path) async {
    final actions = widget.actions,
        l = context.l10n,
        c = context.ui,
        scope = widget.data.scope;
    final load = actions.onVersions;
    if (load == null) return;
    final loaded = await load(path);
    if (!mounted || widget.data.scope != scope) return;
    if (loaded == null) {
      _message(l.wsReadFailed);
      return;
    }
    final (:body, :older) = loaded;
    if (older.isEmpty) {
      _message(l.wsVersionEmpty);
      return;
    }
    var current = 0;
    final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final version = older[current];
          return _Sheet(
            l.wsVersions,
            header: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.wsVersions,
                  style: UiText.sans(15, weight: FontWeight.w600, color: c.ink),
                ),
                Text(
                  _chapterLabel(ctx, path),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(12, color: c.muted),
                ),
              ],
            ),
            width: 780,
            height: 550,
            child: LayoutBuilder(
              builder: (ctx, box) {
                final small = box.maxWidth < 560;
                final picker = ListView.builder(
                  scrollDirection: small ? Axis.horizontal : Axis.vertical,
                  itemExtent: small
                      ? (box.maxWidth / 2).clamp(136.0, 180.0)
                      : null,
                  itemCount: older.length,
                  itemBuilder: (ctx, i) => TextButton(
                    key: Key('writing-version-$i'),
                    onPressed: () => update(() => current = i),
                    style: TextButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      backgroundColor: current == i
                          ? WritingArchivistPalette.soft(c)
                          : null,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          switch (older[i].reason) {
                            WritingVersionReason.edit => l.wsBeforeEdit,
                            WritingVersionReason.accept => l.wsBeforeAccept,
                            WritingVersionReason.restore => l.wsBeforeRestore,
                            WritingVersionReason.undo => l.wsBeforeUndo,
                            WritingVersionReason.writer => l.wsBeforeWrite,
                            WritingVersionReason.unknown => l.wsSaved,
                          },
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(
                            13,
                            color: current == i
                                ? WritingArchivistPalette.text(c)
                                : c.ink,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _dateLabel(context, older[i].time),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.mono(
                            11.5,
                            color: current == i
                                ? WritingArchivistPalette.text(c)
                                : c.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
                return Column(
                  children: [
                    Expanded(
                      child: Flex(
                        direction: small ? Axis.vertical : Axis.horizontal,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: small ? null : 175,
                            height: small ? 66 : null,
                            child: picker,
                          ),
                          const SizedBox(width: 16, height: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 20,
                                  children: [
                                    if (body == version.text)
                                      Text(
                                        l.wsSame,
                                        style: UiText.sans(12, color: c.muted),
                                      )
                                    else ...[
                                      Text(
                                        '−  ${l.wsLive}',
                                        style: UiText.sans(
                                          12,
                                          color: c.dark
                                              ? const Color(0xffdba7a1)
                                              : const Color(0xff984f49),
                                        ),
                                      ),
                                      Text(
                                        '+  ${l.wsPicked}',
                                        style: UiText.sans(
                                          12,
                                          color: c.dark
                                              ? const Color(0xffafd4b9)
                                              : const Color(0xff285f3f),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                Expanded(
                                  child: _RevisionLines(
                                    actions.onCompare!(body, version.text),
                                    key: ValueKey(current),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Divider(color: c.border),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            l.wsRestoreHint,
                            style: UiText.sans(12, color: c.muted),
                          ),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          style: TextButton.styleFrom(foregroundColor: c.muted),
                          child: Text(l.common_cancel),
                        ),
                        FilledButton(
                          style: _goldButton(c),
                          key: const Key('writing-restore-version'),
                          onPressed: body == version.text
                              ? null
                              : () => Navigator.pop(ctx, current),
                          child: Text(l.wsRestore),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
    if (chosen == null || !mounted || widget.data.scope != scope) return;
    final ok = await actions.onRestoreVersion!(path, body, older[chosen].text);
    if (mounted && widget.data.scope == scope) {
      _message(ok ? l.wsRestored : l.writing_fileChanged);
    }
  }

  Future<void> _find(_Find mode, {bool typed = false}) async {
    final d = widget.data, actions = widget.actions, snap = d.snapshot;
    if (snap == null) return;
    final proposal = d.stageMode == WritingStageMode.diff
        ? _selectedProposal
        : null;
    final path =
        proposal?.relativePath ??
        d.activeDocPath ??
        snap.chapters.lastOrNull?.relativePath;
    String? world;
    final refs = await showDialog<List<WritingLocationRef>>(
      context: context,
      builder: (ctx) => _FilePalette(
        initial: mode,
        data: d,
        actions: actions,
        path: path,
        lines: proposal == null && path == d.activeDocPath
            ? d.activeDocLines
            : null,
        onWorld: (name) => world = name,
        refs: [
          for (final q in _pendingQuotes)
            if (q.startLine == 0) q.relativePath,
        ],
      ),
    );
    if (refs == null || !mounted || widget.data.scope != d.scope) return;
    if (world != null) {
      await _switchSafely(() => actions.onSelectWorld(world!));
      return;
    }
    if (mode == _Find.cite) {
      if (typed) {
        final cursor = _composerCtrl.selection.extentOffset;
        _composerCtrl.value = _composerCtrl.value.replaced(
          TextRange(start: cursor - 1, end: cursor),
          '',
        );
      }
      _mutate(() {
        _pendingQuotes.removeWhere((q) => q.startLine == 0);
        for (final ref in refs) {
          _pendingQuotes.add(
            WritingQuoteRef(
              id: ref.relativePath,
              relativePath: ref.relativePath,
              startLine: 0,
              endLine: 0,
              snippet: '',
            ),
          );
        }
        _saveInput();
      });
      _composerFocus.requestFocus();
    } else if (refs.isNotEmpty) {
      final ref = refs.first;
      _mutate(() => _treeOverlay = false);
      if (ref.startLine == 0) {
        actions.onOpenDocument(ref.relativePath);
      } else {
        actions.onJumpToLocation(ref);
      }
    }
  }
}

class _FilePalette extends StatefulWidget {
  const _FilePalette({
    required this.initial,
    required this.refs,
    required this.path,
    required this.lines,
    required this.onWorld,
    required this.data,
    required this.actions,
  });
  final _Find initial;
  final List<String> refs;
  final List<String>? lines;
  final String? path;
  final ValueChanged<String> onWorld;
  final WritingStudioViewData data;
  final WritingStudioActions actions;
  @override
  State<_FilePalette> createState() => _FilePaletteState();
}

class _FilePaletteState extends State<_FilePalette> {
  late _Find mode = widget.initial;
  late final chosen = {
    for (final path in widget.refs)
      path: WritingLocationRef(relativePath: path, startLine: 0, endLine: 0),
  };
  List<String> worlds = [];
  int get count => worlds.length + rows.length;
  bool failed = false;
  late List<String>? lines = widget.lines;
  bool reading = false;
  final search = TextEditingController();
  final scroll = ScrollController();
  Timer? timer;
  int index = 0;
  bool busy = false;
  List<WritingLocationRef> rows = [];
  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    timer?.cancel();
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  Iterable<String> _paths(List<WritingFreeNode> nodes) sync* {
    for (final n in nodes) {
      if (!n.isBook && n.relativePath != null) yield n.relativePath!;
      yield* _paths(n.children);
    }
  }

  void _search() {
    timer?.cancel();
    final d = widget.data,
        s = d.snapshot!,
        q = search.text.trim().toLowerCase();
    index = 0;
    failed = false;
    worlds = mode == _Find.quick
        ? [
            for (final world in s.worlds)
              if (world.isNotEmpty &&
                  world != d.activeWorld &&
                  world.toLowerCase().contains(q))
                world,
          ]
        : [];
    if (scroll.hasClients) scroll.jumpTo(0);
    busy = mode == _Find.book && q.isNotEmpty;
    if (mode == _Find.quick || mode == _Find.cite) {
      final files = {
        ?widget.path,
        ...chosen.keys,
        for (final chapter in s.chapters.reversed) chapter.relativePath,
        ..._paths(s.freeNodes),
        ?s.notePath,
        ?s.outlinePath,
        ?s.indexPath,
        ...s.indexRelativePaths,
      };
      rows = [
        for (final f in files)
          if (f.toLowerCase().contains(q))
            WritingLocationRef(relativePath: f, startLine: 0, endLine: 0),
      ];
    } else if (mode == _Find.chapter) {
      if (lines == null && widget.path != null) {
        busy = true;
        rows = [];
        if (!reading) unawaited(_readChapter(widget.path!));
        return;
      }
      rows = [
        if (q.isNotEmpty && lines != null)
          for (final (i, line) in lines!.indexed)
            if (line.toLowerCase().contains(q))
              WritingLocationRef(
                relativePath: widget.path!,
                startLine: i + 1,
                endLine: i + 1,
                description: line.trim(),
              ),
      ];
    } else {
      rows = [];
      if (busy) {
        timer = Timer(const Duration(milliseconds: 180), () async {
          final found = await widget.actions.onSearchBook!(q);
          if (mounted &&
              mode == _Find.book &&
              search.text.trim().toLowerCase() == q) {
            setState(() {
              failed = found == null;
              rows = found ?? [];
              busy = false;
            });
          }
        });
      }
    }
  }

  Future<void> _readChapter(String path) async {
    reading = true;
    final text = await widget.actions.onReadDocument?.call(path);
    reading = false;
    if (!mounted || mode != _Find.chapter) return;
    setState(() {
      busy = false;
      failed = text == null;
      if (text != null) {
        lines = text.split('\n');
        _search();
      }
    });
  }

  void _select(int i) {
    if (i < worlds.length) {
      widget.onWorld(worlds[i]);
      Navigator.pop(context, <WritingLocationRef>[]);
      return;
    }
    final ref = rows[i - worlds.length];
    if (mode != _Find.cite) {
      Navigator.pop(context, [ref]);
      return;
    }
    setState(() {
      if (chosen.remove(ref.relativePath) == null) {
        chosen[ref.relativePath] = ref;
      }
    });
  }

  void _move(int step) {
    if (count == 0) return;
    setState(() => index = (index + step).clamp(0, count - 1));
    scroll.jumpTo(
      (index * 56.0 - scroll.position.viewportDimension / 2).clamp(
        0.0,
        scroll.position.maxScrollExtent,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n, c = context.ui;
    final names = {
      _Find.quick: l.wsOpening,
      _Find.book: l.wsFull,
      _Find.chapter: l.wsHere,
      _Find.cite: l.wsCite,
    };
    final gold = WritingArchivistPalette.text(c);
    final cite = mode == _Find.cite;
    final hint = switch (mode) {
      _Find.book => l.wsBookHint,
      _Find.chapter => l.wsHereHint,
      _ => l.wsPathHint,
    };
    return _Sheet(
      names[mode]!,
      width: 660,
      height: 494,
      header: cite
          ? null
          : Wrap(
              spacing: 4,
              children: [
                for (final m in [_Find.quick, _Find.book, _Find.chapter])
                  TextButton(
                    key: Key('writing-find-${m.name}'),
                    style: TextButton.styleFrom(
                      foregroundColor: mode == m ? gold : c.muted,
                      backgroundColor: mode == m
                          ? WritingArchivistPalette.soft(c)
                          : null,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(7),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(32, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => setState(() {
                      mode = m;
                      _search();
                    }),
                    child: Text(
                      names[m]!,
                      style: UiText.sans(13, color: mode == m ? gold : c.muted),
                    ),
                  ),
              ],
            ),
      child: Column(
        children: [
          Focus(
            onKeyEvent: (_, event) {
              if (event is KeyUpEvent || search.value.composing.isValid) {
                return KeyEventResult.ignored;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                _move(-1);
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                _move(1);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: TextField(
              key: const Key('writing-find'),
              controller: search,
              autofocus: true,
              onChanged: (_) => setState(_search),
              onSubmitted: (_) {
                if (count > 0) _select(index);
              },
              style: UiText.sans(13, color: c.ink),
              cursorColor: gold,
              decoration: _writingField(context, hint),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: busy
                ? Center(child: CircularProgressIndicator(color: gold))
                : count == 0
                ? Center(
                    child: Text(
                      failed
                          ? l.wsReadFailed
                          : search.text.trim().isEmpty
                          ? l.wsFind
                          : l.wsNoMatch,
                      style: UiText.sans(13, color: c.muted),
                    ),
                  )
                : ListView.builder(
                    controller: scroll,
                    itemCount: count,
                    itemExtent: 56,
                    itemBuilder: (ctx, i) {
                      final world = i < worlds.length;
                      final ref = world ? null : rows[i - worlds.length];
                      final path = ref?.relativePath;
                      final selected = chosen.containsKey(path);
                      final chapter = path?.startsWith('正文/') ?? false;
                      final name = world
                          ? worlds[i]
                          : _chapterLabel(ctx, path!);
                      final detail = ref == null
                          ? ''
                          : ref.description.isEmpty
                          ? ref.relativePath
                          : ref.description;
                      return Material(
                        color: i == index ? c.control : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                        child: ListTile(
                          key: Key('writing-result-$i'),
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                          ),
                          minLeadingWidth: 18,
                          horizontalTitleGap: 10,
                          minVerticalPadding: 2,
                          leading: world
                              ? UiGlyph(
                                  WritingGlyphs.volume,
                                  size: 17,
                                  color: gold,
                                )
                              : Icon(
                                  chapter
                                      ? Icons.menu_book_outlined
                                      : Icons.description_outlined,
                                  size: 17,
                                  color: chapter ? gold : c.muted,
                                ),
                          title: _match(
                            name,
                            UiText.sans(13, color: selected ? gold : c.ink),
                          ),
                          subtitle: detail.isEmpty
                              ? null
                              : _match(
                                  detail,
                                  UiText.sans(11.5, color: c.muted),
                                ),
                          trailing: selected
                              ? Icon(Icons.check_rounded, size: 16, color: gold)
                              : ref != null && ref.startLine > 0
                              ? Text(
                                  'L${ref.startLine}',
                                  style: UiText.mono(11, color: c.muted),
                                )
                              : null,
                          onTap: () => _select(i),
                        ),
                      );
                    },
                  ),
          ),
          Divider(height: 18, color: c.border),
          Row(
            children: [
              Expanded(
                child: Text(
                  cite
                      ? '${l.wsPick} ${l.ag_paramCount(chosen.length)}'
                      : l.ag_paramCount(count),
                  style: UiText.sans(12, color: c.muted),
                ),
              ),
              if (cite)
                FilledButton(
                  key: const Key('writing-add-refs'),
                  style: _goldButton(c),
                  onPressed: () =>
                      Navigator.pop(context, chosen.values.toList()),
                  child: Text(l.wsDone),
                )
              else
                Text(
                  '↑ ↓   ${l.ag_keySelect}      ↵   ${l.wsOpen}',
                  style: UiText.sans(11.5, color: c.muted),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _match(String text, TextStyle style) {
    final term = search.text.trim().toLowerCase();
    final at = term.isEmpty ? -1 : text.toLowerCase().indexOf(term);
    if (at < 0) {
      return Text(
        text,
        style: style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }
    final end = at + term.length;
    final c = context.ui;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: at > 20
                ? '…${text.substring(at - 14, at)}'
                : text.substring(0, at),
          ),
          TextSpan(
            text: text.substring(at, end),
            style: TextStyle(
              color: WritingArchivistPalette.text(c),
              backgroundColor: WritingArchivistPalette.soft(c),
            ),
          ),
          TextSpan(text: text.substring(end)),
        ],
      ),
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
