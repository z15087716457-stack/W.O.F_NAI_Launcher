part of 'world_desk.dart';

extension _WorldLinks on _WorldDeskState {
  List<String> _updates() {
    if (shelf == null || book.books.isEmpty) return const [];
    final originals = {for (final g in shelf!.groups()) g.id: g};
    return [
      for (final entry in book.books.entries)
        if (originals[entry.key]?.name != entry.value ||
            book.differences(entry.key, shelf!.rows(entry.key)).isNotEmpty)
          entry.value,
    ];
  }

  void _returnToAll() {
    category = null;
    filter = null;
    query = '';
    checked.clear();
  }

  void _local(TextLorebookEntry entry) {
    change(() {
      book.localCopy(entry);
      _returnToAll();
    });
  }

  Future<void> _inspect(TextLorebookEntry entry) async {
    final l = context.l10n;
    final result = await showStudioDialog<String>(
      context: context,
      builder: (ctx) => StudioDialogFrame(
        title: entry.name,
        subtitle:
            '${book.books[entry.groupId]}  ·  ${lorebookTriggerModeLabel(entry.triggerMode)}',
        body: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              if (entry.illustration case final art?)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: double.infinity,
                    height: 152,
                    child: _asset(art, alignment: Alignment.topCenter),
                  ),
                ),
              SelectableText(
                entry.content,
                style: UiText.sans(14, color: ctx.ui.ink, height: 1.68),
              ),
              if (entry.keys.isNotEmpty)
                Text(
                  entry.keys.join(' · '),
                  style: UiText.sans(12, color: ctx.ui.muted),
                ),
              if (entry.secondaryKeys.isNotEmpty)
                Text(
                  entry.secondaryKeys.join(' · '),
                  style: UiText.sans(12, color: ctx.ui.muted),
                ),
              if (shelf != null)
                UiBtn(
                  tone: UiBtnTone.ghost,
                  size: UiBtnSize.small,
                  onTap: () => Navigator.pop(ctx, 'open'),
                  children: [
                    const UiGlyph(UiGlyphs.external, size: 13),
                    Text(l.gwWorldShowSource),
                  ],
                ),
            ],
          ),
        ),
        actions: [
          StudioDialogBtn(
            label: book.enabled(entry)
                ? l.rpGameStopped
                : l.modelService_enable,
            onPressed: entry.enabled
                ? () => Navigator.pop(ctx, 'toggle')
                : null,
          ),
          StudioDialogBtn(
            label: l.gwWorldLocalize,
            tone: StudioDialogBtnTone.primary,
            onPressed: () => Navigator.pop(ctx, 'copy'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (result == 'open') shelf!.open(book: entry.groupId);
    if (result == 'toggle') change(() => book.toggle(entry));
    if (result == 'copy') _local(entry);
  }

  Future<void> _import() async {
    final l = context.l10n;
    try {
      final source = await shelf!.importFile();
      if (source == null) return;
      change(() {
        for (final e in source.entries) {
          book.put(e);
        }
        for (final name in source.labels) {
          if (!book.categories.contains(name)) book.categories.add(name);
        }
        for (final item in source.icons.entries) {
          book.icons.putIfAbsent(item.key, () => item.value);
        }
        _returnToAll();
      });
    } on Object {
      if (mounted) _refresh(() => message = l.gwWorldFileError);
    }
  }

  Future<TextLorebookGroup?> _store([
    List<TextLorebookEntry>? selection,
  ]) async {
    final l = context.l10n;
    final source = selection == null
        ? book
        : GameWorld(
            entries: selection,
            icons: book.icons,
            categories: book.labels,
          );
    var title = widget.title;
    final name = await showStudioDialog<String>(
      context: context,
      builder: (ctx) => StudioDialogFrame(
        title: l.gwWorldNew,
        subtitle:
            '${l.gwWorldStore}   ·   ${source.entries.length} ${l.gwWorldCount}',
        body: StudioField(
          label: l.gwWorldBookTitle,
          child: StudioTextField(
            initialValue: title,
            autofocus: true,
            onChanged: (s) => title = s,
          ),
        ),
        actions: [
          StudioDialogBtn(
            label: l.common_cancel,
            onPressed: () => Navigator.pop(ctx),
          ),
          StudioDialogBtn(
            key: const Key('world-store'),
            label: l.common_save,
            tone: StudioDialogBtnTone.primary,
            onPressed: () {
              if (title.trim().isNotEmpty) Navigator.pop(ctx, title.trim());
            },
          ),
        ],
      ),
    );
    if (name == null || !mounted) return null;
    final created = shelf!.record(name, source);
    _refresh(() => message = '${l.gwWorldCopied} · $name');
    return created;
  }

  Future<void> _transfer(List<TextLorebookEntry> selection, bool move) async {
    final l = context.l10n,
        groups = shelf!.groups().where((e) => e.id != widget.original?.id);
    final id = await showStudioDialog<String>(
      context: context,
      builder: (ctx) => StudioDialogFrame(
        title: l.gwWorldTransfer,
        subtitle: selection.map((e) => e.name).join('、'),
        body: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (move && widget.original != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: UiBtn(
                    key: const Key('world-target-loose'),
                    tone: UiBtnTone.ghost,
                    onTap: () => Navigator.pop(ctx, 'general:'),
                    children: [
                      const UiGlyph(UiGlyphs.move, size: 14),
                      Text(l.gwShelfIntoGeneral),
                    ],
                  ),
                ),
              for (final g in groups)
                _linkRow(
                  ctx,
                  g.name,
                  '${shelf!.rows(g.id).length} ${l.gwWorldCount}',
                  UiGlyphs.book,
                  UiBtn(
                    key: ValueKey('world-target-${g.id}'),
                    size: UiBtnSize.small,
                    onTap: () => Navigator.pop(ctx, g.id),
                    children: [
                      Text(move ? l.localGallery_moveSelected : l.common_copy),
                    ],
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: UiBtn(
                  tone: UiBtnTone.ghost,
                  onTap: () => Navigator.pop(ctx, ''),
                  children: [
                    const UiGlyph(UiGlyphs.plus, size: 14),
                    Text(l.gwWorldNew),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (id == null || !mounted) return;
    if (move && !local && id.isNotEmpty) {
      shelf!.reassign(selection.map((e) => e.id), id == 'general:' ? null : id);
      _refresh(checked.clear);
      return;
    }
    if (id.isEmpty) {
      if (await _store(selection) == null || !mounted) return;
    } else {
      final target = shelf!.groups().firstWhere((e) => e.id == id);
      shelf!.append(target, selection);
    }
    if (move) change(() => book.remove(selection.map((e) => e.id).toSet()));
    _refresh(() {
      checked.clear();
      message = l.gwWorldCopied;
    });
  }

  Widget _linkRow(
    BuildContext ctx,
    String name,
    String note,
    String glyph,
    Widget controls, {
    ImageProvider? image,
  }) {
    final c = ctx.ui;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        spacing: 12,
        children: [
          Container(
            width: 38,
            height: 46,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              color: c.control,
            ),
            clipBehavior: Clip.antiAlias,
            child: image == null
                ? Center(child: UiGlyph(glyph, size: 17, color: c.muted))
                : Image(
                    image: image,
                    fit: BoxFit.cover,
                    alignment: Alignment.topCenter,
                    errorBuilder: (_, _, _) => UiGlyph(glyph, color: c.faint),
                  ),
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(
                    13.5,
                    color: c.ink,
                    weight: FontWeight.w600,
                  ),
                ),
                if (note.isNotEmpty)
                  Text(
                    note,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(12, color: c.muted),
                  ),
              ],
            ),
          ),
          controls,
        ],
      ),
    );
  }

  Future<void> _mount() async {
    final l = context.l10n;
    await showStudioDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final books = {for (final g in shelf!.groups()) g.id: g};
          final ids = {...book.books.keys, ...books.keys};
          return StudioDialogFrame(
            title: l.gwWorldLink,
            width: 552,
            subtitle: l.gwWorldDraft,
            body: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (ids.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        l.gwWorldEmpty,
                        style: UiText.sans(13, color: ctx.ui.muted),
                      ),
                    ),
                  for (final id in ids)
                    Builder(
                      builder: (ctx) {
                        final g = books[id],
                            linked = book.books.containsKey(id),
                            rows = shelf!.rows(id);
                        final diff = linked && g != null
                            ? book.differences(id, rows)
                            : const <String>[];
                        final updated =
                            g != null &&
                            linked &&
                            (diff.isNotEmpty || g.name != book.books[id]);
                        return _linkRow(
                          ctx,
                          g?.name ?? book.books[id]!,
                          g == null
                              ? l.gwWorldMissing
                              : updated
                              ? '${l.gwWorldChanged} · ${diff.join("、")}'
                              : '${rows.length} ${l.gwWorldCount}${linked ? "   ·   ${l.gwWorldPin}" : ""}',
                          updated ? UiGlyphs.refresh : UiGlyphs.book,
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 6,
                            children: [
                              if (updated)
                                UiBtn(
                                  key: ValueKey('world-refresh-$id'),
                                  size: UiBtnSize.small,
                                  tone: UiBtnTone.solid,
                                  onTap: () {
                                    change(() => book.mount(g, rows));
                                    refresh(() {});
                                  },
                                  children: [Text(l.gwWorldAdopt)],
                                ),
                              UiBtn(
                                key: ValueKey('world-link-$id'),
                                size: UiBtnSize.small,
                                tone: linked
                                    ? UiBtnTone.ghost
                                    : UiBtnTone.normal,
                                onTap: () {
                                  change(() {
                                    if (linked) {
                                      book.unmount(id);
                                    } else {
                                      book.mount(g!, rows);
                                    }
                                    _returnToAll();
                                  });
                                  refresh(() {});
                                },
                                children: [
                                  Text(
                                    linked ? l.gwWorldDetach : l.gwWorldAttach,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
            actions: [
              UiBtn(
                tone: UiBtnTone.ghost,
                onTap: () {
                  Navigator.pop(ctx);
                  shelf!.open();
                },
                children: [
                  const UiGlyph(UiGlyphs.external, size: 13),
                  Text(l.gwWorldLocate),
                ],
              ),
              StudioDialogBtn(
                key: const Key('world-links-close'),
                label: l.common_close,
                onPressed: () => Navigator.pop(ctx),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _cast() async {
    final l = context.l10n;
    final people = shelf!.people();
    String query = '';
    final busy = <String>{};
    await showStudioDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final list = people.where(
            (p) => p.name.toLowerCase().contains(query.toLowerCase()),
          );
          return StudioDialogFrame(
            title: l.gwWorldChoose,
            body: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (people.length > 5)
                    UiSearchField(
                      value: query,
                      hint: l.gwWorldHint,
                      onChanged: (s) => refresh(() => query = s),
                    ),
                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        people.isEmpty
                            ? l.gwWorldCastEmpty
                            : l.localGallery_noMatchingResults,
                        style: UiText.sans(13, color: ctx.ui.muted),
                      ),
                    ),
                  for (final p in list)
                    Builder(
                      builder: (ctx) {
                        final exists = book.profiles.containsValue(p.id);
                        return _linkRow(
                          ctx,
                          p.name,
                          p.summary.isEmpty ? p.description : p.summary,
                          UiGlyphs.user,
                          UiBtn(
                            key: ValueKey('world-person-${p.id}'),
                            size: UiBtnSize.small,
                            onTap: exists || busy.contains(p.id)
                                ? null
                                : () async {
                                    refresh(() => busy.add(p.id));
                                    final image = await shelf!.loadPortrait(p);
                                    if (!ctx.mounted || !mounted) return;
                                    final role = TextLorebookEntry(
                                      id: const Uuid().v4(),
                                      name: p.name,
                                      category: book.actorCategory,
                                      keys: [p.name],
                                      illustration: image,
                                      content: p.summary.isEmpty
                                          ? p.description
                                          : p.summary,
                                      profile: {
                                        if (p.summary.isNotEmpty &&
                                            p.description.isNotEmpty &&
                                            p.description != p.summary)
                                          'identity': p.description,
                                        if (p.speechStyle.isNotEmpty)
                                          'tone': p.speechStyle,
                                        if (p.visualPrompt.isNotEmpty)
                                          'appearance': p.visualPrompt,
                                        if (p.povHint.isNotEmpty)
                                          'perspective': p.povHint,
                                      },
                                    );
                                    change(() {
                                      book.put(role);
                                      book.profiles[role.id] = p.id;
                                      _returnToAll();
                                    });
                                    refresh(() => busy.remove(p.id));
                                  },
                            children: [
                              Text(exists ? l.gwWorldStored : l.common_add),
                            ],
                          ),
                          image: shelf!.portrait(p),
                        );
                      },
                    ),
                ],
              ),
            ),
            actions: [
              UiBtn(
                tone: UiBtnTone.ghost,
                size: UiBtnSize.small,
                onTap: () {
                  Navigator.pop(ctx);
                  shelf!.open(cast: true);
                },
                children: [
                  const UiGlyph(UiGlyphs.external, size: 13),
                  Text(l.gwWorldBrowse),
                ],
              ),
              StudioDialogBtn(
                key: const Key('world-cast-close'),
                label: l.common_close,
                onPressed: () => Navigator.pop(ctx),
              ),
            ],
          );
        },
      ),
    );
  }
}
