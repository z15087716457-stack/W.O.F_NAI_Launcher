import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_text.dart';
import 'gen_size_arcs.dart';

class GenSizePopover extends StatefulWidget {
  const GenSizePopover({
    super.key,
    required this.arcs,
    required this.current,
    required this.display,
    required this.snap,
    required this.onSnap,
    required this.onPreview,
    required this.onCommit,
    required this.onClose,
    required this.autofocus,
  });
  final GenSizeArcs arcs;
  final ArcSize current, display;
  final bool snap, autofocus;
  final VoidCallback onSnap, onClose;
  final ValueChanged<ArcSize?> onPreview;
  final ValueChanged<ArcSize> onCommit;

  @override
  State<GenSizePopover> createState() => _GenSizePopoverState();
}

class _GenSizePopoverState extends State<GenSizePopover>
    with SingleTickerProviderStateMixin {
  final _focus = FocusNode();
  late final Ticker _ticker;
  int? _pointer;
  Offset _delta = Offset.zero, _start = Offset.zero, _last = Offset.zero;
  ArcSize? _pending;
  bool _alt = false;
  bool _hoverCorner = false;
  double _side = 0;

  // 方案 A 丝滑跟手与柔和落格状态（极坐标渲染，按需运行 Ticker，静止时 0 开销）
  int? _bandIdx;
  int? _ratioIdx;
  double? _visR, _visAngle;
  double? _targetR, _targetAngle;
  double? _settleFromR, _settleFromAngle, _settleToR, _settleToAngle;
  Duration? _settleStart, _lastTick;
  static const _settleDurationMs = 120.0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void didUpdateWidget(covariant GenSizePopover old) {
    super.didUpdateWidget(old);
    final changed = old.arcs != widget.arcs || old.current != widget.current;
    if (changed) {
      if (_pointer != null) {
        // 拖动期间外部刷新报价或尺寸时立即取消旧拖动，防止松手提交过时预览。
        _pointer = null;
        _pending = null;
        _alt = false;
        _bandIdx = null;
        _ratioIdx = null;
        _clearVisualMotion();
      } else if (_side > 0) {
        final goal = widget.arcs.corner(widget.display, _side);
        final alreadyTargetingGoal =
            _settleToR != null &&
            _settleToAngle != null &&
            (_settleToR! - goal.distance).abs() < 0.25 &&
            (_settleToAngle! - goal.direction).abs() < 0.002;
        if (!alreadyTargetingGoal) {
          _animateSettleTo(goal.distance, goal.direction);
        }
      }
    }
  }

  @override
  void dispose() {
    // 指针抬起时，Flutter 仍会把事件交给按下时命中的旧 Listener。
    // 重新报价、换尺寸或关闭弹层后，旧拖动不得再提交。
    _pointer = null;
    _pending = null;
    _ticker.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _reduceAnimations =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  void _ensureTicker() {
    if (_reduceAnimations) return;
    if (!_ticker.isActive) {
      _lastTick = null;
      _ticker.start();
    }
  }

  void _stopTicker() {
    if (_ticker.isActive) _ticker.stop();
    _lastTick = null;
  }

  void _clearVisualMotion() {
    _stopTicker();
    _visR = null;
    _visAngle = null;
    _targetR = null;
    _targetAngle = null;
    _settleFromR = null;
    _settleFromAngle = null;
    _settleToR = null;
    _settleToAngle = null;
    _settleStart = null;
  }

  void _animateSettleTo(double toR, double toAngle) {
    if (_reduceAnimations || _visR == null || _visAngle == null) {
      _clearVisualMotion();
      return;
    }
    if ((_visR! - toR).abs() < 0.25 && (_visAngle! - toAngle).abs() < 0.002) {
      _clearVisualMotion();
      return;
    }
    _targetR = null;
    _targetAngle = null;
    _settleFromR = _visR;
    _settleFromAngle = _visAngle;
    _settleToR = toR;
    _settleToAngle = toAngle;
    _settleStart = null;
    _ensureTicker();
  }

  void _onTick(Duration elapsed) {
    if (!mounted) {
      _stopTicker();
      return;
    }
    final dtMs = _lastTick == null
        ? 16.67
        : ((elapsed - _lastTick!).inMicroseconds / 1000.0).clamp(1.0, 50.0);
    _lastTick = elapsed;

    if (_pointer != null && _targetR != null && _targetAngle != null) {
      final curR = _visR ?? _targetR!;
      final curA = _visAngle ?? _targetAngle!;
      // 帧率无关指数阻尼：切向近乎零延迟跟手，径向换轨如棘轮般顺滑过渡。
      final frames = dtMs / 16.67;
      final rFactor = 1 - math.pow(1 - 0.36, frames).toDouble();
      final aFactor = 1 - math.pow(1 - 0.62, frames).toDouble();
      var nextR = curR + (_targetR! - curR) * rFactor;
      var nextA = curA + (_targetAngle! - curA) * aFactor;
      final rDone = (_targetR! - nextR).abs() < 0.2;
      final aDone = (_targetAngle! - nextA).abs() < 0.0015;
      if (rDone) nextR = _targetR!;
      if (aDone) nextA = _targetAngle!;
      setState(() {
        _visR = nextR;
        _visAngle = nextA;
      });
      if (rDone && aDone) _stopTicker();
      return;
    }

    if (_settleFromR != null &&
        _settleFromAngle != null &&
        _settleToR != null &&
        _settleToAngle != null) {
      _settleStart ??= elapsed;
      final t =
          ((elapsed - _settleStart!).inMicroseconds /
                  1000.0 /
                  _settleDurationMs)
              .clamp(0.0, 1.0);
      final ease = 1 - math.pow(1 - t, 3).toDouble();
      setState(() {
        _visR = _settleFromR! + (_settleToR! - _settleFromR!) * ease;
        _visAngle =
            _settleFromAngle! + (_settleToAngle! - _settleFromAngle!) * ease;
      });
      if (t >= 1.0) {
        setState(_clearVisualMotion);
      }
      return;
    }

    _stopTicker();
  }

  Offset _currentCorner() {
    if (_visR != null && _visAngle != null) {
      return Offset.fromDirection(_visAngle!, _visR!);
    }
    return widget.arcs.corner(widget.display, _side);
  }

  double _cornerHitRadius(ui.PointerDeviceKind kind) =>
      kind == ui.PointerDeviceKind.touch ? 24.0 : 18.0;

  void _updateHover(Offset position, ui.PointerDeviceKind kind) {
    final hit =
        (position - _currentCorner()).distance <= _cornerHitRadius(kind);
    if (hit != _hoverCorner) {
      setState(() => _hoverCorner = hit);
    }
  }

  void _update(Offset position) {
    _last = position;
    if (_pending == null &&
        (position - _start).distance < 2 &&
        _delta != Offset.zero) {
      return;
    }
    final step = widget.arcs.dragStep(
      _pending ?? widget.current,
      position - _delta,
      _side,
      ArcHandle.corner,
      snap: widget.snap && !_alt,
      lockedBandIndex: _bandIdx,
      lockedRatioIndex: _ratioIdx,
    );
    _bandIdx = step.bandIndex;
    final ratioChanged = _ratioIdx != step.ratioIndex;
    _ratioIdx = step.ratioIndex;

    final sizeChanged = step.size != _pending;
    if (sizeChanged) {
      _pending = step.size;
      widget.onPreview(step.size);
    }

    if (_reduceAnimations) {
      _visR = step.radiusPx;
      _visAngle = step.angle;
      _targetR = null;
      _targetAngle = null;
      if (!sizeChanged) setState(() {});
      return;
    }

    _settleFromR = null;
    _settleToR = null;
    _settleStart = null;
    final initialR = _visR;
    final initialA = _visAngle;
    _targetR = step.radiusPx;
    _targetAngle = step.angle;
    if (initialR == null || initialA == null) {
      _visR = step.radiusPx;
      _visAngle = step.angle;
      if (!sizeChanged) setState(() {});
    } else {
      // 拖动时同步启动追随 Ticker；若尺寸未变但指针在连续移动，也刷新画板。
      _ensureTicker();
      if (!sizeChanged || ratioChanged) setState(() {});
    }
  }

  void _down(PointerDownEvent e) {
    if (_pointer != null || e.buttons != kPrimaryButton) return;
    final p = e.localPosition;
    final corner = _currentCorner();
    final d = p - corner;
    // 仅允许按住右下角控制点拖拽，画板空白区域点击不触发跳点或修改尺寸。
    if (d.distance > _cornerHitRadius(e.kind)) return;
    _focus.requestFocus();
    _pointer = e.pointer;
    _alt = HardwareKeyboard.instance.isAltPressed;
    _start = _last = p;
    _visR = corner.distance;
    _visAngle = corner.direction;
    _settleFromR = null;
    _settleToR = null;
    _settleStart = null;
    _delta = d;
    _bandIdx = widget.arcs.bandIndexFor(widget.current);
    _ratioIdx = null;
    setState(() => _hoverCorner = true);
  }

  void _finish({bool cancel = false}) {
    final next = _pending;
    _pointer = null;
    _pending = null;
    _alt = false;
    _bandIdx = null;
    _ratioIdx = null;
    if (cancel || next == null) {
      final goal = widget.arcs.corner(widget.current, _side);
      _animateSettleTo(goal.distance, goal.direction);
      widget.onPreview(null);
      setState(() {});
    } else {
      final goal = widget.arcs.corner(next, _side);
      _animateSettleTo(goal.distance, goal.direction);
      widget.onCommit(next);
      setState(() {});
    }
  }

  void _commitAnimated(ArcSize next) {
    if (_side > 0 && !_reduceAnimations) {
      final start = _currentCorner();
      _visR = start.distance;
      _visAngle = start.direction;
      final goal = widget.arcs.corner(next, _side);
      _animateSettleTo(goal.distance, goal.direction);
    }
    widget.onCommit(next);
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.altLeft ||
        key == LogicalKeyboardKey.altRight) {
      if (_pointer == null) return KeyEventResult.ignored;
      final nextAlt = event is! KeyUpEvent;
      if (nextAlt == _alt) return KeyEventResult.handled;
      setState(() => _alt = nextAlt);
      _update(_last);
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.escape) {
      if (_pointer != null) {
        _finish(cancel: true);
      } else {
        widget.onClose();
      }
      return KeyEventResult.handled;
    }
    if (_pointer != null || !node.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }
    final s = widget.current;
    final (dx, dy) = switch (key) {
      LogicalKeyboardKey.arrowUp => (0, -64),
      LogicalKeyboardKey.arrowDown => (0, 64),
      LogicalKeyboardKey.arrowLeft => (-64, 0),
      LogicalKeyboardKey.arrowRight => (64, 0),
      _ => (0, 0),
    };
    if (dx == 0 && dy == 0) return KeyEventResult.ignored;
    final next = (width: s.width + dx, height: s.height + dy, cap: null);
    if (next.width >= 64 &&
        next.width <= 4096 &&
        next.height >= 64 &&
        next.height <= 4096 &&
        widget.arcs.quote(next) >= 0) {
      _commitAnimated(next);
    }
    return KeyEventResult.handled;
  }

  Widget _button(
    String id,
    String text,
    VoidCallback? action, {
    bool selected = false,
    Color? color,
    Widget? icon,
  }) {
    final c = context.ui;
    final ink = action == null
        ? c.faint
        : color ?? (selected ? c.accent : c.muted);
    return Semantics(
      key: Key('gen-arc-$id'),
      button: true,
      selected: selected,
      enabled: action != null,
      child: Focus(
        canRequestFocus: action != null,
        onKeyEvent: (_, e) {
          if (e is KeyDownEvent &&
              action != null &&
              (e.logicalKey == LogicalKeyboardKey.enter ||
                  e.logicalKey == LogicalKeyboardKey.space)) {
            action();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: UiPressable(
          onTap: action,
          builder: (ctx, hover) => Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: hover || Focus.of(ctx).hasPrimaryFocus
                  ? c.ink.withValues(alpha: c.dark ? .08 : .06)
                  : null,
              borderRadius: BorderRadius.circular(5),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  ?icon,
                  Text(
                    text,
                    style: UiText.sans(
                      11.5,
                      color: ink,
                      weight: selected ? FontWeight.w600 : FontWeight.w400,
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

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n, arcs = widget.arcs;
    final frosted = !MediaQuery.highContrastOf(context);
    final s = widget.display, info = arcs.pricing;
    final magnetic = widget.snap && !_alt;
    final labels = [
      info.model,
      '${l.gen_steps} ${info.steps}',
      if (info.opus) 'Opus',
    ];
    return UiPopoverSurface(
      key: const Key('gen-size-popover'),
      frosted: true,
      padding: const EdgeInsets.fromLTRB(18, 7, 10, 9),
      child: Focus(
        focusNode: _focus,
        autofocus: widget.autofocus,
        onKeyEvent: _key,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 28,
              child: Row(
                spacing: 6,
                children: [
                  Expanded(
                    child: Text(
                      labels.join('  ·  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(12, color: c.muted),
                    ),
                  ),
                  Tooltip(
                    message: l.gen_sizeArcTip,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 56,
                        maxWidth: 82,
                      ),
                      child: _button(
                        'snap',
                        l.gen_sizeSnap,
                        widget.onSnap,
                        selected: magnetic,
                        icon: UiGlyph(
                          'M4 4h4v9a4 4 0 0 0 8 0V4h4v9a8 8 0 0 1-16 0ZM4 8h4m8 0h4',
                          color: magnetic ? c.accent : c.muted,
                          size: 15,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            LayoutBuilder(
              builder: (context, box) {
                final side = box.maxWidth - 26;
                if (_pointer == null &&
                    _side > 0 &&
                    (_side - side).abs() > 0.5) {
                  _clearVisualMotion();
                }
                _side = side;
                final ceiling = arcs.ceiling(s);
                final current = arcs.bands
                    .where((b) => b.area >= (s.cap ?? arcs.areaOf(s)))
                    .firstOrNull;
                final gap = arcs.bands.length < 2
                    ? 44.0
                    : math.min(
                        44.0,
                        side * (arcs.bands[1].radius - arcs.bands[0].radius),
                      );
                final visualCorner = _visR != null && _visAngle != null
                    ? Offset.fromDirection(_visAngle!, _visR!)
                    : null;
                return SizedBox(
                  height: box.maxWidth + 32,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: 0,
                        top: 0,
                        height: 28,
                        width: side * arcs.bands.first.radius - gap / 2 - 2,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              l.gen_sizeBudget,
                              style: UiText.sans(11.5, color: c.muted),
                            ),
                          ),
                        ),
                      ),
                      for (final b in arcs.bands)
                        Positioned(
                          left: side * b.radius - gap / 2,
                          top: 0,
                          width: gap,
                          height: 28,
                          child: _button(
                            'budget-${b.cost}',
                            '${b.cost}',
                            () => _commitAnimated(arcs.onBand(s, b)),
                            selected: current == b,
                            color: b.cost == 0 ? c.ok : null,
                          ),
                        ),
                      Positioned(
                        left: 0,
                        top: 32,
                        width: box.maxWidth,
                        height: box.maxWidth,
                        child: Semantics(
                          label: l.gen_sizeArcTip,
                          value: '${s.width} × ${s.height}',
                          child: MouseRegion(
                            key: const Key('gen-arc-cursor'),
                            cursor: _pointer != null
                                ? SystemMouseCursors.none
                                : _hoverCorner
                                ? SystemMouseCursors.grab
                                : SystemMouseCursors.basic,
                            onHover: (e) {
                              if (_pointer == null) {
                                _updateHover(e.localPosition, e.kind);
                              }
                            },
                            onExit: (_) {
                              if (_hoverCorner) {
                                setState(() => _hoverCorner = false);
                              }
                            },
                            child: Listener(
                              key: const Key('gen-arc-board'),
                              behavior: HitTestBehavior.opaque,
                              onPointerDown: _down,
                              onPointerMove: (e) {
                                if (_pointer == e.pointer) {
                                  _update(e.localPosition);
                                }
                              },
                              onPointerCancel: (e) {
                                if (_pointer == e.pointer) {
                                  _hoverCorner = false;
                                  _finish(cancel: true);
                                }
                              },
                              onPointerUp: (e) {
                                if (_pointer == e.pointer) {
                                  _hoverCorner =
                                      (e.localPosition - _currentCorner())
                                          .distance <=
                                      _cornerHitRadius(e.kind);
                                  _finish();
                                }
                              },
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  painter: _ArcPainter(
                                    arcs: arcs,
                                    selection: s,
                                    visualCorner: visualCorner,
                                    snappedRatioIndex: _ratioIdx,
                                    colors: c,
                                    frosted: frosted,
                                    active: current,
                                    hovering: _hoverCorner,
                                    dragging: _pointer != null,
                                    side: side,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      for (final (i, ratio) in GenSizeArcs.ratios.indexed)
                        _ratioButton(i, ratio, ceiling, side),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _ratioButton(int i, ArcRatio ratio, int ceiling, double side) {
    final (x, y) = ratio;
    final s = widget.display;
    final point = Offset.fromDirection(math.atan2(y, x), side + 30);
    final w = x < 10 && y < 10 ? 25.0 : 32.0;
    final exact = widget.arcs.exact(ratio, ceiling);
    return Positioned(
      left:
          point.dx -
          w / 2 -
          (i == 6
              ? 8
              : i == 5
              ? 4
              : 0),
      top:
          32 +
          point.dy -
          11 -
          (i == 0
              ? 5
              : i == 4
              ? 7
              : i == 1
              ? 1
              : 0),
      width: w,
      height: 22,
      child: _button(
        'ratio-$x-$y',
        '$x:$y',
        exact == null ? null : () => _commitAnimated(exact),
        selected: s.width * y == s.height * x || _ratioIdx == i,
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  _ArcPainter({
    required this.arcs,
    required this.selection,
    required this.visualCorner,
    required this.snappedRatioIndex,
    required this.colors,
    required this.frosted,
    required this.side,
    required this.active,
    required this.hovering,
    required this.dragging,
  });
  final GenSizeArcs arcs;
  final ArcSize selection;
  final Offset? visualCorner;
  final int? snappedRatioIndex;
  final UiColors colors;
  final bool frosted;
  final ArcBand? active;
  final bool hovering;
  final bool dragging;
  final double side;

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors, s = selection;
    final corner = visualCorner ?? arcs.corner(s, side);
    final rect = Offset.zero & Size(corner.dx, corner.dy);
    final compact = rect.width < 62 || rect.height < 32;
    final center = compact ? Offset(side - 17, side - 8) : rect.center;
    final details =
        dragging && (compact || rect.width >= 81 && rect.height >= 50);
    final exact = s.width.gcd(s.height);
    String text = '${s.width ~/ exact} : ${s.height ~/ exact}';
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final circle = Rect.fromCircle(center: Offset.zero, radius: side);
    final sectorAlpha = frosted ? (c.dark ? .14 : .10) : .64;
    canvas.drawArc(
      circle,
      0,
      math.pi / 2,
      true,
      Paint()..color = c.bg.withValues(alpha: sectorAlpha),
    );
    canvas.drawPoints(
      ui.PointMode.points,
      [
        for (double x = 5; x < side; x += 10)
          for (double y = 5; y * y + x * x < side * side; y += 10) Offset(x, y),
      ],
      Paint()
        ..color = c.ink.withValues(alpha: frosted ? (c.dark ? .16 : .18) : .14)
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round,
    );
    for (final (i, (x, y)) in GenSizeArcs.ratios.indexed) {
      final angle = math.atan2(y, x);
      final near =
          snappedRatioIndex == i || (angle - corner.direction).abs() < .019;
      if (near) {
        text = "${x * s.height == y * s.width ? '' : '≈ '}$x : $y";
      }
      canvas.drawLine(
        Offset.fromDirection(angle, side + 4),
        Offset.fromDirection(angle, side + 10),
        stroke
          ..color = near ? c.accent : c.faint
          ..strokeWidth = near ? 1.4 : 1,
      );
    }
    canvas.save();
    if (!compact) {
      final cut = Rect.fromCenter(
        center: center,
        width: details ? 74 : math.min(rect.width - 6, text.length * 7 + 11.0),
        height: details ? 42 : 22,
      );
      canvas.clipRect(cut, clipOp: ui.ClipOp.difference);
    }
    for (final band in arcs.bands) {
      final r = side * band.radius, theta = math.atan(band.area / 4096);
      final line = band.cost == 0
          ? c.ok
          : band == active
          ? c.accent
          : c.ink.withValues(alpha: frosted ? (c.dark ? .30 : .26) : .27);
      canvas.drawLine(
        Offset(r, 0),
        Offset.fromDirection(theta, r),
        stroke
          ..color = c.line
          ..strokeWidth = .8,
      );
      canvas.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: r),
        theta,
        math.pi / 2 - 2 * theta,
        false,
        stroke
          ..color = line
          ..strokeWidth = band.area == s.cap
              ? 2.1
              : band == active
              ? 1.5
              : 1.05,
      );
    }
    canvas.restore();
    final ray = Offset.fromDirection(corner.direction);
    for (double at = corner.distance + 13; at < side; at += 6) {
      canvas.drawLine(
        ray * at,
        ray * (at + 2),
        stroke
          ..color = c.accent.withValues(alpha: .65)
          ..strokeWidth = 1,
      );
    }
    final frame = RRect.fromRectAndRadius(rect, const Radius.circular(3));
    canvas.drawRRect(
      frame,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            c.accent.withValues(alpha: frosted ? .09 : .07),
            c.accent.withValues(alpha: frosted ? .21 : .17),
          ],
        ).createShader(rect),
    );
    canvas.drawRRect(
      frame,
      stroke
        ..color = c.accent
        ..strokeWidth = 1.45,
    );
    if (!details && rect.width > 88 && rect.height > 68) {
      stroke
        ..color = c.accent.withValues(alpha: .23)
        ..strokeWidth = .9;
      for (final part in [1 / 3, 2 / 3]) {
        canvas.drawLine(
          Offset(rect.width * part, 0),
          Offset(rect.width * part, rect.height),
          stroke,
        );
        canvas.drawLine(
          Offset(0, rect.height * part),
          Offset(rect.width, rect.height * part),
          stroke,
        );
      }
    }
    final ink = Color.lerp(c.accent, c.ink, c.dark ? .48 : .24)!;
    void label(String value, double dy, double font, Color color) {
      final painter = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: value,
          style: UiText.sans(font, color: color, weight: FontWeight.w600),
        ),
      )..layout();
      painter.paint(
        canvas,
        center + Offset(0, dy) - painter.size.center(Offset.zero),
      );
      painter.dispose();
    }

    label(text, details ? -10 : 0, 13, ink);
    if (details) {
      final q = arcs.quote(s);
      label(q < 0 ? '—' : '$q Anlas', 10, 11.5, q == 0 ? c.ok : ink);
    }
    canvas.drawCircle(
      corner,
      dragging
          ? 14.5
          : hovering
          ? 13.5
          : 12,
      Paint()
        ..color = c.accent.withValues(
          alpha: snappedRatioIndex != null || dragging
              ? .34
              : hovering
              ? .30
              : .22,
        ),
    );
    canvas.drawCircle(corner, 6.5, Paint()..color = c.accent);
    canvas.drawCircle(
      corner,
      6.5,
      stroke
        ..color = Color.lerp(c.accent, c.dark ? c.ink : c.raised, .94)!
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_ArcPainter old) =>
      old.arcs != arcs ||
      old.selection != selection ||
      old.visualCorner != visualCorner ||
      old.snappedRatioIndex != snappedRatioIndex ||
      old.frosted != frosted ||
      old.hovering != hovering ||
      old.dragging != dragging ||
      old.side != side ||
      old.colors != colors;
}
