import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/ui_colors.dart';

/// 冒险模式幕后过程 9 种语义状态（方案 A · 纯中性黑白动态线稿体系）。
enum AdventureTraceKind {
  thinking,
  search,
  tool,
  board,
  lore,
  stage,
  schedule,
  retry,
  done,
}

final _readOnlyBashRe = RegExp(
  r'(?:^|[;&|]\s*)(?:find|ls|dir|rg|grep|egrep|fgrep|cat|head|tail|pwd|tree|stat|wc|file)\b',
  caseSensitive: false,
);

/// 将单步工具调用映射为最贴切的动态状态图标类型。
AdventureTraceKind classifyAdventureToolKind(TextStoryToolStep step) {
  final raw = step.name.trim().toLowerCase();
  if (raw == 'board_agent' ||
      raw == 'story_board' ||
      raw.startsWith('board_')) {
    return AdventureTraceKind.board;
  }
  if (raw == 'lorebook_manage' || raw.startsWith('lorebook_')) {
    return AdventureTraceKind.lore;
  }
  if (raw == 'story_stage') {
    return AdventureTraceKind.stage;
  }
  if (raw == 'schedule_event') {
    return AdventureTraceKind.schedule;
  }
  if (raw == 'read' ||
      raw == 'grep' ||
      raw == 'find' ||
      raw == 'ls' ||
      raw == 'studio_search' ||
      raw == 'text_context' ||
      raw == 'persona_manage' ||
      raw == 'scenario_manage' ||
      raw == 'preset_manage' ||
      raw == 'story_blocks_manage') {
    return AdventureTraceKind.search;
  }
  if (raw == 'bash' || raw == 'powershell') {
    final probe = '${step.summary}\n${step.inputDetail}'.trim();
    if (probe.isNotEmpty && _readOnlyBashRe.hasMatch(probe)) {
      return AdventureTraceKind.search;
    }
    return AdventureTraceKind.tool;
  }
  return AdventureTraceKind.tool;
}

/// 24×24 统一骨相、1.7px 圆头等宽线稿的纯中性动态状态图标。
///
/// - 跟随主题黑白灰（默认取 `context.ui.ink`，可通过 [color] 覆盖）；
/// - 尊重系统减少动态效果设置（[MediaQuery.disableAnimationsOf]），自动定格清晰静帧；
/// - `done` 状态仅在从活跃态收束时轻弹一次（360ms），随后彻底静止零开销。
class AdventureTraceIcon extends StatefulWidget {
  const AdventureTraceIcon({
    super.key,
    required this.kind,
    this.size = 15,
    this.color,
    this.animate = true,
  });

  final AdventureTraceKind kind;
  final double size;
  final Color? color;
  final bool animate;

  @override
  State<AdventureTraceIcon> createState() => _AdventureTraceIconState();
}

class _AdventureTraceIconState extends State<AdventureTraceIcon>
    with TickerProviderStateMixin {
  AnimationController? _loop;
  AnimationController? _settle;
  bool _reduceMotion = false;

  bool get _shouldLoop =>
      widget.animate && !_reduceMotion && widget.kind != AdventureTraceKind.done;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextReduce = MediaQuery.disableAnimationsOf(context);
    if (nextReduce != _reduceMotion) {
      _reduceMotion = nextReduce;
    }
    _syncControllers(transitionedToDone: false);
  }

  @override
  void didUpdateWidget(covariant AdventureTraceIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    final transitionedToDone =
        oldWidget.kind != AdventureTraceKind.done &&
        widget.kind == AdventureTraceKind.done;
    if (oldWidget.kind != widget.kind || oldWidget.animate != widget.animate) {
      _syncControllers(transitionedToDone: transitionedToDone);
    }
  }

  void _syncControllers({required bool transitionedToDone}) {
    if (_shouldLoop) {
      _loop ??= AnimationController(
        vsync: this,
        duration: const Duration(seconds: 60),
      );
      if (!_loop!.isAnimating) {
        _loop!.repeat();
      }
      _settle?.stop();
    } else {
      _loop?.stop();
      if (widget.kind == AdventureTraceKind.done &&
          transitionedToDone &&
          widget.animate &&
          !_reduceMotion) {
        _settle ??= AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 360),
        );
        _settle!.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _loop?.dispose();
    _settle?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tint = widget.color ?? context.ui.ink;
    final listenable = _shouldLoop ? _loop : _settle;
    Widget paint() => CustomPaint(
      size: Size.square(widget.size),
      painter: _AdventureTraceIconPainter(
        kind: widget.kind,
        color: tint,
        elapsedSec: _shouldLoop ? (_loop?.value ?? 0.0) * 60.0 : null,
        settleT: _settle?.isAnimating == true ? _settle!.value : 1.0,
      ),
    );
    if (listenable == null) {
      return SizedBox.square(dimension: widget.size, child: paint());
    }
    return SizedBox.square(
      dimension: widget.size,
      child: AnimatedBuilder(animation: listenable, builder: (_, _) => paint()),
    );
  }
}

class _AdventureTraceIconPainter extends CustomPainter {
  const _AdventureTraceIconPainter({
    required this.kind,
    required this.color,
    required this.elapsedSec,
    required this.settleT,
  });

  final AdventureTraceKind kind;
  final Color color;
  final double? elapsedSec;
  final double settleT;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24.0, size.height / 24.0);
    final t = elapsedSec;
    switch (kind) {
      case AdventureTraceKind.thinking:
        _paintThinking(canvas, t);
      case AdventureTraceKind.search:
        _paintSearch(canvas, t);
      case AdventureTraceKind.tool:
        _paintTool(canvas, t);
      case AdventureTraceKind.board:
        _paintBoard(canvas, t);
      case AdventureTraceKind.lore:
        _paintLore(canvas, t);
      case AdventureTraceKind.stage:
        _paintStage(canvas, t);
      case AdventureTraceKind.schedule:
        _paintSchedule(canvas, t);
      case AdventureTraceKind.retry:
        _paintRetry(canvas, t);
      case AdventureTraceKind.done:
        _paintDone(canvas, settleT);
    }
    canvas.restore();
  }

  Paint _stroke(
    double width, {
    double opacity = 1.0,
    StrokeCap cap = StrokeCap.round,
    StrokeJoin join = StrokeJoin.round,
  }) => Paint()
    ..color = color.withValues(alpha: (color.a * opacity).clamp(0.0, 1.0))
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = cap
    ..strokeJoin = join
    ..isAntiAlias = true;

  Paint _fill({double opacity = 1.0}) => Paint()
    ..color = color.withValues(alpha: (color.a * opacity).clamp(0.0, 1.0))
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;

  static double _cosPulse(double t, double period) =>
      0.5 * (1.0 - math.cos(2.0 * math.pi * ((t % period) / period)));

  static double _smoothstep(double x) {
    final c = x.clamp(0.0, 1.0);
    return c * c * (3.0 - 2.0 * c);
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  // 1. THINKING: 星轨思绪
  void _paintThinking(Canvas canvas, double? t) {
    final orbitAngle = t == null ? 0.45 : 2.0 * math.pi * ((t % 3.8) / 3.8);
    final satAlpha = t == null ? 0.85 : _lerp(0.25, 0.95, _cosPulse(t, 1.9));
    final coreP = t == null ? 0.5 : _cosPulse(t, 2.4);
    final coreScale = _lerp(0.84, 1.06, coreP);
    final coreAngle = (math.pi / 4.0) * coreP;
    final coreAlpha = _lerp(0.72, 1.0, coreP);

    // Orbit ring + satellite
    canvas.save();
    canvas.translate(12, 12);
    canvas.rotate(orbitAngle);
    final dashPaint = _stroke(1.4, opacity: 0.16);
    const dashCount = 7;
    const step = (2.0 * math.pi) / dashCount;
    for (var i = 0; i < dashCount; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: 9),
        i * step,
        step * 0.42,
        false,
        dashPaint,
      );
    }
    canvas.drawCircle(const Offset(0, -9), 1.45, _fill(opacity: satAlpha));
    canvas.restore();

    // 4-point star core
    canvas.save();
    canvas.translate(12, 12);
    canvas.rotate(coreAngle);
    canvas.scale(coreScale);
    final star = Path()
      ..moveTo(0, -6.6)
      ..lineTo(1.55, -1.55)
      ..lineTo(6.6, 0)
      ..lineTo(1.55, 1.55)
      ..lineTo(0, 6.6)
      ..lineTo(-1.55, 1.55)
      ..lineTo(-6.6, 0)
      ..lineTo(-1.55, -1.55)
      ..close();
    canvas.drawPath(star, _stroke(1.65, opacity: coreAlpha));
    canvas.restore();
  }

  // 2. SEARCH: 镜面巡检
  void _paintSearch(Canvas canvas, double? t) {
    double dx = 0.0, dy = 0.0;
    if (t != null) {
      final p = (t % 2.6) / 2.6;
      if (p < 1 / 3) {
        final k = _smoothstep(p * 3.0);
        dx = _lerp(-0.7, 0.9, k);
        dy = _lerp(-0.5, -0.3, k);
      } else if (p < 2 / 3) {
        final k = _smoothstep((p - 1 / 3) * 3.0);
        dx = _lerp(0.9, 0.1, k);
        dy = _lerp(-0.3, 0.85, k);
      } else {
        final k = _smoothstep((p - 2 / 3) * 3.0);
        dx = _lerp(0.1, -0.7, k);
        dy = _lerp(0.85, -0.5, k);
      }
    }
    canvas.save();
    canvas.translate(dx, dy);
    canvas.drawCircle(const Offset(10.6, 10.6), 6.0, _stroke(1.7));
    canvas.drawLine(
      const Offset(15.1, 15.1),
      const Offset(19.6, 19.6),
      _stroke(1.8),
    );
    if (t != null) {
      final bp = (t % 1.8) / 1.8;
      final eased = Curves.easeInOutCubic.transform(bp);
      final shift = _lerp(-6.0, 6.0, eased);
      final beamAlpha = bp < 0.25
          ? _lerp(0.0, 0.55, bp / 0.25)
          : bp < 0.75
          ? 0.55
          : _lerp(0.55, 0.0, (bp - 0.75) / 0.25);
      canvas.save();
      canvas.clipPath(
        Path()..addOval(Rect.fromCircle(center: const Offset(10.6, 10.6), radius: 5.2)),
      );
      canvas.translate(shift, shift);
      canvas.drawLine(
        const Offset(6.0, 15.5),
        const Offset(15.5, 6.0),
        _stroke(1.5, opacity: beamAlpha),
      );
      canvas.restore();
    }
    canvas.restore();
  }

  // 3. TOOL / TERMINAL: 终端脉冲
  void _paintTool(Canvas canvas, double? t) {
    canvas.drawRRect(
      RRect.fromLTRBR(3, 4.5, 21, 19.5, const Radius.circular(3)),
      _stroke(1.65),
    );
    double chevDx = 0.0;
    double chevOp = 0.92;
    double curScale = 1.0;
    double curOp = 0.92;
    if (t != null) {
      final cp = (t % 1.7) / 1.7;
      if (cp < 0.30) {
        final k = _smoothstep(cp / 0.30);
        chevDx = _lerp(0.0, 1.1, k);
        chevOp = _lerp(0.72, 1.0, k);
      } else if (cp < 0.60) {
        final k = _smoothstep((cp - 0.30) / 0.30);
        chevDx = _lerp(1.1, 0.0, k);
        chevOp = _lerp(1.0, 0.85, k);
      } else {
        final k = _smoothstep((cp - 0.60) / 0.40);
        chevOp = _lerp(0.85, 0.72, k);
      }
      final kp = (t % 1.15) / 1.15;
      if (kp < 0.15) {
        curOp = 1.0;
        curScale = 1.0;
      } else if (kp < 0.50) {
        final k = _smoothstep((kp - 0.15) / 0.35);
        curOp = _lerp(1.0, 0.16, k);
        curScale = _lerp(1.0, 0.75, k);
      } else if (kp < 0.65) {
        curOp = 0.16;
        curScale = 0.75;
      } else {
        final k = _smoothstep((kp - 0.65) / 0.35);
        curOp = _lerp(0.16, 1.0, k);
        curScale = _lerp(0.75, 1.0, k);
      }
    }
    canvas.save();
    canvas.translate(chevDx, 0);
    final chev = Path()
      ..moveTo(7.5, 9.2)
      ..lineTo(10.8, 12.0)
      ..lineTo(7.5, 14.8);
    canvas.drawPath(chev, _stroke(1.7, opacity: chevOp));
    canvas.restore();

    canvas.save();
    canvas.translate(14.7, 14.8);
    canvas.scale(curScale, 1.0);
    canvas.drawLine(
      const Offset(-1.9, 0),
      const Offset(1.9, 0),
      _stroke(1.75, opacity: curOp),
    );
    canvas.restore();
  }

  // 4. BOARD: 活版拼装
  void _paintBoard(Canvas canvas, double? t) {
    final p = t == null ? -1.0 : (t % 2.1) / 2.1;
    double triWave(double start, double peak, double end) {
      if (p < 0) return 0.0;
      if (p < start || p > end) return 0.0;
      if (p <= peak) return _smoothstep((p - start) / (peak - start));
      return 1.0 - _smoothstep((p - peak) / (end - peak));
    }

    final wa = triWave(0.0, 0.22, 0.44);
    final wb = triWave(0.28, 0.52, 0.76);
    final wc = triWave(0.54, 0.78, 1.0);

    // Tile A (top wide)
    canvas.save();
    canvas.translate(0, -1.2 * wa);
    canvas.drawRRect(
      RRect.fromLTRBR(3.5, 4.0, 20.5, 9.2, const Radius.circular(1.6)),
      _stroke(1.65, opacity: p < 0 ? 0.95 : _lerp(0.68, 1.0, wa)),
    );
    canvas.restore();

    // Tile B (bottom left)
    canvas.save();
    canvas.translate(-0.8 * wb, 0.8 * wb);
    canvas.drawRRect(
      RRect.fromLTRBR(3.5, 11.6, 10.3, 20.0, const Radius.circular(1.6)),
      _stroke(1.65, opacity: p < 0 ? 0.85 : _lerp(0.65, 1.0, wb)),
    );
    canvas.restore();

    // Tile C (bottom right)
    canvas.save();
    canvas.translate(0.9 * wc, 0.8 * wc);
    canvas.drawRRect(
      RRect.fromLTRBR(12.7, 11.6, 20.5, 20.0, const Radius.circular(1.6)),
      _stroke(1.65, opacity: p < 0 ? 0.85 : _lerp(0.65, 1.0, wc)),
    );
    canvas.restore();
  }

  // 5. LORE: 书页轻翻
  void _paintLore(Canvas canvas, double? t) {
    final book = Path()
      ..moveTo(12, 6.4)
      ..cubicTo(10.3, 5.0, 7.4, 4.7, 4.2, 5.2)
      ..lineTo(4.2, 18.2)
      ..cubicTo(7.4, 17.7, 10.3, 18.0, 12.0, 19.4)
      ..cubicTo(13.7, 18.0, 16.6, 17.7, 19.8, 18.2)
      ..lineTo(19.8, 5.2)
      ..cubicTo(16.6, 4.7, 13.7, 5.0, 12.0, 6.4)
      ..close();
    canvas.drawPath(book, _stroke(1.65));
    canvas.drawLine(const Offset(12, 6.4), const Offset(12, 19.4), _stroke(1.5));

    // Flipping leaf
    double scaleX = 0.72;
    double skewY = -0.06;
    double alpha = 0.85;
    if (t != null) {
      final p = (t % 2.0) / 2.0;
      if (p < 0.45) {
        final k = _smoothstep(p / 0.45);
        scaleX = _lerp(1.0, 0.08, k);
        skewY = _lerp(0.0, -0.14, k);
        alpha = 0.95;
      } else if (p < 0.55) {
        final k = (p - 0.45) / 0.10;
        scaleX = _lerp(0.08, -0.08, k);
        skewY = _lerp(-0.14, 0.14, k);
        alpha = 0.95;
      } else if (p < 0.92) {
        final k = _smoothstep((p - 0.55) / 0.37);
        scaleX = _lerp(-0.08, -1.0, k);
        skewY = _lerp(0.14, 0.0, k);
        alpha = _lerp(0.95, 0.35, k);
      } else {
        final k = (p - 0.92) / 0.08;
        scaleX = -1.0;
        skewY = 0.0;
        alpha = _lerp(0.35, 0.0, k);
      }
    }
    if (alpha > 0.02) {
      canvas.save();
      canvas.translate(12, 12);
      canvas.transform(
        (Matrix4.identity()
              ..setEntry(0, 0, scaleX)
              ..setEntry(1, 0, skewY))
            .storage,
      );
      final leaf = Path()
        ..moveTo(0, -4.8)
        ..cubicTo(2.2, -5.6, 4.4, -5.5, 6.0, -5.1)
        ..lineTo(6.0, 4.6)
        ..cubicTo(4.4, 4.2, 2.2, 4.1, 0, 4.9)
        ..close();
      canvas.drawPath(leaf, _fill(opacity: 0.22 * alpha));
      canvas.drawPath(leaf, _stroke(1.2, opacity: alpha));
      canvas.restore();
    }
  }

  // 6. STAGE: 叠幕移景
  void _paintStage(Canvas canvas, double? t) {
    final p = t == null ? 0.35 : _cosPulse(t, 2.0);
    // Top layer
    canvas.save();
    canvas.translate(0, -1.8 * p);
    final top = Path()
      ..moveTo(12, 4.2)
      ..lineTo(20, 8.2)
      ..lineTo(12, 12.2)
      ..lineTo(4, 8.2)
      ..close();
    canvas.drawPath(top, _stroke(1.65, opacity: 1.0));
    canvas.restore();

    // Mid layer
    canvas.save();
    canvas.translate(0, 0.2 * p);
    final mid = Path()
      ..moveTo(4, 12.2)
      ..lineTo(12, 16.2)
      ..lineTo(20, 12.2);
    canvas.drawPath(mid, _stroke(1.65, opacity: _lerp(0.68, 0.92, p)));
    canvas.restore();

    // Bottom layer
    canvas.save();
    canvas.translate(0, 1.7 * p);
    final bot = Path()
      ..moveTo(4, 16.2)
      ..lineTo(12, 20.2)
      ..lineTo(20, 16.2);
    canvas.drawPath(bot, _stroke(1.65, opacity: _lerp(0.45, 0.78, p)));
    canvas.restore();
  }

  // 7. SCHEDULE: 钟针微步
  void _paintSchedule(Canvas canvas, double? t) {
    canvas.drawCircle(const Offset(12, 12), 8.2, _stroke(1.65));
    canvas.drawLine(
      const Offset(12, 12),
      const Offset(15.4, 13.8),
      _stroke(1.5, opacity: 0.45),
    );
    double deg = 0.0;
    if (t != null) {
      final p = (t % 3.6) / 3.6;
      final stepIdx = (p * 4.0).floor().clamp(0, 3);
      final local = (p * 4.0) - stepIdx;
      final base = stepIdx * 90.0;
      if (local < 0.80) {
        final k = Curves.easeOutCubic.transform(local / 0.80);
        deg = base + 94.0 * k;
      } else {
        final k = _smoothstep((local - 0.80) / 0.20);
        deg = base + _lerp(94.0, 90.0, k);
      }
    }
    canvas.save();
    canvas.translate(12, 12);
    canvas.rotate(deg * math.pi / 180.0);
    canvas.drawLine(Offset.zero, const Offset(0, -4.8), _stroke(1.75));
    canvas.restore();
    canvas.drawCircle(const Offset(12, 12), 1.2, _fill());
  }

  // 8. RETRY: 双弧回环
  void _paintRetry(Canvas canvas, double? t) {
    double deg = 0.0;
    if (t != null) {
      final p = (t % 1.9) / 1.9;
      if (p < 0.65) {
        deg = _lerp(0.0, 385.0, Curves.easeInOutCubic.transform(p / 0.65));
      } else if (p < 0.82) {
        deg = _lerp(385.0, 356.0, _smoothstep((p - 0.65) / 0.17));
      } else {
        deg = _lerp(356.0, 360.0, _smoothstep((p - 0.82) / 0.18));
      }
    }
    canvas.save();
    canvas.translate(12, 12);
    canvas.rotate(deg * math.pi / 180.0);
    canvas.translate(-12, -12);

    final rect = Rect.fromCircle(center: const Offset(12, 12), radius: 6.8);
    // Upper arc (starts around 202° -> sweeps ~116°)
    canvas.drawArc(
      rect,
      202.0 * math.pi / 180.0,
      116.0 * math.pi / 180.0,
      false,
      _stroke(1.7),
    );
    final arrowTop = Path()
      ..moveTo(15.4, 7.7)
      ..lineTo(18.1, 7.7)
      ..lineTo(18.1, 5.0);
    canvas.drawPath(arrowTop, _stroke(1.65));

    // Lower arc (starts around 22° -> sweeps ~116°, lighter opacity)
    canvas.drawArc(
      rect,
      22.0 * math.pi / 180.0,
      116.0 * math.pi / 180.0,
      false,
      _stroke(1.7, opacity: 0.58),
    );
    final arrowBot = Path()
      ..moveTo(8.6, 16.3)
      ..lineTo(5.9, 16.3)
      ..lineTo(5.9, 19.0);
    canvas.drawPath(arrowBot, _stroke(1.65, opacity: 0.58));
    canvas.restore();
  }

  // 9. DONE: 静止休止符（45° 空心细菱点，收束轻弹一次后彻底静止）
  void _paintDone(Canvas canvas, double s) {
    double scale = 1.0;
    double angle = 0.0;
    double alpha = 1.0;
    if (s < 1.0) {
      if (s < 0.60) {
        final k = Curves.easeOutCubic.transform(s / 0.60);
        scale = _lerp(1.32, 0.94, k);
        angle = _lerp(math.pi / 4.0, 0.0, k);
        alpha = _lerp(0.30, 1.0, k);
      } else {
        final k = _smoothstep((s - 0.60) / 0.40);
        scale = _lerp(0.94, 1.0, k);
      }
    }
    canvas.save();
    canvas.translate(12, 12);
    canvas.rotate(angle);
    canvas.scale(scale);
    final diamond = Path()
      ..moveTo(0, -5.2)
      ..lineTo(5.2, 0)
      ..lineTo(0, 5.2)
      ..lineTo(-5.2, 0)
      ..close();
    canvas.drawPath(diamond, _stroke(1.6, opacity: alpha));
    canvas.drawCircle(Offset.zero, 1.4, _fill(opacity: alpha));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AdventureTraceIconPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.color != color ||
      oldDelegate.elapsedSec != elapsedSec ||
      oldDelegate.settleT != settleT;
}
