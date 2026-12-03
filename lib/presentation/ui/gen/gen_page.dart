import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../../widgets/common/drag_preview_divider.dart';
import '../channel/channel_contract.dart';
import '../channel/channel_layer.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_dialog.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_text.dart';
import 'gen_canvas.dart';
import 'gen_character.dart';
import 'gen_contract.dart';
import 'gen_generate.dart';
import 'gen_header.dart';
import 'gen_history.dart';
import 'gen_image.dart';
import 'gen_params.dart';
import 'gen_parts.dart';
import 'gen_prompt.dart';
import 'gen_refs.dart';
import 'gen_selection.dart';

/// 页面级的界面状态和命令：菜单、弹层、弹窗、参数抽屉，各部件通过 [GenScope] 拿到。
abstract class GenController {
  GenImageSelection get selection;

  /// 弹一个菜单；[tag] 用来让触发按钮显示“打开中”。
  void openMenu(
    UiPopoverAnchor anchor,
    List<UiMenuItem> items, {
    Object? tag,
    double width = 210,
  });

  /// 弹任意内容（外观由 [builder] 自己画）。
  void openPopover(
    UiPopoverAnchor anchor,
    WidgetBuilder builder, {
    Object? tag,
  });
  void closePopover();
  Object? get popoverTag;

  void openDialog(WidgetBuilder builder);
  void closeDialog();

  /// 参数抽屉。
  bool get drawerOpen;
  void setDrawer(bool open);

  /// 全屏编辑提示词。
  void openFullscreen(GenEditorTarget target);
}

/// Components subscribe to the values they draw. Actions and slots stay live;
/// replacing either contract still notifies every dependent.
enum GenAspect {
  layout,
  structure,
  header,
  prompt,
  promptEditor,
  promptHead,
  promptPreview,
  promptFoot,
  promptTokens,
  characters,
  refs,
  image,
  params,
  generate,
  canvas,
  canvasWelcome,
  canvasTile,
  history,
  selection,
}

class GenScope extends InheritedModel<GenAspect> {
  const GenScope({
    super.key,
    required this.data,
    required this.actions,
    required this.slots,
    required this.controller,
    this.drawerSnapshot,
    this.popoverSnapshot,
    this.selectionRevision = 0,
    required super.child,
  });

  final GenViewData data;
  final GenActions actions;
  final GenSlots slots;
  final GenController controller;
  final int selectionRevision;

  static GenScope of(BuildContext context, [GenAspect? aspect]) =>
      InheritedModel.inheritFrom<GenScope>(context, aspect: aspect)!;

  static GenScope read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<GenScope>()!;

  static bool _sameList<T>(List<T> a, List<T> b) {
    if (identical(a, b)) return true;
    final len = a.length;
    if (len != b.length) return false;
    for (var i = 0; i < len; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _sameObj(Object? a, Object? b) => identical(a, b) || a == b;

  bool _sameAspect(GenAspect aspect, GenScope old) {
    final a = data;
    final b = old.data;
    if (identical(a, b) && aspect != GenAspect.selection) return true;
    return switch (aspect) {
      GenAspect.layout =>
        _sameObj(a.layout, b.layout) && a.history.total == b.history.total,
      GenAspect.structure => (a.characters != null) == (b.characters != null),
      GenAspect.header =>
        a.model == b.model &&
            _sameList(a.models, b.models) &&
            a.displayModel == b.displayModel &&
            a.turboVisible == b.turboVisible &&
            a.turbo == b.turbo &&
            a.turboBlockedByPrecise == b.turboBlockedByPrecise &&
            a.furry == b.furry &&
            _sameObj(a.quota, b.quota) &&
            _sameObj(a.layout, b.layout),
      GenAspect.prompt =>
        _sameObj(a.prompt, b.prompt) &&
            _sameObj(a.characters, b.characters) &&
            _sameObj(a.layout, b.layout),
      GenAspect.promptEditor =>
        a.prompt.negative == b.prompt.negative &&
            a.prompt.negativeSupported == b.prompt.negativeSupported,
      GenAspect.promptHead =>
        a.prompt.negative == b.prompt.negative &&
            a.prompt.negativeSupported == b.prompt.negativeSupported &&
            _sameObj(a.prompt.tools, b.prompt.tools) &&
            _sameObj(a.prompt.translate, b.prompt.translate) &&
            _sameObj(a.prompt.bridge, b.prompt.bridge) &&
            a.layout.dockOpen == b.layout.dockOpen,
      GenAspect.promptPreview =>
        a.prompt.negativeSupported == b.prompt.negativeSupported &&
            _sameList(a.prompt.positivePreview, b.prompt.positivePreview) &&
            _sameList(a.prompt.negativePreview, b.prompt.negativePreview),
      GenAspect.promptFoot =>
        a.prompt.negative == b.prompt.negative &&
            a.prompt.transparent == b.prompt.transparent &&
            _sameObj(a.prompt.presetHint, b.prompt.presetHint) &&
            a.prompt.qualityPreset == b.prompt.qualityPreset &&
            _sameList(a.prompt.qualityPresets, b.prompt.qualityPresets) &&
            a.prompt.ucPreset == b.prompt.ucPreset &&
            _sameList(a.prompt.ucPresets, b.prompt.ucPresets),
      GenAspect.promptTokens =>
        a.prompt.negative == b.prompt.negative &&
            _sameObj(a.prompt.positiveTokens, b.prompt.positiveTokens) &&
            _sameObj(a.prompt.negativeTokens, b.prompt.negativeTokens),
      GenAspect.characters =>
        _sameObj(a.characters, b.characters) &&
            a.canvas.positioning == b.canvas.positioning &&
            a.prompt.negativeSupported == b.prompt.negativeSupported,
      GenAspect.refs => _sameObj(a.refs, b.refs),
      GenAspect.image => _sameObj(a.image, b.image),
      GenAspect.params => _sameObj(a.params, b.params),
      GenAspect.generate => _sameObj(a.generate, b.generate),
      GenAspect.canvas =>
        _sameObj(a.canvas, b.canvas) &&
            (a.generate.state == GenRunState.generating) ==
                (b.generate.state == GenRunState.generating) &&
            _sameObj(
              a.canvas.positioning ? a.characters : null,
              b.canvas.positioning ? b.characters : null,
            ) &&
            _sameObj(
              a.canvas.positioning ? a.image : null,
              b.canvas.positioning ? b.image : null,
            ),
      GenAspect.canvasWelcome => a.canvas.showWelcome == b.canvas.showWelcome,
      GenAspect.canvasTile =>
        a.canvas.info?.tileId == b.canvas.info?.tileId &&
            a.canvas.backdrop == b.canvas.backdrop &&
            (a.canvas.channel?.mode == ChannelMode.off) ==
                (b.canvas.channel?.mode == ChannelMode.off),
      GenAspect.history =>
        _sameObj(a.history, b.history) &&
            _sameObj(a.layout, b.layout) &&
            (a.refs.vibes != null) == (b.refs.vibes != null) &&
            (a.refs.precise != null) == (b.refs.precise != null) &&
            a.now?.year == b.now?.year &&
            a.now?.month == b.now?.month &&
            a.now?.day == b.now?.day,
      GenAspect.selection => selectionRevision == old.selectionRevision,
    };
  }

  @override
  bool updateShouldNotifyDependent(GenScope old, Set<GenAspect> aspects) {
    if (actions != old.actions ||
        slots != old.slots ||
        controller != old.controller ||
        _drawerOpen != old._drawerOpen ||
        _popoverTag != old._popoverTag) {
      return true;
    }
    for (final aspect in aspects) {
      if (!_sameAspect(aspect, old)) return true;
    }
    return false;
  }

  // The controller is mutable; snapshot UI state in the inherited widget.
  bool get _drawerOpen => drawerSnapshot ?? controller.drawerOpen;
  Object? get _popoverTag => popoverSnapshot;
  final bool? drawerSnapshot;
  final Object? popoverSnapshot;

  @override
  bool updateShouldNotify(GenScope old) =>
      !identical(data, old.data) ||
      actions != old.actions ||
      slots != old.slots ||
      controller != old.controller ||
      _drawerOpen != old._drawerOpen ||
      _popoverTag != old._popoverTag ||
      selectionRevision != old.selectionRevision;
}

/// 组件在屏幕上的矩形（接线方自己弹现有面板时定位用）。
Rect genRectOf(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return Rect.fromPoints(
    box.localToGlobal(Offset.zero),
    box.localToGlobal(box.size.bottomRight(Offset.zero)),
  );
}

/// 贴在组件下方（[dy] 间距）；[right] 时右边对齐。
UiPopoverAnchor genBelow(
  BuildContext context, {
  double dy = 6,
  bool right = false,
}) {
  final r = genRectOf(context);
  return UiPopoverAnchor(
    right ? r.bottomRight + Offset(0, dy) : r.bottomLeft + Offset(0, dy),
    alignRight: right,
  );
}

/// 贴在组件上方（底边对齐组件顶边 - [dy]）。
UiPopoverAnchor genAbove(
  BuildContext context, {
  double dy = 6,
  bool right = false,
}) {
  final r = genRectOf(context);
  return UiPopoverAnchor(
    right ? r.topRight - Offset(0, dy) : r.topLeft - Offset(0, dy),
    alignBottom: true,
    alignRight: right,
  );
}

/// 生图页的界面宿主：菜单、弹层、弹窗、参数抽屉都挂在这里，[child] 里的部件通过 [GenScope] 拿到。
/// 画风探索页的编辑列也用它包 [GenEditorColumn]。
class GenHost extends StatefulWidget {
  const GenHost({
    super.key,
    required this.data,
    required this.actions,
    required this.slots,
    required this.child,
  });

  final GenViewData data;
  final GenActions actions;
  final GenSlots slots;
  final Widget child;

  @override
  State<GenHost> createState() => _GenHostState();
}

class _GenHostState extends State<GenHost> implements GenController {
  UiPopoverAnchor? _anchor;
  WidgetBuilder? _popover;
  Object? _tag;
  WidgetBuilder? _dialog;
  var _drawer = false;

  @override
  final selection = GenImageSelection();

  @override
  void initState() {
    super.initState();
    selection.sync(widget.data.history.batches);
    selection.addListener(_selectionChanged);
  }

  void _selectionChanged() => setState(() {});

  @override
  void didUpdateWidget(GenHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    selection.sync(widget.data.history.batches);
  }

  @override
  void dispose() {
    selection.dispose();
    super.dispose();
  }

  @override
  void openMenu(
    UiPopoverAnchor anchor,
    List<UiMenuItem> items, {
    Object? tag,
    double width = 210,
  }) => openPopover(
    anchor,
    (_) => UiMenu(items: items, onClose: closePopover, width: width),
    tag: tag,
  );

  @override
  void openPopover(
    UiPopoverAnchor anchor,
    WidgetBuilder builder, {
    Object? tag,
  }) => setState(() {
    _anchor = anchor;
    _popover = builder;
    _tag = tag;
  });

  @override
  void closePopover() {
    if (_anchor == null) return;
    setState(() {
      _anchor = null;
      _popover = null;
      _tag = null;
    });
  }

  @override
  Object? get popoverTag => _tag;

  @override
  void openDialog(WidgetBuilder builder) => setState(() => _dialog = builder);

  @override
  void closeDialog() => setState(() => _dialog = null);

  @override
  bool get drawerOpen => _drawer;

  @override
  void setDrawer(bool open) => setState(() => _drawer = open);

  @override
  void openFullscreen(GenEditorTarget target) =>
      openDialog((_) => GenFullscreenEditor(target: target));

  GenScope _scope(Widget child) => GenScope(
    data: widget.data,
    actions: widget.actions,
    slots: widget.slots,
    controller: this,
    drawerSnapshot: _drawer,
    popoverSnapshot: _tag,
    selectionRevision: selection.revision,
    child: child,
  );

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      if (selection.active)
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            selection.setActive(false),
    },
    child: _scope(
      UiModal(
        dialog: _dialog == null ? null : (ctx) => _scope(_dialog!(ctx)),
        onDismiss: closeDialog,
        child: UiPopover(
          anchor: _anchor,
          onDismiss: closePopover,
          builder: (ctx) => _popover == null
              ? const SizedBox.shrink()
              : _scope(Builder(builder: _popover!)),
          child: widget.child,
        ),
      ),
    ),
  );
}

/// 生图页：主导航右边的全部（左栏 │ 块库侧栏 │ 画布 │ 历史栏）。
/// 画布放不下 [minCanvas] 时先把历史栏临时收成竖条，再压左栏到最窄（都不回调，不改用户设置）。
class GenerationPage extends StatelessWidget {
  const GenerationPage({
    super.key,
    required this.data,
    required this.actions,
    required this.slots,
  });

  final GenViewData data;
  final GenActions actions;
  final GenSlots slots;

  static const minCanvas = 360.0;
  static const strip = 40.0;
  static const dockWidth = 300.0;

  @override
  Widget build(BuildContext context) => GenHost(
    data: data,
    actions: actions,
    slots: slots,
    child: ColoredBox(color: context.ui.bg, child: const _GenLayoutRow()),
  );
}

class _GenLayoutRow extends StatefulWidget {
  const _GenLayoutRow();

  @override
  State<_GenLayoutRow> createState() => _GenLayoutRowState();
}

class _GenLayoutRowState extends State<_GenLayoutRow> {
  final _leftPreview = DragPreviewController();
  final _historyPreview = DragPreviewController();
  GenLayout? _committedLayout, _sourceLayout;

  @override
  void dispose() {
    _leftPreview.dispose();
    _historyPreview.dispose();
    super.dispose();
  }

  void _commit(GenScope scope, GenLayout next) {
    setState(() {
      _sourceLayout = scope.data.layout;
      _committedLayout = next;
    });
    if (next != scope.data.layout) scope.actions.onLayoutChanged(next);
  }

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, box) => _row(context, box.biggest));

  /// One pure calculation for both the committed row and its drag preview.
  ({
    double left,
    double history,
    double dock,
    bool leftOpen,
    bool historyOpen,
    bool canvasVisible,
  })
  _geometry(GenLayout layout, double w, bool keepHistory, bool hasDock) {
    var dock = layout.dockOpen && hasDock ? GenerationPage.dockWidth : 0.0;
    var leftOpen = layout.leftOpen;
    var left = leftOpen
        ? layout.leftWidth.clamp(GenLayout.minLeft, GenLayout.maxLeft)
        : GenerationPage.strip;
    var historyOpen = layout.historyOpen;
    var history = historyOpen
        ? layout.historyWidth.clamp(GenLayout.minHistory, GenLayout.maxHistory)
        : GenerationPage.strip;
    final minimumCanvas = keepHistory ? 160.0 : GenerationPage.minCanvas;
    if (keepHistory) {
      // The Agent has its own width budget. Preserve the user's history pane,
      // compacting the editor/dock only for this viewport (no settings writes).
      if (w - left - dock - history < minimumCanvas) dock = 0;
      if (leftOpen && w - left - history < minimumCanvas) {
        left = math.max(GenLayout.minLeft, w - history - minimumCanvas);
        if (w - left - history < minimumCanvas) {
          leftOpen = false;
          left = GenerationPage.strip;
        }
      }
      if (historyOpen) {
        history = math.min(
          history,
          math.max(GenLayout.minHistory, w - left - minimumCanvas),
        );
      }
    }
    // Without an Agent, retain the original page's responsive behavior.
    if (!keepHistory &&
        w - left - dock - history < minimumCanvas &&
        historyOpen) {
      historyOpen = false;
      history = GenerationPage.strip;
    }
    if (!keepHistory && w - left - dock - history < minimumCanvas && leftOpen) {
      left = math.max(GenLayout.minLeft, w - dock - history - minimumCanvas);
    }
    if (keepHistory && w < GenerationPage.strip + GenLayout.minHistory) {
      leftOpen = false;
      left = 0;
    }
    final canvasVisible =
        !keepHistory || w - left - dock - history >= minimumCanvas;
    return (
      left: left,
      history: history,
      dock: dock,
      leftOpen: leftOpen,
      historyOpen: historyOpen,
      canvasVisible: canvasVisible,
    );
  }

  Widget _row(BuildContext context, Size size) {
    final w = size.width;
    final scope = GenScope.of(context, GenAspect.layout);
    if (_sourceLayout != scope.data.layout) _committedLayout = null;
    final layout = _committedLayout ?? scope.data.layout;
    final actions = scope.actions;
    final keepHistory = scope.slots.preserveHistory;
    final minimumCanvas = keepHistory ? 160.0 : GenerationPage.minCanvas;
    final geometry = _geometry(
      layout,
      w,
      keepHistory,
      scope.slots.dock != null,
    );
    final (:left, :history, :dock, :leftOpen, :historyOpen, :canvasVisible) =
        geometry;
    double previewPosition(GenLayout next, {required bool isLeft}) {
      final g = _geometry(next, w, keepHistory, scope.slots.dock != null);
      return isLeft ? g.left : w - g.history;
    }

    return ChannelHostBackdropScope(
      active: scope.slots.panelBackdrop != null,
      child: Stack(
        children: [
          if (scope.slots.panelBackdrop case final backdrop?)
            Positioned.fill(
              child: IgnorePointer(
                child: Builder(
                  builder: (context) => backdrop(
                    context,
                    Rect.fromLTWH(
                      left + dock,
                      0,
                      keepHistory
                          ? math.max(minimumCanvas, w - left - dock - history)
                          : w - left - dock - history,
                      size.height,
                    ),
                    canvasVisible &&
                        GenScope.of(
                          context,
                          GenAspect.canvasWelcome,
                        ).data.canvas.showWelcome,
                  ),
                ),
              ),
            ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (layout.leftOpen)
              SizedBox(
                width: left,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Offstage(
                      offstage: !leftOpen,
                      child: ExcludeFocus(
                        excluding: !leftOpen,
                        child: OverflowBox(
                          alignment: Alignment.topLeft,
                          minWidth: leftOpen ? left : layout.leftWidth,
                          maxWidth: leftOpen ? left : layout.leftWidth,
                          child: GenLeftPanel(
                            width: leftOpen ? left : layout.leftWidth,
                          ),
                        ),
                      ),
                    ),
                    if (!leftOpen && left > 0)
                      _Strip(
                        key: const Key('gen-left-strip'),
                        glyph: GenGlyphs.editNote,
                        label: context.l10n.gen_params,
                        expandGlyph: UiGlyphs.chevronRight,
                        onExpand: () => actions.onLayoutChanged(
                          layout.copyWith(leftOpen: true),
                        ),
                        side: _StripSide.left,
                      ),
                  ],
                ),
              )
            else if (left > 0)
              _Strip(
                key: const Key('gen-left-strip'),
                glyph: GenGlyphs.editNote,
                label: context.l10n.gen_params,
                expandGlyph: UiGlyphs.chevronRight,
                onExpand: () =>
                    actions.onLayoutChanged(layout.copyWith(leftOpen: true)),
                side: _StripSide.left,
              ),
            if (dock > 0)
              Container(
                key: const Key('gen-dock'),
                width: dock,
                decoration: BoxDecoration(
                  border: Border(right: BorderSide(color: context.ui.line)),
                ),
                child: scope.slots.dock,
              ),
            Expanded(
              key: const Key('gen-canvas-host'),
              child: ClipRect(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final width = keepHistory
                        ? math.max(minimumCanvas, box.maxWidth)
                        : box.maxWidth;
                    return OverflowBox(
                      alignment: Alignment.topLeft,
                      minWidth: width,
                      maxWidth: width,
                      child: TickerMode(
                        enabled: canvasVisible,
                        child: Offstage(
                          offstage: !canvasVisible,
                          child: const GenCanvas(),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            if (historyOpen)
              GenHistoryPanel(width: history)
            else
              _Strip(
                key: const Key('gen-history-strip'),
                glyph: GenGlyphs.history,
                label: context.l10n.gen_history,
                count: scope.data.history.total,
                expandGlyph: UiGlyphs.chevronLeft,
                onExpand: () =>
                    actions.onLayoutChanged(layout.copyWith(historyOpen: true)),
                side: _StripSide.right,
              ),
          ],
        ),
        if (leftOpen)
          Positioned(
            left: left - 4,
            top: 0,
            bottom: 0,
            width: 8,
            child: _ResizeHandle(
              key: const Key('gen-left-resize'),
              onStart: () => _leftPreview.start(left, left),
              onDrag: (dx) => _leftPreview.move(
                dx,
                resolve: (v) => v.clamp(GenLayout.minLeft, GenLayout.maxLeft),
                position: (v) => previewPosition(
                  layout.copyWith(leftWidth: v),
                  isLeft: true,
                ),
              ),
              onCancel: _leftPreview.cancel,
              onEnd: () {
                final v = _leftPreview.finish();
                if (v != null) _commit(scope, layout.copyWith(leftWidth: v));
              },
            ),
          ),
        if (historyOpen)
          Positioned(
            right: history - 4,
            top: 0,
            bottom: 0,
            width: 8,
            child: _ResizeHandle(
              key: const Key('gen-history-resize'),
              onStart: () => _historyPreview.start(history, w - history),
              onDrag: (dx) => _historyPreview.move(
                -dx,
                resolve: (v) =>
                    v.clamp(GenLayout.minHistory, GenLayout.maxHistory),
                position: (v) => previewPosition(
                  layout.copyWith(historyWidth: v),
                  isLeft: false,
                ),
              ),
              onCancel: _historyPreview.cancel,
              onEnd: () {
                final v = _historyPreview.finish();
                if (v != null) _commit(scope, layout.copyWith(historyWidth: v));
              },
            ),
          ),
        DragPreviewDivider(
          key: const Key('gen-left-resize-preview'),
          controller: _leftPreview,
          color: context.ui.accent,
        ),
        DragPreviewDivider(
          key: const Key('gen-history-resize-preview'),
          controller: _historyPreview,
          color: context.ui.accent,
        ),
      ],
      ),
    );
  }
}

/// 左栏：顶栏胶囊 + 模块滚动区（参数抽屉盖在上面）+ 参数条 + 生成条。
class GenLeftPanel extends StatelessWidget {
  const GenLeftPanel({super.key, required this.width});
  final double width;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return GenPanelSurface(
      key: const Key('gen-left'),
      width: width,
      enabled:
          GenScope.of(context, GenAspect.layout).slots.panelBackdrop != null,
      border: Border(right: BorderSide(color: c.line)),
      child: const GenEditorColumn(),
    );
  }
}

/// 编辑列本体（画风探索页也用：中间插“随机变量”，底部换成它自己的生成条）。
class GenEditorColumn extends StatelessWidget {
  const GenEditorColumn({
    super.key,
    this.afterPrompt,
    this.bottom,
    this.showCount = true,
    this.collapsible = true,
  });

  /// 插在提示词模块下面（画风探索的“随机变量”）。
  final Widget? afterPrompt;

  /// 代替生成条（画风探索的“抽 N 张候选”）。
  final Widget? bottom;

  /// 图像模块里显示张数 / 重复（画风探索把张数挪到了生成条）。
  final bool showCount;

  /// 顶栏显示收起按钮。
  final bool collapsible;

  @override
  Widget build(BuildContext context) {
    final scope = GenScope.of(context, GenAspect.structure);
    final data = scope.data;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GenHeader(collapsible: collapsible),
        Expanded(
          child: GenParamDrawerHost(
            child: ClipRect(
              child: SingleChildScrollView(
                key: const Key('gen-left-scroll'),
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    const GenPromptModule(),
                    ?afterPrompt,
                    if (data.characters != null) const GenCharacterModule(),
                    const GenRefsModule(),
                    GenImageModule(showCount: showCount),
                  ],
                ),
              ),
            ),
          ),
        ),
        const GenParamStrip(),
        bottom ?? const GenGenerateBar(),
      ],
    );
  }
}

enum _StripSide { left, right }

/// 收起后的竖条：40 宽；展开钮 + 图标 + 竖排标题（+ 数量）。整条可点。
class _Strip extends StatelessWidget {
  const _Strip({
    super.key,
    required this.glyph,
    required this.label,
    required this.expandGlyph,
    required this.onExpand,
    required this.side,
    this.count,
  });

  final String glyph;
  final String label;
  final String expandGlyph;
  final VoidCallback onExpand;
  final _StripSide side;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final top =
        side == _StripSide.right &&
            GenScope.of(context, GenAspect.layout).slots.historyCaptionInset &&
            WindowChromeScope.activeOf(context)
        ? WindowChromeScope.heightOf(context)
        : 0.0;
    return GenPanelSurface(
      width: GenerationPage.strip,
      enabled:
          GenScope.of(context, GenAspect.layout).slots.panelBackdrop != null,
      border: side == _StripSide.left
          ? Border(right: BorderSide(color: c.line))
          : Border(left: BorderSide(color: c.line)),
      padding: EdgeInsets.only(top: top + 6),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onExpand,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Column(
            spacing: 10,
            children: [
              GenIb(
                glyph: expandGlyph,
                glyphSize: 14,
                onTap: onExpand,
                tooltip: context.l10n.gen_expand,
              ),
              UiGlyph(glyph, size: 16, color: c.muted),
              RotatedBox(
                quarterTurns: 1,
                child: Text(
                  label,
                  style: UiText.sans(
                    12.5,
                    weight: FontWeight.w600,
                    color: c.muted,
                  ),
                ),
              ),
              if (count != null && count! > 0) GenCount('$count'),
            ],
          ),
        ),
      ),
    );
  }
}

/// 栏边拖动条：8 宽，悬停 / 拖动时显示 2px 强调色线。
class _ResizeHandle extends StatefulWidget {
  const _ResizeHandle({
    super.key,
    required this.onDrag,
    required this.onEnd,
    required this.onStart,
    required this.onCancel,
  });
  final ValueChanged<double> onDrag;
  final VoidCallback onStart, onEnd, onCancel;

  @override
  State<_ResizeHandle> createState() => _ResizeHandleState();
}

class _ResizeHandleState extends State<_ResizeHandle> {
  var _hover = false;
  var _drag = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Listener(
      onPointerCancel: (_) => widget.onCancel(),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: (_) {
            setState(() => _drag = true);
            widget.onStart();
          },
          onHorizontalDragCancel: () {
            setState(() => _drag = false);
            widget.onCancel();
          },
          onHorizontalDragUpdate: (d) => widget.onDrag(d.delta.dx),
          onHorizontalDragEnd: (_) {
            setState(() => _drag = false);
            widget.onEnd();
          },
          child: Center(
            child: Container(
              width: 2,
              color: _hover || _drag
                  ? c.accent.withValues(alpha: .6)
                  : Colors.transparent,
            ),
          ),
        ),
      ),
    );
  }
}
