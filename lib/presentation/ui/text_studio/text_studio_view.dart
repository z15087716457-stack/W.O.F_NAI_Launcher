import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../prompt_assistant/models/prompt_task_definitions.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../agent/agent_mark.dart';
import '../kit/ui_colors.dart';
import '../work_library/jacket.dart' show literaryType, printImage;
import '../kit/ui_anchored_menu.dart';
import '../kit/ui_inputs.dart';
import '../writing_studio/writing_studio_contract.dart'
    show WritingArchivistPalette;
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_studio_dialog.dart';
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
import 'text_worldline_dialog.dart';

part 'adventure_header.dart';
part 'scenario_shelf.dart';

/// 文本工作区主视图（纯 UI 层，严格遵循 ui_shell_boundary 边界）。
class TextStudioView extends StatefulWidget {
  const TextStudioView({
    super.key,
    required this.data,
    required this.actions,
    this.sceneViewportBuilder,
  });

  static const storyToolbarHeight = 43.0;

  final TextStudioViewData data;
  final TextStudioActions actions;
  final TextSceneViewportBuilder? sceneViewportBuilder;

  @override
  State<TextStudioView> createState() => _TextStudioViewState();
}

enum _ToolbarPopover { model, readingPrefs, cast, lore, role, more }

class _TextStudioViewState extends State<TextStudioView> {
  var _leftOpen = true;
  var _preferRight = false;
  AxisDirection? _floatingPanel;
  var _rightOpen = true;
  var _zenMode = false;
  String? _highlightedLoreId;
  _ToolbarPopover? _openPopover;
  UiPopoverAnchor? _popoverAnchor;
  var _modelSubmenuOnRight = true;
  var _presetsPageTab = 0; // 0 = 开局剧本, 1 = 引擎预设
  TextStoryEngine? _presetEngineTab;
  TextStoryEngine? _scenarioEngineFilter;
  String _scenarioSearch = '';
  final _scenarioFocus = FocusNode();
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
  OverlayEntry? _contextPopoverEntry;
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
    _rightOpen = !_standard;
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
    if (oldWidget.data.workbenchScope != widget.data.workbenchScope ||
        oldStory?.isThirdPartyEngine != nextStory?.isThirdPartyEngine) {
      _rightOpen = !_standard;
      _leftOpen = true;
      _zenMode = false;
    }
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

  Future<void> _openBranchGame(TextStory story) async {
    final actions = widget.actions.worldline!;
    actions.viewing(true);
    final tail = story.blocks.last.id;
    try {
      await _runWithModalGuard(
        () => widget.actions.branchGame!(context, story),
      );
    } finally {
      actions.viewing(false);
      if (mounted && widget.data.activeStory?.blocks.lastOrNull?.id != tail) {
        _engageFollowBottom(animate: false);
      }
    }
  }

  Future<void> _worldline(TextStory story, [TextStoryBlock? focus]) async {
    if (widget.data.generating || widget.data.compacting) return;
    final moved = await _runWithModalGuard(
      () => showStoryWorldline(
        context,
        story,
        widget.actions.worldline!,
        focus: focus,
        orbit: widget.actions.orbit,
      ),
    );
    if (moved && mounted) _engageFollowBottom(animate: false);
  }

  void _fillComposerFromScene(String text, TextComposerMode mode) {
    _composerFillNotifier.value = (text: text, mode: mode);
  }

  @override
  void dispose() {
    _closeContextPopover();
    _scrollController.removeListener(_updateScrollToBottom);
    _titleController.dispose();
    _titleFocus.dispose();
    _scenarioFocus.dispose();
    _scrollController.dispose();
    _composerFillNotifier.dispose();
    super.dispose();
  }

  void _showPane(AxisDirection direction, bool floating, bool shown) =>
      setState(() {
        if (floating) {
          _floatingPanel = direction;
          return;
        }
        _preferRight = direction == AxisDirection.right;
        if (_preferRight) {
          _rightOpen = !shown;
        } else {
          _leftOpen = !shown;
        }
        _zenMode = !_leftOpen && !_rightOpen;
      });

  bool _rpNarrow = false, _rpTight = false, _rpTiny = false;
  void _openAdventureMenu(
    BuildContext anchor, {
    required bool wide,
    required bool tight,
    required bool tiny,
  }) {
    _rpNarrow = !wide;
    _rpTight = tight;
    _rpTiny = tiny;
    _toggleToolbarPopover(_ToolbarPopover.more, anchor);
  }

  void _morePage(_ToolbarPopover which) {
    setState(() => _openPopover = which);
  }

  void _savePoint(TextStory story) {
    final point = story.blocks.last;
    if (story.timeline.notes.containsKey(TextWorldline.key(point))) {
      _worldline(story, point);
      return;
    }
    final d = point.createdAt.toLocal();
    final note =
        '${d.month}/${d.day}  ${d.hour.toString().padLeft(2, "0")}:${d.minute.toString().padLeft(2, "0")}';
    widget.actions.worldline!.mark(story.id, point, note);
  }

  Future<void> _editAdventureTitle(TextStory story) async {
    final l = context.l10n;
    var title = story.title, caption = story.subtitle;
    await _runWithModalGuard(
      () => showStudioDialog<void>(
        context: context,
        builder: (ctx) => StudioDialogFrame(
          width: 430,
          title: l.textStudio_storyTitleLabel,
          body: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              UiTextInput(
                autofocus: true,
                selectAll: true,
                value: title,
                onChanged: (s) => title = s,
              ),
              if (widget.actions.onUpdateSubtitle != null)
                UiTextInput(
                  value: caption,
                  hint: l.wlSubtitle,
                  onChanged: (s) => caption = s,
                ),
            ],
          ),
          actions: [
            UiBtn(
              tone: UiBtnTone.ghost,
              onTap: () => Navigator.pop(ctx),
              children: [Text(l.common_cancel)],
            ),
            UiBtn(
              tone: UiBtnTone.solid,
              onTap: () {
                if (title.trim().isNotEmpty && title.trim() != story.title) {
                  widget.actions.onRenameStory(title.trim());
                }
                if (caption.trim() != story.subtitle) {
                  widget.actions.onUpdateSubtitle?.call(caption.trim());
                }
                Navigator.pop(ctx);
              },
              children: [Text(l.common_save)],
            ),
          ],
        ),
      ),
    );
  }

  Widget _roleMenu(TextStory story) {
    final a = widget.actions, l = context.l10n;
    return UiMenu(
      width: 242,
      onClose: _dismissPopover,
      items: [
        if (a.onBindStoryPersona != null) ...[
          UiMenuItem(
            label: l.rpNobody,
            glyph: UiGlyphs.user,
            checked: story.personaId == null,
            onTap: () => a.onBindStoryPersona!(story.id, null),
          ),
          for (final p in widget.data.personas.where((p) => !p.isEntity))
            UiMenuItem(
              label: p.name,
              glyph: UiGlyphs.user,
              checked: story.personaId == p.id,
              onTap: () => a.onBindStoryPersona!(story.id, p.id),
            ),
        ],
        if (a.onCreatePersona != null)
          UiMenuItem(
            label: l.gen_addCharacter,
            glyph: UiGlyphs.userPlus,
            divider: true,
            onTap: _openPersonaQuickCreateDialog,
          ),
        if (a.onOpenCharacterLibrary != null)
          UiMenuItem(
            label: l.wlCharacters,
            glyph: UiGlyphs.folder,
            onTap: () => a.onOpenCharacterLibrary!(null),
          ),
      ],
    );
  }

  List<UiMenuItem> _rpActions(TextStory story) {
    final a = widget.actions,
        l = context.l10n,
        enabled = !widget.data.generating && !widget.data.compacting;
    final records = story.blocks.isNotEmpty && a.worldline != null;
    return [
      if (_rpTiny && records)
        UiMenuItem(
          label: l.gwWorlds,
          glyph: UiGlyphs.branch,
          enabled: enabled,
          onTap: () => _worldline(story),
        ),
      if (_rpTight && records)
        UiMenuItem(
          label: l.gwRouteSave,
          glyph: UiGlyphs.pin,
          enabled: enabled,
          onTap: () => _savePoint(story),
        ),
      if (_rpTiny && a.onToggleAgent != null)
        UiMenuItem(
          label: l.textStudio_agentToggleTooltip,
          glyph: UiGlyphs.spark,
          onTap: a.onToggleAgent!,
        ),
      if (_rpNarrow)
        UiMenuItem(
          label: l.textStudio_readingPrefsTitle,
          glyph: UiGlyphs.book,
          keepOpen: true,
          onTap: () => _morePage(_ToolbarPopover.readingPrefs),
        ),
      if (a.onBindStoryPersona != null ||
          a.onCreatePersona != null ||
          a.onOpenCharacterLibrary != null)
        UiMenuItem(
          key: const Key('text-studio-topbar-persona-btn'),
          label: l.rpHero,
          subtitle: widget.data.activePersona?.name,
          glyph: UiGlyphs.user,
          keepOpen: true,
          onTap: () => _morePage(_ToolbarPopover.role),
        ),
      UiMenuItem(
        label: l.common_rename,
        glyph: UiGlyphs.pencil,
        onTap: () => _editAdventureTitle(story),
      ),
      if (a.onOpenGames != null)
        UiMenuItem(
          label: l.wlGames,
          glyph: UiGlyphs.arrowLeft,
          onTap: a.onOpenGames!,
        ),
    ];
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
    if (which == _ToolbarPopover.cast || which == _ToolbarPopover.lore) {
      setState(() {
        _openPopover = which;
        _popoverAnchor = UiPopoverAnchor(
          box.localToGlobal(const Offset(0, -6)),
          alignBottom: true,
        );
      });
      return;
    }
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
    final reduceAnimations = studioDialogReduceAnimations(context);
    final titleCtrl = TextEditingController();
    final openingCtrl = TextEditingController();

    final created = await _runWithModalGuard(
      () => showStudioDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) {
            final showPersona =
                engine == TextStoryEngine.thirdParty &&
                widget.data.personas.any((p) => !p.isEntity);
            final showFolder = widget.data.folders.isNotEmpty;

            Widget buildPersonaField() => StudioField(
              label: '主角档案',
              trailing: '展开 {{user}}',
              child: StudioSelect<String>(
                value: selectedPersonaId ?? '',
                placeholder: '不绑定主角',
                options: [
                  const StudioSelectOption<String>(value: '', label: '不绑定主角'),
                  for (final p in widget.data.personas.where(
                    (e) => !e.isEntity,
                  ))
                    StudioSelectOption<String>(
                      value: p.id,
                      label: p.name,
                      subtitle: p.isDefault ? '默认主角' : null,
                    ),
                ],
                onChanged: (v) => setDialogState(
                  () => selectedPersonaId = v.isEmpty ? null : v,
                ),
              ),
            );

            Widget buildFolderField() => StudioField(
              label: '所属文件夹',
              trailing: '可选',
              child: StudioSelect<String>(
                value: selectedFolderId ?? '',
                placeholder: '不归入文件夹（根目录）',
                options: [
                  const StudioSelectOption<String>(
                    value: '',
                    label: '不归入文件夹（根目录）',
                  ),
                  for (final f in widget.data.folders)
                    StudioSelectOption<String>(value: f.id, label: f.name),
                ],
                onChanged: (v) => setDialogState(
                  () => selectedFolderId = v.isEmpty ? null : v,
                ),
              ),
            );

            return StudioDialogFrame(
              width: 520,
              title: isNaiStoryOnly
                  ? '新建 NovelAI 小说续写'
                  : (isAdventureOnly ? '新建互动冒险' : l.textStudio_newStoryTitle),
              subtitle: isNaiStoryOnly
                  ? '配置书名与开篇场景，立即使用 NovelAI 官方续写引擎。'
                  : '选择底层驱动引擎并配置主角与开篇场景，引擎在创建后锁定。',
              onClose: () => Navigator.pop(ctx, false),
              footerLeading: Text(
                engine == TextStoryEngine.thirdParty
                    ? 'Pi 引擎 · 默认启用缓存与思维链'
                    : 'NovelAI 官方 · 经典滑窗续写模式',
              ),
              actions: [
                StudioDialogBtn(
                  label: l.common_cancel,
                  onPressed: () => Navigator.pop(ctx, false),
                ),
                StudioDialogBtn(
                  label: l.textStudio_createAndStart,
                  tone: StudioDialogBtnTone.primary,
                  onPressed: () => Navigator.pop(ctx, true),
                ),
              ],
              body: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 14,
                  children: [
                    if (!isNaiStoryOnly)
                      StudioField(
                        label: l.textStudio_engineLabel,
                        trailing: l.textStudio_engineLockedHint,
                        child: Row(
                          spacing: 10,
                          children: [
                            Expanded(
                              child: _EngineChoiceCard(
                                key: const Key('new-story-engine-official'),
                                selected: engine == TextStoryEngine.officialNai,
                                accentColor: c.ink,
                                icon: const TextStoryEngineBadge(
                                  engine: TextStoryEngine.officialNai,
                                  size: 16,
                                ),
                                title: l.textStudio_engineOfficial,
                                description: l.textStudio_engineOfficialDesc,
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
                                key: const Key('new-story-engine-third-party'),
                                selected: engine == TextStoryEngine.thirdParty,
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
                      ),
                    if (!isNaiStoryOnly &&
                        !isAdventureOnly &&
                        engine == TextStoryEngine.officialNai)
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
                    StudioField(
                      label: l.textStudio_storyTitleLabel,
                      child: StudioTextField(
                        controller: titleCtrl,
                        hint: l.textStudio_storyTitleHint,
                        autofocus: true,
                      ),
                    ),
                    if (showPersona && showFolder)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 10,
                        children: [
                          Expanded(child: buildPersonaField()),
                          Expanded(child: buildFolderField()),
                        ],
                      )
                    else if (showPersona)
                      buildPersonaField()
                    else if (showFolder)
                      buildFolderField(),
                    StudioField(
                      label: l.textStudio_openingLabel,
                      trailing: '可选',
                      child: StudioTextField(
                        controller: openingCtrl,
                        hint: l.textStudio_openingHint,
                        minLines: 3,
                        maxLines: 5,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );

    if (created == true) {
      final finalTitle = titleCtrl.text.trim();
      final finalOpening = openingCtrl.text.trim();
      if (widget.actions.onCreateStoryDetailed != null) {
        widget.actions.onCreateStoryDetailed!(
          mode: mode,
          title: finalTitle,
          opening: finalOpening,
          engine: engine,
          personaId: engine == TextStoryEngine.thirdParty
              ? (selectedPersonaId ?? '')
              : '',
          folderId: selectedFolderId,
        );
      } else {
        widget.actions.onCreateStory(
          mode: mode,
          title: finalTitle,
          opening: finalOpening,
          engine: engine,
        );
      }
    }
    disposeAfterStudioDialog([
      titleCtrl,
      openingCtrl,
    ], reduceAnimations: reduceAnimations);
  }

  void _closeContextPopover() {
    _contextPopoverEntry?.remove();
    _contextPopoverEntry = null;
  }

  void _toggleContextPopover([Rect? triggerRect]) {
    if (_contextPopoverEntry != null) {
      _closeContextPopover();
      return;
    }
    final assembly = widget.data.contextAssembly;
    final story = widget.data.activeStory;
    if (assembly == null && story == null) return;
    final c = context.ui;
    final l = context.l10n;
    final p = TextStudioContextPalette.of(c);
    final isThirdParty = story?.isThirdPartyEngine == true;
    final activeModel = widget.data.activeModel;

    if (isThirdParty && story != null) {
      final stats = widget.data.thirdPartyContextStats;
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
      final totalTok =
          widget.data.piContextTokens ?? effectiveStats.estimatedTotalTokens;
      final extraOverhead = math.max(
        0,
        totalTok - effectiveStats.estimatedTotalTokens,
      );
      final segments = <ContextBudgetSegment>[
        ContextBudgetSegment(
          id: 'static',
          label: '静态前缀',
          tokens: effectiveStats.staticTokens,
          color: p.staticPrefix,
        ),
        ContextBudgetSegment(
          id: 'lore',
          label: '世界书',
          tokens: effectiveStats.loreTokens,
          color: p.lore,
        ),
        ContextBudgetSegment(
          id: 'board',
          label: '动态面板',
          tokens: effectiveStats.boardTokens,
          color: p.board,
        ),
        ContextBudgetSegment(
          id: 'persona',
          label: '人设设定',
          tokens: effectiveStats.personaTokens + effectiveStats.notesTokens,
          color: p.personaNotes,
        ),
        ContextBudgetSegment(
          id: 'story',
          label: '剧情正文',
          tokens: effectiveStats.storyTokens,
          color: p.story,
        ),
      ];
      _contextPopoverEntry = showTextStudioContextPopover(
        context: context,
        popoverKey: const Key('text-studio-third-party-context-popover'),
        triggerRect: triggerRect,
        totalTokens: totalTok,
        windowTokens: windowTokens,
        segments: segments,
        extraOverheadTokens: extraOverhead,
        compactionThreshold: story.params.autoCompact
            ? story.params.autoCompactThreshold
            : null,
        onDismiss: _closeContextPopover,
      );
      return;
    }

    if (assembly == null) return;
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
    _contextPopoverEntry = showTextStudioContextPopover(
      context: context,
      popoverKey: const Key('text-studio-official-context-popover'),
      triggerRect: triggerRect,
      totalTokens: naiTotal,
      windowTokens: assembly.contextBudget,
      segments: naiSegments,
      onDismiss: _closeContextPopover,
    );
  }

  Future<void> _openContextDialog() async {
    _toggleContextPopover();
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

  final _pendingFiles = <String, List<WritingAttachment>>{};

  Future<void> _pickFiles(String id) async {
    final files = await widget.actions.attachments!.pick();
    if (!mounted || files.isEmpty) return;
    setState(() => (_pendingFiles[id] ??= []).addAll(files));
  }

  Future<bool> _submitFiles(String id, String text) async {
    final files = List.of(_pendingFiles[id]!);
    final sent = await widget.actions.attachments!.submit(id, text, files);
    if (mounted && sent) {
      setState(() => _pendingFiles[id]?.removeWhere(files.contains));
    }
    return sent;
  }

  Widget? _filesBar(String id) {
    final files = _pendingFiles[id];
    if (files == null || files.isEmpty) return null;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Row(
        children: [
          for (final file in files)
            UiBtn(
              size: UiBtnSize.small,
              onTap: () => setState(() => files.remove(file)),
              children: [
                const UiGlyph(UiGlyphs.file),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 166),
                  child: Text(
                    file.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const UiGlyph(UiGlyphs.close),
              ],
            ),
        ],
      ),
    );
  }

  Widget? _openingTools(TextStory story, double width) {
    if (!story.isThirdPartyEngine ||
        story.mode != TextStoryMode.adventure ||
        widget.data.generating ||
        story.blocks.any((b) => b.source != TextBlockSource.prompt)) {
      return null;
    }
    final l = context.l10n;
    Widget button(_ToolbarPopover menu, String glyph, String label, int count) {
      final small = width < 545;
      return Builder(
        key: ValueKey('rp-open-${menu.name}'),
        builder: (anchor) => UiBtn(
          onTap: () => _toggleToolbarPopover(menu, anchor),
          tone: count > 0 ? UiBtnTone.accent : UiBtnTone.ghost,
          size: UiBtnSize.small,
          tooltip: small ? label : null,
          children: [
            UiGlyph(glyph),
            if (!small) Text(label),
            if (count > 0 && !small) Text('$count'),
          ],
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.actions.attachments != null)
          UiIconButton(
            key: const Key('rp-attach'),
            glyph: UiGlyphs.plus,
            tooltip: l.wsAddFile,
            onPressed: () => _pickFiles(story.id),
          ),
        if (widget.actions.onToggleStoryMountedPersona != null)
          button(
            _ToolbarPopover.cast,
            UiGlyphs.userPlus,
            l.refs_typeCharacter,
            story.mountedPersonaIds.length,
          ),
        if (widget.actions.onToggleStoryLoreGroup != null)
          button(
            _ToolbarPopover.lore,
            UiGlyphs.book,
            l.textStudio_tabLorebook,
            story.attachedLoreGroupIds.length,
          ),
      ],
    );
  }

  Widget _openingMenu(TextStory story, bool cast) {
    final a = widget.actions, l = context.l10n;
    final entries = cast
        ? {
            for (final p in widget.data.personas)
              if (p.id != story.personaId && !p.isEntity) p.id: p.name,
          }
        : {for (final g in widget.data.lorebookGroups) g.id: g.name};
    final mountedIds = cast
        ? story.mountedPersonaIds
        : story.attachedLoreGroupIds;
    final toggle = cast
        ? a.onToggleStoryMountedPersona
        : a.onToggleStoryLoreGroup;
    return UiMenu(
      onClose: _dismissPopover,
      width: 244,
      items: [
        for (final e in entries.entries)
          UiMenuItem(
            label: e.value,
            glyph: cast ? UiGlyphs.user : UiGlyphs.book,
            checked: mountedIds.contains(e.key),
            keepOpen: true,
            onTap: () => toggle!(story.id, e.key),
          ),
        if (cast && a.onOpenCharacterLibrary != null)
          UiMenuItem(
            label: l.wlCharacters,
            glyph: UiGlyphs.folder,
            divider: entries.isNotEmpty,
            onTap: () => a.onOpenCharacterLibrary!(null),
          ),
        if (!cast && a.onImportLorebookScoped != null)
          UiMenuItem(
            label: l.textStudio_importLorebook,
            glyph: UiGlyphs.upload,
            divider: entries.isNotEmpty,
            onTap: () => a.onImportLorebookScoped!(storyId: story.id),
          ),
      ],
    );
  }

  Widget _buildToolbarPopoverContent(BuildContext context) {
    final story = widget.data.activeStory;
    if (story != null &&
        (_openPopover == _ToolbarPopover.cast ||
            _openPopover == _ToolbarPopover.lore)) {
      return _openingMenu(story, _openPopover == _ToolbarPopover.cast);
    }
    final c = context.ui;
    final l = context.l10n;
    if (_openPopover == _ToolbarPopover.role && story != null) {
      return _roleMenu(story);
    }
    if (_openPopover == _ToolbarPopover.more && story != null) {
      return UiMenu(
        onClose: _dismissPopover,
        width: 190,
        items: [
          if (_standard) ..._rpActions(story),
          if (widget.actions.branchGame != null)
            UiMenuItem(
              key: const Key('rp-game'),
              label: l.rpGames,
              glyph: UiGlyphs.dice,
              enabled: !widget.data.generating && !widget.data.compacting,
              onTap: () => _openBranchGame(story),
            ),
          if (widget.actions.attachments != null)
            UiMenuItem(
              label: l.wsAddFile,
              glyph: UiGlyphs.plus,
              onTap: () => _pickFiles(story.id),
            ),
          UiMenuItem(
            label: l.textStudio_zenMode,
            glyph: UiGlyphs.expand,
            onTap: _toggleZen,
          ),
        ],
      );
    }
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
                    style: UiText.sans(
                      11,
                      weight: FontWeight.w500,
                      color: c.muted,
                    ),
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
                    style: UiText.sans(
                      11,
                      weight: FontWeight.w500,
                      color: c.muted,
                    ),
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
                    Text('视觉舞台形态', style: UiText.sans(11.5, color: c.muted)),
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
                    Text('场景自动环境融色', style: UiText.sans(11.5, color: c.muted)),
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
                        key: const Key(
                          'text-studio-visual-living-motion-switch',
                        ),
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
        NavTextPage.writing ||
        NavTextPage.stories => _buildStoriesWorkbench(context),
        NavTextPage.characters || NavTextPage.lorebook => TextStudioCodexPage(
          key: ValueKey(widget.data.subPage),
          charactersOnly: widget.data.subPage == NavTextPage.characters,
          data: widget.data,
          actions: widget.actions,
        ),
        NavTextPage.presets => StatefulBuilder(
          builder: _buildPresetsScenariosView,
        ),
        NavTextPage.workshop ||
        NavTextPage.novels ||
        NavTextPage.statistics => const SizedBox.shrink(),
      },
    );
  }

  Widget _gameBrief(TextStory story) {
    final offer = story.timeline.brief(story);
    if (offer == null ||
        widget.actions.branchGame == null ||
        widget.data.generating ||
        widget.data.compacting) {
      return const SizedBox.shrink();
    }
    final c = context.ui;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: UiPressable(
        key: const Key('rp-offer'),
        onTap: () => _openBranchGame(story),
        builder: (_, hover) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: c.amber.withValues(alpha: hover ? .105 : .055),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: c.amber.withValues(alpha: hover ? .36 : .17),
            ),
          ),
          child: Row(
            spacing: 12,
            children: [
              UiGlyph(UiGlyphs.spark, color: c.goldInk, size: 18),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(
                      context.l10n.rpBranchTitle,
                      style: UiText.sans(
                        12,
                        color: c.goldInk,
                        weight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      offer,
                      style: UiText.sans(14, color: c.ink),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              UiGlyph(UiGlyphs.chevronRight, size: 15, color: c.muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _receipt(TextStory story, TextStoryBlock block) {
    final c = context.ui;
    return UiPressable(
      key: ValueKey(block.id),
      onTap:
          widget.actions.worldline == null ||
              widget.data.generating ||
              widget.data.compacting
          ? null
          : () => _worldline(story, block),
      builder: (_, hover) => Container(
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: hover ? c.hover : c.amber.withValues(alpha: .055),
        ),
        child: Row(
          spacing: 10,
          children: [
            UiGlyph(UiGlyphs.dice, size: 16, color: c.goldInk),
            Expanded(
              child: Text(
                block.activeText,
                style: UiText.sans(13, color: c.muted),
              ),
            ),
            if (hover) UiGlyph(UiGlyphs.branch, size: 14, color: c.muted),
          ],
        ),
      ),
    );
  }

  Widget _buildStoriesWorkbench(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final story = widget.data.activeStory;
    final welcome =
        _standard &&
        story != null &&
        story.blocks.isEmpty &&
        widget.data.activeStageEntities.isEmpty &&
        widget.data.activeStageBackdrops.isEmpty &&
        !widget.data.generating &&
        widget.data.generationError == null;
    final illustrated = story?.illustratedBlocks;
    final shots = story?.recommendedPictures ?? const <String>{};
    final hasWorldline =
        story != null &&
        story.isThirdPartyEngine &&
        story.mode == TextStoryMode.adventure &&
        story.blocks.isNotEmpty &&
        widget.actions.worldline != null;
    final more =
        hasWorldline &&
        widget.actions.attachments != null &&
        story.blocks.any((b) => b.source != TextBlockSource.prompt);
    final chromeReserve = WindowChromeScope.activeOf(context)
        ? WindowChromeScope.reservedWidthOf(context)
        : 0.0;
    final sceneCards = story != null && story.isThirdPartyEngine
        ? story.boardCards.where((card) => card.isScene).toList()
        : const <TextStoryBoardCard>[];
    final activeScene = sceneCards.isEmpty
        ? null
        : sceneCards.where((card) => card.id == _activeSceneId).firstOrNull ??
              sceneCards.first;
    final hiddenForModal =
        _modalDepth > 0 || _openPopover != null || _resizingSidebar;
    final prefs = widget.data.readingPrefs;

    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        const minCenter = 420.0;
        final floating =
            totalWidth <
            minCenter +
                math.max(
                  TextReadingPrefs.minLeftSidebarWidth,
                  TextReadingPrefs.minRightInspectorWidth,
                );
        final singlePanel =
            totalWidth <
            minCenter +
                TextReadingPrefs.minLeftSidebarWidth +
                TextReadingPrefs.minRightInspectorWidth;
        final wantsRight = _rightOpen && story != null;
        final showLeft =
            !floating &&
            _leftOpen &&
            !(singlePanel && wantsRight && _preferRight);
        final showRight = !floating && wantsRight && !(singlePanel && showLeft);
        var effectiveLeft = showLeft
            ? (_dragLeftWidth ?? prefs.leftSidebarWidth)
                  .clamp(
                    TextReadingPrefs.minLeftSidebarWidth,
                    TextReadingPrefs.maxLeftSidebarWidth,
                  )
                  .toDouble()
            : 0.0;
        var effectiveRight = showRight
            ? (_dragRightWidth ?? prefs.rightInspectorWidth)
                  .clamp(
                    TextReadingPrefs.minRightInspectorWidth,
                    TextReadingPrefs.maxRightInspectorWidth,
                  )
                  .toDouble()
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
              final takeRight = (excess * (rightSlack / totalSlack)).clamp(
                0.0,
                rightSlack,
              );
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

        final canvasWidth = totalWidth - effectiveLeft - effectiveRight;
        final hasSprite =
            story?.isThirdPartyEngine == true &&
            widget.data.visualImageResolver != null &&
            widget.data.visualStageLive.placements.any(
              (p) => widget.data.activeStageEntities.any(
                (entity) => entity.id == p.entityId,
              ),
            );
        final cornerWidth = hasSprite
            ? TextStudioVisualSpritesLayer.cornerSize(
                canvasWidth,
                prefs.visualStageMode,
              )
            : 0.0;
        final margin = canvasWidth < 540 ? 20.0 : 36.0;
        final rightMargin = cornerWidth > 0
            ? cornerWidth + TextStudioVisualSpritesLayer.cornerInset + 16
            : margin;

        final toolbarWidth = canvasWidth - (showRight ? 0.0 : chromeReserve);
        final compact = toolbarWidth < 580;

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

        Widget storyPanel() => TextStudioStorySidebar(
          data: widget.data,
          actions: widget.actions,
          onOpenNewStory: _openNewStoryDialog,
          onOpenNewStoryInFolder: (folderId) =>
              _openNewStoryDialog(initialFolderId: folderId),
          onModalOverlayChanged: _setModalOpen,
          width: floating
              ? math.min(totalWidth - 44, prefs.leftSidebarWidth)
              : effectiveLeft,
        );
        Widget inspectorPanel() => TextStudioInspector(
          data: widget.data,
          actions: widget.actions,
          width: floating
              ? math.min(totalWidth - 44, prefs.rightInspectorWidth)
              : effectiveRight,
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
        );
        return ColoredBox(
          key: const Key('text-studio-workbench'),
          color: c.bg,
          child: Stack(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showLeft) storyPanel(),
                  Expanded(
                    child: Column(
                      children: [
                        if (_standard && story != null)
                          _adventureHeader(
                            story,
                            showLeft: showLeft,
                            showRight: showRight,
                            floating: floating,
                            history: hasWorldline,
                            welcome: welcome,
                            reserve: chromeReserve,
                          )
                        else
                          // 44px 顶栏（带绘制的 Container 在外侧，WindowHeaderDragSurface 垫于控件下层以放通空白区拖拽）
                          Container(
                            height: TextStudioView.storyToolbarHeight + 1,
                            decoration: BoxDecoration(
                              color: c.bg,
                              border: Border(
                                bottom: BorderSide(color: c.border),
                              ),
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
                                              if (floating) {
                                                _floatingPanel =
                                                    AxisDirection.left;
                                                return;
                                              }
                                              _leftOpen = !showLeft;
                                              _preferRight = false;
                                              _zenMode =
                                                  !_leftOpen && !_rightOpen;
                                            }),
                                          ),
                                          if (story != null) ...[
                                            if (widget.data.workbenchScope ==
                                                TextStudioWorkbenchScope.all)
                                              if (toolbarWidth < 490)
                                                UiIconButton(
                                                  key: const Key(
                                                    'text-studio-mode-pill',
                                                  ),
                                                  glyph: UiGlyphs.swap,
                                                  tooltip:
                                                      story.mode ==
                                                          TextStoryMode
                                                              .adventure
                                                      ? l.textStudio_modeAdventure
                                                      : l.textStudio_modeStory,
                                                  onPressed: widget
                                                      .actions
                                                      .onToggleStoryMode,
                                                )
                                              else
                                                _StoryModePill(
                                                  mode: story.mode,
                                                  onTap: widget
                                                      .actions
                                                      .onToggleStoryMode,
                                                ),
                                            // 无边框纯内联标题编辑（与原型完全一致，无多余外框）
                                            Flexible(
                                              child: ConstrainedBox(
                                                constraints:
                                                    const BoxConstraints(
                                                      minWidth: 80,
                                                      maxWidth: 250,
                                                    ),
                                                child: IntrinsicWidth(
                                                  child: TextField(
                                                    controller:
                                                        _titleController,
                                                    focusNode: _titleFocus,
                                                    onSubmitted: widget
                                                        .actions
                                                        .onRenameStory,
                                                    onEditingComplete: () =>
                                                        widget.actions
                                                            .onRenameStory(
                                                              _titleController
                                                                  .text,
                                                            ),
                                                    style: UiText.sans(
                                                      13.5,
                                                      weight: FontWeight.w600,
                                                      color: c.ink,
                                                    ),
                                                    decoration:
                                                        uiBareDecoration(),
                                                  ),
                                                ),
                                              ),
                                            ),
                                            _SaveIndicator(
                                              status: widget.data.saveStatus,
                                              onRetry:
                                                  widget
                                                          .actions
                                                          .onBackupUnreadable ==
                                                      null
                                                  ? widget.actions.onRetrySave
                                                  : widget
                                                        .actions
                                                        .onReloadFromDisk,
                                              compact: compact,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    if (story != null &&
                                        story.isThirdPartyEngine &&
                                        (widget.actions.onBindStoryPersona !=
                                                null ||
                                            widget.data.personas.isNotEmpty))
                                      PopupMenuButton<String>(
                                        key: const Key(
                                          'text-studio-topbar-persona-btn',
                                        ),
                                        tooltip:
                                            widget.data.activePersona != null
                                            ? '当前主角：${widget.data.activePersona!.name}（点击切换）'
                                            : '绑定或管理角色与实体库',
                                        color: c.raised,
                                        onSelected: (val) {
                                          if (val == '__create__') {
                                            _openPersonaQuickCreateDialog();
                                          } else if (val == '__library__') {
                                            widget
                                                .actions
                                                .onOpenCharacterLibrary
                                                ?.call(
                                                  widget.data.activePersona?.id,
                                                );
                                          } else if (val == '__clear__') {
                                            widget.actions.onBindStoryPersona
                                                ?.call(story.id, null);
                                          } else {
                                            widget.actions.onBindStoryPersona
                                                ?.call(story.id, val);
                                          }
                                        },
                                        itemBuilder: (_) => [
                                          PopupMenuItem<String>(
                                            value: '__clear__',
                                            child: Text(
                                              '不绑定主角',
                                              style: UiText.sans(
                                                12,
                                                color: c.muted,
                                              ),
                                            ),
                                          ),
                                          for (final p
                                              in widget.data.personas.where(
                                                (e) => !e.isEntity,
                                              ))
                                            PopupMenuItem<String>(
                                              value: p.id,
                                              child: Row(
                                                spacing: 8,
                                                children: [
                                                  TextPersonaAvatar(
                                                    persona: p,
                                                    imageResolver: widget
                                                        .data
                                                        .visualImageResolver,
                                                    size: 22,
                                                    radius: 5,
                                                  ),
                                                  Expanded(
                                                    child: Text(
                                                      p.name,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: UiText.sans(
                                                        12,
                                                        weight:
                                                            p.id ==
                                                                story.personaId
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
                                          if (widget
                                                      .actions
                                                      .onOpenCharacterLibrary !=
                                                  null ||
                                              widget.actions.onCreatePersona !=
                                                  null) ...[
                                            const PopupMenuDivider(),
                                            if (widget
                                                    .actions
                                                    .onOpenCharacterLibrary !=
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
                                            if (widget
                                                    .actions
                                                    .onCreatePersona !=
                                                null)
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
                                            widget.data.activePersona != null
                                                ? 4
                                                : 8,
                                            0,
                                            8,
                                            0,
                                          ),
                                          decoration: BoxDecoration(
                                            color:
                                                widget.data.activePersona !=
                                                    null
                                                ? CharacterLibraryTone.leadBg(c)
                                                : c.control,
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                            border: Border.all(
                                              color:
                                                  widget.data.activePersona !=
                                                      null
                                                  ? CharacterLibraryTone.leadRim(
                                                      c,
                                                    )
                                                  : c.border,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            spacing: 5,
                                            children: [
                                              if (widget.data.activePersona !=
                                                  null)
                                                TextPersonaAvatar(
                                                  persona: widget
                                                      .data
                                                      .activePersona!,
                                                  imageResolver: widget
                                                      .data
                                                      .visualImageResolver,
                                                  size: 18,
                                                  radius: 4,
                                                  borderColor:
                                                      CharacterLibraryTone.leadRim(
                                                        c,
                                                      ),
                                                )
                                              else
                                                TextCodexIcon.personas(
                                                  size: 13,
                                                  color: c.muted,
                                                ),
                                              ConstrainedBox(
                                                constraints:
                                                    const BoxConstraints(
                                                      maxWidth: 88,
                                                    ),
                                                child: Text(
                                                  widget
                                                          .data
                                                          .activePersona
                                                          ?.name ??
                                                      '主角',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: UiText.sans(
                                                    11.5,
                                                    weight: FontWeight.w500,
                                                    color:
                                                        widget
                                                                .data
                                                                .activePersona !=
                                                            null
                                                        ? CharacterLibraryTone.leadFg(
                                                            c,
                                                          )
                                                        : c.muted,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    Builder(
                                      builder: (btnCtx) => compact
                                          ? _ToolbarIconBtn(
                                              key: const Key(
                                                'text-studio-model-capsule',
                                              ),
                                              icon: Icons.memory_outlined,
                                              tooltip: widget
                                                  .data
                                                  .activeModel
                                                  .displayName,
                                              active:
                                                  _openPopover ==
                                                  _ToolbarPopover.model,
                                              onTap: () =>
                                                  _toggleToolbarPopover(
                                                    _ToolbarPopover.model,
                                                    btnCtx,
                                                  ),
                                            )
                                          : _ModelCapsuleTrigger(
                                              active: widget.data.activeModel,
                                              reasoningEffort:
                                                  story
                                                      ?.params
                                                      .reasoningEffort ??
                                                  'auto',
                                              open:
                                                  _openPopover ==
                                                  _ToolbarPopover.model,
                                              onTap: () =>
                                                  _toggleToolbarPopover(
                                                    _ToolbarPopover.model,
                                                    btnCtx,
                                                  ),
                                            ),
                                    ),
                                    Builder(
                                      builder: (btnCtx) => _ToolbarTextBtn(
                                        label: 'Aa',
                                        active:
                                            _openPopover ==
                                            _ToolbarPopover.readingPrefs,
                                        tooltip: l.textStudio_readingPrefsTitle,
                                        onTap: () => _toggleToolbarPopover(
                                          _ToolbarPopover.readingPrefs,
                                          btnCtx,
                                        ),
                                      ),
                                    ),
                                    if (more)
                                      Builder(
                                        builder: (anchor) => UiIconButton(
                                          key: const Key('rp-more'),
                                          glyph: UiGlyphs.more,
                                          tooltip: l.ag_more,
                                          onPressed: () =>
                                              _toggleToolbarPopover(
                                                _ToolbarPopover.more,
                                                anchor,
                                              ),
                                        ),
                                      ),
                                    if (hasWorldline)
                                      UiIconButton(
                                        key: const Key('rp-worldline'),
                                        glyph: UiGlyphs.branch,
                                        tooltip: l.gwWorlds,
                                        onPressed:
                                            widget.data.generating ||
                                                widget.data.compacting
                                            ? null
                                            : () => _worldline(story),
                                      ),
                                    if (!more)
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
                                        if (floating) {
                                          _floatingPanel = AxisDirection.right;
                                          return;
                                        }
                                        _rightOpen = !showRight;
                                        _preferRight = true;
                                        _zenMode = !_leftOpen && !_rightOpen;
                                      }),
                                    ),
                                    if (widget.actions.onToggleAgent != null)
                                      AgentToggleButton(
                                        key: const Key(
                                          'text-studio-agent-toggle',
                                        ),
                                        expanded: widget.data.agentOpen,
                                        badge: widget.data.agentBadge,
                                        tooltip:
                                            l.textStudio_agentToggleTooltip,
                                        onPressed:
                                            widget.actions.onToggleAgent!,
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
                                Icon(
                                  Icons.error_outline,
                                  size: 15,
                                  color: c.error,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _localizeError(context, err),
                                    style: UiText.sans(12, color: c.error),
                                  ),
                                ),
                                if (widget.actions.onBackupUnreadable !=
                                    null) ...[
                                  IconButton(
                                    tooltip: context
                                        .l10n
                                        .textStudio_backupUnreadable,
                                    icon: const Icon(
                                      Icons.file_copy_outlined,
                                      size: 16,
                                    ),
                                    onPressed:
                                        widget.actions.onBackupUnreadable,
                                  ),
                                  IconButton(
                                    tooltip: context.l10n.common_retry,
                                    icon: const Icon(Icons.refresh, size: 16),
                                    onPressed: widget.actions.onReloadFromDisk,
                                  ),
                                ],
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  onPressed: widget.actions.onDismissError,
                                  icon: Icon(
                                    Icons.close,
                                    size: 15,
                                    color: c.error,
                                  ),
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
                                          widget
                                              .data
                                              .activeStageBackdrops
                                              .isEmpty
                                      ? null
                                      : TextStudioVisualBackdropLayer(
                                          storyId: story.id,
                                          snapshot: widget.data.visualStageLive,
                                          backdrops:
                                              widget.data.activeStageBackdrops,
                                          displayMode: widget
                                              .data
                                              .readingPrefs
                                              .visualStageMode,
                                          bgDim: widget
                                              .data
                                              .readingPrefs
                                              .visualBgDim,
                                          mediaRevision:
                                              widget.data.mediaRevision,
                                          imageResolver:
                                              widget.data.visualImageResolver,
                                        ),
                                  child: Stack(
                                    children: [
                                      // Z2：6+1 通用透明 PNG 实体舞台层（仅第三方 Pi 引擎启用，Clip.none 不裁切大倍率立绘与边光）
                                      if (story.isThirdPartyEngine &&
                                          widget
                                              .data
                                              .activeStageEntities
                                              .isNotEmpty)
                                        Positioned.fill(
                                          child: TextStudioVisualSpritesLayer(
                                            storyId: story.id,
                                            snapshot:
                                                widget.data.visualStageLive,
                                            entities:
                                                widget.data.activeStageEntities,
                                            backdrops: widget
                                                .data
                                                .activeStageBackdrops,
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
                                            mediaRevision:
                                                widget.data.mediaRevision,
                                            composerHeight: _composerDockHeight,
                                            imageResolver:
                                                widget.data.visualImageResolver,
                                          ),
                                        ),
                                      if (!welcome)
                                        Positioned.fill(
                                          child: Listener(
                                            onPointerSignal: (event) {
                                              if (event is PointerScrollEvent &&
                                                  event.scrollDelta.dy < 0) {
                                                _detachFollowBottom();
                                              }
                                            },
                                            child: NotificationListener<ScrollNotification>(
                                              onNotification:
                                                  _onStoryScrollNotification,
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
                                                      notification
                                                              .metrics
                                                              .extentAfter >
                                                          0.5) {
                                                    _scheduleFollowBottom();
                                                  }
                                                  return false;
                                                },
                                                child: ListView(
                                                  key: const Key(
                                                    'text-studio-story-scroll',
                                                  ),
                                                  controller: _scrollController,
                                                  padding: EdgeInsets.fromLTRB(
                                                    margin,
                                                    32,
                                                    rightMargin,
                                                    _composerDockHeight + 24,
                                                  ),
                                                  children: [
                                                    Center(
                                                      child: ConstrainedBox(
                                                        constraints: BoxConstraints(
                                                          minHeight: _standard
                                                              ? math.max(
                                                                  0,
                                                                  constraints
                                                                          .maxHeight -
                                                                      _composerDockHeight -
                                                                      TextStudioView
                                                                          .storyToolbarHeight -
                                                                      58,
                                                                )
                                                              : 0,
                                                          maxWidth: widget
                                                              .data
                                                              .readingPrefs
                                                              .columnWidth,
                                                        ),
                                                        child: Column(
                                                          mainAxisAlignment:
                                                              MainAxisAlignment
                                                                  .end,
                                                          crossAxisAlignment:
                                                              CrossAxisAlignment
                                                                  .start,
                                                          children: [
                                                            if (!_standard ||
                                                                story
                                                                    .subtitle
                                                                    .isNotEmpty)
                                                              _buildStoryCanvasHeader(
                                                                context,
                                                                story,
                                                              ),
                                                            const SizedBox(
                                                              height: 18,
                                                            ),
                                                            for (
                                                              var i = 0;
                                                              i <
                                                                  story
                                                                      .blocks
                                                                      .length;
                                                              i++
                                                            ) ...[
                                                              if (!story
                                                                      .blocks[i]
                                                                      .source
                                                                      .isOoc ||
                                                                  widget
                                                                      .data
                                                                      .readingPrefs
                                                                      .showOocBlocks)
                                                                if (story
                                                                    .timeline
                                                                    .isGameAction(
                                                                      story
                                                                          .blocks[i],
                                                                    ))
                                                                  _receipt(
                                                                    story,
                                                                    story
                                                                        .blocks[i],
                                                                  )
                                                                else
                                                                  TextStudioStoryBlockCard(
                                                                    key: ValueKey(
                                                                      story
                                                                          .blocks[i]
                                                                          .id,
                                                                    ),
                                                                    block:
                                                                        illustrated![i],
                                                                    recommended:
                                                                        shots.contains(
                                                                          TextWorldline.key(
                                                                            story.blocks[i],
                                                                          ),
                                                                        ),
                                                                    storyId:
                                                                        story
                                                                            .id,
                                                                    regexRules:
                                                                        story
                                                                            .isThirdPartyEngine
                                                                        ? widget
                                                                              .data
                                                                              .regexRules
                                                                        : const [],
                                                                    isAdventure:
                                                                        story
                                                                            .mode ==
                                                                        TextStoryMode
                                                                            .adventure,
                                                                    isThirdPartyEngine:
                                                                        story
                                                                            .isThirdPartyEngine,
                                                                    isLast:
                                                                        i ==
                                                                        story.blocks.length -
                                                                            1,
                                                                    isStreamingThis:
                                                                        widget
                                                                            .data
                                                                            .generating &&
                                                                        i ==
                                                                            story.blocks.length -
                                                                                1,
                                                                    prefs: widget
                                                                        .data
                                                                        .readingPrefs,
                                                                    activePersona:
                                                                        story
                                                                            .isThirdPartyEngine
                                                                        ? widget
                                                                              .data
                                                                              .activePersona
                                                                        : null,
                                                                    liveThinkingText:
                                                                        story.isThirdPartyEngine &&
                                                                            widget.data.generating &&
                                                                            i ==
                                                                                story.blocks.length -
                                                                                    1
                                                                        ? widget
                                                                              .data
                                                                              .thinkingText
                                                                        : '',
                                                                    liveThinkingCompleted:
                                                                        widget
                                                                            .data
                                                                            .thinkingCompleted,
                                                                    liveToolSteps:
                                                                        story.isThirdPartyEngine &&
                                                                            widget.data.generating &&
                                                                            i ==
                                                                                story.blocks.length -
                                                                                    1
                                                                        ? widget
                                                                              .data
                                                                              .activeToolSteps
                                                                        : const [],
                                                                    activeLorebooks: widget
                                                                        .data
                                                                        .lorebooks
                                                                        .where(
                                                                          (
                                                                            e,
                                                                          ) => e.appliesToStory(
                                                                            story,
                                                                          ),
                                                                        )
                                                                        .toList(),
                                                                    onCycleBranch: (d) => widget
                                                                        .actions
                                                                        .onCycleBranch(
                                                                          story
                                                                              .blocks[i]
                                                                              .id,
                                                                          d,
                                                                        ),
                                                                    onEditBlock: (text) => widget
                                                                        .actions
                                                                        .onEditBlock(
                                                                          story
                                                                              .blocks[i]
                                                                              .id,
                                                                          text,
                                                                        ),
                                                                    onEditAndResendBlock:
                                                                        widget.actions.onEditAndResendBlock ==
                                                                            null
                                                                        ? null
                                                                        : (
                                                                            text,
                                                                          ) {
                                                                            _engageFollowBottom(
                                                                              animate: true,
                                                                            );
                                                                            widget.actions.onEditAndResendBlock!(
                                                                              story.blocks[i].id,
                                                                              text,
                                                                            );
                                                                          },
                                                                    onRetryThis:
                                                                        i ==
                                                                                story.blocks.length -
                                                                                    1 &&
                                                                            (story.blocks[i].source ==
                                                                                    TextBlockSource.ai ||
                                                                                story.blocks[i].source ==
                                                                                    TextBlockSource.oocAi)
                                                                        ? () {
                                                                            _engageFollowBottom(
                                                                              animate: true,
                                                                            );
                                                                            widget.actions.onRetryLast();
                                                                          }
                                                                        : null,
                                                                    onWorldline:
                                                                        hasWorldline
                                                                        ? () => _worldline(
                                                                            story,
                                                                            story.blocks[i],
                                                                          )
                                                                        : null,
                                                                    onRewindHere: () => widget
                                                                        .actions
                                                                        .onRewindToBlock(
                                                                          story
                                                                              .blocks[i]
                                                                              .id,
                                                                        ),
                                                                    onForkHere:
                                                                        story.isThirdPartyEngine &&
                                                                            widget.actions.onForkStoryFromBlock !=
                                                                                null
                                                                        ? () => _openForkConfirmDialog(
                                                                            story,
                                                                            story.blocks[i],
                                                                            i,
                                                                          )
                                                                        : null,
                                                                    onAttachImage: () => widget
                                                                        .actions
                                                                        .onAttachImageToBlock(
                                                                          story
                                                                              .blocks[i]
                                                                              .id,
                                                                        ),
                                                                    onToggleIllusCollapsed: () => widget
                                                                        .actions
                                                                        .onToggleIllusCollapsed(
                                                                          story
                                                                              .blocks[i]
                                                                              .id,
                                                                        ),
                                                                    onRemoveIllus: () => widget
                                                                        .actions
                                                                        .onRemoveIllus(
                                                                          story
                                                                              .blocks[i]
                                                                              .id,
                                                                        ),
                                                                    onSendToImage: () => widget
                                                                        .actions
                                                                        .onSendBlockToImageStudio(
                                                                          story
                                                                              .blocks[i]
                                                                              .id,
                                                                        ),
                                                                    onTapLoreKeyword: (entry) {
                                                                      setState(() {
                                                                        if (floating) {
                                                                          _floatingPanel =
                                                                              AxisDirection.right;
                                                                        }
                                                                        _rightOpen =
                                                                            true;
                                                                        _preferRight =
                                                                            true;
                                                                        _highlightedLoreId =
                                                                            entry.id;
                                                                      });
                                                                    },
                                                                    onStageAudioCue:
                                                                        !story.isThirdPartyEngine ||
                                                                            widget.actions.onStageAudioCue ==
                                                                                null
                                                                        ? null
                                                                        : (
                                                                            op, {
                                                                            required isReplay,
                                                                          }) => widget.actions.onStageAudioCue!(
                                                                            story.blocks[i].id,
                                                                            op,
                                                                            isReplay:
                                                                                isReplay,
                                                                          ),
                                                                    hasVisualAssets:
                                                                        story
                                                                            .isThirdPartyEngine &&
                                                                        widget
                                                                            .data
                                                                            .activeHasVisualStageAssets &&
                                                                        widget.data.readingPrefs.visualStageMode !=
                                                                            TextStageVisualDisplayMode.off,
                                                                    onStageVisualCue:
                                                                        !story.isThirdPartyEngine ||
                                                                            widget.actions.onStageVisualCue ==
                                                                                null
                                                                        ? null
                                                                        : (
                                                                            op, {
                                                                            required isReplay,
                                                                          }) => widget.actions.onStageVisualCue!(
                                                                            story.blocks[i].id,
                                                                            op,
                                                                            isReplay:
                                                                                isReplay,
                                                                          ),
                                                                    onInspectVisualOp:
                                                                        !story.isThirdPartyEngine ||
                                                                            widget.actions.onInspectVisualTimeline ==
                                                                                null
                                                                        ? null
                                                                        : (
                                                                            opIndex,
                                                                          ) => widget.actions.onInspectVisualTimeline!(
                                                                            story.blocks[i].id,
                                                                            opIndex,
                                                                          ),
                                                                    onBeginReplay:
                                                                        !story.isThirdPartyEngine ||
                                                                            widget.actions.onBeginBlockReplay ==
                                                                                null
                                                                        ? null
                                                                        : () => widget.actions.onBeginBlockReplay!(
                                                                            story.blocks[i].id,
                                                                          ),
                                                                  ),
                                                              if (story
                                                                  .isThirdPartyEngine)
                                                                for (final cp
                                                                    in story
                                                                        .compactions)
                                                                  if (cp.upToBlockId ==
                                                                      story
                                                                          .blocks[i]
                                                                          .id)
                                                                    _CompactionCheckpointDivider(
                                                                      key: Key(
                                                                        'text-studio-compaction-divider-${cp.id}',
                                                                      ),
                                                                      checkpoint:
                                                                          cp,
                                                                      onViewEdit: () =>
                                                                          _openCompactionSummaryDialog(
                                                                            cp,
                                                                          ),
                                                                      onUndo: () => widget
                                                                          .actions
                                                                          .onUndoCompaction
                                                                          ?.call(
                                                                            cp.id,
                                                                          ),
                                                                    ),
                                                            ],
                                                            _gameBrief(story),
                                                            if (widget
                                                                    .data
                                                                    .generationError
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
                                          widget
                                                  .actions
                                                  .onResumeLiveVisualStage !=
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
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 5,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: c.raised.withValues(
                                                  alpha: 0.92,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                                border: Border.all(
                                                  color: c.border,
                                                ),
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
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          999,
                                                        ),
                                                    child: Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 8,
                                                            vertical: 2,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: c.accent
                                                            .withValues(
                                                              alpha: 0.16,
                                                            ),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              999,
                                                            ),
                                                      ),
                                                      child: Text(
                                                        '恢复当前',
                                                        style: UiText.sans(
                                                          11,
                                                          weight:
                                                              FontWeight.w600,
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
                                        top: welcome ? 0 : null,
                                        bottom: 0,
                                        child: Align(
                                          alignment: welcome
                                              ? Alignment.center
                                              : Alignment.bottomCenter,
                                          child: _FloatingDockSizeObserver(
                                            onHeightChanged: (h) {
                                              if ((h - _composerDockHeight)
                                                          .abs() >
                                                      1 &&
                                                  mounted) {
                                                setState(
                                                  () => _composerDockHeight = h,
                                                );
                                                if (_followBottom) {
                                                  _scheduleFollowBottom();
                                                }
                                              }
                                            },
                                            child: TextStudioComposerDock(
                                              intro: welcome
                                                  ? _OpeningTitle(story)
                                                  : null,
                                              attachmentsBar: _filesBar(
                                                story.id,
                                              ),
                                              submitFiles:
                                                  _pendingFiles[story.id]
                                                          ?.isNotEmpty ==
                                                      true
                                                  ? (text) => _submitFiles(
                                                      story.id,
                                                      text,
                                                    )
                                                  : null,
                                              openingTools: _openingTools(
                                                story,
                                                toolbarWidth,
                                              ),
                                              data: widget.data,
                                              actions: widget.actions,
                                              onOpenContextModal:
                                                  _openContextDialog,
                                              onOpenContextWithRect:
                                                  _toggleContextPopover,
                                              externalFillNotifier:
                                                  _composerFillNotifier,
                                              showScrollToBottom:
                                                  _showScrollToBottom,
                                              onScrollToBottom: _scrollToBottom,
                                              onUserSubmit: () =>
                                                  _engageFollowBottom(
                                                    animate: true,
                                                  ),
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
                  if (showRight) inspectorPanel(),
                ],
              ),
              if (floating && _floatingPanel != null) ...[
                Positioned.fill(
                  child: ModalBarrier(
                    color: Colors.black38,
                    onDismiss: () => setState(() => _floatingPanel = null),
                  ),
                ),
                Positioned(
                  top: 0,
                  bottom: 0,
                  left: _floatingPanel == AxisDirection.left ? 0 : null,
                  right: _floatingPanel == AxisDirection.right ? 0 : null,
                  child: _floatingPanel == AxisDirection.left
                      ? storyPanel()
                      : inspectorPanel(),
                ),
              ],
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
                    final nextW =
                        (_popoutSize.width.clamp(minW, maxW) + delta.dx)
                            .clamp(minW, maxW)
                            .toDouble();
                    final nextH =
                        (_popoutSize.height.clamp(minH, maxH) + delta.dy)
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
                      ? () =>
                            widget.actions.onRollbackBoardScene!(activeScene.id)
                      : null,
                  onSetState: (patch) => widget.actions.onPatchBoardCardState
                      ?.call(activeScene.id, patch),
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
    final coverFile = tpl.coverPath != null && File(tpl.coverPath!).existsSync()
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
                                      child: StudioSelect<String>(
                                        compact: true,
                                        value: selectedPersonaId ?? '',
                                        placeholder: '不绑定主角（{{user}} → 你）',
                                        options: [
                                          const StudioSelectOption<String>(
                                            value: '',
                                            label: '不绑定主角（{{user}} → 你）',
                                          ),
                                          for (final p
                                              in widget.data.personas.where(
                                                (e) => !e.isEntity,
                                              ))
                                            StudioSelectOption<String>(
                                              value: p.id,
                                              label: p.isDefault
                                                  ? '${p.name}（默认）'
                                                  : p.name,
                                            ),
                                        ],
                                        onChanged: (v) => setDialogState(
                                          () => selectedPersonaId = v.isEmpty
                                              ? null
                                              : v,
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
              child: Icon(
                Icons.error_outline_rounded,
                size: 16,
                color: c.error,
              ),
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
                  Text(
                    l.textStudio_retryScope,
                    style: UiText.sans(11.5, color: c.muted),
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
    final tint = monochromeColor ?? c.ink.withValues(alpha: c.dark ? .82 : .76);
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
                      highlighted: hovered?.selectionKey == opt.selectionKey,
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
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 12,
                        color: c.faint,
                      ),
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
            border: Border.all(color: widget.open ? c.strong : c.border),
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

class _SaveIndicator extends StatelessWidget {
  const _SaveIndicator({
    required this.status,
    required this.compact,
    required this.onRetry,
  });
  final VoidCallback? onRetry;

  final ValueListenable<({bool saving, String failed})>? status;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.ui;
    Widget indicator({bool saving = false, String failed = ''}) {
      final error = failed.isNotEmpty;
      final label = error
          ? l.textStudio_unsaved
          : saving
          ? l.mp_saving
          : l.textStudio_savedLocally;
      final color = error ? c.error : c.faint;
      return Tooltip(
        message: error ? '${l.textStudio_writeFailed}\n$failed' : label,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            if (compact || error)
              Icon(
                error
                    ? Icons.error_outline
                    : saving
                    ? Icons.sync
                    : Icons.check,
                size: 15,
                color: color,
              )
            else
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            if (!compact) Text(label, style: UiText.sans(11, color: color)),
            if (error && onRetry != null)
              IconButton(
                key: const Key('text-retry-save'),
                tooltip: l.common_retry,
                constraints: const BoxConstraints.tightFor(
                  width: 26,
                  height: 26,
                ),
                padding: EdgeInsets.zero,
                onPressed: saving ? null : onRetry,
                icon: Icon(Icons.refresh, size: 16, color: color),
              ),
          ],
        ),
      );
    }

    final listenable = status;
    if (listenable == null) return indicator();
    return ValueListenableBuilder(
      valueListenable: listenable,
      builder: (_, value, _) =>
          indicator(saving: value.saving, failed: value.failed),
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
    super.key,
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
    if (!_editingSubtitle &&
        oldWidget.story.subtitle != widget.story.subtitle) {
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
              color: selected
                  ? c.control
                  : (c.dark ? const Color(0xFF121212) : c.page),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected ? accentColor : c.border,
                width: selected ? 1.2 : 1,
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
                    Container(
                      width: 14,
                      height: 14,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected ? accentColor : c.strong,
                          width: 1.4,
                        ),
                      ),
                      child: selected
                          ? Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: accentColor,
                                shape: BoxShape.circle,
                              ),
                            )
                          : null,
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
              Expanded(
                child: Text(label, style: UiText.sans(12, color: c.ink)),
              ),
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
                  style: UiText.sans(
                    11,
                    weight: FontWeight.w500,
                    color: c.muted,
                  ),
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
