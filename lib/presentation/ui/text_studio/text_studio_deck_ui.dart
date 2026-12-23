import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_text.dart';
import 'text_pixel_icon.dart';
import 'text_studio_composer_fx.dart';

/// 输入栏底部自定义「玩家交互盒」按需入口（1A：无栏目时彻底隐藏不占位置）。
class TextActionDeckControlButton extends StatefulWidget {
  const TextActionDeckControlButton({
    super.key,
    required this.deck,
    required this.stagedActions,
    required this.pendingDiscards,
    required this.onToggleStageItem,
    required this.onDiscardItem,
    this.onOpenChanged,
    this.maxStagedCount = 3,
  });

  final TextActionDeck? deck;
  final List<TextInvokedActionRef> stagedActions;
  final List<TextDiscardedActionRef> pendingDiscards;
  final void Function(String tabId, String itemId) onToggleStageItem;
  final void Function(String tabId, String itemId) onDiscardItem;
  final int maxStagedCount;
  final ValueChanged<bool>? onOpenChanged;

  @override
  State<TextActionDeckControlButton> createState() =>
      _TextActionDeckControlButtonState();
}

class _TextActionDeckControlButtonState
    extends State<TextActionDeckControlButton> {
  final GlobalKey _anchorKey = GlobalKey();
  OverlayEntry? _entry;
  var _hover = false;
  String? _selectedTabId;

  bool get _open => _entry != null;

  @override
  void didUpdateWidget(covariant TextActionDeckControlButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final deck = widget.deck;
    if (deck == null || !deck.isVisible) {
      if (_entry != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _close();
        });
      }
      return;
    }
    if (_entry != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _entry?.markNeedsBuild();
      });
    }
  }

  @override
  void dispose() {
    _close(notify: false);
    super.dispose();
  }

  void _close({bool notify = true}) {
    if (_open) widget.onOpenChanged?.call(false);
    _entry?.remove();
    _entry = null;
    if (notify && mounted) setState(() {});
  }

  void _toggle() {
    if (_open) {
      _close();
      return;
    }
    final deck = widget.deck;
    if (deck == null || !deck.isVisible) return;
    final overlay = Overlay.of(context, rootOverlay: false);
    final overlayBox = overlay.context.findRenderObject() as RenderBox?;
    final triggerBox =
        _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    if (overlayBox == null || triggerBox == null) return;

    final topLeft = triggerBox.localToGlobal(
      Offset.zero,
      ancestor: overlayBox,
    );
    final overlaySize = overlayBox.size;
    final bottomOffset = (overlaySize.height - topLeft.dy + 8)
        .clamp(12.0, math.max(12.0, overlaySize.height - 160.0))
        .toDouble();

    _entry = OverlayEntry(
      builder: (ctx) {
        final liveDeck = widget.deck;
        if (liveDeck == null || !liveDeck.isVisible) {
          return const SizedBox.shrink();
        }
        final liveW = math.min(
          liveDeck.effectiveWidth,
          math.max(260.0, overlaySize.width - 24.0),
        );
        final liveH = math.min(
          liveDeck.effectiveMaxHeight,
          math.max(200.0, overlaySize.height - 140.0),
        );
        final liveLeft = topLeft.dx
            .clamp(12.0, math.max(12.0, overlaySize.width - liveW - 12.0))
            .toDouble();
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _close,
              ),
            ),
            Positioned(
              left: liveLeft,
              bottom: bottomOffset,
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): _close,
                },
                child: Focus(
                  autofocus: true,
                  child: Material(
                    type: MaterialType.transparency,
                    child: TextActionDeckPopoverCard(
                      deck: liveDeck,
                      width: liveW,
                      maxListHeight: liveH,
                      selectedTabId: _selectedTabId,
                      onSelectTab: (id) {
                        _selectedTabId = id;
                        _entry?.markNeedsBuild();
                      },
                      stagedActions: widget.stagedActions,
                      pendingDiscards: widget.pendingDiscards,
                      maxStagedCount: widget.maxStagedCount,
                      onToggleStageItem: widget.onToggleStageItem,
                      onDiscardItem: widget.onDiscardItem,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    overlay.insert(_entry!);
    widget.onOpenChanged?.call(true);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final deck = widget.deck;
    if (deck == null || !deck.isVisible) return const SizedBox.shrink();

    final c = context.ui;
    final tone = resolveNarrativeToneColor(c, deck.tone);
    final overloadedTab = deck.tabs.where((t) => t.isOverCapacity).firstOrNull;
    final isOver = overloadedTab != null;
    final singleTab = deck.isSingleTab ? deck.tabs.first : null;
    final stagedCount = widget.stagedActions.length;

    String? suffix;
    Color suffixColor = c.faint;
    if (isOver) {
      suffix = '${overloadedTab.items.length}/${overloadedTab.capacity}';
      suffixColor = c.error;
    } else if (stagedCount > 0) {
      suffix = '· $stagedCount';
      suffixColor = tone;
    } else if (singleTab != null && singleTab.capacity != null) {
      suffix = '${singleTab.items.length}/${singleTab.capacity}';
      suffixColor = c.faint;
    }

    final engaged = _hover || _open || stagedCount > 0;
    final bgColor = isOver
        ? c.error.withValues(alpha: (_hover || _open) ? .18 : .11)
        : (stagedCount > 0
              ? tone.withValues(alpha: (_hover || _open) ? .16 : .10)
              : ((_hover || _open)
                    ? TextStudioGlassStyle.segHoverFill(c)
                    : Colors.transparent));
    final border = isOver
        ? Border.all(color: c.error.withValues(alpha: .46))
        : (stagedCount > 0
              ? Border.all(color: tone.withValues(alpha: .36))
              : ((_hover || _open)
                    ? Border.all(color: TextStudioGlassStyle.rim(c))
                    : null));

    return Tooltip(
      message: deck.effectiveTitle,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          key: const Key('text-studio-deck-btn'),
          behavior: HitTestBehavior.opaque,
          onTap: _toggle,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 152),
            child: Container(
              key: _anchorKey,
              height: 26,
              padding: const EdgeInsets.symmetric(horizontal: 7),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(7),
                border: border,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                spacing: 5,
                children: [
                  TextPixelIcon(
                    iconKey: deck.effectiveIcon,
                    size: 14,
                    color: isOver ? c.error : (engaged ? tone : c.muted),
                  ),
                  Flexible(
                    child: Text(
                      deck.effectiveTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        11.5,
                        weight: FontWeight.w500,
                        color: isOver
                            ? c.error
                            : (engaged ? c.ink : c.muted),
                      ),
                    ),
                  ),
                  if (suffix != null)
                    Text(
                      suffix,
                      key: const Key('text-studio-deck-btn-badge'),
                      style: UiText.mono(
                        10.5,
                        weight: isOver
                            ? FontWeight.w700
                            : (stagedCount > 0
                                  ? FontWeight.w600
                                  : FontWeight.w400),
                        color: suffixColor,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 自定义「玩家交互盒」浮层卡片（独立导出，便于 Overlay 与视觉自查复用）。
class TextActionDeckPopoverCard extends StatefulWidget {
  const TextActionDeckPopoverCard({
    super.key,
    required this.deck,
    this.width,
    this.maxListHeight,
    this.selectedTabId,
    this.onSelectTab,
    required this.stagedActions,
    required this.pendingDiscards,
    required this.onToggleStageItem,
    required this.onDiscardItem,
    this.maxStagedCount = 3,
  });

  final TextActionDeck deck;
  final double? width;
  final double? maxListHeight;
  final String? selectedTabId;
  final ValueChanged<String>? onSelectTab;
  final List<TextInvokedActionRef> stagedActions;
  final List<TextDiscardedActionRef> pendingDiscards;
  final void Function(String tabId, String itemId) onToggleStageItem;
  final void Function(String tabId, String itemId) onDiscardItem;
  final int maxStagedCount;

  @override
  State<TextActionDeckPopoverCard> createState() =>
      _TextActionDeckPopoverCardState();
}

class _TextActionDeckPopoverCardState extends State<TextActionDeckPopoverCard> {
  final ScrollController _tabScrollCtrl = ScrollController();
  late String _activeTabId;
  String? _confirmingDiscardKey;
  var _canScrollLeft = false;
  var _canScrollRight = false;

  @override
  void initState() {
    super.initState();
    _activeTabId = _resolveInitialTabId();
    _tabScrollCtrl.addListener(_syncTabArrows);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncTabArrows());
  }

  @override
  void didUpdateWidget(covariant TextActionDeckPopoverCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final tabs = widget.deck.tabs;
    if (widget.selectedTabId != null &&
        tabs.any((t) => t.id == widget.selectedTabId)) {
      _activeTabId = widget.selectedTabId!;
    } else if (!tabs.any((t) => t.id == _activeTabId)) {
      _activeTabId = _resolveInitialTabId();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncTabArrows());
  }

  String _resolveInitialTabId() {
    final tabs = widget.deck.tabs;
    if (tabs.isEmpty) return '';
    if (widget.selectedTabId != null &&
        tabs.any((t) => t.id == widget.selectedTabId)) {
      return widget.selectedTabId!;
    }
    final over = tabs.where((t) => t.isOverCapacity).firstOrNull;
    return over?.id ?? tabs.first.id;
  }

  void _syncTabArrows() {
    if (!mounted || !_tabScrollCtrl.hasClients) return;
    final pos = _tabScrollCtrl.position;
    final left = pos.pixels > 2.0;
    final right = pos.pixels < pos.maxScrollExtent - 2.0;
    if (left != _canScrollLeft || right != _canScrollRight) {
      setState(() {
        _canScrollLeft = left;
        _canScrollRight = right;
      });
    }
  }

  void _scrollTabsBy(double delta) {
    if (!_tabScrollCtrl.hasClients) return;
    final pos = _tabScrollCtrl.position;
    if (pos.maxScrollExtent <= 0) return;
    final next = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    _tabScrollCtrl.jumpTo(next);
  }

  @override
  void dispose() {
    _tabScrollCtrl.removeListener(_syncTabArrows);
    _tabScrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final deck = widget.deck;
    if (!deck.isVisible) return const SizedBox.shrink();

    final activeTab =
        deck.tabs.where((t) => t.id == _activeTabId).firstOrNull ??
        deck.tabs.first;
    final deckTone = resolveNarrativeToneColor(c, deck.tone);
    final activeTone = activeTab.tone.trim().isNotEmpty
        ? resolveNarrativeToneColor(c, activeTab.tone)
        : deckTone;
    final isOver = activeTab.isOverCapacity;
    final headerAccent = isOver ? c.error : deckTone;
    final cardW = widget.width ?? deck.effectiveWidth;
    final listMaxH = widget.maxListHeight ?? deck.effectiveMaxHeight;
    final useTwoCols = deck.effectiveColumns >= 2 && cardW >= 460;

    final stagedKeys = {
      for (final r in widget.stagedActions) '${r.tabId}::${r.itemId}',
    };
    final capRatio = activeTab.capacity != null && activeTab.capacity! > 0
        ? (activeTab.items.length / activeTab.capacity!).clamp(0.0, 1.0)
        : 0.0;

    return Container(
      key: const Key('text-studio-deck-popover'),
      width: cardW,
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: isOver ? c.error.withValues(alpha: .55) : c.border,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: c.dark ? .46 : .14),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 顶部 2px 容量微线（仅在当前栏设容量时显示；超载才转红，4/4 保持平静）
          if (activeTab.capacity != null)
            SizedBox(
              height: 2,
              child: Stack(
                children: [
                  Container(color: c.border.withValues(alpha: .55)),
                  FractionallySizedBox(
                    widthFactor: capRatio,
                    child: Container(
                      color: isOver
                          ? c.error
                          : activeTone.withValues(alpha: .65),
                    ),
                  ),
                ],
              ),
            ),

          // 顶栏标题 + 容量或栏目计数
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 9),
            child: Row(
              children: [
                TextPixelIcon(
                  iconKey: deck.effectiveIcon,
                  size: 15,
                  color: headerAccent,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    deck.effectiveTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      12.5,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (deck.isSingleTab && activeTab.capacity != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 5,
                    children: [
                      Text(
                        '${activeTab.items.length} / ${activeTab.capacity}',
                        key: const Key('text-studio-deck-capacity-readout'),
                        style: UiText.mono(
                          11.5,
                          weight: isOver ? FontWeight.w700 : FontWeight.w500,
                          color: isOver ? c.error : c.muted,
                        ),
                      ),
                      if (isOver)
                        Text(
                          '· ${l.textStudio_deckOverloaded(activeTab.overflowCount)}',
                          key: const Key('text-studio-deck-overload-badge'),
                          style: UiText.sans(
                            11,
                            weight: FontWeight.w600,
                            color: c.error,
                          ),
                        ),
                    ],
                  )
                else if (deck.tabs.length >= 2)
                  Text(
                    isOver
                        ? l.textStudio_deckOverloaded(activeTab.overflowCount)
                        : l.textStudio_deckTabsCount(deck.tabs.length),
                    style: UiText.sans(
                      11,
                      weight: isOver ? FontWeight.w600 : FontWeight.w400,
                      color: isOver ? c.error : c.faint,
                    ),
                  ),
              ],
            ),
          ),

          // 多栏 Geist 下划线 Tab 栏（支持桌面鼠标垂直滚轮直接横滚 + ‹ / › 箭头）
          if (deck.tabs.length >= 2)
            Container(
              height: 34,
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: c.border.withValues(alpha: .55)),
                  bottom: BorderSide(color: c.border.withValues(alpha: .72)),
                ),
              ),
              child: Stack(
                children: [
                  Listener(
                    onPointerSignal: (event) {
                      if (event is PointerScrollEvent) {
                        final delta = event.scrollDelta.dy.abs() > 0.1
                            ? event.scrollDelta.dy
                            : event.scrollDelta.dx;
                        _scrollTabsBy(delta);
                      }
                    },
                    child: SingleChildScrollView(
                      key: const Key('text-studio-deck-tabs-scroll'),
                      controller: _tabScrollCtrl,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        children: [
                          for (final tab in deck.tabs)
                            _DeckTabChip(
                              tab: tab,
                              selected: tab.id == activeTab.id,
                              fallbackTone: deckTone,
                              onTap: () {
                                setState(() {
                                  _activeTabId = tab.id;
                                  _confirmingDiscardKey = null;
                                });
                                widget.onSelectTab?.call(tab.id);
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (_canScrollLeft)
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      child: _TabEdgeArrow(
                        icon: Icons.chevron_left_rounded,
                        isLeft: true,
                        onTap: () => _scrollTabsBy(-110),
                      ),
                    ),
                  if (_canScrollRight)
                    Positioned(
                      right: 0,
                      top: 0,
                      bottom: 0,
                      child: _TabEdgeArrow(
                        icon: Icons.chevron_right_rounded,
                        isLeft: false,
                        onTap: () => _scrollTabsBy(110),
                      ),
                    ),
                ],
              ),
            )
          else
            Container(height: 1, color: c.border.withValues(alpha: .65)),

          // 条目列表（单列或 xl 双列，无框像素图标 + meta 紧跟名称右侧）
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: listMaxH),
            child: activeTab.items.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 24,
                    ),
                    child: Center(
                      child: Text(
                        l.textStudio_deckTabEmpty,
                        style: UiText.sans(12, color: c.faint),
                      ),
                    ),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 6,
                    ),
                    child: useTwoCols
                        ? _buildTwoColumnItems(
                            activeTab,
                            stagedKeys,
                            activeTone,
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final item in activeTab.items)
                                _buildItemRow(
                                  activeTab,
                                  item,
                                  stagedKeys,
                                  activeTone,
                                ),
                            ],
                          ),
                  ),
          ),

          // 底栏提示 + 已插计数
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            decoration: BoxDecoration(
              color: c.panel,
              border: Border(
                top: BorderSide(color: c.border.withValues(alpha: .72)),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    isOver
                        ? l.textStudio_deckOverloadHint(activeTab.overflowCount)
                        : (widget.pendingDiscards.isNotEmpty
                              ? l.textStudio_deckPendingDiscardHint(
                                  widget.pendingDiscards.length,
                                )
                              : l.textStudio_deckFooterHint),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      11,
                      weight: isOver ? FontWeight.w500 : FontWeight.w400,
                      color: isOver
                          ? c.error
                          : (widget.pendingDiscards.isNotEmpty
                                ? c.muted
                                : c.faint),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  l.textStudio_deckStagedCount(
                    widget.stagedActions.length,
                    widget.maxStagedCount,
                  ),
                  style: UiText.mono(
                    11,
                    weight: FontWeight.w500,
                    color: widget.stagedActions.isNotEmpty
                        ? deckTone
                        : c.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTwoColumnItems(
    TextActionTab tab,
    Set<String> stagedKeys,
    Color fallbackTone,
  ) {
    final rows = <Widget>[];
    for (var i = 0; i < tab.items.length; i += 2) {
      final left = tab.items[i];
      final right = i + 1 < tab.items.length ? tab.items[i + 1] : null;
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _buildItemRow(tab, left, stagedKeys, fallbackTone),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: right != null
                  ? _buildItemRow(tab, right, stagedKeys, fallbackTone)
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }

  Widget _buildItemRow(
    TextActionTab tab,
    TextActionItem item,
    Set<String> stagedKeys,
    Color fallbackTone,
  ) {
    final keyStr = '${tab.id}::${item.id}';
    return _DeckItemRow(
      tabId: tab.id,
      item: item,
      staged: stagedKeys.contains(keyStr),
      tabOverloaded: tab.isOverCapacity,
      confirmingDiscard: _confirmingDiscardKey == keyStr,
      fallbackTone: fallbackTone,
      onToggleStage: () {
        if (_confirmingDiscardKey != null) {
          setState(() => _confirmingDiscardKey = null);
        }
        widget.onToggleStageItem(tab.id, item.id);
      },
      onRequestDiscardConfirm: () =>
          setState(() => _confirmingDiscardKey = keyStr),
      onCancelDiscardConfirm: () {
        if (_confirmingDiscardKey == keyStr) {
          setState(() => _confirmingDiscardKey = null);
        }
      },
      onConfirmDiscard: () {
        setState(() => _confirmingDiscardKey = null);
        widget.onDiscardItem(tab.id, item.id);
      },
    );
  }
}

class _DeckTabChip extends StatefulWidget {
  const _DeckTabChip({
    required this.tab,
    required this.selected,
    required this.fallbackTone,
    required this.onTap,
  });

  final TextActionTab tab;
  final bool selected;
  final Color fallbackTone;
  final VoidCallback onTap;

  @override
  State<_DeckTabChip> createState() => _DeckTabChipState();
}

class _DeckTabChipState extends State<_DeckTabChip> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final tab = widget.tab;
    final tone = tab.tone.trim().isNotEmpty
        ? resolveNarrativeToneColor(c, tab.tone)
        : widget.fallbackTone;
    final isOver = tab.isOverCapacity;
    final activeColor = isOver ? c.error : tone;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: Key('text-studio-deck-tab-${tab.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: widget.selected ? activeColor : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              TextPixelIcon(
                iconKey: tab.effectiveIcon,
                size: 13,
                color: isOver
                    ? c.error
                    : (widget.selected
                          ? activeColor
                          : (_hover ? c.ink : c.muted)),
              ),
              Text(
                tab.title,
                style: UiText.sans(
                  12,
                  weight: widget.selected ? FontWeight.w600 : FontWeight.w500,
                  color: widget.selected
                      ? c.ink
                      : (_hover ? c.ink : c.muted),
                ),
              ),
              if (tab.capacity != null)
                Text(
                  '${tab.items.length}/${tab.capacity}',
                  style: UiText.mono(
                    10.5,
                    weight: isOver ? FontWeight.w700 : FontWeight.w400,
                    color: isOver ? c.error : c.faint,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabEdgeArrow extends StatelessWidget {
  const _TabEdgeArrow({
    required this.icon,
    required this.isLeft,
    required this.onTap,
  });

  final IconData icon;
  final bool isLeft;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: isLeft ? Alignment.centerLeft : Alignment.centerRight,
              end: isLeft ? Alignment.centerRight : Alignment.centerLeft,
              colors: [
                c.card,
                c.card.withValues(alpha: .92),
                c.card.withValues(alpha: 0),
              ],
            ),
          ),
          child: Icon(icon, size: 15, color: c.muted),
        ),
      ),
    );
  }
}

class _DeckItemRow extends StatefulWidget {
  const _DeckItemRow({
    required this.tabId,
    required this.item,
    required this.staged,
    required this.tabOverloaded,
    required this.confirmingDiscard,
    required this.fallbackTone,
    required this.onToggleStage,
    required this.onRequestDiscardConfirm,
    required this.onCancelDiscardConfirm,
    required this.onConfirmDiscard,
  });

  final String tabId;
  final TextActionItem item;
  final bool staged;
  final bool tabOverloaded;
  final bool confirmingDiscard;
  final Color fallbackTone;
  final VoidCallback onToggleStage;
  final VoidCallback onRequestDiscardConfirm;
  final VoidCallback onCancelDiscardConfirm;
  final VoidCallback onConfirmDiscard;

  @override
  State<_DeckItemRow> createState() => _DeckItemRowState();
}

class _DeckItemRowState extends State<_DeckItemRow> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final item = widget.item;
    final itemTone = item.tone.trim().isNotEmpty
        ? resolveNarrativeToneColor(c, item.tone)
        : widget.fallbackTone;

    // 仅在超载时常显红色丢弃图标；未超载（含刚好满格 4/4）仅悬停显示
    final showTrash =
        item.discardable &&
        (widget.tabOverloaded || _hover || widget.confirmingDiscard);

    return MouseRegion(
      cursor: item.enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) {
        setState(() => _hover = false);
        if (widget.confirmingDiscard) {
          widget.onCancelDiscardConfirm();
        }
      },
      child: GestureDetector(
        key: Key('text-studio-deck-item-${widget.tabId}-${item.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: item.enabled ? widget.onToggleStage : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: widget.staged
                ? itemTone.withValues(alpha: c.dark ? .13 : .09)
                : (_hover && item.enabled ? c.hover : Colors.transparent),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // 纯裸 16px 三阶微雾像素图标（无外方框胶囊）
              TextPixelIcon(
                iconKey: item.effectiveIcon,
                size: 16,
                color: item.enabled
                    ? itemTone
                    : c.faint.withValues(alpha: .65),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Flexible(
                          child: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.sans(
                              12.5,
                              weight: FontWeight.w600,
                              color: item.enabled ? c.ink : c.faint,
                            ),
                          ),
                        ),
                        if (item.meta.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Text(
                            item.meta,
                            style: UiText.mono(
                              11,
                              weight: FontWeight.w400,
                              color: item.enabled
                                  ? itemTone.withValues(alpha: .82)
                                  : c.faint.withValues(alpha: .72),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (item.hint.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        item.hint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          11,
                          color: item.enabled
                              ? c.muted
                              : c.faint.withValues(alpha: .75),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // 右侧极简状态 / 原地丢弃轻确认
              if (widget.confirmingDiscard)
                GestureDetector(
                  key: Key(
                    'text-studio-deck-confirm-discard-${widget.tabId}-${item.id}',
                  ),
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onConfirmDiscard,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: c.error.withValues(alpha: .16),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: c.error.withValues(alpha: .60)),
                    ),
                    child: Text(
                      l.textStudio_deckConfirmDiscard,
                      style: UiText.sans(
                        10.5,
                        weight: FontWeight.w600,
                        color: c.error,
                      ),
                    ),
                  ),
                )
              else
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    if (!item.enabled)
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 13.5,
                        color: c.faint,
                      )
                    else if (widget.staged)
                      Icon(
                        Icons.check_rounded,
                        size: 15,
                        color: itemTone,
                      ),
                    if (showTrash)
                      Tooltip(
                        message: l.textStudio_deckDiscardTip,
                        child: GestureDetector(
                          key: Key(
                            'text-studio-deck-discard-${widget.tabId}-${item.id}',
                          ),
                          behavior: HitTestBehavior.opaque,
                          onTap: widget.onRequestDiscardConfirm,
                          child: Padding(
                            padding: const EdgeInsets.all(3),
                            child: Icon(
                              Icons.delete_outline_rounded,
                              size: 14.5,
                              color: widget.tabOverloaded ? c.error : c.muted,
                            ),
                          ),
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

/// 输入栏顶部的本轮已挂载出牌胶囊 + 2A 延后丢弃可撤销 `↺` 胶囊条。
class TextComposerDeckStagedBar extends StatelessWidget {
  const TextComposerDeckStagedBar({
    super.key,
    required this.stagedActions,
    required this.pendingDiscards,
    required this.onUnstageItem,
    required this.onUndoDiscardItem,
  });

  final List<TextInvokedActionRef> stagedActions;
  final List<TextDiscardedActionRef> pendingDiscards;
  final void Function(String tabId, String itemId) onUnstageItem;
  final void Function(String tabId, String itemId) onUndoDiscardItem;

  @override
  Widget build(BuildContext context) {
    if (stagedActions.isEmpty && pendingDiscards.isEmpty) {
      return const SizedBox.shrink();
    }
    final c = context.ui;
    final l = context.l10n;

    return Container(
      key: const Key('text-studio-deck-staged-bar'),
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 2),
      child: Wrap(
        spacing: 6,
        runSpacing: 5,
        children: [
          for (final ref in stagedActions)
            _StagedActionPill(
              action: ref,
              onRemove: () => onUnstageItem(ref.tabId, ref.itemId),
            ),
          for (final d in pendingDiscards)
            _PendingDiscardUndoPill(
              discard: d,
              discardTag: l.textStudio_deckDiscardTag,
              undoTooltip: l.textStudio_deckUndoDiscardTip,
              c: c,
              onUndo: () => onUndoDiscardItem(d.tabId, d.item.id),
            ),
        ],
      ),
    );
  }
}

class _StagedActionPill extends StatelessWidget {
  const _StagedActionPill({
    required this.action,
    required this.onRemove,
  });

  final TextInvokedActionRef action;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final tone = resolveNarrativeToneColor(c, action.tone);
    final label = action.verb.trim().isNotEmpty
        ? '${action.verb.trim()} · ${action.name}'
        : action.name;
    return Container(
      key: Key('text-studio-staged-pill-${action.tabId}-${action.itemId}'),
      padding: const EdgeInsets.fromLTRB(8, 4, 6, 4),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: c.dark ? .14 : .10),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: tone.withValues(alpha: .38)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          TextPixelIcon(iconKey: action.effectiveIcon, size: 13, color: tone),
          Text(
            label,
            style: UiText.sans(11.5, weight: FontWeight.w500, color: c.ink),
          ),
          if (action.meta.isNotEmpty)
            Text(
              action.meta,
              style: UiText.mono(10.5, color: tone.withValues(alpha: .86)),
            ),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onRemove,
              child: Icon(Icons.close_rounded, size: 13, color: c.muted),
            ),
          ),
        ],
      ),
    );
  }
}

class _PendingDiscardUndoPill extends StatelessWidget {
  const _PendingDiscardUndoPill({
    required this.discard,
    required this.discardTag,
    required this.undoTooltip,
    required this.c,
    required this.onUndo,
  });

  final TextDiscardedActionRef discard;
  final String discardTag;
  final String undoTooltip;
  final UiColors c;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _DashedPillBorderPainter(
        color: c.muted.withValues(alpha: .50),
        radius: 7,
      ),
      child: Container(
        key: Key(
          'text-studio-discard-undo-pill-${discard.tabId}-${discard.item.id}',
        ),
        padding: const EdgeInsets.fromLTRB(8, 4, 6, 4),
        decoration: BoxDecoration(
          color: c.control.withValues(alpha: .55),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            Text(
              '$discardTag · ${discard.item.name}',
              style: UiText.sans(11.5, color: c.muted),
            ),
            Tooltip(
              message: undoTooltip,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  key: Key(
                    'text-studio-discard-undo-btn-${discard.tabId}-${discard.item.id}',
                  ),
                  behavior: HitTestBehavior.opaque,
                  onTap: onUndo,
                  child: Icon(Icons.undo_rounded, size: 13.5, color: c.ink),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedPillBorderPainter extends CustomPainter {
  const _DashedPillBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rr);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    const dashLen = 4.0;
    const gapLen = 3.0;
    for (final metric in path.computeMetrics()) {
      var dist = 0.0;
      while (dist < metric.length) {
        final end = math.min(dist + dashLen, metric.length);
        canvas.drawPath(metric.extractPath(dist, end), paint);
        dist += dashLen + gapLen;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedPillBorderPainter old) =>
      old.color != color || old.radius != radius;
}

/// 历史玩家消息块上方展示的已动用/已丢弃交互盒标签。
class TextBlockActionChips extends StatelessWidget {
  const TextBlockActionChips({
    super.key,
    required this.invokedActions,
    required this.discardedActions,
    this.alignEnd = true,
  });

  final List<TextInvokedActionRef> invokedActions;
  final List<TextDiscardedActionRef> discardedActions;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    if (invokedActions.isEmpty && discardedActions.isEmpty) {
      return const SizedBox.shrink();
    }
    final c = context.ui;
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Wrap(
        alignment: alignEnd ? WrapAlignment.end : WrapAlignment.start,
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final a in invokedActions)
            _HistoricalActionChip(action: a, c: c),
          for (final d in discardedActions)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
              decoration: BoxDecoration(
                color: c.control.withValues(alpha: .65),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: c.border.withValues(alpha: .80)),
              ),
              child: Text(
                '${l.textStudio_deckDiscardTag} · ${d.item.name}',
                style: UiText.sans(11, color: c.muted),
              ),
            ),
        ],
      ),
    );
  }
}

class _HistoricalActionChip extends StatelessWidget {
  const _HistoricalActionChip({required this.action, required this.c});

  final TextInvokedActionRef action;
  final UiColors c;

  @override
  Widget build(BuildContext context) {
    final tone = resolveNarrativeToneColor(c, action.tone);
    final label = action.verb.trim().isNotEmpty
        ? '${action.verb.trim()} · ${action.name}'
        : action.name;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: c.dark ? .13 : .09),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: tone.withValues(alpha: .35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          TextPixelIcon(iconKey: action.effectiveIcon, size: 12, color: tone),
          Text(
            label,
            style: UiText.sans(11, weight: FontWeight.w500, color: c.ink),
          ),
          if (action.meta.isNotEmpty)
            Text(
              action.meta,
              style: UiText.mono(10.5, color: tone.withValues(alpha: .85)),
            ),
        ],
      ),
    );
  }
}
