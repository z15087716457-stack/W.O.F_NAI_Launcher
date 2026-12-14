part of 'writing_studio_view.dart';

extension _WriterConversation on _WritingStudioViewState {
  Future<void> _history(BuildContext trigger) async {
    final d = widget.data,
        l = context.l10n,
        load = widget.actions.onLoadHistory;
    if (load == null) return;
    final box = trigger.findRenderObject()! as RenderBox;
    final edge = box.localToGlobal(box.size.bottomRight(Offset.zero));
    final records = await load();
    if (!mounted || widget.data.scope != d.scope) return;
    final chosen = await showDialog<({WritingHistory chat, int? turn})>(
      context: context,
      barrierColor: Colors.transparent,
      builder: (ctx) {
        var query = '';
        return StatefulBuilder(
          builder: (ctx, update) {
            final hits = <({WritingHistory chat, int? turn})>[];
            for (final chat in records) {
              final index = chat.turns.indexWhere(
                (t) => '${t.userText}\n${t.assistantText}'
                    .toLowerCase()
                    .contains(query),
              );
              if (index >= 0) {
                hits.add((chat: chat, turn: query.isEmpty ? null : index));
              }
            }
            final c = ctx.ui, gold = WritingArchivistPalette.text(c);
            final size = MediaQuery.sizeOf(ctx);
            final width = math.min(358.0, size.width - 24);
            final left = (edge.dx - width).clamp(12.0, size.width - width - 12);
            final top = edge.dy + 6;
            return Stack(
              children: [
                Positioned(
                  left: left,
                  top: top,
                  width: width,
                  child: UiPopoverSurface(
                    key: const Key('writing-history-panel'),
                    padding: const EdgeInsets.all(11),
                    child: SizedBox(
                      height: math.min(
                        92.0 + 44 * records.length.clamp(1, 7),
                        math.max(120, size.height - top - 50),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${l.wsHistory} · ${d.activeWorld.isEmpty ? l.wsWhole : d.activeWorld}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: UiText.sans(
                                    13,
                                    weight: FontWeight.w600,
                                    color: c.ink,
                                  ),
                                ),
                              ),
                              _smallIcon(
                                'writing-close-sheet',
                                Icons.close_rounded,
                                l.common_close,
                                () => Navigator.pop(ctx),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            autofocus: true,
                            key: const Key('writing-search-history'),
                            style: UiText.sans(13, color: c.ink),
                            cursorColor: gold,
                            decoration: _writingField(ctx, l.wsSearch),
                            onChanged: (text) =>
                                update(() => query = text.trim().toLowerCase()),
                            onSubmitted: (_) {
                              if (hits.isNotEmpty) {
                                Navigator.pop(ctx, hits.first);
                              }
                            },
                          ),
                          const SizedBox(height: 8),
                          Expanded(
                            child: hits.isEmpty
                                ? Center(
                                    child: Text(
                                      query.isEmpty
                                          ? l.ag_historyEmpty
                                          : l.wsNoMatch,
                                      style: UiText.sans(13, color: c.muted),
                                    ),
                                  )
                                : ListView.builder(
                                    padding: EdgeInsets.zero,
                                    itemExtent: 44,
                                    itemCount: hits.length,
                                    itemBuilder: (ctx, i) {
                                      final hit = hits[i],
                                          chat = hit.chat,
                                          turn = chat.turns[hit.turn ?? 0],
                                          active = chat.file == d.session;
                                      return ListTile(
                                        dense: true,
                                        minTileHeight: 44,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                              horizontal: 8,
                                            ),
                                        minLeadingWidth: 16,
                                        horizontalTitleGap: 9,
                                        selected: active,
                                        selectedColor: gold,
                                        selectedTileColor:
                                            WritingArchivistPalette.soft(c),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            7,
                                          ),
                                        ),
                                        leading: Icon(
                                          active
                                              ? Icons.check_rounded
                                              : chat.branch
                                              ? Icons.call_split
                                              : Icons.chat_bubble_outline,
                                          size: 15,
                                          color: active ? gold : c.muted,
                                        ),
                                        title: Text(
                                          query.isNotEmpty &&
                                                  !turn.userText
                                                      .toLowerCase()
                                                      .contains(query)
                                              ? turn.assistantText
                                              : turn.userText,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: UiText.sans(
                                            13,
                                            color: active ? gold : c.ink,
                                          ),
                                        ),
                                        trailing: Tooltip(
                                          message: _dateLabel(
                                            ctx,
                                            chat.updated,
                                          ),
                                          child: Text(
                                            active
                                                ? l.wsCurrent
                                                : _turnTime(ctx, chat.updated),
                                            style: UiText.mono(
                                              11,
                                              color: active ? gold : c.muted,
                                            ),
                                          ),
                                        ),
                                        onTap: () => Navigator.pop(ctx, hit),
                                      );
                                    },
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
    if (!mounted || chosen == null || d.scope != widget.data.scope) return;
    if (chosen.chat.file != widget.data.session) {
      if (widget.data.writerRunning) {
        _message(l.wsHistoryBusy);
        return;
      }
      await widget.actions.onOpenSession!(chosen.chat);
      await WidgetsBinding.instance.endOfFrame;
    }
    if (mounted && chosen.turn != null) _jump(chosen.turn!);
  }

  Future<void> _jump(int index) async {
    final epoch = ++_jumpEpoch;
    await revealWritingItem(
      scroll: _writerScrollCtrl,
      keys: _turnKeys,
      index: index,
      count: widget.data.writerTurns.length,
      active: () => mounted && epoch == _jumpEpoch,
    );
    if (!mounted || epoch != _jumpEpoch) return;
    _mutate(() => _jumpTarget = index);
    await Future<void>.delayed(const Duration(milliseconds: 850));
    if (mounted && epoch == _jumpEpoch) _mutate(() => _jumpTarget = null);
  }

  void _bookmark(int index) {
    final marks = _draft(widget.data).marks;
    _mutate(() {
      if (!marks.remove(index)) marks.add(index);
    });
    widget.actions.onSaveDesk?.call();
  }

  Future<void> _editTurn(int index, WritingChatTurn turn) async {
    final l = context.l10n, d = widget.data;
    var value = turn.userText;
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => _Sheet(
        l.wsEdit,
        height: 390,
        child: Column(
          children: [
            Expanded(
              child: TextFormField(
                key: const Key('writing-revise-text'),
                initialValue: turn.userText,
                style: UiText.sans(14, height: 1.7, color: ctx.ui.ink),
                cursorColor: WritingArchivistPalette.text(ctx.ui),
                decoration: _writingField(ctx),
                autofocus: false,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                onChanged: (text) => value = text,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l.wsOriginal,
                    style: UiText.sans(12, color: ctx.ui.muted),
                  ),
                ),
                FilledButton(
                  style: _goldButton(ctx.ui),
                  onPressed: () {
                    if (value.trim().isNotEmpty) {
                      Navigator.pop(ctx, value.trim());
                    }
                  },
                  child: Text(l.ag_send),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (!mounted ||
        text == null ||
        widget.data.scope != d.scope ||
        widget.data.session != d.session) {
      return;
    }
    if (_canSendFiles(turn.attachments)) {
      await widget.actions.onForkWriter?.call(index, resend: text);
    }
  }

  String _turnTime(BuildContext context, DateTime at) =>
      MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay.fromDateTime(at.toLocal()),
        alwaysUse24HourFormat: true,
      );
  Widget _turnClock(DateTime at) => Text(
    _turnTime(context, at),
    style: UiText.mono(10.5, color: context.ui.muted),
  );

  Widget _question(int index, WritingChatTurn t) {
    final d = widget.data, l = context.l10n, c = context.ui;
    final pinned = _draft(d).marks.contains(index);
    return LayoutBuilder(
      builder: (ctx, box) => Align(
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: box.maxWidth * (box.maxWidth < 460 ? .92 : .8),
          ),
          child: _TurnActions(
            right: true,
            tools: [
              _copyAction(t.userText),
              if (!d.writerRunning)
                _smallIcon(
                  'writing-edit-$index',
                  Icons.edit_outlined,
                  l.wsEdit,
                  () => _editTurn(index, t),
                ),
              if (!pinned)
                _smallIcon(
                  'writing-mark-$index',
                  Icons.bookmark_border,
                  l.wsMark,
                  () => _bookmark(index),
                ),
            ],
            labels: [
              if (pinned)
                _smallIcon(
                  'writing-unmark-$index',
                  Icons.bookmark,
                  l.wsUnmark,
                  () => _bookmark(index),
                ),
              Text(
                l.wsMe,
                style: UiText.sans(12, color: c.muted, weight: FontWeight.w600),
              ),
              _turnClock(t.createdAt),
            ],
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
              decoration: BoxDecoration(
                color: Color.alphaBlend(
                  WritingArchivistPalette.accent(c).withValues(alpha: .055),
                  c.control,
                ),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(15),
                  topRight: Radius.circular(5),
                  bottomLeft: Radius.circular(15),
                  bottomRight: Radius.circular(15),
                ),
                border: Border.all(
                  color: _jumpTarget == index
                      ? WritingArchivistPalette.accent(c)
                      : Colors.transparent,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (t.attachments.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(
                        bottom: t.userText.isNotEmpty ? 6 : 0,
                      ),
                      child: Wrap(
                        spacing: 5,
                        runSpacing: 5,
                        alignment: WrapAlignment.end,
                        children: [
                          for (final file in t.attachments) _fileChip(file),
                        ],
                      ),
                    ),
                  if (t.userText.isNotEmpty)
                    SelectableText(
                      t.userText,
                      textAlign: TextAlign.start,
                      style: UiText.sans(14.5, color: c.ink, height: 1.65),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _copyAction(String text) => _smallIcon(
    'writing-message-copy',
    Icons.copy_rounded,
    context.l10n.common_copy,
    () async {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) _message(context.l10n.ag_copied);
    },
  );
  Widget _answer(int index, WritingChatTurn t) {
    final l = context.l10n, c = context.ui;
    return _TurnActions(
      right: false,
      tools: [
        _copyAction(t.assistantText),
        if (!widget.data.writerRunning) ...[
          _smallIcon(
            'writing-fork-$index',
            Icons.call_split_rounded,
            l.wsBranch,
            () => widget.actions.onForkWriter?.call(index + 1),
          ),
          _smallIcon(
            'writing-regenerate-$index',
            Icons.refresh_rounded,
            l.ag_regenerate,
            () {
              if (_canSendFiles(t.attachments)) {
                widget.actions.onForkWriter?.call(index, resend: t.userText);
              }
            },
          ),
        ],
      ],
      labels: [
        Text(
          l.wsAuthor,
          style: UiText.sans(12, weight: FontWeight.w600, color: c.muted),
        ),
        if (t.answeredAt case final at?) _turnClock(at),
      ],
      child: TextStudioMarkdown(
        data: t.assistantText.trim(),
        fontSize: 14.5,
        lineHeight: 1.85,
        textColor: c.ink,
      ),
    );
  }
}

class _TurnActions extends StatefulWidget {
  const _TurnActions({
    required this.labels,
    required this.tools,
    required this.child,
    required this.right,
  });
  final List<Widget> labels, tools;
  final Widget child;
  final bool right;
  @override
  State<_TurnActions> createState() => _TurnActionsState();
}

class _TurnActionsState extends State<_TurnActions> {
  bool hovering = false, focused = false;
  @override
  Widget build(BuildContext context) {
    final show =
        hovering || focused || MediaQuery.accessibleNavigationOf(context);
    final buttons = Flexible(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: IgnorePointer(
          ignoring: !show,
          child: Opacity(
            opacity: show ? 1 : 0,
            child: Row(mainAxisSize: MainAxisSize.min, children: widget.tools),
          ),
        ),
      ),
    );
    return MouseRegion(
      onEnter: (_) => setState(() => hovering = true),
      onExit: (_) => setState(() => hovering = false),
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (v) => setState(() => focused = v),
        child: Column(
          crossAxisAlignment: widget.right
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 30,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 7,
                children: [
                  if (widget.right) buttons,
                  ...widget.labels,
                  if (!widget.right) buttons,
                ],
              ),
            ),
            widget.child,
          ],
        ),
      ),
    );
  }
}

class _TurnRail extends StatefulWidget {
  const _TurnRail({
    super.key,
    required this.turns,
    required this.marks,
    required this.current,
    required this.jump,
    required this.toggle,
  });
  final List<WritingChatTurn> turns;
  final Set<int> marks;
  final ValueNotifier<int> current;
  final ValueChanged<int> jump, toggle;
  @override
  State<_TurnRail> createState() => _TurnRailState();
}

class _TurnRailState extends State<_TurnRail> {
  int? hover;
  double dy = 0;
  final scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    widget.current.addListener(_follow);
  }

  void _follow() {
    if (!scroll.hasClients || hover != null) return;
    final p = scroll.position;
    if (p.maxScrollExtent > 0) {
      scroll.jumpTo(
        (widget.current.value * 16.0 - p.viewportDimension / 2).clamp(
          0.0,
          p.maxScrollExtent,
        ),
      );
    }
  }

  @override
  void dispose() {
    widget.current.removeListener(_follow);
    scroll.dispose();
    super.dispose();
  }

  void _jump(int i) {
    setState(() => hover = null);
    widget.jump(i);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n,
        c = context.ui,
        gold = WritingArchivistPalette.accent(c);
    final i = hover;
    final item = i == null ? null : widget.turns.elementAtOrNull(i);
    return LayoutBuilder(
      builder: (ctx, box) {
        final h = math.min(box.maxHeight, widget.turns.length * 16.0);
        return MouseRegion(
          hitTestBehavior: HitTestBehavior.deferToChild,
          onExit: (_) => setState(() => hover = null),
          child: Stack(
            children: [
              Positioned(
                left: 0,
                top: (box.maxHeight - h) / 2,
                width: 30,
                height: h,
                child: ValueListenableBuilder(
                  valueListenable: widget.current,
                  builder: (ctx, now, _) => ListView.builder(
                    controller: scroll,
                    padding: EdgeInsets.zero,
                    itemExtent: 16,
                    itemCount: widget.turns.length,
                    itemBuilder: (ctx, j) {
                      final marked = widget.marks.contains(j);
                      return MouseRegion(
                        onEnter: (_) => setState(() {
                          hover = j;
                          dy =
                              (box.maxHeight - h) / 2 +
                              16 * j +
                              8 -
                              scroll.offset;
                        }),
                        child: Semantics(
                          label: widget.turns[j].userText,
                          button: true,
                          child: InkWell(
                            key: Key('writing-tick-$j'),
                            onTap: () => _jump(j),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 110),
                                margin: const EdgeInsets.only(left: 7),
                                width: j == i
                                    ? 21
                                    : j == now
                                    ? 17
                                    : marked
                                    ? 12
                                    : 7,
                                height: 2,
                                color: j == i
                                    ? c.ink
                                    : marked || j == now
                                    ? gold
                                    : c.faint.withValues(alpha: .6),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              if (i != null && item != null && box.maxHeight >= 112)
                Positioned(
                  left: 29,
                  top: (dy - 50).clamp(0.0, box.maxHeight - 112),
                  width: math.min(332, box.maxWidth - 34),
                  child: Material(
                    color: c.panel,
                    elevation: 9,
                    shape: RoundedRectangleBorder(
                      side: BorderSide(color: c.strong),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: const Key('writing-turn-preview'),
                      onTap: () => _jump(i),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 7, 8, 12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    item.userText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: UiText.sans(
                                      13,
                                      weight: FontWeight.w600,
                                      color: c.ink,
                                    ),
                                  ),
                                ),
                                _smallIcon(
                                  'writing-rail-mark',
                                  widget.marks.contains(i)
                                      ? Icons.bookmark
                                      : Icons.bookmark_border,
                                  widget.marks.contains(i)
                                      ? l.wsUnmark
                                      : l.wsMark,
                                  () => widget.toggle(i),
                                ),
                              ],
                            ),
                            Text(
                              item.assistantText.isNotEmpty
                                  ? item.assistantText
                                  : item.error ?? '',
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                12.5,
                                color: c.muted,
                                height: 1.55,
                              ),
                            ),
                          ],
                        ),
                      ),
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
