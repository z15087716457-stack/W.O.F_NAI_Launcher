part of 'text_studio_widgets.dart';

/// 底部方案 C 悬浮单层磨砂输入框（无双色分层、无内部分隔线、外缘气息宿主 + 右侧紧凑模式菜单与语义圆钮）。
class TextStudioComposerDock extends StatefulWidget {
  const TextStudioComposerDock({
    super.key,
    required this.data,
    required this.actions,
    required this.onOpenContextModal,
    this.onOpenContextWithRect,
    this.openingTools,
    this.intro,
    this.attachmentsBar,
    this.submitFiles,
    this.externalFillNotifier,
    this.showScrollToBottom = false,
    this.onScrollToBottom,
    this.onUserSubmit,
    this.stageEditing,
  });

  final TextStudioViewData data;
  final TextStudioActions actions;
  final VoidCallback onOpenContextModal;
  final Widget? openingTools, intro;
  final Widget? attachmentsBar;
  final Future<bool> Function(String text)? submitFiles;
  final ValueChanged<Rect>? onOpenContextWithRect;
  final ValueNotifier<({String text, TextComposerMode mode})?>?
  externalFillNotifier;
  final bool showScrollToBottom;
  final VoidCallback? onScrollToBottom;
  final VoidCallback? onUserSubmit;
  final ValueNotifier<bool>? stageEditing;

  @override
  State<TextStudioComposerDock> createState() => TextStudioComposerDockState();
}

class TextStudioComposerDockState extends State<TextStudioComposerDock> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  String _lastReportedText = '';
  bool _dispatched = false, _deckOpen = false;
  bool get editing => _focusNode.hasFocus;
  bool get hasDraft => _controller.text.trim().isNotEmpty;
  bool get needsReview =>
      hasDraft ||
      widget.submitFiles != null ||
      widget.data.stagedDeckActions.isNotEmpty ||
      widget.data.pendingDeckDiscards.isNotEmpty;
  void leaveEditor() => _focusNode.unfocus();
  void _editingChanged() {
    final signal = widget.stageEditing;
    if (signal == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.stageEditing == signal) {
        signal.value = _deckOpen || editing && hasDraft;
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void reviewChoice(TextAdventureSuggestion choice) {
    final old = _controller.text;
    final next = hasDraft ? '$old\n${choice.text}' : choice.text;
    if (!hasDraft) widget.actions.onSetComposerMode(choice.mode);
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _focusNode.requestFocus();
  }

  bool claimSubmit() {
    if (_dispatched ||
        _savingFiles ||
        widget.data.generating ||
        widget.data.compacting) {
      return false;
    }
    _dispatched = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _dispatched = false;
    });
    WidgetsBinding.instance.ensureVisualUpdate();
    return true;
  }

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onComposerTextChanged);
    _focusNode.addListener(_editingChanged);
    widget.externalFillNotifier?.addListener(_onExternalFill);
  }

  void _onComposerTextChanged() {
    _editingChanged();
    final current = _controller.text;
    if (current == _lastReportedText) return;
    _lastReportedText = current;
    widget.actions.onReportComposerActivity?.call(
      hasDraft: current.trim().isNotEmpty,
      typed: current.isNotEmpty,
    );
  }

  final _drafts = <String, String>{};
  @override
  void didUpdateWidget(covariant TextStudioComposerDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.stageEditing != oldWidget.stageEditing) _editingChanged();
    final oldId = oldWidget.data.activeStory?.id;
    final newId = widget.data.activeStory?.id;
    if (oldId != newId) {
      if (oldId != null && _controller.text.isNotEmpty) {
        _drafts[oldId] = _controller.text;
      }
      _controller.text = _drafts.remove(newId) ?? '';
    }
    if (oldWidget.externalFillNotifier != widget.externalFillNotifier) {
      oldWidget.externalFillNotifier?.removeListener(_onExternalFill);
      widget.externalFillNotifier?.addListener(_onExternalFill);
    }
  }

  void _onExternalFill() {
    final req = widget.externalFillNotifier?.value;
    if (req == null) return;
    widget.actions.onSetComposerMode(req.mode);
    _controller.value = TextEditingValue(
      text: req.text,
      selection: TextSelection.collapsed(offset: req.text.length),
    );
    _focusNode.requestFocus();
    widget.externalFillNotifier?.value = null;
  }

  @override
  void dispose() {
    _focusNode.removeListener(_editingChanged);
    _controller.removeListener(_onComposerTextChanged);
    widget.externalFillNotifier?.removeListener(_onExternalFill);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  bool _savingFiles = false;
  Future<void> _submit() async {
    if (_savingFiles) return;
    if (widget.data.generating) {
      widget.actions.onStopGeneration();
      return;
    }
    if (widget.stageEditing != null && !claimSubmit()) return;
    final story = widget.data.activeStory;
    final isThirdParty = story?.isThirdPartyEngine == true;
    final modes = story == null
        ? const <TextComposerMode>[]
        : TextComposerMode.forStoryMode(story.mode, isThirdParty: isThirdParty);
    final activeMode = modes.contains(widget.data.composerMode)
        ? widget.data.composerMode
        : (modes.isNotEmpty ? modes.first : widget.data.composerMode);
    final text = _controller.text;
    final submitFiles = widget.submitFiles;
    if (submitFiles != null) {
      _savingFiles = true;
      final sent = await submitFiles(text);
      _savingFiles = false;
      if (!sent || !mounted || story?.id != widget.data.activeStory?.id) return;
      if (_controller.text == text) _controller.clear();
      widget.onUserSubmit?.call();
      return;
    }
    if (isThirdParty &&
        activeMode == TextComposerMode.ooc &&
        text.trim().isEmpty) {
      return;
    }
    _controller.clear();
    widget.onUserSubmit?.call();
    widget.actions.onSubmitGenerate(text);
  }

  String _modeLabel(BuildContext context, TextComposerMode mode) {
    final l = context.l10n;
    return switch (mode) {
      TextComposerMode.doAction => l.textStudio_composerDo,
      TextComposerMode.sayAction => l.textStudio_composerSay,
      TextComposerMode.story =>
        widget.data.activeStory?.mode == TextStoryMode.adventure
            ? l.textStudio_composerStory
            : l.textStudio_composerAppend,
      TextComposerMode.ooc => l.textStudio_composerOoc,
      TextComposerMode.instruct => l.textStudio_composerInstruct,
    };
  }

  String _placeholder(BuildContext context, TextComposerMode mode) {
    final l = context.l10n;
    final isThirdParty = widget.data.activeStory?.isThirdPartyEngine == true;
    if (isThirdParty && mode == TextComposerMode.ooc) {
      return l.textStudio_placeholderOocChat;
    }
    return switch (mode) {
      TextComposerMode.doAction => l.textStudio_placeholderDo,
      TextComposerMode.sayAction => l.textStudio_placeholderSay,
      TextComposerMode.story => l.textStudio_placeholderStory,
      TextComposerMode.ooc ||
      TextComposerMode.instruct => l.textStudio_placeholderSteer,
    };
  }

  String _actionButtonLabel(BuildContext context, TextComposerMode mode) {
    final l = context.l10n;
    final isThirdParty = widget.data.activeStory?.isThirdPartyEngine == true;
    if (widget.data.generating) return l.textStudio_actionStop;
    if (isThirdParty && mode == TextComposerMode.ooc) {
      return l.textStudio_actionOocSend;
    }
    return switch (mode) {
      TextComposerMode.doAction => l.textStudio_actionAct,
      TextComposerMode.sayAction => l.textStudio_actionSay,
      _ => l.textStudio_actionContinue,
    };
  }

  String? _actionShortcutHint(bool isAdv, TextComposerMode mode) {
    if (widget.data.generating) return null;
    final isThirdParty = widget.data.activeStory?.isThirdPartyEngine == true;
    if ((isAdv && mode != TextComposerMode.story) ||
        (isThirdParty && mode == TextComposerMode.ooc)) {
      return '↵';
    }
    return 'Ctrl↵';
  }

  Widget _buildQuickSuggestions(TextStory story, TextComposerMode activeMode) {
    final l = context.l10n;
    final scopedMode = activeMode == TextComposerMode.sayAction
        ? TextComposerMode.sayAction
        : TextComposerMode.doAction;
    final suggestions = _effectiveAdventureSuggestions(story, scopedMode);
    final enableFx = widget.data.readingPrefs.enableStageFx;
    final VoidCallback? onRefresh = suggestions.any((s) => s.curated)
        ? null
        : widget.actions.onRefreshSuggestionsForMode != null
        ? () => widget.actions.onRefreshSuggestionsForMode!(scopedMode)
        : widget.actions.onRefreshSuggestions;
    return Padding(
      padding: const EdgeInsets.fromLTRB(5, 0, 4, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        spacing: 7,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 12),
            child: Tooltip(
              key: const Key('text-studio-suggestions-header'),
              message: scopedMode == TextComposerMode.sayAction
                  ? '对话建议（Tab 切换行动 / 幕后）'
                  : '${l.textStudio_quickSuggestions}（Tab 切换对话 / 幕后）',
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: _ComposerModePixelIcon(mode: scopedMode, size: 19),
              ),
            ),
          ),
          Flexible(
            child: _SuggestionStrip(
              key: ValueKey((
                story.id,
                scopedMode,
                Object.hashAll(suggestions),
              )),
              child: Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 7,
                  children: [
                    for (
                      var i = 0, animatedFxUsed = 0;
                      i < suggestions.length;
                      i++
                    )
                      () {
                        final sg = suggestions[i];
                        var allowAnim = false;
                        if (sg.hasSpecialFx && animatedFxUsed < 2) {
                          allowAnim = true;
                          animatedFxUsed++;
                        }
                        return TextNarrativeChoiceChip(
                          key: ValueKey(
                            'choice-${scopedMode.name}-$i-${sg.hashCode}',
                          ),
                          suggestion: sg,
                          enableStageFx: enableFx,
                          allowAnimatedFx: allowAnim,
                          onTap: () {
                            widget.actions.onSetComposerMode(sg.mode);
                            _controller.value = TextEditingValue(
                              text: sg.text,
                              selection: TextSelection.collapsed(
                                offset: sg.text.length,
                              ),
                            );
                            _focusNode.requestFocus();
                          },
                        );
                      }(),
                  ],
                ),
              ),
            ),
          ),
          if (onRefresh != null)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 12),
              child: _SuggestionRefreshBtn(
                loading: widget.data.refreshingSuggestions,
                tooltip: scopedMode == TextComposerMode.sayAction
                    ? '换一批对话建议'
                    : l.textStudio_refreshSuggestions,
                onTap: onRefresh,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDirectorMacrosStrip(UiColors c, TextStory story) {
    final macros = widget.data.directorMacros;
    final expander = TextStudioMacroExpander.forStory(
      story,
      persona: widget.data.activePersona,
    );
    return Padding(
      key: const Key('text-studio-director-macros-bar'),
      padding: const EdgeInsets.fromLTRB(5, 0, 4, 10),
      child: Row(
        spacing: 7,
        children: [
          const Tooltip(
            key: Key('text-studio-director-macros-header'),
            message: '幕后导演宏（Tab 切回行动 / 对话）',
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 2),
              child: _ComposerModePixelIcon(
                mode: TextComposerMode.ooc,
                size: 19,
              ),
            ),
          ),
          Expanded(
            child: _SuggestionStrip(
              maskKey: const Key('text-studio-director-macros-scroll'),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  for (final m in macros)
                    Tooltip(
                      message:
                          '${m.instruction}${m.autoSubmit ? '（点击直发）' : '（填入微调）'}',
                      child: InkWell(
                        onTap: () {
                          final text = expander.expand(m.instruction);
                          if (m.autoSubmit) {
                            widget.onUserSubmit?.call();
                            widget.actions.onSubmitGenerate(text);
                          } else {
                            _controller.value = TextEditingValue(
                              text: text,
                              selection: TextSelection.collapsed(
                                offset: text.length,
                              ),
                            );
                            _focusNode.requestFocus();
                          }
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          height: 28,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: c.evo.withValues(alpha: .10),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: c.evo.withValues(alpha: .32),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 4,
                            children: [
                              Text(
                                m.label,
                                style: UiText.sans(
                                  11.5,
                                  weight: FontWeight.w500,
                                  color: c.ink,
                                ),
                              ),
                              if (m.autoSubmit)
                                Icon(
                                  Icons.north_east_rounded,
                                  size: 11,
                                  color: c.evo,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final story = widget.data.activeStory;
    if (story == null) return const SizedBox.shrink();
    final isAdv = story.mode == TextStoryMode.adventure;
    final modes = TextComposerMode.forStoryMode(
      story.mode,
      isThirdParty: story.isThirdPartyEngine,
    );
    final activeMode = modes.contains(widget.data.composerMode)
        ? widget.data.composerMode
        : modes.first;
    final ctx = widget.data.contextAssembly;
    final tpStats = widget.data.thirdPartyContextStats;
    final totalTok = story.isThirdPartyEngine
        ? (widget.data.piContextTokens ?? tpStats?.estimatedTotalTokens ?? 0)
        : (ctx?.totalTokens ?? 0);
    final budgetTok = story.isThirdPartyEngine
        ? (widget.data.piContextWindow ??
              tpStats?.contextWindow ??
              widget.data.activeModel.contextLimit)
        : (ctx?.contextBudget ?? 28672);
    final isThirdPartyOoc =
        story.isThirdPartyEngine && activeMode == TextComposerMode.ooc;
    final enableFx =
        story.isThirdPartyEngine && widget.data.readingPrefs.enableStageFx;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final useBlur =
        !reducedMotion &&
        (story.isOfficialEngine || widget.data.readingPrefs.enableStageFx);
    final activeAuraFx = (!isThirdPartyOoc && enableFx)
        ? story.stageState.composerFx
        : TextComposerAuraFx.none;
    final auraTone = TextComposerAuraHost.resolveActiveTone(
      c,
      activeAuraFx,
      story.stageState.composerTone,
    );

    final dock = Container(
      key: const Key('text-studio-composer-dock-surface'),
      padding: const EdgeInsets.fromLTRB(22, 6, 22, 18),
      color: Colors.transparent,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: widget.data.readingPrefs.columnWidth + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.intro case final heading?) heading,
            if (widget.showScrollToBottom && widget.onScrollToBottom != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Align(
                  alignment: Alignment.center,
                  child: _ScrollToBottomPill(
                    label: l.textStudio_scrollToBottom,
                    useBlur: useBlur,
                    onTap: widget.onScrollToBottom!,
                  ),
                ),
              ),
            if (story.isThirdPartyEngine &&
                isAdv &&
                widget.stageEditing == null &&
                (widget.data.readingPrefs.showSuggestions ||
                    story.suggestions.any((s) => s.curated)) &&
                !widget.data.generating &&
                !isThirdPartyOoc &&
                story.pendingRollCheck == null)
              _buildQuickSuggestions(story, activeMode),
            if (isThirdPartyOoc &&
                !widget.data.generating &&
                widget.data.directorMacros.isNotEmpty)
              _buildDirectorMacrosStrip(c, story),
            // 居上：居中非满行的待投掷检定卡（留白透气）
            if (story.isThirdPartyEngine &&
                !isThirdPartyOoc &&
                widget.stageEditing == null &&
                story.pendingRollCheck != null)
              TextPendingRollCheckCard(
                check: story.pendingRollCheck!,
                disabled: widget.data.generating,
                onPlayRollSfx: widget.actions.onSoundscapePlaySfx == null
                    ? null
                    : (sfxId) =>
                          widget.actions.onSoundscapePlaySfx!(sfxId, vol: 0.85),
                onResolved: (res) =>
                    widget.actions.onRollCheckResolved?.call(res),
                onDismiss: () => widget.actions.onDismissRollCheck?.call(),
              ),
            // 居下贴边：30px 纤细 A2 动态事件倒计时条紧贴 Composer 上沿
            if (story.isThirdPartyEngine &&
                story.proactiveEnabled &&
                !isThirdPartyOoc &&
                story.activeDeadlineEvent != null)
              TextProactiveDeadlineStrip(
                event: story.activeDeadlineEvent!,
                onTogglePause: () => widget.actions.onToggleDeadlinePaused
                    ?.call(story.activeDeadlineEvent!.id),
                onDismiss: () => widget.actions.onDismissDeadlineEvent?.call(
                  story.activeDeadlineEvent!.id,
                ),
              ),
            TextComposerAuraHost(
              fx: activeAuraFx,
              tone: story.stageState.composerTone,
              enabled: enableFx && !isThirdPartyOoc,
              borderRadius: 18,
              child: ListenableBuilder(
                listenable: _focusNode,
                builder: (context, child) {
                  final baseRim = TextStudioGlassStyle.rim(c);
                  Color cardBorder = _focusNode.hasFocus ? c.strong : baseRim;
                  if (activeMode == TextComposerMode.sayAction) {
                    cardBorder = Color.lerp(baseRim, c.warn, 0.38)!;
                  } else if (isThirdPartyOoc) {
                    cardBorder = Color.lerp(baseRim, c.evo, 0.50)!;
                  } else if (activeMode == TextComposerMode.ooc ||
                      activeMode == TextComposerMode.instruct) {
                    cardBorder = c.accent.withValues(alpha: 0.65);
                  } else if (auraTone != null) {
                    cardBorder = Color.lerp(
                      baseRim,
                      auraTone,
                      c.dark ? 0.36 : 0.44,
                    )!;
                  }

                  final innerWithTopHl = Stack(
                    children: [
                      child!,
                      Positioned(
                        top: 0,
                        left: 10,
                        right: 10,
                        height: 1,
                        child: IgnorePointer(
                          child: ColoredBox(
                            color: TextStudioGlassStyle.topHighlight(c),
                          ),
                        ),
                      ),
                    ],
                  );

                  // T3 Code 性能铁律：仅在开启特效且非减少动态时挂载 BackdropFilter，关闭时彻底卸载。
                  final body = useBlur
                      ? BackdropFilter(
                          key: const Key('text-studio-composer-backdrop'),
                          filter: buildTextStudioGlassFilter(
                            sigma: 20,
                            saturation: 1.52,
                          ),
                          child: innerWithTopHl,
                        )
                      : innerWithTopHl;

                  return AnimatedContainer(
                    key: const Key('text-studio-composer-card'),
                    duration: const Duration(milliseconds: 160),
                    decoration: BoxDecoration(
                      color: TextStudioGlassStyle.composerFill(
                        c,
                        frosted: useBlur,
                      ),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: TextStudioGlassStyle.composerShadows(c),
                    ),
                    // 11.2: 边框置于 foregroundDecoration，避免圆角处被内层吃断 1px 边框
                    foregroundDecoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: cardBorder),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: body,
                  );
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.attachmentsBar != null) widget.attachmentsBar!,
                    if (story.isThirdPartyEngine && !isThirdPartyOoc)
                      TextComposerDeckStagedBar(
                        stagedActions: widget.data.stagedDeckActions,
                        pendingDiscards: widget.data.pendingDeckDiscards,
                        onUnstageItem: (tabId, itemId) => widget
                            .actions
                            .onUnstageDeckItem
                            ?.call(tabId, itemId),
                        onUndoDiscardItem: (tabId, itemId) => widget
                            .actions
                            .onUndoDiscardDeckItem
                            ?.call(tabId, itemId),
                      ),
                    // 上层：全宽纯无框文本框（与下排完全融为单一磨砂面，零分层、零横线）
                    Focus(
                      onKeyEvent: (_, event) {
                        if (_controller.value.composing.isValid &&
                            !_controller.value.composing.isCollapsed) {
                          return KeyEventResult.ignored;
                        }
                        if (widget.stageEditing != null &&
                            event is KeyDownEvent &&
                            event.logicalKey == LogicalKeyboardKey.escape) {
                          leaveEditor();
                          return KeyEventResult.handled;
                        }
                        if (event is! KeyDownEvent) {
                          return KeyEventResult.ignored;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.tab) {
                          widget.actions.onCycleComposerMode();
                          return KeyEventResult.handled;
                        }
                        final isEnter =
                            event.logicalKey == LogicalKeyboardKey.enter ||
                            event.logicalKey == LogicalKeyboardKey.numpadEnter;
                        if (!isEnter) return KeyEventResult.ignored;
                        final ctrl =
                            HardwareKeyboard.instance.isControlPressed ||
                            HardwareKeyboard.instance.isMetaPressed;
                        final shift = HardwareKeyboard.instance.isShiftPressed;
                        if (ctrl ||
                            (((isAdv && activeMode != TextComposerMode.story) ||
                                    isThirdPartyOoc) &&
                                !shift)) {
                          _submit();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 13, 16, 5),
                        child: TextField(
                          key: const Key('text-studio-composer-input'),
                          controller: _controller,
                          focusNode: _focusNode,
                          minLines: widget.stageEditing == null ? 2 : 1,
                          maxLines: 5,
                          style: UiText.sans(13.5, color: c.ink, height: 1.62),
                          decoration: uiBareDecoration(
                            hintText: _placeholder(context, activeMode),
                            hintStyle: UiText.sans(
                              13.5,
                              color: c.faint,
                              height: 1.62,
                            ),
                          ),
                        ),
                      ),
                    ),

                    // 下层：方案 C 右重心极简动作条（完全透明融入单层磨砂壳，无顶线）
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 10, 10),
                      child: LayoutBuilder(
                        builder: (_, tools) {
                          final compact = tools.maxWidth < 565;
                          final tiny = tools.maxWidth < 395;
                          return Row(
                            children: [
                              Expanded(
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: 4,
                                    children: [
                                      if (widget.openingTools != null)
                                        widget.openingTools!,
                                      TextStudioContextCapsule(
                                        compact: compact,
                                        assembly: ctx,
                                        thirdPartyStats: tpStats,
                                        totalTok: totalTok,
                                        budgetTok: budgetTok,
                                        compactionThreshold:
                                            story.isThirdPartyEngine &&
                                                story.params.autoCompact
                                            ? story.params.autoCompactThreshold
                                            : null,
                                        onTap: widget.onOpenContextModal,
                                        onTapWithRect:
                                            widget.onOpenContextWithRect,
                                      ),
                                      if (story.isThirdPartyEngine)
                                        TextProactiveControlButton(
                                          compact: tiny,
                                          proactiveEnabled:
                                              story.proactiveEnabled,
                                          idleFallbackEnabled:
                                              story.idleFallbackEnabled,
                                          idleFallbackSeconds:
                                              story.idleFallbackSeconds,
                                          burstCount: story.proactiveBurstCount,
                                          onUpdateSettings:
                                              ({
                                                proactiveEnabled,
                                                idleFallbackEnabled,
                                                idleFallbackSeconds,
                                              }) => widget
                                                  .actions
                                                  .onUpdateProactiveSettings
                                                  ?.call(
                                                    proactiveEnabled:
                                                        proactiveEnabled,
                                                    idleFallbackEnabled:
                                                        idleFallbackEnabled,
                                                    idleFallbackSeconds:
                                                        idleFallbackSeconds,
                                                  ),
                                        ),
                                      if (story.isThirdPartyEngine &&
                                          !isThirdPartyOoc &&
                                          story.actionDeck?.isVisible == true)
                                        TextActionDeckControlButton(
                                          onOpenChanged: (open) {
                                            _deckOpen = open;
                                            _editingChanged();
                                          },
                                          deck: story.actionDeck,
                                          stagedActions:
                                              widget.data.stagedDeckActions,
                                          pendingDiscards:
                                              widget.data.pendingDeckDiscards,
                                          onToggleStageItem: (tabId, itemId) =>
                                              widget
                                                  .actions
                                                  .onToggleStageDeckItem
                                                  ?.call(tabId, itemId),
                                          onDiscardItem: (tabId, itemId) =>
                                              widget.actions.onDiscardDeckItem
                                                  ?.call(tabId, itemId),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (widget.data.generating &&
                                  widget.data.tokensPerSecond > 0 &&
                                  !compact)
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: Text(
                                    '${widget.data.tokensPerSecond.toStringAsFixed(1)} t/s',
                                    key: const Key('text-studio-tps-label'),
                                    style: UiText.mono(11, color: c.faint),
                                  ),
                                ),
                              if (modes.length > 1) ...[
                                _ComposerModeDropdownButton(
                                  compact: compact,
                                  modes: modes,
                                  activeMode: activeMode,
                                  isThirdParty: story.isThirdPartyEngine,
                                  useBlur: useBlur,
                                  labelOf: (m) => _modeLabel(context, m),
                                  onSelect: widget.actions.onSetComposerMode,
                                ),
                                const SizedBox(width: 7),
                              ],
                              _ComposerRoundSendButton(
                                key: const Key('text-studio-generate-btn'),
                                mode: activeMode,
                                isThirdParty: story.isThirdPartyEngine,
                                generating: widget.data.generating,
                                tooltip: () {
                                  final lbl = _actionButtonLabel(
                                    context,
                                    activeMode,
                                  );
                                  final hint = _actionShortcutHint(
                                    isAdv,
                                    activeMode,
                                  );
                                  return hint != null ? '$lbl ($hint)' : lbl;
                                }(),
                                onTap: _submit,
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return widget.intro == null ? dock : SingleChildScrollView(child: dock);
  }

  List<TextAdventureSuggestion> _effectiveAdventureSuggestions(
    TextStory story,
    TextComposerMode scopedMode,
  ) {
    final choices = story.visibleChoices(widget.data.readingPrefs.showSuggestions);
    if (choices.any((s) => s.curated)) return choices;
    final matched = choices
        .where((s) => s.mode == scopedMode)
        .toList();
    if (matched.isNotEmpty) return matched;
    if (widget.intro != null && scopedMode == TextComposerMode.doAction) {
      final l = context.l10n;
      return [
        for (final pair in [
          (l.rpTicket, l.rpTicketStart),
          (l.rpInn, l.rpInnStart),
          (l.rpLetter, l.rpLetterStart),
        ])
          TextAdventureSuggestion(
            mode: scopedMode,
            label: pair.$1,
            text: pair.$2,
          ),
      ];
    }
    return _defaultAdventureSuggestions(
      story,
    ).where((s) => s.mode == scopedMode).toList();
  }

  List<TextAdventureSuggestion> _defaultAdventureSuggestions(TextStory story) {
    final hasCjk = RegExp(
      r'[\u4E00-\u9FFF]',
    ).hasMatch('${story.title}${story.excerpt}');
    if (hasCjk) {
      return const [
        TextAdventureSuggestion(
          mode: TextComposerMode.doAction,
          label: '仔细观察四周',
          text: '放慢呼吸环顾四周，借着光线仔细辨认环境中的细节、声响来源与异常痕迹',
        ),
        TextAdventureSuggestion(
          mode: TextComposerMode.doAction,
          label: '清点物品前行',
          text: '低头检查一遍随身物品与状态，确认无误后保持戒备向前试探',
        ),
        TextAdventureSuggestion(
          mode: TextComposerMode.doAction,
          label: '放轻脚步靠近',
          text: '压低呼吸放轻脚步，借着掩体缓缓靠近那处引人注意的动静',
        ),
        TextAdventureSuggestion(
          mode: TextComposerMode.sayAction,
          label: '出声试探',
          text: '有人在附近吗？别躲在暗处了，出来谈谈。',
        ),
        TextAdventureSuggestion(
          mode: TextComposerMode.sayAction,
          label: '轻声询问状况',
          text: '打扰一下，能告诉我这里刚才发生了什么吗？',
        ),
        TextAdventureSuggestion(
          mode: TextComposerMode.sayAction,
          label: '表明来意沟通',
          text: '我没有恶意，只是想弄清楚眼前的状况，我们可以先聊聊。',
        ),
      ];
    }
    return const [
      TextAdventureSuggestion(
        mode: TextComposerMode.doAction,
        label: 'Inspect surroundings',
        text:
            'Pause to scan the area closely, checking shadows, tracks, and any unusual details nearby',
      ),
      TextAdventureSuggestion(
        mode: TextComposerMode.doAction,
        label: 'Check gear & advance',
        text:
            'Check your carried gear to make sure everything is ready, then edge cautiously forward',
      ),
      TextAdventureSuggestion(
        mode: TextComposerMode.doAction,
        label: 'Move closer quietly',
        text:
            'Steady your breathing and step lightly toward the point of interest while staying alert',
      ),
      TextAdventureSuggestion(
        mode: TextComposerMode.sayAction,
        label: 'Call out cautiously',
        text: 'Is anyone out there? Step into the light and show yourself.',
      ),
      TextAdventureSuggestion(
        mode: TextComposerMode.sayAction,
        label: 'Ask what happened',
        text: 'Excuse me—could you tell me what just happened here?',
      ),
      TextAdventureSuggestion(
        mode: TextComposerMode.sayAction,
        label: 'State your intent',
        text:
            'I mean no harm. I just want to understand the situation before doing anything else.',
      ),
    ];
  }
}

/// B10-5：底栏模式动态像素微矩阵图标（19px · 7×7 粗颗粒）。
/// 自动遵守系统减少动态效果、TickerMode 与桌面窗口可见性；静止态冻结在干净的均衡帧。
class _ComposerModePixelIcon extends StatefulWidget {
  const _ComposerModePixelIcon({required this.mode, this.size = 19});

  final TextComposerMode mode;
  final double size;

  @override
  State<_ComposerModePixelIcon> createState() => _ComposerModePixelIconState();
}

class _ComposerModePixelIconState extends State<_ComposerModePixelIcon>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;
  ValueListenable<bool>? _visibility;
  var _still = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visibility = AppVisibilityScope.maybeOf(context);
    if (_visibility != visibility) {
      _visibility?.removeListener(_onVisibilityChanged);
      _visibility = visibility;
      visibility?.addListener(_onVisibilityChanged);
    }
    _syncAnimation();
  }

  void _onVisibilityChanged() {
    if (!mounted) return;
    _syncAnimation();
  }

  void _syncAnimation() {
    final still =
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled ||
        _visibility?.value == false;
    _still = still;
    if (still) {
      _ctrl?.stop();
    } else {
      _ctrl ??= AnimationController(
        vsync: this,
        duration: const Duration(seconds: 60),
      );
      if (!_ctrl!.isAnimating) {
        _ctrl!.repeat();
      }
    }
  }

  @override
  void dispose() {
    _visibility?.removeListener(_onVisibilityChanged);
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final ctrl = _ctrl;
    final Color tint = switch (widget.mode) {
      TextComposerMode.sayAction =>
        c.dark ? const Color(0xFFE5B352) : const Color(0xFFB57810),
      TextComposerMode.ooc => c.evo,
      _ => c.ink,
    };

    Widget paintAt(double seconds) => CustomPaint(
      key: Key('text-studio-mode-pixel-icon-${widget.mode.name}'),
      size: Size.square(widget.size),
      painter: _ComposerModePixelPainter(
        mode: widget.mode,
        color: tint,
        seconds: seconds,
      ),
    );

    if (_still || ctrl == null) {
      return paintAt(0.52);
    }
    return AnimatedBuilder(
      animation: ctrl,
      builder: (_, _) => paintAt(ctrl.value * 60.0),
    );
  }
}

class _ComposerModePixelPainter extends CustomPainter {
  const _ComposerModePixelPainter({
    required this.mode,
    required this.color,
    required this.seconds,
  });

  final TextComposerMode mode;
  final Color color;
  final double seconds;

  @override
  void paint(Canvas canvas, Size size) {
    const n = 7;
    const pad = 0.5;
    final cell = (size.width - pad * 2) / n;
    final gap = math.max(0.5, cell * 0.14);
    final sq = math.max(1.0, cell - gap);
    final paint = Paint()..style = PaintingStyle.fill;

    void dot(int row, int col, double alpha) {
      if (alpha <= 0.01) return;
      paint.color = color.withValues(alpha: alpha.clamp(0.0, 1.0));
      final x = pad + col * cell + gap / 2;
      final y = pad + row * cell + gap / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, sq, sq),
          const Radius.circular(0.45),
        ),
        paint,
      );
    }

    switch (mode) {
      case TextComposerMode.sayAction:
        for (var r = 0; r < n; r++) {
          for (var col = 0; col < n; col++) {
            final isBorder =
                ((r == 0 || r == 4) && col >= 1 && col <= 5) ||
                ((r >= 1 && r <= 3) && (col == 0 || col == 6)) ||
                (r == 5 && col == 1) ||
                (r == 6 && col == 0);
            if (isBorder) {
              dot(r, col, 0.58);
            } else if (r == 2 && (col == 2 || col == 3 || col == 4)) {
              final idx = col - 2;
              final a =
                  0.25 +
                  0.75 * (0.5 + 0.5 * math.sin(seconds * 3.8 - idx * 0.9));
              dot(r, col, a);
            }
          }
        }
      case TextComposerMode.ooc:
        for (var r = 0; r < n; r++) {
          for (var col = 0; col < n; col++) {
            final dr = (r - 3).abs();
            final dc = (col - 3).abs();
            if (dr + dc <= 1) {
              dot(r, col, 0.80 + 0.20 * (0.5 + 0.5 * math.sin(seconds * 2.6)));
            } else if ((dr == 0 && dc == 2) || (dc == 0 && dr == 2)) {
              dot(
                r,
                col,
                0.50 + 0.46 * (0.5 + 0.5 * math.sin(seconds * 2.6 - 0.9)),
              );
            } else if ((dr == 0 && dc == 3) || (dc == 0 && dr == 3)) {
              dot(
                r,
                col,
                0.24 + 0.70 * (0.5 + 0.5 * math.sin(seconds * 2.6 - 1.8)),
              );
            } else if (dr == 2 && dc == 2) {
              dot(
                r,
                col,
                0.14 + 0.36 * (0.5 + 0.5 * math.sin(seconds * 2.6 - 2.3)),
              );
            }
          }
        }
      default:
        for (var r = 0; r < n; r++) {
          for (var col = 0; col < n; col++) {
            final isLeft =
                (r == 3 && col == 2) ||
                ((r == 2 || r == 4) && col == 1) ||
                ((r == 1 || r == 5) && col == 0);
            final isRight =
                (r == 3 && col == 6) ||
                ((r == 2 || r == 4) && col == 5) ||
                ((r == 1 || r == 5) && col == 4);
            if (isLeft) {
              dot(r, col, 0.32 + 0.68 * (0.5 + 0.5 * math.sin(seconds * 3.0)));
            } else if (isRight) {
              dot(
                r,
                col,
                0.32 + 0.68 * (0.5 + 0.5 * math.sin(seconds * 3.0 - 1.15)),
              );
            }
          }
        }
    }
  }

  @override
  bool shouldRepaint(covariant _ComposerModePixelPainter oldDelegate) =>
      oldDelegate.mode != mode ||
      oldDelegate.color != color ||
      oldDelegate.seconds != seconds;
}

class _SuggestionStrip extends StatefulWidget {
  const _SuggestionStrip({
    super.key,
    required this.child,
    this.maskKey = const Key('text-studio-suggestions-scroll'),
  });

  final Widget child;
  final Key? maskKey;

  @override
  State<_SuggestionStrip> createState() => _SuggestionStripState();
}

class _SuggestionStripState extends State<_SuggestionStrip> {
  final _scroll = ScrollController(keepScrollOffset: false);
  var _edges = (before: false, after: false);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _updateEdges(_scroll.position));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _updateEdges(ScrollMetrics metrics) {
    final edges = (
      before: metrics.extentBefore > 0.5,
      after: metrics.extentAfter > 0.5,
    );
    if (edges != _edges) setState(() => _edges = edges);
  }

  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        event.kind != PointerDeviceKind.mouse ||
        event.scrollDelta.dx != 0 ||
        event.scrollDelta.dy == 0) {
      return;
    }
    final position = _scroll.position;
    final delta = event.scrollDelta.dy;
    if (delta < 0 ? position.extentBefore <= 0 : position.extentAfter <= 0) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (_) => position.pointerScroll(delta),
    );
  }

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    return Listener(
      onPointerSignal: _onWheel,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) {
          _updateEdges(notification.metrics);
          return false;
        },
        child: ShaderMask(
          key: widget.maskKey,
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) {
            final fade = (14 / bounds.width).clamp(0.0, 0.5);
            return LinearGradient(
              begin: AlignmentDirectional.centerStart,
              end: AlignmentDirectional.centerEnd,
              colors: [
                _edges.before ? Colors.transparent : Colors.black,
                Colors.black,
                Colors.black,
                _edges.after ? Colors.transparent : Colors.black,
              ],
              stops: [0, fade, 1 - fade, 1],
            ).createShader(bounds, textDirection: direction);
          },
          child: SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _SuggestionRefreshBtn extends StatefulWidget {
  const _SuggestionRefreshBtn({
    required this.loading,
    required this.tooltip,
    required this.onTap,
  });

  final bool loading;
  final String tooltip;
  final VoidCallback onTap;

  @override
  State<_SuggestionRefreshBtn> createState() => _SuggestionRefreshBtnState();
}

class _SuggestionRefreshBtnState extends State<_SuggestionRefreshBtn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin;
  var _hover = false;

  @override
  void initState() {
    super.initState();
    _spin = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
    if (widget.loading) _spin.repeat();
  }

  @override
  void didUpdateWidget(covariant _SuggestionRefreshBtn oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.loading && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!widget.loading && _spin.isAnimating) {
      _spin
        ..stop()
        ..reset();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: widget.loading
            ? SystemMouseCursors.basic
            : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          key: const Key('text-studio-refresh-suggestions'),
          behavior: HitTestBehavior.opaque,
          onTap: widget.loading ? null : widget.onTap,
          child: Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hover ? c.hover : Colors.transparent,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: _hover ? c.border : Colors.transparent),
            ),
            child: RotationTransition(
              turns: _spin,
              child: Icon(
                Icons.refresh_rounded,
                size: 13.5,
                color: widget.loading || _hover ? c.ink : c.faint,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 悬浮在输入框正上方的磨砂「↓ 滚动到底部」胶囊（仅在向上翻阅距底超过阈值时显示）。
class _ScrollToBottomPill extends StatefulWidget {
  const _ScrollToBottomPill({
    required this.label,
    required this.useBlur,
    required this.onTap,
  });

  final String label;
  final bool useBlur;
  final VoidCallback onTap;

  @override
  State<_ScrollToBottomPill> createState() => _ScrollToBottomPillState();
}

class _ScrollToBottomPillState extends State<_ScrollToBottomPill> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final content = Container(
      height: 27,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: TextStudioGlassStyle.pillFill(c, frosted: widget.useBlur),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: _hover ? c.strong : TextStudioGlassStyle.rim(c),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          Icon(Icons.keyboard_arrow_down_rounded, size: 14, color: c.ink),
          Text(
            widget.label,
            style: UiText.sans(11.5, weight: FontWeight.w500, color: c.ink),
          ),
        ],
      ),
    );

    final shell = ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: widget.useBlur
          ? BackdropFilter(
              filter: buildTextStudioGlassFilter(sigma: 18, saturation: 1.48),
              child: content,
            )
          : content,
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: const Key('text-studio-scroll-to-bottom-btn'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedSlide(
          duration: const Duration(milliseconds: 120),
          offset: _hover ? const Offset(0, -0.04) : Offset.zero,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              boxShadow: TextStudioGlassStyle.pillShadows(c),
            ),
            child: shell,
          ),
        ),
      ),
    );
  }
}

/// 方案 C 右侧紧凑模式下拉触发器与悬浮磨砂菜单（兼容第三方 3 模式与官方 NAI 模式；Tab 键仍瞬间轮切）。
class _ComposerModeDropdownButton extends StatefulWidget {
  const _ComposerModeDropdownButton({
    required this.compact,
    required this.modes,
    required this.activeMode,
    required this.isThirdParty,
    required this.useBlur,
    required this.labelOf,
    required this.onSelect,
  });

  final bool compact;
  final List<TextComposerMode> modes;
  final TextComposerMode activeMode;
  final bool isThirdParty;
  final bool useBlur;
  final String Function(TextComposerMode mode) labelOf;
  final ValueChanged<TextComposerMode> onSelect;

  @override
  State<_ComposerModeDropdownButton> createState() =>
      _ComposerModeDropdownButtonState();
}

class _ComposerModeDropdownButtonState
    extends State<_ComposerModeDropdownButton> {
  final _anchorKey = GlobalKey();
  OverlayEntry? _overlay;
  var _hover = false;

  bool get _open => _overlay != null;

  @override
  void dispose() {
    _closeOverlay(notify: false);
    super.dispose();
  }

  void _closeOverlay({bool notify = true}) {
    _overlay?.remove();
    _overlay = null;
    if (notify && mounted) setState(() {});
  }

  void _toggleOverlay() {
    if (_open) {
      _closeOverlay();
      return;
    }
    final box = _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final overlay = Overlay.of(context);
    final pos = box.localToGlobal(Offset.zero);
    final screen = MediaQuery.sizeOf(context);
    const popW = 216.0;
    final left = (pos.dx + box.size.width - popW)
        .clamp(12.0, math.max(12.0, screen.width - popW - 12.0))
        .toDouble();
    final bottom = (screen.height - pos.dy + 8.0)
        .clamp(12.0, math.max(12.0, screen.height - 96.0))
        .toDouble();

    _overlay = OverlayEntry(
      builder: (overlayCtx) {
        final c = overlayCtx.ui;
        final l = overlayCtx.l10n;
        final panelContent = Container(
          width: popW,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: TextStudioGlassStyle.pillFill(c, frosted: widget.useBlur),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: TextStudioGlassStyle.rim(c)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final m in widget.modes)
                _ModePopoverItem(
                  key: Key('text-studio-mode-opt-${m.name}'),
                  mode: m,
                  iconColor: _colorForMode(
                    c,
                    m,
                    isThirdParty: widget.isThirdParty,
                  ),
                  label: widget.labelOf(m),
                  subtitle: _descForMode(l, m),
                  selected: m == widget.activeMode,
                  onTap: () {
                    _closeOverlay();
                    widget.onSelect(m);
                  },
                ),
            ],
          ),
        );

        final clippedPanel = ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: widget.useBlur
              ? BackdropFilter(
                  filter: buildTextStudioGlassFilter(
                    sigma: 22,
                    saturation: 1.56,
                  ),
                  child: panelContent,
                )
              : panelContent,
        );

        return FocusScope(
          autofocus: true,
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): _closeOverlay,
            },
            child: Focus(
              autofocus: true,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: _closeOverlay,
                    ),
                  ),
                  Positioned(
                    left: left,
                    bottom: bottom,
                    child: Material(
                      type: MaterialType.transparency,
                      child: DecoratedBox(
                        key: const Key('text-studio-composer-mode-popover'),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: TextStudioGlassStyle.composerShadows(c),
                        ),
                        child: clippedPanel,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_overlay!);
    setState(() {});
  }

  static Color _colorForMode(
    UiColors c,
    TextComposerMode mode, {
    required bool isThirdParty,
  }) => switch (mode) {
    TextComposerMode.sayAction => c.warn,
    TextComposerMode.ooc => isThirdParty ? c.evo : c.accent,
    TextComposerMode.instruct => c.accent,
    TextComposerMode.doAction || TextComposerMode.story => c.ink,
  };

  static String _descForMode(AppLocalizations l, TextComposerMode mode) =>
      switch (mode) {
        TextComposerMode.doAction => l.textStudio_modeDescDo,
        TextComposerMode.sayAction => l.textStudio_modeDescSay,
        TextComposerMode.ooc => l.textStudio_modeDescOoc,
        TextComposerMode.story => l.textStudio_modeDescStory,
        TextComposerMode.instruct => l.textStudio_modeDescInstruct,
      };

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final tint = _colorForMode(
      c,
      widget.activeMode,
      isThirdParty: widget.isThirdParty,
    );
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: const Key('text-studio-composer-mode-trigger'),
        behavior: HitTestBehavior.opaque,
        onTap: _toggleOverlay,
        child: Container(
          key: _anchorKey,
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: (_hover || _open)
                ? TextStudioGlassStyle.segHoverFill(c)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: (_hover || _open)
                  ? TextStudioGlassStyle.rim(c)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              _ComposerModeMenuIcon(
                mode: widget.activeMode,
                color: tint,
                size: 14,
              ),
              Text(
                widget.labelOf(widget.activeMode),
                style: UiText.sans(12, weight: FontWeight.w500, color: tint),
              ),
              if (!widget.compact)
                Text('Tab', style: UiText.mono(10, color: c.faint)),
              if (!widget.compact)
                Icon(
                  _open
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 14,
                  color: c.faint,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 方案 C 模式触发器与浮层菜单专属微矩阵图标（直接承接上方 `_ComposerModePixelIcon` 的 7×7 意象：
/// 行动双折角 `»` · 对话三点气泡 · 幕后四芒星火花 · 续写书页行 · 指令 `>_`，经小尺寸静态精修，零 Ticker）。
class _ComposerModeMenuIcon extends StatelessWidget {
  const _ComposerModeMenuIcon({
    required this.mode,
    required this.color,
    this.size = 15,
  });

  final TextComposerMode mode;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: _ComposerModeMenuIconPainter(mode: mode, color: color),
    ),
  );
}

class _ComposerModeMenuIconPainter extends CustomPainter {
  const _ComposerModeMenuIconPainter({required this.mode, required this.color});

  final TextComposerMode mode;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const n = 7;
    const pad = 0.5;
    final cell = (size.width - pad * 2) / n;
    final gap = math.max(0.32, cell * 0.14);
    final sq = math.max(1.0, cell - gap);
    final paint = Paint()..style = PaintingStyle.fill;

    void dot(int row, int col, double alpha, {double dxCells = 0}) {
      if (alpha <= 0.01) return;
      paint.color = color.withValues(alpha: alpha.clamp(0.0, 1.0));
      final x = pad + (col + dxCells) * cell + gap / 2;
      final y = pad + row * cell + gap / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, sq, sq),
          const Radius.circular(0.42),
        ),
        paint,
      );
    }

    switch (mode) {
      case TextComposerMode.sayAction:
        // 承接动态对白气泡：加深轮廓便于 14–16px 亮/暗清晰识别 + 三点渐隐涟漪
        for (var r = 0; r < n; r++) {
          for (var col = 0; col < n; col++) {
            final isBorder =
                ((r == 0 || r == 4) && col >= 1 && col <= 5) ||
                ((r >= 1 && r <= 3) && (col == 0 || col == 6)) ||
                (r == 5 && col == 1) ||
                (r == 6 && col == 0);
            if (isBorder) {
              dot(r, col, 0.86);
            }
          }
        }
        dot(2, 2, 1.0);
        dot(2, 3, 0.72);
        dot(2, 4, 0.44);
      case TextComposerMode.ooc:
        // 承接动态幕后四芒星火花：中心高亮 + 四向射线柔和衰减 + 微弱斜角星屑
        for (var r = 0; r < n; r++) {
          for (var col = 0; col < n; col++) {
            final dr = (r - 3).abs();
            final dc = (col - 3).abs();
            if (dr == 0 && dc == 0) {
              dot(r, col, 1.0);
            } else if (dr + dc == 1) {
              dot(r, col, 0.86);
            } else if ((dr == 0 && dc == 2) || (dc == 0 && dr == 2)) {
              dot(r, col, 0.58);
            } else if ((dr == 0 && dc == 3) || (dc == 0 && dr == 3)) {
              dot(r, col, 0.28);
            } else if (dr == 1 && dc == 1) {
              dot(r, col, 0.24);
            }
          }
        }
      case TextComposerMode.story:
        // 书页续写行 + 末行笔尖光标
        for (var col = 0; col <= 5; col++) {
          dot(1, col, 0.88);
        }
        for (var col = 0; col <= 6; col++) {
          dot(3, col, 0.76);
        }
        for (var col = 0; col <= 3; col++) {
          dot(5, col, 0.76);
        }
        dot(5, 5, 1.0);
      case TextComposerMode.instruct:
        // 指令终端 `>_`
        dot(1, 0, 0.96);
        dot(2, 1, 0.96);
        dot(3, 2, 0.96);
        dot(4, 1, 0.96);
        dot(5, 0, 0.96);
        dot(5, 3, 0.64);
        dot(5, 4, 0.64);
        dot(5, 5, 0.64);
      case TextComposerMode.doAction:
        // 承接动态双折角 `»`：紧凑排布并水平居中，前锋折角高亮、尾随折角微淡营造前进势能
        const trailPts = [(1, 0), (2, 1), (3, 2), (4, 1), (5, 0)];
        const leadPts = [(1, 3), (2, 4), (3, 5), (4, 4), (5, 3)];
        for (final (r, col) in trailPts) {
          dot(r, col, 0.48, dxCells: 0.5);
        }
        for (final (r, col) in leadPts) {
          dot(r, col, 0.98, dxCells: 0.5);
        }
    }
  }

  @override
  bool shouldRepaint(covariant _ComposerModeMenuIconPainter oldDelegate) =>
      oldDelegate.mode != mode || oldDelegate.color != color;
}

class _ModePopoverItem extends StatefulWidget {
  const _ModePopoverItem({
    super.key,
    required this.mode,
    required this.iconColor,
    required this.label,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final TextComposerMode mode;
  final Color iconColor;
  final String label;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ModePopoverItem> createState() => _ModePopoverItemState();
}

class _ModePopoverItemState extends State<_ModePopoverItem> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final bg = widget.selected
        ? (c.dark
              ? TextStudioGlassStyle.segActiveFill(c)
              : const Color(0x100F172A))
        : (_hover ? TextStudioGlassStyle.segHoverFill(c) : Colors.transparent);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: 9,
            children: [
              _ComposerModeMenuIcon(
                mode: widget.mode,
                color: widget.iconColor,
                size: 15.5,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.label,
                      style: UiText.sans(
                        12,
                        weight: widget.selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: c.ink,
                      ),
                    ),
                    Text(
                      widget.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(10.5, color: c.faint),
                    ),
                  ],
                ),
              ),
              if (widget.selected)
                Icon(Icons.check_rounded, size: 13.5, color: c.accent),
            ],
          ),
        ),
      ),
    );
  }
}

/// 方案 C 32×32 语义圆形发送 / 停止按钮（按模式自动切换单色 / 暖金 / 导演紫 / 停止红）。
class _ComposerRoundSendButton extends StatefulWidget {
  const _ComposerRoundSendButton({
    super.key,
    required this.mode,
    required this.isThirdParty,
    required this.generating,
    required this.tooltip,
    required this.onTap,
  });

  final TextComposerMode mode;
  final bool isThirdParty;
  final bool generating;
  final String tooltip;
  final VoidCallback onTap;

  @override
  State<_ComposerRoundSendButton> createState() =>
      _ComposerRoundSendButtonState();
}

class _ComposerRoundSendButtonState extends State<_ComposerRoundSendButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final Color bg;
    final Color fg;
    Border? border;
    List<BoxShadow>? shadows;

    if (widget.generating) {
      bg = Color.alphaBlend(
        c.error.withValues(alpha: c.dark ? 0.18 : 0.12),
        c.control,
      );
      fg = c.error;
      border = Border.all(color: c.error.withValues(alpha: 0.44));
    } else {
      shadows = const [
        BoxShadow(
          color: Color(0x38000000),
          blurRadius: 10,
          offset: Offset(0, 2),
        ),
      ];
      switch (widget.mode) {
        case TextComposerMode.sayAction:
          bg = c.dark ? const Color(0xEBF1A10D) : const Color(0xFFC47600);
          fg = c.dark ? const Color(0xFF171204) : Colors.white;
        case TextComposerMode.ooc when widget.isThirdParty:
          bg = c.dark ? const Color(0xEB9E8CFC) : const Color(0xFF6E56CF);
          fg = c.dark ? const Color(0xFF130E24) : Colors.white;
        case TextComposerMode.ooc:
        case TextComposerMode.instruct:
          bg = c.accent;
          fg = Colors.white;
        case TextComposerMode.doAction:
        case TextComposerMode.story:
          bg = c.dark ? const Color(0xFFEDEDED) : const Color(0xFF171717);
          fg = c.dark ? const Color(0xFF111111) : Colors.white;
      }
    }

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedScale(
            duration: const Duration(milliseconds: 120),
            scale: _hover ? 1.05 : 1.0,
            child: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: bg,
                shape: BoxShape.circle,
                border: border,
                boxShadow: shadows,
              ),
              child: Icon(
                widget.generating
                    ? Icons.stop_rounded
                    : Icons.arrow_upward_rounded,
                size: widget.generating ? 15.5 : 17,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
