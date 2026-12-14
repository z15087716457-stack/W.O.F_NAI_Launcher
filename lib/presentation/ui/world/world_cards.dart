part of 'world_desk.dart';

extension _WorldCards on _WorldDeskState {
  Widget _grid(
    double width,
    List<TextLorebookEntry> items,
    int cols,
    bool cast,
  ) {
    final gap = cast ? 14.0 : 12.0;
    final cell = (width - gap * (cols - 1)) / cols;
    return Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [
        for (final entry in items)
          SizedBox(
            width: cell,
            child: cast
                ? _actor(entry, width > 800 ? 219 : 194)
                : _entry(entry, false, cell),
          ),
      ],
    );
  }

  Widget _asset(
    String id, {
    BoxFit fit = BoxFit.cover,
    Alignment alignment = Alignment.center,
  }) => Image(
    image: widget.artwork(id),
    fit: fit,
    alignment: alignment,
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );

  Widget _actor(TextLorebookEntry e, double height) {
    final c = context.ui, l = context.l10n, enabled = book.enabled(e);
    final radius = BorderRadius.circular(12);
    final badge = !enabled
        ? l.rpGameStopped
        : book.player == e.id
        ? l.rpHero
        : book.books[e.groupId] ??
              (e.triggerMode == LorebookTriggerMode.keyword
                  ? ''
                  : lorebookTriggerModeLabel(e.triggerMode));
    const title = Color(0xfff6f3e9);
    return UiPressable(
      key: ValueKey('world-card-${e.id}'),
      onTap: () => _edit(e),
      builder: (context, over) => Container(
        height: height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: c.card, borderRadius: radius),
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: over ? c.accent : c.muted.withValues(alpha: .21),
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (widget.banner case final banner?)
              _asset(banner)
            else
              ColoredBox(color: Color.lerp(c.accent, Colors.black, .72)!),
            const ColoredBox(color: Colors.black26),
            if (e.illustration case final image?)
              FractionallySizedBox(
                heightFactor: 1.7,
                alignment: Alignment.topCenter,
                child: AnimatedSlide(
                  duration: Duration(
                    milliseconds: MediaQuery.disableAnimationsOf(context)
                        ? 0
                        : 160,
                  ),
                  offset: Offset(0, over ? -.059 : -.043),
                  child: _asset(
                    image,
                    fit: BoxFit.fitHeight,
                    alignment: const Alignment(.45, -1),
                  ),
                ),
              )
            else
              Align(
                alignment: const Alignment(0, -.38),
                child: UiBlockIcon(
                  LorebookCategories.resolveEntryIcon(
                    e,
                    categoryIcons: book.icons,
                  ),
                  size: 44,
                  color: Colors.white38,
                ),
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Color(0x00081016),
                    Color(0xb4081016),
                    Color(0xff080e14),
                  ],
                  stops: [0, .34, .69, 1],
                ),
              ),
            ),
            if (!enabled) const ColoredBox(color: Colors.black45),
            Padding(
              padding: const EdgeInsets.all(13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    e.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: literaryType(19, title),
                  ),
                  if (e.content.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight:
                            MediaQuery.textScalerOf(context).scale(12) * 3.1,
                      ),
                      child: Text(
                        e.content,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          12,
                          color: const Color(0xffd6e0e4),
                          height: 1.55,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Positioned(
              top: 8,
              left: 9,
              right: 7,
              child: Row(
                children: [
                  if (badge.isNotEmpty)
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          badge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(11.5, color: title),
                        ),
                      ),
                    ),
                  const Spacer(),
                  _actions(e, portrait: true, hover: over),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _toggle(TextLorebookEntry e) {
    final enabled = book.enabled(e), locked = e.groupId != null && !e.enabled;
    final l = context.l10n;
    return Semantics(
      toggled: enabled,
      label: e.name,
      enabled: !locked,
      child: Tooltip(
        message: locked
            ? '${book.books[e.groupId]} · ${l.rpGameStopped}'
            : enabled
            ? l.rpGameStarted
            : l.rpGameStopped,
        child: UiPressable(
          key: ValueKey('world-toggle-${e.id}'),
          onTap: locked ? null : () => change(() => book.toggle(e)),
          builder: (context, over) => SizedBox(
            width: 36,
            height: 32,
            child: Center(
              child: UiSwitch(
                value: enabled,
                width: 30,
                height: 17,
                activeColor: context.ui.dark
                    ? const Color(0xff407c97)
                    : context.ui.accent,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _actions(
    TextLorebookEntry e, {
    bool portrait = false,
    bool hover = false,
  }) {
    final l = context.l10n,
        enabled = book.enabled(e),
        pinned = e.groupId != null,
        player = book.player == e.id;
    return UiAnchoredMenu(
      right: true,
      trigger: (open) => UiIconBox(
        key: ValueKey('world-actions-${e.id}'),
        size: 26,
        glyph: UiGlyphs.more,
        glyphSize: 14,
        tooltip: l.gwWorldEntry,
        onTap: open,
        color: portrait
            ? (hover ? Colors.white : Colors.white54)
            : context.ui.faint,
      ),
      items: [
        UiMenuItem(
          label: l.common_edit,
          glyph: UiGlyphs.pencil,
          onTap: () => _edit(e),
        ),
        UiMenuItem(
          label: enabled ? l.rpGameStopped : l.modelService_enable,
          enabled: !pinned || e.enabled,
          glyph: enabled ? UiGlyphs.eyeOff : UiGlyphs.eye,
          onTap: () => change(() => book.toggle(e)),
        ),
        if (local && book.isActor(e))
          UiMenuItem(
            label: player ? l.gwWorldNPC : l.gwWorldPlayer,
            enabled: enabled || player,
            glyph: UiGlyphs.personStar,
            onTap: () => change(() => book.player = player ? null : e.id),
          ),
        if (local &&
            shelf != null &&
            !pinned &&
            !book.profiles.containsKey(e.id))
          UiMenuItem(
            label: l.gwShelfKeep,
            glyph: UiGlyphs.userPlus,
            onTap: () {
              final id = shelf!.savePersona(e);
              change(() => book.profiles[e.id] = id);
            },
          ),
        if (pinned) ...[
          UiMenuItem(
            label: l.gwWorldLocalize,
            glyph: UiGlyphs.copy,
            onTap: () => _local(e),
          ),
          if (shelf != null)
            UiMenuItem(
              label: l.gwWorldShowSource,
              glyph: UiGlyphs.external,
              onTap: () => shelf!.open(book: e.groupId),
            ),
        ] else ...[
          UiMenuItem(
            label: l.gwWorldEditImage,
            glyph: UiGlyphs.image,
            onTap: () => _picture(e),
          ),
          if (e.illustration != null)
            UiMenuItem(
              label: l.gwWorldRemoveImage,
              glyph: UiGlyphs.ban,
              onTap: () =>
                  change(() => book.put(e.copyWith(clearIllustration: true))),
            ),
          if (shelf != null) ...[
            UiMenuItem(
              divider: true,
              label: l.common_copy,
              glyph: UiGlyphs.copy,
              onTap: () => _transfer([e], false),
            ),
            UiMenuItem(
              label: l.localGallery_moveSelected,
              glyph: UiGlyphs.move,
              onTap: () => _transfer([e], true),
            ),
          ],
          UiMenuItem(
            label: l.common_delete,
            glyph: UiGlyphs.trash,
            danger: true,
            divider: true,
            onTap: () => _delete([e]),
          ),
        ],
      ],
    );
  }

  Widget _entry(TextLorebookEntry e, bool row, double width) {
    final c = context.ui, enabled = book.enabled(e), l = context.l10n;
    final name = book.books[e.groupId];
    final small = width < 340;
    final icon = LorebookCategories.resolveEntryIcon(
      e,
      categoryIcons: book.icons,
    );
    final thumbnail = e.illustration;
    final meta = [
      if (name != null) name,
      lorebookCategoryLabel(e.category),
      if (row || e.triggerMode != LorebookTriggerMode.keyword)
        lorebookTriggerModeLabel(e.triggerMode),
      if (!enabled) l.rpGameStopped,
      if (row && width < 620) '${e.estimatedTokens} tok',
    ].join(' · ');
    return UiPressable(
      key: ValueKey('world-entry-${e.id}'),
      onTap: () => _edit(e),
      builder: (context, over) => Container(
        constraints: BoxConstraints(minHeight: row ? 60 : 104),
        padding: row
            ? const EdgeInsets.symmetric(vertical: 9, horizontal: 4)
            : const EdgeInsets.fromLTRB(11, 11, 9, 11),
        decoration: BoxDecoration(
          color: over
              ? c.hover
              : row
              ? null
              : c.card,
          border: row
              ? Border(top: BorderSide(color: c.border))
              : Border.all(color: over ? c.strong : c.border),
          borderRadius: row ? null : BorderRadius.circular(11),
        ),
        child: Row(
          children: [
            if (row) ...[
              if (e.groupId == null)
                UiPressable(
                  key: ValueKey('world-check-${e.id}'),
                  onTap: () => _check(e.id),
                  builder: (_, _) => SizedBox(
                    width: 28,
                    height: 36,
                    child: Center(
                      child: UiCheckBox(value: checked.contains(e.id)),
                    ),
                  ),
                )
              else
                SizedBox(
                  width: 28,
                  child: UiGlyph(UiGlyphs.link, color: c.muted, size: 14),
                ),
              const SizedBox(width: 6),
            ],
            if (!row || !small) ...[
              Container(
                width: row
                    ? 34
                    : small
                    ? 53
                    : 61,
                height: row ? 40 : 78,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: c.control,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: thumbnail == null
                    ? Center(
                        child: UiBlockIcon(
                          icon,
                          size: row ? 16 : 22,
                          color: c.muted,
                        ),
                      )
                    : _asset(
                        thumbnail,
                        alignment: book.isActor(e)
                            ? Alignment.topCenter
                            : Alignment.center,
                      ),
              ),
              const SizedBox(width: 9),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  Text(
                    e.name,
                    style: UiText.sans(
                      row ? 13 : 14,
                      color: enabled ? c.ink : c.muted,
                      weight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(11.5, color: c.muted),
                  ),
                  if (!row && e.content.isNotEmpty)
                    Text(
                      e.content,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(12, color: c.muted, height: 1.52),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            if (row && width >= 620)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Text(
                  '${e.estimatedTokens} tok',
                  style: UiText.mono(11, color: c.muted),
                ),
              ),
            if (row || width >= 312) _toggle(e),
            _actions(e),
          ],
        ),
      ),
    );
  }
}
