part of 'text_studio_widgets.dart';

/// 正文段落节点：支持来源着色、冒险 Do/Say 引用行、世界书关键词高亮、原地编辑、分支切换与场景插图。
class TextStudioStoryBlockCard extends StatefulWidget {
  const TextStudioStoryBlockCard({
    super.key,
    required this.block,
    required this.isAdventure,
    this.isThirdPartyEngine = true,
    required this.isLast,
    required this.isStreamingThis,
    required this.prefs,
    required this.activeLorebooks,
    this.storyId,
    this.regexRules = const [],
    this.liveThinkingText = '',
    this.liveThinkingCompleted = false,
    this.liveToolSteps = const [],
    this.activePersona,
    required this.onCycleBranch,
    required this.onEditBlock,
    this.onEditAndResendBlock,
    this.onRetryThis,
    required this.onRewindHere,
    this.onForkHere,
    this.onWorldline,
    required this.onAttachImage,
    required this.onToggleIllusCollapsed,
    required this.onRemoveIllus,
    required this.onSendToImage,
    required this.onTapLoreKeyword,
    this.onStageAudioCue,
    this.hasVisualAssets = false,
    this.onStageVisualCue,
    this.onInspectVisualOp,
    this.onBeginReplay,
    this.takeOpeningReplay,
    this.recommended = false,
  });

  final TextStoryBlock block;
  final bool isAdventure;
  final bool recommended;
  final bool isThirdPartyEngine;
  final bool isLast;
  final bool isStreamingThis;
  final TextReadingPrefs prefs;
  final List<TextLorebookEntry> activeLorebooks;
  final String? storyId;
  final List<TextRegexRule> regexRules;
  final String liveThinkingText;
  final bool liveThinkingCompleted;
  final List<TextStoryToolStep> liveToolSteps;
  final TextPersona? activePersona;
  final ValueChanged<int> onCycleBranch;
  final ValueChanged<String> onEditBlock;
  final ValueChanged<String>? onEditAndResendBlock;
  final VoidCallback? onRetryThis;
  final VoidCallback onRewindHere;
  final VoidCallback? onForkHere;
  final VoidCallback? onWorldline;
  final VoidCallback onAttachImage;
  final VoidCallback onToggleIllusCollapsed;
  final VoidCallback onRemoveIllus;
  final VoidCallback onSendToImage;
  final ValueChanged<TextLorebookEntry> onTapLoreKeyword;
  final void Function(TextStageAudioOp op, {required bool isReplay})?
  onStageAudioCue;
  final bool hasVisualAssets;
  final void Function(TextStageVisualOp op, {required bool isReplay})?
  onStageVisualCue;
  final ValueChanged<int>? onInspectVisualOp;
  final VoidCallback? onBeginReplay;
  final bool Function(String)? takeOpeningReplay;

  @override
  State<TextStudioStoryBlockCard> createState() =>
      _TextStudioStoryBlockCardState();
}

class _TextStudioStoryBlockCardState extends State<TextStudioStoryBlockCard> {
  var _hover = false;
  var _editing = false;
  var _replayToken = 0;
  var _skipReplayToken = 0;
  var _replaying = false;
  late TextEditingController _editController;

  @override
  void initState() {
    super.initState();
    _editController = TextEditingController(text: widget.block.activeText);
    _scheduleOpening();
  }

  void _scheduleOpening() {
    if (widget.takeOpeningReplay == null) return;
    final id = widget.block.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          widget.block.id != id ||
          widget.takeOpeningReplay?.call(id) != true) {
        return;
      }
      if (widget.prefs.enableStageFx &&
          !MediaQuery.disableAnimationsOf(context) &&
          !_replaying) {
        _toggleReplay();
      }
    });
  }

  @override
  void didUpdateWidget(covariant TextStudioStoryBlockCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_editing && oldWidget.block.activeText != widget.block.activeText) {
      _editController.text = widget.block.activeText;
    }
    if (oldWidget.block.id != widget.block.id ||
        oldWidget.block.branchIndex != widget.block.branchIndex) {
      _replaying = false;
      _scheduleOpening();
    }
  }

  void _toggleReplay() {
    if (widget.isStreamingThis) return;
    if (_replaying) {
      setState(() {
        _skipReplayToken++;
        _replaying = false;
      });
    } else {
      widget.onBeginReplay?.call();
      setState(() {
        _replayToken++;
        _replaying = true;
      });
    }
  }

  @override
  void dispose() {
    _editController.dispose();
    super.dispose();
  }

  void _startEdit() {
    if (widget.isStreamingThis) return;
    _editController.text = widget.block.activeText;
    setState(() => _editing = true);
  }

  void _saveEdit() {
    final text = _editController.text.trim();
    if (text.isNotEmpty) {
      widget.onEditBlock(text);
    }
    setState(() => _editing = false);
  }

  void _editAndResend() {
    final text = _editController.text.trim();
    if (text.isNotEmpty) {
      final resend = widget.onEditAndResendBlock;
      if (resend != null && widget.block.source.isUserMessage) {
        resend(text);
      } else {
        widget.onEditBlock(text);
      }
    }
    setState(() => _editing = false);
  }

  TextStyle _proseStyle(
    UiColors c, {
    FontWeight? weight,
    bool forceSans = false,
  }) {
    final base = UiText.sans(
      forceSans
          ? (widget.prefs.fontSize - 1.0).clamp(12.5, 16.0)
          : widget.prefs.fontSize,
      weight: weight ?? FontWeight.w400,
      color: c.ink,
      height: forceSans ? 1.68 : 1.88,
    );
    if (forceSans || !widget.prefs.serifFont) return base;
    return base.copyWith(
      fontFamily: 'Georgia',
      fontFamilyFallback: const [
        'Source Han Serif SC',
        'Noto Serif SC',
        'SimSun',
        'HarmonyOS Sans SC',
      ],
    );
  }

  // Only prose participates in double-click editing. Otherwise every button
  // in the row waits out the double-click interval before it can respond.
  Widget _buildRichProse(
    UiColors c,
    String rawText, {
    bool isOoc = false,
    bool shrinkWrapWidth = false,
  }) => GestureDetector(
    onDoubleTap: _startEdit,
    child: _proseContent(
      c,
      rawText,
      isOoc: isOoc,
      shrinkWrapWidth: shrinkWrapWidth,
    ),
  );

  Widget _proseContent(
    UiColors c,
    String rawText, {
    bool isOoc = false,
    bool shrinkWrapWidth = false,
  }) {
    final text = rawText.replaceFirst(RegExp(r'^[\r\n]+'), '');
    final style = _proseStyle(
      c,
      forceSans: isOoc,
      weight:
          widget.block.source == TextBlockSource.doAction ||
              widget.block.source == TextBlockSource.sayAction
          ? FontWeight.w500
          : FontWeight.w400,
    );
    final caret = widget.isStreamingThis
        ? _StreamingCaret(
            key: const Key('text-studio-streaming-caret'),
            color: isOoc ? c.evo : c.accent,
            fontSize: style.fontSize ?? 15,
            blinking: text.isEmpty,
            leadingGap: text.isNotEmpty ? 2.0 : 0.0,
          )
        : null;

    if (isOoc) {
      return TextStudioMarkdown(
        data: text,
        fontSize: style.fontSize ?? 14.0,
        lineHeight: style.height ?? 1.68,
        textColor: c.ink,
        selectable: !widget.isStreamingThis,
        shrinkWrapWidth: shrinkWrapWidth,
        trailingCaret: caret,
      );
    }

    final isPlayerAction =
        widget.block.source == TextBlockSource.doAction ||
        widget.block.source == TextBlockSource.sayAction;
    if (widget.isThirdPartyEngine && !isPlayerAction) {
      return TextStudioStageProseView(
        rawText: text,
        baseStyle: style,
        isStreaming: widget.isStreamingThis,
        revealSpeed: widget.prefs.textRevealSpeed,
        enableStageFx: widget.prefs.enableStageFx,
        replayToken: _replayToken,
        skipReplayToken: _skipReplayToken,
        onReplayActiveChanged: (active) {
          if (mounted && _replaying != active) {
            setState(() => _replaying = active);
          }
        },
        onStageAudioCue: widget.onStageAudioCue,
        hasVisualAssets: widget.hasVisualAssets,
        onStageVisualCue: widget.onStageVisualCue,
        onInspectVisualOp: widget.onInspectVisualOp,
        activeLorebooks: widget.activeLorebooks,
        onTapLoreKeyword: widget.onTapLoreKeyword,
        trailingCaret: caret,
      );
    }

    // #4 画布净化：玩家行动/对话不再高亮世界书绿框，保持干净书页阅读感。
    if (caret == null) {
      if (shrinkWrapWidth) {
        return SelectionArea(child: Text(text, style: style));
      }
      return SelectableText(text, style: style);
    }
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          if (text.isNotEmpty) TextSpan(text: text),
          WidgetSpan(alignment: PlaceholderAlignment.middle, child: caret),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final blk = widget.block;
    final isDo = blk.source == TextBlockSource.doAction;
    final isSay = blk.source == TextBlockSource.sayAction;
    final isOocUser = blk.source == TextBlockSource.oocUser;
    final isOocAi = blk.source == TextBlockSource.oocAi;
    final isOoc = blk.source.isOoc;

    // #5 语义竖线收窄：
    // - 玩家侧（行动/对话/幕后）保留右侧竖线；
    // - 剧情侧仅特殊块（幕后 AI 紫线 + 主动事件主题色线）保留左侧竖线，
    //   常规正文/开场白/修订/小说续写去左线并与大标题左缘严丝合缝对齐。
    final isRightUserBlock = isDo || isSay || isOocUser;
    final hasProactiveMeta = widget.isThirdPartyEngine && blk.proactive != null;
    final hasLeftSpecialBar = isOocAi || hasProactiveMeta;
    Color barColor = Colors.transparent;
    if (isOocUser) {
      barColor = c.evo.withValues(alpha: _hover ? .92 : .72);
    } else if (isOocAi) {
      barColor = c.evo.withValues(alpha: _hover ? .68 : .44);
    } else if (isDo) {
      barColor = c.ink.withValues(alpha: _hover ? .32 : (c.dark ? .18 : .16));
    } else if (isSay) {
      barColor = c.warn.withValues(alpha: _hover ? .62 : .42);
    } else if (hasProactiveMeta) {
      final pTone = resolveProactiveToneColor(c, blk.proactive!.effectiveTone);
      barColor = pTone.withValues(alpha: _hover ? .72 : .48);
    }

    if (_editing) {
      final canResendUser =
          blk.source.isUserMessage && widget.onEditAndResendBlock != null;
      final showSaveOnly = canResendUser && !widget.isLast;
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          color: c.raised,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: c.accent, width: 1.2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () =>
                    setState(() => _editing = false),
                const SingleActivator(LogicalKeyboardKey.enter, control: true):
                    canResendUser ? _editAndResend : _saveEdit,
              },
              child: TextField(
                key: Key('text-studio-edit-field-${blk.id}'),
                controller: _editController,
                autofocus: true,
                maxLines: null,
                minLines: 2,
                style: _proseStyle(c),
                decoration: uiBareDecoration(),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.only(top: 8),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.border)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 6,
                children: [
                  _GhostMiniButton(
                    label: '${l.common_cancel} Esc',
                    onTap: () => setState(() => _editing = false),
                  ),
                  if (showSaveOnly)
                    Tooltip(
                      message: '仅修改本地文本，保留下方后续段落',
                      child: _GhostMiniButton(
                        key: const Key('text-studio-edit-save-only-btn'),
                        label: '仅保存',
                        onTap: _saveEdit,
                      ),
                    ),
                  _BrandMiniButton(
                    key: Key(
                      canResendUser
                          ? 'text-studio-edit-send-btn'
                          : 'text-studio-edit-save-btn',
                    ),
                    icon: canResendUser ? Icons.send_rounded : null,
                    label: canResendUser
                        ? l.textStudio_actionOocSend
                        : l.textStudio_saveEdit,
                    shortcutHint: 'Ctrl↵',
                    height: 28,
                    onTap: canResendUser ? _editAndResend : _saveEdit,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final displayProse = isOoc
        ? blk.activeText
        : TextRegexApplier.apply(
            blk.activeText,
            widget.regexRules,
            stage: TextRegexStage.displayOnly,
            storyId: widget.storyId,
          );
    final trimmedProse = displayProse.replaceFirst(RegExp(r'^[\r\n]+'), '');
    final showActions = (_hover || _replaying) && !widget.isStreamingThis;
    final showPlayerSayHeader =
        widget.isThirdPartyEngine &&
        isSay &&
        widget.activePersona != null &&
        widget.activePersona!.name.trim().isNotEmpty;
    final inlineRightActions =
        (isDo || (isSay && !showPlayerSayHeader)) &&
        !trimmedProse.contains('\n') &&
        trimmedProse.length <= 20 &&
        blk.illustration == null;

    final isAiReply =
        blk.source == TextBlockSource.ai || blk.source == TextBlockSource.oocAi;
    final canReplay =
        widget.isThirdPartyEngine &&
        !isOoc &&
        (blk.source == TextBlockSource.ai ||
            blk.source == TextBlockSource.prompt) &&
        widget.prefs.enableStageFx &&
        TextNarrativeStageParser.hasReplayableStagePerformance(blk.activeText);

    Widget buildActionRow() => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        if (canReplay)
          _TinyAction(
            key: const Key('text-studio-block-replay-btn'),
            icon: _replaying ? Icons.skip_next_rounded : Icons.replay_rounded,
            label: _replaying ? '跳过重演' : '重演',
            accent: _replaying,
            onTap: _toggleReplay,
          ),
        _TinyAction(label: l.textStudio_edit, onTap: _startEdit),
        if (widget.isLast && isAiReply && widget.onRetryThis != null)
          _TinyAction(
            key: const Key('text-studio-block-retry-btn'),
            icon: Icons.refresh_rounded,
            label: l.textStudio_retry,
            onTap: widget.onRetryThis!,
          ),
        if (widget.onWorldline != null) ...[
          if (!blk.source.isUserMessage || blk.illustration != null)
            _TinyAction(
              key: ValueKey('rp-point-${blk.id}'),
              label: l.gwWorlds,
              onTap: widget.onWorldline!,
            ),
        ] else ...[
          if (!widget.isLast)
            _TinyAction(
              label: l.textStudio_rewindHere,
              onTap: widget.onRewindHere,
            ),
          if (!isOoc && widget.onForkHere != null)
            _TinyAction(label: '分叉', onTap: widget.onForkHere!),
        ],
        if (!isOoc) ...[
          _TinyAction(
            key: ValueKey('rp-illustrate-${blk.id}'),
            label: l.rpStill,
            onTap: widget.onAttachImage,
          ),
        ],
      ],
    );

    Widget buildBranchPager() => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _TinyAction(label: '‹', onTap: () => widget.onCycleBranch(-1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Text(
            '${blk.branchIndex + 1}/${blk.branches.length}',
            style: UiText.mono(10.5, color: c.muted),
          ),
        ),
        _TinyAction(label: '›', onTap: () => widget.onCycleBranch(1)),
      ],
    );

    final effectiveThinking = widget.isThirdPartyEngine
        ? (widget.isStreamingThis
              ? widget.liveThinkingText
              : blk.activeThinking)
        : '';
    final effectiveToolSteps = widget.isThirdPartyEngine
        ? (widget.isStreamingThis ? widget.liveToolSteps : blk.activeToolSteps)
        : const <TextStoryToolStep>[];
    final showHarnessThinking =
        widget.isThirdPartyEngine &&
        isAiReply &&
        effectiveThinking.trim().isNotEmpty;
    final showHarnessTools =
        widget.isThirdPartyEngine && isAiReply && effectiveToolSteps.isNotEmpty;

    // B9-1：按行框半行距与 HarmonyOS Sans SC 字形上下偏移精确校准（顶部 0px、底端扣 1.8px 抵消基线偏下），
    // TextStudioProseMarkdown 用 Column(spacing: 8)、TextStudioMarkdown 用 pPadding: zero + blockSpacing: 8，
    // 末段下方均无多余 8px 留白，确保竖线上下端严丝合缝贴齐首行字顶与末行字底。
    final proseFs = widget.prefs.fontSize;
    final proseVisualInset = (proseFs * (1.88 - 0.90) / 2.0).clamp(3.0, 12.0);
    final oocFs = (proseFs - 1.0).clamp(12.5, 16.0);
    final oocVisualInset = (oocFs * (1.68 - 0.90) / 2.0).clamp(2.5, 9.0);
    final hasVisibleRolls =
        widget.isThirdPartyEngine && blk.rollChecks.any((r) => !r.hidden);
    final hasBlockActions =
        widget.isThirdPartyEngine &&
        (blk.invokedActions.isNotEmpty || blk.discardedActions.isNotEmpty);
    final barTopInset =
        (isOoc ||
            hasProactiveMeta ||
            hasVisibleRolls ||
            hasBlockActions ||
            showPlayerSayHeader)
        ? 2.0
        : proseVisualInset;
    final barBottomInset = isOoc
        ? (oocVisualInset - 1.6).clamp(1.0, 8.0)
        : (proseVisualInset - 1.8).clamp(1.5, 11.0);

    final barLeftPad = isRightUserBlock
        ? 6.0
        : (hasLeftSpecialBar ? 14.0 : 0.0);
    final barRightPad = isRightUserBlock ? 14.0 : 6.0;

    Widget buildOocBadge() => Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: c.evo.withValues(alpha: isOocUser ? .18 : .12),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: c.evo.withValues(alpha: .32)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Icon(
            isOocUser ? Icons.forum_outlined : Icons.tune_rounded,
            size: 11.5,
            color: c.evo,
          ),
          Text(
            isOocUser ? l.textStudio_oocUserBadge : l.textStudio_oocAiBadge,
            style: UiText.sans(10.5, weight: FontWeight.w600, color: c.evo),
          ),
        ],
      ),
    );

    Widget? buildPlayerPrefix() {
      if (isDo) {
        return Padding(
          padding: EdgeInsets.only(
            right: 8,
            top: (proseVisualInset - 2.6).clamp(1.5, 7.0),
          ),
          child: Text(
            '>',
            style: UiText.mono(13, weight: FontWeight.w700, color: c.muted),
          ),
        );
      }
      if (isSay && !showPlayerSayHeader) {
        return Padding(
          padding: EdgeInsets.only(
            right: 6,
            top: (proseVisualInset - 4.6).clamp(0.5, 5.0),
          ),
          child: Text(
            '“',
            style: UiText.sans(16, weight: FontWeight.w700, color: c.warn),
          ),
        );
      }
      return null;
    }

    final proseCard = MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availWidth = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 720.0;
          final useInlineActions =
              inlineRightActions && (!isRightUserBlock || availWidth >= 520);
          final innerAvailW = math.max(
            0.0,
            availWidth - barLeftPad - barRightPad,
          );
          final rightMaxContentW = math.min(
            innerAvailW,
            math.max(220.0, innerAvailW * 0.84),
          );
          final prefixWidget = buildPlayerPrefix();

          return Padding(
            key: isOoc ? Key('text-studio-ooc-block-${blk.id}') : null,
            padding: EdgeInsets.only(
              top: isRightUserBlock ? 2 : 0,
              bottom: useInlineActions ? 8 : (isOocAi ? 2 : 0),
            ),
            child: SizedBox(
              key: Key('text-studio-block-surface-${blk.id}'),
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    children: [
                      Padding(
                        padding: EdgeInsets.only(
                          left: barLeftPad,
                          right: barRightPad,
                        ),
                        child: isRightUserBlock
                            ? (useInlineActions
                                  ? Row(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Padding(
                                          padding: EdgeInsets.only(
                                            right: 12,
                                            top: (proseVisualInset - 3.0).clamp(
                                              1.0,
                                              6.0,
                                            ),
                                          ),
                                          child: IgnorePointer(
                                            ignoring: !showActions,
                                            child: AnimatedOpacity(
                                              opacity: showActions ? 1 : 0,
                                              duration: const Duration(
                                                milliseconds: 130,
                                              ),
                                              child: buildActionRow(),
                                            ),
                                          ),
                                        ),
                                        Flexible(
                                          child: Column(
                                            key: Key(
                                              'text-studio-user-bubble-${blk.id}',
                                            ),
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.end,
                                            children: [
                                              if (hasBlockActions)
                                                TextBlockActionChips(
                                                  invokedActions:
                                                      blk.invokedActions,
                                                  discardedActions:
                                                      blk.discardedActions,
                                                  alignEnd: true,
                                                ),
                                              if (displayProse
                                                      .trim()
                                                      .isNotEmpty ||
                                                  !hasBlockActions)
                                                Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    if (prefixWidget != null)
                                                      prefixWidget,
                                                    Flexible(
                                                      child: _buildRichProse(
                                                        c,
                                                        displayProse,
                                                        isOoc: isOoc,
                                                        shrinkWrapWidth: true,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    )
                                  : Align(
                                      alignment: Alignment.centerRight,
                                      child: ConstrainedBox(
                                        constraints: BoxConstraints(
                                          maxWidth: rightMaxContentW,
                                        ),
                                        child: Column(
                                          key: Key(
                                            'text-studio-user-bubble-${blk.id}',
                                          ),
                                          crossAxisAlignment:
                                              CrossAxisAlignment.end,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (isOocUser) ...[
                                              buildOocBadge(),
                                              const SizedBox(height: 5),
                                            ],
                                            if (showPlayerSayHeader)
                                              TextPlayerSayHeader(
                                                name: widget.activePersona!.name
                                                    .trim(),
                                                subtitle:
                                                    _compactPersonaSubtitle(
                                                      widget
                                                          .activePersona!
                                                          .description,
                                                    ),
                                                lineWidth:
                                                    _estimatePlayerSayLineWidth(
                                                      displayProse,
                                                      widget.prefs.fontSize,
                                                      rightMaxContentW,
                                                    ),
                                              ),
                                            if (hasBlockActions)
                                              TextBlockActionChips(
                                                invokedActions:
                                                    blk.invokedActions,
                                                discardedActions:
                                                    blk.discardedActions,
                                                alignEnd: true,
                                              ),
                                            if (displayProse
                                                    .trim()
                                                    .isNotEmpty ||
                                                !hasBlockActions)
                                              Row(
                                                mainAxisSize: MainAxisSize.min,
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  if (prefixWidget != null)
                                                    prefixWidget,
                                                  Flexible(
                                                    child: _buildRichProse(
                                                      c,
                                                      displayProse,
                                                      isOoc: isOoc,
                                                      shrinkWrapWidth: true,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                          ],
                                        ),
                                      ),
                                    ))
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (isOoc) ...[
                                    Row(
                                      spacing: 6,
                                      children: [buildOocBadge()],
                                    ),
                                    const SizedBox(height: 5),
                                  ] else if (hasProactiveMeta)
                                    TextProactiveBlockEyebrow(
                                      key: Key(
                                        'text-studio-proactive-eyebrow-${blk.id}',
                                      ),
                                      meta: blk.proactive!,
                                    ),
                                  if (hasVisibleRolls)
                                    TextRollResultStrip(
                                      results: blk.rollChecks,
                                    ),
                                  if (hasBlockActions)
                                    TextBlockActionChips(
                                      invokedActions: blk.invokedActions,
                                      discardedActions: blk.discardedActions,
                                      alignEnd: false,
                                    ),
                                  if (displayProse.trim().isNotEmpty ||
                                      (!hasBlockActions && !hasVisibleRolls))
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (prefixWidget != null) prefixWidget,
                                        Expanded(
                                          child: _buildRichProse(
                                            c,
                                            displayProse,
                                            isOoc: isOoc,
                                          ),
                                        ),
                                        if (useInlineActions) ...[
                                          const SizedBox(width: 8),
                                          Padding(
                                            padding: EdgeInsets.only(
                                              top: (proseVisualInset - 3.0)
                                                  .clamp(1.0, 6.0),
                                            ),
                                            child: IgnorePointer(
                                              ignoring: !showActions,
                                              child: AnimatedOpacity(
                                                opacity: showActions ? 1 : 0,
                                                duration: const Duration(
                                                  milliseconds: 130,
                                                ),
                                                child: buildActionRow(),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                ],
                              ),
                      ),
                      if (barColor != Colors.transparent)
                        Positioned(
                          left: isRightUserBlock ? null : 0,
                          right: isRightUserBlock ? 0 : null,
                          top: barTopInset,
                          bottom: barBottomInset,
                          width: 2,
                          child: DecoratedBox(
                            key: Key('text-studio-block-bar-${blk.id}'),
                            decoration: BoxDecoration(
                              color: barColor,
                              borderRadius: BorderRadius.circular(1),
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (widget.recommended &&
                      widget.prefs.showIllustrations &&
                      !widget.isStreamingThis)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: UiBtn(
                        size: UiBtnSize.small,
                        tone: UiBtnTone.ghost,
                        onTap: widget.onAttachImage,
                        children: [
                          const UiGlyph(UiGlyphs.image),
                          Text(context.l10n.rpPhotoInvite),
                        ],
                      ),
                    ),
                  if (blk.illustration case final illus?
                      when widget.prefs.showIllustrations)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        barLeftPad,
                        8,
                        barRightPad,
                        0,
                      ),
                      child: _SceneIllustrationCard(
                        illustration: illus,
                        onToggleCollapsed: widget.onToggleIllusCollapsed,
                        onRemove: widget.onRemoveIllus,
                        onSendToImage: widget.onSendToImage,
                      ),
                    ),
                  // 独立轻底栏（位于语义竖线外）：固定 19px 占位零抖动、常态隐身、悬停淡入；贴近所属段落底部而非下段顶部
                  if (!useInlineActions)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        barLeftPad,
                        0,
                        barRightPad,
                        3,
                      ),
                      child: SizedBox(
                        height: 19,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            if (blk.hasMultipleBranches &&
                                (!widget.isThirdPartyEngine || widget.isLast))
                              AnimatedOpacity(
                                opacity: showActions ? 1.0 : 0.62,
                                duration: const Duration(milliseconds: 130),
                                child: buildBranchPager(),
                              ),
                            const Spacer(),
                            IgnorePointer(
                              ignoring: !showActions,
                              child: AnimatedOpacity(
                                opacity: showActions ? 1 : 0,
                                duration: const Duration(milliseconds: 130),
                                child: buildActionRow(),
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
        },
      ),
    );

    final waitingForHost =
        widget.isStreamingThis &&
        widget.isThirdPartyEngine &&
        isAiReply &&
        !isOoc &&
        blk.activeText.isEmpty &&
        !showHarnessThinking &&
        !showHarnessTools;
    if (!waitingForHost && !showHarnessThinking && !showHarnessTools) {
      return proseCard;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 4),
          child: AdventureProcessStrip(
            key: Key('text-studio-inline-thinking-${blk.id}'),
            blockId: blk.id,
            thinkingText: effectiveThinking,
            thinkingCompleted: widget.isStreamingThis
                ? widget.liveThinkingCompleted
                : true,
            toolSteps: effectiveToolSteps,
            isStreaming: widget.isStreamingThis,
            hasProseStarted: blk.activeText.trim().isNotEmpty,
            waitingForHost: waitingForHost,
          ),
        ),
        proseCard,
      ],
    );
  }

  static String _compactPersonaSubtitle(String description) {
    final trimmed = description.trim();
    if (trimmed.isEmpty) return '';
    // 仅取首行/首段简短身份标签，不把长人设说明塞进抬头
    final firstLine = trimmed.split(RegExp(r'[\r\n。！？.!?]')).first.trim();
    if (firstLine.isEmpty) return '';
    final runes = firstLine.runes.toList();
    if (runes.length <= 18) return firstLine;
    return '${String.fromCharCodes(runes.take(16))}…';
  }

  static double _estimatePlayerSayLineWidth(
    String prose,
    double fontSize,
    double maxWidth,
  ) {
    final firstLine = prose.trim().split('\n').first;
    var units = 0.0;
    for (final r in firstLine.runes) {
      units += r > 0x7F ? 1.0 : 0.56;
    }
    final est = units * fontSize + 12.0;
    return est.clamp(160.0, math.max(160.0, maxWidth));
  }
}

class _SceneIllustrationCard extends StatelessWidget {
  const _SceneIllustrationCard({
    required this.illustration,
    required this.onToggleCollapsed,
    required this.onRemove,
    required this.onSendToImage,
  });

  final TextSceneIllustration illustration;
  final VoidCallback onToggleCollapsed;
  final VoidCallback onRemove;
  final VoidCallback onSendToImage;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n, c = context.ui;
    final files = illustration.paths;
    if (illustration.collapsed) {
      return UiBtn(
        tone: UiBtnTone.ghost,
        onTap: onToggleCollapsed,
        children: [
          const UiGlyph(UiGlyphs.image),
          Flexible(
            child: Text(
              '${l.textStudio_expandIllus} · ${illustration.title}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final path in files)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: UiPressable(
                onTap: () => showStudioDialog<void>(
                  context: context,
                  builder: (dialog) => StudioDialogFrame(
                    title: illustration.title,
                    width: 1040,
                    maxHeight: 880,
                    body: InteractiveViewer(
                      maxScale: 5,
                      child: Image.file(
                        File(path),
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) =>
                            Text(l.onlineGallery_imageUnavailable),
                      ),
                    ),
                  ),
                ),
                builder: (ctx, hover) => ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 400),
                  child: Image.file(
                    File(path),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => Text(
                      l.onlineGallery_imageUnavailable,
                      style: UiText.sans(12, color: c.muted),
                    ),
                  ),
                ),
              ),
            ),
          ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          runSpacing: 4,
          children: [
            Text(
              illustration.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: UiText.sans(12, color: c.muted),
            ),
            if (files.isEmpty && illustration.prompt.isNotEmpty)
              Text(illustration.prompt, style: UiText.sans(12, color: c.muted)),
            UiBtn(
              tone: UiBtnTone.ghost,
              size: UiBtnSize.small,
              onTap: onSendToImage,
              children: [const UiGlyph(UiGlyphs.image), Text(l.rpStill)],
            ),
            UiIconButton(
              glyph: UiGlyphs.chevronUp,
              tooltip: l.textStudio_collapseIllus,
              onPressed: onToggleCollapsed,
            ),
            UiIconButton(
              glyph: UiGlyphs.close,
              tooltip: l.common_delete,
              onPressed: onRemove,
            ),
          ],
        ),
      ],
    );
  }
}
