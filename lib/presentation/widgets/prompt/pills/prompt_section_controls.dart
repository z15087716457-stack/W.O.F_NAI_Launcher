part of 'prompt_section_editor.dart';

const _powerGlyph = 'M12 2v10M6 5a9 9 0 1 0 12 0';
const _collapseGlyph = 'M5 3h14M5 21h14M8 8l4 4 4-4M8 16l4-4 4 4';
const _redoGlyph = 'M15 14l5-5-5-5M20 9H9a5 5 0 0 0 0 10h3';

extension _Controls on _PromptSectionEditorState {
  Widget _icon(
    String glyph,
    String label,
    VoidCallback? tap, {
    Key? key,
    bool accent = false,
  }) => GenIb(
    key: key,
    glyph: glyph,
    tooltip: label,
    size: 24,
    glyphSize: 14,
    dim: tap == null,
    color: accent ? context.ui.accent : null,
    onTap: tap,
  );

  Widget _button(String label, VoidCallback tap) => UiPressable(
    onTap: tap,
    builder: (context, hover) => Padding(
      padding: const EdgeInsets.all(5),
      child: Text(
        label,
        style: UiText.sans(
          12,
          color: hover ? context.ui.accent : context.ui.ink,
        ),
      ),
    ),
  );

  Widget _line(String label, List<Widget> trailing) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          overflow: TextOverflow.ellipsis,
          maxLines: 2,
          style: UiText.sans(12, color: context.ui.muted),
        ),
      ),
      ...trailing,
    ],
  );

  Widget _header(PromptSection s, bool folded) {
    final c = context.ui;
    final l = context.l10n;
    final hover = _hover == s.id || _anchor != null && _menuId == s.id;
    final edit = _editing == s.id && !reviewing;
    final style = UiText.sans(
      12.5,
      weight: FontWeight.w500,
      color: s.enabled ? c.ink : c.faint,
    );
    void fold() {
      if (reviewing) return;
      _active = s.id;
      lane.setFolded(s.id, !folded);
    }

    final title = MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: fold,
        onDoubleTap: reviewing ? null : () => _rename(s.id),
        onSecondaryTap: reviewing ? null : () => _showMenuForTitle(s.id),
        child: Row(
          children: [
            UiGlyph(
              folded ? UiGlyphs.chevronRight : UiGlyphs.chevronDown,
              size: 12,
              color: c.muted,
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                s.title,
                style: style,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
    return MouseRegion(
      onEnter: (_) => _update(() => _hover = s.id),
      onExit: (_) => _update(() => _hover = null),
      child: SizedBox(
        height: 26,
        child: Row(
          children: [
            Expanded(
              child: edit
                  ? UiTextInput(
                      key: _newTitle,
                      value: s.title,
                      selectAll: true,
                      autofocus: true,
                      height: 26,
                      style: style,
                      onSubmitted: (value) => _submitTitle(s.id, value),
                    )
                  : reviewing
                  ? title
                  : Builder(
                      builder: (button) =>
                          Draggable<({String scope, String id})>(
                            key: ValueKey('section-handle-${s.id}'),
                            data: (scope: widget.scope, id: s.id),
                            rootOverlay: true,
                            dragAnchorStrategy: pointerDragAnchorStrategy,
                            feedback: Material(
                              type: MaterialType.transparency,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                constraints: const BoxConstraints(
                                  maxWidth: 240,
                                ),
                                decoration: BoxDecoration(
                                  color: c.raised,
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(color: c.border),
                                ),
                                child: Text(
                                  s.title,
                                  style: style,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            child: Listener(
                              onPointerDown: (_) {
                                _active = s.id;
                                _headerButton = button;
                              },
                              child: title,
                            ),
                          ),
                    ),
            ),
            if (!reviewing && !edit && (hover || !s.enabled))
              _icon(
                _powerGlyph,
                s.enabled ? l.promptSection_off : l.promptSection_on,
                () => _power(s),
                accent: !s.enabled,
              ),
            if (!reviewing &&
                !edit &&
                (hover ||
                    MediaQuery.of(context).navigationMode ==
                        NavigationMode.directional ||
                    [
                      TargetPlatform.android,
                      TargetPlatform.iOS,
                    ].contains(Theme.of(context).platform)))
              Builder(
                builder: (button) => _icon(
                  UiGlyphs.more,
                  l.gen_more,
                  () => _showMenu(button, s.id),
                  key: ValueKey('section-menu-${s.id}'),
                ),
              ),
            if (reviewing && s.id == _local) ...[
              _icon(
                UiGlyphs.close,
                l.common_cancel,
                _reset,
                key: const Key('section-reject'),
              ),
              _icon(
                UiGlyphs.check,
                l.common_apply,
                _apply,
                key: const Key('section-accept'),
                accent: true,
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _showMenuForTitle(String id) {
    final button = _headerButton;
    if (button != null && button.mounted) _showMenu(button, id);
  }

  bool get _anyOpen => doc.sections.any((s) => !s.collapsed);
  String get _foldLabel => _anyOpen
      ? context.l10n.promptSection_fold
      : context.l10n.promptSection_unfold;
  void _foldAll() => lane.setFolded(null, _anyOpen);

  Widget _menu() {
    final l = context.l10n;
    final id = _menuId;
    final item = id == null ? null : doc.body(id)?.header;
    final i = item == null ? -1 : doc.sections.indexOf(item);
    return UiMenu(
      width: 248,
      onClose: _closeMenu,
      items: item == null
          ? [
              UiMenuItem(
                key: const Key('section-add'),
                label: l.promptSection_new,
                glyph: UiGlyphs.plus,
                onTap: _insert,
              ),
              UiMenuItem(
                key: const Key('section-agent'),
                label: _busy == null
                    ? l.promptSection_organize
                    : l.common_cancel,
                glyph: _busy == null ? UiGlyphs.spark : UiGlyphs.close,
                enabled: _busy != null || doc.text.trim().isNotEmpty,
                onTap: _busy == null ? _request : _reset,
              ),
              UiMenuItem(
                divider: true,
                label: l.promptSection_split,
                glyph: UiGlyphs.scissors,
                trailing: 'Ctrl Enter',
                onTap: _split,
              ),
              if (doc.sections.isNotEmpty)
                UiMenuItem(
                  key: const Key('section-fold-all'),
                  label: _foldLabel,
                  glyph: _collapseGlyph,
                  onTap: _foldAll,
                ),
              UiMenuItem(
                key: const Key('section-preview'),
                label: l.promptSection_preview,
                glyph: UiGlyphs.eye,
                onTap: () => _update(() => _preview = true),
              ),
              UiMenuItem(
                key: const Key('section-undo'),
                label: l.common_undo,
                glyph: UiGlyphs.undo,
                divider: true,
                enabled: lane.canUndo,
                onTap: lane.undo,
              ),
              UiMenuItem(
                label: l.common_redo,
                glyph: _redoGlyph,
                enabled: lane.canRedo,
                onTap: lane.redo,
              ),
              if (doc.sections.isNotEmpty)
                UiMenuItem(
                  label: l.promptSection_clear,
                  divider: true,
                  glyph: UiGlyphs.minus,
                  subtitle: l.promptSection_keep,
                  onTap: () => _remove(null),
                ),
            ]
          : [
              UiMenuItem(
                label: l.common_rename,
                glyph: UiGlyphs.pencil,
                trailing: 'F2',
                onTap: () => _rename(item.id),
              ),
              UiMenuItem(
                label: item.enabled ? l.promptSection_off : l.promptSection_on,
                glyph: _powerGlyph,
                onTap: () => _power(item),
              ),
              UiMenuItem(
                label: l.promptSection_below,
                glyph: UiGlyphs.plus,
                onTap: () =>
                    _insert(position: doc.body(item.id)!.end, index: i + 1),
              ),
              UiMenuItem(
                label: l.promptSection_up,
                glyph: UiGlyphs.arrowUp,
                divider: true,
                enabled: i > 0,
                onTap: () => _commit(doc.moveSection(item.id, i - 1)),
              ),
              UiMenuItem(
                label: l.promptSection_down,
                glyph: UiGlyphs.arrowDown,
                enabled: i + 1 < doc.sections.length,
                onTap: () => _commit(doc.moveSection(item.id, i + 1)),
              ),
              UiMenuItem(
                label: l.promptSection_local,
                enabled: _busy == null,
                glyph: UiGlyphs.spark,
                divider: true,
                onTap: () => _update(() {
                  _local = item.id;
                  _instruction = '';
                  _hint = null;
                }),
              ),
              UiMenuItem(
                label: l.promptSection_remove,
                trailing: l.promptSection_keep,
                glyph: UiGlyphs.minus,
                divider: true,
                onTap: () => _remove(item.id),
              ),
            ],
    );
  }
}
