part of 'game_workshop_view.dart';

extension _SceneEditor on _GameWorkshopViewState {
  Widget _sceneMedia(GameScene page, bool panel) {
    final l = context.l10n, c = context.ui;
    Widget layer(
      String label,
      String icon,
      String? current,
      ValueChanged<String?> apply,
    ) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 1,
        children: [
          UiBtn(
            tone: UiBtnTone.ghost,
            size: UiBtnSize.small,
            tooltip: label,
            onTap: () async {
              final next = await widget.attach();
              if (mounted && scene == page && next != null) {
                _edit(() => apply(next));
              }
            },
            children: [
              if (current == null)
                UiGlyph(icon)
              else
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Image(
                    image: widget.artwork(current),
                    fit: BoxFit.cover,
                    width: 21,
                    height: 19,
                    errorBuilder: (_, _, _) => UiGlyph(icon, color: c.error),
                  ),
                ),
              Text(label),
            ],
          ),
          if (current != null)
            UiIconBox(
              glyph: UiGlyphs.close,
              tooltip: l.ag_editRemoveImage,
              size: 24,
              glyphSize: 12,
              onTap: () => _edit(() => apply(null)),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                l.gwReadScene,
                style: UiText.sans(13, color: c.muted),
              ),
            ),
            if (page.illustrated)
              UiIconBox(
                size: 22,
                glyphSize: 14,
                glyph: UiGlyphs.expand,
                tooltip: l.gwExpandScene,
                onTap: () =>
                    openSceneIllustration(context, page, widget.artwork),
              ),
          ],
        ),
        Container(
          height: 174,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: c.card,
            border: Border.all(color: c.line),
            borderRadius: BorderRadius.circular(11),
          ),
          child: page.illustrated
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    StagePicture(
                      backdrop: page.art,
                      portrait: page.portrait,
                      expression: page.expression,
                      image: widget.artwork,
                      cover: !panel,
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Color(0xc9000000)],
                          stops: [.45, 1],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 16,
                      bottom: 13,
                      right: 16,
                      child: Text(
                        page.name,
                        style: literaryType(19, Colors.white),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                )
              : Center(
                  child: UiBtn(
                    tone: UiBtnTone.ghost,
                    onTap: () async {
                      final id = await widget.attach();
                      if (id != null && mounted && page == scene) {
                        _edit(() => page.art = id);
                      }
                    },
                    children: [
                      const UiGlyph(UiGlyphs.image),
                      Text(l.refs_importImages),
                    ],
                  ),
                ),
        ),
        Wrap(
          spacing: 4,
          runSpacing: 6,
          children: [
            layer(
              l.gwArtBackground,
              UiGlyphs.image,
              page.art,
              (v) => page.art = v,
            ),
            layer(
              l.gwArtPortrait,
              UiGlyphs.user,
              page.portrait,
              (v) => page.portrait = v,
            ),
            layer(
              l.gwArtExpression,
              UiGlyphs.layers,
              page.expression,
              (v) => page.expression = v,
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _sceneEditor(GameProject p, GameScene s) {
    final l = context.l10n, c = context.ui;
    final panel = p.panels.contains(s);
    final pages = panel ? p.panels : p.scenes;
    final index = pages.indexOf(s);
    void shift(int offset) => _edit(() {
      pages.removeAt(index);
      pages.insert(index + offset, s);
    });
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(panel ? l.gwPanelName : l.gwSceneName),
        UiTextInput(
          value: s.name,
          onChanged: (value) => _edit(() => s.name = value),
        ),
        const SizedBox(height: 15),
        _label(panel ? l.gwPanel : l.gwNarration),
        _paragraph(
          value: s.body,
          hint: panel ? l.gwNoPanelBody : l.gwBody,
          write: (text) => _edit(() => s.body = text),
        ),
        if (!panel && p.isEnding(s)) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _ruleToggle(
                context,
                'secret',
                l.gwSecretEnd,
                s.secretEnding,
                () => _edit(() => s.secretEnding = !s.secretEnding),
              ),
              if (s.secretEnding)
                Text(l.gwSecretEndHint, style: UiText.sans(12, color: c.muted)),
            ],
          ),
        ],
      ],
    );
    final add = UiBtn(
      size: UiBtnSize.small,
      onTap: () =>
          _edit(() => s.choices.add(SceneChoice(label: '', target: ''))),
      children: [const UiGlyph(UiGlyphs.plus), Text(l.gwChoice)],
    );
    return [
      Row(
        spacing: 8,
        children: [
          if (!panel)
            UiIconBox(
              glyph: UiGlyphs.arrowLeft,
              tooltip: l.gwGoGraph,
              onTap: () => _show(s, graph: true),
            ),
          Text(
            (index + 1).toString().padLeft(2, '0'),
            style: UiText.mono(14, color: c.accent),
          ),
          Expanded(
            child: Text(
              panel
                  ? l.gwPanel
                  : s.id == p.entry
                  ? l.gwEntry
                  : l.gwScene,
              style: literaryType(23, c.ink),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (panel)
            UiBtn(
              tone: UiBtnTone.ghost,
              size: UiBtnSize.small,
              onTap: () => _saveTemplate(p, s),
              children: [
                const UiGlyph(UiGlyphs.layers),
                Text(l.gwSaveTemplate),
              ],
            ),
          if (!panel && widget.sounds != null)
            UiBtn(
              key: const Key('scene-audio'),
              tone: UiBtnTone.ghost,
              tooltip: l.gwSoundLab,
              onTap: () => editSceneSounds(context, s, widget.sounds!, _edit),
              children: [
                const UiGlyph(soundWaveGlyph),
                if (MediaQuery.sizeOf(context).width > 500) Text(l.gwSoundLab),
                if (s.hasAudio) UiGlyph(UiGlyphs.check, color: c.ok),
              ],
            ),
          if (pages.length > 1) ...[
            UiIconBox(
              glyph: UiGlyphs.arrowUp,
              tooltip: l.layer_moveUp,
              onTap: index > 0 ? () => shift(-1) : null,
            ),
            UiIconBox(
              glyph: UiGlyphs.arrowDown,
              tooltip: l.layer_moveDown,
              onTap: index < pages.length - 1 ? () => shift(1) : null,
            ),
          ],
        ],
      ),
      const SizedBox(height: 24),
      LayoutBuilder(
        builder: (_, box) => box.maxWidth >= 784
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 30,
                children: [
                  Expanded(flex: 55, child: content),
                  Expanded(flex: 45, child: _sceneMedia(s, panel)),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 18,
                children: [content, _sceneMedia(s, panel)],
              ),
      ),
      const SizedBox(height: 24),
      if (panel) ...[
        LayoutBuilder(
          builder: (_, box) {
            final wide = box.maxWidth > 645;
            final width = wide ? (box.maxWidth - 32) / 3 : box.maxWidth;
            Widget field(String label, Widget child) => SizedBox(
              width: width,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [_label(label), child],
              ),
            );
            return Wrap(
              spacing: 16,
              runSpacing: 14,
              children: [
                field(
                  l.gwAppearance,
                  StudioSelect<PanelLayout>(
                    value: p.layout,
                    placeholder: l.gwAppearance,
                    options: [
                      StudioSelectOption(
                        value: PanelLayout.inline,
                        label: l.gwInline,
                      ),
                      StudioSelectOption(
                        value: PanelLayout.dock,
                        label: l.gwDock,
                      ),
                      StudioSelectOption(
                        value: PanelLayout.floating,
                        label: l.gwFloat,
                      ),
                    ],
                    onChanged: (value) => _edit(() => p.layout = value),
                  ),
                ),
                field(
                  l.gwGlyph,
                  StudioSelect<PanelMark>(
                    value: s.mark,
                    placeholder: l.gwGlyph,
                    options: [
                      for (final mark in PanelMark.values)
                        StudioSelectOption(
                          value: mark,
                          label: mark.title(context),
                          leading: UiGlyph(
                            mark.glyph,
                            size: 15,
                            color: c.muted,
                          ),
                        ),
                    ],
                    onChanged: (mark) => _edit(() => s.mark = mark),
                  ),
                ),
                field(
                  l.gwBind,
                  Tooltip(
                    message: l.gwAdjustHelp,
                    child: StudioSelect<String>(
                      value: s.control ?? '',
                      placeholder: l.gwStatDisplay,
                      options: [
                        StudioSelectOption(value: '', label: l.gwStatDisplay),
                        for (final stat in p.stats.where(
                          (v) => v.divisions > 0,
                        ))
                          StudioSelectOption(
                            value: stat.id,
                            label: stat.name,
                            subtitle:
                                '${stat.floor} — ${stat.ceiling}  ·  ${l.gwStep} ${stat.step}',
                          ),
                      ],
                      onChanged: (key) =>
                          _edit(() => s.control = key.isEmpty ? null : key),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        if (p.scenes.isNotEmpty) ...[
          const SizedBox(height: 20),
          _label(l.gwShownIn),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              UiFilterChip(
                label: l.gwAnyScene,
                selected: s.visibleIn.isEmpty,
                onTap: () => _edit(s.visibleIn.clear),
              ),
              for (final target in p.scenes)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 235),
                  child: UiFilterChip(
                    label: target.name,
                    selected: s.visibleIn.contains(target.id),
                    onTap: () => _edit(() {
                      if (!s.visibleIn.remove(target.id)) {
                        s.visibleIn.add(target.id);
                      }
                    }),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 20),
        Text(l.gwPanelHelp, style: UiText.sans(12, color: c.muted)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final stat in p.stats.where(
              (v) => !v.hidden && v.id != s.control,
            ))
              UiBtn(
                size: UiBtnSize.small,
                tone: s.fields.contains(stat.id)
                    ? UiBtnTone.accent
                    : UiBtnTone.normal,
                onTap: () => _edit(() {
                  if (!s.fields.remove(stat.id)) s.fields.add(stat.id);
                }),
                children: [
                  UiGlyph(
                    s.fields.contains(stat.id) ? UiGlyphs.close : UiGlyphs.plus,
                  ),
                  Flexible(
                    child: Text(stat.name, overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
            UiBtn(
              size: UiBtnSize.small,
              tone: UiBtnTone.ghost,
              onTap: () => _editStat(p),
              children: [const UiGlyph(UiGlyphs.plus), Text(l.gwNewStat)],
            ),
          ],
        ),
        const SizedBox(height: 16),
      ],
      Row(
        spacing: 10,
        children: [
          Expanded(
            child: Text(
              l.gwOptions,
              style: UiText.sans(15, color: c.ink, weight: FontWeight.w600),
            ),
          ),
          add,
        ],
      ),
      const SizedBox(height: 10),
      ColoredBox(color: c.line, child: const SizedBox(height: 1)),
      for (final (i, choice) in s.choices.indexed)
        Padding(
          key: ObjectKey(choice),
          padding: const EdgeInsets.only(top: 11),
          child: LayoutBuilder(
            builder: (ctx, size) {
              final narrow = size.maxWidth < 615;
              final fields = Row(
                spacing: 9,
                children: [
                  _choiceLetter(i),
                  Expanded(
                    child: UiTextInput(
                      value: choice.label,
                      hint: l.gwAction,
                      onChanged: (v) => _edit(() => choice.label = v),
                    ),
                  ),
                  UiGlyph(UiGlyphs.arrowRight, size: 13, color: c.faint),
                  Expanded(
                    child: StudioSelect<String>(
                      value: !panel && choice.target.isEmpty
                          ? null
                          : choice.target,
                      placeholder: panel ? l.gwStay : l.gwNext,
                      options: [
                        if (panel)
                          StudioSelectOption(value: '', label: l.gwStay),
                        for (final page in p.scenes)
                          StudioSelectOption(value: page.id, label: page.name),
                      ],
                      onChanged: (v) => _edit(() => choice.target = v),
                    ),
                  ),
                ],
              );
              final tools = Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  UiIconBox(
                    glyph: choice.enabled ? UiGlyphs.eye : UiGlyphs.eyeOff,
                    tooltip: choice.enabled ? l.gwHideAction : l.gwShowAction,
                    onTap: () => _edit(() => choice.enabled = !choice.enabled),
                  ),
                  if (choice.art == null)
                    UiIconBox(
                      glyph: UiGlyphs.image,
                      tooltip: l.refs_importImages,
                      onTap: () async {
                        final id = await widget.attach();
                        if (mounted && scene == s && id != null) {
                          _edit(() => choice.art = id);
                        }
                      },
                    )
                  else
                    UiBtn(
                      size: UiBtnSize.small,
                      tooltip: l.ag_editRemoveImage,
                      onTap: () => _edit(() => choice.art = null),
                      children: [
                        Image(
                          image: widget.artwork(choice.art!),
                          width: 20,
                          height: 20,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              const UiGlyph(UiGlyphs.image),
                        ),
                        const UiGlyph(UiGlyphs.close),
                      ],
                    ),
                  UiBtn(
                    key: ValueKey('rule-choice-$i'),
                    size: UiBtnSize.small,
                    tone: choice.rule.empty
                        ? UiBtnTone.ghost
                        : UiBtnTone.accent,
                    tooltip: choice.rule.empty
                        ? l.gwEffects
                        : ruleDetail(p, choice.rule, author: true),
                    onTap: () => _editRule(p, choice: choice),
                    children: [
                      const UiGlyph(UiGlyphs.wrench),
                      if (!choice.rule.empty)
                        Text(
                          [
                            if (choice.rule.minutes > 0)
                              '+${gameClock(choice.rule.minutes)}',
                            if (choice.rule.effects.isNotEmpty)
                              '${choice.rule.effects.length}',
                          ].join(' · '),
                        ),
                    ],
                  ),
                  UiIconBox(
                    glyph: UiGlyphs.close,
                    tooltip: l.common_delete,
                    onTap: () => _edit(() => s.choices.remove(choice)),
                  ),
                ],
              );
              return narrow
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      spacing: 6,
                      children: [fields, tools],
                    )
                  : Row(
                      spacing: 8,
                      children: [
                        Expanded(child: fields),
                        tools,
                      ],
                    );
            },
          ),
        ),
      const SizedBox(height: 30),
      for (final e
          in p.direction?.cues.entries ?? const <MapEntry<String, GameCue>>[])
        if (e.value.scene == s.id)
          Align(
            alignment: Alignment.centerLeft,
            child: UiBtn(
              key: ValueKey('cue-from-scene-${e.key}'),
              tone: UiBtnTone.ghost,
              onTap: () => _direction(p, trigger: e.key),
              children: [
                const UiGlyph(UiGlyphs.branch),
                Flexible(
                  child: Text(
                    '${l.gwCue} · ${e.key}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      if (!panel && s.id != p.entry)
        Align(
          alignment: Alignment.centerLeft,
          child: UiBtn(
            tone: UiBtnTone.ghost,
            onTap: () => _edit(() => p.entry = s.id),
            children: [const UiGlyph(UiGlyphs.play), Text(l.gwMakeEntry)],
          ),
        ),
      Align(
        alignment: Alignment.centerRight,
        child: UiBtn(
          tone: confirm ? UiBtnTone.danger : UiBtnTone.ghost,
          tooltip: p.canRemove(s.id) ? null : l.gwUnlink,
          onTap: !p.canRemove(s.id)
              ? null
              : () {
                  if (!confirm) {
                    _refresh(() => confirm = true);
                    return;
                  }
                  _edit(() {
                    p.removeScene(s.id);
                    scene = null;
                  });
                },
          children: [Text(confirm ? l.gwConfirm : l.common_delete)],
        ),
      ),
    ];
  }
}
