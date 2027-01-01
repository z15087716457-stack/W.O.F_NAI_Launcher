import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_dialog.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_text.dart';
import 'agent_block_editing_controller.dart';
import 'agent_composer.dart';
import 'agent_contract.dart';
import 'agent_glyphs.dart';
import 'agent_header.dart';
import 'agent_history.dart';
import 'agent_thread_navigation.dart';
import 'agent_pages.dart';
import 'agent_parts.dart';
import 'agent_scope.dart';
import 'agent_thread.dart';

/// NAI Agent 侧栏（方案 B · 任务指挥台）。只认 [AgentViewData] + [AgentActions]；
/// 宽度、拖拽、展开动画由宿主负责。
class AgentPanel extends StatefulWidget {
  const AgentPanel({
    super.key,
    required this.data,
    required this.actions,
    this.slots = const AgentSlots(),
    this.initialTab = AgentTab.chat,
  });

  final AgentViewData data;
  final AgentActions actions;
  final AgentSlots slots;
  final AgentTab initialTab;

  @override
  State<AgentPanel> createState() => _AgentPanelState();
}

class _ExternalFooter extends StatelessWidget {
  const _ExternalFooter({required this.data, required this.actions});
  final AgentViewData data;
  final AgentActions actions;
  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    return Container(
      key: const Key('agent-external-footer'),
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
      decoration: BoxDecoration(
        color: c.control,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: data.externalConnected ? c.accent : c.faint,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  data.externalConnected
                      ? l.ag_externalConnected
                      : l.ag_externalDisconnected,
                  style: UiText.sans(12, color: c.ink),
                ),
              ),
              if (data.status == AgentRunStatus.working ||
                  data.status == AgentRunStatus.waitingUser)
                TextButton(
                  onPressed: () => AgentScope.of(context).run(actions.onStop),
                  child: Text(l.ag_stop),
                ),
              if (data.externalConnected)
                TextButton(
                  key: const Key('agent-external-disconnect'),
                  onPressed: actions.onDisconnectExternal == null
                      ? null
                      : () => AgentScope.of(
                          context,
                        ).run(actions.onDisconnectExternal!),
                  child: Text(l.ag_externalDisconnect),
                ),
            ],
          ),
          Text(l.ag_externalHint, style: UiText.sans(11, color: c.faint)),
        ],
      ),
    );
  }
}

class _AgentPanelState extends State<AgentPanel> {
  late var _tab = widget.initialTab;
  var _composer = GlobalKey<AgentComposerState>();
  AgentComposer? _composerView;
  (AgentTab, bool)? _headerKey;
  Widget? _headerView;
  WidgetBuilder? _dialog;

  /// 确认 / 改名弹窗只盖侧栏；看大图仍盖整个窗口。
  var _dialogContained = true;
  String? _toast;
  Timer? _toastTimer;
  (String, Future<bool> Function())? _undo;
  Timer? _undoTimer;
  var _dropping = false;
  final _historyAnchor = GlobalKey();
  final _navigation = AgentThreadNavigation();
  final _history = OverlayPortalController();

  void _closeHistory() {
    _history.hide();
    if (mounted) setState(() {});
  }

  Future<void> _jumpHistory(AgentHistoryEntry entry) async {
    final chatId = widget.data.chat.id;
    if (_tab != AgentTab.chat) {
      setState(() => _tab = AgentTab.chat);
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted || widget.data.chat.id != chatId) return;
    if (!widget.data.thread.any((turn) => turn.id == entry.turnId)) {
      final open = widget.actions.onOpenHistoryEntry;
      final source = entry.sourceId;
      if (open == null || source == null || !await _run(() => open(source))) {
        return;
      }
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted || widget.data.chat.id != chatId) return;
    final entries = widget.data.history.where(
      (item) => item.turnId == entry.turnId,
    );
    final target = entry.blockIndex != null || entry.sourceId == null
        ? entry
        : entries.where((item) => item.id == entry.id).firstOrNull ??
              entries
                  .where(
                    (item) =>
                        item.kind == entry.kind && item.title == entry.title,
                  )
                  .firstOrNull ??
              entries.where((item) => item.kind == entry.kind).firstOrNull ??
              entry;
    await _navigation.jump?.call(target);
  }

  void _loadHistoryIndex() {
    final load = widget.actions.onLoadHistoryIndex;
    if (load != null) unawaited(_run(load));
  }

  void _toggleHistory() {
    if (_history.isShowing) {
      _closeHistory();
    } else {
      setState(_history.show);
      _loadHistoryIndex();
    }
  }

  List<AgentHistoryEntry> _historyEntries() {
    final data = widget.data;
    if (data.historyIndex.isEmpty) return data.history;
    final loaded = <String, List<AgentHistoryEntry>>{};
    for (final entry in data.history) {
      (loaded[entry.turnId] ??= []).add(entry);
    }
    final included = <String>{};
    final entries = <AgentHistoryEntry>[];
    for (final entry in data.historyIndex) {
      final group = loaded[entry.turnId];
      if (group == null) {
        entries.add(entry);
      } else if (included.add(entry.turnId)) {
        entries.addAll(group);
      }
    }
    for (final group in loaded.entries) {
      if (!included.contains(group.key)) entries.addAll(group.value);
    }
    return entries;
  }

  Widget _historyLayer(BuildContext context) {
    final overlay = Overlay.of(context);
    final box = _historyAnchor.currentContext!.findRenderObject()! as RenderBox;
    final root = overlay.context.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset.zero, ancestor: root);
    final width = root.size.width < AgentHistory.width
        ? root.size.width
        : AgentHistory.width;
    final outsideLeft = origin.dx >= width;
    final left = outsideLeft
        ? origin.dx - width
        : root.size.width - origin.dx - box.size.width >= width
        ? origin.dx + box.size.width
        : origin.dx.clamp(0.0, root.size.width - width);
    return Positioned(
      left: left,
      top: origin.dy,
      width: width,
      height: box.size.height,
      child: AgentHistory(
        edge: outsideLeft ? AxisDirection.left : AxisDirection.right,
        entries: _historyEntries(),
        navigation: _navigation,
        onClose: _closeHistory,
        onJump: (entry) => unawaited(_jumpHistory(entry)),
        loadingEarlier: widget.data.loadingEarlierHistory,
        loadingIndex: widget.data.loadingHistoryIndex,
        onLoadEarlier:
            widget.data.historyVersion == null &&
                widget.data.hasEarlierHistory &&
                widget.actions.onLoadEarlierHistory != null
            ? () => _run(widget.actions.onLoadEarlierHistory!)
            : null,
      ),
    );
  }

  @override
  void didUpdateWidget(covariant AgentPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_history.isShowing &&
        oldWidget.data.chat.id == widget.data.chat.id &&
        oldWidget.data.historyVersion != widget.data.historyVersion) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _history.isShowing) _loadHistoryIndex();
      });
    }
    if (oldWidget.data.chat.id != widget.data.chat.id) {
      if (_history.isShowing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _closeHistory();
        });
      }
      _navigation.turns.clear();
      _navigation.users.clear();
      _navigation.blocks.clear();
      _navigation.openThoughts.clear();
    }
    final oldThread = oldWidget.data.thread;
    final newThread = widget.data.thread;
    final needsNavigationPrune =
        !identical(oldThread, newThread) &&
        (oldWidget.data.chat.id != widget.data.chat.id ||
            oldWidget.data.detachedHistory != widget.data.detachedHistory ||
            oldThread.length != newThread.length ||
            oldThread.firstOrNull?.id != newThread.firstOrNull?.id ||
            oldThread.lastOrNull?.id != newThread.lastOrNull?.id ||
            _navigation.turns.length > newThread.length ||
            (oldThread.isNotEmpty &&
                newThread.isNotEmpty &&
                (newThread.last.reply?.blocks.length ?? 0) <
                    (oldThread.last.reply?.blocks.length ?? 0)));
    if (needsNavigationPrune) {
      final blocks = {
        for (final t in newThread)
          for (final (i, _) in (t.reply?.blocks ?? <AgentBlock>[]).indexed)
            (t.id, i),
      };
      _navigation.blocks.removeWhere((key, _) => !blocks.contains(key));
      _navigation.openThoughts.removeWhere((key, _) => !blocks.contains(key));
      final turns = newThread.map((t) => t.id).toSet();
      _navigation.turns.removeWhere((key, _) => !turns.contains(key));
      _navigation.users.removeWhere((key, _) => !turns.contains(key));
    }
    if (_tab == AgentTab.memory && widget.data.memory == null) {
      _tab = AgentTab.chat;
    }
    // 新聊天 / 切聊天：回到对话页。
    if (oldWidget.data.chat.id != widget.data.chat.id) _tab = AgentTab.chat;
    // `/model` `/thinking` `/history`：每个 revision 打开一次对应的现有面板。
    final action = widget.data.localAction;
    if (action != null &&
        widget.data.localActionRevision != oldWidget.data.localActionRevision) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (action == AgentLocalAction.history) {
          if (!_history.isShowing) _toggleHistory();
        } else {
          if (_tab != AgentTab.chat) setState(() => _tab = AgentTab.chat);
          _composer.currentState?.openModelPicker();
        }
      });
    }
  }

  @override
  void dispose() {
    _navigation.dispose();
    _toastTimer?.cancel();
    _undoTimer?.cancel();
    _dismissConfirm?.call(rebuild: false);
    super.dispose();
  }

  void _showToast(String text) {
    if (!mounted) return;
    _toastTimer?.cancel();
    setState(() => _toast = text);
    _toastTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  void _showUndo(String text, Future<bool> Function() onUndo) {
    if (!mounted) return;
    _undoTimer?.cancel();
    setState(() => _undo = (text, onUndo));
    _undoTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _undo = null);
    });
  }

  Future<void> _takeUndo() async {
    final undo = _undo;
    if (undo == null) return;
    _undoTimer?.cancel();
    setState(() => _undo = null);
    await _run(undo.$2);
  }

  Future<(bool,)?> _confirm({
    required String title,
    required String message,
    required String confirm,
    bool danger = false,
    String? optOut,
  }) {
    final done = Completer<(bool,)?>();
    void finish((bool,)? v, {bool rebuild = true}) {
      _dismissConfirm = null;
      if (!done.isCompleted) done.complete(v);
      if (mounted && rebuild) setState(() => _dialog = null);
    }

    _openDialog(
      (_) => _ConfirmDialog(
        title: title,
        message: message,
        confirm: confirm,
        danger: danger,
        optOut: optOut,
        onDone: finish,
      ),
    );
    _dismissConfirm = ({bool rebuild = true}) => finish(null, rebuild: rebuild);
    return done.future;
  }

  void Function({bool rebuild})? _dismissConfirm;

  void _openDialog(WidgetBuilder builder, {bool contained = true}) {
    _dismissConfirm?.call(rebuild: false);
    setState(() {
      _dialogContained = contained;
      _dialog = builder;
    });
  }

  Future<bool> _run(Future<bool> Function() action) async {
    var ok = false;
    try {
      ok = await action();
    } catch (_) {
      ok = false;
    }
    if (!ok && mounted) _showToast(context.l10n.ag_failed);
    return ok;
  }

  void _rename({
    required String title,
    required String value,
    required Future<bool> Function(String value) save,
    bool editBlocks = false,
  }) {
    _openDialog(
      (_) => _NameDialog(
        title: title,
        value: value,
        editBlocks: editBlocks,
        onCancel: () => setState(() => _dialog = null),
        onSave: (v) async {
          setState(() => _dialog = null);
          await _run(() => save(v));
        },
      ),
    );
  }

  void _zoom(AgentImage image, {List<AgentImage>? group}) {
    _openDialog(
      (_) => _Zoom(
        image: image,
        group: group,
        onClose: () => setState(() => _dialog = null),
      ),
      contained: false,
    );
  }

  void _insert(String text, {bool replace = false}) {
    if (_tab == AgentTab.chat) {
      _composer.currentState?.insert(text, replace: replace);
      return;
    }
    setState(() => _tab = AgentTab.chat);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _composer.currentState?.insert(text, replace: replace),
    );
  }

  void _setTab(AgentTab tab) => setState(() => _tab = tab);

  void _closePanel() {
    _closeHistory();
    widget.actions.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final c = context.ui;
    final drop = d.chat.externalClient == null ? widget.slots.dropTarget : null;
    final changedChat = _composerView?.chatId != d.chat.id;
    if (changedChat) _composer = GlobalKey<AgentComposerState>();
    if (changedChat || drop == null) _dropping = false;
    if (changedChat || _composerView?.dropping != _dropping) {
      _composerView = AgentComposer(
        key: _composer,
        chatId: d.chat.id,
        dropping: _dropping,
      );
    }
    Widget composer = d.chat.externalClient == null
        ? Semantics(
            container: true,
            explicitChildNodes: true,
            child: _composerView!,
          )
        : _ExternalFooter(data: d, actions: widget.actions);
    if (drop != null) {
      final key = _composer;
      composer = drop(context, (v) {
        if (mounted && key == _composer && v != _dropping) {
          setState(() => _dropping = v);
        }
      }, composer);
    }
    final nextHeaderKey = (_tab, _history.isShowing);
    if (_headerKey != nextHeaderKey || _headerView == null) {
      _headerKey = nextHeaderKey;
      _headerView = AgentHeader(
        tab: _tab,
        onTab: _setTab,
        historyOpen: _history.isShowing,
        onHistory: _toggleHistory,
        onClose: _closePanel,
      );
    }
    final conversation =
        d.thread.isNotEmpty || d.composer.pending.isNotEmpty || d.error != null;
    final dock =
        _tab == AgentTab.chat && conversation && d.chat.externalClient == null;
    Widget body;
    if (d.initError != null) {
      body = _InitError(
        message: d.initError!,
        onRetry: widget.actions.onRetryInit,
      );
    } else if (d.loading) {
      body = const Center(child: AgentStepDot(kind: AgentDotKind.running));
    } else {
      body = Column(
        children: [
          _headerView!,
          if (widget.slots.scopedBanner != null) widget.slots.scopedBanner!,
          if (d.externalNotice != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${context.l10n.ag_external} · ${d.externalNotice}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(12, color: c.muted),
                    ),
                  ),
                  TextButton(
                    key: const Key('agent-view-external'),
                    onPressed: () => _run(widget.actions.onViewExternal!),
                    child: Text(context.l10n.ag_externalView),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 2),
          Expanded(
            child: switch (_tab) {
              AgentTab.chat =>
                !conversation
                    ? d.chat.externalClient == null
                          ? const AgentWelcome()
                          : Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  context.l10n.ag_externalHint,
                                  style: UiText.sans(12, color: c.muted),
                                ),
                              ),
                            )
                    : dock
                    ? _ConversationDock(composer: composer)
                    : const AgentThread(),
              AgentTab.shelf => const AgentShelf(),
              AgentTab.memory =>
                d.memory == null
                    ? const SizedBox.shrink()
                    : const AgentMemory(),
            },
          ),
          if (!dock) composer,
        ],
      );
    }
    final panel = AgentNavigationScope(
      navigation: _navigation,
      child: AgentScope(
        data: d,
        actions: widget.actions,
        slots: widget.slots,
        run: _run,
        rename: _rename,
        zoom: _zoom,
        insert: _insert,
        toast: _showToast,
        confirm: _confirm,
        undoToast: _showUndo,
        child: UiModal(
          dialog: _dialog,
          contained: _dialogContained,
          onDismiss: () {
            final dismiss = _dismissConfirm;
            _dismissConfirm = null;
            if (dismiss != null) {
              dismiss();
            } else {
              setState(() => _dialog = null);
            }
          },
          child: Stack(
            children: [
              Positioned.fill(child: body),
              if (_toast != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 132,
                  child: IgnorePointer(child: Center(child: _Toast(_toast!))),
                ),
              if (_undo != null && _toast == null)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 132,
                  child: Center(
                    child: _UndoToast(text: _undo!.$1, onUndo: _takeUndo),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return OverlayPortal(
      controller: _history,
      overlayChildBuilder: _historyLayer,
      child: ColoredBox(
        key: const Key('agent-panel'),
        color: c.page,
        child: DefaultTextStyle.merge(
          style: UiText.sans(13, color: c.ink),
          child: SizedBox(key: _historyAnchor, child: panel),
        ),
      ),
    );
  }
}

class _InitError extends StatelessWidget {
  const _InitError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return Center(
      key: const Key('agent-init-error'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            const AgentMark(size: 27, tileSize: 40),
            Text(
              l.ag_initFailed,
              style: UiText.sans(14, weight: FontWeight.w600, color: c.ink),
            ),
            Text(
              message,
              textAlign: TextAlign.center,
              style: UiText.sans(12, color: c.muted, height: 1.5),
            ),
            const SizedBox(height: 4),
            AgentButton(
              key: const Key('agent-retry'),
              label: l.ag_retry,
              glyph: AgentGlyphs.refresh,
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}

class _Toast extends StatelessWidget {
  const _Toast(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      key: const Key('agent-toast'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: c.tipBg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text, style: UiText.sans(12, color: c.tipInk, height: 1.3)),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.value,
    required this.onCancel,
    required this.onSave,
    required this.editBlocks,
  });
  final String title, value;
  final VoidCallback onCancel;
  final ValueChanged<String> onSave;
  final bool editBlocks;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _text = _createController();
  late final _multi = _text.text.contains('\n') || _text.text.length > 60;

  TextEditingController _createController() {
    final controller = widget.editBlocks
        ? AgentBlockEditingController(widget.value)
        : TextEditingController(text: widget.value);
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
    return controller;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final v = switch (_text) {
      final AgentBlockEditingController text => text.toPrompt(trim: true),
      _ => _text.text.trim(),
    };
    if (v.isNotEmpty) widget.onSave(v);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return Container(
      key: const Key('agent-name-dialog'),
      constraints: const BoxConstraints(maxWidth: 380),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UiDialogHeader(children: [Expanded(child: Text(widget.title))]),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: c.accent),
                ),
                child: TextField(
                  key: const Key('agent-name-input'),
                  controller: _text,
                  autofocus: true,
                  minLines: _multi ? 3 : 1,
                  maxLines: _multi ? 8 : 1,
                  onSubmitted: _multi ? null : (_) => _save(),
                  style: UiText.sans(13, color: c.ink, height: 1.5),
                  cursorColor: c.accent,
                  decoration: agentBareInput(
                    hint: l.ag_name,
                    hintStyle: UiText.sans(13, color: c.faint),
                  ),
                ),
              ),
            ),
            UiDialogFooter(
              children: [
                const Spacer(),
                AgentButton(label: l.ag_cancel, onPressed: widget.onCancel),
                ListenableBuilder(
                  listenable: _text,
                  builder: (_, _) => AgentButton(
                    key: const Key('agent-name-save'),
                    label: l.ag_save,
                    style: AgentButtonStyle.primary,
                    onPressed: _text.text.trim().isEmpty ? null : _save,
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

class _Zoom extends StatefulWidget {
  const _Zoom({required this.image, required this.onClose, this.group});
  final AgentImage image;
  final VoidCallback onClose;

  /// 同一组的图（查看图片合并组、产物）：左右键 / 两侧箭头切换。
  final List<AgentImage>? group;

  @override
  State<_Zoom> createState() => _ZoomState();
}

class _ZoomState extends State<_Zoom> {
  late final _images = widget.group == null || widget.group!.length < 2
      ? [widget.image]
      : widget.group!;
  late var _index = _images
      .indexWhere((i) => i.id == widget.image.id)
      .clamp(0, _images.length - 1);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _go(int delta) {
    if (_images.length < 2) return;
    setState(() => _index = (_index + delta) % _images.length);
  }

  @override
  Widget build(BuildContext context) {
    final s = AgentScope.of(context);
    final l = context.l10n;
    final image = _images[_index];
    final many = _images.length > 1;
    Widget arrow(int delta) => Material(
      key: Key(delta < 0 ? 'agent-zoom-prev' : 'agent-zoom-next'),
      color: const Color(0x99000000),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => _go(delta),
        child: SizedBox.square(
          dimension: 36,
          child: Center(
            child: Transform.rotate(
              angle: delta < 0 ? 3.14159 : 0,
              child: const AgentIcon(
                AgentGlyphs.chevronRight,
                size: 18,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
    return Focus(
      focusNode: _focus,
      onKeyEvent: (_, e) {
        if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
          _go(-1);
          return KeyEventResult.handled;
        }
        if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
          _go(1);
          return KeyEventResult.handled;
        }
        if (e.logicalKey == LogicalKeyboardKey.escape) {
          widget.onClose();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onClose,
        // 占满弹层：图还没加载、或图很小时，两侧箭头和右上按钮也在可点范围里。
        child: Stack(
          key: const Key('agent-zoom'),
          fit: StackFit.expand,
          alignment: Alignment.center,
          children: [
            InteractiveViewer(
              key: ValueKey(image.id),
              maxScale: 6,
              child: Image(image: image.image, fit: BoxFit.contain),
            ),
            if (many) ...[
              Positioned(left: 8, child: arrow(-1)),
              Positioned(right: 8, child: arrow(1)),
              Positioned(
                bottom: 8,
                child: Container(
                  key: const Key('agent-zoom-index'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0x99000000),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${_index + 1} / ${_images.length}',
                    style: UiText.mono(11, color: Colors.white, height: 1.2),
                  ),
                ),
              ),
            ],
            Positioned(
              top: 0,
              right: 0,
              child: Row(
                spacing: 6,
                children: [
                  if (image.historyId != null)
                    AgentButton(
                      label: l.ag_imageReveal,
                      glyph: AgentGlyphs.clock,
                      onPressed: () {
                        widget.onClose();
                        s.actions.onRevealImage(image.id);
                      },
                    ),
                  AgentButton(
                    label: l.ag_imageAttach,
                    glyph: AgentGlyphs.clip,
                    onPressed: () {
                      widget.onClose();
                      s.run(() => s.actions.onAttachImage(image.id));
                    },
                  ),
                  AgentButton(
                    key: const Key('agent-zoom-close'),
                    label: l.ag_zoomClose,
                    glyph: AgentGlyphs.close,
                    onPressed: widget.onClose,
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

class _ConfirmDialog extends StatefulWidget {
  const _ConfirmDialog({
    required this.title,
    required this.message,
    required this.confirm,
    required this.danger,
    required this.optOut,
    required this.onDone,
  });
  final String title, message, confirm;
  final bool danger;
  final String? optOut;
  final ValueChanged<(bool,)?> onDone;

  @override
  State<_ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends State<_ConfirmDialog> {
  var _silence = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return Container(
      key: const Key('agent-confirm-dialog'),
      constraints: const BoxConstraints(maxWidth: 380),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UiDialogHeader(
              children: [
                if (widget.danger)
                  AgentIcon(AgentGlyphs.alert, size: 16, color: c.error),
                Expanded(child: Text(widget.title)),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 14,
                children: [
                  Text(
                    widget.message,
                    style: UiText.sans(12.5, color: c.muted, height: 1.6),
                  ),
                  if (widget.optOut != null)
                    GestureDetector(
                      key: const Key('agent-confirm-optout'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _silence = !_silence),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: Row(
                          spacing: 8,
                          children: [
                            UiCheckBox(value: _silence),
                            Text(
                              widget.optOut!,
                              style: UiText.sans(12, color: c.ink),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            UiDialogFooter(
              children: [
                const Spacer(),
                AgentButton(
                  key: const Key('agent-confirm-cancel'),
                  label: l.ag_cancel,
                  onPressed: () => widget.onDone(null),
                ),
                AgentButton(
                  key: const Key('agent-confirm-ok'),
                  label: widget.confirm,
                  style: widget.danger
                      ? AgentButtonStyle.danger
                      : AgentButtonStyle.primary,
                  onPressed: () => widget.onDone((_silence,)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _UndoToast extends StatelessWidget {
  const _UndoToast({required this.text, required this.onUndo});
  final String text;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      key: const Key('agent-undo-toast'),
      constraints: const BoxConstraints(maxWidth: 340),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(
        color: c.tipBg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Flexible(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: UiText.sans(12, color: c.tipInk, height: 1.3),
            ),
          ),
          TextButton(
            key: const Key('agent-undo-toast-undo'),
            onPressed: onUndo,
            style: TextButton.styleFrom(
              foregroundColor: c.tipInk,
              minimumSize: const Size(0, 28),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              textStyle: UiText.sans(12, weight: FontWeight.w600),
            ),
            child: Text(context.l10n.ag_diffUndo),
          ),
        ],
      ),
    );
  }
}

/// The editor keeps its natural height, including suggestions, queued text and
/// attachments. Only a size change updates the scroll inset.
class _ConversationDock extends StatefulWidget {
  const _ConversationDock({required this.composer});
  final Widget composer;
  @override
  State<_ConversationDock> createState() => _ConversationDockState();
}

class _ConversationDockState extends State<_ConversationDock> {
  final _dock = GlobalKey();
  double _height = 108;
  bool _scheduled = false;

  void _measure() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      final size = _dock.currentContext?.size;
      if (size != null && (size.height - _height).abs() > .1) {
        setState(() => _height = size.height);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _measure();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Stack(
      fit: StackFit.expand,
      children: [
        AgentThread(bottomInset: _height),
        Align(
          alignment: Alignment.bottomCenter,
          child: NotificationListener<SizeChangedLayoutNotification>(
            onNotification: (_) {
              _measure();
              return false;
            },
            child: SizeChangedLayoutNotifier(
              key: _dock,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      c.page,
                      c.page.withValues(alpha: .38),
                      c.page.withValues(alpha: 0),
                    ],
                    stops: const [0, .28, 1],
                  ),
                ),
                child: widget.composer,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
