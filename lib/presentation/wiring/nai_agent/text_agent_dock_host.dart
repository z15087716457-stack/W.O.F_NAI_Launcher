import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/nai_agent/panel_layout.dart';
import '../../providers/nai_agent/nai_text_agent_provider.dart';
import '../../providers/nai_agent/text_scene_forge_session_provider.dart';
import '../../screens/generation/widgets/resize_handle.dart';
import '../../ui/kit/ui_scale.dart';
import '../../widgets/common/drag_preview_divider.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import 'text_agent_wiring.dart';

/// 文本工坊专用的最右侧可拖拽 Text Agent 抽屉宿主（对齐生图页 `NaiAgentGenerationHost`）：
/// - 接入 `textAgentWindowControllerProvider`，展开时优先通过原生窗口通道自动向右扩容、关闭时恢复；
/// - 始终保持 `widget.child` 位于稳定父节点，避免切换时卸载重建 `TextStudioView` 及打断小水滴点击动画；
/// - 展开与收起均带平滑揭示动画（280ms / 220ms）；
/// - 宽度限制在 `340–640px`（默认 `420px`），拖拽结束后持久化至 `text-agent-data/settings.json`；
/// - 未展开前不挂载 `TextAgentWiring`，避免未开启时拉起子进程。
class TextAgentDockHost extends ConsumerStatefulWidget {
  const TextAgentDockHost({
    super.key,
    required this.child,
    this.overlayHandle = false,
  });

  final bool overlayHandle;

  final Widget child;

  static const double minWidth = 340.0;
  static const double maxWidth = 640.0;
  static const double defaultWidth = 420.0;

  @override
  ConsumerState<TextAgentDockHost> createState() => _TextAgentDockHostState();
}

class _TextAgentDockHostState extends ConsumerState<TextAgentDockHost>
    with SingleTickerProviderStateMixin {
  AnimationController? _revealController;
  AnimationController get _reveal => _revealController ??= AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    reverseDuration: const Duration(milliseconds: 220),
  );

  bool _expanded = false;
  bool _opened = false;
  bool _wasNative = false;
  bool _waitingNativeSurface = false;
  double _closedWidth = 0;
  ({double viewport, double width})? _openDock;
  ({double target, double shrink, double width})? _closingDock;
  double? _dragWidth;
  final _preview = DragPreviewController();

  double _resolveWidth(double available, double preferred) {
    final maxAllowed = math.min(
      TextAgentDockHost.maxWidth,
      math.max(TextAgentDockHost.minWidth, available - 520.0),
    );
    final base = preferred.isFinite && preferred >= TextAgentDockHost.minWidth
        ? preferred
        : TextAgentDockHost.defaultWidth;
    return base
        .clamp(math.min(TextAgentDockHost.minWidth, maxAllowed), maxAllowed)
        .toDouble();
  }

  void _commitWidth(double width) {
    final rounded = width.roundToDouble();
    if (ref.exists(textAgentControllerProvider)) {
      unawaited(
        ref
            .read(textAgentControllerProvider)
            .updateSettings({'panelWidth': rounded})
            .catchError((Object _) {}),
      );
    }
  }

  @override
  void dispose() {
    _preview.dispose();
    _revealController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final window = ref.watch(textAgentWindowControllerProvider);
    final persistedExpanded = ref.watch(textAgentDockExpandedProvider);
    final expanded = window.presentationExpanded ?? persistedExpanded;
    final storedWidth = ref
        .watch(textAgentUiPreferencesProvider)
        .settings
        .panelWidth;
    final chrome = context
        .dependOnInheritedWidgetOfExactType<WindowChromeScope>();
    final rawScale = UiScale.factorOf(context);
    final uiScale = rawScale.isFinite && rawScale > 0 ? rawScale : 1.0;
    final viewport = MediaQuery.sizeOf(context).width;
    final reduced = MediaQuery.disableAnimationsOf(context);

    if (_wasNative &&
        !window.nativeReveal &&
        _waitingNativeSurface &&
        expanded &&
        !reduced) {
      _reveal.forward(from: 0);
    }

    if (expanded != _expanded) {
      _expanded = expanded;
      _opened |= expanded;
      final open = _openDock;
      _openDock = null;
      final shrink = window.closingShrink == null
          ? null
          : window.closingShrink! / uiScale;
      _closingDock = !expanded && open != null && shrink != null && shrink > 0
          ? (target: open.viewport - shrink, shrink: shrink, width: open.width)
          : null;
      if (_closingDock != null) {
        _reveal.value = 1;
      } else if (reduced || window.nativeReveal) {
        _reveal.value = expanded ? 1 : 0;
      } else if (expanded) {
        _reveal.forward();
      } else {
        _reveal.reverse();
      }
    } else if (reduced && _reveal.isAnimating) {
      _reveal.value = expanded ? 1 : 0;
    }

    _wasNative = window.nativeReveal;
    double? closingFraction;
    if (_closingDock case final closing?) {
      if (viewport <= closing.target + 1) {
        _closingDock = null;
        _reveal.value = 0;
      } else if (window.closingShrink == null) {
        _closingDock = null;
        if (reduced) {
          _reveal.value = 0;
        } else {
          _reveal.reverse();
        }
      } else {
        closingFraction = ((viewport - closing.target) / closing.shrink).clamp(
          0.0,
          1.0,
        );
      }
    }
    final closingWidth = _closingDock?.width;

    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (!expanded && closingFraction == null && !_reveal.isAnimating) {
            _closedWidth = constraints.maxWidth;
          }
          final effectiveWidth = _resolveWidth(
            constraints.maxWidth,
            _dragWidth ?? storedWidth,
          );
          final openingGrowth = window.openingGrowth / uiScale;
          final waitingForSurface =
              _wasNative &&
              expanded &&
              openingGrowth > 0 &&
              _closedWidth > 0 &&
              constraints.maxWidth < _closedWidth + openingGrowth - 2;
          _waitingNativeSurface = waitingForSurface;
          if (expanded && !waitingForSurface) {
            _openDock = (viewport: viewport, width: effectiveWidth);
          }
          final dockWidth = closingWidth ?? effectiveWidth;
          final totalDockWidth = dockWidth + AgentPanelLayout.handle;
          // 保持原生窗口扩展尺寸不变。写作模式把原先留给把手的宽度并入资料员面板。
          double boundary(double width) =>
              constraints.maxWidth -
              width -
              (widget.overlayHandle
                  ? AgentPanelLayout.handle
                  : AgentPanelLayout.handle / 2);
          void start() =>
              _preview.start(effectiveWidth, boundary(effectiveWidth));
          void move(double dx) => _preview.move(
            -dx,
            resolve: (v) => _resolveWidth(constraints.maxWidth, v),
            position: boundary,
          );
          void finish() {
            final preferred = _preview.finish();
            if (preferred == null) return;
            setState(() => _dragWidth = preferred);
            _commitWidth(preferred);
          }

          return AnimatedBuilder(
            animation: _reveal,
            // 始终保持 widget.child 处于同一父节点下，展开/收起不触发重挂载，
            // 保证 TextStudioView 状态与小水滴 AgentToggleButton 动画完整流畅。
            child: chrome == null
                ? widget.child
                : WindowChromeScope(
                    enabled:
                        chrome.enabled && !expanded && closingFraction == null,
                    draggable: chrome.draggable,
                    extraWidth: chrome.extraWidth,
                    captionHeight: chrome.captionHeight,
                    child: widget.child,
                  ),
            builder: (context, child) {
              final fraction = waitingForSurface
                  ? 0.0
                  : closingFraction ??
                        Curves.easeOutCubic.transform(_reveal.value);
              return Stack(
                fit: StackFit.expand,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: child!),
                      SizedBox(
                        key: const Key('text-agent-reveal'),
                        width: totalDockWidth * fraction,
                        child: ClipRect(
                          child: OverflowBox(
                            alignment: Alignment.centerLeft,
                            minWidth: totalDockWidth,
                            maxWidth: totalDockWidth,
                            child: Offstage(
                              offstage: fraction == 0,
                              child: TickerMode(
                                enabled: expanded,
                                child: ExcludeFocus(
                                  excluding: !expanded,
                                  child: IgnorePointer(
                                    ignoring: !expanded,
                                    child: _opened
                                        ? Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              if (!widget.overlayHandle)
                                                ResizeHandle(
                                                  key: const Key(
                                                    'text-agent-resize',
                                                  ),
                                                  width:
                                                      AgentPanelLayout.handle,
                                                  onDragStart: start,
                                                  onDrag: move,
                                                  onDragCancel: _preview.cancel,
                                                  onDragEnd: finish,
                                                ),
                                              SizedBox(
                                                key: const Key(
                                                  'text-agent-dock',
                                                ),
                                                width: widget.overlayHandle
                                                    ? totalDockWidth
                                                    : dockWidth,
                                                child: ClipRect(
                                                  child: DecoratedBox(
                                                    position: DecorationPosition
                                                        .foreground,
                                                    decoration: BoxDecoration(
                                                      border: Border(
                                                        left: BorderSide(
                                                          color: Theme.of(
                                                            context,
                                                          ).colorScheme.outlineVariant,
                                                        ),
                                                      ),
                                                    ),
                                                    child: RepaintBoundary(
                                                      child: TextAgentWiring(
                                                        onClose: () {
                                                          ref
                                                              .read(
                                                                textSceneForgeTargetProvider
                                                                    .notifier,
                                                              )
                                                              .state = null;
                                                          unawaited(
                                                            ref
                                                                .read(
                                                                  textAgentWindowControllerProvider,
                                                                )
                                                                .close(),
                                                          );
                                                        },
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          )
                                        : const SizedBox.shrink(),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (widget.overlayHandle && expanded && fraction == 1)
                    ValueListenableBuilder<double?>(
                      valueListenable: _preview,
                      builder: (context, position, _) => Positioned(
                        left: (position ?? boundary(dockWidth)) - 6,
                        top: 0,
                        bottom: 0,
                        width: 12,
                        child: _FloatingGrip(
                          key: const Key('text-agent-resize'),
                          dragging: position != null,
                          onStart: start,
                          onMove: move,
                          onEnd: finish,
                          onCancel: _preview.cancel,
                        ),
                      ),
                    ),
                  DragPreviewDivider(
                    key: const Key('text-agent-resize-preview'),
                    controller: _preview,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _FloatingGrip extends StatefulWidget {
  const _FloatingGrip({
    super.key,
    required this.dragging,
    required this.onStart,
    required this.onMove,
    required this.onEnd,
    required this.onCancel,
  });

  final bool dragging;
  final VoidCallback onStart, onEnd, onCancel;
  final ValueChanged<double> onMove;

  @override
  State<_FloatingGrip> createState() => _FloatingGripState();
}

class _FloatingGripState extends State<_FloatingGrip> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (_) => widget.onStart(),
        onHorizontalDragUpdate: (e) => widget.onMove(e.delta.dx),
        onHorizontalDragEnd: (_) => widget.onEnd(),
        onHorizontalDragCancel: widget.onCancel,
        child: Center(
          child: AnimatedOpacity(
            opacity: widget.dragging || _hover ? 1 : 0,
            duration: const Duration(milliseconds: 100),
            child: Container(
              key: const Key('writing-resize-grip'),
              width: 2,
              height: 24,
              decoration: BoxDecoration(
                color: colors.onSurfaceVariant.withValues(alpha: .7),
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
