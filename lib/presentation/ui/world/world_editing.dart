part of 'world_desk.dart';

extension _WorldEditing on _WorldDeskState {
  Future<void> _edit([TextLorebookEntry? entry]) async {
    if (entry?.groupId != null) {
      await _inspect(entry!);
      return;
    }
    final l = context.l10n;
    String? image = entry?.illustration;
    var keep = false;
    final result = await showStudioDialog<TextLorebookEntry>(
      context: context,
      builder: (ctx) => TextStudioLorebookEditorDialog(
        initialEntry: entry,
        onConvertToPersona: widget.convert == null || entry == null
            ? null
            : () => widget.convert!(entry.id),
        availableCategories: book.labels,
        categoryIcons: book.icons,
        initialCategory: category,
        actorCategory: book.actorCategory,
        onKeepProfile:
            local && shelf != null && !book.profiles.containsKey(entry?.id)
            ? () => keep = true
            : null,
        illustration: StatefulBuilder(
          builder: (ctx, refresh) {
            final c = ctx.ui;
            return Row(
              spacing: 8,
              children: [
                if (image case final id?)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: SizedBox(
                      width: 52,
                      height: 56,
                      child: _asset(id, alignment: Alignment.topCenter),
                    ),
                  ),
                Flexible(
                  child: UiBtn(
                    key: const Key('world-art'),
                    size: UiBtnSize.small,
                    onTap: () async {
                      final chosen = await _chooseImage();
                      if (chosen != null && ctx.mounted) {
                        refresh(() => image = chosen);
                      }
                    },
                    children: [
                      const UiGlyph(UiGlyphs.image, size: 13),
                      Flexible(
                        child: Text(
                          image == null ? l.rpStill : l.gwWorldEditImage,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                if (image != null)
                  UiIconBox(
                    glyph: UiGlyphs.trash,
                    color: c.muted,
                    tooltip: l.gwWorldRemoveImage,
                    onTap: () => refresh(() => image = null),
                  ),
              ],
            );
          },
        ),
      ),
    );
    if (result == null || !mounted) return;
    final updated = result.copyWith(
      id: entry?.id ?? const Uuid().v4(),
      illustration: image,
      clearIllustration: image == null,
    );
    change(() {
      book.put(updated);
      if (keep) book.profiles[updated.id] = shelf!.savePersona(updated);
      if (category != null && category != result.category) category = null;
      if (!_accept(result)) {
        query = '';
        filter = null;
      }
    });
  }

  Future<String?> _chooseImage() async {
    if (widget.pictures.isEmpty) return widget.attach();
    final l = context.l10n;
    return showStudioDialog<String>(
      context: context,
      builder: (ctx) => StudioDialogFrame(
        title: l.gwWorldPicture,
        width: 520,
        body: SingleChildScrollView(
          child: Wrap(
            spacing: 9,
            runSpacing: 9,
            children: [
              for (final id in widget.pictures)
                UiPressable(
                  key: ValueKey('world-art-$id'),
                  onTap: () => Navigator.pop(ctx, id),
                  builder: (cx, hover) => Container(
                    width: 86,
                    height: 88,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      color: cx.ui.control,
                    ),
                    foregroundDecoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: hover ? cx.ui.accent : cx.ui.border,
                        width: hover ? 2 : 1,
                      ),
                    ),
                    child: _asset(id, alignment: Alignment.topCenter),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          StudioDialogBtn(
            label: l.gwWorldEditImage,
            glyph: UiGlyphs.upload,
            onPressed: () async {
              final picked = await widget.attach();
              if (ctx.mounted && picked != null) Navigator.pop(ctx, picked);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _picture(TextLorebookEntry entry) async {
    final chosen = await _chooseImage();
    if (chosen != null) {
      change(() => book.put(entry.copyWith(illustration: chosen)));
    }
  }

  Future<void> _manage() async {
    final counts = <String, int>{};
    for (final e in book.entries.where((e) => e.groupId == null)) {
      counts[e.category] = (counts[e.category] ?? 0) + 1;
    }
    final result = await showStudioDialog<LoreCategoriesEditResult>(
      context: context,
      builder: (_) => TextStudioLoreCategoriesDialog(
        scopeTitle: widget.title,
        initialCategories: book.labels,
        initialCategoryIcons: book.icons,
        entryCounts: counts,
      ),
    );
    if (result == null) return;
    change(() {
      book.recategorize(
        names: result.categories,
        symbols: result.categoryIcons,
        renamed: result.renames,
        deleted: result.deleted,
      );
      category = result.deleted.contains(category)
          ? null
          : result.renames[category] ?? category;
    });
  }

  Future<void> _delete(List<TextLorebookEntry> items) async {
    final l = context.l10n;
    final confirmed = await showStudioDialog<bool>(
      context: context,
      builder: (ctx) => StudioDialogFrame(
        title: l.gwWorldConfirm,
        danger: true,
        body: SingleChildScrollView(
          child: Text(
            items.map((e) => e.name).join('、'),
            style: UiText.sans(13, color: ctx.ui.ink),
          ),
        ),
        actions: [
          StudioDialogBtn(
            label: l.common_cancel,
            onPressed: () => Navigator.pop(ctx),
          ),
          StudioDialogBtn(
            key: const Key('world-confirm-delete'),
            label: l.common_delete,
            tone: StudioDialogBtnTone.dangerSolid,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      change(() => book.remove(items.map((e) => e.id).toSet()));
    }
  }

  void _check(String id) => _refresh(() {
    if (!checked.remove(id)) checked.add(id);
  });

  Widget _bulk(List<TextLorebookEntry> list) {
    final l = context.l10n, c = context.ui;
    final rows = list.where((e) => e.groupId == null).toList();
    final selected = rows.where((e) => checked.contains(e.id)).toList();
    final all = rows.isNotEmpty && selected.length == rows.length;
    final total = list
        .where(book.enabled)
        .fold(0, (n, e) => n + e.estimatedTokens);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (rows.isNotEmpty)
          UiBtn(
            key: const Key('world-all'),
            tone: UiBtnTone.ghost,
            size: UiBtnSize.small,
            onTap: () => _refresh(() {
              checked.clear();
              if (!all) checked.addAll(rows.map((e) => e.id));
            }),
            children: [
              UiCheckBox(value: all),
              Text(
                selected.isEmpty
                    ? l.common_selectAll
                    : '${selected.length} / ${rows.length}',
              ),
            ],
          ),
        if (selected.isEmpty)
          Text(
            '${list.length} ${l.gwWorldCount}   ·   $total tok',
            style: UiText.mono(11.5, color: c.muted),
          )
        else ...[
          UiAnchoredMenu(
            trigger: (open) => UiBtn(
              key: const Key('world-move-cat'),
              size: UiBtnSize.small,
              onTap: open,
              children: [
                Text(l.common_category),
                const UiGlyph(UiGlyphs.chevronDown, size: 11),
              ],
            ),
            items: [
              for (final name in [...book.labels, ''])
                UiMenuItem(
                  label: lorebookCategoryLabel(name),
                  onTap: () => change(() {
                    for (final item in selected) {
                      book.put(item.copyWith(category: name));
                    }
                    checked.clear();
                    category = null;
                  }),
                ),
            ],
          ),
          if (shelf != null) ...[
            UiIconBox(
              glyph: UiGlyphs.copy,
              tooltip: l.common_copy,
              onTap: () => _transfer(selected, false),
            ),
            UiIconBox(
              glyph: UiGlyphs.move,
              tooltip: l.localGallery_moveSelected,
              onTap: () => _transfer(selected, true),
            ),
          ],
          UiIconBox(
            glyph: UiGlyphs.trash,
            tooltip: l.common_delete,
            onTap: () => _delete(selected),
          ),
        ],
      ],
    );
  }
}
