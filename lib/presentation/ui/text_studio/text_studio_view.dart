import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../prompt_assistant/models/prompt_task_definitions.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../agent/agent_mark.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_svg_icon.dart';
import '../kit/ui_text.dart';
import '../nav/nav_contract.dart';
import 'text_codex_icons.dart';
import 'text_studio_canvas_fx.dart';
import 'text_studio_character_workbench.dart';
import 'text_studio_codex_page.dart';
import 'text_studio_context_ui.dart';
import 'text_studio_contract.dart';
import 'text_studio_engine_badge.dart';
import 'text_studio_v2_dialogs.dart';
import 'text_studio_visual_stage.dart';
import 'text_studio_widgets.dart';

/// 文本工作区主视图（纯 UI 层，严格遵循 ui_shell_boundary 边界）。
class TextStudioView extends StatefulWidget {
  const TextStudioView({
    super.key,
    required this.data,
    required this.actions,
    this.sceneViewportBuilder,
  });

  final TextStudioViewData data;
  final TextStudioActions actions;
  final TextSceneViewportBuilder? sceneViewportBuilder;

  @override
  State<TextStudioView> createState() => _TextStudioViewState();
}

enum _ToolbarPopover { model, readingPrefs }

class _TextStudioViewState extends State<TextStudioView> {
  var _leftOpen = true;
  var _rightOpen = true;
  var _zenMode = false;
  String? _highlightedLoreId;
  _ToolbarPopover? _openPopover;
  UiPopoverAnchor? _popoverAnchor;
  var _modelSubmenuOnRight = true;
  var _presetsPageTab = 0; // 0 = 开局剧本, 1 = 引擎预设
  TextStoryEngine? _presetEngineTab;
  TextStoryEngine? _scenarioEngineFilter;
  final _scenarioSearchController = TextEditingController();
  final _titleController = TextEditingController();
  final _titleFocus = FocusNode();
  final _scrollController = ScrollController();
  final _composerFillNotifier =
      ValueNotifier<({String text, TextComposerMode mode})?>(null);
  String? _syncedTitleStoryId;
  String? _activeSceneId;
  var _scenePoppedOut = false;
  var _scenePaused = false;
  var _popoutOffset = const Offset(28, 56);
  var _popoutSize = const Size(740, 460);
  var _modalDepth = 0;
  double? _dragLeftWidth;
  double? _dragRightWidth;
  var _resizingSidebar = false;
  static const _followBottomSlack = 24.0;
  var _composerDockHeight = 180.0;
  var _showScrollToBottom = false;
  var _followBottom = false;
  var _programmaticScroll = false;
  var _animatingToBottom = false;
  var _followScrollQueued = false;
  var _scrollAnimEpoch = 0;

  @override
  void initState() {
    super.initState();
    _syncTitle();
    _followBottom = widget.data.generating;
    _scrollController.addListener(_updateScrollToBottom);
  }

  void _updateScrollToBottom([ScrollMetrics? metrics]) {
    final pos =
        metrics ??
        (_scrollController.hasClients ? _scrollController.position : null);
    final shouldShow =
        pos != null &&
        pos.hasContentDimensions &&
        (pos.maxScrollExtent - pos.pixels) > 80.0;
    if (shouldShow != _showScrollToBottom && mounted) {
      setState(() => _showScrollToBottom = shouldShow);
    }
  }

  void _detachFollowBottom() {
    _followBottom = false;
    if (_animatingToBottom) {
      _animatingToBottom = false;
      _scrollAnimEpoch++;
    }
  }

  void _jumpToBottomNow() {
    if (!mounted || !_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (!pos.hasContentDimensions) return;
    final max = pos.maxScrollExtent;
    if ((max - pos.pixels).abs() > 0.5) {
      _programmaticScroll = true;
      try {
        _scrollController.jumpTo(max);
      } finally {
        _programmaticScroll = false;
      }
    }
    _updateScrollToBottom();
  }

  void _scheduleFollowBottom({bool animate = false}) {
    if (animate) {
      _followBottom = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_followBottom || !_scrollController.hasClients) return;
        _scrollToBottom();
      });
      return;
    }
    if (_followScrollQueued) return;
    _followScrollQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followScrollQueued = false;
      if (!mounted || !_followBottom || _animatingToBottom) return;
      _jumpToBottomNow();
    });
  }

  void _engageFollowBottom({bool animate = true}) {
    _followBottom = true;
    _scheduleFollowBottom(animate: animate);
  }

  bool _onStoryScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (!_programmaticScroll) {
      if (notification is UserScrollNotification) {
        if (notification.direction == ScrollDirection.forward) {
          _detachFollowBottom();
        }
      } else if (notification is ScrollUpdateNotification) {
        final delta = notification.scrollDelta;
        if (delta != null && delta < -0.5) {
          // 向上滚动一律视为用户主动脱离自动追随（即便正处于动画滚底过程中）
          _detachFollowBottom();
        } else if (!_animatingToBottom) {
          if (notification.metrics.extentAfter <= _followBottomSlack &&
              (delta == null || delta > 0)) {
            _followBottom = true;
          } else if (notification.dragDetails != null &&
              notification.metrics.extentAfter > _followBottomSlack) {
            _detachFollowBottom();
          }
        } else if (notification.dragDetails != null &&
            notification.metrics.extentAfter > _followBottomSlack) {
          _detachFollowBottom();
        }
      } else if (notification is OverscrollNotification) {
        if (notification.overscroll < 0) {
          _detachFollowBottom();
        } else if (notification.overscroll > 0 &&
            notification.metrics.extentAfter <= _followBottomSlack) {
          _followBottom = true;
        }
      }
    }
    _updateScrollToBottom(notification.metrics);
    return false;
  }

  void _scrollToBottom() {
    _followBottom = true;
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (!pos.hasContentDimensions) return;
    final target = pos.maxScrollExtent;
    if ((target - pos.pixels).abs() <= 1.0 ||
        MediaQuery.disableAnimationsOf(context)) {
      _animatingToBottom = false;
      _scrollAnimEpoch++;
      _jumpToBottomNow();
      return;
    }
    final epoch = ++_scrollAnimEpoch;
    _animatingToBottom = true;
    _scrollController
        .animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() {
          if (epoch == _scrollAnimEpoch) {
            _animatingToBottom = false;
          }
          if (!mounted ||
              !_followBottom ||
              epoch != _scrollAnimEpoch ||
              !_scrollController.hasClients) {
            return;
          }
          final latestMax = _scrollController.position.maxScrollExtent;
          if ((latestMax - _scrollController.position.pixels) > 2.0) {
            _jumpToBottomNow();
          } else {
            _updateScrollToBottom();
          }
        });
  }

  @override
  void didUpdateWidget(covariant TextStudioView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldStory = oldWidget.data.activeStory;
    final nextStory = widget.data.activeStory;
    final switchedStory = nextStory?.id != _syncedTitleStoryId;
    if (switchedStory) {
      _syncTitle();
      _activeSceneId = null;
      _scenePoppedOut = false;
      _scenePaused = false;
      _showScrollToBottom = false;
      _followBottom = widget.data.generating;
      _animatingToBottom = false;
      _scrollAnimEpoch++;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _updateScrollToBottom();
      });
    } else if (nextStory != null) {
      if (!_titleFocus.hasFocus &&
          !_titleController.value.composing.isValid &&
          nextStory.title != _titleController.text) {
        _titleController.text = nextStory.title;
      }
      final sceneCards = nextStory.boardCards.where((c) => c.isScene).toList();
      if (sceneCards.isEmpty) {
        _activeSceneId = null;
        _scenePoppedOut = false;
      } else if (_activeSceneId != null &&
          !sceneCards.any((c) => c.id == _activeSceneId)) {
        _activeSceneId = sceneCards.first.id;
      }
    }

    if (switchedStory || nextStory == null) return;

    final oldBlocks = oldStory?.blocks ?? const <TextStoryBlock>[];
    final nextBlocks = nextStory.blocks;
    final addedBlock = nextBlocks.length > oldBlocks.length;
    final addedUserMessage =
        addedBlock &&
        nextBlocks.skip(oldBlocks.length).any((b) => b.source.isUserMessage);
    final startedGenerating =
        !oldWidget.data.generating && widget.data.generating;
    final nearBottom =
        !_scrollController.hasClients ||
        !_scrollController.position.hasContentDimensions ||
        (_scrollController.position.maxScrollExtent -
                _scrollController.position.pixels) <=
            80.0;

    if (addedUserMessage) {
      // 用户刚发送消息：始终开启自动追随并滚到底部（直到用户主动上滚脱离）
      _engageFollowBottom(animate: true);
    } else if (startedGenerating && (_followBottom || nearBottom)) {
      _engageFollowBottom(animate: true);
    } else if (_followBottom) {
      final lastTextChanged =
          (nextBlocks.isEmpty ? null : nextBlocks.last.activeText) !=
          (oldBlocks.isEmpty ? null : oldBlocks.last.activeText);
      final liveChanged =
          widget.data.generating ||
          addedBlock ||
          lastTextChanged ||
          widget.data.thinkingText != oldWidget.data.thinkingText ||
          widget.data.activeToolSteps.length !=
              oldWidget.data.activeToolSteps.length ||
          (widget.data.generationError != null &&
              widget.data.generationError != oldWidget.data.generationError);
      if (liveChanged) {
        _scheduleFollowBottom();
      }
    }
  }

  void _syncTitle() {
    final s = widget.data.activeStory;
    _syncedTitleStoryId = s?.id;
    _titleController.text = s?.title ?? '';
  }

  void _setModalOpen(bool open) {
    if (!mounted) return;
    setState(() {
      _modalDepth = math.max(0, _modalDepth + (open ? 1 : -1));
    });
  }

  Future<T> _runWithModalGuard<T>(Future<T> Function() fn) async {
    _setModalOpen(true);
    try {
      return await fn();
    } finally {
      _setModalOpen(false);
    }
  }

  void _fillComposerFromScene(String text, TextComposerMode mode) {
    _composerFillNotifier.value = (text: text, mode: mode);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_updateScrollToBottom);
    _scenarioSearchController.dispose();
    _titleController.dispose();
    _titleFocus.dispose();
    _scrollController.dispose();
    _composerFillNotifier.dispose();
    super.dispose();
  }

  void _toggleZen() {
    setState(() {
      _zenMode = !_zenMode;
      _leftOpen = !_zenMode;
      _rightOpen = !_zenMode;
    });
  }

  void _toggleToolbarPopover(_ToolbarPopover which, BuildContext buttonCtx) {
    if (_openPopover == which) {
      setState(() {
        _openPopover = null;
        _popoverAnchor = null;
      });
      return;
    }
    final box = buttonCtx.findRenderObject()! as RenderBox;
    if (which == _ToolbarPopover.model) {
      final screenW = MediaQuery.sizeOf(context).width;
      final bottomLeft = box.localToGlobal(
        box.size.bottomLeft(const Offset(0, 6)),
      );
      final bottomRight = box.localToGlobal(
        box.size.bottomRight(const Offset(0, 6)),
      );
      // 右侧留够 304(主表) + 6(间距) + 168(思考强度子菜单) + 12(边距) 时，贴左向右展开；
      // 否则贴右向左展开子菜单，保证主列表绝不跳动且不裁切出屏。
      final openRight = (bottomLeft.dx + 304 + 6 + 168 + 12) <= screenW;
      setState(() {
        _openPopover = which;
        _modelSubmenuOnRight = openRight;
        _popoverAnchor = openRight
            ? UiPopoverAnchor(bottomLeft, alignRight: false)
            : UiPopoverAnchor(bottomRight, alignRight: true);
      });
      return;
    }
    final bottomRight = box.localToGlobal(
      box.size.bottomRight(const Offset(0, 6)),
    );
    setState(() {
      _openPopover = which;
      _popoverAnchor = UiPopoverAnchor(bottomRight, alignRight: true);
    });
  }

  void _dismissPopover() {
    if (_openPopover == null) return;
    setState(() {
      _openPopover = null;
      _popoverAnchor = null;
    });
  }

  Future<void> _openForkConfirmDialog(
    TextStory story,
    TextStoryBlock block,
    int blockIndex,
  ) async {
    final title = await _runWithModalGuard(
      () => showDialog<String>(
        context: context,
        builder: (_) => TextStudioForkConfirmDialog(
          sourceTitle: story.title,
          blockNumber: blockIndex + 1,
          isThirdParty: story.isThirdPartyEngine,
        ),
      ),
    );
    if (title != null && title.trim().isNotEmpty) {
      widget.actions.onForkStoryFromBlock?.call(block.id, title: title.trim());
    }
  }

  Future<void> _openPersonaQuickCreateDialog() async {
    final created = await _runWithModalGuard(
      () => showDialog<TextPersona>(
        context: context,
        builder: (_) => const TextStudioPersonaEditorDialog(),
      ),
    );
    if (created != null) {
      widget.actions.onCreatePersona?.call(
        name: created.name,
        summary: created.summary,
        description: created.description,
        povHint: created.povHint,
        isDefault: created.isDefault,
      );
    }
  }

  Future<void> _openPresetModulesEditor({
    required String title,
    required TextGenerationParams baseParams,
    TextSamplingPreset? editingCustomPreset,
  }) async {
    final nextModules = await _runWithModalGuard(
      () => showDialog<List<TextPromptModule>>(
        context: context,
        builder: (_) => TextStudioPromptModulesDialog(
          title: title,
          initialModules: baseParams.promptModules,
        ),
      ),
    );
    if (nextModules == null) return;
    if (editingCustomPreset != null) {
      widget.actions.onSaveCustomPreset?.call(
        id: editingCustomPreset.id,
        name: editingCustomPreset.name,
        description: editingCustomPreset.description,
        params: editingCustomPreset.params.copyWith(promptModules: nextModules),
        engine: editingCustomPreset.engine,
      );
    } else {
      widget.actions.onSaveCustomPreset?.call(
        name: '$title（自定义模块）',
        description: '基于 $title 自定义的模块化静态预设',
        params: baseParams.copyWith(promptModules: nextModules),
        engine: TextStoryEngine.thirdParty,
      );
    }
  }

  Future<void> _openNewStoryDialog({String? initialFolderId}) async {
    final l = context.l10n;
    final c = context.ui;
    final scope = widget.data.workbenchScope;
    final isNaiStoryOnly =
        scope == TextStudioWorkbenchScope.officialNaiStoryOnly;
    final isAdventureOnly = scope == TextStudioWorkbenchScope.adventureOnly;
    final hasThirdParty = widget.data.availableModels.any(
      (m) => !m.isOfficialNai,
    );
    var mode = isNaiStoryOnly ? TextStoryMode.story : TextStoryMode.adventure;
    var engine = isNaiStoryOnly
        ? TextStoryEngine.officialNai
        : (widget.data.activeStory?.engine ?? TextStoryEngine.officialNai);
    if (!isNaiStoryOnly &&
        engine == TextStoryEngine.thirdParty &&
        !hasThirdParty) {
      engine = TextStoryEngine.officialNai;
    }
    final defaultPersona = widget.data.personas
        .where((p) => p.isDefault)
        .firstOrNull;
    String? selectedPersonaId = defaultPersona?.id;
    String? selectedFolderId =
        initialFolderId != null &&
            widget.data.folders.any((f) => f.id == initialFolderId)
        ? initialFolderId
        : null;
    final titleCtrl = TextEditingController();
    final openingCtrl = TextEditingController();

    final created = await _runWithModalGuard(
      () => showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Dialog(
          backgroundColor: c.raised,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: c.border),
          ),
          child: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: c.border)),
                  ),
                  child: Row(
                    children: [
                      Text(
                        isNaiStoryOnly
                            ? '新建 NovelAI 小说续写'
                            : (isAdventureOnly
                                  ? '新建互动冒险'
                                  : l.textStudio_newStoryTitle),
                        style: UiText.sans(
                          14,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                      const Spacer(),
                      _ToolbarIconBtn(
                        icon: Icons.close,
                        tooltip: l.common_close,
                        onTap: () => Navigator.pop(ctx, false),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 14,
                    children: [
                      if (!isNaiStoryOnly)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 6,
                          children: [
                            Row(
                              children: [
                                Text(
                                  l.textStudio_engineLabel,
                                  style: UiText.sans(
                                    11.5,
                                    weight: FontWeight.w600,
                                    color: c.muted,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    l.textStudio_engineLockedHint,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: UiText.sans(10.5, color: c.faint),
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              spacing: 10,
                              children: [
                                Expanded(
                                  child: _EngineChoiceCard(
                                    key: const Key('new-story-engine-official'),
                                    selected:
                                        engine == TextStoryEngine.officialNai,
                                    accentColor: c.ink,
                                    icon: const TextStoryEngineBadge(
                                      engine: TextStoryEngine.officialNai,
                                      size: 16,
                                    ),
                                    title: l.textStudio_engineOfficial,
                                    description:
                                        l.textStudio_engineOfficialDesc,
                                    onTap: () => setDialogState(() {
                                      engine = TextStoryEngine.officialNai;
                                      if (isAdventureOnly) {
                                        mode = TextStoryMode.adventure;
                                      }
                                    }),
                                  ),
                                ),
                                Expanded(
                                  child: _EngineChoiceCard(
                                    key: const Key(
                                      'new-story-engine-third-party',
                                    ),
                                    selected:
                                        engine == TextStoryEngine.thirdParty,
                                    enabled: hasThirdParty,
                                    accentColor: c.ink,
                                    icon: const TextStoryEngineBadge(
                                      engine: TextStoryEngine.thirdParty,
                                      forcePiIcon: true,
                                      size: 16,
                                    ),
                                    title: l.textStudio_engineThirdParty,
                                    description: hasThirdParty
                                        ? l.textStudio_engineThirdPartyDesc
                                        : l.textStudio_noThirdPartyModelsHint,
                                    onTap: () {
                                      if (!hasThirdParty) return;
                                      setDialogState(() {
                                        engine = TextStoryEngine.thirdParty;
                                        mode = TextStoryMode.adventure;
                                      });
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      if (isNaiStoryOnly)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: c.control,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: c.border),
                          ),
                          child: Row(
                            spacing: 8,
                            children: [
                              const TextStoryEngineBadge(
                                engine: TextStoryEngine.officialNai,
                                size: 15,
                              ),
                              Expanded(
                                child: Text(
                                  'NovelAI 官方原生小说续写（ATTG / 记忆 / 作者注释 / 原生世界书 / 采样预设）。',
                                  style: UiText.sans(
                                    11.5,
                                    color: c.muted,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      else if (isAdventureOnly)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: c.control,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: c.border),
                          ),
                          child: Row(
                            spacing: 8,
                            children: [
                              Icon(
                                Icons.casino_outlined,
                                size: 15,
                                color: c.muted,
                              ),
                              Expanded(
                                child: Text(
                                  '互动冒险页专注冒险推演（支持 NovelAI 官方与第三方 Pi 引擎）；小说创作请前往左侧「写作工坊」。',
                                  style: UiText.sans(
                                    11.5,
                                    color: c.muted,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      else if (engine == TextStoryEngine.officialNai)
                        Row(
                          spacing: 10,
                          children: [
                            Expanded(
                              child: _ModeChoiceCard(
                                selected: mode == TextStoryMode.adventure,
                                accentColor: c.ink,
                                title: l.textStudio_modeAdventure,
                                badge: 'Do / Say',
                                description: l.textStudio_modeAdventureDesc,
                                onTap: () => setDialogState(
                                  () => mode = TextStoryMode.adventure,
                                ),
                              ),
                            ),
                            Expanded(
                              child: _ModeChoiceCard(
                                selected: mode == TextStoryMode.story,
                                accentColor: c.ink,
                                title: l.textStudio_modeStory,
                                badge: 'Story',
                                description: l.textStudio_modeStoryDesc,
                                onTap: () => setDialogState(
                                  () => mode = TextStoryMode.story,
                                ),
                              ),
                            ),
                          ],
                        )
                      else
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: c.control,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: c.border),
                          ),
                          child: Row(
                            spacing: 8,
                            children: [
                              Icon(
                                Icons.casino_outlined,
                                size: 15,
                                color: c.muted,
                              ),
                              Expanded(
                                child: Text(
                                  '第三方引擎在此页专注互动冒险（RP / ADV 演出）；长篇小说创作请前往左侧「写作工坊」。',
                                  style: UiText.sans(
                                    11.5,
                                    color: c.muted,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 5,
                        children: [
                          Text(
                            l.textStudio_storyTitleLabel,
                            style: UiText.sans(11.5, color: c.muted),
                          ),
                          TextStudioInputField(
                            controller: titleCtrl,
                            hint: l.textStudio_storyTitleHint,
                          ),
                        ],
                      ),
                      if (engine == TextStoryEngine.thirdParty &&
                          widget.data.personas.any((p) => !p.isEntity))
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 5,
                          children: [
                            Text(
                              '主角档案（可选 · 展开 {{user}}）',
                              style: UiText.sans(11.5, color: c.muted),
                            ),
                            Container(
                              height: 32,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              decoration: BoxDecoration(
                                color: c.control,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: c.border),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: selectedPersonaId ?? '',
                                  isExpanded: true,
                                  dropdownColor: c.raised,
                                  style: UiText.sans(12, color: c.ink),
                                  items: [
                                    DropdownMenuItem<String>(
                                      value: '',
                                      child: Text(
                                        '不绑定主角',
                                        style: UiText.sans(12, color: c.faint),
                                      ),
                                    ),
                                    for (final p in widget.data.personas.where(
                                      (e) => !e.isEntity,
                                    ))
                                      DropdownMenuItem<String>(
                                        value: p.id,
                                        child: Text(
                                          p.isDefault ? '${p.name}（默认）' : p.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (v) => setDialogState(
                                    () => selectedPersonaId =
                                        (v == null || v.isEmpty) ? null : v,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      if (widget.data.folders.isNotEmpty)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 5,
                          children: [
                            Text(
                              '所属文件夹（可选）',
                              style: UiText.sans(11.5, color: c.muted),
                            ),
                            Container(
                              height: 32,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              decoration: BoxDecoration(
                                color: c.control,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: c.border),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: selectedFolderId ?? '',
                                  isExpanded: true,
                                  dropdownColor: c.raised,
                                  style: UiText.sans(12, color: c.ink),
                                  items: [
                                    DropdownMenuItem<String>(
                                      value: '',
                                      child: Text(
                                        '不归入文件夹（根目录）',
                                        style: UiText.sans(12, color: c.faint),
                                      ),
                                    ),
                                    for (final f in widget.data.folders)
                                      DropdownMenuItem<String>(
                                        value: f.id,
                                        child: Text(
                                          f.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (v) => setDialogState(
                                    () => selectedFolderId =
                                        (v == null || v.isEmpty) ? null : v,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 5,
                        children: [
                          Text(
                            l.textStudio_openingLabel,
                            style: UiText.sans(11.5, color: c.muted),
                          ),
                          TextStudioInputField(
                            controller: openingCtrl,
                            hint: l.textStudio_openingHint,
                            minLines: 3,
                            maxLines: 5,
                          ),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        spacing: 8,
                        children: [
                          UiChipButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            children: [Text(l.common_cancel)],
                          ),
                          UiChipButton(
                            primary: true,
                            onPressed: () => Navigator.pop(ctx, true),
                            children: [Text(l.textStudio_createAndStart)],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );

    if (created == true) {
      if (widget.actions.onCreateStoryDetailed != null) {
        widget.actions.onCreateStoryDetailed!(
          mode: mode,
          title: titleCtrl.text.trim(),
          opening: openingCtrl.text.trim(),
          engine: engine,
          personaId: engine == TextStoryEngine.thirdParty
              ? (selectedPersonaId ?? '')
              : '',
          folderId: selectedFolderId,
        );
      } else {
        widget.actions.onCreateStory(
          mode: mode,
          title: titleCtrl.text.trim(),
          opening: openingCtrl.text.trim(),
          engine: engine,
        );
      }
    }
    titleCtrl.dispose();
    openingCtrl.dispose();
  }

  Future<void> _openContextDialog() async {
    final assembly = widget.data.contextAssembly;
    final story = widget.data.activeStory;
    if (assembly == null && story == null) return;
    final c = context.ui;
    final l = context.l10n;
    final isThirdParty = story?.isThirdPartyEngine == true;
    final activeModel = widget.data.activeModel;

    if (isThirdParty && story != null) {
      await _openThirdPartyContextDialog(
        c: c,
        l: l,
        story: story,
        activeModel: activeModel,
        stats: widget.data.thirdPartyContextStats,
      );
      return;
    }
    if (assembly == null) return;

    final p = TextStudioContextPalette.of(c);
    final naiTotal =
        assembly.memoryTokens +
        assembly.lorebookTokens +
        assembly.storyTokens +
        assembly.authorsNoteTokens;
    final naiSegments = <ContextBudgetSegment>[
      ContextBudgetSegment(
        id: 'memory',
        label: l.textStudio_memoryTitle,
        tokens: assembly.memoryTokens,
        color: p.staticPrefix,
      ),
      ContextBudgetSegment(
        id: 'lore',
        label: l.textStudio_tabLorebook,
        tokens: assembly.lorebookTokens,
        color: p.lore,
      ),
      ContextBudgetSegment(
        id: 'story',
        label: '剧情正文',
        tokens: assembly.storyTokens,
        color: p.story,
      ),
      ContextBudgetSegment(
        id: 'note',
        label: 'Author\'s Note',
        tokens: assembly.authorsNoteTokens,
        color: p.personaNotes,
      ),
    ];

    final loreCopy = assembly.triggeredLorebooks
        .map((e) => '• ${e.name}: ${e.content.trim()}')
        .join('\n');
    final stopsCopy = assembly.stopSequences.isEmpty
        ? '—'
        : assembly.stopSequences.join(' , ');

    final naiSectionsFront = <ContextInspectSectionData>[
      if (assembly.systemPreview.trim().isNotEmpty)
        ContextInspectSectionData(
          id: 'nai_system',
          segmentId: 'memory',
          title: 'System / 模型前导',
          tokens: estimateTextTokens(assembly.systemPreview),
          accentColor: p.staticPrefix,
          copyText: assembly.systemPreview.trim(),
          bodyText: assembly.systemPreview.trim(),
          initiallyExpanded: true,
        ),
      if (assembly.memoryPreview.trim().isNotEmpty)
        ContextInspectSectionData(
          id: 'nai_memory',
          segmentId: 'memory',
          title: l.textStudio_memoryTitle,
          tokens: assembly.memoryTokens,
          accentColor: p.staticPrefix,
          copyText: assembly.memoryPreview.trim(),
          bodyText: assembly.memoryPreview.trim(),
          initiallyExpanded: assembly.systemPreview.trim().isEmpty,
        ),
    ];
    final naiSectionsDynamic = <ContextInspectSectionData>[
      if (assembly.triggeredLorebooks.isNotEmpty)
        ContextInspectSectionData(
          id: 'nai_lore',
          segmentId: 'lore',
          title: l.textStudio_loreTriggered,
          subtitle: '${assembly.triggeredLorebooks.length} 条命中',
          tokens: assembly.lorebookTokens,
          accentColor: p.lore,
          copyText: loreCopy,
          bodyText: loreCopy,
          initiallyExpanded: true,
        ),
      ContextInspectSectionData(
        id: 'nai_stops',
        segmentId: 'note',
        title: l.textStudio_stopSequences,
        subtitle: '${assembly.stopSequences.length} 项',
        tokens: 0,
        accentColor: p.personaNotes,
        copyText: stopsCopy,
        bodyText: stopsCopy,
      ),
    ];
    final naiCopyAll = [
      if (assembly.systemPreview.trim().isNotEmpty)
        '[System]\n${assembly.systemPreview.trim()}',
      if (assembly.memoryPreview.trim().isNotEmpty)
        '[Memory]\n${assembly.memoryPreview.trim()}',
      if (loreCopy.isNotEmpty) '[Lorebook]\n$loreCopy',
      if (assembly.stopSequences.isNotEmpty) '[Stop Sequences]\n$stopsCopy',
    ].join('\n\n');

    await _runWithModalGuard(
      () => showDialog<void>(
        context: context,
        builder: (ctx) => TextStudioContextDialog(
          dialogKey: const Key('text-studio-official-context-dialog'),
          engineBadge: l.textStudio_engineOfficial,
          endpointSummary:
              '${activeModel.displayName} · ${l.textStudio_endpointSummary} · ctx ${formatTextStudioTokens(assembly.contextBudget)}',
          totalTokens: naiTotal,
          windowTokens: assembly.contextBudget,
          segments: naiSegments,
          groups: [
            if (naiSectionsFront.isNotEmpty)
              ContextInspectGroupData(
                title: '前导与 Memory',
                badgeLabel: '固定置顶区',
                badgeColor: p.staticPrefix,
                totalTokens: assembly.memoryTokens,
                sections: naiSectionsFront,
              ),
            ContextInspectGroupData(
              title: '世界书与生成控制',
              badgeLabel: '官方滑窗预算',
              badgeColor: p.lore,
              totalTokens: assembly.lorebookTokens + assembly.authorsNoteTokens,
              sections: naiSectionsDynamic,
            ),
          ],
          fullCopyPayload: naiCopyAll,
        ),
      ),
    );
  }

  /// 第三方 Pi `story_gm` 专属上下文与 Token 预算弹窗（与 NovelAI 官方滑窗彻底分治）：
  /// 按真实模型窗口（如 1M）、静态缓存前缀、每轮 `<turn_context>` 动态挂载与会话配置展示。
  Future<void> _openThirdPartyContextDialog({
    required UiColors c,
    required AppLocalizations l,
    required TextStory story,
    required TextModelOption activeModel,
    required ThirdPartyContextStats? stats,
  }) async {
    final p = TextStudioContextPalette.of(c);
    final windowTokens =
        (widget.data.piContextWindow != null &&
                widget.data.piContextWindow! > 0)
            ? widget.data.piContextWindow!
            : (stats?.contextWindow ?? activeModel.contextLimit);
    final effectiveStats =
        stats ??
        ThirdPartyContextStats.compute(
          story: story,
          availableLorebooks: widget.data.lorebooks,
          contextWindow: windowTokens,
          persona: widget.data.activePersona,
        );
    final maxOut =
        activeModel.configuredMaxOutputTokens ??
        activeModel.catalogMaxOutputTokens ??
        activeModel.maxOutputTokensLimit;

    final staticPreview = effectiveStats.staticPreview;
    final staticTok = effectiveStats.staticTokens;
    final loreTok = effectiveStats.loreTokens;
    final boardTok = effectiveStats.boardTokens;
    final personaNotesTok =
        effectiveStats.personaTokens + effectiveStats.notesTokens;
    final storyTextTok = effectiveStats.storyTokens;
    final pinnedSnippets = effectiveStats.pinnedBoardSnippets;
    final triggeredLore = effectiveStats.triggeredLorebooks;
    final totalTok =
        widget.data.piContextTokens ?? effectiveStats.estimatedTotalTokens;
    final extraOverhead = math.max(
      0,
      totalTok - effectiveStats.estimatedTotalTokens,
    );

    final customStops = story.params.sendThirdPartySampling &&
            story.params.sendStopSequences
        ? story.params.stopSequences
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList()
        : const <String>[];
    final endpointSummary = [
      activeModel.displayName,
      if (activeModel.protocol.isNotEmpty) activeModel.protocol,
      'ctx ${formatTextStudioTokens(windowTokens)}',
      if (maxOut != null && maxOut > 0) 'out ${formatTextStudioTokens(maxOut)}',
    ].join(' · ');

    final enabledModules =
        story.params.promptModules.where((m) => m.enabled).length;
    final totalModules = story.params.promptModules.length;
    final staticSubParts = <String>[
      if (story.params.systemPromptPrefix.trim().isNotEmpty) '含前置',
      if (totalModules > 0) '$enabledModules/$totalModules 预设模块',
    ];

    final personaAndNotesParts = <String>[
      if (effectiveStats.personaPreview.trim().isNotEmpty)
        '[主角档案]\n${effectiveStats.personaPreview.trim()}',
      if (story.memory.trim().isNotEmpty)
        '[${l.textStudio_boardNotesBackground}]\n${story.memory.trim()}',
      if (story.authorsNote.trim().isNotEmpty)
        '[${l.textStudio_boardNotesDirector}]\n${story.authorsNote.trim()}',
    ];
    final personaNotesBody = personaAndNotesParts.join('\n\n');
    final personaNotesSubParts = <String>[
      if (widget.data.activePersona != null &&
          effectiveStats.personaPreview.trim().isNotEmpty)
        widget.data.activePersona!.name,
      if (story.memory.trim().isNotEmpty) '含背景设定',
      if (story.authorsNote.trim().isNotEmpty) '含导演提示',
    ];

    final loreEval = effectiveStats.loreEvaluation;
    final loreCopy = [
      for (final item in loreEval.active)
        '• ${item.entry.name} [${lorebookHitReasonLabel(item)}]: ${item.entry.content.trim()}',
      if (loreEval.skipped.isNotEmpty)
        '— 未注入：${loreEval.skipped.map((s) => '${s.entry.name}(${lorebookSkipReasonLabel(s)})').join('、')}',
    ].join('\n');
    final boardCopy = pinnedSnippets.join('\n\n');
    final stopsCopy = customStops.join(' , ');

    final segments = <ContextBudgetSegment>[
      ContextBudgetSegment(
        id: 'static',
        label: '静态前缀',
        tokens: staticTok,
        color: p.staticPrefix,
      ),
      ContextBudgetSegment(
        id: 'lore',
        label: '世界书',
        tokens: loreTok,
        color: p.lore,
      ),
      ContextBudgetSegment(
        id: 'board',
        label: '动态面板',
        tokens: boardTok,
        color: p.board,
      ),
      ContextBudgetSegment(
        id: 'persona',
        label: '人设设定',
        tokens: personaNotesTok,
        color: p.personaNotes,
      ),
      ContextBudgetSegment(
        id: 'story',
        label: '剧情正文',
        tokens: storyTextTok,
        color: p.story,
      ),
    ];

    final dynamicSections = <ContextInspectSectionData>[
      if (triggeredLore.isNotEmpty)
        ContextInspectSectionData(
          id: 'tp_lore',
          segmentId: 'lore',
          title: '命中世界书',
          subtitle: loreEval.skipped.isNotEmpty
              ? '${loreEval.active.length} / ${loreEval.active.length + loreEval.skipped.length} 条命中'
              : '${triggeredLore.length} 条命中',
          tokens: loreTok,
          accentColor: p.lore,
          copyText: loreCopy,
          loreEvaluation: loreEval,
          initiallyExpanded: true,
        ),
      if (pinnedSnippets.isNotEmpty)
        ContextInspectSectionData(
          id: 'tp_board',
          segmentId: 'board',
          title: '动态面板挂载',
          subtitle: '${pinnedSnippets.length} 张置顶卡',
          tokens: boardTok,
          accentColor: p.board,
          copyText: boardCopy,
          bodyText: boardCopy,
        ),
      if (personaNotesBody.isNotEmpty)
        ContextInspectSectionData(
          id: 'tp_persona_notes',
          segmentId: 'persona',
          title: '主角档案与背景 / 导演提示',
          subtitle: personaNotesSubParts.join(' · '),
          tokens: personaNotesTok,
          accentColor: p.personaNotes,
          copyText: personaNotesBody,
          bodyText: personaNotesBody,
        ),
      if (customStops.isNotEmpty)
        ContextInspectSectionData(
          id: 'tp_stops',
          segmentId: 'static',
          title: l.textStudio_stopSequences,
          subtitle: '${customStops.length} 项',
          tokens: 0,
          accentColor: p.story,
          copyText: stopsCopy,
          bodyText: stopsCopy,
        ),
    ];

    final fullCopyPayload = [
      if (staticPreview.trim().isNotEmpty) staticPreview.trim(),
      if (loreCopy.isNotEmpty) '[命中世界书]\n$loreCopy',
      if (boardCopy.isNotEmpty) '[动态面板]\n$boardCopy',
      if (personaNotesBody.isNotEmpty) personaNotesBody,
      if (stopsCopy.isNotEmpty) '[停止序列]\n$stopsCopy',
    ].join('\n\n');

    await _runWithModalGuard(
      () => showDialog<void>(
        context: context,
        builder: (ctx) => TextStudioContextDialog(
          dialogKey: const Key('text-studio-third-party-context-dialog'),
          engineBadge: l.textStudio_engineThirdParty,
          endpointSummary: endpointSummary,
          totalTokens: totalTok,
          windowTokens: windowTokens,
          segments: segments,
          extraOverheadTokens: extraOverhead,
          compactionThreshold: story.params.autoCompact
              ? story.params.autoCompactThreshold
              : null,
          keepThinkingEnabled: story.params.keepThinkingHistory,
          autoCompactEnabled: story.params.autoCompact,
          compacting: widget.data.compacting,
          canCompact: !widget.data.generating && story.blocks.length >= 2,
          onCompactNow: widget.actions.onCompactNow,
          groups: [
            ContextInspectGroupData(
              title: '静态前缀层',
              badgeLabel: '护 KV 缓存 · 跨回合不变',
              badgeColor: p.staticPrefix,
              totalTokens: staticTok,
              sections: [
                ContextInspectSectionData(
                  id: 'tp_static',
                  segmentId: 'static',
                  title: 'System 与静态预设',
                  subtitle: staticSubParts.join(' · '),
                  tokens: staticTok,
                  accentColor: p.staticPrefix,
                  copyText: staticPreview.trim(),
                  bodyText: staticPreview.trim(),
                  initiallyExpanded: true,
                ),
              ],
            ),
            if (dynamicSections.isNotEmpty)
              ContextInspectGroupData(
                title: '动态上下文挂载',
                badgeLabel: '<turn_context> · 慢变化区差量去重',
                badgeColor: p.board,
                totalTokens: effectiveStats.dynamicTokens,
                sections: dynamicSections,
              ),
          ],
          fullCopyPayload: fullCopyPayload,
        ),
      ),
    );
  }

  Future<void> _openCompactionSummaryDialog(
    TextStoryCompactionCheckpoint checkpoint,
  ) async {
    final edited = await _runWithModalGuard(
      () => showDialog<String>(
        context: context,
        builder: (_) => _CompactionSummaryDialog(checkpoint: checkpoint),
      ),
    );
    if (edited != null && edited.isNotEmpty && edited != checkpoint.summary) {
      widget.actions.onUpdateCompactionSummary?.call(checkpoint.id, edited);
    }
  }

  Widget _buildToolbarPopoverContent(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    if (_openPopover == _ToolbarPopover.model) {
      final currentParams =
          widget.data.activeStory?.params ?? TextGenerationParams.defaultPreset;
      return _ModelSelectorPopover(
        models: widget.data.availableModels,
        activeModel: widget.data.activeModel,
        lockedEngine: widget.data.activeStory?.engine,
        currentReasoningEffort: currentParams.reasoningEffort,
        submenuOnRight: _modelSubmenuOnRight,
        onSelectModel: (opt) {
          widget.actions.onSelectModel(opt);
          _dismissPopover();
        },
        onSelectModelAndEffort: (opt, effort) {
          if (opt.selectionKey != widget.data.activeModel.selectionKey) {
            widget.actions.onSelectModel(opt);
          }
          widget.actions.onUpdateParams(
            currentParams.copyWith(reasoningEffort: effort),
          );
          _dismissPopover();
        },
      );
    }

    // Aa 阅读排版与显示浮层（与原型 #typo-menu 对齐；限高可滚动防止矮屏溢出）
    // NovelAI 官方引擎仅展示纯阅读排版项，不露出第三方逐字演出/视觉舞台/舞台特效/建议/幕后开关。
    final prefs = widget.data.readingPrefs;
    final isThirdParty = widget.data.activeStory?.isThirdPartyEngine == true;
    return _PopoverCard(
      width: 258,
      padding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 540),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              Text(
                l.textStudio_fontLabel,
                style: UiText.sans(11, weight: FontWeight.w500, color: c.muted),
              ),
              _FullWidthChoiceBar<bool>(
                values: const [false, true],
                selected: prefs.serifFont,
                labelOf: (serif) =>
                    serif ? l.textStudio_fontSerif : l.textStudio_fontSans,
                onChanged: (v) => widget.actions.onUpdateReadingPrefs(
                  prefs.copyWith(serifFont: v),
                ),
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              Row(
                children: [
                  Text(
                    l.textStudio_fontSizeLabel,
                    style: UiText.sans(11, color: c.muted),
                  ),
                  const Spacer(),
                  Text(
                    '${prefs.fontSize.toStringAsFixed(prefs.fontSize == 15.5 ? 1 : 0)}px',
                    style: UiText.mono(11, color: c.ink),
                  ),
                ],
              ),
              _FullWidthChoiceBar<double>(
                values: const [14.0, 15.5, 17.0],
                selected: prefs.fontSize,
                labelOf: (s) => s == 14.0
                    ? l.textStudio_sizeSmall
                    : (s == 17.0
                          ? l.textStudio_sizeLarge
                          : l.textStudio_sizeStandard),
                onChanged: (v) => widget.actions.onUpdateReadingPrefs(
                  prefs.copyWith(fontSize: v),
                ),
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              Text(
                l.textStudio_columnWidthLabel,
                style: UiText.sans(11, weight: FontWeight.w500, color: c.muted),
              ),
              _FullWidthChoiceBar<double>(
                values: const [620.0, 700.0, 820.0],
                selected: prefs.columnWidth,
                labelOf: (w) => w == 620.0
                    ? l.textStudio_widthNarrow
                    : (w == 820.0
                          ? l.textStudio_widthWide
                          : l.textStudio_widthStandard),
                onChanged: (v) => widget.actions.onUpdateReadingPrefs(
                  prefs.copyWith(columnWidth: v),
                ),
              ),
            ],
          ),
          if (isThirdParty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                Text(
                  l.textStudio_revealSpeed,
                  style: UiText.sans(11.5, color: c.muted),
                ),
                UiSegmented<TextRevealSpeed>(
                  key: const Key('text-studio-reveal-speed-seg'),
                  values: TextRevealSpeed.values,
                  selected: prefs.textRevealSpeed,
                  labelOf: (s) => switch (s) {
                    TextRevealSpeed.slow => l.textStudio_speedSlow,
                    TextRevealSpeed.normal => l.textStudio_speedNormal,
                    TextRevealSpeed.fast => l.textStudio_speedFast,
                    TextRevealSpeed.instant => l.textStudio_speedInstant,
                  },
                  onChanged: (v) => widget.actions.onUpdateReadingPrefs(
                    prefs.copyWith(textRevealSpeed: v),
                  ),
                ),
              ],
            ),
          if (isThirdParty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                Text(
                  '视觉舞台形态',
                  style: UiText.sans(11.5, color: c.muted),
                ),
                UiSegmented<TextStageVisualDisplayMode>(
                  key: const Key('text-studio-visual-stage-mode-seg'),
                  values: TextStageVisualDisplayMode.values,
                  selected: prefs.visualStageMode,
                  labelOf: (m) => switch (m) {
                    TextStageVisualDisplayMode.sixSlot => '六槽舞台',
                    TextStageVisualDisplayMode.singleCorner => '单角浮窗',
                    TextStageVisualDisplayMode.off => '关闭',
                  },
                  onChanged: (v) => widget.actions.onUpdateReadingPrefs(
                    prefs.copyWith(visualStageMode: v),
                  ),
                ),
              ],
            ),
          if (isThirdParty &&
              prefs.visualStageMode != TextStageVisualDisplayMode.off)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                Row(
                  children: [
                    Text(
                      '背景暗幕保护',
                      style: UiText.sans(11.5, color: c.muted),
                    ),
                    const Spacer(),
                    Text(
                      '${(prefs.visualBgDim * 100).round()}%',
                      style: UiText.mono(11, color: c.faint),
                    ),
                  ],
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2.5,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 5.5,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 11,
                    ),
                  ),
                  child: Slider(
                    key: const Key('text-studio-visual-bg-dim-slider'),
                    value: prefs.visualBgDim.clamp(0.15, 0.88),
                    min: 0.15,
                    max: 0.88,
                    onChanged: (v) => widget.actions.onUpdateReadingPrefs(
                      prefs.copyWith(visualBgDim: v),
                    ),
                  ),
                ),
              ],
            ),
          if (isThirdParty &&
              prefs.visualStageMode != TextStageVisualDisplayMode.off)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                Text(
                  '场景自动环境融色',
                  style: UiText.sans(11.5, color: c.muted),
                ),
                UiSegmented<int>(
                  key: const Key('text-studio-visual-env-tint-seg'),
                  values: const [0, 1, 2],
                  selected: prefs.visualEnvTint <= 0.01
                      ? 0
                      : (prefs.visualEnvTint >= 0.18 ? 2 : 1),
                  labelOf: (lv) => switch (lv) {
                    0 => '关闭',
                    2 => '浓郁',
                    _ => '克制',
                  },
                  onChanged: (lv) => widget.actions.onUpdateReadingPrefs(
                    prefs.copyWith(
                      visualEnvTint: switch (lv) {
                        0 => 0.0,
                        2 => 0.22,
                        _ => 0.12,
                      },
                    ),
                  ),
                ),
              ],
            ),
          Container(
            padding: const EdgeInsets.only(top: 10),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.border)),
            ),
            child: Column(
              spacing: 6,
              children: [
                if (isThirdParty)
                  _SwitchRow(
                    key: const Key('text-studio-stage-fx-switch'),
                    label: l.textStudio_enableStageFx,
                    value: prefs.enableStageFx,
                    onChanged: (v) => widget.actions.onUpdateReadingPrefs(
                      prefs.copyWith(enableStageFx: v),
                    ),
                  ),
                if (isThirdParty &&
                    prefs.visualStageMode != TextStageVisualDisplayMode.off)
                  _SwitchRow(
                    key: const Key('text-studio-visual-living-motion-switch'),
                    label: '立绘演出动效',
                    value: prefs.visualLivingMotion,
                    onChanged: (v) => widget.actions.onUpdateReadingPrefs(
                      prefs.copyWith(visualLivingMotion: v),
                    ),
                  ),
                _SwitchRow(
                  label: l.textStudio_showIllustrations,
                  value: prefs.showIllustrations,
                  onChanged: (v) => widget.actions.onUpdateReadingPrefs(
                    prefs.copyWith(showIllustrations: v),
                  ),
                ),
                if (isThirdParty)
                  _SwitchRow(
                    label: l.textStudio_showSuggestions,
                    value: prefs.showSuggestions,
                    onChanged: (v) => widget.actions.onUpdateReadingPrefs(
                      prefs.copyWith(showSuggestions: v),
                    ),
                  ),
                if (isThirdParty)
                  _SwitchRow(
                    label: l.textStudio_showOocBlocks,
                    value: prefs.showOocBlocks,
                    onChanged: (v) => widget.actions.onUpdateReadingPrefs(
                      prefs.copyWith(showOocBlocks: v),
                    ),
                  ),
              ],
            ),
          ),
        ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    if (widget.data.loading) {
      return ColoredBox(
        color: c.page,
        child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    return UiPopover(
      anchor: _popoverAnchor,
      onDismiss: _dismissPopover,
      builder: _buildToolbarPopoverContent,
      child: switch (widget.data.subPage) {
        NavTextPage.writing || NavTextPage.stories =>
          _buildStoriesWorkbench(context),
        NavTextPage.lorebook => TextStudioCodexPage(
          data: widget.data,
          actions: widget.actions,
        ),
        NavTextPage.presets => _buildPresetsScenariosView(context),
      },
    );
  }

  Widget _buildStoriesWorkbench(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final story = widget.data.activeStory;
    final chromeReserve = WindowChromeScope.activeOf(context)
        ? WindowChromeScope.reservedWidthOf(context)
        : 0.0;
    final sceneCards = story != null && story.isThirdPartyEngine
        ? story.boardCards.where((card) => card.isScene).toList()
        : const <TextStoryBoardCard>[];
    final activeScene = sceneCards.isEmpty
        ? null
        : sceneCards
              .where((card) => card.id == _activeSceneId)
              .firstOrNull ??
          sceneCards.first;
    final hiddenForModal =
        _modalDepth > 0 || _openPopover != null || _resizingSidebar;
    final showLeft = _leftOpen;
    final showRight = _rightOpen && story != null;
    final prefs = widget.data.readingPrefs;

    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        const minCenter = 420.0;
        var effectiveLeft = showLeft
            ? (_dragLeftWidth ?? prefs.leftSidebarWidth).clamp(
                TextReadingPrefs.minLeftSidebarWidth,
                TextReadingPrefs.maxLeftSidebarWidth,
              ).toDouble()
            : 0.0;
        var effectiveRight = showRight
            ? (_dragRightWidth ?? prefs.rightInspectorWidth).clamp(
                TextReadingPrefs.minRightInspectorWidth,
                TextReadingPrefs.maxRightInspectorWidth,
              ).toDouble()
            : 0.0;
        if (showLeft && showRight) {
          final budget = math.max(
            TextReadingPrefs.minLeftSidebarWidth +
                TextReadingPrefs.minRightInspectorWidth,
            totalWidth - minCenter,
          );
          if (effectiveLeft + effectiveRight > budget) {
            final excess = (effectiveLeft + effectiveRight) - budget;
            final rightSlack =
                effectiveRight - TextReadingPrefs.minRightInspectorWidth;
            final leftSlack =
                effectiveLeft - TextReadingPrefs.minLeftSidebarWidth;
            final totalSlack = rightSlack + leftSlack;
            if (totalSlack > 0) {
              final takeRight = (excess * (rightSlack / totalSlack))
                  .clamp(0.0, rightSlack);
              final takeLeft = (excess - takeRight).clamp(0.0, leftSlack);
              effectiveRight -= takeRight;
              effectiveLeft -= takeLeft;
            }
          }
        } else if (showLeft) {
          final maxW = math.max(
            TextReadingPrefs.minLeftSidebarWidth,
            totalWidth - minCenter,
          );
          effectiveLeft = math.min(effectiveLeft, maxW);
        } else if (showRight) {
          final maxW = math.max(
            TextReadingPrefs.minRightInspectorWidth,
            totalWidth - minCenter,
          );
          effectiveRight = math.min(effectiveRight, maxW);
        }

        final maxLeftForDrag = math.min(
          TextReadingPrefs.maxLeftSidebarWidth,
          math.max(
            TextReadingPrefs.minLeftSidebarWidth,
            totalWidth - minCenter - (showRight ? effectiveRight : 0.0),
          ),
        );
        final maxRightForDrag = math.min(
          TextReadingPrefs.maxRightInspectorWidth,
          math.max(
            TextReadingPrefs.minRightInspectorWidth,
            totalWidth - minCenter - (showLeft ? effectiveLeft : 0.0),
          ),
        );

        void commitLeftWidth(double next) {
          final committed = next
              .clamp(TextReadingPrefs.minLeftSidebarWidth, maxLeftForDrag)
              .roundToDouble();
          setState(() {
            _dragLeftWidth = null;
            _resizingSidebar = false;
          });
          if ((committed - prefs.leftSidebarWidth).abs() >= 0.5) {
            widget.actions.onUpdateReadingPrefs(
              prefs.copyWith(leftSidebarWidth: committed),
            );
          }
        }

        void commitRightWidth(double next) {
          final committed = next
              .clamp(TextReadingPrefs.minRightInspectorWidth, maxRightForDrag)
              .roundToDouble();
          setState(() {
            _dragRightWidth = null;
            _resizingSidebar = false;
          });
          if ((committed - prefs.rightInspectorWidth).abs() >= 0.5) {
            widget.actions.onUpdateReadingPrefs(
              prefs.copyWith(rightInspectorWidth: committed),
            );
          }
        }

        return ColoredBox(
          key: const Key('text-studio-workbench'),
          color: c.bg,
          child: Stack(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showLeft)
                    TextStudioStorySidebar(
                      data: widget.data,
                      actions: widget.actions,
                      onOpenNewStory: _openNewStoryDialog,
                      onOpenNewStoryInFolder: (folderId) =>
                          _openNewStoryDialog(initialFolderId: folderId),
                      onModalOverlayChanged: _setModalOpen,
                      width: effectiveLeft,
                    ),
          Expanded(
            child: Column(
              children: [
                // 44px 顶栏（带绘制的 Container 在外侧，WindowHeaderDragSurface 垫于控件下层以放通空白区拖拽）
                Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: c.bg,
                    border: Border(bottom: BorderSide(color: c.border)),
                  ),
                  child: WindowHeaderDragSurface(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        12,
                        0,
                        showRight ? 12 : chromeReserve + 10,
                        0,
                      ),
                      child: Row(
                        spacing: 8,
                        children: [
                          // 左侧组占满全部剩余宽度，确保右侧工具按钮永远紧贴中栏右边缘
                          Expanded(
                            child: Row(
                              spacing: 8,
                              children: [
                                _ToolbarIconBtn(
                                  icon: Icons.view_sidebar_outlined,
                                  tooltip: l.textStudio_localStories,
                                  onTap: () => setState(() {
                                    _leftOpen = !_leftOpen;
                                    _zenMode = !_leftOpen && !_rightOpen;
                                  }),
                                ),
                                if (story != null) ...[
                                  if (widget.data.workbenchScope ==
                                      TextStudioWorkbenchScope.all)
                                    _StoryModePill(
                                      mode: story.mode,
                                      onTap: widget.actions.onToggleStoryMode,
                                    ),
                                  // 无边框纯内联标题编辑（与原型完全一致，无多余外框）
                                  Flexible(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minWidth: 80,
                                        maxWidth: 250,
                                      ),
                                      child: IntrinsicWidth(
                                        child: TextField(
                                          controller: _titleController,
                                          focusNode: _titleFocus,
                                          onSubmitted:
                                              widget.actions.onRenameStory,
                                          onEditingComplete: () => widget
                                              .actions
                                              .onRenameStory(
                                                _titleController.text,
                                              ),
                                          style: UiText.sans(
                                            13.5,
                                            weight: FontWeight.w600,
                                            color: c.ink,
                                          ),
                                          decoration: uiBareDecoration(),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: 5,
                                    children: [
                                      Container(
                                        width: 5,
                                        height: 5,
                                        decoration: BoxDecoration(
                                          color: c.faint,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      Text(
                                        l.textStudio_savedLocally,
                                        style: UiText.sans(11, color: c.faint),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (story != null &&
                              story.isThirdPartyEngine &&
                              (widget.actions.onBindStoryPersona != null ||
                                  widget.data.personas.isNotEmpty))
                            PopupMenuButton<String>(
                              key: const Key('text-studio-topbar-persona-btn'),
                              tooltip: widget.data.activePersona != null
                                  ? '当前主角：${widget.data.activePersona!.name}（点击切换）'
                                  : '绑定或管理角色与实体库',
                              color: c.raised,
                              onSelected: (val) {
                                if (val == '__create__') {
                                  _openPersonaQuickCreateDialog();
                                } else if (val == '__library__') {
                                  widget.actions.onOpenCharacterLibrary
                                      ?.call(widget.data.activePersona?.id);
                                } else if (val == '__clear__') {
                                  widget.actions.onBindStoryPersona?.call(
                                    story.id,
                                    null,
                                  );
                                } else {
                                  widget.actions.onBindStoryPersona?.call(
                                    story.id,
                                    val,
                                  );
                                }
                              },
                              itemBuilder: (_) => [
                                PopupMenuItem<String>(
                                  value: '__clear__',
                                  child: Text(
                                    '不绑定主角',
                                    style: UiText.sans(12, color: c.muted),
                                  ),
                                ),
                                for (final p in widget.data.personas.where(
                                  (e) => !e.isEntity,
                                ))
                                  PopupMenuItem<String>(
                                    value: p.id,
                                    child: Row(
                                      spacing: 8,
                                      children: [
                                        TextPersonaAvatar(
                                          persona: p,
                                          imageResolver:
                                              widget.data.visualImageResolver,
                                          size: 22,
                                          radius: 5,
                                        ),
                                        Expanded(
                                          child: Text(
                                            p.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: UiText.sans(
                                              12,
                                              weight: p.id == story.personaId
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                              color: c.ink,
                                            ),
                                          ),
                                        ),
                                        if (p.id == story.personaId)
                                          Container(
                                            width: 6,
                                            height: 6,
                                            decoration: BoxDecoration(
                                              color:
                                                  CharacterLibraryTone.leadDot(
                                                    c,
                                                  ),
                                              shape: BoxShape.circle,
                                            ),
                                          )
                                        else if (p.isDefault)
                                          Text(
                                            '默认',
                                            style: UiText.sans(
                                              10,
                                              color: c.faint,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                if (widget.actions.onOpenCharacterLibrary !=
                                        null ||
                                    widget.actions.onCreatePersona != null) ...[
                                  const PopupMenuDivider(),
                                  if (widget.actions.onOpenCharacterLibrary !=
                                      null)
                                    PopupMenuItem<String>(
                                      value: '__library__',
                                      child: Row(
                                        spacing: 6,
                                        children: [
                                          TextCodexIcon.personas(
                                            size: 15,
                                            color: c.ink,
                                          ),
                                          Text(
                                            '打开角色与实体库…',
                                            style: UiText.sans(
                                              12,
                                              weight: FontWeight.w500,
                                              color: c.ink,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  if (widget.actions.onCreatePersona != null)
                                    PopupMenuItem<String>(
                                      value: '__create__',
                                      child: Row(
                                        spacing: 6,
                                        children: [
                                          Icon(
                                            Icons.add,
                                            size: 14,
                                            color: c.muted,
                                          ),
                                          Text(
                                            '快速新建主角…',
                                            style: UiText.sans(
                                              12,
                                              color: c.muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ],
                              child: Container(
                                height: 26,
                                padding: EdgeInsets.fromLTRB(
                                  widget.data.activePersona != null ? 4 : 8,
                                  0,
                                  8,
                                  0,
                                ),
                                decoration: BoxDecoration(
                                  color: widget.data.activePersona != null
                                      ? CharacterLibraryTone.leadBg(c)
                                      : c.control,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: widget.data.activePersona != null
                                        ? CharacterLibraryTone.leadRim(c)
                                        : c.border,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  spacing: 5,
                                  children: [
                                    if (widget.data.activePersona != null)
                                      TextPersonaAvatar(
                                        persona: widget.data.activePersona!,
                                        imageResolver:
                                            widget.data.visualImageResolver,
                                        size: 18,
                                        radius: 4,
                                        borderColor:
                                            CharacterLibraryTone.leadRim(c),
                                      )
                                    else
                                      TextCodexIcon.personas(
                                        size: 13,
                                        color: c.muted,
                                      ),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 88,
                                      ),
                                      child: Text(
                                        widget.data.activePersona?.name ?? '主角',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: UiText.sans(
                                          11.5,
                                          weight: FontWeight.w500,
                                          color:
                                              widget.data.activePersona != null
                                              ? CharacterLibraryTone.leadFg(c)
                                              : c.muted,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          Builder(
                            builder: (btnCtx) => _ModelCapsuleTrigger(
                              active: widget.data.activeModel,
                              reasoningEffort:
                                  story?.params.reasoningEffort ?? 'auto',
                              open: _openPopover == _ToolbarPopover.model,
                              onTap: () => _toggleToolbarPopover(
                                _ToolbarPopover.model,
                                btnCtx,
                              ),
                            ),
                          ),
                          Builder(
                            builder: (btnCtx) => _ToolbarTextBtn(
                              label: 'Aa',
                              active:
                                  _openPopover == _ToolbarPopover.readingPrefs,
                              tooltip: l.textStudio_readingPrefsTitle,
                              onTap: () => _toggleToolbarPopover(
                                _ToolbarPopover.readingPrefs,
                                btnCtx,
                              ),
                            ),
                          ),
                          _ToolbarIconBtn(
                            icon: _zenMode
                                ? Icons.close_fullscreen
                                : Icons.open_in_full,
                            active: _zenMode,
                            tooltip: l.textStudio_zenMode,
                            onTap: _toggleZen,
                          ),
                          _ToolbarIconBtn(
                            icon: Icons.dock_outlined,
                            active: showRight,
                            tooltip: story?.isThirdPartyEngine == true
                                ? '动态面板 · 剧情与参数'
                                : l.textStudio_tabStatusMemory,
                            onTap: () => setState(() {
                              _rightOpen = !_rightOpen;
                              _zenMode = !_leftOpen && !_rightOpen;
                            }),
                          ),
                          if (widget.actions.onToggleAgent != null)
                            AgentToggleButton(
                              key: const Key('text-studio-agent-toggle'),
                              expanded: widget.data.agentOpen,
                              badge: widget.data.agentBadge,
                              tooltip: l.textStudio_agentToggleTooltip,
                              onPressed: widget.actions.onToggleAgent!,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),

                // 错误提示条
                if (widget.data.errorMessage case final err?)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    color: c.error.withValues(alpha: .12),
                    child: Row(
                      children: [
                        Icon(Icons.error_outline, size: 15, color: c.error),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _localizeError(context, err),
                            style: UiText.sans(12, color: c.error),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: widget.actions.onDismissError,
                          icon: Icon(Icons.close, size: 15, color: c.error),
                        ),
                      ],
                    ),
                  ),

                // 正文流 + 底部悬浮渐隐输入条
                Expanded(
                  child: story == null
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 12,
                            children: [
                              Text(
                                widget.data.workbenchScope ==
                                        TextStudioWorkbenchScope
                                            .officialNaiStoryOnly
                                    ? '还没有 NovelAI 官方小说续写，点击下方新建或导入 .story 开始创作'
                                    : l.textStudio_emptyStories,
                                style: UiText.sans(13, color: c.muted),
                              ),
                              UiChipButton(
                                primary: true,
                                onPressed: _openNewStoryDialog,
                                children: [
                                  const Icon(Icons.add, size: 15),
                                  Text(
                                    widget.data.workbenchScope ==
                                            TextStudioWorkbenchScope
                                                .officialNaiStoryOnly
                                        ? '新建 NovelAI 小说续写'
                                        : l.textStudio_newStoryTitle,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        )
                      : TextStoryCanvasFxStage(
                          storyId: story.id,
                          stageState: story.stageState,
                          enabled:
                              story.isThirdPartyEngine &&
                              widget.data.readingPrefs.enableStageFx,
                          pulseEvent: story.isThirdPartyEngine
                              ? widget.data.lastStagePulse
                              : null,
                          backdropLayer:
                              !story.isThirdPartyEngine ||
                                  widget.data.activeStageBackdrops.isEmpty
                              ? null
                              : TextStudioVisualBackdropLayer(
                                  storyId: story.id,
                                  snapshot: widget.data.visualStageLive,
                                  backdrops: widget.data.activeStageBackdrops,
                                  displayMode: widget
                                      .data
                                      .readingPrefs
                                      .visualStageMode,
                                  bgDim: widget.data.readingPrefs.visualBgDim,
                                  mediaRevision: widget.data.mediaRevision,
                                  imageResolver:
                                      widget.data.visualImageResolver,
                                ),
                          child: Stack(
                            children: [
                              // Z2：6+1 通用透明 PNG 实体舞台层（仅第三方 Pi 引擎启用，Clip.none 不裁切大倍率立绘与边光）
                              if (story.isThirdPartyEngine &&
                                  widget.data.activeStageEntities.isNotEmpty)
                                Positioned.fill(
                                  child: TextStudioVisualSpritesLayer(
                                    storyId: story.id,
                                    snapshot: widget.data.visualStageLive,
                                    entities: widget.data.activeStageEntities,
                                    backdrops: widget.data.activeStageBackdrops,
                                    displayMode: widget
                                        .data
                                        .readingPrefs
                                        .visualStageMode,
                                    livingMotion: widget
                                        .data
                                        .readingPrefs
                                        .visualLivingMotion,
                                    envTintStrength: widget
                                        .data
                                        .readingPrefs
                                        .visualEnvTint,
                                    mediaRevision: widget.data.mediaRevision,
                                    composerHeight: _composerDockHeight,
                                    imageResolver:
                                        widget.data.visualImageResolver,
                                  ),
                                ),
                              Positioned.fill(
                                child: Listener(
                                  onPointerSignal: (event) {
                                    if (event is PointerScrollEvent &&
                                        event.scrollDelta.dy < 0) {
                                      _detachFollowBottom();
                                    }
                                  },
                                  child: NotificationListener<ScrollNotification>(
                                    onNotification: _onStoryScrollNotification,
                                    child: NotificationListener<ScrollMetricsNotification>(
                                      onNotification: (notification) {
                                        if (notification.depth != 0) {
                                          return false;
                                        }
                                        _updateScrollToBottom(
                                          notification.metrics,
                                        );
                                        if (_followBottom &&
                                            !_programmaticScroll &&
                                            !_animatingToBottom &&
                                            notification.metrics.extentAfter >
                                                0.5) {
                                          _scheduleFollowBottom();
                                        }
                                        return false;
                                      },
                                      child: ListView(
                                    key: const Key('text-studio-story-scroll'),
                                    controller: _scrollController,
                                    padding: EdgeInsets.fromLTRB(
                                      36,
                                      32,
                                      36,
                                      _composerDockHeight + 24,
                                    ),
                                    children: [
                                Center(
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth:
                                          widget.data.readingPrefs.columnWidth,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        _buildStoryCanvasHeader(context, story),
                                        const SizedBox(height: 18),
                                        for (var i = 0;
                                            i < story.blocks.length;
                                            i++) ...[
                                          if (!story.blocks[i].source.isOoc ||
                                              widget.data.readingPrefs
                                                  .showOocBlocks)
                                            TextStudioStoryBlockCard(
                                              key: ValueKey(story.blocks[i].id),
                                              block: story.blocks[i],
                                              storyId: story.id,
                                              regexRules:
                                                  story.isThirdPartyEngine
                                                  ? widget.data.regexRules
                                                  : const [],
                                              isAdventure:
                                                  story.mode ==
                                                  TextStoryMode.adventure,
                                              isThirdPartyEngine:
                                                  story.isThirdPartyEngine,
                                              isLast:
                                                  i == story.blocks.length - 1,
                                              isStreamingThis:
                                                  widget.data.generating &&
                                                  i == story.blocks.length - 1,
                                              prefs: widget.data.readingPrefs,
                                              activePersona:
                                                  story.isThirdPartyEngine
                                                  ? widget.data.activePersona
                                                  : null,
                                              liveThinkingText:
                                                  story.isThirdPartyEngine &&
                                                      widget.data.generating &&
                                                      i ==
                                                          story.blocks.length -
                                                              1
                                                  ? widget.data.thinkingText
                                                  : '',
                                              liveThinkingCompleted:
                                                  widget.data.thinkingCompleted,
                                              liveToolSteps:
                                                  story.isThirdPartyEngine &&
                                                      widget.data.generating &&
                                                      i ==
                                                          story.blocks.length -
                                                              1
                                                  ? widget.data.activeToolSteps
                                                  : const [],
                                              activeLorebooks: widget
                                                  .data
                                                  .lorebooks
                                                  .where(
                                                    (e) =>
                                                        e.appliesToStory(story),
                                                  )
                                                  .toList(),
                                              onCycleBranch: (d) =>
                                                  widget.actions.onCycleBranch(
                                                    story.blocks[i].id,
                                                    d,
                                                  ),
                                              onEditBlock: (text) =>
                                                  widget.actions.onEditBlock(
                                                    story.blocks[i].id,
                                                    text,
                                                  ),
                                              onEditAndResendBlock:
                                                  widget
                                                          .actions
                                                          .onEditAndResendBlock ==
                                                      null
                                                  ? null
                                                  : (text) {
                                                      _engageFollowBottom(
                                                        animate: true,
                                                      );
                                                      widget
                                                          .actions
                                                          .onEditAndResendBlock!(
                                                        story.blocks[i].id,
                                                        text,
                                                      );
                                                    },
                                              onRetryThis:
                                                  i == story.blocks.length - 1 &&
                                                      (story.blocks[i].source ==
                                                              TextBlockSource
                                                                  .ai ||
                                                          story
                                                                  .blocks[i]
                                                                  .source ==
                                                              TextBlockSource
                                                                  .oocAi)
                                                  ? () {
                                                      _engageFollowBottom(
                                                        animate: true,
                                                      );
                                                      widget.actions.onRetryLast();
                                                    }
                                                  : null,
                                              onRewindHere: () => widget.actions
                                                  .onRewindToBlock(
                                                    story.blocks[i].id,
                                                  ),
                                              onForkHere:
                                                  story.isThirdPartyEngine &&
                                                      widget.actions
                                                              .onForkStoryFromBlock !=
                                                          null
                                                  ? () =>
                                                        _openForkConfirmDialog(
                                                          story,
                                                          story.blocks[i],
                                                          i,
                                                        )
                                                  : null,
                                              onAttachImage: () => widget
                                                  .actions
                                                  .onAttachImageToBlock(
                                                    story.blocks[i].id,
                                                  ),
                                              onToggleIllusCollapsed: () =>
                                                  widget.actions
                                                      .onToggleIllusCollapsed(
                                                        story.blocks[i].id,
                                                      ),
                                              onRemoveIllus: () => widget
                                                  .actions
                                                  .onRemoveIllus(
                                                    story.blocks[i].id,
                                                  ),
                                              onSendToImage: () => widget
                                                  .actions
                                                  .onSendBlockToImageStudio(
                                                    story.blocks[i].id,
                                                  ),
                                              onTapLoreKeyword: (entry) {
                                                setState(() {
                                                  _rightOpen = true;
                                                  _highlightedLoreId = entry.id;
                                                });
                                              },
                                              onStageAudioCue:
                                                  !story.isThirdPartyEngine ||
                                                      widget.actions
                                                              .onStageAudioCue ==
                                                          null
                                                  ? null
                                                  : (
                                                      op, {
                                                      required isReplay,
                                                    }) => widget
                                                        .actions
                                                        .onStageAudioCue!(
                                                      story.blocks[i].id,
                                                      op,
                                                      isReplay: isReplay,
                                                    ),
                                              hasVisualAssets:
                                                  story.isThirdPartyEngine &&
                                                  widget
                                                      .data
                                                      .activeHasVisualStageAssets &&
                                                  widget
                                                          .data
                                                          .readingPrefs
                                                          .visualStageMode !=
                                                      TextStageVisualDisplayMode
                                                          .off,
                                              onStageVisualCue:
                                                  !story.isThirdPartyEngine ||
                                                      widget
                                                              .actions
                                                              .onStageVisualCue ==
                                                          null
                                                  ? null
                                                  : (
                                                      op, {
                                                      required isReplay,
                                                    }) => widget
                                                        .actions
                                                        .onStageVisualCue!(
                                                      story.blocks[i].id,
                                                      op,
                                                      isReplay: isReplay,
                                                    ),
                                              onInspectVisualOp:
                                                  !story.isThirdPartyEngine ||
                                                      widget
                                                              .actions
                                                              .onInspectVisualTimeline ==
                                                          null
                                                  ? null
                                                  : (opIndex) => widget
                                                        .actions
                                                        .onInspectVisualTimeline!(
                                                      story.blocks[i].id,
                                                      opIndex,
                                                    ),
                                              onBeginReplay:
                                                  !story.isThirdPartyEngine ||
                                                      widget
                                                              .actions
                                                              .onBeginBlockReplay ==
                                                          null
                                                  ? null
                                                  : () => widget
                                                        .actions
                                                        .onBeginBlockReplay!(
                                                      story.blocks[i].id,
                                                    ),
                                            ),
                                          if (story.isThirdPartyEngine)
                                            for (final cp in story.compactions)
                                              if (cp.upToBlockId ==
                                                  story.blocks[i].id)
                                                _CompactionCheckpointDivider(
                                                  key: Key(
                                                    'text-studio-compaction-divider-${cp.id}',
                                                  ),
                                                  checkpoint: cp,
                                                  onViewEdit: () =>
                                                      _openCompactionSummaryDialog(
                                                        cp,
                                                      ),
                                                  onUndo: () => widget
                                                      .actions
                                                      .onUndoCompaction
                                                      ?.call(cp.id),
                                                ),
                                        ],
                                        if (widget.data.generationError
                                            case final genErr?)
                                          _buildGenerationErrorCard(
                                            context,
                                            genErr,
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                  ],
                                  ),
                                ),
                                ),
                                ),
                              ),

                              // 历史舞台回看提示条（仅第三方 Pi 故事且用户回看历史舞台瞬间时出现，一键恢复最新）
                              if (story.isThirdPartyEngine &&
                                  widget.data.visualStageRewinding &&
                                  widget.actions.onResumeLiveVisualStage !=
                                      null)
                                Positioned(
                                  top: 12,
                                  left: 0,
                                  right: 0,
                                  child: Center(
                                    child: Container(
                                      key: const Key(
                                        'text-studio-visual-rewind-banner',
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: c.raised.withValues(alpha: 0.92),
                                        borderRadius: BorderRadius.circular(999),
                                        border: Border.all(color: c.border),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        spacing: 8,
                                        children: [
                                          Icon(
                                            Icons.history_rounded,
                                            size: 13,
                                            color: c.muted,
                                          ),
                                          Text(
                                            '正在回看历史舞台',
                                            style: UiText.sans(
                                              11.5,
                                              color: c.ink,
                                            ),
                                          ),
                                          InkWell(
                                            key: const Key(
                                              'text-studio-visual-rewind-resume-btn',
                                            ),
                                            onTap: widget
                                                .actions
                                                .onResumeLiveVisualStage,
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: c.accent.withValues(
                                                  alpha: 0.16,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                              child: Text(
                                                '恢复当前',
                                                style: UiText.sans(
                                                  11,
                                                  weight: FontWeight.w600,
                                                  color: c.accent,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),

                              // 底部磨砂悬浮输入岛（外层透明让背景氛围全高无缝打通至窗口底沿）
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: _FloatingDockSizeObserver(
                                    onHeightChanged: (h) {
                                      if ((h - _composerDockHeight).abs() > 1 &&
                                          mounted) {
                                        setState(() => _composerDockHeight = h);
                                        if (_followBottom) {
                                          _scheduleFollowBottom();
                                        }
                                      }
                                    },
                                    child: TextStudioComposerDock(
                                      data: widget.data,
                                      actions: widget.actions,
                                      onOpenContextModal: _openContextDialog,
                                      externalFillNotifier:
                                          _composerFillNotifier,
                                      showScrollToBottom: _showScrollToBottom,
                                      onScrollToBottom: _scrollToBottom,
                                      onUserSubmit: () =>
                                          _engageFollowBottom(animate: true),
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
          ),
          if (showRight)
            TextStudioInspector(
              data: widget.data,
              actions: widget.actions,
              width: effectiveRight,
              highlightedLoreId: _highlightedLoreId,
              topChromeHeight: chromeReserve > 0
                  ? WindowChromeScope.heightOf(context)
                  : 0,
              sceneViewportBuilder: widget.sceneViewportBuilder,
              activeSceneId: activeScene?.id,
              scenePoppedOut: _scenePoppedOut,
              scenePaused: _scenePaused,
              hiddenForModal: hiddenForModal,
              onSelectScene: (id) => setState(() => _activeSceneId = id),
              onToggleScenePopout: (popped) =>
                  setState(() => _scenePoppedOut = popped),
              onToggleScenePaused: () =>
                  setState(() => _scenePaused = !_scenePaused),
              onFillComposer: _fillComposerFromScene,
              onModalOverlayChanged: _setModalOpen,
            ),
                ],
              ),
              if (showLeft)
                Positioned(
                  left: effectiveLeft - 4,
                  top: 0,
                  bottom: 0,
                  width: 8,
                  child: _SidebarResizeDivider(
                    key: const Key('text-studio-left-resize-handle'),
                    tooltip: l.textStudio_sidebarResizeTooltip,
                    onDragStart: () => setState(() {
                      _resizingSidebar = true;
                      _dragLeftWidth = effectiveLeft;
                    }),
                    onDragDelta: (dx) => setState(() {
                      final base = _dragLeftWidth ?? effectiveLeft;
                      _dragLeftWidth = (base + dx)
                          .clamp(
                            TextReadingPrefs.minLeftSidebarWidth,
                            maxLeftForDrag,
                          )
                          .toDouble();
                    }),
                    onDragEnd: () =>
                        commitLeftWidth(_dragLeftWidth ?? effectiveLeft),
                    onDoubleTap: () => commitLeftWidth(
                      TextReadingPrefs.defaultLeftSidebarWidth,
                    ),
                  ),
                ),
              if (showRight)
                Positioned(
                  right: effectiveRight - 4,
                  top: 0,
                  bottom: 0,
                  width: 8,
                  child: _SidebarResizeDivider(
                    key: const Key('text-studio-right-resize-handle'),
                    tooltip: l.textStudio_sidebarResizeTooltip,
                    onDragStart: () => setState(() {
                      _resizingSidebar = true;
                      _dragRightWidth = effectiveRight;
                    }),
                    onDragDelta: (dx) => setState(() {
                      final base = _dragRightWidth ?? effectiveRight;
                      _dragRightWidth = (base - dx)
                          .clamp(
                            TextReadingPrefs.minRightInspectorWidth,
                            maxRightForDrag,
                          )
                          .toDouble();
                    }),
                    onDragEnd: () =>
                        commitRightWidth(_dragRightWidth ?? effectiveRight),
                    onDoubleTap: () => commitRightWidth(
                      TextReadingPrefs.defaultRightInspectorWidth,
                    ),
                  ),
                ),
              if (_scenePoppedOut && activeScene != null)
                _StoryScenePopoutWindow(
                  bounds: constraints.biggest,
                  offset: _popoutOffset,
                  size: _popoutSize,
                  sceneCards: sceneCards,
                  activeCard: activeScene,
                  generating: widget.data.generating,
                  paused: _scenePaused,
                  hiddenForModal: hiddenForModal,
                  viewportBuilder: widget.sceneViewportBuilder,
                  onMoveDelta: (delta) => setState(() {
                    final bounds = constraints.biggest;
                    final maxW = math.max(
                      360.0,
                      math.min(1080.0, bounds.width - 24),
                    );
                    final maxH = math.max(
                      260.0,
                      math.min(760.0, bounds.height - 24),
                    );
                    final w = _popoutSize.width.clamp(
                      math.min(440.0, maxW),
                      maxW,
                    );
                    final h = _popoutSize.height.clamp(
                      math.min(300.0, maxH),
                      maxH,
                    );
                    final maxLeft = math.max(8.0, bounds.width - w - 8);
                    final maxTop = math.max(8.0, bounds.height - h - 8);
                    _popoutOffset = Offset(
                      (_popoutOffset.dx.clamp(8.0, maxLeft) + delta.dx)
                          .clamp(8.0, maxLeft)
                          .toDouble(),
                      (_popoutOffset.dy.clamp(8.0, maxTop) + delta.dy)
                          .clamp(8.0, maxTop)
                          .toDouble(),
                    );
                  }),
                  onResizeDelta: (delta) => setState(() {
                    final bounds = constraints.biggest;
                    final maxW = math.max(
                      360.0,
                      math.min(1080.0, bounds.width - 24),
                    );
                    final maxH = math.max(
                      260.0,
                      math.min(760.0, bounds.height - 24),
                    );
                    final minW = math.min(440.0, maxW);
                    final minH = math.min(300.0, maxH);
                    final nextW = (_popoutSize.width.clamp(minW, maxW) + delta.dx)
                        .clamp(minW, maxW)
                        .toDouble();
                    final nextH = (_popoutSize.height.clamp(minH, maxH) + delta.dy)
                        .clamp(minH, maxH)
                        .toDouble();
                    _popoutSize = Size(nextW, nextH);
                    final maxLeft = math.max(8.0, bounds.width - nextW - 8);
                    final maxTop = math.max(8.0, bounds.height - nextH - 8);
                    _popoutOffset = Offset(
                      _popoutOffset.dx.clamp(8.0, maxLeft).toDouble(),
                      _popoutOffset.dy.clamp(8.0, maxTop).toDouble(),
                    );
                  }),
                  onSelectScene: (id) => setState(() => _activeSceneId = id),
                  onDockBack: () => setState(() => _scenePoppedOut = false),
                  onTogglePaused: () =>
                      setState(() => _scenePaused = !_scenePaused),
                  onRollback:
                      activeScene.canRollbackScene &&
                          widget.actions.onRollbackBoardScene != null
                      ? () => widget.actions.onRollbackBoardScene!(activeScene.id)
                      : null,
                  onSetState: (patch) =>
                      widget.actions.onPatchBoardCardState?.call(
                        activeScene.id,
                        patch,
                      ),
                  onSendAction: (text, mode) =>
                      widget.actions.onSendSceneAction?.call(text, mode),
                  onFillInput: _fillComposerFromScene,
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStoryCanvasHeader(BuildContext context, TextStory story) {
    return _StoryCanvasBookHeader(
      key: ValueKey('story-book-header-${story.id}'),
      story: story,
      onUpdateSubtitle: widget.actions.onUpdateSubtitle,
    );
  }

  Future<void> _openPresetDialog({
    TextSamplingPreset? editing,
    required TextStoryEngine engine,
  }) async {
    final l = context.l10n;
    final c = context.ui;
    final targetEngine = editing?.engine ?? engine;
    final isPi = targetEngine == TextStoryEngine.thirdParty;
    final activeStory = widget.data.activeStory;
    final base =
        editing?.params ??
        (activeStory?.engine == targetEngine
            ? activeStory!.params
            : (isPi
                  ? TextGenerationParams.piBalanced
                  : TextGenerationParams.defaultPreset));
    final activeModel = widget.data.activeModel;
    final maxTokensLimit = activeModel.isOfficialNai
        ? activeModel.effectiveMaxOutputTokensLimit
        : 6144;
    final nameCtrl = TextEditingController(text: editing?.name ?? '');
    final descCtrl = TextEditingController(text: editing?.description ?? '');
    final prefixCtrl = TextEditingController(text: base.systemPromptPrefix);
    final sysCtrl = TextEditingController(text: base.systemPrompt);
    var temperature = base.temperature;
    var topP = base.topP;
    var maxTokens = base.maxTokens.clamp(80, maxTokensLimit);
    var keepThinkingHistory = base.keepThinkingHistory;
    var autoCompact = base.autoCompact;
    var autoCompactThreshold = base.autoCompactThreshold.clamp(0.55, 0.95);
    var reasoningEffort = base.reasoningEffort.isEmpty
        ? 'auto'
        : base.reasoningEffort;

    const piEfforts = <String>[
      'auto',
      'none',
      'minimal',
      'low',
      'medium',
      'high',
      'xhigh',
      'max',
    ];

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Dialog(
          backgroundColor: c.raised,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: c.border),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 660),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: c.border)),
                  ),
                  child: Row(
                    spacing: 8,
                    children: [
                      TextStoryEngineBadge(
                        engine: targetEngine,
                        forcePiIcon: true,
                        size: 14,
                        color: c.muted,
                      ),
                      Text(
                        editing == null
                            ? l.textStudio_newPresetTitle
                            : l.textStudio_editPresetTitle,
                        style: UiText.sans(
                          14,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                      Text(
                        '· ${isPi ? l.textStudio_engineThirdParty : l.textStudio_engineOfficial}',
                        style: UiText.sans(11.5, color: c.faint),
                      ),
                      const Spacer(),
                      _ToolbarIconBtn(
                        icon: Icons.close,
                        tooltip: l.common_close,
                        onTap: () => Navigator.pop(ctx, false),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 5,
                          children: [
                            Text(
                              l.textStudio_presetNameLabel,
                              style: UiText.sans(11.5, color: c.muted),
                            ),
                            TextStudioInputField(
                              controller: nameCtrl,
                              hint: l.textStudio_presetNameHint,
                              autofocus: true,
                            ),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 5,
                          children: [
                            Text(
                              l.textStudio_presetDescLabel,
                              style: UiText.sans(11.5, color: c.muted),
                            ),
                            TextStudioInputField(
                              controller: descCtrl,
                              hint: l.textStudio_presetDescHint,
                              minLines: 2,
                              maxLines: 3,
                            ),
                          ],
                        ),
                        if (isPi) ...[
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 5,
                            children: [
                              Text(
                                l.textStudio_presetSystemPrefixLabel,
                                style: UiText.sans(11.5, color: c.muted),
                              ),
                              TextStudioInputField(
                                controller: prefixCtrl,
                                hint: l.textStudio_presetSystemPrefixHint,
                                minLines: 2,
                                maxLines: 4,
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 5,
                            children: [
                              Text(
                                l.textStudio_systemPrompt,
                                style: UiText.sans(11.5, color: c.muted),
                              ),
                              TextStudioInputField(
                                controller: sysCtrl,
                                minLines: 2,
                                maxLines: 4,
                              ),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: c.page,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: c.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 10,
                              children: [
                                MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => setDialogState(
                                      () => keepThinkingHistory =
                                          !keepThinkingHistory,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      spacing: 3,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                l.textStudio_keepThinkingToggle,
                                                style: UiText.sans(
                                                  12,
                                                  weight: FontWeight.w500,
                                                  color: c.ink,
                                                ),
                                              ),
                                            ),
                                            UiSwitch(
                                              value: keepThinkingHistory,
                                            ),
                                          ],
                                        ),
                                        Text(
                                          l.textStudio_keepThinkingHint,
                                          style: UiText.sans(
                                            10.5,
                                            color: c.faint,
                                            height: 1.45,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Divider(height: 1, color: c.border),
                                MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => setDialogState(
                                      () => autoCompact = !autoCompact,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      spacing: 3,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                l.textStudio_autoCompactToggle,
                                                style: UiText.sans(
                                                  12,
                                                  weight: FontWeight.w500,
                                                  color: c.ink,
                                                ),
                                              ),
                                            ),
                                            UiSwitch(value: autoCompact),
                                          ],
                                        ),
                                        Text(
                                          l.textStudio_autoCompactHint,
                                          style: UiText.sans(
                                            10.5,
                                            color: c.faint,
                                            height: 1.45,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                if (autoCompact)
                                  _DialogSliderRow(
                                    label: 'Threshold',
                                    valueText:
                                        '${(autoCompactThreshold * 100).round()}%',
                                    value: autoCompactThreshold,
                                    min: 0.60,
                                    max: 0.95,
                                    onChanged: (v) => setDialogState(
                                      () => autoCompactThreshold =
                                          (v * 20).round() / 20.0,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 6,
                            children: [
                              Text(
                                l.textStudio_reasoningEffortTitle,
                                style: UiText.sans(11.5, color: c.muted),
                              ),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final effort in piEfforts)
                                    MouseRegion(
                                      cursor: SystemMouseCursors.click,
                                      child: GestureDetector(
                                        onTap: () => setDialogState(
                                          () => reasoningEffort = effort,
                                        ),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 9,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: reasoningEffort == effort
                                                ? c.ink.withValues(alpha: .10)
                                                : c.page,
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                            border: Border.all(
                                              color: reasoningEffort == effort
                                                  ? c.ink
                                                  : c.border,
                                            ),
                                          ),
                                          child: Text(
                                            effort == 'auto'
                                                ? l.textStudio_reasoningAuto
                                                : effort,
                                            style: UiText.mono(
                                              11,
                                              weight: reasoningEffort == effort
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                              color: reasoningEffort == effort
                                                  ? c.ink
                                                  : c.muted,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              Text(
                                l.textStudio_reasoningEffortHint,
                                style: UiText.sans(10.5, color: c.faint),
                              ),
                            ],
                          ),
                        ] else ...[
                          _DialogSliderRow(
                            label: 'Temperature',
                            valueText: temperature.toStringAsFixed(2),
                            value: temperature,
                            min: 0.1,
                            max: 1.8,
                            onChanged: (v) =>
                                setDialogState(() => temperature = v),
                          ),
                          _DialogSliderRow(
                            label: 'Top P',
                            valueText: topP.toStringAsFixed(2),
                            value: topP,
                            min: 0.1,
                            max: 1.0,
                            onChanged: (v) => setDialogState(() => topP = v),
                          ),
                          _DialogSliderRow(
                            label: 'Max Tokens',
                            valueText: '$maxTokens',
                            value: maxTokens.toDouble(),
                            min: 80,
                            max: maxTokensLimit.toDouble(),
                            onChanged: (v) => setDialogState(
                              () => maxTokens = ((v / 32).round() * 32).clamp(
                                80,
                                maxTokensLimit,
                              ),
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 5,
                            children: [
                              Text(
                                l.textStudio_systemPrompt,
                                style: UiText.sans(11.5, color: c.muted),
                              ),
                              TextStudioInputField(
                                controller: sysCtrl,
                                minLines: 2,
                                maxLines: 4,
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: c.border)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    spacing: 8,
                    children: [
                      UiChipButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        children: [Text(l.common_cancel)],
                      ),
                      UiChipButton(
                        primary: true,
                        onPressed: () => Navigator.pop(ctx, true),
                        children: [Text(l.common_confirm)],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (saved == true && nameCtrl.text.trim().isNotEmpty) {
      final params = isPi
          ? base.copyWith(
              systemPromptPrefix: prefixCtrl.text.trim(),
              systemPrompt: sysCtrl.text.trim(),
              keepThinkingHistory: keepThinkingHistory,
              autoCompact: autoCompact,
              autoCompactThreshold: double.parse(
                autoCompactThreshold.toStringAsFixed(2),
              ),
              reasoningEffort: reasoningEffort,
            )
          : base.copyWith(
              temperature: double.parse(temperature.toStringAsFixed(2)),
              topP: double.parse(topP.toStringAsFixed(2)),
              maxTokens: maxTokens,
              systemPrompt: sysCtrl.text.trim(),
            );
      widget.actions.onSaveCustomPreset?.call(
        id: editing?.id,
        name: nameCtrl.text.trim(),
        description: descCtrl.text.trim(),
        params: params,
        engine: targetEngine,
      );
    }
    nameCtrl.dispose();
    descCtrl.dispose();
    prefixCtrl.dispose();
    sysCtrl.dispose();
  }

  Future<void> _openScenarioDialog({TextScenarioTemplate? editing}) async {
    final l = context.l10n;
    final c = context.ui;
    final activeStory = widget.data.activeStory;
    var mode = editing?.mode ?? TextStoryMode.adventure;
    var engineScope = editing == null
        ? 'both'
        : (editing.supportsOfficialNai && editing.supportsThirdParty
              ? 'both'
              : (editing.supportsThirdParty ? 'thirdParty' : 'officialNai'));
    final titleCtrl = TextEditingController(text: editing?.title ?? '');
    final descCtrl = TextEditingController(text: editing?.description ?? '');
    final genreCtrl = TextEditingController(text: editing?.genre ?? '');
    final tagsCtrl = TextEditingController(text: editing?.tags ?? '');
    final openingCtrl = TextEditingController(text: editing?.opening ?? '');
    final memoryCtrl = TextEditingController(text: editing?.memory ?? '');
    final noteCtrl = TextEditingController(text: editing?.authorsNote ?? '');
    final blueprintCtrl = TextEditingController(
      text: editing?.boardBlueprint ?? '',
    );
    final locCtrl = TextEditingController(
      text: editing?.adventureNotes.location ?? '',
    );
    final itemsCtrl = TextEditingController(
      text: (editing?.adventureNotes.items ?? const []).join(', '),
    );

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final supportsNai =
              engineScope == 'both' || engineScope == 'officialNai';
          final supportsPi =
              engineScope == 'both' || engineScope == 'thirdParty';
          return Dialog(
            backgroundColor: c.raised,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: c.border),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540, maxHeight: 700),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: c.border)),
                    ),
                    child: Row(
                      children: [
                        Text(
                          editing == null
                              ? l.textStudio_newScenarioTitle
                              : l.textStudio_editScenarioTitle,
                          style: UiText.sans(
                            14,
                            weight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                        const Spacer(),
                        if (editing == null && activeStory != null)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: UiChipButton(
                              height: 26,
                              onPressed: () {
                                setDialogState(() {
                                  mode = activeStory.mode;
                                  titleCtrl.text = activeStory.title;
                                  if (descCtrl.text.trim().isEmpty) {
                                    descCtrl.text =
                                        activeStory.memory.isNotEmpty
                                        ? (activeStory.memory.length > 48
                                              ? '${activeStory.memory.substring(0, 48)}…'
                                              : activeStory.memory)
                                        : activeStory.title;
                                  }
                                  genreCtrl.text = activeStory.genre;
                                  tagsCtrl.text = activeStory.tags;
                                  memoryCtrl.text = activeStory.memory;
                                  noteCtrl.text = activeStory.authorsNote;
                                  openingCtrl.text =
                                      activeStory.blocks.isNotEmpty
                                      ? activeStory.blocks.first.activeText
                                      : '';
                                  locCtrl.text =
                                      activeStory.adventureNotes.location;
                                  itemsCtrl.text = activeStory
                                      .adventureNotes
                                      .items
                                      .join(', ');
                                  if (activeStory.isThirdPartyEngine &&
                                      activeStory.boardCards.isNotEmpty &&
                                      blueprintCtrl.text.trim().isEmpty) {
                                    blueprintCtrl.text = activeStory.boardCards
                                        .map((card) => card.title)
                                        .where((t) => t.trim().isNotEmpty)
                                        .join(' / ');
                                  }
                                });
                              },
                              children: [
                                Text(l.textStudio_fillFromCurrentStory),
                              ],
                            ),
                          ),
                        _ToolbarIconBtn(
                          icon: Icons.close,
                          tooltip: l.common_close,
                          onTap: () => Navigator.pop(ctx, false),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 12,
                        children: [
                          Row(
                            spacing: 10,
                            children: [
                              Expanded(
                                child: _ModeChoiceCard(
                                  selected: mode == TextStoryMode.adventure,
                                  accentColor: c.ink,
                                  title: l.textStudio_modeAdventure,
                                  badge: 'Do / Say',
                                  description: l.textStudio_modeAdventureDesc,
                                  onTap: () => setDialogState(
                                    () => mode = TextStoryMode.adventure,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: _ModeChoiceCard(
                                  selected: mode == TextStoryMode.story,
                                  accentColor: c.ink,
                                  title: l.textStudio_modeStory,
                                  badge: 'Story',
                                  description: l.textStudio_modeStoryDesc,
                                  onTap: () => setDialogState(
                                    () => mode = TextStoryMode.story,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 5,
                            children: [
                              Text(
                                l.textStudio_scenarioEnginesLabel,
                                style: UiText.sans(11.5, color: c.muted),
                              ),
                              UiSegmented<String>(
                                values: const [
                                  'both',
                                  'thirdParty',
                                  'officialNai',
                                ],
                                selected: engineScope,
                                height: 30,
                                itemPadding: 10,
                                labelOf: (v) => switch (v) {
                                  'thirdParty' => l.textStudio_engineThirdParty,
                                  'officialNai' => l.textStudio_engineOfficial,
                                  _ => l.textStudio_scenarioEngineBoth,
                                },
                                onChanged: (v) =>
                                    setDialogState(() => engineScope = v),
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 5,
                            children: [
                              Text(
                                l.textStudio_storyTitleLabel,
                                style: UiText.sans(11.5, color: c.muted),
                              ),
                              TextStudioInputField(
                                controller: titleCtrl,
                                hint: l.textStudio_storyTitleHint,
                                autofocus: true,
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 5,
                            children: [
                              Text(
                                l.textStudio_presetDescLabel,
                                style: UiText.sans(11.5, color: c.muted),
                              ),
                              TextStudioInputField(
                                controller: descCtrl,
                                hint: l.textStudio_scenarioDescHint,
                                minLines: 2,
                                maxLines: 3,
                              ),
                            ],
                          ),
                          if (supportsNai)
                            Row(
                              spacing: 10,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 5,
                                    children: [
                                      Text(
                                        l.textStudio_genre,
                                        style: UiText.sans(
                                          11.5,
                                          color: c.muted,
                                        ),
                                      ),
                                      TextStudioInputField(
                                        controller: genreCtrl,
                                      ),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 5,
                                    children: [
                                      Text(
                                        l.textStudio_tags,
                                        style: UiText.sans(
                                          11.5,
                                          color: c.muted,
                                        ),
                                      ),
                                      TextStudioInputField(
                                        controller: tagsCtrl,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 5,
                            children: [
                              Text(
                                l.textStudio_openingLabel,
                                style: UiText.sans(11.5, color: c.muted),
                              ),
                              TextStudioInputField(
                                controller: openingCtrl,
                                hint: l.textStudio_openingHint,
                                minLines: 3,
                                maxLines: 5,
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 5,
                            children: [
                              Text(
                                l.textStudio_memoryTitle,
                                style: UiText.sans(11.5, color: c.muted),
                              ),
                              TextStudioInputField(
                                controller: memoryCtrl,
                                minLines: 2,
                                maxLines: 4,
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 5,
                            children: [
                              Text(
                                l.textStudio_authorsNoteTitle,
                                style: UiText.sans(11.5, color: c.muted),
                              ),
                              TextStudioInputField(
                                controller: noteCtrl,
                                minLines: 2,
                                maxLines: 3,
                              ),
                            ],
                          ),
                          if (supportsPi)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 5,
                              children: [
                                Text(
                                  l.textStudio_scenarioBoardBlueprintLabel,
                                  style: UiText.sans(11.5, color: c.muted),
                                ),
                                TextStudioInputField(
                                  controller: blueprintCtrl,
                                  hint: l.textStudio_scenarioBoardBlueprintHint,
                                  minLines: 2,
                                  maxLines: 3,
                                ),
                              ],
                            ),
                          if (supportsNai && mode == TextStoryMode.adventure)
                            Row(
                              spacing: 10,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 5,
                                    children: [
                                      Text(
                                        l.textStudio_location,
                                        style: UiText.sans(
                                          11.5,
                                          color: c.muted,
                                        ),
                                      ),
                                      TextStudioInputField(controller: locCtrl),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 5,
                                    children: [
                                      Text(
                                        l.textStudio_inventory,
                                        style: UiText.sans(
                                          11.5,
                                          color: c.muted,
                                        ),
                                      ),
                                      TextStudioInputField(
                                        controller: itemsCtrl,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: c.border)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      spacing: 8,
                      children: [
                        UiChipButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          children: [Text(l.common_cancel)],
                        ),
                        UiChipButton(
                          primary: true,
                          onPressed: () => Navigator.pop(ctx, true),
                          children: [Text(l.common_confirm)],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (saved == true && titleCtrl.text.trim().isNotEmpty) {
      final parsedItems = itemsCtrl.text
          .split(RegExp(r'[,，]'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final selectedEngines = switch (engineScope) {
        'thirdParty' => const [TextStoryEngine.thirdParty],
        'officialNai' => const [TextStoryEngine.officialNai],
        _ => const [TextStoryEngine.officialNai, TextStoryEngine.thirdParty],
      };
      widget.actions.onSaveCustomScenario?.call(
        id: editing?.id,
        mode: mode,
        title: titleCtrl.text.trim(),
        description: descCtrl.text.trim().isNotEmpty
            ? descCtrl.text.trim()
            : titleCtrl.text.trim(),
        genre: genreCtrl.text.trim(),
        tags: tagsCtrl.text.trim(),
        memory: memoryCtrl.text.trim(),
        authorsNote: noteCtrl.text.trim(),
        opening: openingCtrl.text.trim(),
        adventureNotes: mode == TextStoryMode.adventure
            ? TextAdventureNotes(
                location: locCtrl.text.trim(),
                statuses: editing?.adventureNotes.statuses ?? const [],
                items: parsedItems,
              )
            : const TextAdventureNotes(),
        supportedEngines: selectedEngines,
        boardBlueprint: blueprintCtrl.text.trim(),
      );
    }
    titleCtrl.dispose();
    descCtrl.dispose();
    genreCtrl.dispose();
    tagsCtrl.dispose();
    openingCtrl.dispose();
    memoryCtrl.dispose();
    noteCtrl.dispose();
    blueprintCtrl.dispose();
    locCtrl.dispose();
    itemsCtrl.dispose();
  }

  Future<void> _openScenarioPreviewDialog(
    TextScenarioTemplate tpl, {
    required bool hasThirdParty,
  }) async {
    final l = context.l10n;
    final c = context.ui;
    final isAdv = tpl.mode == TextStoryMode.adventure;
    final openings = tpl.allOpenings;
    var openingIdx = 0;
    final defaultPersona = widget.data.personas
        .where((p) => p.isDefault)
        .firstOrNull;
    String? selectedPersonaId = defaultPersona?.id;
    final coverFile =
        tpl.coverPath != null && File(tpl.coverPath!).existsSync()
        ? File(tpl.coverPath!)
        : null;

    final chosen =
        await showDialog<
          ({TextStoryEngine engine, int openingIndex, String? personaId})
        >(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setDialogState) {
              final persona = selectedPersonaId == null
                  ? null
                  : widget.data.personas
                        .where((p) => p.id == selectedPersonaId)
                        .firstOrNull;
              final expander = TextStudioMacroExpander(
                userName: (persona?.name.trim().isNotEmpty == true)
                    ? persona!.name.trim()
                    : '你',
                charName: tpl.characterName.trim().isNotEmpty
                    ? tpl.characterName.trim()
                    : tpl.title,
              );
              final currentOpening = openings.isEmpty
                  ? ''
                  : expander.expand(
                      openings[openingIdx.clamp(0, openings.length - 1)],
                    );
              return Dialog(
                key: Key('scenario-preview-dialog-${tpl.id}'),
                backgroundColor: c.raised,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: c.border),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: 600,
                    maxHeight: 680,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
                        decoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: c.border)),
                        ),
                        child: Row(
                          spacing: 10,
                          children: [
                            if (coverFile != null)
                              ClipRRect(
                                borderRadius: BorderRadius.circular(7),
                                child: Image.file(
                                  coverFile,
                                  width: 38,
                                  height: 38,
                                  fit: BoxFit.cover,
                                ),
                              ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 2,
                                children: [
                                  Row(
                                    spacing: 8,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          tpl.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: UiText.sans(
                                            15,
                                            weight: FontWeight.w600,
                                            color: c.ink,
                                          ),
                                        ),
                                      ),
                                      for (final eng in tpl.supportedEngines)
                                        TextStoryEngineBadge(
                                          engine: eng,
                                          forcePiIcon: true,
                                          size: 13,
                                          color: c.muted,
                                        ),
                                    ],
                                  ),
                                  if (tpl.creator.trim().isNotEmpty ||
                                      tpl.sourceFormat != 'native')
                                    Text(
                                      [
                                        if (tpl.sourceFormat != 'native')
                                          tpl.sourceFormat.toUpperCase(),
                                        if (tpl.creator.trim().isNotEmpty)
                                          'by ${tpl.creator.trim()}',
                                      ].join(' · '),
                                      style: UiText.mono(10.5, color: c.faint),
                                    ),
                                ],
                              ),
                            ),
                            Text(
                              isAdv
                                  ? l.textStudio_modeAdventure
                                  : l.textStudio_modeStory,
                              style: UiText.sans(11, color: c.faint),
                            ),
                            _ToolbarIconBtn(
                              icon: Icons.close,
                              tooltip: l.common_close,
                              onTap: () => Navigator.pop(ctx),
                            ),
                          ],
                        ),
                      ),
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 14,
                            children: [
                              Text(
                                tpl.description,
                                style: UiText.sans(
                                  12.5,
                                  color: c.muted,
                                  height: 1.65,
                                ),
                              ),
                              if (tpl.hasLegacyStatusBar)
                                Container(
                                  padding: const EdgeInsets.all(11),
                                  decoration: BoxDecoration(
                                    color: c.accent.withValues(alpha: .08),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: c.accent.withValues(alpha: .28),
                                    ),
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 8,
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.only(top: 1),
                                        child: UiSvgIcon.asset(
                                          'assets/icons/sillytavern-icon.svg',
                                          size: 18,
                                          colorFilter: ColorFilter.mode(
                                            c.accent,
                                            BlendMode.srcIn,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          '检测到原酒馆卡含状态栏或数值设定：在 W.O.F 中无需前端 HTML 正则，开局后可直接在右侧「动态面板」唤起组件维护生成原生互动卡片。',
                                          style: UiText.sans(
                                            11.5,
                                            color: c.ink,
                                            height: 1.5,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (tpl.supportsThirdParty &&
                                  hasThirdParty &&
                                  widget.data.personas.any((p) => !p.isEntity))
                                Row(
                                  spacing: 10,
                                  children: [
                                    Text(
                                      '开局绑定主角（Pi）',
                                      style: UiText.sans(
                                        11.5,
                                        weight: FontWeight.w500,
                                        color: c.muted,
                                      ),
                                    ),
                                    Expanded(
                                      child: Container(
                                        height: 30,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          color: c.control,
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                          border: Border.all(color: c.border),
                                        ),
                                        child: DropdownButtonHideUnderline(
                                          child: DropdownButton<String>(
                                            value: selectedPersonaId ?? '',
                                            isExpanded: true,
                                            dropdownColor: c.raised,
                                            style: UiText.sans(
                                              12,
                                              color: c.ink,
                                            ),
                                            items: [
                                              DropdownMenuItem<String>(
                                                value: '',
                                                child: Text(
                                                  '不绑定主角（{{user}} → 你）',
                                                  style: UiText.sans(
                                                    12,
                                                    color: c.faint,
                                                  ),
                                                ),
                                              ),
                                              for (final p
                                                  in widget.data.personas.where(
                                                    (e) => !e.isEntity,
                                                  ))
                                                DropdownMenuItem<String>(
                                                  value: p.id,
                                                  child: Text(
                                                    p.isDefault
                                                        ? '${p.name}（默认）'
                                                        : p.name,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                            ],
                                            onChanged: (v) => setDialogState(
                                              () => selectedPersonaId =
                                                  (v == null || v.isEmpty)
                                                  ? null
                                                  : v,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              if (openings.isNotEmpty)
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 6,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          l.textStudio_openingLabel,
                                          style: UiText.sans(
                                            11,
                                            weight: FontWeight.w600,
                                            color: c.faint,
                                          ),
                                        ),
                                        const Spacer(),
                                        if (openings.length > 1)
                                          Container(
                                            key: const Key(
                                              'scenario-opening-pager',
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: c.control,
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              border: Border.all(
                                                color: c.border,
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              spacing: 6,
                                              children: [
                                                InkWell(
                                                  onTap: () => setDialogState(
                                                    () => openingIdx =
                                                        (openingIdx -
                                                            1 +
                                                            openings.length) %
                                                        openings.length,
                                                  ),
                                                  child: Icon(
                                                    Icons.chevron_left_rounded,
                                                    size: 16,
                                                    color: c.ink,
                                                  ),
                                                ),
                                                Text(
                                                  '开场白 ${openingIdx + 1} / ${openings.length}',
                                                  style: UiText.mono(
                                                    11,
                                                    color: c.ink,
                                                  ),
                                                ),
                                                InkWell(
                                                  onTap: () => setDialogState(
                                                    () => openingIdx =
                                                        (openingIdx + 1) %
                                                        openings.length,
                                                  ),
                                                  child: Icon(
                                                    Icons.chevron_right_rounded,
                                                    size: 16,
                                                    color: c.ink,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(14),
                                      decoration: BoxDecoration(
                                        color: c.page,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: c.border),
                                      ),
                                      child: Text(
                                        currentOpening,
                                        style: UiText.sans(
                                          12.5,
                                          color: c.ink,
                                          height: 1.75,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              if (tpl.memory.trim().isNotEmpty)
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 5,
                                  children: [
                                    Text(
                                      l.textStudio_boardNotesBackground,
                                      style: UiText.sans(
                                        11,
                                        weight: FontWeight.w600,
                                        color: c.faint,
                                      ),
                                    ),
                                    Text(
                                      expander.expand(tpl.memory.trim()),
                                      style: UiText.sans(
                                        12,
                                        color: c.muted,
                                        height: 1.6,
                                      ),
                                    ),
                                  ],
                                ),
                              if (tpl.authorsNote.trim().isNotEmpty)
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 5,
                                  children: [
                                    Text(
                                      l.textStudio_boardNotesDirector,
                                      style: UiText.sans(
                                        11,
                                        weight: FontWeight.w600,
                                        color: c.faint,
                                      ),
                                    ),
                                    Text(
                                      expander.expand(tpl.authorsNote.trim()),
                                      style: UiText.sans(
                                        12,
                                        color: c.muted,
                                        height: 1.6,
                                      ),
                                    ),
                                  ],
                                ),
                              if (tpl.boardBlueprint.trim().isNotEmpty)
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 5,
                                  children: [
                                    Text(
                                      l.textStudio_scenarioBoardBlueprintLabel,
                                      style: UiText.sans(
                                        11,
                                        weight: FontWeight.w600,
                                        color: c.faint,
                                      ),
                                    ),
                                    Text(
                                      tpl.boardBlueprint.trim(),
                                      style: UiText.sans(
                                        12,
                                        color: c.muted,
                                        height: 1.6,
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                        decoration: BoxDecoration(
                          border: Border(top: BorderSide(color: c.border)),
                        ),
                        child: Row(
                          spacing: 8,
                          children: [
                            Text(
                              l.textStudio_startFromScenario,
                              style: UiText.sans(11.5, color: c.faint),
                            ),
                            const Spacer(),
                            if (tpl.supportsThirdParty && hasThirdParty)
                              UiChipButton(
                                height: 30,
                                onPressed: () => Navigator.pop(ctx, (
                                  engine: TextStoryEngine.thirdParty,
                                  openingIndex: openingIdx,
                                  personaId: selectedPersonaId,
                                )),
                                children: [
                                  TextStoryEngineBadge(
                                    engine: TextStoryEngine.thirdParty,
                                    forcePiIcon: true,
                                    size: 12,
                                    color: c.ink,
                                  ),
                                  Text(l.textStudio_scenarioLaunchPi),
                                ],
                              ),
                            if (tpl.supportsOfficialNai)
                              UiChipButton(
                                height: 30,
                                onPressed: () => Navigator.pop(ctx, (
                                  engine: TextStoryEngine.officialNai,
                                  openingIndex: openingIdx,
                                  personaId: null,
                                )),
                                children: [
                                  TextStoryEngineBadge(
                                    engine: TextStoryEngine.officialNai,
                                    size: 12,
                                    color: c.ink,
                                  ),
                                  Text(l.textStudio_scenarioLaunchNai),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
    if (chosen != null) {
      if (widget.actions.onStartScenario != null) {
        widget.actions.onStartScenario!(
          tpl,
          engine: chosen.engine,
          personaId: chosen.personaId ?? '',
          openingIndex: chosen.openingIndex,
        );
      } else {
        widget.actions.onCreateFromScenario(tpl, engine: chosen.engine);
      }
    }
  }

  Widget _buildPresetsScenariosView(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final activeStory = widget.data.activeStory;
    final activeEngine = activeStory?.engine ?? TextStoryEngine.officialNai;
    final activePresetId =
        activeStory?.params.presetId ??
        (activeEngine == TextStoryEngine.thirdParty ? 'pi_balanced' : 'default');
    final topDragHeight = WindowChromeScope.activeOf(context)
        ? WindowChromeScope.heightOf(context)
        : 8.0;
    final scenarios = widget.data.scenarios;
    final customPresets = widget.data.customPresets;
    final hasThirdParty = widget.data.availableModels.any(
      (m) => !m.isOfficialNai,
    );
    final presetEngineTab = _presetEngineTab ?? activeEngine;
    final canApplyPreset = activeStory == null || activeStory.engine == presetEngineTab;
    final totalPresetsCount =
        3 + 2 + customPresets.length; // 3 NAI built-ins + 2 Pi built-ins + custom

    final query = _scenarioSearchController.text.trim().toLowerCase();
    final filteredScenarios = scenarios.where((tpl) {
      if (_scenarioEngineFilter != null &&
          !tpl.supportedEngines.contains(_scenarioEngineFilter)) {
        return false;
      }
      if (query.isEmpty) return true;
      return tpl.title.toLowerCase().contains(query) ||
          tpl.description.toLowerCase().contains(query) ||
          tpl.genre.toLowerCase().contains(query) ||
          tpl.tags.toLowerCase().contains(query);
    }).toList();

    String formatNaiStats(TextGenerationParams p) => p.isDefaultPreset
        ? '${l.textStudio_presetDefaultStats} · ${p.maxTokens} tok'
        : 'T ${p.temperature.toStringAsFixed(2)} · P ${p.topP.toStringAsFixed(2)} · ${p.maxTokens} tok';

    String formatPiStats(TextGenerationParams p) {
      final enabledMods = p.promptModules.where((m) => m.enabled).length;
      final parts = <String>[
        if (p.promptModules.isNotEmpty)
          '$enabledMods/${p.promptModules.length} 静态模块',
        p.keepThinkingHistory
            ? l.textStudio_presetPiThinkingOn
            : l.textStudio_presetPiThinkingOff,
        p.autoCompact
            ? l.textStudio_presetPiCompactOn(
                (p.autoCompactThreshold * 100).round(),
              )
            : l.textStudio_presetPiCompactOff,
        p.reasoningEffort.isEmpty || p.reasoningEffort == 'auto'
            ? l.textStudio_reasoningAuto
            : p.reasoningEffort,
        if (p.systemPromptPrefix.trim().isNotEmpty)
          l.textStudio_presetHasPrefixTag,
      ];
      return parts.join(' · ');
    }

    void applyPreset(TextStoryEngine eng, TextGenerationParams p) {
      if (!canApplyPreset) return;
      if (widget.actions.onApplyPresetForEngine != null) {
        widget.actions.onApplyPresetForEngine!(eng, p);
      } else {
        widget.actions.onUpdateParams(p);
      }
    }

    final naiCustomPresets = customPresets
        .where((p) => p.engine == TextStoryEngine.officialNai)
        .toList();
    final piCustomPresets = customPresets
        .where((p) => p.engine == TextStoryEngine.thirdParty)
        .toList();

    final presetCards = presetEngineTab == TextStoryEngine.thirdParty
        ? <Widget>[
            _PresetOverviewCard(
              key: const Key('preset-card-pi_balanced'),
              presetId: 'pi_balanced',
              title: l.textStudio_presetPiBalancedTitle,
              badge: l.textStudio_presetBuiltInBadge,
              description: l.textStudio_presetPiBalancedDesc,
              selected: canApplyPreset && activePresetId == 'pi_balanced',
              canApply: canApplyPreset,
              stats: formatPiStats(TextGenerationParams.piBalanced),
              onApply: () => applyPreset(
                TextStoryEngine.thirdParty,
                TextGenerationParams.piBalanced,
              ),
              onConfigureModules: widget.actions.onSaveCustomPreset == null
                  ? null
                  : () => _openPresetModulesEditor(
                      title: l.textStudio_presetPiBalancedTitle,
                      baseParams: TextGenerationParams.piBalanced,
                    ),
            ),
            _PresetOverviewCard(
              key: const Key('preset-card-pi_deep_rp'),
              presetId: 'pi_deep_rp',
              title: l.textStudio_presetPiDeepRpTitle,
              badge: l.textStudio_presetBuiltInBadge,
              description: l.textStudio_presetPiDeepRpDesc,
              selected: canApplyPreset && activePresetId == 'pi_deep_rp',
              canApply: canApplyPreset,
              stats: formatPiStats(TextGenerationParams.piDeepRp),
              onApply: () => applyPreset(
                TextStoryEngine.thirdParty,
                TextGenerationParams.piDeepRp,
              ),
              onConfigureModules: widget.actions.onSaveCustomPreset == null
                  ? null
                  : () => _openPresetModulesEditor(
                      title: l.textStudio_presetPiDeepRpTitle,
                      baseParams: TextGenerationParams.piDeepRp,
                    ),
            ),
            for (final preset in piCustomPresets)
              _PresetOverviewCard(
                key: Key('preset-card-${preset.id}'),
                presetId: preset.id,
                title: preset.name,
                badge: l.textStudio_customBadge,
                description: preset.description.isNotEmpty
                    ? preset.description
                    : l.textStudio_presetCustomFallbackDesc,
                selected: canApplyPreset && activePresetId == preset.id,
                canApply: canApplyPreset,
                stats: formatPiStats(preset.params),
                onApply: () => applyPreset(
                  TextStoryEngine.thirdParty,
                  preset.params,
                ),
                onConfigureModules: widget.actions.onSaveCustomPreset == null
                    ? null
                    : () => _openPresetModulesEditor(
                        title: preset.name,
                        baseParams: preset.params,
                        editingCustomPreset: preset,
                      ),
                onEdit: widget.actions.onSaveCustomPreset == null
                    ? null
                    : () => _openPresetDialog(
                        editing: preset,
                        engine: TextStoryEngine.thirdParty,
                      ),
                onDelete: widget.actions.onDeleteCustomPreset == null
                    ? null
                    : () => widget.actions.onDeleteCustomPreset!(preset.id),
              ),
          ]
        : <Widget>[
            _PresetOverviewCard(
              key: const Key('preset-card-default'),
              presetId: 'default',
              title: l.textStudio_presetDefault,
              badge: l.textStudio_presetDefaultBadge,
              description: l.textStudio_presetDefaultDesc,
              selected: canApplyPreset && activePresetId == 'default',
              canApply: canApplyPreset,
              stats: formatNaiStats(TextGenerationParams.defaultPreset),
              onApply: () => applyPreset(
                TextStoryEngine.officialNai,
                TextGenerationParams.defaultPreset,
              ),
            ),
            _PresetOverviewCard(
              key: const Key('preset-card-strict_gm'),
              presetId: 'strict_gm',
              title: l.textStudio_presetStrictGmTitle,
              badge: l.textStudio_presetAdventureBadge,
              description: l.textStudio_presetStrictGmDesc,
              selected: canApplyPreset && activePresetId == 'strict_gm',
              canApply: canApplyPreset,
              stats: formatNaiStats(TextGenerationParams.strictGm),
              onApply: () => applyPreset(
                TextStoryEngine.officialNai,
                TextGenerationParams.strictGm,
              ),
            ),
            _PresetOverviewCard(
              key: const Key('preset-card-creative'),
              presetId: 'creative',
              title: l.textStudio_presetCreative,
              badge: l.textStudio_presetBuiltInBadge,
              description: l.textStudio_presetCreativeDesc,
              selected: canApplyPreset && activePresetId == 'creative',
              canApply: canApplyPreset,
              stats: formatNaiStats(TextGenerationParams.creative),
              onApply: () => applyPreset(
                TextStoryEngine.officialNai,
                TextGenerationParams.creative,
              ),
            ),
            for (final preset in naiCustomPresets)
              _PresetOverviewCard(
                key: Key('preset-card-${preset.id}'),
                presetId: preset.id,
                title: preset.name,
                badge: l.textStudio_customBadge,
                description: preset.description.isNotEmpty
                    ? preset.description
                    : l.textStudio_presetCustomFallbackDesc,
                selected: canApplyPreset && activePresetId == preset.id,
                canApply: canApplyPreset,
                stats: formatNaiStats(preset.params),
                onApply: () => applyPreset(
                  TextStoryEngine.officialNai,
                  preset.params,
                ),
                onEdit: widget.actions.onSaveCustomPreset == null
                    ? null
                    : () => _openPresetDialog(
                        editing: preset,
                        engine: TextStoryEngine.officialNai,
                      ),
                onDelete: widget.actions.onDeleteCustomPreset == null
                    ? null
                    : () => widget.actions.onDeleteCustomPreset!(preset.id),
              ),
          ];

    Widget scenarioCard(TextScenarioTemplate tpl) {
      final isAdv = tpl.mode == TextStoryMode.adventure;
      final coverFile =
          tpl.coverPath != null && File(tpl.coverPath!).existsSync()
          ? File(tpl.coverPath!)
          : null;
      final metaParts = <String>[
        if (tpl.sourceFormat != 'native') tpl.sourceFormat.toUpperCase(),
        if (tpl.allOpenings.length > 1) '${tpl.allOpenings.length} 个开场白',
        if (tpl.hasLegacyStatusBar) '含状态栏提示',
        if (tpl.genre.trim().isNotEmpty) tpl.genre.trim(),
        if (tpl.boardBlueprint.trim().isNotEmpty)
          l.textStudio_scenarioBoardBlueprintTag,
      ];
      final launchEngines = <TextStoryEngine>[
        if (tpl.supportsThirdParty && hasThirdParty) TextStoryEngine.thirdParty,
        if (tpl.supportsOfficialNai) TextStoryEngine.officialNai,
      ];
      if (launchEngines.length == 2 &&
          activeEngine == TextStoryEngine.officialNai) {
        launchEngines
          ..clear()
          ..addAll(const [
            TextStoryEngine.officialNai,
            TextStoryEngine.thirdParty,
          ]);
      }

      return Container(
        key: Key('scenario-card-${tpl.id}'),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          spacing: 16,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (coverFile != null) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(7),
                        child: Image.file(
                          coverFile,
                          width: 40,
                          height: 40,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Row(
                        spacing: 7,
                        children: [
                          Flexible(
                            child: Text(
                              tpl.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                14.5,
                                weight: FontWeight.w600,
                                color: c.ink,
                              ),
                            ),
                          ),
                          for (final eng in tpl.supportedEngines)
                            TextStoryEngineBadge(
                              engine: eng,
                              forcePiIcon: true,
                              size: 13,
                              color: c.muted,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      isAdv
                          ? l.textStudio_modeAdventure
                          : l.textStudio_modeStory,
                      style: UiText.sans(11, color: c.faint),
                    ),
                  ],
                ),
                Text(
                  tpl.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(12.5, color: c.muted, height: 1.65),
                ),
                if (metaParts.isNotEmpty)
                  Text(
                    metaParts.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(11, color: c.faint),
                  ),
              ],
            ),
            Container(
              padding: const EdgeInsets.only(top: 14),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final eng in launchEngines)
                          UiChipButton(
                            key: Key('scenario-launch-${tpl.id}-${eng.name}'),
                            height: 30,
                            onPressed: () => widget.actions
                                .onCreateFromScenario(tpl, engine: eng),
                            children: [
                              TextStoryEngineBadge(
                                engine: eng,
                                forcePiIcon: true,
                                size: 12,
                                color: c.ink,
                              ),
                              Text(
                                eng == TextStoryEngine.thirdParty
                                    ? l.textStudio_scenarioLaunchPi
                                    : l.textStudio_scenarioLaunchNai,
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _CardTinyIconBtn(
                    key: Key('scenario-preview-${tpl.id}'),
                    icon: Icons.visibility_outlined,
                    tooltip: l.textStudio_scenarioPreviewTooltip,
                    onTap: () => _openScenarioPreviewDialog(
                      tpl,
                      hasThirdParty: hasThirdParty,
                    ),
                  ),
                  if (widget.actions.onSaveCustomScenario != null) ...[
                    const SizedBox(width: 2),
                    _CardTinyIconBtn(
                      key: Key('scenario-edit-${tpl.id}'),
                      icon: Icons.edit_outlined,
                      tooltip: l.textStudio_editScenarioTitle,
                      onTap: () => _openScenarioDialog(editing: tpl),
                    ),
                  ],
                  if (widget.actions.onDeleteCustomScenario != null) ...[
                    const SizedBox(width: 2),
                    _CardTinyIconBtn(
                      key: Key('scenario-delete-${tpl.id}'),
                      icon: Icons.delete_outline,
                      tooltip: l.common_delete,
                      danger: true,
                      onTap: () => widget.actions.onDeleteCustomScenario!(tpl.id),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }

    Widget filterPill({
      required Key key,
      required bool active,
      required String label,
      TextStoryEngine? iconEngine,
      required VoidCallback onTap,
    }) {
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          key: key,
          onTap: onTap,
          child: Container(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(
              color: active ? c.ink.withValues(alpha: .08) : Colors.transparent,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: active ? c.strong : c.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                if (iconEngine != null)
                  TextStoryEngineBadge(
                    engine: iconEngine,
                    forcePiIcon: true,
                    size: 12,
                    color: active ? c.ink : c.muted,
                  ),
                Text(
                  label,
                  style: UiText.sans(
                    12,
                    weight: active ? FontWeight.w500 : FontWeight.w400,
                    color: active ? c.ink : c.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    Widget topTab({
      required Key key,
      required bool active,
      required String label,
      required int count,
      String? tooltip,
      required VoidCallback onTap,
    }) {
      final tabBody = MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          key: key,
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(2, 8, 2, 11),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: active ? c.ink : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                Text(
                  label,
                  style: UiText.sans(
                    13.5,
                    weight: active ? FontWeight.w600 : FontWeight.w500,
                    color: active ? c.ink : c.muted,
                  ),
                ),
                Text(
                  '$count',
                  style: UiText.mono(
                    11,
                    color: active ? c.muted : c.faint,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      return tooltip == null ? tabBody : Tooltip(message: tooltip, child: tabBody);
    }

    return ColoredBox(
      key: const Key('text-studio-presets-page'),
      color: c.page,
      child: Column(
        children: [
          WindowHeaderDragSurface(
            child: SizedBox(height: topDragHeight, width: double.infinity),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 740;
                final presetCols = constraints.maxWidth >= 860
                    ? 3
                    : (wide ? 2 : 1);
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(32, 22, 32, 48),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 960),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 22,
                        children: [
                          // 页面大标题 + 副标题 + 语境主按钮
                          WindowHeaderDragSurface(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 5,
                                    children: [
                                      Text(
                                        l.textStudio_presetsPageTitle,
                                        style: UiText.sans(
                                          20,
                                          weight: FontWeight.w700,
                                          color: c.ink,
                                        ).copyWith(letterSpacing: -0.35),
                                      ),
                                      Text(
                                        l.textStudio_presetsPageSubtitle,
                                        style: UiText.sans(
                                          12.5,
                                          color: c.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                if (_presetsPageTab == 0 &&
                                    widget.actions.onImportSillyTavernCard !=
                                        null) ...[
                                  UiChipButton(
                                    key: const Key(
                                      'text-studio-import-st-card-btn',
                                    ),
                                    height: 32,
                                    onPressed:
                                        widget.actions.onImportSillyTavernCard!,
                                    children: [
                                      UiSvgIcon.asset(
                                        'assets/icons/sillytavern-icon.svg',
                                        size: 15.5,
                                        colorFilter: ColorFilter.mode(
                                          c.ink,
                                          BlendMode.srcIn,
                                        ),
                                      ),
                                      const Text('导入酒馆卡'),
                                    ],
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                if (_presetsPageTab == 0 &&
                                    widget.actions.onSaveCustomScenario != null)
                                  UiChipButton(
                                    key: const Key(
                                      'text-studio-new-scenario-btn',
                                    ),
                                    height: 32,
                                    onPressed: () => _openScenarioDialog(),
                                    children: [
                                      Text('+ ${l.textStudio_newScenarioBtn}'),
                                    ],
                                  )
                                else if (_presetsPageTab == 1) ...[
                                  if (presetEngineTab ==
                                          TextStoryEngine.thirdParty &&
                                      widget
                                              .actions
                                              .onImportSillyTavernPreset !=
                                          null) ...[
                                    UiChipButton(
                                      key: const Key(
                                        'text-studio-import-st-preset-btn',
                                      ),
                                      height: 32,
                                      onPressed: widget
                                          .actions
                                          .onImportSillyTavernPreset!,
                                      children: [
                                        UiSvgIcon.asset(
                                          'assets/icons/sillytavern-icon.svg',
                                          size: 15.5,
                                          colorFilter: ColorFilter.mode(
                                            c.ink,
                                            BlendMode.srcIn,
                                          ),
                                        ),
                                        const Text('导入酒馆预设'),
                                      ],
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  if (widget.actions.onSaveCustomPreset != null)
                                    UiChipButton(
                                      key: const Key(
                                        'text-studio-new-preset-btn',
                                      ),
                                      height: 32,
                                      onPressed: () => _openPresetDialog(
                                        engine: presetEngineTab,
                                      ),
                                      children: [
                                        Text('+ ${l.textStudio_newPresetBtn}'),
                                      ],
                                    ),
                                ],
                                if (widget.actions.onToggleAgent != null) ...[
                                  const SizedBox(width: 10),
                                  AgentToggleButton(
                                    expanded: widget.data.agentOpen,
                                    badge: widget.data.agentBadge,
                                    tooltip: l.textStudio_agentToggleTooltip,
                                    onPressed: widget.actions.onToggleAgent!,
                                  ),
                                ],
                              ],
                            ),
                          ),

                          // 方案 A：顶部双页签（开局剧本 | 引擎预设）+ 预设页右侧引擎切换
                          Container(
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(color: c.border),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                topTab(
                                  key: const Key(
                                    'text-studio-presets-tab-scenarios',
                                  ),
                                  active: _presetsPageTab == 0,
                                  label: l.textStudio_scenariosTitle,
                                  count: scenarios.length,
                                  tooltip: l.textStudio_scenariosSectionTitle,
                                  onTap: () =>
                                      setState(() => _presetsPageTab = 0),
                                ),
                                const SizedBox(width: 24),
                                topTab(
                                  key: const Key(
                                    'text-studio-presets-tab-presets',
                                  ),
                                  active: _presetsPageTab == 1,
                                  label: l.textStudio_presetsTabEnginePresets,
                                  count: totalPresetsCount,
                                  onTap: () =>
                                      setState(() => _presetsPageTab = 1),
                                ),
                                const Spacer(),
                                if (_presetsPageTab == 1)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 7),
                                    child: UiSegmented<TextStoryEngine>(
                                      key: const Key(
                                        'text-studio-presets-engine-switch',
                                      ),
                                      values: const [
                                        TextStoryEngine.thirdParty,
                                        TextStoryEngine.officialNai,
                                      ],
                                      selected: presetEngineTab,
                                      height: 28,
                                      itemPadding: 10,
                                      labelOf: (e) =>
                                          e == TextStoryEngine.thirdParty
                                          ? l.textStudio_engineThirdParty
                                          : l.textStudio_engineOfficial,
                                      onChanged: (e) => setState(
                                        () => _presetEngineTab = e,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),

                          if (_presetsPageTab == 0) ...[
                            // Tab 1：开局剧本筛选条 + 搜索
                            Wrap(
                              spacing: 8,
                              runSpacing: 10,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              alignment: WrapAlignment.spaceBetween,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    filterPill(
                                      key: const Key('scenario-filter-all'),
                                      active: _scenarioEngineFilter == null,
                                      label: l.textStudio_scenarioFilterAll,
                                      onTap: () => setState(
                                        () => _scenarioEngineFilter = null,
                                      ),
                                    ),
                                    filterPill(
                                      key: const Key(
                                        'scenario-filter-thirdParty',
                                      ),
                                      active:
                                          _scenarioEngineFilter ==
                                          TextStoryEngine.thirdParty,
                                      label: l.textStudio_engineThirdParty,
                                      iconEngine: TextStoryEngine.thirdParty,
                                      onTap: () => setState(
                                        () => _scenarioEngineFilter =
                                            TextStoryEngine.thirdParty,
                                      ),
                                    ),
                                    filterPill(
                                      key: const Key(
                                        'scenario-filter-officialNai',
                                      ),
                                      active:
                                          _scenarioEngineFilter ==
                                          TextStoryEngine.officialNai,
                                      label: l.textStudio_engineOfficial,
                                      iconEngine: TextStoryEngine.officialNai,
                                      onTap: () => setState(
                                        () => _scenarioEngineFilter =
                                            TextStoryEngine.officialNai,
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(
                                  width: wide ? 240 : double.infinity,
                                  height: 32,
                                  child: TextField(
                                    key: const Key('scenario-search-input'),
                                    controller: _scenarioSearchController,
                                    onChanged: (_) => setState(() {}),
                                    style: UiText.sans(12, color: c.ink),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      hintText: l.textStudio_scenarioSearchHint,
                                      hintStyle: UiText.sans(
                                        12,
                                        color: c.faint,
                                      ),
                                      prefixIcon: Icon(
                                        Icons.search,
                                        size: 14,
                                        color: c.faint,
                                      ),
                                      prefixIconConstraints:
                                          const BoxConstraints(
                                            minWidth: 30,
                                            minHeight: 30,
                                          ),
                                      suffixIcon: query.isEmpty
                                          ? null
                                          : IconButton(
                                              padding: EdgeInsets.zero,
                                              iconSize: 14,
                                              icon: Icon(
                                                Icons.close,
                                                color: c.muted,
                                              ),
                                              onPressed: () {
                                                _scenarioSearchController
                                                    .clear();
                                                setState(() {});
                                              },
                                            ),
                                      filled: true,
                                      fillColor: c.card,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 7,
                                          ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(7),
                                        borderSide: BorderSide(color: c.border),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(7),
                                        borderSide: BorderSide(color: c.border),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(7),
                                        borderSide: BorderSide(color: c.strong),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            // 开局剧本宽松双列卡片网格
                            if (filteredScenarios.isEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 48,
                                  horizontal: 20,
                                ),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: c.card,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: c.border),
                                ),
                                child: scenarios.isEmpty
                                    ? Column(
                                        mainAxisSize: MainAxisSize.min,
                                        spacing: 12,
                                        children: [
                                          Text(
                                            l.textStudio_scenariosEmpty,
                                            style: UiText.sans(
                                              12.5,
                                              color: c.faint,
                                            ),
                                          ),
                                          if (widget
                                                  .actions
                                                  .onRestoreDefaultScenarios !=
                                              null)
                                            UiChipButton(
                                              key: const Key(
                                                'text-studio-restore-default-scenarios-btn',
                                              ),
                                              height: 30,
                                              onPressed: widget
                                                  .actions
                                                  .onRestoreDefaultScenarios!,
                                              children: [
                                                Icon(
                                                  Icons.restore_rounded,
                                                  size: 13.5,
                                                  color: c.muted,
                                                ),
                                                Text(
                                                  l.textStudio_restoreDefaultScenarios,
                                                ),
                                              ],
                                            ),
                                        ],
                                      )
                                    : Text(
                                        l.textStudio_scenarioNoMatches,
                                        style: UiText.sans(
                                          12.5,
                                          color: c.faint,
                                        ),
                                      ),
                              )
                            else if (wide)
                              Column(
                                spacing: 18,
                                children: [
                                  for (
                                    var i = 0;
                                    i < filteredScenarios.length;
                                    i += 2
                                  )
                                    IntrinsicHeight(
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        spacing: 18,
                                        children: [
                                          Expanded(
                                            child: scenarioCard(
                                              filteredScenarios[i],
                                            ),
                                          ),
                                          if (i + 1 < filteredScenarios.length)
                                            Expanded(
                                              child: scenarioCard(
                                                filteredScenarios[i + 1],
                                              ),
                                            )
                                          else
                                            const Expanded(
                                              child: SizedBox.shrink(),
                                            ),
                                        ],
                                      ),
                                    ),
                                ],
                              )
                            else
                              Column(
                                spacing: 16,
                                children: [
                                  for (final tpl in filteredScenarios)
                                    scenarioCard(tpl),
                                ],
                              ),
                          ] else ...[
                            // Tab 2：双引擎预设（第三方 Pi 风格预设 & NovelAI 官方采样预设，永不隐藏）
                            Column(
                              key: const Key(
                                'text-studio-presets-sampling-section',
                              ),
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 16,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  spacing: 8,
                                  children: [
                                    TextStoryEngineBadge(
                                      engine: presetEngineTab,
                                      forcePiIcon: true,
                                      size: 14,
                                      color: c.muted,
                                    ),
                                    Expanded(
                                      child: Text(
                                        presetEngineTab ==
                                                TextStoryEngine.thirdParty
                                            ? l.textStudio_presetPiSectionDesc
                                            : '${l.textStudio_samplingPresets} · ${l.textStudio_presetNaiSectionDesc}',
                                        style: UiText.sans(12, color: c.muted),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      spacing: 6,
                                      children: [
                                        Container(
                                          width: 6,
                                          height: 6,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: canApplyPreset
                                                ? c.ink
                                                : Colors.transparent,
                                            border: canApplyPreset
                                                ? null
                                                : Border.all(color: c.faint),
                                          ),
                                        ),
                                        Text(
                                          canApplyPreset
                                              ? l.textStudio_presetMatchActive
                                              : l.textStudio_presetCrossEngineGuard,
                                          style: UiText.sans(
                                            11.5,
                                            color: canApplyPreset
                                                ? c.muted
                                                : c.faint,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                if (presetCols > 1)
                                  Column(
                                    spacing: 16,
                                    children: [
                                      for (
                                        var i = 0;
                                        i < presetCards.length;
                                        i += presetCols
                                      )
                                        IntrinsicHeight(
                                          child: Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            spacing: 16,
                                            children: [
                                              for (
                                                var j = 0;
                                                j < presetCols;
                                                j++
                                              )
                                                if (i + j < presetCards.length)
                                                  Expanded(
                                                    child: presetCards[i + j],
                                                  )
                                                else
                                                  const Expanded(
                                                    child: SizedBox.shrink(),
                                                  ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  )
                                else
                                  Column(
                                    spacing: 16,
                                    children: presetCards,
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGenerationErrorCard(BuildContext context, String rawError) {
    final c = context.ui;
    final l = context.l10n;
    final localized = _localizeError(context, rawError);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      child: Container(
        key: const Key('text-studio-generation-error-card'),
        padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
        decoration: BoxDecoration(
          color: c.error.withValues(alpha: c.dark ? .11 : .07),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: c.error.withValues(alpha: .38)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1.5),
              child: Icon(Icons.error_outline_rounded, size: 16, color: c.error),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    l.textStudio_generationFailedTitle,
                    style: UiText.sans(
                      12.5,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  SelectionArea(
                    child: Text(
                      localized,
                      style: UiText.sans(11.5, color: c.muted, height: 1.5),
                    ),
                  ),
                ],
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                UiChipButton(
                  key: const Key('text-studio-generation-error-retry'),
                  height: 28,
                  primary: true,
                  onPressed: widget.data.generating
                      ? null
                      : widget.actions.onRetryLast,
                  children: [
                    const Icon(Icons.refresh_rounded, size: 14),
                    Text(l.textStudio_retry),
                  ],
                ),
                if (widget.actions.onDismissGenerationError != null)
                  IconButton(
                    key: const Key('text-studio-generation-error-dismiss'),
                    visualDensity: VisualDensity.compact,
                    iconSize: 15,
                    tooltip: l.common_close,
                    onPressed: widget.actions.onDismissGenerationError,
                    icon: Icon(Icons.close_rounded, color: c.muted),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _localizeError(BuildContext context, String raw) {
    final l = context.l10n;
    if (raw == 'MISSING_NAI_TOKEN') return l.textStudio_missingTokenError;
    if (raw == 'MISSING_EXTERNAL_API_KEY') {
      return l.textStudio_missingExternalKeyError;
    }
    return raw;
  }
}

class _PopoverCard extends StatelessWidget {
  const _PopoverCard({
    super.key,
    required this.width,
    required this.padding,
    required this.child,
  });

  final double width;
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Material(
      type: MaterialType.transparency,
      child: Container(
        width: width,
        padding: padding,
        decoration: BoxDecoration(
          color: c.raised,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: c.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: c.dark ? .55 : .10),
              blurRadius: 36,
              offset: const Offset(0, 12),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: c.dark ? .35 : .06),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: child,
      ),
    );
  }
}

String _reasoningEffortLabelOf(AppLocalizations l, String effort) =>
    effort == 'auto'
    ? l.textStudio_reasoningAuto
    : reasoningEffortLabel(l, effort);

/// 统一渲染模型品牌图标：
/// - NovelAI 官方模型：使用内置 `assets/icons/novelai-icon.svg`
/// - 第三方模型：使用 `assets/icons/providers/<logoAsset>.svg`（`-color` 保留品牌原色，单色图标跟随前景色）
/// - 无匹配预设时回退 2 字母胶囊徽标
class _ModelProviderLogo extends StatelessWidget {
  const _ModelProviderLogo({
    required this.option,
    this.size = 15,
    this.monochromeColor,
  });

  final TextModelOption option;
  final double size;
  final Color? monochromeColor;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final tint =
        monochromeColor ?? c.ink.withValues(alpha: c.dark ? .82 : .76);
    if (option.isOfficialNai) {
      return UiSvgIcon.asset(
        'assets/icons/novelai-icon.svg',
        size: size,
        colorFilter: ColorFilter.mode(tint, BlendMode.srcIn),
        excludeFromSemantics: true,
      );
    }
    final asset = option.logoAsset;
    if (asset != null && asset.isNotEmpty) {
      return UiSvgIcon.asset(
        'assets/icons/providers/$asset.svg',
        size: size,
        colorFilter: ColorFilter.mode(tint, BlendMode.srcIn),
        excludeFromSemantics: true,
      );
    }
    final mark = (option.providerMark ?? option.badge)
        .trim()
        .characters
        .take(2)
        .toString()
        .toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: .16),
        borderRadius: BorderRadius.circular(size * .26),
      ),
      child: Text(
        mark,
        style: UiText.mono(
          (size * 0.56).clamp(7.5, 10.0),
          weight: FontWeight.w700,
          color: tint,
        ),
      ),
    );
  }
}

/// 反重力风格级联模型选择器：悬停支持思考强度的模型时，在其旁侧自动展开思考强度子菜单。
class _ModelSelectorPopover extends StatefulWidget {
  const _ModelSelectorPopover({
    required this.models,
    required this.activeModel,
    this.lockedEngine,
    required this.currentReasoningEffort,
    required this.submenuOnRight,
    required this.onSelectModel,
    required this.onSelectModelAndEffort,
  });

  final List<TextModelOption> models;
  final TextModelOption activeModel;
  final TextStoryEngine? lockedEngine;
  final String currentReasoningEffort;
  final bool submenuOnRight;
  final ValueChanged<TextModelOption> onSelectModel;
  final void Function(TextModelOption model, String effort)
  onSelectModelAndEffort;

  @override
  State<_ModelSelectorPopover> createState() => _ModelSelectorPopoverState();
}

class _ModelSelectorPopoverState extends State<_ModelSelectorPopover> {
  final _rootKey = GlobalKey();
  final _rowKeys = <String, GlobalKey>{};
  TextModelOption? _hoveredReasoningModel;
  double _submenuTop = 0;

  @override
  void initState() {
    super.initState();
    if (widget.activeModel.supportsReasoningEffort) {
      _hoveredReasoningModel = widget.activeModel;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _hoveredReasoningModel == null) return;
        _syncSubmenuOffset(_hoveredReasoningModel!.selectionKey);
      });
    }
  }

  GlobalKey _keyFor(String selectionKey) =>
      _rowKeys.putIfAbsent(selectionKey, GlobalKey.new);

  void _syncSubmenuOffset(String selectionKey) {
    final rootBox = _rootKey.currentContext?.findRenderObject() as RenderBox?;
    final rowBox =
        _rowKeys[selectionKey]?.currentContext?.findRenderObject()
            as RenderBox?;
    if (rootBox == null || rowBox == null) return;
    final rowTop = rowBox.localToGlobal(Offset.zero, ancestor: rootBox).dy;
    final nextTop = (rowTop - 6).clamp(0.0, 300.0);
    if ((nextTop - _submenuTop).abs() > 0.5 && mounted) {
      setState(() => _submenuTop = nextTop);
    }
  }

  void _onHoverModel(TextModelOption opt) {
    if (!opt.supportsReasoningEffort) {
      if (_hoveredReasoningModel != null) {
        setState(() => _hoveredReasoningModel = null);
      }
      return;
    }
    if (_hoveredReasoningModel?.selectionKey != opt.selectionKey) {
      setState(() => _hoveredReasoningModel = opt);
    }
    _syncSubmenuOffset(opt.selectionKey);
  }

  Widget _buildSubmenu(BuildContext context, TextModelOption target) {
    final c = context.ui;
    final l = context.l10n;
    final isTargetActive =
        target.selectionKey == widget.activeModel.selectionKey;
    final options = <String>[
      'auto',
      for (final e in target.effectiveReasoningEfforts)
        if (e != 'auto') e,
    ];
    return Padding(
      padding: EdgeInsets.only(top: _submenuTop),
      child: _PopoverCard(
        key: const Key('text-studio-reasoning-submenu'),
        width: 168,
        padding: const EdgeInsets.all(6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 5, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l.textStudio_reasoningEffortTitle,
                      style: UiText.sans(
                        11.5,
                        weight: FontWeight.w600,
                        color: c.muted,
                      ),
                    ),
                  ),
                  Tooltip(
                    message: l.textStudio_reasoningEffortHint,
                    child: Icon(
                      Icons.info_outline_rounded,
                      size: 13.5,
                      color: c.faint,
                    ),
                  ),
                ],
              ),
            ),
            for (final effort in options)
              _ReasoningEffortMenuRow(
                key: Key('text-studio-reasoning-opt-$effort'),
                label: _reasoningEffortLabelOf(l, effort),
                selected:
                    isTargetActive && widget.currentReasoningEffort == effort,
                onTap: () => widget.onSelectModelAndEffort(target, effort),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final engine = widget.lockedEngine;
    final showOfficial =
        engine == null || engine == TextStoryEngine.officialNai;
    final showExternal = engine == null || engine == TextStoryEngine.thirdParty;
    final official = showOfficial
        ? widget.models.where((o) => o.isOfficialNai).toList()
        : const <TextModelOption>[];
    final external = showExternal
        ? widget.models.where((o) => !o.isOfficialNai).toList()
        : const <TextModelOption>[];
    final hovered = _hoveredReasoningModel;

    final mainCard = _PopoverCard(
      key: const Key('text-studio-model-popover'),
      width: 304,
      padding: const EdgeInsets.all(6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showOfficial && official.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
                  child: Text(
                    l.textStudio_modelOfficialGroup,
                    style: UiText.sans(
                      11,
                      weight: FontWeight.w600,
                      color: c.faint,
                    ),
                  ),
                ),
                for (var i = 0; i < official.length; i++)
                  _ModelPopoverOption(
                    key: _keyFor(official[i].selectionKey),
                    option: official[i],
                    selected:
                        official[i].selectionKey ==
                        widget.activeModel.selectionKey,
                    highlighted:
                        hovered?.selectionKey == official[i].selectionKey,
                    effortTag:
                        official[i].selectionKey ==
                                widget.activeModel.selectionKey &&
                            official[i].supportsReasoningEffort
                        ? _reasoningEffortLabelOf(
                            l,
                            widget.currentReasoningEffort,
                          )
                        : null,
                    badgeAccent: i == 0,
                    onHover: () => _onHoverModel(official[i]),
                    onTap: () => widget.onSelectModel(official[i]),
                  ),
              ],
              if (showExternal) ...[
                if (official.isNotEmpty && external.isNotEmpty)
                  Container(
                    height: 1,
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    color: c.border,
                  ),
                if (external.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
                    child: Text(
                      l.textStudio_modelExternalGroup,
                      style: UiText.sans(
                        11,
                        weight: FontWeight.w600,
                        color: c.faint,
                      ),
                    ),
                  ),
                  for (final opt in external)
                    _ModelPopoverOption(
                      key: _keyFor(opt.selectionKey),
                      option: opt,
                      selected:
                          opt.selectionKey == widget.activeModel.selectionKey,
                      highlighted:
                          hovered?.selectionKey == opt.selectionKey,
                      effortTag:
                          opt.selectionKey == widget.activeModel.selectionKey &&
                              opt.supportsReasoningEffort
                          ? _reasoningEffortLabelOf(
                              l,
                              widget.currentReasoningEffort,
                            )
                          : null,
                      badgeAccent: false,
                      onHover: () => _onHoverModel(opt),
                      onTap: () => widget.onSelectModel(opt),
                    ),
                ] else if (engine == TextStoryEngine.thirdParty) ...[
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(
                      l.textStudio_noThirdPartyModelsHint,
                      style: UiText.sans(11.5, color: c.muted, height: 1.45),
                    ),
                  ),
                ],
              ],
              if (engine != null) ...[
                Container(
                  height: 1,
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  color: c.border,
                ),
                Padding(
                  key: const Key('text-studio-engine-locked-hint'),
                  padding: const EdgeInsets.fromLTRB(10, 2, 10, 4),
                  child: Row(
                    spacing: 5,
                    children: [
                      Icon(Icons.lock_outline_rounded, size: 12, color: c.faint),
                      Expanded(
                        child: Text(
                          l.textStudio_engineLockedHint,
                          style: UiText.sans(10.5, color: c.faint),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    final submenu = hovered != null ? _buildSubmenu(context, hovered) : null;
    // 6px 透明桥接区：鼠标从模型行滑入右侧/左侧思考强度子菜单时不触发移出
    const bridge = SizedBox(width: 6);

    return KeyedSubtree(
      key: _rootKey,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: widget.submenuOnRight
            ? [
                mainCard,
                if (submenu != null) ...[bridge, submenu],
              ]
            : [
                if (submenu != null) ...[submenu, bridge],
                mainCard,
              ],
      ),
    );
  }
}

class _ReasoningEffortMenuRow extends StatefulWidget {
  const _ReasoningEffortMenuRow({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ReasoningEffortMenuRow> createState() =>
      _ReasoningEffortMenuRowState();
}

class _ReasoningEffortMenuRowState extends State<_ReasoningEffortMenuRow> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: _hover
                ? c.hover
                : (widget.selected
                      ? c.accent.withValues(alpha: .08)
                      : Colors.transparent),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.label,
                  style: UiText.sans(
                    12.5,
                    weight: widget.selected ? FontWeight.w600 : FontWeight.w400,
                    color: c.ink,
                  ),
                ),
              ),
              if (widget.selected)
                Icon(Icons.check_rounded, size: 14, color: c.accent),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModelPopoverOption extends StatefulWidget {
  const _ModelPopoverOption({
    super.key,
    required this.option,
    required this.selected,
    required this.highlighted,
    this.effortTag,
    required this.badgeAccent,
    required this.onHover,
    required this.onTap,
  });

  final TextModelOption option;
  final bool selected;
  final bool highlighted;
  final String? effortTag;
  final bool badgeAccent;
  final VoidCallback onHover;
  final VoidCallback onTap;

  @override
  State<_ModelPopoverOption> createState() => _ModelPopoverOptionState();
}

class _ModelPopoverOptionState extends State<_ModelPopoverOption> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final activeBg = _hover || widget.highlighted
        ? c.hover
        : (widget.selected
              ? c.accent.withValues(alpha: .08)
              : Colors.transparent);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        setState(() => _hover = true);
        widget.onHover();
      },
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7.5),
          decoration: BoxDecoration(
            color: activeBg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: 9,
            children: [
              _ModelProviderLogo(option: widget.option, size: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Row(
                      spacing: 6,
                      children: [
                        Flexible(
                          child: Text(
                            widget.option.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.sans(
                              12.5,
                              weight: FontWeight.w600,
                              color: c.ink,
                            ),
                          ),
                        ),
                        if (widget.effortTag != null)
                          Text(
                            widget.effortTag!,
                            style: UiText.sans(
                              11.5,
                              weight: FontWeight.w500,
                              color: c.muted,
                            ),
                          ),
                      ],
                    ),
                    Row(
                      spacing: 6,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: widget.badgeAccent
                                ? c.accent.withValues(alpha: .13)
                                : c.control,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            widget.option.badge,
                            style: UiText.mono(
                              9.5,
                              color: widget.badgeAccent ? c.accent : c.muted,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            widget.option.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.sans(10.5, color: c.faint),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (widget.option.supportsReasoningEffort)
                Icon(
                  Icons.chevron_right_rounded,
                  size: 15,
                  color: widget.highlighted || _hover ? c.ink : c.faint,
                )
              else if (widget.selected)
                Icon(Icons.check_rounded, size: 14, color: c.accent),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModelCapsuleTrigger extends StatefulWidget {
  const _ModelCapsuleTrigger({
    required this.active,
    required this.reasoningEffort,
    required this.open,
    required this.onTap,
  });

  final TextModelOption active;
  final String reasoningEffort;
  final bool open;
  final VoidCallback onTap;

  @override
  State<_ModelCapsuleTrigger> createState() => _ModelCapsuleTriggerState();
}

class _ModelCapsuleTriggerState extends State<_ModelCapsuleTrigger> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final showEffort = widget.active.supportsReasoningEffort;
    final trailingText = showEffort
        ? _reasoningEffortLabelOf(context.l10n, widget.reasoningEffort)
        : widget.active.badge;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: const Key('text-studio-model-capsule'),
        onTap: widget.onTap,
        child: Container(
          height: 28,
          padding: const EdgeInsets.fromLTRB(3, 2, 8, 2),
          decoration: BoxDecoration(
            color: _hover || widget.open ? c.hover : c.bg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: widget.open ? c.strong : c.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              Container(
                height: 22,
                padding: const EdgeInsets.symmetric(horizontal: 7),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.ink,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    _ModelProviderLogo(
                      option: widget.active,
                      size: 13,
                      monochromeColor: c.bg,
                    ),
                    Text(
                      widget.active.displayName,
                      style: UiText.sans(
                        11.5,
                        weight: FontWeight.w700,
                        color: c.bg,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                trailingText,
                style: showEffort
                    ? UiText.sans(11.5, weight: FontWeight.w500, color: c.muted)
                    : UiText.mono(11, color: c.muted),
              ),
              Icon(Icons.keyboard_arrow_down, size: 14, color: c.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _FullWidthChoiceBar<T> extends StatelessWidget {
  const _FullWidthChoiceBar({
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
  });

  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: c.control,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        spacing: 2,
        children: [
          for (final v in values)
            Expanded(
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(v),
                  child: Container(
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: v == selected ? c.raised : Colors.transparent,
                      borderRadius: BorderRadius.circular(5),
                      boxShadow: v == selected
                          ? [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: c.dark ? .35 : .08,
                                ),
                                blurRadius: 2,
                                offset: const Offset(0, 1),
                              ),
                            ]
                          : null,
                    ),
                    child: Text(
                      labelOf(v),
                      style: UiText.sans(
                        11.5,
                        weight: v == selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: v == selected ? c.ink : c.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PresetOverviewCard extends StatefulWidget {
  const _PresetOverviewCard({
    super.key,
    required this.presetId,
    required this.title,
    required this.badge,
    required this.description,
    required this.selected,
    required this.canApply,
    required this.stats,
    required this.onApply,
    this.onConfigureModules,
    this.onEdit,
    this.onDelete,
  });

  final String presetId;
  final String title;
  final String badge;
  final String description;
  final bool selected;
  final bool canApply;
  final String stats;
  final VoidCallback onApply;
  final VoidCallback? onConfigureModules;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  State<_PresetOverviewCard> createState() => _PresetOverviewCardState();
}

class _PresetOverviewCardState extends State<_PresetOverviewCard> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return MouseRegion(
      cursor: widget.canApply
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.canApply ? widget.onApply : null,
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: widget.selected
                  ? c.ink
                  : (_hover ? c.strong : c.border),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            spacing: 14,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(
                            14,
                            weight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        widget.badge,
                        style: UiText.sans(11, color: c.faint),
                      ),
                    ],
                  ),
                  Text(
                    widget.description,
                    style: UiText.sans(12, color: c.muted, height: 1.6),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  Text(
                    widget.stats,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.mono(11, color: c.faint, height: 1.45),
                  ),
                  Container(
                    padding: const EdgeInsets.only(top: 10),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: c.border)),
                    ),
                    child: Row(
                      children: [
                        if (widget.canApply)
                          UiChipButton(
                            key: Key('preset-apply-${widget.presetId}'),
                            height: 28,
                            onPressed: widget.onApply,
                            children: [
                              if (widget.selected)
                                Icon(Icons.check, size: 13, color: c.ink),
                              Text(
                                widget.selected
                                    ? l.textStudio_presetAppliedBtn
                                    : l.textStudio_presetApplyBtn,
                              ),
                            ],
                          )
                        else
                          Tooltip(
                            message: l.textStudio_presetCrossEngineGuard,
                            child: Text(
                              '—',
                              key: Key('preset-guard-${widget.presetId}'),
                              style: UiText.mono(11.5, color: c.faint),
                            ),
                          ),
                        const Spacer(),
                        if (widget.onConfigureModules != null)
                          _CardTinyIconBtn(
                            icon: Icons.view_module_outlined,
                            tooltip: '配置静态提示词模块',
                            onTap: widget.onConfigureModules!,
                          ),
                        if (widget.onEdit != null) ...[
                          const SizedBox(width: 2),
                          _CardTinyIconBtn(
                            icon: Icons.edit_outlined,
                            tooltip: l.textStudio_editPresetTitle,
                            onTap: widget.onEdit!,
                          ),
                        ],
                        if (widget.onDelete != null) ...[
                          const SizedBox(width: 2),
                          _CardTinyIconBtn(
                            icon: Icons.delete_outline,
                            tooltip: l.common_delete,
                            danger: true,
                            onTap: widget.onDelete!,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CardTinyIconBtn extends StatefulWidget {
  const _CardTinyIconBtn({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool danger;

  @override
  State<_CardTinyIconBtn> createState() => _CardTinyIconBtnState();
}

class _CardTinyIconBtnState extends State<_CardTinyIconBtn> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hover
                  ? (widget.danger ? c.error.withValues(alpha: .12) : c.hover)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Icon(
              widget.icon,
              size: 13.5,
              color: _hover
                  ? (widget.danger ? c.error : c.ink)
                  : c.faint,
            ),
          ),
        ),
      ),
    );
  }
}

class _DialogSliderRow extends StatelessWidget {
  const _DialogSliderRow({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Row(
          children: [
            Text(label, style: UiText.sans(11.5, color: c.muted)),
            const Spacer(),
            Text(valueText, style: UiText.mono(11.5, color: c.ink)),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3.5,
            activeTrackColor: c.accent,
            inactiveTrackColor: c.control,
            thumbColor: c.ink,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _StoryModePill extends StatefulWidget {
  const _StoryModePill({required this.mode, required this.onTap});

  final TextStoryMode mode;
  final VoidCallback onTap;

  @override
  State<_StoryModePill> createState() => _StoryModePillState();
}

class _StoryModePillState extends State<_StoryModePill> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final isAdv = widget.mode == TextStoryMode.adventure;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: const Key('text-studio-mode-pill'),
        onTap: widget.onTap,
        child: Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: _hover ? c.hover : c.control,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _hover ? c.strong : c.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              Icon(
                isAdv ? Icons.explore_outlined : Icons.edit_note_rounded,
                size: 13,
                color: _hover ? c.ink : c.muted,
              ),
              Text(
                isAdv ? l.textStudio_modeAdventure : l.textStudio_modeStory,
                style: UiText.sans(
                  11,
                  weight: FontWeight.w500,
                  color: _hover ? c.ink : c.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolbarIconBtn extends StatefulWidget {
  const _ToolbarIconBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  State<_ToolbarIconBtn> createState() => _ToolbarIconBtnState();
}

class _ToolbarIconBtnState extends State<_ToolbarIconBtn> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: widget.active
                  ? c.accent.withValues(alpha: .12)
                  : (_hover ? c.hover : Colors.transparent),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Icon(
              widget.icon,
              size: 15,
              color: widget.active ? c.accent : (_hover ? c.ink : c.muted),
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolbarTextBtn extends StatefulWidget {
  const _ToolbarTextBtn({
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  State<_ToolbarTextBtn> createState() => _ToolbarTextBtnState();
}

class _ToolbarTextBtnState extends State<_ToolbarTextBtn> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: widget.active
                  ? c.accent.withValues(alpha: .12)
                  : (_hover ? c.hover : Colors.transparent),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              widget.label,
              style: UiText.sans(
                12.5,
                weight: FontWeight.w600,
                color: widget.active ? c.accent : (_hover ? c.ink : c.muted),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// #4 + #6 书页化极简画布顶栏：去除回合胶囊、字数与图例噪音，
/// 在大标题正下方、横线上方提供可选副标/题记槽位（空则零占位，点击或悬停可随时编辑）。
class _StoryCanvasBookHeader extends StatefulWidget {
  const _StoryCanvasBookHeader({
    super.key,
    required this.story,
    this.onUpdateSubtitle,
  });

  final TextStory story;
  final ValueChanged<String>? onUpdateSubtitle;

  @override
  State<_StoryCanvasBookHeader> createState() => _StoryCanvasBookHeaderState();
}

class _StoryCanvasBookHeaderState extends State<_StoryCanvasBookHeader> {
  bool _hover = false;
  bool _editingSubtitle = false;
  late final TextEditingController _subtitleCtrl = TextEditingController(
    text: widget.story.subtitle,
  );
  final FocusNode _subtitleFocus = FocusNode();

  @override
  void didUpdateWidget(covariant _StoryCanvasBookHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_editingSubtitle && oldWidget.story.subtitle != widget.story.subtitle) {
      _subtitleCtrl.text = widget.story.subtitle;
    }
  }

  @override
  void dispose() {
    _subtitleCtrl.dispose();
    _subtitleFocus.dispose();
    super.dispose();
  }

  void _beginEdit() {
    if (widget.onUpdateSubtitle == null) return;
    setState(() {
      _editingSubtitle = true;
      _subtitleCtrl.text = widget.story.subtitle;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _subtitleFocus.requestFocus();
    });
  }

  void _commitSubtitle() {
    if (!_editingSubtitle) return;
    final next = _subtitleCtrl.text.trim();
    setState(() => _editingSubtitle = false);
    if (next != widget.story.subtitle.trim()) {
      widget.onUpdateSubtitle?.call(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final story = widget.story;
    final hasSubtitle = story.subtitle.trim().isNotEmpty;
    final canEdit = widget.onUpdateSubtitle != null;
    final isZh = Localizations.localeOf(context).languageCode.startsWith('zh');

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Container(
        key: const Key('text-studio-canvas-header'),
        padding: const EdgeInsets.only(bottom: 18),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.border)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (story.isForked)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    Icon(Icons.call_split_rounded, size: 11, color: c.faint),
                    Text(
                      story.forkedFromStoryTitle != null
                          ? '分支自「${story.forkedFromStoryTitle}」'
                          : '平行分支',
                      style: UiText.sans(11, color: c.faint),
                    ),
                  ],
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    story.title,
                    style: UiText.sans(
                      23,
                      weight: FontWeight.w700,
                      color: c.ink,
                      height: 1.3,
                    ).copyWith(letterSpacing: -0.35),
                  ),
                ),
                if (canEdit && !hasSubtitle && !_editingSubtitle)
                  AnimatedOpacity(
                    opacity: _hover ? 1 : 0,
                    duration: const Duration(milliseconds: 140),
                    child: IgnorePointer(
                      ignoring: !_hover,
                      child: InkWell(
                        key: const Key('text-studio-add-subtitle-btn'),
                        onTap: _beginEdit,
                        borderRadius: BorderRadius.circular(5),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          child: Text(
                            isZh ? '+ 副标/题记' : '+ Subtitle',
                            style: UiText.sans(11, color: c.faint),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (_editingSubtitle)
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Focus(
                  onFocusChange: (focused) {
                    if (!focused) _commitSubtitle();
                  },
                  child: TextField(
                    key: const Key('text-studio-subtitle-input'),
                    controller: _subtitleCtrl,
                    focusNode: _subtitleFocus,
                    maxLines: 3,
                    minLines: 1,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _commitSubtitle(),
                    style: UiText.sans(12.5, color: c.muted, height: 1.55),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: isZh
                          ? '输入副标、卷首题记或时间地点（清空即可隐藏）'
                          : 'Add an optional subtitle or epigraph (empty to hide)',
                      hintStyle: UiText.sans(12.5, color: c.faint),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      filled: true,
                      fillColor: c.panel,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: BorderSide(color: c.strong),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: BorderSide(color: c.accent),
                      ),
                    ),
                  ),
                ),
              )
            else if (hasSubtitle)
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: MouseRegion(
                  cursor: canEdit
                      ? SystemMouseCursors.text
                      : SystemMouseCursors.basic,
                  child: GestureDetector(
                    onTap: canEdit ? _beginEdit : null,
                    child: Text(
                      story.subtitle.trim(),
                      key: const Key('text-studio-story-subtitle'),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(12.5, color: c.muted, height: 1.55),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EngineChoiceCard extends StatelessWidget {
  const _EngineChoiceCard({
    super.key,
    required this.selected,
    this.enabled = true,
    required this.accentColor,
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });

  final bool selected;
  final bool enabled;
  final Color accentColor;
  final Widget icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Opacity(
      opacity: enabled ? 1.0 : 0.56,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: GestureDetector(
          onTap: enabled ? onTap : null,
          child: Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: selected ? accentColor.withValues(alpha: .10) : c.page,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected ? accentColor : c.border,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 5,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    icon,
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          12.5,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  description,
                  style: UiText.sans(10.5, color: c.muted, height: 1.4),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeChoiceCard extends StatelessWidget {
  const _ModeChoiceCard({
    required this.selected,
    required this.accentColor,
    required this.title,
    required this.badge,
    required this.description,
    required this.onTap,
  });

  final bool selected;
  final Color accentColor;
  final String title;
  final String badge;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected ? accentColor.withValues(alpha: .10) : c.page,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? accentColor : c.border,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: UiText.sans(
                        12.5,
                        weight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                  ),
                  Text(
                    badge,
                    style: UiText.mono(
                      10,
                      color: selected ? accentColor : c.faint,
                    ),
                  ),
                ],
              ),
              Text(
                description,
                style: UiText.sans(11, color: c.muted, height: 1.45),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Expanded(child: Text(label, style: UiText.sans(12, color: c.ink))),
              UiSwitch(value: value),
            ],
          ),
        ),
      ),
    );
  }
}

/// 画布无损压缩检查点分隔条：上方原文全部保留，支持查看/编辑摘要与撤销压缩。
class _CompactionCheckpointDivider extends StatelessWidget {
  const _CompactionCheckpointDivider({
    super.key,
    required this.checkpoint,
    required this.onViewEdit,
    required this.onUndo,
  });

  final TextStoryCompactionCheckpoint checkpoint;
  final VoidCallback onViewEdit;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Expanded(child: Divider(height: 1, color: c.border)),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: c.raised,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: c.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                Icon(Icons.compress_rounded, size: 13, color: c.accent),
                Text(
                  l.textStudio_compactionDividerLabel(
                    checkpoint.compactedBlockCount,
                  ),
                  style: UiText.sans(11, weight: FontWeight.w500, color: c.muted),
                ),
                Container(width: 1, height: 11, color: c.border),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    key: Key('text-studio-compaction-edit-${checkpoint.id}'),
                    onTap: onViewEdit,
                    child: Text(
                      l.textStudio_compactionViewEdit,
                      style: UiText.sans(
                        11,
                        weight: FontWeight.w600,
                        color: c.accent,
                      ),
                    ),
                  ),
                ),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    key: Key('text-studio-compaction-undo-${checkpoint.id}'),
                    onTap: onUndo,
                    child: Text(
                      l.textStudio_compactionUndo,
                      style: UiText.sans(11, color: c.faint),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Divider(height: 1, color: c.border)),
        ],
      ),
    );
  }
}

class _CompactionSummaryDialog extends StatefulWidget {
  const _CompactionSummaryDialog({required this.checkpoint});

  final TextStoryCompactionCheckpoint checkpoint;

  @override
  State<_CompactionSummaryDialog> createState() =>
      _CompactionSummaryDialogState();
}

class _CompactionSummaryDialogState extends State<_CompactionSummaryDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.checkpoint.summary,
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return Dialog(
      backgroundColor: c.raised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 540),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.border)),
              ),
              child: Row(
                children: [
                  Icon(Icons.compress_rounded, size: 16, color: c.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l.textStudio_compactionDividerLabel(
                        widget.checkpoint.compactedBlockCount,
                      ),
                      style: UiText.sans(
                        13.5,
                        weight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                  ),
                  _ToolbarIconBtn(
                    icon: Icons.close,
                    tooltip: l.common_close,
                    onTap: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: TextStudioInputField(
                  key: const Key('text-studio-compaction-summary-input'),
                  controller: _ctrl,
                  minLines: 8,
                  maxLines: 14,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.border)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  UiChipButton(
                    onPressed: () => Navigator.pop(context),
                    children: [Text(l.common_cancel)],
                  ),
                  UiChipButton(
                    key: const Key('text-studio-compaction-save-btn'),
                    primary: true,
                    onPressed: () => Navigator.pop(context, _ctrl.text.trim()),
                    children: [Text(l.textStudio_saveEdit)],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 方案 B：动态微场景应用内独立可拖拽、可缩放悬浮大窗（单活 WebView2 实例从侧栏平滑迁出，
/// 不遮挡最右侧文本 Agent 工匠侧栏，便于一边调教组件一边看大窗实时生效）。
class _StoryScenePopoutWindow extends StatelessWidget {
  const _StoryScenePopoutWindow({
    required this.bounds,
    required this.offset,
    required this.size,
    required this.sceneCards,
    required this.activeCard,
    required this.generating,
    required this.paused,
    required this.hiddenForModal,
    required this.viewportBuilder,
    required this.onMoveDelta,
    required this.onResizeDelta,
    required this.onSelectScene,
    required this.onDockBack,
    required this.onTogglePaused,
    this.onRollback,
    required this.onSetState,
    required this.onSendAction,
    required this.onFillInput,
  });

  final Size bounds;
  final Offset offset;
  final Size size;
  final List<TextStoryBoardCard> sceneCards;
  final TextStoryBoardCard activeCard;
  final bool generating;
  final bool paused;
  final bool hiddenForModal;
  final TextSceneViewportBuilder? viewportBuilder;
  final ValueChanged<Offset> onMoveDelta;
  final ValueChanged<Offset> onResizeDelta;
  final ValueChanged<String> onSelectScene;
  final VoidCallback onDockBack;
  final VoidCallback onTogglePaused;
  final VoidCallback? onRollback;
  final void Function(Map<String, dynamic> patch) onSetState;
  final void Function(String text, TextComposerMode mode) onSendAction;
  final void Function(String text, TextComposerMode mode) onFillInput;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final maxW = math.max(360.0, math.min(1080.0, bounds.width - 24));
    final maxH = math.max(260.0, math.min(760.0, bounds.height - 24));
    final minW = math.min(440.0, maxW);
    final minH = math.min(300.0, maxH);
    final w = size.width.clamp(minW, maxW);
    final h = size.height.clamp(minH, maxH);
    final maxLeft = math.max(8.0, bounds.width - w - 8);
    final maxTop = math.max(8.0, bounds.height - h - 8);
    final left = offset.dx.clamp(8.0, maxLeft);
    final top = offset.dy.clamp(8.0, maxTop);

    return Positioned(
      left: left,
      top: top,
      width: w,
      height: h,
      child: Material(
        key: const Key('text-studio-scene-popout'),
        color: Colors.transparent,
        child: Container(
          decoration: BoxDecoration(
            color: c.raised,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.strong),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: c.dark ? .48 : .18),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 可拖拽标题栏
                  GestureDetector(
                    key: const Key('text-studio-scene-popout-drag-handle'),
                    behavior: HitTestBehavior.opaque,
                    onPanUpdate: (details) => onMoveDelta(details.delta),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.grab,
                      child: Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: c.panel,
                          border: Border(bottom: BorderSide(color: c.border)),
                        ),
                        child: Row(
                          spacing: 6,
                          children: [
                            Expanded(
                              child: sceneCards.length <= 1
                                  ? Align(
                                      alignment: Alignment.centerLeft,
                                      child: TextBoardCardTitleBadge(
                                        card: activeCard,
                                        active: true,
                                        fontSize: 12,
                                        fallbackTitle:
                                            l.textStudio_scenePopoutTitle,
                                      ),
                                    )
                                  : SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: Row(
                                        spacing: 4,
                                        children: [
                                          for (final sc in sceneCards)
                                            InkWell(
                                              onTap: () => onSelectScene(sc.id),
                                              borderRadius:
                                                  BorderRadius.circular(5),
                                              child: TextBoardCardTitleBadge(
                                                card: sc,
                                                active: sc.id == activeCard.id,
                                                isTab: true,
                                                fontSize: 11.5,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                            ),
                            if (onRollback != null)
                              KeyedSubtree(
                                key: const Key(
                                  'text-studio-scene-popout-rollback',
                                ),
                                child: _ToolbarIconBtn(
                                  icon: Icons.undo_rounded,
                                  tooltip: l.textStudio_sceneRollbackTooltip,
                                  onTap: onRollback!,
                                ),
                              ),
                            _ToolbarIconBtn(
                              icon: paused
                                  ? Icons.play_arrow_rounded
                                  : Icons.pause_rounded,
                              tooltip: paused
                                  ? l.textStudio_sceneResume
                                  : l.textStudio_scenePause,
                              onTap: onTogglePaused,
                            ),
                            Tooltip(
                              message: l.textStudio_sceneDockBack,
                              child: InkWell(
                                key: const Key('text-studio-scene-popout-dock'),
                                onTap: onDockBack,
                                borderRadius: BorderRadius.circular(6),
                                child: Container(
                                  height: 24,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.control,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: c.border),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: 4,
                                    children: [
                                      Icon(
                                        Icons.close_fullscreen_rounded,
                                        size: 12.5,
                                        color: c.ink,
                                      ),
                                      Text(
                                        l.textStudio_sceneDockBack,
                                        style: UiText.sans(
                                          11,
                                          weight: FontWeight.w500,
                                          color: c.ink,
                                        ),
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
                  ),
                  // 单活沙盒画布区
                  Expanded(
                    child: ColoredBox(
                      color: c.bg,
                      child: viewportBuilder != null
                          ? viewportBuilder!(
                              context,
                              card: activeCard,
                              generating: generating,
                              paused: paused,
                              hiddenForModal: hiddenForModal,
                              onSetState: onSetState,
                              onSendAction: onSendAction,
                              onFillInput: onFillInput,
                            )
                          : Center(
                              child: Text(
                                activeCard.summary.isNotEmpty
                                    ? activeCard.summary
                                    : activeCard.title,
                                style: UiText.sans(12, color: c.muted),
                              ),
                            ),
                    ),
                  ),
                ],
              ),
              // 右下角缩放手柄
              Positioned(
                right: 0,
                bottom: 0,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeUpLeftDownRight,
                  child: GestureDetector(
                    key: const Key('text-studio-scene-popout-resize-handle'),
                    behavior: HitTestBehavior.opaque,
                    onPanUpdate: (details) => onResizeDelta(details.delta),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: Align(
                        alignment: Alignment.bottomRight,
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: Icon(
                            Icons.drag_handle_rounded,
                            size: 11,
                            color: c.faint,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 文本工作台左右侧栏边界拖拽调宽手柄（8px 隐形热区，悬停/拖拽时高亮 2px 竖线，双击恢复默认宽）。
class _SidebarResizeDivider extends StatefulWidget {
  const _SidebarResizeDivider({
    super.key,
    required this.tooltip,
    required this.onDragStart,
    required this.onDragDelta,
    required this.onDragEnd,
    required this.onDoubleTap,
  });

  final String tooltip;
  final VoidCallback onDragStart;
  final ValueChanged<double> onDragDelta;
  final VoidCallback onDragEnd;
  final VoidCallback onDoubleTap;

  @override
  State<_SidebarResizeDivider> createState() => _SidebarResizeDividerState();
}

class _SidebarResizeDividerState extends State<_SidebarResizeDivider> {
  var _hovered = false;
  var _dragging = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final active = _hovered || _dragging;
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 650),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: (_) {
            setState(() => _dragging = true);
            widget.onDragStart();
          },
          onHorizontalDragUpdate: (details) {
            widget.onDragDelta(details.delta.dx);
          },
          onHorizontalDragEnd: (_) {
            setState(() => _dragging = false);
            widget.onDragEnd();
          },
          onHorizontalDragCancel: () {
            setState(() => _dragging = false);
            widget.onDragEnd();
          },
          onDoubleTap: widget.onDoubleTap,
          child: SizedBox.expand(
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 110),
                width: active ? 2 : 0,
                decoration: BoxDecoration(
                  color: _dragging
                      ? c.accent
                      : (_hovered
                            ? c.accent.withValues(alpha: .55)
                            : Colors.transparent),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 轻量监听底部悬浮输入岛的实际渲染高度，自动同步 `ListView` 底部留白，避免遮挡末段正文。
class _FloatingDockSizeObserver extends SingleChildRenderObjectWidget {
  const _FloatingDockSizeObserver({
    required this.onHeightChanged,
    required super.child,
  });

  final ValueChanged<double> onHeightChanged;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFloatingDockSizeObserver(onHeightChanged);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderFloatingDockSizeObserver renderObject,
  ) {
    renderObject.onHeightChanged = onHeightChanged;
  }
}

class _RenderFloatingDockSizeObserver extends RenderProxyBox {
  _RenderFloatingDockSizeObserver(this.onHeightChanged);

  ValueChanged<double> onHeightChanged;
  double? _lastReported;

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (h > 0 && (_lastReported == null || (h - _lastReported!).abs() > 1.0)) {
      _lastReported = h;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        onHeightChanged(h);
      });
    }
  }
}
