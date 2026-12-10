import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

/// 鼠标中键自动滚屏（Windows 浏览器标配体验，样式 C：无框纯粹双箭头）。
///
/// - **全站通用**：挂载于 `MaterialApp.scrollBehavior`（[StudioScrollBehavior]），
///   通过 `buildOverscrollIndicator` 覆盖全站所有垂直可滚动容器（即使显式关闭了 `scrollbars: false`）。
/// - **双模式无缝切换**：
///   1. **点按锁定**：短按中键并在死区（`14px`）内松手，锚点常驻原地，移动鼠标上下即可无极调速滚动；
///      再次点击任意鼠标键、滚动滚轮、按 `Esc` 或窗口失焦即刻退出（且吞掉退出点击不误触下方控件）。
///   2. **按住速拖**：按住中键拖出 `14px` 死区即开始滚动，松开中键立刻停止。
/// - **安全避让**：自动跳过无内容溢出、不可滚物理、水平滚动条及被 [MiddleClickAutoScrollScope] /
///   [MiddleClickAutoScroll.suppressPointer] 声明中键自用的画布（如生图大图画布与图片编辑器）。

const double kMiddleClickAutoScrollDeadzone = 14.0;
const double kMiddleClickAutoScrollBaseRate = 2.3;
const double kMiddleClickAutoScrollAccelRate = 0.018;
const double kMiddleClickAutoScrollMaxSpeed = 2400.0;

/// 根据鼠标相对锚点的纵向偏移量 `dy`（逻辑像素）计算目标滚屏速度（px/s）。
///
/// - `|dy| <= 14px` 位于防手抖死区内，返回 `0`；
/// - 超过死区后采用「线性起步 + 平方平滑加速」曲线，兼顾慢速逐行精读与长距离快速飞扫；
/// - 速度封顶在 `±2400 px/s`。
double computeMiddleClickAutoScrollVelocity(double dy) {
  final abs = dy.abs();
  if (abs <= kMiddleClickAutoScrollDeadzone) return 0.0;
  final eff = abs - kMiddleClickAutoScrollDeadzone;
  final speed = math.min(
    kMiddleClickAutoScrollMaxSpeed,
    eff * kMiddleClickAutoScrollBaseRate +
        eff * eff * kMiddleClickAutoScrollAccelRate,
  );
  return dy > 0 ? speed : -speed;
}

/// 声明子树是否允许触发鼠标中键自动滚屏（例如生图大图画布与图片编辑器自带中键拖拽平移）。
class MiddleClickAutoScrollScope extends StatelessWidget {
  const MiddleClickAutoScrollScope({
    super.key,
    required this.enabled,
    required this.child,
  });

  const MiddleClickAutoScrollScope.disabled({
    super.key,
    required this.child,
  }) : enabled = false;

  final bool enabled;
  final Widget child;

  static bool isEnabled(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_MiddleClickAutoScrollScopeData>();
    return scope?.enabled ?? true;
  }

  @override
  Widget build(BuildContext context) {
    Widget current = _MiddleClickAutoScrollScopeData(
      enabled: enabled,
      child: child,
    );
    if (!enabled) {
      // 阻止事件继续冒泡到外层 Scrollable 误触发自动滚屏
      current = Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          if (event.kind == PointerDeviceKind.mouse &&
              (event.buttons & kMiddleMouseButton) != 0) {
            MiddleClickAutoScroll.suppressPointer(event);
          }
        },
        child: current,
      );
    }
    return current;
  }
}

class _MiddleClickAutoScrollScopeData extends InheritedWidget {
  const _MiddleClickAutoScrollScopeData({
    required this.enabled,
    required super.child,
  });

  final bool enabled;

  @override
  bool updateShouldNotify(_MiddleClickAutoScrollScopeData oldWidget) =>
      oldWidget.enabled != enabled;
}

/// Studio 全局滚动行为：在保留默认桌面滚动体验的同时，为所有垂直可滚动视口注入中键自动滚屏。
class StudioScrollBehavior extends MaterialScrollBehavior {
  const StudioScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    final base = super.buildOverscrollIndicator(context, child, details);
    final isVertical =
        details.direction == AxisDirection.down ||
        details.direction == AxisDirection.up;
    if (!isVertical) return base;

    ScrollableState? scrollableState;
    if (context is StatefulElement && context.state is ScrollableState) {
      scrollableState = context.state as ScrollableState;
    }

    return _MiddleClickAutoScrollTrigger(
      axisDirection: details.direction,
      scrollableState: scrollableState,
      controller: details.controller,
      child: base,
    );
  }
}

/// 中键自动滚屏全局协调器（每个 Dart Isolate / 桌面窗口独占一个活动会话）。
class MiddleClickAutoScroll {
  MiddleClickAutoScroll._();

  static _AutoScrollSession? _activeSession;
  static PointerEvent? _claimedRootEvent;

  /// 当前是否正处于中键自动滚屏激活态。
  static bool get isActive => _activeSession != null;

  static PointerEvent _rootEventOf(PointerEvent event) =>
      event.original ?? event;

  /// 供自带中键拖拽平移的画布（如生图画布、图片编辑器）调用，标记本次中键按下事件已由画布消费。
  static void suppressPointer(PointerDownEvent event) {
    _claimedRootEvent = _rootEventOf(event);
  }

  /// 外部或测试强制停止当前自动滚屏会话。
  static void stop() {
    _activeSession?.dispose();
    _activeSession = null;
  }

  static bool _isEventClaimed(PointerDownEvent event) =>
      identical(_claimedRootEvent, _rootEventOf(event));

  static void _claimEvent(PointerDownEvent event) {
    _claimedRootEvent = _rootEventOf(event);
  }

  static void _startSession({
    required Object owner,
    required BuildContext context,
    required ScrollPosition? Function() resolvePosition,
    required AxisDirection axisDirection,
    required PointerDownEvent originEvent,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final position = resolvePosition();
    if (position == null || !_canScrollVertically(position)) return;

    stop();
    _claimEvent(originEvent);
    final brightness = Theme.of(context).brightness;
    final reducedMotion =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final session = _AutoScrollSession(
      owner: owner,
      overlay: overlay,
      resolvePosition: resolvePosition,
      axisDirection: axisDirection,
      originEvent: originEvent,
      dark: brightness == Brightness.dark,
      reducedMotion: reducedMotion,
      onEnded: () {
        if (identical(_activeSession?.owner, owner)) {
          _activeSession = null;
        }
      },
    );
    _activeSession = session;
    session.start();
  }

  static void _stopIfOwnedBy(Object owner) {
    if (identical(_activeSession?.owner, owner)) {
      stop();
    }
  }

  static bool _canScrollVertically(ScrollPosition position) {
    if (!position.hasContentDimensions || !position.hasViewportDimension) {
      return false;
    }
    if (position.maxScrollExtent <= position.minScrollExtent + 1.0) {
      return false;
    }
    if (!position.physics.shouldAcceptUserOffset(position)) {
      return false;
    }
    return true;
  }
}

class _MiddleClickAutoScrollTrigger extends StatefulWidget {
  const _MiddleClickAutoScrollTrigger({
    required this.axisDirection,
    required this.scrollableState,
    required this.controller,
    required this.child,
  });

  final AxisDirection axisDirection;
  final ScrollableState? scrollableState;
  final ScrollController? controller;
  final Widget child;

  @override
  State<_MiddleClickAutoScrollTrigger> createState() =>
      _MiddleClickAutoScrollTriggerState();
}

class _MiddleClickAutoScrollTriggerState
    extends State<_MiddleClickAutoScrollTrigger> {
  ScrollPosition? _resolvePosition() {
    final scrollable = widget.scrollableState;
    if (scrollable != null && scrollable.mounted) {
      return scrollable.position;
    }
    final controller = widget.controller;
    if (controller != null && controller.positions.length == 1) {
      return controller.position;
    }
    return null;
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.mouse ||
        event.buttons != kMiddleMouseButton) {
      return;
    }
    if (MiddleClickAutoScroll._isEventClaimed(event)) {
      return;
    }
    if (MiddleClickAutoScroll.isActive) {
      MiddleClickAutoScroll._claimEvent(event);
      MiddleClickAutoScroll.stop();
      return;
    }
    if (!MiddleClickAutoScrollScope.isEnabled(context)) {
      MiddleClickAutoScroll.suppressPointer(event);
      return;
    }
    final position = _resolvePosition();
    if (position == null ||
        !MiddleClickAutoScroll._canScrollVertically(position)) {
      // 未溢出或不可滚：不拦截，留给外层垂直 Scrollable 处理
      return;
    }
    MiddleClickAutoScroll._startSession(
      owner: this,
      context: context,
      resolvePosition: _resolvePosition,
      axisDirection: widget.axisDirection,
      originEvent: event,
    );
  }

  @override
  void dispose() {
    MiddleClickAutoScroll._stopIfOwnedBy(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handlePointerDown,
      child: widget.child,
    );
  }
}

class _AutoScrollSession with WidgetsBindingObserver {
  _AutoScrollSession({
    required this.owner,
    required this.overlay,
    required this.resolvePosition,
    required this.axisDirection,
    required PointerDownEvent originEvent,
    required this.dark,
    required this.reducedMotion,
    required this.onEnded,
  }) : _originRootEvent = MiddleClickAutoScroll._rootEventOf(originEvent),
       _originPointer = originEvent.pointer,
       _anchorLocal = _toOverlayLocal(overlay, originEvent.position),
       _pointerLocal = _toOverlayLocal(overlay, originEvent.position);

  final Object owner;
  final OverlayState overlay;
  final ScrollPosition? Function() resolvePosition;
  final AxisDirection axisDirection;
  final PointerEvent _originRootEvent;
  final int _originPointer;
  final bool dark;
  final bool reducedMotion;
  final VoidCallback onEnded;

  final Offset _anchorLocal;
  Offset _pointerLocal;
  bool _middleHeld = true;
  bool _draggedOutOfDeadzone = false;
  bool _entryInserted = false;
  bool _disposed = false;

  OverlayEntry? _overlayEntry;
  Ticker? _ticker;
  Duration? _lastElapsed;

  /// `-1` = 向上滚，`0` = 死区静止，`1` = 向下滚。
  final ValueNotifier<int> _directionNotifier = ValueNotifier<int>(0);

  static Offset _toOverlayLocal(OverlayState overlay, Offset globalPos) {
    final renderObject = overlay.context.findRenderObject();
    if (renderObject is RenderBox && renderObject.attached) {
      return renderObject.globalToLocal(globalPos);
    }
    return globalPos;
  }

  void start() {
    if (_disposed) return;

    _overlayEntry = OverlayEntry(
      builder: (_) {
        if (_disposed) return const SizedBox.shrink();
        return _AutoScrollOverlaySurface(
          anchorLocal: _anchorLocal,
          directionListenable: _directionNotifier,
          dark: dark,
          reducedMotion: reducedMotion,
          onPointerMoveOrHover: _updatePointerFromGlobal,
          onDismissClick: (event) {
            MiddleClickAutoScroll._claimEvent(event);
            _stop();
          },
          onWheelSignal: _stop,
        );
      },
    );
    overlay.insert(_overlayEntry!);
    _entryInserted = true;

    GestureBinding.instance.pointerRouter.addGlobalRoute(_handleGlobalPointer);
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    WidgetsBinding.instance.addObserver(this);

    _ticker = Ticker(_onTick)..start();
  }

  void _updatePointerFromGlobal(Offset globalPosition) {
    if (_disposed) return;
    _pointerLocal = _toOverlayLocal(overlay, globalPosition);
    if (_middleHeld &&
        (_pointerLocal.dy - _anchorLocal.dy).abs() >
            kMiddleClickAutoScrollDeadzone) {
      _draggedOutOfDeadzone = true;
    }
  }

  void _handleGlobalPointer(PointerEvent event) {
    if (_disposed) return;

    if (event is PointerMoveEvent || event is PointerHoverEvent) {
      _updatePointerFromGlobal(event.position);
      return;
    }
    if (event is PointerUpEvent) {
      if (event.pointer == _originPointer && _middleHeld) {
        _middleHeld = false;
        // 按住中键拖出死区后松手 → 速拖模式立刻退出；死区内短按松手 → 保持锚点锁定
        if (_draggedOutOfDeadzone) {
          _stop();
        }
      }
      return;
    }
    if (event is PointerDownEvent) {
      if (identical(
        MiddleClickAutoScroll._rootEventOf(event),
        _originRootEvent,
      )) {
        return;
      }
      MiddleClickAutoScroll._claimEvent(event);
      _stop();
      return;
    }
    if (event is PointerScrollEvent || event is PointerCancelEvent) {
      _stop();
    }
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (_disposed) return false;
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      _stop();
      return true;
    }
    return false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _stop();
    }
  }

  void _onTick(Duration elapsed) {
    if (_disposed) return;
    final prev = _lastElapsed;
    _lastElapsed = elapsed;
    if (prev == null) return;

    final dt = ((elapsed - prev).inMicroseconds / 1e6).clamp(0.0, 0.05);
    final dy = _pointerLocal.dy - _anchorLocal.dy;
    final velocity = computeMiddleClickAutoScrollVelocity(dy);

    final nextDir = velocity < 0 ? -1 : (velocity > 0 ? 1 : 0);
    if (_directionNotifier.value != nextDir) {
      _directionNotifier.value = nextDir;
    }

    if (velocity == 0.0 || dt <= 0.0) return;

    final position = resolvePosition();
    if (position == null ||
        !position.hasPixels ||
        !position.hasContentDimensions) {
      _stop();
      return;
    }

    final signedDelta =
        (axisDirection == AxisDirection.up ? -velocity : velocity) * dt;
    final target = (position.pixels + signedDelta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() > 0.01) {
      position.jumpTo(target);
    }
  }

  void _stop() {
    if (_disposed) return;
    dispose();
    onEnded();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;

    _ticker?.stop();
    _ticker?.dispose();
    _ticker = null;

    GestureBinding.instance.pointerRouter.removeGlobalRoute(
      _handleGlobalPointer,
    );
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    WidgetsBinding.instance.removeObserver(this);

    final entry = _overlayEntry;
    _overlayEntry = null;
    if (entry != null && _entryInserted) {
      _entryInserted = false;
      entry.remove();
    }
    _directionNotifier.dispose();
  }
}

/// 覆盖根 Overlay 的透明拦截层 + 样式 C 无框纯粹双箭头悬浮锚点。
class _AutoScrollOverlaySurface extends StatelessWidget {
  const _AutoScrollOverlaySurface({
    required this.anchorLocal,
    required this.directionListenable,
    required this.dark,
    required this.reducedMotion,
    required this.onPointerMoveOrHover,
    required this.onDismissClick,
    required this.onWheelSignal,
  });

  final Offset anchorLocal;
  final ValueNotifier<int> directionListenable;
  final bool dark;
  final bool reducedMotion;
  final ValueChanged<Offset> onPointerMoveOrHover;
  final ValueChanged<PointerDownEvent> onDismissClick;
  final VoidCallback onWheelSignal;

  static const double _reticleWidth = 26.0;
  static const double _reticleHeight = 32.0;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: ValueListenableBuilder<int>(
        valueListenable: directionListenable,
        builder: (context, direction, _) {
          final cursor = switch (direction) {
            < 0 => SystemMouseCursors.resizeUp,
            > 0 => SystemMouseCursors.resizeDown,
            _ => SystemMouseCursors.resizeUpDown,
          };
          return MouseRegion(
            opaque: true,
            cursor: cursor,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: onDismissClick,
              onPointerHover: (e) => onPointerMoveOrHover(e.position),
              onPointerMove: (e) => onPointerMoveOrHover(e.position),
              onPointerSignal: (e) {
                if (e is PointerScrollEvent) {
                  onWheelSignal();
                }
              },
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: anchorLocal.dx - _reticleWidth / 2,
                    top: anchorLocal.dy - _reticleHeight / 2,
                    width: _reticleWidth,
                    height: _reticleHeight,
                    child: IgnorePointer(
                      child: _StyleCAutoScrollReticle(
                        key: const Key('middle-click-autoscroll-reticle'),
                        direction: direction,
                        dark: dark,
                        reducedMotion: reducedMotion,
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
  }
}

/// 样式 C：无外框纯粹双箭头 + 中心微点（1:1 对齐定案原型）。
class _StyleCAutoScrollReticle extends StatelessWidget {
  const _StyleCAutoScrollReticle({
    super.key,
    required this.direction,
    required this.dark,
    required this.reducedMotion,
  });

  final int direction;
  final bool dark;
  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    final painter = CustomPaint(
      painter: _StyleCAutoScrollReticlePainter(
        direction: direction,
        dark: dark,
      ),
    );
    if (reducedMotion) return painter;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOutCubic,
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.scale(scale: 0.90 + 0.10 * t, child: child),
      ),
      child: painter,
    );
  }
}

class _StyleCAutoScrollReticlePainter extends CustomPainter {
  const _StyleCAutoScrollReticlePainter({
    required this.direction,
    required this.dark,
  });

  final int direction;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final baseInk = dark ? const Color(0xFFF4F4F7) : const Color(0xFF171717);
    final activeInk = dark ? const Color(0xFFFFFFFF) : const Color(0xFF111111);
    final shadowColor = dark
        ? const Color(0xB3000000)
        : const Color(0xEBFFFFFF);

    final upActive = direction < 0;
    final downActive = direction > 0;

    final upAlpha = upActive ? 1.0 : (downActive ? 0.24 : 0.72);
    final downAlpha = downActive ? 1.0 : (upActive ? 0.24 : 0.72);
    final dotAlpha = (upActive || downActive) ? 1.0 : 0.72;

    final upDy = upActive ? -1.6 : 0.0;
    final downDy = downActive ? 1.6 : 0.0;

    final upPath = Path()
      ..moveTo(9.0, 10.5 + upDy)
      ..lineTo(13.0, 6.2 + upDy)
      ..lineTo(17.0, 10.5 + upDy);
    final downPath = Path()
      ..moveTo(9.0, 21.5 + downDy)
      ..lineTo(13.0, 25.8 + downDy)
      ..lineTo(17.0, 21.5 + downDy);
    const dotCenter = Offset(13.0, 16.0);

    // 极轻背景反差微影：确保无外环箭头在纯黑正文、纯白书页、暗雾与彩图上均一眼清晰
    final shadowOffset = dark ? const Offset(0, 1.0) : const Offset(0, 0.5);
    final shadowStroke = Paint()
      ..color = shadowColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, dark ? 2.2 : 1.8);
    final shadowFill = Paint()
      ..color = shadowColor
      ..style = PaintingStyle.fill
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, dark ? 2.2 : 1.8);

    canvas.save();
    canvas.translate(shadowOffset.dx, shadowOffset.dy);
    if (upAlpha > 0.3) canvas.drawPath(upPath, shadowStroke);
    if (downAlpha > 0.3) canvas.drawPath(downPath, shadowStroke);
    canvas.drawCircle(dotCenter, 2.4, shadowFill);
    canvas.restore();

    final upPaint = Paint()
      ..color = (upActive ? activeInk : baseInk).withValues(alpha: upAlpha)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final downPaint = Paint()
      ..color = (downActive ? activeInk : baseInk).withValues(alpha: downAlpha)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final dotPaint = Paint()
      ..color = ((upActive || downActive) ? activeInk : baseInk).withValues(
        alpha: dotAlpha,
      )
      ..style = PaintingStyle.fill;

    canvas.drawPath(upPath, upPaint);
    canvas.drawCircle(dotCenter, 2.1, dotPaint);
    canvas.drawPath(downPath, downPaint);
  }

  @override
  bool shouldRepaint(covariant _StyleCAutoScrollReticlePainter old) =>
      old.direction != direction || old.dark != dark;
}
