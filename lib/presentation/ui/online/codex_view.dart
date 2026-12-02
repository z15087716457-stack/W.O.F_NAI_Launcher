import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../core/utils/primary_activator.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_text.dart';
import 'codex_contract.dart';
import 'codex_inspector.dart';
import 'codex_popovers.dart';
import 'codex_relay_dock.dart';
import 'codex_sidebar.dart';
import 'codex_viewer.dart';
import 'online_contract.dart';
import 'online_format.dart';
import 'online_parts.dart';
import 'online_popovers.dart';
import 'online_selection.dart';

enum _CodexPop { none, send, syntax, batch }

/// 法典图鉴主视图（严格对齐批准的 HTML 原型）：
/// 左栏 248px + 顶部 61px 合并搜索工具栏 + 44px 面包屑筛选行 +
/// 瀑布流 / 双列 Prompt 速览 + V5 画风说明横幅 + 底部多选悬浮条 +
/// 底部三栏可隐藏 Tag 中转站 + 右侧 348px 检查器 + 全屏大图查看器。
class CodexGalleryShell extends StatefulWidget {
  const CodexGalleryShell({
    super.key,
    required this.data,
    required this.onlineActions,
    required this.codex,
    required this.codexActions,
  });

  final OnlineViewData data;
  final OnlineActions onlineActions;
  final CodexViewData codex;
  final CodexActions codexActions;

  @override
  State<CodexGalleryShell> createState() => _CodexGalleryShellState();
}

class _CodexGalleryShellState extends State<CodexGalleryShell> {
  final _focus = FocusNode(debugLabel: 'codex-atlas-shell');
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'codex-search');
  final _scrollCtrl = ScrollController();
  var _pop = _CodexPop.none;
  UiPopoverAnchor? _anchor;
  String? _sendEntryKey;
  String? _pickAnchor;
  ({String key, DateTime at})? _lastEntryTap;
  bool _viewerOpen = false;
  bool _searchFocused = false;

  @override
  void initState() {
    super.initState();
    _searchCtrl.text = widget.codex.query;
    _scrollCtrl.addListener(_onScroll);
    _searchFocus.addListener(_onSearchFocus);
  }

  void _onSearchFocus() {
    if (_searchFocused != _searchFocus.hasFocus && mounted) {
      setState(() => _searchFocused = _searchFocus.hasFocus);
    }
  }

  @override
  void didUpdateWidget(covariant CodexGalleryShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.codex.picking && !widget.codex.picking) {
      _pickAnchor = null;
    }
    if (oldWidget.codex.query != widget.codex.query &&
        _searchCtrl.text != widget.codex.query) {
      _searchCtrl.value = TextEditingValue(
        text: widget.codex.query,
        selection: TextSelection.collapsed(offset: widget.codex.query.length),
      );
    }
    if (widget.codex.detail == null && _viewerOpen) {
      _viewerOpen = false;
    }
  }

  @override
  void dispose() {
    _scrollCtrl
      ..removeListener(_onScroll)
      ..dispose();
    _searchFocus
      ..removeListener(_onSearchFocus)
      ..dispose();
    _focus.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients || !widget.codex.hasMore) return;
    final pos = _scrollCtrl.position;
    if (pos.maxScrollExtent - pos.pixels < 480) {
      widget.codexActions.onLoadMore();
    }
  }

  void _openPop(_CodexPop pop, UiPopoverAnchor anchor, {String? sendKey}) {
    setState(() {
      _pop = pop;
      _anchor = anchor;
      _sendEntryKey = sendKey;
    });
  }

  void _closePop() => setState(() {
    _pop = _CodexPop.none;
    _sendEntryKey = null;
  });

  void _requestSend(String entryKey, UiPopoverAnchor anchor) {
    final remembered = widget.data.send.remembered;
    final detail = widget.codex.detail?.card.key == entryKey
        ? widget.codex.detail
        : null;
    if (remembered != null &&
        (remembered != OnlineSendMode.withParams ||
            detail?.parsedParams != null)) {
      widget.codexActions.onSendEntry(entryKey, remembered);
      return;
    }
    _openPop(_CodexPop.send, anchor, sendKey: entryKey);
  }

  void _chooseSend(String entryKey, UiPopoverAnchor anchor) =>
      _openPop(_CodexPop.send, anchor, sendKey: entryKey);

  bool _typing() => FocusManager.instance.primaryFocus?.context
      ?.widget is EditableText;

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final ctrl =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    if (ctrl && key == LogicalKeyboardKey.keyF) {
      _searchFocus.requestFocus();
      _searchCtrl.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _searchCtrl.text.length,
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (_pop != _CodexPop.none) {
        _closePop();
        return KeyEventResult.handled;
      }
      if (_viewerOpen) {
        setState(() => _viewerOpen = false);
        return KeyEventResult.handled;
      }
      if (widget.codex.picking) {
        widget.codexActions.onSetPicking(false);
        return KeyEventResult.handled;
      }
      if (widget.codex.selectedKey != null) {
        widget.codexActions.onClearSelection();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (_typing() || _pop != _CodexPop.none) return KeyEventResult.ignored;

    final detail = widget.codex.detail;
    if (key == LogicalKeyboardKey.space && detail != null) {
      setState(() => _viewerOpen = !_viewerOpen);
      return KeyEventResult.handled;
    }
    if (_viewerOpen &&
        (key == LogicalKeyboardKey.arrowLeft ||
            key == LogicalKeyboardKey.arrowRight)) {
      _stepEntry(key == LogicalKeyboardKey.arrowRight ? 1 : -1);
      return KeyEventResult.handled;
    }
    if (!ctrl && key == LogicalKeyboardKey.keyF && detail != null) {
      widget.codexActions.onToggleFavorite(detail.card.key);
      return KeyEventResult.handled;
    }
    if (!ctrl && key == LogicalKeyboardKey.keyC && detail != null) {
      widget.codexActions.onCopyText(detail.promptDisplay);
      return KeyEventResult.handled;
    }
    if (!ctrl &&
        key == LogicalKeyboardKey.keyO &&
        detail != null &&
        detail.currentHasOriginal) {
      widget.codexActions.onShowOriginalChanged(!detail.showOriginal);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _stepEntry(int delta) {
    final items = widget.codex.items;
    if (items.isEmpty) return;
    final idx = items.indexWhere((e) => e.key == widget.codex.selectedKey);
    final next = items[(idx + delta + items.length) % items.length];
    widget.codexActions.onSelectEntry(next.key);
  }

  void _tapEntry(String key) {
    final codex = widget.codex;
    final actions = widget.codexActions;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isShiftPressed) {
      _lastEntryTap = null;
      actions.onAddPicked(
        onlineSelectionRange(
          codex.items.map((item) => item.key),
          _pickAnchor ?? codex.selectedKey,
          key,
        ),
      );
      _pickAnchor = key;
      return;
    }
    if (codex.picking || keyboard.isPrimaryPressed) {
      _lastEntryTap = null;
      _pickAnchor = key;
      actions.onTogglePick(key);
      return;
    }

    // 单击立即响应，避免双击识别延迟到修饰键已经松开。
    final now = DateTime.now();
    final lastTap = _lastEntryTap;
    if (lastTap != null &&
        lastTap.key == key &&
        now.difference(lastTap.at) < kDoubleTapTimeout) {
      _lastEntryTap = null;
      setState(() => _viewerOpen = true);
      return;
    }
    _lastEntryTap = (key: key, at: now);
    actions.onSelectEntry(key);
  }

  Widget _buildPopover(BuildContext context) {
    final codex = widget.codex;
    final a = widget.codexActions;
    switch (_pop) {
      case _CodexPop.send:
        final key = _sendEntryKey ?? codex.selectedKey;
        if (key == null) return const SizedBox.shrink();
        final detail = codex.detail?.card.key == key ? codex.detail : null;
        return CodexSendPopover(
          entryKey: key,
          sendContext: widget.data.send,
          hasParsedParams: detail?.parsedParams != null,
          characterCount: detail?.characters.length ?? 0,
          onClose: _closePop,
          onSend: (mode, {remember = false}) =>
              a.onSendEntry(key, mode, remember: remember),
        );
      case _CodexPop.syntax:
        return CodexSyntaxPopover(
          onClose: _closePop,
          onInsert: (token) {
            final cur = _searchCtrl.text.trim();
            final next = cur.isEmpty ? token : '$cur $token';
            _searchCtrl.value = TextEditingValue(
              text: next,
              selection: TextSelection.collapsed(offset: next.length),
            );
            a.onQueryChanged(next);
            _searchFocus.requestFocus();
          },
        );
      case _CodexPop.batch:
        final filters = codex.activeBook?.updateFilters ?? const [];
        return OnlineMenu(
          onClose: _closePop,
          items: [
            OnlineMenuItem(
              label: context.l10n.codex_filterUpdateAll,
              checked: codex.updateBatch == null,
              onTap: () => a.onUpdateBatchChanged(null),
            ),
            for (final f in filters.reversed)
              OnlineMenuItem(
                label: f.label,
                checked: codex.updateBatch == f.id,
                onTap: () => a.onUpdateBatchChanged(f.id),
              ),
          ],
        );
      case _CodexPop.none:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final data = widget.data;
    final codex = widget.codex;
    final a = widget.codexActions;

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: UiPopover(
        anchor: _pop == _CodexPop.none ? null : _anchor,
        onDismiss: _closePop,
        builder: _buildPopover,
        child: CodexViewerHost(
          open: _viewerOpen,
          codex: codex,
          sendContext: data.send,
          actions: a,
          onClose: () {
            setState(() => _viewerOpen = false);
            _focus.requestFocus();
          },
          onRequestSend: _requestSend,
          onChooseSend: _chooseSend,
          child: ColoredBox(
            key: const Key('codex-atlas-shell'),
            color: c.bg,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                var sidebar = data.sidebarOpen;
                var inspector = data.inspectorOpen;
                if (inspector && w - (sidebar ? 248 : 0) - 348 < 520) {
                  inspector = false;
                }
                if (sidebar && w - 248 < 520) {
                  sidebar = false;
                }
                final mainW =
                    w - (sidebar ? 248 : 0) - (inspector ? 348 : 0);
                return Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (_) {
                    if (!_typing()) _focus.requestFocus();
                  },
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (sidebar) CodexSidebar(codex: codex, actions: a),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildToolbar(
                              context,
                              sidebarShown: sidebar,
                              inspectorShown: inspector,
                              mainWidth: mainW,
                            ),
                            _buildFilterRow(context),
                            if (codex.activeBookOpeningPreview &&
                                codex.activeBookLoading)
                              _buildStatusBanner(
                                context,
                                context.l10n.codex_openingPreviewBanner,
                              ),
                            if (codex.siteSearchLoading)
                              _buildStatusBanner(
                                context,
                                context.l10n.codex_siteSearchProgress(
                                  codex.siteSearchLoadedBooks,
                                  codex.siteSearchTotalBooks,
                                ),
                              ),
                            Expanded(
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: _buildMainContent(context),
                                  ),
                                  if (codex.picking)
                                    Positioned(
                                      left: 16,
                                      right: 16,
                                      bottom: 18,
                                      child: Center(
                                        child: _buildPickBar(context),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            // 收起时完全隐藏，不占用底部高度（对齐原型）
                            CodexRelayDock(relay: codex.relay, actions: a),
                          ],
                        ),
                      ),
                      if (inspector)
                        CodexInspector(
                          codex: codex,
                          sendContext: data.send,
                          actions: a,
                          onOpenViewer: () => setState(() => _viewerOpen = true),
                          onRequestSend: _requestSend,
                          onChooseSend: _chooseSend,
                          onCollapse: () =>
                              widget.onlineActions.onInspectorChanged(false),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildToolbar(
    BuildContext context, {
    required bool sidebarShown,
    required bool inspectorShown,
    required double mainWidth,
  }) {
    final c = context.ui;
    final l10n = context.l10n;
    final codex = widget.codex;
    final a = widget.codexActions;
    final poolCount = codex.relay.pool.length;
    final planBlocks =
        codex.relay.activePlan?.blocksFor(codex.relay.channel).length ?? 0;

    final reserve = !inspectorShown;
    final chrome = WindowChromeScope.activeOf(context);
    return WindowHeader(
      key: const Key('codex-toolbar'),
      enabled: reserve,
      minimumInlineWidth: 0,
      inlineDragWidth: 12,
      dragBackground: true,
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: SizedBox(
        height: 61,
        child: Padding(
          padding: EdgeInsets.only(left: 16, right: reserve && chrome ? 0 : 16),
          child: Row(
            spacing: 8,
            children: [
              if (!sidebarShown)
                UiIconBox(
                  glyph: UiGlyphs.doubleRight,
                  glyphSize: 16,
                  tooltip: l10n.online_expandSidebar,
                  onTap: () => widget.onlineActions.onSidebarChanged(true),
                ),
              // 合并搜索框（本书/全站范围胶囊 + 搜索输入 + 语法 ▼ + Ctrl F 键帽）
              Expanded(
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: _searchFocused ? c.raised : c.control,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: _searchFocused ? c.accent : Colors.transparent,
                    ),
                    boxShadow: _searchFocused
                        ? [
                            BoxShadow(
                              color: c.accent.withValues(alpha: .16),
                              spreadRadius: 3,
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    spacing: 6,
                    children: [
                      UiPressable(
                        key: const Key('codex-scope-toggle'),
                        onTap: () => a.onSearchScopeChanged(!codex.searchAllSite),
                        builder: (context, hover) => Container(
                          height: 24,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            color: codex.searchAllSite
                                ? c.evoBg
                                : (hover ? c.hover : c.raised),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: codex.searchAllSite
                                  ? c.evo.withValues(alpha: .45)
                                  : c.line,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 4,
                            children: [
                              UiGlyph(
                                codex.searchAllSite
                                    ? UiGlyphs.globe
                                    : UiGlyphs.book,
                                size: 12,
                                color: codex.searchAllSite ? c.evo : c.muted,
                              ),
                              Text(
                                codex.searchAllSite
                                    ? l10n.codex_scopeSite
                                    : l10n.codex_scopeBook,
                                style: UiText.sans(
                                  11.5,
                                  weight: FontWeight.w600,
                                  color: codex.searchAllSite ? c.evo : c.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      UiGlyph(UiGlyphs.search, size: 15, color: c.muted),
                      Expanded(
                        child: TextField(
                          key: const Key('codex-search-input'),
                          controller: _searchCtrl,
                          focusNode: _searchFocus,
                          style: UiText.sans(13, color: c.ink),
                          cursorColor: c.accent,
                          cursorHeight: 15,
                          decoration: uiBareDecoration(
                            hintText: codex.searchAllSite
                                ? l10n.codex_searchHintSite
                                : l10n.codex_searchHintBook,
                            hintStyle: UiText.sans(12.5, color: c.faint),
                          ),
                          onChanged: a.onQueryChanged,
                          onSubmitted: a.onQuerySubmitted,
                        ),
                      ),
                      if (codex.query.isNotEmpty)
                        UiIconBox(
                          glyph: UiGlyphs.close,
                          size: 22,
                          glyphSize: 13,
                          onTap: () {
                            _searchCtrl.clear();
                            a.onQueryChanged('');
                          },
                        ),
                      Builder(
                        builder: (ctx) => Tooltip(
                          message: l10n.codex_syntaxHelp,
                          child: UiPressable(
                            key: const Key('codex-syntax-btn'),
                            onTap: () {
                              final box = ctx.findRenderObject()! as RenderBox;
                              _openPop(
                                _CodexPop.syntax,
                                UiPopoverAnchor(
                                  box.localToGlobal(Offset(box.size.width, 32)),
                                  alignRight: true,
                                ),
                              );
                            },
                            builder: (context, hover) => Container(
                              height: 22,
                              padding: const EdgeInsets.symmetric(horizontal: 7),
                              decoration: BoxDecoration(
                                color: hover ? c.hover : Colors.transparent,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 3,
                                children: [
                                  Text(
                                    l10n.codex_syntaxLabel,
                                    style: UiText.sans(
                                      11,
                                      weight: FontWeight.w500,
                                      color: hover ? c.ink : c.muted,
                                    ),
                                  ),
                                  UiGlyph(
                                    UiGlyphs.chevronDown,
                                    size: 11,
                                    color: hover ? c.ink : c.muted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (mainWidth >= 820) ...[
                        const _KeyCap('Ctrl'),
                        const _KeyCap('F'),
                      ],
                    ],
                  ),
                ),
              ),
              if (codex.picking)
                UiBtn(
                  key: const Key('codex-pick-btn'),
                  tone: UiBtnTone.accent,
                  onTap: () => a.onSetPicking(false),
                  children: [
                    const UiGlyph(UiGlyphs.check, size: 14, strokeWidth: 2.4),
                    Text(
                      '${l10n.codex_pickArtistsDone}（${codex.pickedKeys.length}）',
                    ),
                  ],
                )
              else ...[
                if (codex.viewStyle == CodexUiView.wall)
                  UiSeg<OnlineCardSize>(
                    values: OnlineCardSize.values,
                    selected: widget.data.cardSize,
                    labelOf: (s) => switch (s) {
                      OnlineCardSize.small => l10n.codex_cardSizeSmall,
                      OnlineCardSize.medium => l10n.codex_cardSizeMedium,
                      OnlineCardSize.large => l10n.codex_cardSizeLarge,
                    },
                    onChanged: widget.onlineActions.onCardSizeChanged,
                  ),
                UiSeg<CodexUiView>(
                  values: CodexUiView.values,
                  selected: codex.viewStyle,
                  glyphOf: (v) =>
                      v == CodexUiView.wall ? UiGlyphs.grid : UiGlyphs.list,
                  tooltipOf: (v) => v == CodexUiView.wall
                      ? l10n.codex_viewWall
                      : l10n.codex_viewList,
                  onChanged: a.onViewStyleChanged,
                ),
                UiBtn(
                  key: const Key('codex-pick-btn'),
                  onTap: () => a.onSetPicking(true),
                  children: [
                    const UiGlyph(UiGlyphs.select, size: 14),
                    Text(l10n.codex_pickArtists),
                  ],
                ),
                UiIconBox(
                  key: const Key('codex-random-btn'),
                  glyph: UiGlyphs.dice,
                  tone: UiIconBoxTone.bordered,
                  tooltip: l10n.codex_randomExplore,
                  onTap: a.onRandomExplore,
                ),
                Tooltip(
                  message:
                      '${l10n.codex_relayTitle} · ${l10n.codex_relaySummary(poolCount, planBlocks)}',
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      UiIconBox(
                        key: const Key('codex-relay-toggle'),
                        glyph: UiGlyphs.inbox,
                        tone: codex.relay.open
                            ? UiIconBoxTone.on
                            : UiIconBoxTone.bordered,
                        onTap: () => a.onToggleRelay(!codex.relay.open),
                      ),
                      if (poolCount > 0)
                        Positioned(
                          top: -2,
                          right: -2,
                          child: IgnorePointer(
                            child: Container(
                              constraints: const BoxConstraints(
                                minWidth: 15,
                                minHeight: 15,
                              ),
                              padding: const EdgeInsets.symmetric(horizontal: 3),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: c.brand,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '$poolCount',
                                style: UiText.mono(
                                  9.5,
                                  weight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                UiIconBox(
                  glyph: UiGlyphs.panel,
                  tone: inspectorShown ? UiIconBoxTone.on : UiIconBoxTone.plain,
                  tooltip: l10n.online_inspector,
                  onTap: () =>
                      widget.onlineActions.onInspectorChanged(!inspectorShown),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterRow(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final codex = widget.codex;
    final a = widget.codexActions;
    final book = codex.activeBook;
    final hasBatches = (book?.updateFilters.length ?? 0) > 0;
    final hasAnyFilter =
        codex.query.isNotEmpty ||
        codex.selectedPath != null ||
        codex.activeSection != null ||
        codex.updateBatch != null ||
        codex.onlyOriginal ||
        codex.onlyChars ||
        codex.pickOnly;

    final cacheLabel = codex.releaseShort.isNotEmpty
        ? 'R2 ${codex.releaseShort.length > 8 ? codex.releaseShort.substring(0, 8) : codex.releaseShort}'
        : '';

    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(
          bottom: BorderSide(color: c.line.withValues(alpha: .55)),
        ),
      ),
      child: Row(
        spacing: 7,
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 7,
                children: [
                  // 面包屑导航（对齐原型）
                  if (codex.breadcrumbs.isNotEmpty)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 320),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 4,
                        children: [
                          for (var i = 0; i < codex.breadcrumbs.length; i++) ...[
                            if (i > 0)
                              Text('›', style: UiText.sans(12, color: c.faint)),
                            Flexible(
                              child: Text(
                                codex.breadcrumbs[i],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: UiText.sans(
                                  12,
                                  weight: i == codex.breadcrumbs.length - 1
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: i == codex.breadcrumbs.length - 1
                                      ? c.ink
                                      : c.muted,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  if (codex.selectedPath != null)
                    UiBtn(
                      size: UiBtnSize.small,
                      tone: UiBtnTone.ghost,
                      onTap: () => a.onPathSelected(null),
                      children: [
                        const UiGlyph(UiGlyphs.close, size: 11),
                        Text(l10n.codex_clearDir),
                      ],
                    ),
                  if (codex.breadcrumbs.isNotEmpty) const UiVSep(),
                  if (codex.mode == CodexUiMode.browse && hasBatches)
                    Builder(
                      builder: (ctx) {
                        final activeBatchLabel = book!.updateFilters
                            .where((f) => f.id == codex.updateBatch)
                            .firstOrNull
                            ?.label;
                        return UiDropChip(
                          label: activeBatchLabel ?? l10n.codex_filterUpdateAll,
                          glyph: UiGlyphs.clock,
                          onTap: () {
                            final box = ctx.findRenderObject()! as RenderBox;
                            _openPop(
                              _CodexPop.batch,
                              UiPopoverAnchor(
                                box.localToGlobal(const Offset(0, 32)),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  UiFilterChip(
                    key: const Key('codex-filter-original'),
                    label: l10n.codex_filterOnlyOriginal,
                    selected: codex.onlyOriginal,
                    showCheck: true,
                    onTap: () => a.onOnlyOriginalChanged(!codex.onlyOriginal),
                  ),
                  if (codex.showCharFilter)
                    UiFilterChip(
                      key: const Key('codex-filter-chars'),
                      label: l10n.codex_filterOnlyChars,
                      selected: codex.onlyChars,
                      showCheck: true,
                      onTap: () => a.onOnlyCharsChanged(!codex.onlyChars),
                    ),
                  if (codex.picking)
                    UiFilterChip(
                      label: l10n.codex_pickOnly,
                      selected: codex.pickOnly,
                      showCheck: true,
                      count: codex.pickedKeys.length,
                      onTap: () => a.onSetPickOnly(!codex.pickOnly),
                    ),
                  if (hasAnyFilter)
                    UiBtn(
                      size: UiBtnSize.small,
                      tone: UiBtnTone.ghost,
                      onTap: a.onClearFilters,
                      children: [Text(l10n.codex_filterClear)],
                    ),
                ],
              ),
            ),
          ),
          if (cacheLabel.isNotEmpty)
            Tooltip(
              message:
                  '${codex.fromDiskCache ? l10n.codex_releaseCached : (codex.viaProxy ? l10n.codex_releaseProxy : l10n.codex_releaseDirect)} · ${l10n.common_refresh}',
              child: UiPressable(
                onTap: a.onRefresh,
                builder: (context, hover) => UiMini(
                  cacheLabel,
                  tone: UiMiniTone.ok,
                ),
              ),
            ),
          Text(
            book != null && codex.mode == CodexUiMode.browse
                ? '${l10n.codex_resultSummary(codex.totalFiltered)} · ${l10n.codex_bookEntries(book.entryCount)}'
                : l10n.codex_resultSummary(codex.totalFiltered),
            style: UiText.mono(11.5, color: c.faint),
          ),
        ],
      ),
    );
  }

  Widget _buildStyleBanner(BuildContext context, CodexUiStyleBanner banner) {
    final c = context.ui;
    final l10n = context.l10n;
    final codex = widget.codex;
    return Container(
      key: const Key('codex-style-banner'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: c.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.line),
      ),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      banner.title,
                      style: UiText.sans(
                        13.5,
                        weight: FontWeight.w700,
                        color: c.ink,
                      ),
                    ),
                    for (final tag in banner.tags)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: c.evoBg,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          tag,
                          style: UiText.sans(
                            10.5,
                            weight: FontWeight.w600,
                            color: c.evo,
                            height: 1.25,
                          ),
                        ),
                      ),
                    if (banner.artistCount > 0)
                      Text(
                        l10n.codex_styleBannerCount(banner.artistCount),
                        style: UiText.mono(11, color: c.faint),
                      ),
                  ],
                ),
                if (banner.desc.isNotEmpty)
                  Text(
                    banner.desc,
                    style: UiText.sans(12, color: c.muted, height: 1.45),
                  ),
              ],
            ),
          ),
          if (!codex.picking)
            UiBtn(
              size: UiBtnSize.small,
              tone: UiBtnTone.accent,
              onTap: () => widget.codexActions.onSetPicking(true),
              children: [
                const UiGlyph(UiGlyphs.select, size: 13),
                Text(l10n.codex_pickArtists),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildStatusBanner(BuildContext context, String text) {
    final c = context.ui;
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      color: c.evoBg,
      child: Row(
        spacing: 8,
        children: [
          SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(
              strokeWidth: 1.8,
              color: c.evo,
            ),
          ),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: UiText.sans(11.5, weight: FontWeight.w500, color: c.evo),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMainContent(BuildContext context) {
    final l10n = context.l10n;
    final codex = widget.codex;
    final a = widget.codexActions;

    if (codex.bootstrapping && codex.codexes.isEmpty) {
      return _buildSkeletonWall(context);
    }
    if (codex.bootstrapError != null && codex.codexes.isEmpty) {
      return _buildMessageState(
        context,
        glyph: UiGlyphs.alert,
        title: l10n.common_error,
        subtitle: codex.bootstrapError!,
        actionLabel: l10n.common_retry,
        onAction: a.onRefresh,
      );
    }
    if (codex.activeBook?.nsfw == true &&
        !codex.allowNsfw &&
        codex.mode == CodexUiMode.browse) {
      return _buildMessageState(
        context,
        glyph: UiGlyphs.lock,
        title: l10n.codex_nsfwBlockedTitle,
        subtitle: l10n.codex_nsfwBlockedHint,
        actionLabel: l10n.codex_bookUnlockNsfw,
        onAction: () => a.onAllowNsfwChanged(true),
      );
    }
    if (codex.activeBookLoading && codex.items.isEmpty) {
      return _buildSkeletonWall(context);
    }
    if (codex.activeBookError != null && codex.items.isEmpty) {
      return _buildMessageState(
        context,
        glyph: UiGlyphs.alert,
        title: l10n.common_error,
        subtitle: codex.activeBookError!,
        actionLabel: l10n.common_retry,
        onAction: a.onRefresh,
      );
    }
    if (codex.items.isEmpty) {
      return _buildMessageState(
        context,
        glyph: UiGlyphs.search,
        title: l10n.codex_emptyTitle,
        subtitle: l10n.codex_emptyHint,
        actionLabel: l10n.codex_filterClear,
        onAction: a.onClearFilters,
      );
    }

    if (codex.viewStyle == CodexUiView.list) {
      return _buildListView(context);
    }
    return _buildMasonryWall(context);
  }

  Widget _buildMasonryWall(BuildContext context) {
    final codex = widget.codex;
    final cardSize = widget.data.cardSize;
    final small = cardSize == OnlineCardSize.small;

    return LayoutBuilder(
      builder: (context, constraints) {
        final innerWidth = math.max(240.0, constraints.maxWidth - 36);
        final cols = OnlineLayout.columns(innerWidth, cardSize);
        final colWidth = (innerWidth - (cols - 1) * OnlineLayout.gap) / cols;
        final heights = [
          for (final item in codex.items)
            OnlineLayout.imageHeight(colWidth, item.aspect) +
                (small ? 0 : 42),
        ];
        final assigned = OnlineLayout.assign(heights, cols);
        final remaining = codex.totalFiltered - codex.items.length;

        return SingleChildScrollView(
          controller: _scrollCtrl,
          padding: EdgeInsets.fromLTRB(
            18,
            12,
            18,
            codex.picking ? 80 : 28,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (codex.styleBanner != null)
                _buildStyleBanner(context, codex.styleBanner!),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: OnlineLayout.gap,
                children: [
                  for (final col in assigned)
                    Expanded(
                      child: Column(
                        spacing: 14,
                        children: [
                          for (final idx in col)
                            _CodexWallCard(
                              card: codex.items[idx],
                              width: colWidth,
                              small: small,
                              selected:
                                  codex.selectedKey == codex.items[idx].key,
                              picking: codex.picking,
                              siteSearch: codex.mode == CodexUiMode.siteSearch,
                              onTap: () => _tapEntry(codex.items[idx].key),
                              onQuickSend: (anchor) =>
                                  _requestSend(codex.items[idx].key, anchor),
                              onToggleFav: () => widget.codexActions
                                  .onToggleFavorite(codex.items[idx].key),
                              onAddRelay: () =>
                                  widget.codexActions.onAddToRelay(
                                    codex.items[idx].key,
                                    alsoAddToPlan: false,
                                  ),
                              onCopy: () => widget.codexActions
                                  .onCopyText(codex.items[idx].prompt),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
              if (codex.hasMore && remaining > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 18),
                  child: Center(
                    child: UiBtn(
                      onTap: widget.codexActions.onLoadMore,
                      children: [Text(context.l10n.codex_loadMore(remaining))],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildListView(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final codex = widget.codex;
    final a = widget.codexActions;
    final remaining = codex.totalFiltered - codex.items.length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final innerW = math.max(320.0, constraints.maxWidth - 36);
        final cols = innerW >= 840 ? 2 : 1;
        final rows = <List<CodexUiCard>>[];
        for (var i = 0; i < codex.items.length; i += cols) {
          rows.add(
            codex.items.sublist(
              i,
              math.min(i + cols, codex.items.length),
            ),
          );
        }

        return SingleChildScrollView(
          controller: _scrollCtrl,
          padding: EdgeInsets.fromLTRB(
            18,
            12,
            18,
            codex.picking ? 80 : 28,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (codex.styleBanner != null)
                _buildStyleBanner(context, codex.styleBanner!),
              for (final row in rows)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      for (final item in row)
                        Expanded(
                          child: _buildListCard(context, item, c, l10n, codex, a),
                        ),
                      if (row.length < cols)
                        for (var k = row.length; k < cols; k++)
                          const Expanded(child: SizedBox.shrink()),
                    ],
                  ),
                ),
              if (codex.hasMore && remaining > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Center(
                    child: UiBtn(
                      onTap: a.onLoadMore,
                      children: [Text(l10n.codex_loadMore(remaining))],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildListCard(
    BuildContext context,
    CodexUiCard item,
    UiColors c,
    dynamic l10n,
    CodexViewData codex,
    CodexActions a,
  ) {
    final selected = codex.selectedKey == item.key;
    final picked = item.pickOrder != null;
    final sub = item.styleTag != null && item.postCount != null
        ? '${item.styleTag} · ${codexFormatCount(item.postCount!)} post'
        : (item.styleTag ?? item.pathLabel);

    return UiPressable(
      key: Key('codex-list-item-${item.entryId}'),
      onTap: () => _tapEntry(item.key),
      builder: (context, hover) => Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: c.raised,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: picked
                ? c.evo
                : (selected ? c.accent : (hover ? c.strong : c.line)),
            width: selected || picked ? 1.5 : 1,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: c.accent.withValues(alpha: .14),
                    spreadRadius: 2,
                  ),
                ]
              : null,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Container(
              width: 106,
              height: 146,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: c.control,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (item.thumb != null)
                    Image(image: item.thumb!, fit: BoxFit.cover)
                  else
                    Center(
                      child: UiGlyph(UiGlyphs.image, size: 20, color: c.faint),
                    ),
                  if (picked)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: _PickNumberBadge(order: item.pickOrder!),
                    )
                  else if (item.hasOriginal)
                    const Positioned(
                      top: 6,
                      left: 6,
                      child: OnlineBadge(
                        text: 'PNG',
                        color: Color(0xD9128052),
                      ),
                    ),
                  if (item.mediaCount > 1)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: OnlineBadge(
                        text: '${item.mediaCount}',
                        glyph: UiGlyphs.layers,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 5,
                children: [
                  Row(
                    spacing: 6,
                    children: [
                      Expanded(
                        child: Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(
                            13,
                            weight: FontWeight.w700,
                            color: c.ink,
                          ),
                        ),
                      ),
                      if (item.bookTitle.isNotEmpty)
                        UiMini(
                          item.bookTitle.length > 10
                              ? item.bookTitle.substring(0, 10)
                              : item.bookTitle,
                        ),
                    ],
                  ),
                  if (sub.isNotEmpty)
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(11, color: c.faint),
                    ),
                  Expanded(
                    child: Text(
                      item.prompt,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.mono(11.5, color: c.ink, height: 1.5),
                    ),
                  ),
                  Row(
                    spacing: 5,
                    children: [
                      UiBtn(
                        size: UiBtnSize.small,
                        onTap: () => a.onCopyText(item.prompt),
                        children: [
                          const UiGlyph(UiGlyphs.copy, size: 12),
                          Text(context.l10n.common_copy),
                        ],
                      ),
                      UiBtn(
                        size: UiBtnSize.small,
                        onTap: () =>
                            a.onAddToRelay(item.key, alsoAddToPlan: false),
                        children: [
                          const UiGlyph(UiGlyphs.inbox, size: 12),
                          Text(context.l10n.codex_addToRelay),
                        ],
                      ),
                      Builder(
                        builder: (btnCtx) => UiBtn(
                          size: UiBtnSize.small,
                          tone: UiBtnTone.primary,
                          onTap: () {
                            final box = btnCtx.findRenderObject()! as RenderBox;
                            _requestSend(
                              item.key,
                              UiPopoverAnchor(
                                box.localToGlobal(Offset(box.size.width, -8)),
                                alignBottom: true,
                                alignRight: true,
                              ),
                            );
                          },
                          children: [
                            const UiGlyph(UiGlyphs.send, size: 12),
                            Text(
                              item.isSingleArtist
                                  ? context.l10n.codex_sendAppendShort
                                  : context.l10n.online_send,
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      UiIconBox(
                        glyph: UiGlyphs.heartLib,
                        size: 24,
                        glyphSize: 13,
                        filled: item.favorited,
                        color: item.favorited ? c.fav : c.muted,
                        onTap: () => a.onToggleFavorite(item.key),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPickBar(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final codex = widget.codex;
    final a = widget.codexActions;
    final count = codex.pickedKeys.length;
    final fg = c.bg;

    return Container(
      key: const Key('codex-pick-bar'),
      padding: const EdgeInsets.fromLTRB(14, 6, 7, 6),
      decoration: BoxDecoration(
        color: c.ink,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: c.dark ? .52 : .18),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            Text(
              l10n.codex_pickSelected(count),
              style: UiText.sans(13, weight: FontWeight.w600, color: fg),
            ),
            const SizedBox(width: 2),
            _SelBarButton(
              label: l10n.codex_pickOnly,
              fg: fg,
              active: codex.pickOnly,
              onTap: () => a.onSetPickOnly(!codex.pickOnly),
            ),
            UiVSep(height: 18, color: fg.withValues(alpha: .25)),
            _SelBarButton(
              glyph: UiGlyphs.inbox,
              label: l10n.codex_pickAddToRelay,
              bg: c.evo,
              fg: c.onEvo,
              onTap: count == 0 ? null : a.onAddPickedToRelay,
            ),
            if (a.onSendPicked != null)
              _SelBarButton(
                glyph: UiGlyphs.send,
                label: l10n.codex_relayAppendGen,
                bg: c.brand,
                fg: Colors.white,
                onTap: count == 0 ? null : a.onSendPicked,
              ),
            _SelBarButton(
              glyph: UiGlyphs.copy,
              label: l10n.common_copy,
              fg: fg,
              onTap: count == 0 ? null : a.onCopyPicked,
            ),
            _SelBarButton(
              glyph: UiGlyphs.heartLib,
              label: l10n.online_favorite,
              fg: fg,
              onTap: count == 0 ? null : () => a.onFavoritePicked(null),
            ),
            UiVSep(height: 18, color: fg.withValues(alpha: .25)),
            UiIconBox(
              glyph: UiGlyphs.close,
              size: 28,
              glyphSize: 14,
              color: fg,
              tooltip: l10n.codex_relayClear,
              onTap: () {
                _pickAnchor = null;
                if (count > 0) {
                  a.onClearPicked();
                } else {
                  a.onSetPicking(false);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSkeletonWall(BuildContext context) {
    final c = context.ui;
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = OnlineLayout.columns(
          math.max(240.0, constraints.maxWidth - 36),
          widget.data.cardSize,
        );
        return SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              for (var col = 0; col < cols; col++)
                Expanded(
                  child: Column(
                    spacing: 12,
                    children: [
                      for (var row = 0; row < 4; row++)
                        Container(
                          height: 180.0 + ((col + row) % 3) * 44,
                          decoration: BoxDecoration(
                            color: c.control,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMessageState(
    BuildContext context, {
    required String glyph,
    required String title,
    required String subtitle,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    final c = context.ui;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: OnlineDashedBox(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              UiGlyph(glyph, size: 28, color: c.faint),
              Text(
                title,
                textAlign: TextAlign.center,
                style: UiText.sans(14, weight: FontWeight.w700, color: c.ink),
              ),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: UiText.sans(12.5, color: c.muted, height: 1.5),
              ),
              const SizedBox(height: 4),
              UiBtn(
                tone: UiBtnTone.primary,
                onTap: onAction,
                children: [Text(actionLabel)],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CodexWallCard extends StatefulWidget {
  const _CodexWallCard({
    required this.card,
    required this.width,
    required this.small,
    required this.selected,
    required this.picking,
    required this.siteSearch,
    required this.onTap,
    required this.onQuickSend,
    required this.onToggleFav,
    required this.onAddRelay,
    required this.onCopy,
  });

  final CodexUiCard card;
  final double width;
  final bool small;
  final bool selected;
  final bool picking;
  final bool siteSearch;
  final VoidCallback onTap;
  final ValueChanged<UiPopoverAnchor> onQuickSend;
  final VoidCallback onToggleFav;
  final VoidCallback onAddRelay;
  final VoidCallback onCopy;

  @override
  State<_CodexWallCard> createState() => _CodexWallCardState();
}

class _CodexWallCardState extends State<_CodexWallCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final card = widget.card;
    final imgH = OnlineLayout.imageHeight(widget.width, card.aspect);
    final picked = widget.picking && card.pickOrder != null;
    final lastPath = card.pathLabel.contains(' / ')
        ? card.pathLabel.split(' / ').last
        : card.pathLabel;
    final subLeft = card.styleTag ?? lastPath;
    final subRight = card.postCount != null && card.postCount! > 0
        ? '${codexFormatCount(card.postCount!)} post'
        : (card.characterCount > 0
              ? l10n.codex_charCountBadge(card.characterCount)
              : (widget.siteSearch ? card.bookTitle : ''));

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: Key('codex-card-${card.entryId}'),
        onTap: widget.onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: imgH,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: c.control,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: picked
                      ? c.evo
                      : (widget.selected
                            ? c.accent
                            : c.ink.withValues(alpha: .08)),
                  width: picked ? 2.5 : (widget.selected ? 2 : 1),
                ),
                boxShadow: picked
                    ? [
                        BoxShadow(
                          color: c.evo.withValues(alpha: .22),
                          spreadRadius: 3,
                        ),
                      ]
                    : widget.selected
                    ? [
                        BoxShadow(
                          color: c.accent.withValues(alpha: .18),
                          spreadRadius: 3,
                        ),
                      ]
                    : _hover
                    ? [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: c.dark ? .45 : .14,
                          ),
                          blurRadius: 22,
                          offset: const Offset(0, 8),
                        ),
                      ]
                    : null,
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (card.thumb != null)
                    Image(
                      image: card.thumb!,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => Center(
                        child: UiGlyph(UiGlyphs.image, size: 22, color: c.faint),
                      ),
                    )
                  else
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Text(
                          card.prompt,
                          maxLines: 5,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.mono(11, color: c.muted, height: 1.4),
                        ),
                      ),
                    ),
                  // 左上角：多选序号圆标 或 PNG / 新 徽章
                  Positioned(
                    top: 7,
                    left: 7,
                    child: widget.picking
                        ? (picked
                              ? _PickNumberBadge(order: card.pickOrder!)
                              : Container(
                                  width: 22,
                                  height: 22,
                                  decoration: BoxDecoration(
                                    color: Colors.black38,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: .85),
                                      width: 2,
                                    ),
                                  ),
                                ))
                        : Row(
                            spacing: 4,
                            children: [
                              if (card.hasOriginal)
                                const OnlineBadge(
                                  text: 'PNG',
                                  color: Color(0xD9128052),
                                )
                              else if (card.isNew)
                                Container(
                                  height: 20,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFD21F),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    'NEW',
                                    style: UiText.mono(
                                      10,
                                      weight: FontWeight.w700,
                                      color: const Color(0xFF111111),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                  ),
                  // 右上角：独立圆形收藏心 + 多图数徽章（对齐原型）
                  if (!widget.picking) ...[
                    if (card.mediaCount > 1)
                      Positioned(
                        top: 7,
                        right: (card.favorited || _hover) ? 36 : 7,
                        child: OnlineBadge(
                          text: '${card.mediaCount}',
                          glyph: UiGlyphs.layers,
                        ),
                      ),
                    if (card.favorited || _hover)
                      Positioned(
                        top: 7,
                        right: 7,
                        child: UiPressable(
                          onTap: widget.onToggleFav,
                          builder: (context, favHover) => Container(
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: card.favorited
                                  ? Colors.white.withValues(alpha: .94)
                                  : const Color(0xB8141414),
                              shape: BoxShape.circle,
                            ),
                            child: UiGlyph(
                              UiGlyphs.heartLib,
                              size: 13,
                              filled: card.favorited,
                              color: card.favorited ? c.fav : Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                  // 底部磨砂悬停操作条：[蓝色发送/追加] [中转站] [复制]（对齐原型 .hovbar）
                  if (_hover && !widget.picking)
                    Positioned(
                      left: 7,
                      right: 7,
                      bottom: 7,
                      child: OnlineFrosted(
                        radius: 8,
                        color: const Color(0xD6101010),
                        child: SizedBox(
                          height: 32,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: Row(
                              spacing: 2,
                              children: [
                                Expanded(
                                  child: Builder(
                                    builder: (btnCtx) => UiPressable(
                                      onTap: () {
                                        final box =
                                            btnCtx.findRenderObject()!
                                                as RenderBox;
                                        widget.onQuickSend(
                                          UiPopoverAnchor(
                                            box.localToGlobal(
                                              Offset(box.size.width, -8),
                                            ),
                                            alignBottom: true,
                                            alignRight: true,
                                          ),
                                        );
                                      },
                                      builder: (context, hover) => Container(
                                        height: 26,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                        ),
                                        decoration: BoxDecoration(
                                          color: hover
                                              ? Color.lerp(
                                                  c.brand,
                                                  Colors.white,
                                                  .1,
                                                )
                                              : c.brand,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          spacing: 4,
                                          children: [
                                            const UiGlyph(
                                              UiGlyphs.send,
                                              size: 12,
                                              color: Colors.white,
                                            ),
                                            Flexible(
                                              child: Text(
                                                card.isSingleArtist
                                                    ? l10n.codex_sendAppendShort
                                                    : l10n.codex_sendQuickShort,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: UiText.sans(
                                                  11.5,
                                                  weight: FontWeight.w500,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                _HoverAction(
                                  glyph: UiGlyphs.inbox,
                                  tooltip: l10n.codex_addToRelay,
                                  onTap: widget.onAddRelay,
                                ),
                                _HoverAction(
                                  glyph: UiGlyphs.copy,
                                  tooltip: l10n.online_copyPrompt,
                                  onTap: widget.onCopy,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (!widget.small)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 2, right: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 1,
                  children: [
                    Text(
                      card.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        12.5,
                        weight: FontWeight.w600,
                        color: c.ink,
                        height: 1.38,
                      ),
                    ),
                    Row(
                      spacing: 6,
                      children: [
                        Expanded(
                          child: Text(
                            subLeft,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.sans(
                              11.5,
                              color: c.muted,
                              height: 1.45,
                            ),
                          ),
                        ),
                        if (subRight.isNotEmpty)
                          Text(
                            subRight,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.mono(10.5, color: c.faint),
                          ),
                      ],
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

class _PickNumberBadge extends StatelessWidget {
  const _PickNumberBadge({required this.order});
  final int order;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.evo,
        shape: BoxShape.circle,
        boxShadow: const [
          BoxShadow(color: Color(0x66000000), blurRadius: 6, offset: Offset(0, 2)),
        ],
      ),
      child: Text(
        '$order',
        style: UiText.mono(12, weight: FontWeight.w700, color: Colors.white),
      ),
    );
  }
}

class _KeyCap extends StatelessWidget {
  const _KeyCap(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.raised,
        borderRadius: BorderRadius.circular(4),
        border: Border(
          top: BorderSide(color: c.line),
          left: BorderSide(color: c.line),
          right: BorderSide(color: c.line),
          bottom: BorderSide(color: c.line, width: 2),
        ),
      ),
      child: Text(
        text,
        style: UiText.mono(10, weight: FontWeight.w500, color: c.muted),
      ),
    );
  }
}

class _SelBarButton extends StatelessWidget {
  const _SelBarButton({
    required this.label,
    required this.fg,
    this.glyph,
    this.bg,
    this.active = false,
    this.onTap,
  });

  final String label;
  final Color fg;
  final String? glyph;
  final Color? bg;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    final fill = bg;
    return Opacity(
      opacity: disabled ? .45 : 1,
      child: UiPressable(
        onTap: onTap,
        builder: (context, hover) => Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: fill != null
                ? (hover
                      ? Color.alphaBlend(fg.withValues(alpha: .08), fill)
                      : fill)
                : fg.withValues(alpha: active ? .22 : (hover ? .15 : 0)),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              if (glyph != null) UiGlyph(glyph!, size: 14, color: fg),
              Text(
                label,
                style: UiText.sans(
                  12,
                  weight: active || bg != null
                      ? FontWeight.w600
                      : FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HoverAction extends StatelessWidget {
  const _HoverAction({
    required this.glyph,
    required this.onTap,
    this.tooltip,
  });

  final String glyph;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final child = UiPressable(
      onTap: onTap,
      builder: (context, hover) => Container(
        width: 26,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: hover ? Colors.white.withValues(alpha: .16) : null,
          borderRadius: BorderRadius.circular(6),
        ),
        child: UiGlyph(glyph, size: 13, color: Colors.white),
      ),
    );
    return tooltip != null ? Tooltip(message: tooltip!, child: child) : child;
  }
}
