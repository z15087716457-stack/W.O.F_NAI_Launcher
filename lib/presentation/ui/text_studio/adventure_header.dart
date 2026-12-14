part of 'text_studio_view.dart';

/// The same dock and FX layer are used before and after the first action.
/// The landscape is only a heading and can scroll away on short windows.
class _OpeningTitle extends StatelessWidget {
  const _OpeningTitle(this.story);
  final TextStory story;
  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    return LayoutBuilder(
      builder: (ctx, b) {
        final width = b.maxWidth;
        final small = width < 492;
        final unnamed = story.title == l.wlNewAdventure;
        return Padding(
          padding: const EdgeInsets.fromLTRB(0, 0, 0, 15),
          child: SizedBox(
            key: const Key('rp-intro'),
            height: small ? 96 : 141,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                if (width >= 320)
                  Align(
                    alignment: Alignment.centerRight,
                    child: Image.asset(
                      'assets/images/writing_ridge_2.png',
                      width: width * (small ? .34 : .47),
                      fit: BoxFit.contain,
                      color: WritingArchivistPalette.landscape(c),
                    ),
                  ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth:
                        width *
                        (width < 320
                            ? 1
                            : small
                            ? .66
                            : .54),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        spacing: 8,
                        children: [
                          UiGlyph(UiGlyphs.chat, size: 15, color: c.goldInk),
                          Text(
                            l.wlRP,
                            style: UiText.sans(
                              12.5,
                              weight: FontWeight.w600,
                              color: c.goldInk,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: small ? 9 : 14),
                      Text(
                        unnamed
                            ? (small ? l.rpBeginCompact : l.rpBeginHere)
                            : story.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: literaryType(small ? 23 : 33, c.ink),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

extension _AdventureHeader on _TextStudioViewState {
  bool get _standard =>
      widget.data.workbenchScope == TextStudioWorkbenchScope.adventureOnly &&
      widget.data.activeStory?.isThirdPartyEngine == true &&
      widget.data.activeStory?.mode == TextStoryMode.adventure;

  Widget _adventureHeader(
    TextStory story, {
    required bool showLeft,
    required bool showRight,
    required bool floating,
    required bool history,
    required bool welcome,
    required double reserve,
  }) {
    final c = context.ui,
        l = context.l10n,
        data = widget.data,
        a = widget.actions;
    final model = data.activeModel;
    final intensity = model.supportsReasoningEffort
        ? _reasoningEffortLabelOf(l, story.params.reasoningEffort)
        : '';
    final enabled = !data.generating && !data.compacting;
    return SizedBox(
      height: TextStudioView.storyToolbarHeight + 1,
      child: WindowHeaderDragSurface(
        child: Padding(
          padding: EdgeInsets.only(
            left: 10,
            right: showRight ? 10 : reserve + 9,
          ),
          child: LayoutBuilder(
            builder: (_, box) {
              final wide = box.maxWidth >= 980,
                  tight = box.maxWidth < 535,
                  tiny = box.maxWidth < 330;
              final label = tight ? null : l.rpInspector;
              final edge = math.max(
                0.0,
                (box.maxWidth -
                        (wide
                            ? 232.0
                            : tight
                            ? 44.0
                            : 155.0)) /
                    2,
              );
              Widget tool(
                String glyph,
                String tooltip,
                VoidCallback? tap, {
                String? text,
                Key? key,
                bool selected = false,
              }) => UiBtn(
                key: key,
                tone: UiBtnTone.ghost,
                color: selected ? c.goldInk : null,
                padding: EdgeInsets.symmetric(horizontal: tiny ? 6 : 8),
                tooltip: tooltip,
                onTap: tap,
                children: [
                  UiGlyph(glyph, size: 15),
                  if (text != null) Text(text),
                ],
              );
              final choose = Builder(
                builder: (anchor) => UiBtn(
                  key: const Key('text-studio-model-capsule'),
                  tone: UiBtnTone.ghost,
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  tooltip: model.displayName,
                  onTap: () =>
                      _toggleToolbarPopover(_ToolbarPopover.model, anchor),
                  children: [
                    _ModelProviderLogo(
                      option: model,
                      size: 14,
                      monochromeColor: c.muted,
                    ),
                    if (!tight) ...[
                      Flexible(
                        child: Text(
                          model.displayName,
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: UiText.sans(
                            12.5,
                            color: c.ink,
                            weight: FontWeight.w500,
                          ),
                        ),
                      ),
                      if (wide && intensity.isNotEmpty)
                        Text(intensity, style: UiText.sans(11, color: c.goldInk)),
                      const UiGlyph(UiGlyphs.chevronDown, size: 12),
                    ],
                  ],
                ),
              );
              final right = Row(
                mainAxisSize: MainAxisSize.min,
                spacing: tiny ? 0 : 2,
                children: [
                  if (history && !tight)
                    tool(
                      UiGlyphs.pin,
                      l.gwRouteSave,
                      enabled ? () => _savePoint(story) : null,
                      text: wide ? l.gwSaves : null,
                      key: const Key('rp-mark'),
                    ),
                  if (history && !tiny)
                    tool(
                      UiGlyphs.branch,
                      l.gwWorlds,
                      enabled ? () => _worldline(story) : null,
                      text: wide ? l.gwWorlds : null,
                      key: const Key('rp-worldline'),
                    ),
                  tool(
                    UiGlyphs.panel,
                    l.rpInspector,
                    () => _showPane(AxisDirection.right, floating, showRight),
                    text: label,
                    selected: showRight,
                    key: const Key('rp-inspector'),
                  ),
                  if (wide)
                    Builder(
                      builder: (anchor) => UiBtn(
                        tooltip: l.textStudio_readingPrefsTitle,
                        tone: UiBtnTone.ghost,
                        onTap: () => _toggleToolbarPopover(
                          _ToolbarPopover.readingPrefs,
                          anchor,
                        ),
                        children: const [Text('Aa')],
                      ),
                    ),
                  if (a.onToggleAgent != null && !tiny)
                    AgentToggleButton(
                      key: const Key('text-studio-agent-toggle'),
                      expanded: data.agentOpen,
                      badge: data.agentBadge,
                      tooltip: l.textStudio_agentToggleTooltip,
                      onPressed: a.onToggleAgent!,
                    ),
                  Builder(
                    builder: (anchor) => tool(
                      UiGlyphs.more,
                      l.ag_more,
                      () => _openAdventureMenu(
                        anchor,
                        wide: wide,
                        tight: tight,
                        tiny: tiny,
                      ),
                      key: const Key('rp-more'),
                    ),
                  ),
                ],
              );
              return Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        tool(
                          showLeft ? UiGlyphs.doubleLeft : UiGlyphs.doubleRight,
                          l.wlArchives,
                          () =>
                              _showPane(AxisDirection.left, floating, showLeft),
                          key: const Key('rp-archives'),
                        ),
                        if ((!welcome || story.title != l.wlNewAdventure) &&
                            !tiny)
                          Flexible(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: math.min(edge - 22, 230.0),
                              ),
                              child: IntrinsicWidth(
                                child: TextField(
                                  key: const Key('rp-title'),
                                  controller: _titleController,
                                  focusNode: _titleFocus,
                                  onSubmitted: a.onRenameStory,
                                  style: UiText.sans(13, color: c.muted),
                                  decoration: uiBareDecoration(),
                                ),
                              ),
                            ),
                          ),
                        if (!tight &&
                            (!welcome || story.title != l.wlNewAdventure))
                          _SaveIndicator(
                            compact: true,
                            status: data.saveStatus,
                            onRetry: a.onBackupUnreadable == null
                                ? a.onRetrySave
                                : a.onReloadFromDisk,
                          ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: wide
                        ? 232
                        : tight
                        ? 42
                        : 155,
                    child: Center(child: choose),
                  ),
                  if (box.maxWidth >= 640)
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: right,
                      ),
                    )
                  else
                    right,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
