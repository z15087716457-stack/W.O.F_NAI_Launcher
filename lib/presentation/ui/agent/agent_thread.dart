import 'dart:async';
import 'dart:math' as math;
import 'package:nai_launcher/presentation/ui/kit/ui_scale.dart';
import 'package:nai_launcher/core/utils/primary_activator.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show BoxParentData, RenderFlex, RenderShiftedBox, PipelineOwner;
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../../../l10n/app_localizations.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_context_menu.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_preview_image.dart';
import '../kit/ui_text.dart';
import '../writing_studio/writing_workspace_map.dart';
import '../writing_studio/writing_tool_summary.dart';
import 'agent_activity.dart';
import 'agent_answered_questions.dart';
import 'agent_block_editing_controller.dart';
import 'agent_cards.dart';
import 'agent_contract.dart';
import 'agent_prompt_set_card.dart';
import 'agent_position_board.dart';
export 'agent_tag_window.dart' show agentDiffWindow;
import 'agent_glyphs.dart';
import 'agent_parts.dart';
import 'agent_scope.dart';
import 'agent_stream_reveal.dart';
import 'agent_thread_navigation.dart';

part 'agent_lookup_card.dart';
part 'agent_code_mode.dart';
part 'agent_work_summary.dart';
part 'agent_process_motion.dart';
part 'agent_process_groups.dart';

/// 每轮的用户消息靠右，回复与可展开的工具记录靠左。
/// 内容从上往下排；停在底部时跟随最新内容，往上翻就停止跟随，右下角出现
/// 向下箭头，点一下回到底部并恢复跟随。
class AgentThread extends StatefulWidget {
  const AgentThread({super.key, this.bottomInset = 0});
  final double bottomInset;

  /// 离底部多少像素以内算“在底部”。
  static const followSlack = 24.0;

  @override
  State<AgentThread> createState() => _AgentThreadState();
}

/// Correct the offset during viewport layout. A post-frame jump would paint
/// the new height once at the old offset, then move the message a frame later.
class _ThreadPhysics extends ScrollPhysics {
  const _ThreadPhysics(this.follow, {super.parent});
  final bool Function() follow;

  @override
  _ThreadPhysics applyTo(ScrollPhysics? ancestor) =>
      _ThreadPhysics(follow, parent: buildParent(ancestor));

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) {
    if (follow() && !isScrolling && newPosition.maxScrollExtent.isFinite) {
      return newPosition.maxScrollExtent;
    }
    return super.adjustPositionForNewDimensions(
      oldPosition: oldPosition,
      newPosition: newPosition,
      isScrolling: isScrolling,
      velocity: velocity,
    );
  }
}

class _AgentThreadState extends State<AgentThread> {
  final _scroll = ScrollController();
  bool _canTrackLayout() =>
      _follow && !_auto && !_holdingPosition && !_pauseOnGrowth;
  late final _physics = _ThreadPhysics(_canTrackLayout);
  final _center = GlobalKey();
  String? _centerTurn;
  var _follow = true;
  var _away = false;
  var _fresh = false;
  var _auto = false;
  var _jumpQueued = false;
  var _holdingPosition = false;
  var _pauseOnGrowth = false;
  var _visibleQueued = false;
  int? _revision;
  String? _chat;
  AgentThreadNavigation? _navigation;
  var _navigationEpoch = 0;
  final _turnViews = <String, (Object, bool, Widget)>{};

  void _reportVisible() {
    final nav = _navigation;
    if (_visibleQueued || nav == null || !nav.visible.isObserved) return;
    _visibleQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibleQueued = false;
      final current = _navigation;
      if (!mounted || current == null || !current.visible.isObserved) return;
      final viewport = context.findRenderObject() as RenderBox?;
      if (viewport == null || !viewport.hasSize) return;
      final full = UiScale.globalRectOf(viewport);
      final rect = Rect.fromLTRB(
        full.left,
        full.top,
        full.right,
        full.bottom - widget.bottomInset * UiScale.factorOf(context),
      );
      final visible = <String>{};
      for (final e in AgentScope.of(context).data.history) {
        final index = e.blockIndex;
        final anchor = index == null
            ? current.users[e.turnId]
            : current.blocks[(e.turnId, index)];
        final box = anchor?.currentContext?.findRenderObject() as RenderBox?;
        if (box != null &&
            box.attached &&
            box.hasSize &&
            rect.overlaps(UiScale.globalRectOf(box))) {
          visible.add(e.id);
        }
      }
      if (!setEquals(current.visible.value, visible)) {
        current.visible.value = visible;
      }
    });
  }

  Future<bool> _jumpHistory(AgentHistoryEntry entry) async {
    final epoch = ++_navigationEpoch;
    final d = AgentScope.of(context).data;
    final index = d.thread.indexWhere((t) => t.id == entry.turnId);
    final nav = _navigation;
    if (index < 0 || nav == null || !_scroll.hasClients) return false;
    _setFollowing(false);
    // Walk viewport-sized chunks through the lazy list until the target mounts.
    // Unlike estimated index offsets, this also handles very tall mixed cards.
    while (mounted &&
        epoch == _navigationEpoch &&
        nav.turns[entry.turnId]?.currentContext == null) {
      final built = [
        for (final (i, t) in d.thread.indexed)
          if (nav.turns[t.id]?.currentContext != null) i,
      ];
      final forward = built.isEmpty || index > built.last;
      final position = _scroll.position;
      final next =
          (_scroll.offset +
                  (forward ? 1 : -1) * position.viewportDimension * .85)
              .clamp(position.minScrollExtent, position.maxScrollExtent);
      if (next == _scroll.offset) return false;
      _auto = true;
      _scroll.jumpTo(next);
      _auto = false;
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted || epoch != _navigationEpoch) return false;
    final block = entry.blockIndex == null
        ? null
        : d.thread[index].reply?.blocks.elementAtOrNull(entry.blockIndex!);
    final Object target = block == null
        ? entry.turnId
        : (entry.turnId, entry.blockIndex!);
    final anchor = block == null
        ? nav.users[entry.turnId]
        : nav.blocks[(entry.turnId, entry.blockIndex!)];
    final targetContext = anchor?.currentContext;
    if (targetContext == null || !targetContext.mounted) return false;
    _auto = true;
    await Scrollable.ensureVisible(
      targetContext,
      alignment: .12,
      duration: const Duration(milliseconds: 180),
    );
    _auto = false;
    if (!mounted || epoch != _navigationEpoch) return false;
    nav.highlight.value = target;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && epoch == _navigationEpoch) nav.highlight.value = null;
    });
    _reportVisible();
    return true;
  }

  /// 打开 / 换聊天后的第一帧不做进场动画（已有内容直接显示），之后新内容才动。
  var _armed = false;

  void _arm() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_armed) setState(() => _armed = true);
    });
  }

  bool get _atBottom =>
      !_scroll.hasClients ||
      _scroll.position.maxScrollExtent - _scroll.offset <=
          AgentThread.followSlack;

  void _setFollowing(bool following) {
    if (following == _follow) return;
    final scope = AgentScope.of(context);
    if (following && scope.data.detachedHistory) return;
    _pauseOnGrowth = false;
    _follow = following;
    if (!following) {
      scope.actions.onHistoryFollowChanged?.call(false);
      return;
    }
    _reportFollowingLatest(scope.data.chat.id);
  }

  void _reportFollowingLatest(String chat) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _follow && _chat == chat) {
        AgentScope.of(context).actions.onHistoryFollowChanged?.call(true);
      }
    });
  }

  void _syncAway() {
    final away = !_follow;
    if (away != _away || (!away && _fresh)) {
      setState(() {
        _away = away;
        if (!away) _fresh = false;
      });
    }
  }

  // A manual disclosure changes scroll metrics just like streamed text does.
  // Let layout finish at the current offset before deciding whether to follow.
  void _holdForDisclosure({required bool opening}) {
    if (_holdingPosition || _auto || !_scroll.hasClients) return;
    // An open detail may fit now and only overflow when the final answer
    // arrives. Keep it in view without showing a jump button prematurely.
    _pauseOnGrowth =
        opening &&
        _follow &&
        AgentScope.of(context).data.thread.lastOrNull?.reply?.live == true;
    _holdingPosition = true;
    final chat = _chat;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _holdingPosition = false;
      if (!mounted || _chat != chat || !_scroll.hasClients || _auto) return;
      _setFollowing(_scroll.position.extentAfter <= .5);
      _syncAway();
    });
  }

  void _queueJump() {
    if (_jumpQueued || _holdingPosition) return;
    _jumpQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _jumpQueued = false;
      if (!mounted || !_follow || !_scroll.hasClients || _holdingPosition) {
        return;
      }
      final max = _scroll.position.maxScrollExtent;
      if (_pauseOnGrowth && max - _scroll.offset > .5) {
        _setFollowing(false);
        _syncAway();
        return;
      }
      if (_scroll.offset != max) {
        _auto = true;
        _scroll.jumpTo(max);
        _auto = false;
      }
      _syncAway();
    });
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    // 用户自己滚（拖动、滚轮、拖滚动条）才改跟随状态；程序跳底不算。
    if (!_auto) {
      if (n is ScrollUpdateNotification) {
        _setFollowing((n.scrollDelta ?? 0) > 0 && _atBottom);
      }
      if (n is ScrollUpdateNotification && (n.scrollDelta ?? 0) < 0 ||
          n is OverscrollNotification && n.overscroll < 0) {
        _loadAtHistoryEdge();
      } else if (n is OverscrollNotification && n.overscroll > 0 && _atBottom) {
        _setFollowing(true);
      }
    }
    _syncAway();
    _reportVisible();
    return false;
  }

  void _loadAtHistoryEdge() {
    if (_auto || !_scroll.hasClients || _scroll.position.extentBefore > 0) {
      return;
    }
    _loadEarlierHistory();
  }

  void _loadEarlierHistory() {
    final s = AgentScope.of(context);
    final load = s.actions.onLoadEarlierHistory;
    if (s.data.hasEarlierHistory &&
        !s.data.loadingEarlierHistory &&
        load != null) {
      _setFollowing(false);
      s.run(load);
    }
  }

  bool _onMetrics(ScrollMetricsNotification n) {
    if (n.depth != 0) return false;
    _reportVisible();
    // Regular streaming is pinned in layout. Only an initial estimate or
    // a pending disclosure should still leave room below the viewport.
    if (_follow && !_auto && n.metrics.extentAfter > .5) {
      _queueJump();
    } else {
      _syncAway();
    }
    return false;
  }

  Future<void> _jumpToLatest() async {
    _pauseOnGrowth = false;
    if (_follow || !_scroll.hasClients) return;
    final scope = AgentScope.of(context);
    setState(() {
      _follow = true;
      _away = false;
      _fresh = false;
    });
    final detached = scope.data.detachedHistory;
    _auto = true;
    try {
      if (detached) {
        scope.actions.onHistoryFollowChanged?.call(true);
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted || !_scroll.hasClients) return;
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      } else {
        await _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    } finally {
      _auto = false;
    }
    if (!mounted || !_follow || _chat != scope.data.chat.id) return;
    if (!detached) {
      AgentScope.of(context).actions.onHistoryFollowChanged?.call(true);
    }
    // 动画期间可能又来了内容。
    _queueJump();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final d = AgentScope.of(context).data;
    _navigation = AgentNavigationScope.of(context);
    _navigation?.jump = _jumpHistory;
    _navigation?.latest = _jumpToLatest;
    _navigation?.visible.onObserved = _reportVisible;
    _reportVisible();
    final r = d.revision;
    if (_chat != null && d.chat.id != _chat) {
      _navigationEpoch++;
      // 换了聊天：从最新处开始看。
      _follow = true;
      _pauseOnGrowth = false;
      _fresh = false;
      _armed = false;
      _centerTurn = null;
      _queueJump();
    }
    if (!_armed) _arm();
    if (_chat != d.chat.id && !d.detachedHistory) {
      _reportFollowingLatest(d.chat.id);
    }
    _chat = d.chat.id;
    if (d.detachedHistory && !_auto) {
      _setFollowing(false);
      _away = true;
    }
    final start = _centerTurn;
    if (start == null || !d.thread.any((turn) => turn.id == start)) {
      _centerTurn = d.thread.firstOrNull?.id;
    }
    if (_revision != null && r != _revision && !_follow) _fresh = true;
    _revision = r;
  }

  @override
  void dispose() {
    _navigationEpoch++;
    _navigation?.jump = null;
    _navigation?.latest = null;
    _navigation?.visible.onObserved = null;
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AgentScope.of(context);
    final d = s.data;
    final c = context.ui;
    final indexes = {for (final (i, turn) in d.thread.indexed) turn.id: i};
    final split = indexes[_centerTurn] ?? 0;
    _turnViews.removeWhere((id, _) => !indexes.containsKey(id));
    Widget turnView(AgentTurn turn, bool last) {
      final key = turn.renderKey == null
          ? null
          : (turn.renderKey, d.concealReplies);
      final cached = _turnViews[turn.id];
      if (key != null &&
          cached != null &&
          cached.$1 == key &&
          cached.$2 == last) {
        return cached.$3;
      }
      final view = _Turn(
        concealed: d.concealReplies,
        key: ValueKey('turn-${turn.id}'),
        turn: turn,
        last: last,
      );
      if (key != null) _turnViews[turn.id] = (key, last, view);
      return view;
    }

    final tail = d.detachedHistory
        ? const <Widget>[]
        : <Widget>[
            for (final p in d.composer.pending)
              AgentAppear(
                key: ValueKey('pending-${p.id}'),
                id: '${d.chat.id}/pending/${p.id}',
                child: AgentPendingCard(pending: p),
              ),
            if (d.error != null)
              AgentAppear(
                key: const ValueKey('error'),
                id: '${d.chat.id}/error/${d.thread.lastOrNull?.id}/${d.error}',
                child: _ErrorLine(
                  d.error!,
                  onRetry:
                      d.status == AgentRunStatus.idle && d.thread.isNotEmpty
                      ? () => s.run(
                          s.actions.onRetryError ?? s.actions.onRegenerate,
                        )
                      : null,
                ),
              ),
          ];
    Widget turnAt(int index) {
      final turn = d.thread[index];
      final view = turnView(turn, index == d.thread.length - 1);
      final nav = _navigation;
      return Padding(
        key: ValueKey(turn.id),
        padding: EdgeInsets.only(top: index == split || index == 0 ? 0 : 32),
        child: nav == null
            ? view
            : KeyedSubtree(
                key: nav.turns.putIfAbsent(turn.id, GlobalKey.new),
                child: view,
              ),
      );
    }

    return Stack(
      children: [
        Positioned.fill(
          child: Listener(
            onPointerSignal: (event) {
              if (event is PointerScrollEvent &&
                  event.scrollDelta.dy < 0 &&
                  _scroll.hasClients &&
                  _scroll.position.extentBefore == 0) {
                _loadAtHistoryEdge();
              }
            },
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: _onMetrics,
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: SelectionArea(
                  child: AgentAppearScope(
                    armed: _armed,
                    following: _follow,
                    child: CustomScrollView(
                      key: const Key('agent-thread'),
                      controller: _scroll,
                      physics: _physics,
                      center: _center,
                      slivers: [
                        if (d.hasEarlierHistory)
                          SliverToBoxAdapter(
                            child: Center(
                              child: AgentEarlierHistoryButton(
                                loading: d.loadingEarlierHistory,
                                onPressed:
                                    s.actions.onLoadEarlierHistory == null
                                    ? null
                                    : _loadEarlierHistory,
                              ),
                            ),
                          ),
                        // Grow backwards before the original first turn. Its
                        // coordinate stays fixed when an older page is inserted.
                        if (split > 0)
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(17, 0, 17, 10),
                            sliver: SliverList(
                              delegate: SliverChildBuilderDelegate(
                                (_, i) => turnAt(split - 1 - i),
                                childCount: split,
                                findChildIndexCallback: (key) {
                                  final i = indexes[(key as ValueKey).value];
                                  return i != null && i < split
                                      ? split - 1 - i
                                      : null;
                                },
                              ),
                            ),
                          ),
                        SliverPadding(
                          key: _center,
                          padding: EdgeInsets.fromLTRB(
                            17,
                            22,
                            17,
                            12 + widget.bottomInset,
                          ),
                          sliver: SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (_, i) {
                                final index = split + i;
                                if (index < d.thread.length) {
                                  return turnAt(index);
                                }
                                return Padding(
                                  padding: EdgeInsets.only(
                                    top: i == 0 ? 0 : 14,
                                  ),
                                  child: tail[index - d.thread.length],
                                );
                              },
                              childCount: d.thread.length - split + tail.length,
                              findChildIndexCallback: (key) {
                                final i = indexes[(key as ValueKey).value];
                                return i != null && i >= split
                                    ? i - split
                                    : null;
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_away)
          Positioned(
            bottom: 12 + widget.bottomInset,
            left: 0,
            right: 0,
            child: Center(
              child: Tooltip(
                message: context.l10n.ag_newContent,
                waitDuration: const Duration(milliseconds: 400),
                child: Material(
                  key: const Key('agent-jump-latest'),
                  color: _fresh ? c.accent : c.bg,
                  shape: CircleBorder(
                    side: BorderSide(color: _fresh ? c.accent : c.border),
                  ),
                  elevation: 2,
                  shadowColor: Colors.black26,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _jumpToLatest,
                    child: SizedBox(
                      width: 32,
                      height: 32,
                      child: Center(
                        child: AgentIcon(
                          AgentGlyphs.chevron,
                          size: 16,
                          color: _fresh ? c.bg : c.ink,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

void _preserveReadingPosition(BuildContext context, {required bool opening}) {
  context.findAncestorStateOfType<_AgentThreadState>()?._holdForDisclosure(
    opening: opening,
  );
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine(this.text, {this.onRetry});
  final String text;

  /// 非 null 时右侧给「重试」（重新回答最后一轮）。
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      key: const Key('agent-error'),
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
      decoration: BoxDecoration(
        color: c.error.withValues(alpha: .07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.error.withValues(alpha: .25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: AgentIcon(AgentGlyphs.alert, size: 14, color: c.error),
          ),
          Expanded(
            child: Text(
              text,
              style: UiText.sans(12.5, color: c.ink, height: 1.55),
            ),
          ),
          if (onRetry != null)
            AgentButton(
              key: const Key('agent-error-retry'),
              label: context.l10n.ag_retry,
              glyph: AgentGlyphs.refresh,
              style: AgentButtonStyle.ghost,
              height: 24,
              onPressed: onRetry,
            ),
        ],
      ),
    );
  }
}

Widget _userAnchor(BuildContext context, AgentTurn turn) {
  final nav = AgentNavigationScope.of(context);
  final child = _UserLine(message: turn.user);
  return nav == null
      ? child
      : AgentNavigationAnchor(
          navigation: nav,
          target: turn.id,
          anchor: nav.users.putIfAbsent(turn.id, GlobalKey.new),
          child: child,
        );
}

// Reserve the hover controls inside the reply gap so they never move the text.
const _replyGap = 36.0;
const _userActionsHeight = 26.0;

class _Turn extends StatelessWidget {
  const _Turn({
    super.key,
    required this.turn,
    required this.last,
    required this.concealed,
  });
  final bool concealed;
  final AgentTurn turn;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final reply = turn.reply;
    final liveLine = reply?.live == true
        ? _LiveLine.forStatus(AgentScope.controlsOf(context).data, context.l10n)
        : null;
    final card = reply != null && (reply.blocks.isNotEmpty || liveLine != null)
        ? _TaskCard(
            turnId: turn.id,
            reply: reply,
            last: last,
            since: turn.user.at,
            liveLine: liveLine,
          )
        : null;
    return AgentTurnNavigationScope(
      turnId: turn.id,
      blocks: reply?.blocks ?? const [],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: _replyGap - _userActionsHeight,
        children: [
          if (turn.user.entryId != null ||
              turn.user.text.isNotEmpty ||
              turn.user.images.isNotEmpty)
            AgentAppear(
              id: '${turn.id}/user',
              enabled: last,
              child: _userAnchor(context, turn),
            ),
          if (card != null)
            AgentAppear(
              id: '${turn.id}/card',
              enabled: last,
              child: concealed
                  ? _ConcealedReply(live: card.reply.live, child: card)
                  : card,
            ),
        ],
      ),
    );
  }
}

class _ConcealedReply extends StatefulWidget {
  const _ConcealedReply({required this.live, required this.child});
  final bool live;
  final Widget child;
  @override
  State<_ConcealedReply> createState() => _ConcealedReplyState();
}

class _ConcealedReplyState extends State<_ConcealedReply> {
  bool opened = false;
  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Row(
          spacing: 8,
          children: [
            UiGlyph(
              opened ? UiGlyphs.eye : UiGlyphs.eyeOff,
              color: context.ui.muted,
            ),
            Expanded(
              child: Text(
                widget.live ? l.ag_psGenerating : l.gwMaySpoil,
                style: UiText.sans(12, color: context.ui.muted),
              ),
            ),
            UiBtn(
              tone: UiBtnTone.normal,
              size: UiBtnSize.small,
              onTap: () => setState(() => opened = !opened),
              children: [Text(opened ? l.gwConceal : l.gwReveal)],
            ),
          ],
        ),
        if (opened) widget.child,
      ],
    );
  }
}

/// 用户消息靠右，附件在上，悬停操作放进下方的留白。
/// 编辑在原地进行（双击文字也能进）：改文字、去掉图，「发送」后从这句重新开始，
/// 它之后的对话被新回答替换；「取消」/ Esc 什么都不动。
class _UserLine extends StatefulWidget {
  const _UserLine({required this.message});
  final AgentUserMessage message;

  @override
  State<_UserLine> createState() => _UserLineState();
}

class _UserLineState extends State<_UserLine> {
  var _hover = false;
  var _editing = false;
  var _sending = false;
  AgentBlockEditingController? _text;
  final _focus = FocusNode();
  var _keep = <String>[];

  @override
  void dispose() {
    _text?.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _UserLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message.images.length != widget.message.images.length) {
      _expandedPhotos = false;
    }
  }

  bool _canEdit(AgentScope s) =>
      widget.message.entryId != null && s.data.status == AgentRunStatus.idle;

  String _editPrefix = '';
  void _startEdit() {
    final m = widget.message;
    final original = m.blockPrompt ?? m.text;
    final visible = _prompt(AgentScope.controlsOf(context), original).text;
    _editPrefix = original.substring(0, original.length - visible.length);
    _text?.dispose();
    _text = AgentBlockEditingController(visible);
    _keep = [for (final i in m.images) i.id];
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      _text!.selection = TextSelection.collapsed(offset: _text!.text.length);
    });
  }

  void _cancel() => setState(() => _editing = false);

  bool get _canSend =>
      !_sending && (_text!.text.trim().isNotEmpty || _keep.isNotEmpty);

  Future<void> _send(AgentScope s) async {
    if (!_canSend) return;
    setState(() => _sending = true);
    var ok = false;
    await s.run(() async {
      ok = await s.actions.onResendFrom(
        widget.message.entryId!,
        _editPrefix + _text!.toPrompt(trim: true),
        List.of(_keep),
      );
      return ok;
    });
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (ok) _editing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AgentScope.controlsOf(context);
    final m = widget.message;
    final c = context.ui;
    final l = context.l10n;
    final editable = _canEdit(s);
    // 运行起来了（别处发了消息）就退出编辑，免得在跑的时候改历史。
    if (_editing && !editable && !_sending) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _editing) setState(() => _editing = false);
      });
    }
    final studio = s.data.workspace.id.startsWith('writing_archivist_');
    final prompt = _prompt(s, m.text);
    final request = studio ? prompt.text : '';
    final delegated =
        request.startsWith('【主笔委托】') || request.startsWith('【并发只读体检');
    final external = s.data.chat.externalClient;
    final incoming = delegated || external != null;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: LayoutBuilder(
        key: Key('agent-user-${m.entryId ?? m.at.millisecondsSinceEpoch}'),
        builder: (context, box) {
          if (_editing) return _editor(s);
          final limit = box.maxWidth * (box.maxWidth < 320 ? .88 : .82);
          final color = Color.alphaBlend(
            c.ink.withValues(alpha: c.dark ? .077 : .055),
            c.page,
          );
          return Stack(
            alignment: incoming ? Alignment.topLeft : Alignment.topRight,
            clipBehavior: Clip.none,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: _userActionsHeight),
                child: Column(
                  crossAxisAlignment: incoming
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.end,
                  children: [
                    if (incoming)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: AgentEyebrow(
                          delegated
                              ? l.wsAuthor
                              : '${l.ag_externalRequest} · $external',
                          color: c.muted,
                        ),
                      ),
                    if (prompt.tree case final String tree)
                      WritingWorkspaceMap(key: ValueKey(tree), tree: tree),
                    if (m.images.isNotEmpty)
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: limit),
                        child: _images(c),
                      ),
                    if (prompt.text.isNotEmpty)
                      Align(
                        alignment: incoming
                            ? Alignment.centerLeft
                            : Alignment.centerRight,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: limit),
                          child: GestureDetector(
                            onDoubleTap: editable ? _startEdit : null,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: BorderRadius.circular(15),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                child: Text(
                                  prompt.text,
                                  textAlign: TextAlign.start,
                                  style: UiText.sans(
                                    13.5,
                                    color: c.ink,
                                    height: 1.65,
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
              if (_hover)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Row(
                    spacing: 2,
                    children: [
                      Text(
                        agentClock(m.at),
                        style: UiText.mono(11, color: c.faint),
                      ),
                      AgentIconButton(
                        small: true,
                        glyph: AgentGlyphs.copy,
                        tooltip: l.ag_copy,
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: prompt.text),
                          );
                          if (mounted) s.toast(l.ag_copied);
                        },
                      ),
                      if (editable)
                        AgentIconButton(
                          key: Key('agent-edit-${m.entryId}'),
                          small: true,
                          glyph: AgentGlyphs.pen,
                          tooltip: l.ag_edit,
                          onPressed: _startEdit,
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  ({String text, String? tree}) _prompt(AgentScope s, String text) =>
      s.data.workspace.id.startsWith('writing_archivist_')
      ? splitWritingPrompt(text)
      : (text: text, tree: null);

  bool _expandedPhotos = false;

  void _togglePhotos() {
    _preserveReadingPosition(context, opening: !_expandedPhotos);
    setState(() => _expandedPhotos = !_expandedPhotos);
  }

  Widget _images(UiColors c) {
    final group = widget.message.images;
    if (group.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(
        bottom: widget.message.text.trim().isEmpty ? 0 : 9,
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          const gap = 6.0;
          final capacity = ((width + gap) / 75).floor().clamp(3, 6);
          final columns = group.length.clamp(1, capacity);
          final canExpand = group.length > capacity;
          final expanded = canExpand && _expandedPhotos;
          final all = expanded || !canExpand;
          final shown = all ? group.length : columns - 1;
          final maxWidth = group.length == 1 ? 136.0 : 76.0;
          final cell = ((width - gap * (columns - 1)) / columns)
              .clamp(0.0, maxWidth)
              .toDouble();
          final height = group.length == 1 ? cell * 9 / 16 : cell;
          Widget thumb(int i) => AgentThumb(
            key: ValueKey(group[i].id),
            image: group[i],
            group: group,
            width: cell,
            height: height,
            tooltip: '${i + 1} / ${group.length}',
          );
          Widget toggle() => Tooltip(
            message: context.l10n.ag_readImages(group.length),
            child: Semantics(
              button: true,
              label: context.l10n.ag_readImages(group.length),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: _togglePhotos,
                  child: SizedBox(
                    width: cell,
                    height: height,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        IgnorePointer(
                          child: ExcludeSemantics(child: thumb(shown)),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: .55),
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        Center(
                          child: Text(
                            '+${group.length - shown}',
                            style: UiText.mono(
                              16,
                              weight: FontWeight.w600,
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
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Wrap(
                spacing: gap,
                runSpacing: gap,
                alignment: WrapAlignment.end,
                children: [
                  for (int i = 0; i < shown; i++) thumb(i),
                  if (!all) toggle(),
                ],
              ),
              if (expanded)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: AgentButton(
                    label: context.l10n.ag_collapseImages(group.length),
                    height: 26,
                    style: AgentButtonStyle.ghost,
                    trailing: RotatedBox(
                      quarterTurns: 2,
                      child: AgentIcon(
                        AgentGlyphs.chevron,
                        size: 12,
                        color: c.muted,
                      ),
                    ),
                    onPressed: _togglePhotos,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _editor(AgentScope s) {
    final m = widget.message;
    final c = context.ui;
    final l = context.l10n;
    final kept = [
      for (final i in m.images)
        if (_keep.contains(i.id)) i,
    ];
    return Padding(
      padding: const EdgeInsets.only(right: 6, bottom: 2),
      child: Container(
        key: Key('agent-edit-box-${m.entryId}'),
        padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: c.strong),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): _cancel,
                const PrimaryActivator(LogicalKeyboardKey.enter): () =>
                    _send(s),
              },
              child: TextField(
                key: Key('agent-edit-text-${m.entryId}'),
                controller: _text,
                focusNode: _focus,
                minLines: 1,
                maxLines: 10,
                onChanged: (_) => setState(() {}),
                style: UiText.sans(13.5, color: c.ink, height: 1.6),
                decoration: agentBareInput(),
              ),
            ),
            if (kept.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final img in kept)
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        AgentThumb(image: img, width: 56, height: 56),
                        Positioned(
                          right: -5,
                          top: -5,
                          child: Tooltip(
                            message: l.ag_editRemoveImage,
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: GestureDetector(
                                key: Key('agent-edit-remove-${img.id}'),
                                onTap: () =>
                                    setState(() => _keep.remove(img.id)),
                                child: Container(
                                  width: 18,
                                  height: 18,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: c.ink,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: c.card, width: 2),
                                  ),
                                  child: AgentIcon(
                                    AgentGlyphs.close,
                                    size: 9,
                                    color: c.card,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            Row(
              spacing: 6,
              children: [
                Expanded(
                  child: AgentOverflowText(
                    l.ag_editHint,
                    style: UiText.sans(11.5, color: c.faint, height: 1.3),
                  ),
                ),
                AgentButton(
                  key: Key('agent-edit-cancel-${m.entryId}'),
                  label: l.ag_cancel,
                  style: AgentButtonStyle.ghost,
                  height: 26,
                  onPressed: _sending ? null : _cancel,
                ),
                Tooltip(
                  message: 'Ctrl + Enter',
                  waitDuration: const Duration(milliseconds: 600),
                  child: AgentButton(
                    key: Key('agent-edit-send-${m.entryId}'),
                    label: l.ag_editResend,
                    glyph: AgentGlyphs.send,
                    style: AgentButtonStyle.primary,
                    height: 26,
                    onPressed: _canSend ? () => _send(s) : null,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 每段过程保留独立的步骤和统计。整轮正常完成后，连续的中间回复和过程
/// 收到用时入口下，最终回复、可操作的结果和异常信息留在外面。
class _TaskCard extends StatefulWidget {
  const _TaskCard({
    required this.turnId,
    required this.reply,
    required this.last,
    this.since,
    this.copyBlocks,
    this.liveLine,
  });
  final _LiveLine? liveLine;
  final String turnId;
  final AgentReply reply;
  final bool last;

  /// 这一轮开始的时间，供没有摘要时的页脚显示。
  final DateTime? since;
  // 分开显示的回复仍由末尾按钮复制整轮正文，仅在点击时组装文本。
  final List<AgentBlock>? copyBlocks;

  @override
  State<_TaskCard> createState() => _TaskCardState();
}

class _TaskCardState extends State<_TaskCard> {
  // A reader may be anywhere in the final answer. Inserting the elapsed
  // header or moving inline lookups above them shifts text at a fixed offset.
  // Only defer the layout of a turn that actually finished in this view.
  bool _deferCompletion = false;

  @override
  void didUpdateWidget(_TaskCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.turnId != oldWidget.turnId || widget.reply.live) {
      _deferCompletion = false;
    } else if (oldWidget.reply.live) {
      _deferCompletion = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final _TaskCard(:turnId, :reply, :last, :since, :copyBlocks) = widget;
    if (_deferCompletion && AgentAppearScope.followsLatest(context)) {
      _deferCompletion = false;
    }
    final s = AgentScope.controlsOf(context);
    final l = context.l10n;
    final c = context.ui;
    // Standalone blocks keep their place without inheriting the task shell.
    final hasCompaction = reply.blocks.any((b) => b is AgentCompactionBlock);
    if (hasCompaction ||
        reply.blocks.any(
          (block) =>
              block is AgentPromptSetBlock ||
              block is AgentAnsweredQuestionsBlock,
        )) {
      final groups = <Widget>[];
      var ordinary = <AgentBlock>[];
      final compactionTail =
          !reply.live && reply.blocks.lastOrNull is AgentCompactionBlock
          ? reply.blocks.lastIndexWhere((b) => b is! AgentCompactionBlock) + 1
          : null;
      void flush({bool tail = false}) {
        if (ordinary.isEmpty && !tail) return;
        if (ordinary.isEmpty &&
            reply.summary == null &&
            !reply.canRegenerate &&
            !(tail && widget.liveLine != null)) {
          return;
        }
        groups.add(
          _TaskCard(
            turnId: '$turnId/part-${groups.length}',
            last: last && tail,
            since: since,
            liveLine: tail ? widget.liveLine : null,
            copyBlocks: copyBlocks ?? (hasCompaction ? reply.blocks : null),
            reply: AgentReply(
              blocks: List.of(ordinary),
              live: reply.live && tail,
              summary: tail ? reply.summary : null,
              canRegenerate: tail && reply.canRegenerate,
            ),
          ),
        );
        ordinary = [];
      }

      for (final (i, block) in reply.blocks.indexed) {
        if (block is AgentPromptSetBlock) {
          flush();
          groups.add(
            agentBlockAnchor(context, block, _promptSetView(context, block)),
          );
        } else if (block is AgentAnsweredQuestionsBlock) {
          flush();
          groups.add(
            agentBlockAnchor(
              context,
              block,
              AgentAnsweredQuestionsView(block: block),
            ),
          );
        } else if (block is AgentCompactionBlock) {
          flush(tail: i == compactionTail);
          groups.add(
            agentBlockAnchor(
              context,
              block,
              AgentCompactionView(key: ValueKey('compaction-$i'), block: block),
            ),
          );
        } else {
          ordinary.add(block);
        }
      }
      if (compactionTail == null) flush(tail: true);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: groups,
      );
    }
    final completed = !reply.live && !_deferCompletion;
    final segs = _segments(reply.blocks, completed: completed);
    final tail = segs.lastOrNull;
    // Pi can finish one tool batch before the next thinking or script chunk.
    // Only the trailing timeline bridges this gap, never a past reply.
    final awaitingModel =
        reply.live &&
        s.data.status == AgentRunStatus.working &&
        s.data.retryProgress == null &&
        tail is _CodeSeg &&
        tail.canContinue;
    final summary = reply.live ? null : reply.summary;
    final elapsed = completed ? summary?.took : null;
    final end =
        elapsed != null &&
            elapsed > Duration.zero &&
            !(last && s.data.error != null)
        ? _completedPrefix(segs)
        : null;
    final sections = <(String, Widget)>[];
    int? lastText;
    for (final (i, seg) in segs.indexed) {
      switch (seg) {
        case _CodeSeg():
          sections.add((
            'code-${seg.id}',
            _CodeTimeline(
              key: ValueKey(seg.id),
              segment: seg,
              awaitingModel: awaitingModel && seg == tail,
              elapsed: end == 0 ? elapsed : null,
            ),
          ));
        case _ProcSeg(:final items):
          final tail = i == segs.length - 1;
          final work = _WorkSummary(_processSteps(items));
          sections.add((
            'seg-$i-proc',
            _Process(
              key: ValueKey('proc-$i'),
              index: i,
              scope: turnId,
              items: items,
              live: reply.live,
              foldable:
                  (end == 0 ||
                      (items.length > 2 && work.kind != null) ||
                      work.files.isNotEmpty ||
                      work.commands > 0) &&
                  items.every(_settled) &&
                  (!tail || !reply.live),
              elapsed: end == 0 ? elapsed : null,
            ),
          ));
        case _OutSeg(:final item):
          if (item is AgentTextBlock) lastText = i;
          sections.add((
            'seg-$i-${switch (item) {
              AgentTextBlock() => 'text',
              _ReadGroup() => 'read',
              _LookupGroup() => 'lookup-${item.first.id}',
              AgentImagesBlock() => 'images',
              _ => 'card',
            }}',
            agentBlockAnchor(
              context,
              item is AgentBlock ? item : null,
              switch (item) {
                _LookupGroup() => _LookupCard(
                  key: ValueKey('lookup-${item.first.id}'),
                  group: item,
                ),
                _ReadGroup() => _ReadGroupView(
                  key: ValueKey('read-$i'),
                  group: item,
                  preview:
                      item.mergeable &&
                      (end != null && i <= end || !completed && seg != tail),
                ),
                AgentTextBlock(:final markdown) => AgentMarkdown(markdown),
                AgentPromptSetBlock() => _promptSetView(context, item),
                AgentAnsweredQuestionsBlock() => AgentAnsweredQuestionsView(
                  block: item,
                ),
                AgentDiffBlock(:final diff) => AgentDiffView(diff: diff),
                AgentPositionBlock() => AgentPositionView(block: item),
                AgentParamBlock() => AgentParamView(block: item),
                AgentSettingsBlock() => AgentSettingsView(block: item),
                AgentGalleryBlock() => AgentGalleryView(block: item),
                AgentChangeSummaryBlock() => AgentChangeSummaryView(
                  block: item,
                ),
                AgentImagesBlock() => AgentOutputs(block: item),
                _ => const SizedBox.shrink(),
              },
            ),
          ));
      }
    }
    if (widget.liveLine case final line?) {
      // The active timeline already shows approval state. Retry actions must
      // remain accessible even while a tool or thought is still visible.
      if (line.retryProgress != null ||
          !segs.whereType<_CodeSeg>().any((seg) => seg.active)) {
        sections.add(('live', line));
      }
    }
    final canCopy =
        !reply.live &&
        (copyBlocks ?? reply.blocks).whereType<AgentTextBlock>().isNotEmpty;
    final bar =
        (reply.canRegenerate && last) ||
        summary != null ||
        (copyBlocks == null && canCopy);
    final reserveBar =
        !bar && reply.live && tail is _OutSeg && tail.item is AgentTextBlock;
    return AgentCard.flat(
      child: _TurnBody(
        key: ValueKey(turnId),
        summary: summary,
        live: reply.live || _deferCompletion,
        afterText: lastText == null
            ? null
            : sections.length - 1 - lastText + (bar || reserveBar ? 1 : 0),
        // A lone timeline renders the elapsed header itself. A result
        // preview, like a run of interleaved replies, needs a turn header.
        end: end == 0 && segs.first is! _OutSeg ? null : end,
        children: [
          for (final (i, (key, w)) in sections.indexed)
            AgentAppear(
              key: ValueKey(key),
              id: '$turnId/$key',
              // 只有最后一轮会长出新内容；卡片刚出现时整张一起进场，第一节不再单独动。
              enabled: last && i > 0,
              grow: false,
              child: Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
                child: w,
              ),
            ),
          // The toolbar occupies the same space before and after completion.
          if (reserveBar) const SizedBox(height: 7 + 24),
          if (bar)
            AgentAppear(
              id: '$turnId/bar',
              enabled: last,
              // Reserve the footer immediately when a status line leaves.
              grow: false,
              child: Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Row(
                  children: [
                    if (canCopy)
                      AgentIconButton(
                        small: true,
                        glyph: AgentGlyphs.copy,
                        tooltip: l.ag_copy,
                        onPressed: () async {
                          final text = (copyBlocks ?? reply.blocks)
                              .whereType<AgentTextBlock>()
                              .map((b) => b.markdown)
                              .join('\n\n');
                          await Clipboard.setData(ClipboardData(text: text));
                          if (context.mounted) s.toast(l.ag_copied);
                        },
                      ),
                    if (reply.canRegenerate && last)
                      AgentIconButton(
                        key: const Key('agent-regenerate'),
                        small: true,
                        glyph: AgentGlyphs.refresh,
                        tooltip: l.ag_regenerate,
                        onPressed: () => s.run(s.actions.onRegenerate),
                      ),
                    const SizedBox(width: 8),
                    if (summary != null)
                      Expanded(
                        child: _TurnSummary(
                          key: Key('agent-turn-summary-$turnId'),
                          elapsedInHeader: end != null,
                          summary: summary,
                        ),
                      )
                    else if (since != null)
                      Text(
                        agentClock(since),
                        style: UiText.mono(11, color: c.faint),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Widget _promptSetView(BuildContext context, AgentPromptSetBlock block) =>
    AgentPromptSetCard(
      key: ValueKey('prompt-set-${block.setId}'),
      data: block.data,
      onAction: (index, action) async {
        final scope = AgentScope.controlsOf(context),
            callback = AgentScope.controlsOf(context).actions.onPromptSetAction;
        if (callback != null) {
          await scope.run(
            () => callback(
              block.setId,
              index,
              action,
              block.data?.items[index].cardId,
              block.data,
            ),
          );
        }
      },
      onEdit: (text) => AgentScope.controlsOf(context).insert(text),
      onImage: (image, group) =>
          AgentScope.controlsOf(context).zoom(image, group: group),
    );

List<String> _turnUsage(AppLocalizations l, AgentTurnSummary x) => [
  if (x.toolCalls > 0) l.ag_turnTools(x.toolCalls),
  if (x.inputTokens != null || x.outputTokens != null)
    l.ag_turnTokens(
      agentTokens(x.inputTokens ?? 0),
      agentTokens(x.outputTokens ?? 0),
    ),
];

/// 有独立的用时入口时，页脚只显示费用和改动。
class _TurnSummary extends StatelessWidget {
  const _TurnSummary({
    super.key,
    required this.summary,
    required this.elapsedInHeader,
  });
  final bool elapsedInHeader;
  final AgentTurnSummary summary;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final x = summary;
    final parts = [
      if (!elapsedInHeader && x.took != null)
        l.ag_turnTook(agentDuration(x.took!)),
      if ((x.anlas ?? 0) > 0) l.ag_turnAnlas(agentNumber(x.anlas!)),
      if (x.changes > 0) l.ag_turnChanges(x.changes),
    ];
    final detail = [...parts, ..._turnUsage(l, x)];
    if (parts.isEmpty && (detail.isEmpty || elapsedInHeader)) {
      return const SizedBox.shrink();
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: Tooltip(
        message: detail.join('\n'),
        waitDuration: const Duration(milliseconds: 500),
        child: Text(
          (parts.isEmpty ? detail : parts).join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: UiText.mono(11, color: c.faint, height: 1.2),
        ),
      ),
    );
  }
}

class _LiveLine extends StatelessWidget {
  const _LiveLine({
    required this.label,
    required this.waiting,
    required this.retryProgress,
  });
  final String label;
  final bool waiting;
  final ({int attempt, int limit, int? waitId})? retryProgress;

  static _LiveLine? forStatus(AgentViewData data, AppLocalizations l) {
    final retry = data.retryProgress;
    final label = retry != null
        ? (retry.waitId != null ? l.ag_reconnecting : l.ag_requestRetrying)
        : switch (data.status) {
            AgentRunStatus.starting => l.ag_starting,
            AgentRunStatus.waitingSlot => l.ag_waitingSlot,
            AgentRunStatus.waitingUser => l.ag_waitingYou,
            _ => null,
          };
    if (label == null) return null;
    return _LiveLine(
      label: label,
      waiting: retry == null && data.status == AgentRunStatus.waitingUser,
      retryProgress: retry,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final waitId = retryProgress?.waitId;
    final scope = AgentScope.of(context);
    final retryNow = scope.actions.onRetryNow;
    return Row(
      key: const Key('agent-live'),
      spacing: 8,
      children: [
        AgentActivityIcon(
          kind: waiting ? AgentActivityKind.ask : AgentActivityKind.external,
          state: waiting
              ? AgentActivityState.waiting
              : AgentActivityState.running,
        ),
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: UiText.sans(
              12.5,
              color: waiting ? c.warn : c.muted,
              weight: waiting ? FontWeight.w500 : FontWeight.w400,
            ),
          ),
        ),
        if (retryProgress case (:final attempt, :final limit, waitId: _)?
            when attempt > 0 && limit >= attempt)
          Text('$attempt/$limit', style: UiText.sans(12, color: c.muted)),
        if (waitId != null && retryNow != null)
          AgentButton(
            key: const Key('agent-retry-now'),
            label: l.ag_retryNow,
            style: AgentButtonStyle.ghost,
            height: 24,
            onPressed: () => scope.run(() => retryNow(waitId)),
          ),
      ],
    );
  }
}

/// Markdown 正文：13.5 / 1.72，可选中，链接交给转接层。
/// 对同一正文 + 样式缓存 [MarkdownBody] 实例，避免同轮后续思考/工具流式更新时
/// 反复重解析已完成段落与表格的 Markdown AST。
class AgentMarkdown extends StatefulWidget {
  const AgentMarkdown(this.markdown, {super.key, this.onOpenLink});
  final String markdown;
  final ValueChanged<String>? onOpenLink;

  @override
  State<AgentMarkdown> createState() => _AgentMarkdownState();
}

class _AgentMarkdownState extends State<AgentMarkdown> {
  Object? _cacheKey;
  Widget? _cached;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final body = UiText.sans(13.5, color: c.ink, height: 1.72);
    final mono = UiText.mono(12, color: c.ink);
    final key = (
      widget.markdown,
      c.dark,
      c.ink,
      c.muted,
      c.faint,
      c.accent,
      c.border,
      c.line,
      c.control,
      c.panel,
      c.page,
      body.fontFamily,
      mono.fontFamily,
      widget.onOpenLink,
    );
    if (_cached != null && _cacheKey == key) return _cached!;
    _cacheKey = key;
    return _cached = MarkdownBody(
      data: widget.markdown,
      styleSheet: MarkdownStyleSheet(
        p: body,
        a: body.copyWith(
          color: c.accent,
          decoration: TextDecoration.underline,
          decorationColor: c.accent.withValues(alpha: .4),
        ),
        strong: body.copyWith(fontWeight: FontWeight.w600),
        em: body.copyWith(fontStyle: FontStyle.italic),
        h1: UiText.sans(16, weight: FontWeight.w600, color: c.ink, height: 1.5),
        h2: UiText.sans(15, weight: FontWeight.w600, color: c.ink, height: 1.5),
        h3: UiText.sans(14, weight: FontWeight.w600, color: c.ink, height: 1.5),
        h4: body.copyWith(fontWeight: FontWeight.w600),
        listBullet: body.copyWith(color: c.muted),
        blockquote: body.copyWith(color: c.muted),
        blockquoteDecoration: BoxDecoration(
          border: Border(left: BorderSide(color: c.border, width: 3)),
        ),
        blockquotePadding: const EdgeInsets.only(left: 10),
        // 行内代码底色半透明，框选时不盖住选区（10-24 反馈）。
        code: mono.copyWith(
          backgroundColor: uiSelectableTint(c.control, c.panel),
        ),
        codeblockPadding: const EdgeInsets.all(10),
        codeblockDecoration: BoxDecoration(
          color: agentSunk(c),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: c.line),
        ),
        tableBody: UiText.sans(12.5, color: c.ink),
        tableHead: UiText.sans(12.5, weight: FontWeight.w600, color: c.ink),
        tableBorder: TableBorder.all(color: c.border),
        horizontalRuleDecoration: BoxDecoration(
          border: Border(top: BorderSide(color: c.line)),
        ),
        pPadding: EdgeInsets.zero,
        blockSpacing: 8,
      ),
      builders: {'pre': _AgentCodeBlockBuilder(c)},
      imageBuilder: (uri, title, alt) => Tooltip(
        message: uri.toString(),
        child: AgentIcon(AgentGlyphs.image, size: 16, color: c.faint),
      ),
      onTapLink: (_, href, _) {
        if (href != null) {
          (widget.onOpenLink ??
              AgentScope.controlsOf(context).actions.onOpenLink)(href);
        }
      },
    );
  }
}

/// 围栏代码块：自动换行（不再横向滚动）+ 右上角单块复制。
/// 复制的是块内原文（不含围栏、语言名），软换行不插入换行符。
class _AgentCodeBlockBuilder extends MarkdownElementBuilder {
  _AgentCodeBlockBuilder(this.c);
  final UiColors c;

  @override
  bool isBlockElement() => true;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final code = element.children?.firstOrNull;
    final lang = code is md.Element
        ? (code.attributes['class'] ?? '').replaceFirst('language-', '')
        : '';
    var text = element.textContent;
    if (text.endsWith('\n')) {
      text = text.substring(0, text.length - 1);
    }
    return AgentCodeBlock(text: text, language: lang);
  }
}

class AgentCodeBlock extends StatefulWidget {
  const AgentCodeBlock({super.key, required this.text, this.language = ''});
  final String text;
  final String language;

  @override
  State<AgentCodeBlock> createState() => _AgentCodeBlockState();
}

class _AgentCodeBlockState extends State<AgentCodeBlock> {
  var _copied = false;
  var _serial = 0;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) return;
    final serial = ++_serial;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    if (mounted && serial == _serial) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final lang = widget.language;
    return Container(
      key: const Key('agent-code-block'),
      width: double.infinity,
      decoration: BoxDecoration(
        color: agentSunk(c),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: c.line),
      ),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 34, 10),
            child: Text(
              widget.text,
              softWrap: true,
              style: UiText.mono(12, color: c.ink, height: 1.55),
            ),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: AgentIconButton(
              key: const Key('agent-code-copy'),
              small: true,
              glyph: _copied ? AgentGlyphs.check : AgentGlyphs.copy,
              color: _copied ? c.ok : null,
              tooltip: _copied
                  ? l.ag_copied
                  : lang.isEmpty
                  ? l.ag_copy
                  : '${l.ag_copy} · $lang',
              onPressed: _copy,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────── 过程 ───────────────────────────────

/// 一轮回答按顺序切成若干段：连续的过程（思考 + 工具步骤）合成一段，
/// 文字、改动卡、产物各自一段；连续几次带缩略图的看图合成一组。
sealed class _Seg {}

final class _ProcSeg extends _Seg {
  final items = <Object>[]; // AgentThinkingBlock | AgentStep
}

final class _OutSeg extends _Seg {
  _OutSeg(this.item, {this.intermediate = false});
  final Object item; // AgentBlock | _ReadGroup | _LookupGroup
  final bool intermediate;
}

/// 连续几次看图（都已完成、都带图）合成一组；失败 / 进行中的单独一组、不再并入。
final class _ReadGroup {
  _ReadGroup(AgentStep first)
    : mergeable = first.status == AgentStepStatus.done {
    steps.add(first);
  }
  final steps = <AgentStep>[];
  final bool mergeable;

  List<AgentImage> get images => [for (final s in steps) ...s.images];
}

final class _ToolGroup {
  _ToolGroup(this.steps);
  final List<AgentStep> steps;
  AgentStep get first => steps.first;
  bool get writing => first.tool.startsWith('novel_');
  String get id => '${writing ? 'writing' : 'gallery'}-${first.id}';
  AgentActivityKind get kind =>
      writing &&
          !steps.any(
            (s) => agentActivityKind(s.tool) == AgentActivityKind.write,
          )
      ? AgentActivityKind.read
      : AgentActivityKind.write;
  int get requested => steps.fold(0, (n, step) => n + step.galleryRequested);
  int get completed => steps.fold(0, (n, step) => n + step.galleryCompleted);

  AgentStepStatus get status {
    final states = steps.map((step) => step.status).toSet();
    return [
      AgentStepStatus.waitingUser,
      AgentStepStatus.running,
      AgentStepStatus.failed,
      AgentStepStatus.done,
    ].firstWhere(states.contains);
  }
}

List<_Seg> _segments(List<AgentBlock> blocks, {required bool completed}) {
  final direct = completed && _lookupAnswer(blocks);
  final answers = <(String, String?), _LookupGroup>{};
  final out = <_Seg>[];
  _ProcSeg proc() {
    if (out.lastOrNull case final _ProcSeg p) return p;
    final p = _ProcSeg();
    out.add(p);
    return p;
  }

  void addStandalone(AgentStep st) {
    if (st.lookup != null ||
        (st.status == AgentStepStatus.done && st.tags.isNotEmpty)) {
      final last = out.lastOrNull;
      if (last is _OutSeg &&
          last.item is _LookupGroup &&
          (last.item as _LookupGroup).accepts(st)) {
        (last.item as _LookupGroup).steps.add(st);
      } else {
        out.add(_OutSeg(_LookupGroup(st), intermediate: !direct));
      }
    } else if (st.tool == 'image_read' && st.images.isNotEmpty) {
      final last = out.lastOrNull;
      if (st.status == AgentStepStatus.done &&
          last is _OutSeg &&
          last.item is _ReadGroup &&
          (last.item as _ReadGroup).mergeable) {
        (last.item as _ReadGroup).steps.add(st);
      } else {
        out.add(_OutSeg(_ReadGroup(st), intermediate: true));
      }
    } else if (st.tool.startsWith('gallery_') || st.tool.startsWith('novel_')) {
      final items = proc().items;
      final group = items.lastOrNull;
      if (group is _ToolGroup &&
          group.writing == st.tool.startsWith('novel_')) {
        group.steps.add(st);
      } else {
        items.add(_ToolGroup([st]));
      }
    } else {
      proc().items.add(st);
    }
  }

  // Pi can alternate between scripts, direct calls and thinking without
  // saying anything to the user. Decide how to render the whole run only
  // when a visible reply or a separate output card ends it.
  final pending = <AgentBlock>[];
  void flushProcess() {
    if (pending.isEmpty) return;
    final batches = pending.whereType<AgentStepsBlock>();
    // A single native batch can use its standalone result card. Once
    // another batch joins, keep both in the same chronological timeline.
    if (batches.length > 1 ||
        batches.any((b) => b.codeMode != null || b.steps.every(_command))) {
      final first = batches.first;
      final timeline = _CodeSeg(
        first.codeMode?.id ?? first.steps.first.id,
        direct,
      );
      out.add(timeline);
      for (final block in pending) {
        timeline.append(block);
      }
      if (direct) {
        for (final st in timeline.steps) {
          if (st.lookup == null && st.tags.isEmpty) continue;
          final key = (st.tool, st.lookup?.source);
          if (answers[key] case final group?) {
            group.steps.add(st);
          } else {
            answers[key] = _LookupGroup(st);
          }
        }
      }
    } else {
      for (final block in pending) {
        if (block is AgentThinkingBlock) proc().items.add(block);
        if (block is AgentStepsBlock) {
          for (final step in block.steps) {
            addStandalone(step);
          }
        }
      }
    }
    pending.clear();
  }

  for (final block in blocks) {
    switch (block) {
      case AgentTextBlock(:final markdown) when markdown.trim().isEmpty:
      case AgentStepsBlock(codeMode: null, :final steps) when steps.isEmpty:
        continue;
      case AgentThinkingBlock() || AgentStepsBlock():
        pending.add(block);
      default:
        flushProcess();
        out.add(_OutSeg(block));
    }
  }
  flushProcess();
  out.addAll(answers.values.map(_OutSeg.new));
  return out;
}

bool _settled(Object item) => switch (item) {
  AgentThinkingBlock(:final live) => !live,
  AgentStep(:final status) => status == AgentStepStatus.done,
  _ToolGroup(:final status) => status == AgentStepStatus.done,
  _ => true,
};

/// A completed sequence can fold into a single summary between replies.
class _Process extends StatefulWidget {
  const _Process({
    super.key,
    required this.index,
    required this.scope,
    required this.items,
    required this.foldable,
    required this.live,
    this.elapsed,
  });
  final int index;

  /// 所在这一轮的 id（记「出现过」用）。
  final String scope;
  final List<Object> items;
  final bool foldable, live;
  final Duration? elapsed;

  @override
  State<_Process> createState() => _ProcessState();
}

class _ProcessState extends State<_Process> {
  static const _limit = 6;
  var _open = false;
  var _all = false;
  final _detail = <String>{};
  final _expandedGroups = <String>{};
  bool? _foldable;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final following = AgentAppearScope.followsLatest(context);
    // Finishing a run may make the live timeline foldable. Leave its height
    // alone while the reader is away from the latest content.
    if (_foldable == null || following || !widget.foldable) {
      _foldable = widget.foldable;
    }
    final foldable = _foldable!;
    final Widget content;
    if (!foldable) {
      content = _timeline(context, all: _all, canToggle: true);
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WorkHeader(
            key: Key('agent-fold-${widget.index}'),
            work: _WorkSummary(_processSteps(widget.items)),
            elapsed: widget.elapsed,
            open: _open,
            toggle: () {
              context.findAncestorStateOfType<_TurnBodyState>()?.inspect(
                widget.index,
                !_open,
              );
              _preserveReadingPosition(context, opening: !_open);
              setState(() => _open = !_open);
            },
          ),
          if (still)
            ?_body()
          else
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _body() ?? const SizedBox(width: double.infinity),
            ),
        ],
      );
    }
    if (still) return content;
    // 一段过程收起 / 展开成时间线时：旧样子淡出、新样子淡入，高度一起变。
    return AnimatedSize(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 240),
        layoutBuilder: (current, previous) => Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            for (final p in previous)
              Positioned(top: 0, left: 0, right: 0, child: p),
            ?current,
          ],
        ),
        child: KeyedSubtree(key: ValueKey(foldable), child: content),
      ),
    );
  }

  Widget? _body() => _open
      ? Padding(
          key: Key('agent-fold-body-${widget.index}'),
          padding: const EdgeInsets.only(top: 2),
          child: _timeline(context, all: true),
        )
      : null;

  Widget _timeline(
    BuildContext context, {
    required bool all,
    bool canToggle = false,
  }) {
    final l = context.l10n;
    final items = widget.items;
    // 进行中的长段只留最后几步（正在做 / 等你处理的总在最后）。
    final hasEarlier = items.length > _limit;
    final hidden = !all && hasEarlier ? items.length - (_limit - 1) : 0;
    final shown = hidden > 0 ? items.sublist(hidden) : items;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 2,
      children: [
        if (canToggle && hasEarlier)
          _StepRow(
            key: const Key('agent-steps-more'),
            dot: const SizedBox.square(dimension: 16),
            label: all ? l.ag_stepsCollapse : l.ag_stepsMore(hidden),
            muted: true,
            rail: true,
            onTap: () => setState(() => _all = !_all),
          ),
        for (final (i, item) in shown.indexed)
          AgentAppear(
            key: ValueKey(_rowId(item, hidden + i)),
            id: '${widget.scope}/${item is AgentThinkingBlock ? 'think-${widget.index}-${hidden + i}' : _rowId(item, hidden + i)}',
            enabled: widget.live,
            // 高度交给外层的 AnimatedSize 平滑，这里只淡入上浮。
            grow: false,
            child: switch (item) {
              AgentThinkingBlock() => AgentThinking.timeline(block: item),
              AgentStep() => _step(context, item, rail: i < shown.length - 1),
              _ToolGroup() => _groupedSteps(
                context,
                item,
                rail: i < shown.length - 1,
              ),
              _ => const SizedBox.shrink(),
            },
          ),
      ],
    );
  }

  String _rowId(Object item, int index) => switch (item) {
    AgentStep(:final id) => 'step-$id',
    _ToolGroup(:final id) => id,
    _ => 'think-$index',
  };

  Widget _groupedSteps(
    BuildContext context,
    _ToolGroup group, {
    required bool rail,
  }) {
    final first = group.first;
    if (group.steps.length == 1 && group.requested < 2) {
      return _step(context, first, rail: rail);
    }
    final l = context.l10n;
    final id = group.id;
    final open = _detail.contains(id);
    final count = _expandedGroups.contains(id) ? group.steps.length : 12;
    final failed = group.steps
        .where((step) => step.status == AgentStepStatus.failed)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StepRow(
          key: ValueKey(id),
          dot: AgentActivityIcon(
            kind: group.kind,
            state: switch (group.status) {
              AgentStepStatus.running => AgentActivityState.running,
              AgentStepStatus.done => AgentActivityState.done,
              AgentStepStatus.failed => AgentActivityState.failed,
              AgentStepStatus.waitingUser => AgentActivityState.waiting,
            },
          ),
          label: group.writing ? l.wsToolBatch : l.ag_tool_gallery_manage,
          subject: group.writing
              ? l.ag_turnTools(group.steps.length)
              : group.requested > 0
              ? l.ag_galleryProgress(group.completed, group.requested)
              : l.ag_galleryCalls(group.steps.length),
          trailing: failed == 0
              ? null
              : group.writing
              ? l.wsToolFailed(failed)
              : l.ag_stepFailed,
          shimmer: group.status == AgentStepStatus.running,
          error: failed > 0,
          strong: group.status == AgentStepStatus.waitingUser,
          rail: rail && !open,
          open: open,
          onTap: () =>
              setState(() => open ? _detail.remove(id) : _detail.add(id)),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.only(left: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final step in group.steps.take(count))
                  _step(context, step, rail: false),
                if (group.steps.length > count)
                  _StepRow(
                    dot: const SizedBox.square(dimension: 16),
                    label: l.ag_stepsMore(group.steps.length - count),
                    muted: true,
                    onTap: () => setState(() => _expandedGroups.add(id)),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _step(BuildContext context, AgentStep step, {required bool rail}) {
    final open = _detail.contains(step.id);
    final expandable =
        step.hasArguments || step.hasResult || step.images.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AgentStepRow(
          step: step,
          rail: rail && !open,
          open: open,
          onTap: expandable
              ? () => setState(
                  () => open ? _detail.remove(step.id) : _detail.add(step.id),
                )
              : null,
        ),
        if (open) _StepDetail(step: step),
      ],
    );
  }
}

/// 思考内容：默认一行「已思考 · N 字」，点开看原文；流式中「思考中 · N 字」带流光。
class AgentThinking extends StatefulWidget {
  const AgentThinking({super.key, required this.block}) : _timeline = false;
  const AgentThinking.timeline({super.key, required this.block})
    : _timeline = true;
  final AgentThinkingBlock block;
  final bool _timeline;

  @override
  State<AgentThinking> createState() => _AgentThinkingState();
}

class _AgentThinkingState extends State<AgentThinking>
    with SingleTickerProviderStateMixin {
  var _open = false;
  var _still = true;
  var _followBottom = true;
  var _programmaticScroll = false;
  var _followScheduled = false;
  (String, int)? _slot;
  AgentThreadNavigation? _navigation;
  double _initialOffset = 0;
  late final _scroll = ScrollController(initialScrollOffset: _initialOffset);
  late final _progress = AgentStreamProgress(this, widget.block.text);

  @override
  void initState() {
    super.initState();
    _progress.addListener(_onProgressTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget._timeline && _slot == null) {
      final turn = context
          .getInheritedWidgetOfExactType<AgentTurnNavigationScope>();
      final index = turn?.blocks.indexOf(widget.block) ?? -1;
      if (turn != null && index >= 0) {
        _navigation = AgentNavigationScope.of(context);
        _slot = (turn.turnId, index);
        final reading = _navigation?.openThoughts[_slot];
        if (reading != null) {
          _open = true;
          _followBottom = reading.follow;
          _initialOffset = reading.offset;
        }
      }
    }
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) _progress.finish();
  }

  void _rememberReading() {
    final slot = _slot;
    if (slot == null) return;
    if (!_open) {
      _navigation?.openThoughts.remove(slot);
      return;
    }
    _navigation?.openThoughts[slot] = (
      offset: _scroll.hasClients ? _scroll.offset : 0.0,
      follow: _followBottom,
    );
  }

  @override
  void didUpdateWidget(covariant AgentThinking oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.block.text != widget.block.text) {
      _progress.update(
        widget.block.text,
        animate: widget.block.live && !_still && _open,
      );
      if (_open && widget.block.live && _followBottom) {
        _scheduleFollowBottom();
      }
    }
    if (!widget.block.live) _progress.finish();
  }

  void _onProgressTick() {
    if (_open && widget.block.live && _followBottom) {
      _scheduleFollowBottom();
    }
  }

  void _scheduleFollowBottom() {
    if (_followScheduled) return;
    _followScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followScheduled = false;
      if (!mounted || !_open || !widget.block.live || !_followBottom) return;
      if (!_scroll.hasClients) return;
      final max = _scroll.position.maxScrollExtent;
      if ((max - _scroll.offset).abs() <= 0.5) return;
      _programmaticScroll = true;
      try {
        _scroll.jumpTo(max);
      } finally {
        _programmaticScroll = false;
      }
    });
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (_programmaticScroll) {
      _rememberReading();
      return false;
    }
    if (notification is ScrollMetricsNotification) {
      if (_open &&
          widget.block.live &&
          _followBottom &&
          notification.metrics.extentAfter > 0.5) {
        _scheduleFollowBottom();
      }
      return false;
    }
    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta;
      if (delta != null && delta < 0) {
        _followBottom = false;
      } else if (notification.metrics.extentAfter <= 20.0) {
        _followBottom = true;
      } else if (notification.dragDetails != null) {
        _followBottom = false;
      }
      _rememberReading();
    }
    return false;
  }

  @override
  void dispose() {
    _progress.removeListener(_onProgressTick);
    _progress.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final b = widget.block;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListenableBuilder(
          listenable: _progress,
          builder: (context, _) {
            final label = b.live ? l.ag_thinkingLive : l.ag_thought;
            final chars = _progress.visibleCharacters > 0
                ? l.ag_thoughtChars(_progress.visibleCharacters)
                : null;
            final toggle = b.text.isEmpty
                ? null
                : () {
                    setState(() {
                      _progress.finish();
                      _open = !_open;
                      if (_open) _followBottom = b.live;
                      _rememberReading();
                    });
                    if (_open && b.live) _scheduleFollowBottom();
                  };
            // Translation adjustment embeds the original compact activity row.
            if (!widget._timeline) {
              return _StepRow(
                key: const Key('agent-thinking'),
                dot: AgentActivityIcon(
                  kind: AgentActivityKind.think,
                  state: b.live
                      ? AgentActivityState.running
                      : AgentActivityState.done,
                ),
                label: label,
                subject: chars,
                muted: true,
                shimmer: b.live,
                open: _open,
                onTap: toggle,
              );
            }
            return Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _Disclosure(
                  key: const Key('agent-thinking'),
                  text: [label, ?chars].join(' · '),
                  live: b.live,
                  open: _open,
                  onTap: toggle,
                ),
              ],
            );
          },
        ),
        if (_open)
          Padding(
            padding: EdgeInsets.fromLTRB(widget._timeline ? 1 : 13, 2, 6, 8),
            child: Container(
              key: const Key('agent-thinking-text'),
              constraints: const BoxConstraints(maxHeight: 260),
              padding: const EdgeInsets.fromLTRB(17, 2, 4, 2),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: c.border, width: 1)),
              ),
              child: Listener(
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent && event.scrollDelta.dy < 0) {
                    _followBottom = false;
                  }
                },
                onPointerDown: (_) => _progress.finish(),
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onScrollNotification,
                  child: SingleChildScrollView(
                    key: const Key('agent-thinking-scroll'),
                    controller: _scroll,
                    child: RepaintBoundary(
                      child: AgentStreamReveal(
                        progress: _progress,
                        child: Text(
                          b.text,
                          style: UiText.sans(
                            11.5,
                            color: c.muted,
                            height: 1.65,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 一个工具步骤的行：类型图标 + 动作名 + 等宽工具名 + 右侧耗时。
class AgentStepRow extends StatelessWidget {
  const AgentStepRow({
    super.key,
    required this.step,
    this.rail = false,
    this.open = false,
    this.shortLabel = false,
    this.compact = false,
    this.onTap,
  });
  final AgentStep step;
  final bool rail, open, shortLabel, compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final d = step.duration;
    final stopped = step.failureCode == 'cancelled';
    final reason = switch (step.failureCode) {
      'version_conflict' ||
      'missing_expected_version' => l.networkError_conflict,
      'permission_denied' || 'forbidden' => l.networkError_forbidden,
      'insufficient_balance' => l.networkError_insufficientAnlas,
      'timeout' => l.networkError_connectionTimeout,
      'not_found' => l.networkError_notFound,
      'rate_limited' => l.networkError_rateLimited,
      final String code when code.startsWith('invalid_') =>
        l.networkError_badRequest,
      'cancelled' || null => null,
      final code => code,
    };
    return _StepRow(
      key: Key('agent-step-${step.id}'),
      dot: stopped
          ? AgentIcon(AgentGlyphs.stop, size: 16, color: context.ui.muted)
          : AgentActivityIcon(
              kind: _motionKind(step.tool),
              state: switch (step.status) {
                AgentStepStatus.done => AgentActivityState.done,
                AgentStepStatus.running => AgentActivityState.running,
                AgentStepStatus.failed => AgentActivityState.failed,
                AgentStepStatus.waitingUser => AgentActivityState.waiting,
              },
            ),
      label: compact ? _callLabel(l, step.tool) : agentToolLabel(l, step.tool),
      subject: reason == null
          ? step.subject
          : [reason, ?step.subject].join(' · '),
      tool: shortLabel || reason != null || step.tool.startsWith('novel_')
          ? null
          : step.tool,
      trailing: compact
          ? null
          : switch (step.status) {
              AgentStepStatus.running => null,
              AgentStepStatus.failed =>
                stopped ? l.modelRequest_statusCancelled : l.ag_stepFailed,
              _ => d == null ? null : agentDuration(d),
            },
      quiet: d != null && d.inMilliseconds < 1000,
      shimmer: step.status == AgentStepStatus.running,
      strong: step.status == AgentStepStatus.waitingUser,
      error: !stopped && step.status == AgentStepStatus.failed,
      rail: rail,
      open: open,
      onTap: onTap,
    );
  }
}

/// 中间步骤默认预览一行图片，点标题收起。独立结果始终保留图片，标题切换参数。
class _ReadGroupView extends StatefulWidget {
  const _ReadGroupView({
    super.key,
    required this.group,
    this.inline = false,
    this.preview = false,
  });
  final bool inline, preview;
  final _ReadGroup group;

  @override
  State<_ReadGroupView> createState() => _ReadGroupViewState();
}

class _ReadGroupViewState extends State<_ReadGroupView> {
  bool _all = false, _details = false, _collapsed = false;
  @override
  Widget build(BuildContext context) {
    final imgs = widget.group.images;
    final c = context.ui, l = context.l10n;
    final group = widget.group, first = group.steps.first;
    final single = group.steps.length == 1;
    final columns = imgs.length == 4 ? 4 : 3;
    final shown = _all ? imgs.length : columns;
    final details = group.steps.any((s) => s.hasArguments || s.hasResult);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.preview)
          _WorkHeader(
            key: Key('agent-read-group-${first.id}'),
            work: _WorkSummary(group.steps),
            open: !_collapsed,
            toggle: () {
              _preserveReadingPosition(context, opening: _collapsed);
              setState(() => _collapsed = !_collapsed);
            },
          )
        else if (!widget.inline)
          if (single)
            AgentStepRow(
              step: first,
              compact: true,
              open: _details,
              onTap: details
                  ? () => setState(() => _details = !_details)
                  : null,
            )
          else
            _StepRow(
              key: Key('agent-read-group-${first.id}'),
              dot: const AgentActivityGlyph(AgentActivityKind.image, size: 16),
              label: l.ag_readImages(imgs.length),
              open: _details,
              onTap: details
                  ? () => setState(() => _details = !_details)
                  : null,
            ),
        if (!widget.preview || !_collapsed) ...[
          LayoutBuilder(
            key: Key('agent-step-images-${first.id}'),
            builder: (context, box) {
              final width = (box.maxWidth - 7 * (columns - 1)) / columns - .01;
              final h = width * .69;
              return Wrap(
                spacing: 7,
                runSpacing: 6,
                children: [
                  for (final img in imgs.take(shown))
                    SizedBox(
                      width: width,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 5,
                        children: [
                          AgentThumb(
                            image: img,
                            group: imgs,
                            width: width,
                            height: h,
                            tooltip: img.label ?? img.id,
                          ),
                          if (img.label != null)
                            Text(
                              img.label!,
                              style: UiText.sans(11.5, color: c.muted),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            children: [
              if (imgs.length > columns)
                _MiniAction(
                  _all ? AgentGlyphs.chevron : AgentGlyphs.chevronRight,
                  _all
                      ? l.ag_collapseImages(imgs.length)
                      : l.ag_galleryMore(imgs.length - columns),
                  () {
                    _preserveReadingPosition(context, opening: !_all);
                    setState(() => _all = !_all);
                  },
                ),
              if ((widget.inline || widget.preview) && details)
                _Disclosure(
                  icon: AgentGlyphs.terminal,
                  text: l.ag_toolDetails,
                  open: _details,
                  onTap: () => setState(() => _details = !_details),
                ),
            ],
          ),
          if (_details) _RawSteps(group.steps, plain: true),
        ],
      ],
    );
  }
}

class _StepRow extends StatefulWidget {
  const _StepRow({
    super.key,
    required this.dot,
    required this.label,
    this.subject,
    this.tool,
    this.trailing,
    this.strong = false,
    this.muted = false,
    this.error = false,
    this.open = false,
    this.rail = false,
    this.shimmer = false,
    this.quiet = false,
    this.onTap,
  });
  final Widget dot;
  final String label;
  final String? subject, tool, trailing;
  final bool strong, muted, error, open;

  /// 下面还有一行：图标下画细竖线连过去（时间线）。
  final bool rail;

  /// 正在进行：文字带流光。
  final bool shimmer;

  /// 不到 1 秒的耗时用更淡的字色。
  final bool quiet;
  final VoidCallback? onTap;

  @override
  State<_StepRow> createState() => _StepRowState();
}

class _StepRowState extends State<_StepRow> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final showTool =
        widget.tool != null &&
        agentToolLabel(context.l10n, widget.tool!) != widget.tool;
    return MouseRegion(
      cursor: widget.onTap == null
          ? MouseCursor.defer
          : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: _hover && widget.onTap != null ? c.hover : null,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            spacing: 9,
            children: [
              SizedBox.square(
                dimension: 16,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (widget.rail)
                      Positioned(
                        left: 7.5,
                        top: 20,
                        child: Container(width: 1, height: 12, color: c.line),
                      ),
                    widget.dot,
                  ],
                ),
              ),
              Expanded(
                child: Row(
                  spacing: 8,
                  children: [
                    Flexible(
                      child: AgentShimmer(
                        enabled: widget.shimmer,
                        child: AgentOverflowText.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: widget.label),
                              if (widget.subject != null)
                                TextSpan(
                                  text: ' ${widget.subject}',
                                  style: TextStyle(color: c.muted),
                                ),
                            ],
                          ),
                          style: UiText.sans(
                            12.5,
                            weight: widget.strong
                                ? FontWeight.w500
                                : FontWeight.w400,
                            color: widget.muted
                                ? c.muted
                                : widget.error
                                ? c.error
                                : c.ink,
                            height: 1.2,
                          ),
                        ),
                      ),
                    ),
                    if (showTool)
                      Flexible(
                        child: AgentOverflowText(
                          widget.tool!,
                          style: UiText.mono(11, color: c.faint, height: 1),
                        ),
                      ),
                  ],
                ),
              ),
              if (widget.trailing != null)
                Text(
                  widget.trailing!,
                  style: UiText.mono(
                    11,
                    color: widget.error
                        ? c.error
                        : widget.quiet
                        ? c.faint.withValues(alpha: .6)
                        : c.faint,
                    height: 1,
                  ),
                ),
              if (widget.onTap != null && (_hover || widget.open))
                AnimatedRotation(
                  turns: widget.open ? .5 : 0,
                  duration: const Duration(milliseconds: 120),
                  child: AgentIcon(
                    AgentGlyphs.chevron,
                    size: 12,
                    color: c.faint,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepDetail extends StatelessWidget {
  const _StepDetail({required this.step, this.showTool = false});
  final bool showTool;
  final AgentStep step;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    Widget block(String title, String text) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        AgentEyebrow(title),
        Container(
          constraints: const BoxConstraints(maxHeight: 180),
          padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
          decoration: BoxDecoration(
            color: agentSunk(c),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: c.line),
          ),
          child: SingleChildScrollView(
            child: Text(
              text,
              style: UiText.mono(11, color: c.muted, height: 1.55),
            ),
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(31, 2, 6, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (showTool) Text(step.tool, style: UiText.mono(11, color: c.muted)),
          if (step.arguments != null)
            block(l.ag_stepArguments, step.arguments!),
          if (step.result != null) block(l.ag_stepResult, step.result!),
          if (step.images.isNotEmpty && step.tool != 'image_read')
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final img in step.images)
                  AgentThumb(image: img, width: 64, height: 64),
              ],
            ),
        ],
      ),
    );
  }
}

/// 工具名 → 动作名；未知工具（外部 MCP）返回原名。
String agentToolLabel(AppLocalizations l, String tool) => switch (tool) {
  'agent_manage' => l.ag_tool_agent_manage,
  'studio_context' => l.ag_tool_studio_context,
  'image_read' => l.ag_tool_image_read,
  'prompt_set' => l.ag_tool_prompt_set,
  'prompt_update' => l.ag_tool_prompt_update,
  'snapshot' => l.ag_tool_snapshot,
  'wiki_query' => l.ag_tool_wiki_query,
  'tag_query' => l.ag_tool_tag_query,
  'tag_related' => l.ag_tool_tag_related,
  'block_query' => l.ag_tool_block_query,
  'block_manage' ||
  'block_library' ||
  'block_organize' => l.ag_tool_block_manage,
  'settings_read' => l.ag_tool_settings_read,
  'settings_update' => l.ag_tool_settings_update,
  'explore_manage' => l.ag_tool_explore_manage,
  'generation_prepare' => l.ag_tool_generation_prepare,
  'generation_run' => l.ag_tool_generation_run,
  'generation_cancel' => l.ag_tool_generation_cancel,
  'gallery_query' => l.ag_tool_gallery_query,
  'online_gallery' => l.navShell_page_onlineGallery,
  'gallery_manage' ||
  'gallery_files' ||
  'gallery_collections' => l.ag_tool_gallery_manage,
  'reference_manage' => l.ag_tool_reference_manage,
  'reference_library' => l.ag_tool_reference_library,
  'image_tool' || 'image_local' || 'image_cloud' => l.ag_tool_image_tool,
  'image_generate' => l.ag_tool_image_generate,
  'studio_search' => l.ag_tool_studio_search,
  'ask_user' => l.ag_tool_ask_user,
  'read' => l.ag_tool_read,
  'write' => l.ag_tool_write,
  'edit' => l.ag_tool_edit,
  'bash' || 'powershell' => l.ag_tool_bash,
  _ when tool.startsWith('novel_') => writingToolLabel(l, tool),
  _ => tool,
};

// ─────────────────────────────── 提示词改动 ───────────────────────────────

class AgentDiffView extends StatefulWidget {
  const AgentDiffView({super.key, required this.diff});
  final AgentPromptDiff diff;

  /// 收起时增删行合计最多几行。
  static const maxLines = 14;

  @override
  State<AgentDiffView> createState() => _AgentDiffViewState();
}

mixin _CopyFeedback<T extends StatefulWidget> on State<T> {
  String? copied;
  Timer? _clear;
  int _revision = 0;
  Future<void> _copy(String text) async {
    final revision = ++_revision;
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (!mounted || revision != _revision) return;
      _clear?.cancel();
      setState(() => copied = text);
      _clear = Timer(
        const Duration(milliseconds: 1400),
        () => setState(() => copied = null),
      );
    } catch (_) {
      if (mounted) {
        AgentScope.controlsOf(context).toast(context.l10n.ag_clipboardError);
      }
    }
  }

  @override
  void dispose() {
    _clear?.cancel();
    super.dispose();
  }
}

class _AgentDiffViewState extends State<AgentDiffView> with _CopyFeedback {
  bool whole = false;
  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    final scope = AgentScope.controlsOf(context);
    final diff = widget.diff;
    final undone = diff.state == AgentDiffState.undone;
    // 角色没起名时用「角色 N」，免得标题空着或只剩「· 角色负面」。
    final who = (diff.label?.trim().isNotEmpty ?? false)
        ? diff.label!.trim()
        : diff.characterIndex == null
        ? null
        : l.gen_characterN(diff.characterIndex! + 1);
    final field = switch (diff.field) {
      AgentPromptField.prompt => l.ag_field_prompt,
      AgentPromptField.negative => l.ag_field_negative,
      AgentPromptField.character => who ?? l.ag_field_character,
      AgentPromptField.characterNegative =>
        who == null
            ? l.ag_field_characterNegative
            : '$who · ${l.ag_field_characterNegative}',
    };
    String normalize(String value) => value
        .split(',')
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty)
        .join(', ');
    String tokens(AgentDiffKind kind) => normalize(
      diff.segments.where((s) => s.kind == kind).map((s) => s.text).join(', '),
    );
    final del = tokens(undone ? AgentDiffKind.added : AgentDiffKind.removed);
    final ins = tokens(undone ? AgentDiffKind.removed : AgentDiffKind.added);
    final text =
        (undone ? diff.before : diff.after) ??
        normalize(
          diff.segments
              .where(
                (s) =>
                    s.kind !=
                    (undone ? AgentDiffKind.added : AgentDiffKind.removed),
              )
              .map((s) => s.text)
              .join(', '),
        );
    Widget row(String label, String value, Color color) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 23,
              child: Center(
                child: Text(
                  label,
                  style: UiText.mono(13, color: color, weight: FontWeight.w600),
                ),
              ),
            ),
            Expanded(
              child: Text(
                value,
                key: Key('agent-diff-$label-${diff.id}'),
                maxLines: AgentDiffView.maxLines ~/ 2,
                overflow: TextOverflow.ellipsis,
                style: UiText.mono(12, color: color, height: 1.6),
              ),
            ),
          ],
        ),
      );
    }

    final plus = c.dark ? const Color(0xff6ed8a8) : const Color(0xff10764a);
    final minus = c.dark ? const Color(0xfff29189) : const Color(0xffbb4944);
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Column(
        key: Key('agent-diff-${diff.id}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AgentIcon(AgentGlyphs.pen, size: 15, color: c.muted),
              const SizedBox(width: 8),
              Expanded(
                child: AgentOverflowText(
                  field,
                  style: UiText.sans(13, color: c.ink, weight: FontWeight.w600),
                ),
              ),
              _DiffStatus(
                id: diff.id,
                state: diff.state,
                onUndo: () => scope.actions.onUndoDiff(diff.id),
              ),
              if (undone &&
                  diff.canRedo &&
                  scope.actions.onRedoDiff != null) ...[
                const SizedBox(width: 10),
                _MiniAction(
                  AgentGlyphs.refresh,
                  l.common_redo,
                  () => scope.run(() => scope.actions.onRedoDiff!(diff.id)),
                  key: Key('agent-diff-redo-${diff.id}'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 7),
          if (whole)
            Padding(
              padding: const EdgeInsets.only(left: 5, top: 2, bottom: 2),
              child: Text(
                text,
                key: Key('agent-diff-full-${diff.id}'),
                style: UiText.mono(12, color: c.ink, height: 1.7),
              ),
            )
          else
            Column(
              key: Key('agent-diff-text-${diff.id}'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (del.isNotEmpty) row('−', del, minus),
                if (ins.isNotEmpty) row('+', ins, plus),
              ],
            ),
          const SizedBox(height: 3),
          Padding(
            padding: const EdgeInsets.only(right: 6, left: 3),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              children: [
                _MiniAction(
                  whole ? AgentGlyphs.chevron : AgentGlyphs.chevronRight,
                  whole ? l.ag_showDiff : l.ag_showPrompt,
                  () {
                    _preserveReadingPosition(context, opening: !whole);
                    setState(() => whole = !whole);
                  },
                  key: Key('agent-diff-more-${diff.id}'),
                ),
                if (text.isNotEmpty)
                  _MiniAction(
                    copied == text ? AgentGlyphs.check : AgentGlyphs.copy,
                    copied == text ? l.common_copied : l.ag_copyPrompt,
                    () => _copy(text),
                    key: Key('agent-diff-copy-${diff.id}'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────── 参数改动 ───────────────────────────────

/// 改动卡右上角：已写入 / 已撤销 / 已写入（灰，草稿已变）+ 撤销按钮。
class _DiffStatus extends StatelessWidget {
  const _DiffStatus({
    required this.id,
    required this.state,
    required this.onUndo,
    this.undoLabel,
  });
  final String id;
  final AgentDiffState state;
  final Future<bool> Function() onUndo;
  final String? undoLabel;

  @override
  Widget build(BuildContext context) {
    final s = AgentScope.controlsOf(context);
    final c = context.ui;
    final l = context.l10n;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        switch (state) {
          AgentDiffState.applied => Row(
            spacing: 4,
            children: [
              AgentIcon(AgentGlyphs.check, size: 14, color: c.ok),
              Text(l.ag_diffApplied, style: UiText.sans(12, color: c.ok)),
            ],
          ),
          AgentDiffState.undone => Text(
            l.ag_diffUndone,
            style: UiText.sans(12, color: c.faint),
          ),
          AgentDiffState.locked => Tooltip(
            message: l.ag_diffLocked,
            child: Row(
              key: Key('agent-diff-state-$id'),
              spacing: 4,
              children: [
                AgentIcon(AgentGlyphs.check, size: 14, color: c.faint),
                Text(l.ag_diffApplied, style: UiText.sans(12, color: c.faint)),
              ],
            ),
          ),
        },
        if (state == AgentDiffState.applied)
          AgentButton(
            key: Key('agent-diff-undo-$id'),
            label: undoLabel ?? l.ag_diffUndo,
            glyph: AgentGlyphs.undo,
            style: AgentButtonStyle.ghost,
            height: 24,
            onPressed: () => s.run(onUndo),
          ),
      ],
    );
  }
}

// ─────────────────────────────── 设置 / 画廊 / 压缩 ───────────────────────────────

/// 应用设置改动卡：每行「设置项  旧值 → 新值」+「去设置」，整张一起撤销。
class AgentSettingsView extends StatelessWidget {
  const AgentSettingsView({super.key, required this.block});
  final AgentSettingsBlock block;

  @override
  Widget build(BuildContext context) {
    final s = AgentScope.controlsOf(context);
    final c = context.ui;
    final l = context.l10n;
    final undone = block.state == AgentDiffState.undone;
    final old = UiText.mono(12, color: c.faint, height: 1.4);
    final now = UiText.mono(
      12,
      weight: FontWeight.w600,
      color: undone ? c.faint : c.ok,
      height: 1.4,
    );
    return Column(
      key: Key('agent-settings-${block.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        SizedBox(
          height: 24,
          child: Row(
            spacing: 6,
            children: [
              AgentIcon(AgentGlyphs.gear, size: 14, color: c.muted),
              Expanded(
                child: Row(
                  spacing: 6,
                  children: [
                    Flexible(
                      child: AgentOverflowText(
                        l.ag_settingsTitle,
                        style: UiText.sans(
                          12,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                    ),
                    Text(
                      l.ag_paramCount(block.changes.length),
                      style: UiText.mono(11.5, color: c.faint),
                    ),
                  ],
                ),
              ),
              _DiffStatus(
                id: block.id,
                state: block.state,
                onUndo: () => s.actions.onUndoDiff(block.id),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(11, 6, 6, 6),
          decoration: BoxDecoration(
            color: agentSunk(c),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: c.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 2,
            children: [
              for (final ch in block.changes)
                SizedBox(
                  key: Key('agent-setting-${block.id}-${ch.key}'),
                  height: 26,
                  child: Row(
                    spacing: 8,
                    children: [
                      SizedBox(
                        width: 104,
                        child: AgentOverflowText(
                          ch.label,
                          style: UiText.sans(12, color: c.muted, height: 1.4),
                        ),
                      ),
                      Expanded(
                        child: AgentOverflowText.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: ch.before,
                                style: old.copyWith(
                                  decoration: TextDecoration.lineThrough,
                                  decorationColor: c.faint,
                                ),
                              ),
                              TextSpan(text: '  →  ', style: old),
                              TextSpan(text: ch.after, style: now),
                            ],
                          ),
                        ),
                      ),
                      if (ch.anchor != null)
                        AgentIconButton(
                          key: Key('agent-setting-go-${block.id}-${ch.key}'),
                          small: true,
                          glyph: AgentGlyphs.chevronRight,
                          tooltip: l.ag_settingsGo,
                          onPressed: () => s.actions.onOpenSettingAt(
                            ch.anchor!.section,
                            ch.anchor!.anchor,
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 画廊操作卡：一句话「已收藏 3 张」+ 缩略图；能撤销的带撤销。
class AgentGalleryView extends StatefulWidget {
  const AgentGalleryView({super.key, required this.block});
  final AgentGalleryBlock block;

  @override
  State<AgentGalleryView> createState() => _AgentGalleryViewState();
}

class _AgentGalleryViewState extends State<AgentGalleryView> {
  bool _details = false;

  @override
  Widget build(BuildContext context) {
    final block = widget.block;
    final s = AgentScope.controlsOf(context);
    final c = context.ui;
    final l = context.l10n;
    final n = block.count > 0 ? block.count : block.images.length;
    final target = block.target ?? '—';
    final text = switch (block.action) {
      AgentGalleryAction.favorite => l.ag_galleryFavorite(n),
      AgentGalleryAction.unfavorite => l.ag_galleryUnfavorite(n),
      AgentGalleryAction.tags => l.ag_galleryTags(n),
      AgentGalleryAction.move => l.ag_galleryMove(n, target),
      AgentGalleryAction.copy => l.ag_galleryCopy(n, target),
      AgentGalleryAction.delete => l.ag_galleryDelete(n),
      AgentGalleryAction.restore => l.ag_galleryRestore(n),
      AgentGalleryAction.collectionAdd => l.ag_galleryCollectionAdd(n, target),
      AgentGalleryAction.collectionRemove => l.ag_galleryCollectionRemove(
        n,
        target,
      ),
      AgentGalleryAction.export => l.ag_galleryExport(n),
    };
    final glyph = switch (block.action) {
      AgentGalleryAction.favorite ||
      AgentGalleryAction.unfavorite => AgentGlyphs.star,
      AgentGalleryAction.delete => AgentGlyphs.trash,
      AgentGalleryAction.restore => AgentGlyphs.undo,
      AgentGalleryAction.move ||
      AgentGalleryAction.copy ||
      AgentGalleryAction.export => AgentGlyphs.folder,
      AgentGalleryAction.tags ||
      AgentGalleryAction.collectionAdd ||
      AgentGalleryAction.collectionRemove => AgentGlyphs.layers,
    };
    final compact = block.items.length > 1 || block.failures.isNotEmpty;
    final shown = block.images.take(compact ? 4 : 8).toList();
    final extra = n - shown.length;
    final hasDetails =
        block.items.length > 1 ||
        block.remaining > 0 ||
        block.failures.isNotEmpty;
    return Container(
      key: Key('agent-gallery-${block.id}'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: agentSunk(c),
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Row(
            spacing: 8,
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.control,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: AgentIcon(glyph, size: 14, color: c.muted),
              ),
              Expanded(
                child: AgentOverflowText(
                  text,
                  style: UiText.sans(
                    12,
                    weight: FontWeight.w600,
                    color: block.state == AgentDiffState.undone
                        ? c.faint
                        : c.ink,
                  ),
                ),
              ),
            ],
          ),
          if (shown.isNotEmpty)
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final img in shown)
                  AgentThumb(
                    image: img,
                    width: 40,
                    height: 40,
                    group: block.images,
                  ),
                if (extra > 0)
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.control,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      l.ag_galleryMore(extra),
                      style: UiText.mono(11, color: c.muted),
                    ),
                  ),
              ],
            ),
          if (hasDetails ||
              block.undoable ||
              block.state == AgentDiffState.undone)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (block.failures.isNotEmpty)
                  Text(
                    l.ag_galleryFailed(block.failures.length),
                    style: UiText.sans(11, color: c.error),
                  ),
                if (block.remaining > 0)
                  Text(
                    l.ag_galleryRemaining(block.remaining),
                    style: UiText.sans(11, color: c.muted),
                  ),
                if (hasDetails)
                  AgentButton(
                    label: l.ag_galleryDetails,
                    glyph: _details
                        ? AgentGlyphs.chevron
                        : AgentGlyphs.chevronRight,
                    style: AgentButtonStyle.ghost,
                    height: 24,
                    onPressed: () => setState(() => _details = !_details),
                  ),
                if (block.state == AgentDiffState.undone)
                  Text(l.ag_diffUndone, style: UiText.sans(11, color: c.faint))
                else if (block.undoable)
                  AgentButton(
                    key: Key('agent-diff-undo-${block.id}'),
                    label: l.ag_diffUndo,
                    glyph: AgentGlyphs.undo,
                    style: AgentButtonStyle.ghost,
                    height: 24,
                    onPressed: () =>
                        s.run(() => s.actions.onUndoDiff(block.id)),
                  ),
              ],
            ),
          if (_details)
            SizedBox(
              height:
                  (block.failures.length + block.items.length).clamp(1, 8) *
                  22.0,
              child: ListView.builder(
                primary: false,
                itemExtent: 22,
                itemCount: block.failures.length + block.items.length,
                itemBuilder: (context, i) {
                  final failed = i < block.failures.length;
                  return AgentOverflowText(
                    failed
                        ? block.failures[i]
                        : block.items[i - block.failures.length],
                    style: UiText.mono(11, color: failed ? c.error : c.muted),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// 上下文压缩分隔线：「之前的对话已压缩」，点开看压缩后留下的摘要。
class AgentCompactionView extends StatefulWidget {
  const AgentCompactionView({super.key, required this.block});
  final AgentCompactionBlock block;

  @override
  State<AgentCompactionView> createState() => _AgentCompactionViewState();
}

class _AgentCompactionViewState extends State<AgentCompactionView> {
  var _open = false;
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final b = widget.block;
    final still = MediaQuery.disableAnimationsOf(context);
    final line = Expanded(child: Container(height: 1, color: c.line));
    final body = _open
        ? Container(
            key: const Key('agent-compaction-summary'),
            margin: const EdgeInsets.only(top: 6),
            constraints: const BoxConstraints(maxHeight: 260),
            padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: c.border)),
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [
                  if (b.tokensBefore != null)
                    Text(
                      l.ag_compactedTokens(agentTokens(b.tokensBefore!)),
                      style: UiText.mono(11, color: c.faint, height: 1.4),
                    ),
                  Text(
                    b.summary,
                    style: UiText.sans(11.5, color: c.muted, height: 1.65),
                  ),
                ],
              ),
            ),
          )
        : null;
    return Column(
      key: const Key('agent-compaction'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Tooltip(
          message: b.summary.isEmpty
              ? ''
              : _open
              ? l.ag_compactedHide
              : l.ag_compactedShow,
          waitDuration: const Duration(milliseconds: 600),
          child: MouseRegion(
            cursor: b.summary.isEmpty
                ? MouseCursor.defer
                : SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() => _hover = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: b.summary.isEmpty
                  ? null
                  : () => setState(() => _open = !_open),
              child: SizedBox(
                height: 22,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 8,
                  children: [
                    line,
                    AgentIcon(AgentGlyphs.layers, size: 12, color: c.faint),
                    Flexible(
                      flex: 6,
                      child: Text(
                        b.auto ? l.ag_compactedAuto : l.ag_compacted,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          11.5,
                          color: _hover ? c.muted : c.faint,
                          height: 1.2,
                        ),
                      ),
                    ),
                    if (b.summary.isNotEmpty)
                      AnimatedRotation(
                        turns: _open ? .5 : 0,
                        duration: still
                            ? Duration.zero
                            : const Duration(milliseconds: 160),
                        child: AgentIcon(
                          AgentGlyphs.chevron,
                          size: 12,
                          color: _hover ? c.muted : c.faint,
                        ),
                      ),
                    line,
                  ],
                ),
              ),
            ),
          ),
        ),
        if (still)
          ?body
        else
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: body ?? const SizedBox(width: double.infinity),
          ),
      ],
    );
  }
}

/// 一次改动出了几张卡时的汇总行：「本次改动 · 5 处  +21 −7」+ 全部撤销。
class AgentChangeSummaryView extends StatelessWidget {
  const AgentChangeSummaryView({super.key, required this.block});
  final AgentChangeSummaryBlock block;

  @override
  Widget build(BuildContext context) {
    final s = AgentScope.controlsOf(context);
    final c = context.ui;
    final l = context.l10n;
    return SizedBox(
      key: Key('agent-change-${block.id}'),
      height: 24,
      child: Row(
        spacing: 6,
        children: [
          AgentIcon(AgentGlyphs.pen, size: 14, color: c.muted),
          Expanded(
            child: Row(
              spacing: 6,
              children: [
                Flexible(
                  child: Text(
                    l.ag_changeSummary(block.ids.length),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      12,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ),
                if (block.added + block.removed > 0)
                  Text(
                    l.ag_diffCounts(block.added, block.removed),
                    style: UiText.mono(11.5, color: c.faint),
                  ),
              ],
            ),
          ),
          _DiffStatus(
            id: block.id,
            state: block.state,
            undoLabel: l.ag_diffUndoAll,
            onUndo: () => s.actions.onUndoDiffs(block.ids),
          ),
        ],
      ),
    );
  }
}

/// 生图参数改动卡：每行「名称  旧值 → 新值」，整张一起撤销。
class AgentParamView extends StatelessWidget {
  const AgentParamView({super.key, required this.block});
  final AgentParamBlock block;

  static String label(AppLocalizations l, AgentParam p) => switch (p) {
    AgentParam.model => l.generation_model,
    AgentParam.size => l.ag_paramSize,
    AgentParam.steps => l.gen_steps,
    AgentParam.guidance => l.gen_guidance,
    AgentParam.rescale => l.gen_cfgRescale,
    AgentParam.sampler => l.gen_sampler,
    AgentParam.noiseSchedule => l.gen_noiseSchedule,
    AgentParam.seed => l.gen_seed,
    AgentParam.count => l.gen_count,
    AgentParam.variety => 'Variety+',
    AgentParam.smea => 'SMEA',
    AgentParam.qualityPreset => l.gen_qualityPreset,
    AgentParam.ucPreset => l.gen_ucPreset,
    AgentParam.transparent => l.ag_paramTransparent,
  };

  static String value(AppLocalizations l, AgentParamValue v) =>
      v.text ??
      switch (v.word!) {
        AgentParamWord.random => l.gen_random,
        AgentParamWord.on => l.set_on,
        AgentParamWord.off => l.set_off,
        AgentParamWord.none => l.ag_paramNone,
      };

  @override
  Widget build(BuildContext context) {
    final s = AgentScope.controlsOf(context);
    final c = context.ui;
    final l = context.l10n;
    final undone = block.state == AgentDiffState.undone;
    final old = UiText.mono(12, color: c.faint, height: 1.4);
    final now = UiText.mono(
      12,
      weight: FontWeight.w600,
      color: undone ? c.faint : c.ok,
      height: 1.4,
    );
    return Column(
      key: Key('agent-params-${block.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        SizedBox(
          height: 24,
          child: Row(
            spacing: 6,
            children: [
              AgentIcon(AgentGlyphs.sliders, size: 14, color: c.muted),
              Expanded(
                child: Row(
                  spacing: 6,
                  children: [
                    Flexible(
                      child: Text(
                        l.ag_paramTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          12,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                    ),
                    Text(
                      l.ag_paramCount(block.changes.length),
                      style: UiText.mono(11.5, color: c.faint),
                    ),
                  ],
                ),
              ),
              _DiffStatus(
                id: block.id,
                state: block.state,
                onUndo: () => s.actions.onUndoDiff(block.id),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(11, 8, 11, 8),
          decoration: BoxDecoration(
            color: agentSunk(c),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: c.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 4,
            children: [
              for (final ch in block.changes)
                Row(
                  key: Key('agent-param-${block.id}-${ch.param.name}'),
                  spacing: 8,
                  children: [
                    SizedBox(
                      width: 88,
                      child: Text(
                        label(l, ch.param),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(12, color: c.muted, height: 1.4),
                      ),
                    ),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: value(l, ch.before),
                              style: old.copyWith(
                                decoration: TextDecoration.lineThrough,
                                decorationColor: c.faint,
                              ),
                            ),
                            TextSpan(text: '  →  ', style: old),
                            TextSpan(text: value(l, ch.after), style: now),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 角色位置改动卡：左边按画面比例的迷你板（V4 起为无极定位，不画格子；虚线圈 = 原位置，
/// 箭头指向新位置），右边只列动过的角色，其余合成一行。AI 选择时坐标不生效，不画板。
/// 只提示，不撤销。
class AgentPositionView extends StatefulWidget {
  const AgentPositionView({super.key, required this.block});
  final AgentPositionBlock block;
  static const palette = AgentPositionBoard.palette;
  static Color colorOf(int i) => AgentPositionBoard.colorOf(i);
  @override
  State<AgentPositionView> createState() => _AgentPositionViewState();
}

class _AgentPositionViewState extends State<AgentPositionView> {
  bool before = false;
  void compare() => setState(() => before = !before);
  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    final block = widget.block;
    final marks = block.marks;
    final moved = block.moved.toList();
    final rest = marks.length - moved.length;
    final ai = block.customAfter == false;
    final canCompare = !ai && moved.any((e) => e.before != null);
    String mode(bool custom) =>
        custom ? l.characterCanvas_custom : l.characterCanvas_aiChoice;

    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 4),
      child: Column(
        key: Key('agent-position-${block.id}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 8,
            children: [
              AgentIcon(
                'M4 8V4h4M16 4h4v4M20 16v4h-4M8 20H4v-4M12 8a4 4 0 1 0 0 8a4 4 0 1 0 0-8',
                size: 15,
                color: c.muted,
              ),
              Expanded(
                child: Row(
                  spacing: 6,
                  children: [
                    Flexible(
                      child: AgentOverflowText(
                        l.ag_positionTitle,
                        style: UiText.sans(
                          13,
                          color: c.ink,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (!ai && MediaQuery.sizeOf(context).width >= 380)
                      Text(
                        l.ag_positionNumber(marks.length),
                        style: UiText.sans(11.5, color: c.muted),
                      ),
                  ],
                ),
              ),
              if (canCompare)
                _MiniAction(
                  'M3 8h17l-4-4m5 12H4l4 4',
                  before ? l.ag_compareAfter : l.ag_compareBefore,
                  compare,
                  key: Key('agent-compare-${block.id}'),
                ),
            ],
          ),
          if (block.modeChanged)
            Row(
              children: [
                Expanded(
                  child: AgentOverflowText(
                    '${mode(block.customBefore!)} → ${mode(block.customAfter!)}',
                    key: Key('agent-position-mode-${block.id}'),
                    style: UiText.sans(11.5, color: c.muted),
                  ),
                ),
                Text(l.ag_positionApplied, style: UiText.sans(12, color: c.ok)),
              ],
            ),
          const SizedBox(height: 8),
          if (ai)
            Text(
              l.ag_positionAiHint,
              style: UiText.sans(11.5, color: c.muted, height: 1.45),
            )
          else
            LayoutBuilder(
              builder: (context, box) {
                final aspect = (block.aspect ?? 2 / 3).clamp(.5, 2.0);
                final width = math.min(box.maxWidth * .456, 184.0);
                final double? height = aspect >= 1 && marks.length <= 6
                    ? width / aspect
                    : null;
                Widget board(double v) => AgentPositionBoard(
                  height: height,
                  block: AgentPositionBlock(
                    id: block.id,
                    aspect: aspect,
                    marks: [
                      for (final m in marks)
                        AgentPositionMark(
                          index: m.index,
                          name: m.name,
                          added: m.added,
                          before: v == 0 ? null : m.before,
                          after: v == 0
                              ? m.before
                              : v == 1
                              ? m.after
                              : m.before != null && m.after != null
                              ? Offset.lerp(m.before, m.after, v)
                              : v < .5
                              ? m.before
                              : m.after,
                        ),
                    ],
                  ),
                );
                final preview = canCompare
                    ? _FlatAction(
                        onTap: compare,
                        label: before ? l.ag_compareAfter : l.ag_compareBefore,
                        builder: (hot) => TweenAnimationBuilder<double>(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 420),
                          curve: Curves.easeInOutCubic,
                          tween: Tween<double>(end: before ? 0 : 1),
                          builder: (context, v, _) => board(v),
                        ),
                      )
                    : board(1);
                final legend = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    for (final m in moved) _Legend(mark: m, before: before),
                    if (rest > 0)
                      Text(
                        moved.isEmpty
                            ? l.ag_positionAllSame(rest)
                            : l.ag_positionRestSame(rest),
                        key: Key('agent-position-rest-${block.id}'),
                        style: UiText.sans(11.5, color: c.muted),
                      ),
                  ],
                );
                if (marks.length > 6 && box.maxWidth < 310) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 12,
                    children: [preview, legend],
                  );
                }
                return Row(
                  spacing: box.maxWidth < 325 ? 13 : 20,
                  children: [
                    preview,
                    Expanded(child: legend),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

/// 图例一行：彩色编号点 + 名字 + 方位变化（「左上 → 中下」）；同一方位里微调时
/// 写「正中 · 微调」。悬停看精确坐标。
class _Legend extends StatelessWidget {
  const _Legend({required this.mark, required this.before});
  final AgentPositionMark mark;
  final bool before;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final m = mark;
    final mono = UiText.sans(11.5, color: c.muted, height: 1.2);
    String coords(Offset p) =>
        '${p.dx.toStringAsFixed(2)}, ${p.dy.toStringAsFixed(2)}';
    String place(Offset? p) => p == null
        ? l.ag_positionNone
        : agentPositionRegion(l, AgentPositionMark.region(p));
    final nudge =
        m.before != null &&
        m.after != null &&
        AgentPositionMark.region(m.before!) ==
            AgentPositionMark.region(m.after!);
    final tip = [
      if (m.before != null) coords(m.before!),
      if (m.after != null) coords(m.after!),
    ].join(' → ');
    return Tooltip(
      message: tip,
      child: Row(
        key: Key('agent-position-legend-${m.index}'),
        spacing: 7,
        children: [
          AgentPositionDot(index: m.index, size: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                AgentOverflowText(
                  (m.name?.trim().isNotEmpty ?? false)
                      ? m.name!.trim()
                      : l.gen_characterN(m.index + 1),
                  style: UiText.sans(
                    12.5,
                    color: c.ink,
                    weight: FontWeight.w500,
                  ),
                ),
                if (before)
                  Text(place(m.before), style: mono)
                else if (nudge)
                  Text('${place(m.after)} · ${l.ag_positionNudge}', style: mono)
                else
                  Wrap(
                    spacing: 4,
                    children: [
                      if (m.added)
                        Text(l.ag_positionNew, style: mono)
                      else ...[
                        Text(place(m.before), style: mono),
                        Text('→', style: mono),
                      ],
                      Text(place(m.after), style: mono),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 九宫方位名（只用于文字说明，定位本身是连续坐标）。
String agentPositionRegion(AppLocalizations l, int region) => switch (region) {
  0 => l.ag_posTopLeft,
  1 => l.ag_posTop,
  2 => l.ag_posTopRight,
  3 => l.ag_posLeft,
  4 => l.ag_posCenter,
  5 => l.ag_posRight,
  6 => l.ag_posBottomLeft,
  7 => l.ag_posBottom,
  _ => l.ag_posBottomRight,
};

// ─────────────────────────────── 产物 ───────────────────────────────

class AgentOutputs extends StatelessWidget {
  const AgentOutputs({super.key, required this.block});
  final AgentImagesBlock block;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final expected = block.expected;
    final waiting = expected == null
        ? 0
        : (expected - block.images.length).clamp(0, 99);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Row(
          spacing: 6,
          children: [
            Text(
              l.ag_outputs,
              style: UiText.sans(12, weight: FontWeight.w600, color: c.ink),
            ),
            if (expected != null)
              Text(
                '${block.images.length} / $expected',
                style: UiText.mono(11.5, color: c.faint),
              ),
            const Spacer(),
            if (block.anlasSpent != null)
              Text(
                l.ag_anlasSpent(agentNumber(block.anlasSpent!)),
                style: UiText.sans(11, color: c.faint),
              ),
          ],
        ),
        LayoutBuilder(
          builder: (context, box) {
            const gap = 6.0;
            final cols = box.maxWidth < 300 ? 3 : 4;
            final w = (box.maxWidth - gap * (cols - 1)) / cols;
            double h(AgentImage? i) =>
                i?.width != null && i?.height != null && i!.width! > 0
                ? w * i.height! / i.width!
                : w * 1216 / 832;
            final ratio = block.images.isEmpty
                ? w * 1216 / 832
                : h(block.images.first);
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final img in block.images)
                  AgentThumb(
                    image: img,
                    width: w,
                    height: ratio.clamp(w * .5, w * 2),
                    badge: true,
                    group: block.images,
                  ),
                for (var i = 0; i < waiting; i++)
                  Container(
                    width: w,
                    height: ratio.clamp(w * .5, w * 2),
                    decoration: BoxDecoration(
                      color: c.control,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: const AgentStepDot(kind: AgentDotKind.running),
                  ),
              ],
            );
          },
        ),
        if (expected != null && expected > 0)
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: block.images.length / expected,
              minHeight: 3,
              backgroundColor: c.control,
              color: c.accent,
            ),
          ),
      ],
    );
  }
}

/// 一张缩略图：点放大、右键菜单（放大 / 附到输入框 / 在历史中显示）、可拖出。
class AgentThumb extends StatefulWidget {
  const AgentThumb({
    super.key,
    required this.image,
    required this.width,
    required this.height,
    this.badge = false,
    this.source,
    this.group,
    this.tooltip,
  });
  final AgentImage image;
  final double width, height;

  /// 同一组的图：放大后可以左右切换。
  final List<AgentImage>? group;

  /// 悬停说明（看图组：图片 id · 用时）。
  final String? tooltip;

  /// 显示左下角编号 / 星标。
  final bool badge;

  /// 产物页左上角来源标签。
  final String? source;

  @override
  State<AgentThumb> createState() => _AgentThumbState();
}

class _AgentThumbState extends State<AgentThumb> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final s = AgentScope.controlsOf(context);
    final c = context.ui;
    final img = widget.image;
    final label = [if (img.starred) '★', ?img.label].join(' ');
    Widget thumb = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: () => s.zoom(img, group: widget.group),
        onSecondaryTapUp: (e) =>
            showAgentImageMenu(context, e.globalPosition, img),
        child: Container(
          key: Key('agent-image-${img.id}'),
          width: widget.width,
          height: widget.height,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: c.control,
            borderRadius: BorderRadius.circular(8),
            border: _hover ? Border.all(color: c.strong) : null,
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              UiPreviewImage(image: img.image),
              if (widget.badge && label.isNotEmpty)
                Positioned(left: 5, bottom: 5, child: _ImageTag(label)),
              if (widget.source != null)
                Positioned(left: 5, top: 5, child: _ImageTag(widget.source!)),
              if (_hover &&
                  img.source != AgentImageSource.attachment &&
                  widget.width >= 72 &&
                  widget.height >= 56)
                Positioned(right: 4, top: 4, child: _ThumbActions(image: img)),
            ],
          ),
        ),
      ),
    );
    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      thumb = Tooltip(
        message: widget.tooltip,
        waitDuration: const Duration(milliseconds: 500),
        child: thumb,
      );
    }
    final drag = s.slots.imageDrag;
    if (drag != null && img.historyId != null) {
      thumb = drag(context, img, thumb);
    }
    return thumb;
  }
}

class _ImageTag extends StatelessWidget {
  const _ImageTag(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    height: 16,
    padding: const EdgeInsets.symmetric(horizontal: 4),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: const Color(0x80000000),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      text,
      style: UiText.mono(
        10,
        weight: FontWeight.w500,
        color: Colors.white,
        height: 1,
      ),
    ),
  );
}

/// 缩略图悬停时右上角的一排快捷按钮。
class _ThumbActions extends StatelessWidget {
  const _ThumbActions({required this.image});
  final AgentImage image;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    Widget button(AgentImageAction action, String glyph, String tip) => Tooltip(
      message: tip,
      waitDuration: const Duration(milliseconds: 400),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          key: Key('agent-image-action-${action.name}-${image.id}'),
          onTap: () => agentImageAction(context, image, action),
          child: Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xB3000000),
              borderRadius: BorderRadius.circular(5),
            ),
            child: AgentIcon(glyph, size: 12, color: Colors.white),
          ),
        ),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 3,
      children: [
        button(AgentImageAction.vibe, AgentGlyphs.wand, l.ag_imageVibe),
        button(AgentImageAction.params, AgentGlyphs.sliders, l.ag_imageParams),
        if (image.path != null)
          button(AgentImageAction.folder, AgentGlyphs.folder, l.ag_imageFolder),
      ],
    );
  }
}

/// 执行图片快捷动作；成功给一句轻提示（打开文件夹不提示）。
Future<void> agentImageAction(
  BuildContext context,
  AgentImage image,
  AgentImageAction action,
) async {
  final s = AgentScope.controlsOf(context);
  final l = context.l10n;
  var ok = false;
  await s.run(() async {
    ok = await s.actions.onImageAction(image.id, action);
    return ok;
  });
  if (!ok) return;
  switch (action) {
    case AgentImageAction.vibe:
      s.toast(l.ag_imageVibeDone);
    case AgentImageAction.reference:
      s.toast(l.ag_imageReferenceDone);
    case AgentImageAction.params:
      s.toast(l.ag_imageParamsDone);
    case AgentImageAction.folder:
      break;
  }
}

/// 图片右键菜单。
Future<void> showAgentImageMenu(
  BuildContext context,
  Offset at,
  AgentImage img,
) async {
  final s = AgentScope.controlsOf(context);
  final l = context.l10n;
  final c = context.ui;
  StudioContextMenuItem<String> item(
    String value,
    String glyph,
    String label, {
    bool divider = false,
  }) => StudioContextMenuItem(
    value: value,
    label: label,
    divider: divider,
    leading: AgentIcon(glyph, size: 14, color: c.muted),
  );
  final picked = await showStudioContextMenu<String>(
    context: context,
    position: at,
    width: 196,
    items: [
      item('zoom', AgentGlyphs.zoom, l.ag_imageZoom),
      item('attach', AgentGlyphs.clip, l.ag_imageAttach),
      if (img.historyId != null)
        item('reveal', AgentGlyphs.clock, l.ag_imageReveal),
      if (img.source != AgentImageSource.attachment) ...[
        item('vibe', AgentGlyphs.wand, l.ag_imageVibe, divider: true),
        item('reference', AgentGlyphs.image, l.ag_imageReference),
        item('params', AgentGlyphs.sliders, l.ag_imageParams),
      ],
      if (img.path != null)
        item('folder', AgentGlyphs.folder, l.ag_imageFolder),
    ],
  );
  if (!context.mounted) return;
  switch (picked) {
    case 'zoom':
      s.zoom(img);
    case 'attach':
      await s.run(() => s.actions.onAttachImage(img.id));
    case 'reveal':
      s.actions.onRevealImage(img.id);
    case 'vibe':
      await agentImageAction(context, img, AgentImageAction.vibe);
    case 'reference':
      await agentImageAction(context, img, AgentImageAction.reference);
    case 'params':
      await agentImageAction(context, img, AgentImageAction.params);
    case 'folder':
      await agentImageAction(context, img, AgentImageAction.folder);
  }
}
