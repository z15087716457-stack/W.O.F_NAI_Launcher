import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/app_visibility_scope.dart';
import '../kit/ui_colors.dart';
import 'text_studio_stage_ui.dart';

const _kAmbientFxShaderAsset = 'shaders/text_studio/canvas_ambient_fx.frag';

ui.FragmentProgram? _cachedAmbientShaderProgram;
Future<ui.FragmentProgram?>? _ambientShaderLoading;
bool _ambientShaderFailed = false;

Future<ui.FragmentProgram?> _ensureAmbientShaderProgram() {
  if (_cachedAmbientShaderProgram != null) {
    return Future<ui.FragmentProgram?>.value(_cachedAmbientShaderProgram);
  }
  if (_ambientShaderFailed) {
    return Future<ui.FragmentProgram?>.value(null);
  }
  return _ambientShaderLoading ??= ui.FragmentProgram.fromAsset(
    _kAmbientFxShaderAsset,
  )
      .then<ui.FragmentProgram?>((prog) {
        _cachedAmbientShaderProgram = prog;
        return prog;
      })
      .catchError((Object _) {
        _ambientShaderFailed = true;
        return null;
      })
      .whenComplete(() {
        _ambientShaderLoading = null;
      });
}

bool _usesAmbientShader(TextStageBgFx fx) =>
    fx == TextStageBgFx.mist ||
    fx == TextStageBgFx.vignette ||
    fx == TextStageBgFx.embers;

/// `#12` 主对话画布 GM 可控背景氛围特效层 + 一次性瞬发演出容器：
/// - 底层 `IgnorePointer` 纯 Canvas 渲染（暗角 / 冷雾 / 余烬 / 细雨 / 飘雪 / 信号雪花），
///   严格控制透明度与边缘分布，绝不遮挡或降低正文对比度；
/// - 完整接入 `AppVisibilityScope` + `TickerMode` + `reducedMotion` + `Aa` 总开关，
///   失焦、切页或设为 `none` 时 0 帧刷新 0 CPU；
/// - 瞬发演出（`flash` / `quake` / `heartbeat`）单次播放 0.5–0.95s 后自动归静。
class TextStoryCanvasFxStage extends StatefulWidget {
  const TextStoryCanvasFxStage({
    super.key,
    required this.storyId,
    required this.stageState,
    required this.enabled,
    this.pulseEvent,
    this.backdropLayer,
    required this.child,
  });

  final String storyId;
  final TextStoryStageState stageState;
  final bool enabled;
  final TextStoryStagePulseEvent? pulseEvent;
  final Widget? backdropLayer;
  final Widget child;

  @override
  State<TextStoryCanvasFxStage> createState() => _TextStoryCanvasFxStageState();
}

class _TextStoryCanvasFxStageState extends State<TextStoryCanvasFxStage>
    with TickerProviderStateMixin {
  AnimationController? _ambientCtrl;
  AnimationController? _pulseCtrl;
  ui.FragmentProgram? _ambientShaderProgram = _cachedAmbientShaderProgram;
  TextStagePulseFx? _activePulse;
  String _activePulseTone = '';
  int _lastPulseSeq = -1;

  bool get _hasAmbient => widget.enabled && widget.stageState.hasBgFx;

  @override
  void initState() {
    super.initState();
    _lastPulseSeq = widget.pulseEvent?.sequence ?? -1;
    _syncAmbientController();
    _ensureShaderIfNeeded();
  }

  @override
  void didUpdateWidget(covariant TextStoryCanvasFxStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled ||
        oldWidget.stageState.bgFx != widget.stageState.bgFx) {
      _syncAmbientController();
      _ensureShaderIfNeeded();
    }
    final ev = widget.pulseEvent;
    if (ev != null &&
        ev.storyId == widget.storyId &&
        ev.sequence != _lastPulseSeq) {
      _lastPulseSeq = ev.sequence;
      if (widget.enabled) {
        _firePulse(ev.kind, ev.tone);
      }
    }
  }

  void _syncAmbientController() {
    if (_hasAmbient) {
      _ambientCtrl ??= AnimationController(
        vsync: this,
        duration: const Duration(seconds: 24),
      );
    } else {
      _ambientCtrl?.dispose();
      _ambientCtrl = null;
    }
  }

  void _ensureShaderIfNeeded({bool force = false}) {
    if (_ambientShaderProgram != null) return;
    if (!force &&
        (!_hasAmbient || !_usesAmbientShader(widget.stageState.bgFx))) {
      return;
    }
    _ensureAmbientShaderProgram().then((prog) {
      if (!mounted || prog == null || _ambientShaderProgram == prog) return;
      setState(() => _ambientShaderProgram = prog);
    });
  }

  void _firePulse(TextStagePulseFx kind, String tone) {
    if (kind != TextStagePulseFx.quake) {
      _ensureShaderIfNeeded(force: true);
    }
    final duration = switch (kind) {
      TextStagePulseFx.flash => const Duration(milliseconds: 560),
      TextStagePulseFx.quake => const Duration(milliseconds: 480),
      TextStagePulseFx.heartbeat => const Duration(milliseconds: 940),
    };
    _pulseCtrl?.dispose();
    final ctrl = AnimationController(vsync: this, duration: duration);
    _pulseCtrl = ctrl;
    setState(() {
      _activePulse = kind;
      _activePulseTone = tone;
    });
    ctrl.forward().whenComplete(() {
      if (!mounted || !identical(_pulseCtrl, ctrl)) return;
      ctrl.dispose();
      _pulseCtrl = null;
      setState(() => _activePulse = null);
    });
  }

  @override
  void dispose() {
    _ambientCtrl?.dispose();
    _pulseCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final visible =
        (AppVisibilityScope.maybeOf(context)?.value ?? true) &&
        TickerMode.valuesOf(context).enabled;
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final shouldAnimateAmbient = _hasAmbient && visible && !reduced;

    if (_ambientCtrl != null) {
      if (shouldAnimateAmbient && !_ambientCtrl!.isAnimating) {
        _ambientCtrl!.repeat();
      } else if (!shouldAnimateAmbient && _ambientCtrl!.isAnimating) {
        _ambientCtrl!.stop();
      }
    }

    if (!_hasAmbient && _activePulse == null) {
      if (widget.backdropLayer == null) {
        return widget.child;
      }
      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(child: widget.backdropLayer!),
            widget.child,
          ],
        ),
      );
    }

    final baseTone = widget.stageState.bgTone.isNotEmpty
        ? resolveStageColor(c, widget.stageState.bgTone, deepenInLight: false)
        : switch (widget.stageState.bgFx) {
            TextStageBgFx.embers => const Color(0xFFDC2626),
            TextStageBgFx.vignette => const Color(0xFFDC2626),
            TextStageBgFx.mist => const Color(0xFF6EA8FE),
            TextStageBgFx.rain => const Color(0xFF94A3B8),
            TextStageBgFx.snow => const Color(0xFFCBD5E1),
            TextStageBgFx.staticNoise => const Color(0xFF3B82F6),
            TextStageBgFx.none => c.accent,
          };

    final ambientLayer = !_hasAmbient
        ? null
        : Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                key: Key(
                  'text-studio-canvas-fx-${widget.stageState.bgFx.wireName}',
                ),
                child: _ambientCtrl != null
                    ? AnimatedBuilder(
                        animation: _ambientCtrl!,
                        builder: (_, _) => CustomPaint(
                          painter: _CanvasAmbientFxPainter(
                            fx: widget.stageState.bgFx,
                            tone: baseTone,
                            intensity: widget.stageState.bgIntensity,
                            dark: c.dark,
                            phase: _ambientCtrl!.value,
                            shaderProgram: _ambientShaderProgram,
                          ),
                        ),
                      )
                    : CustomPaint(
                        painter: _CanvasAmbientFxPainter(
                          fx: widget.stageState.bgFx,
                          tone: baseTone,
                          intensity: widget.stageState.bgIntensity,
                          dark: c.dark,
                          phase: 0.25,
                          shaderProgram: _ambientShaderProgram,
                        ),
                      ),
              ),
            ),
          );

    final pulseCtrl = _pulseCtrl;
    final activePulse = reduced ? null : _activePulse;
    final pulseTone = _activePulseTone.isNotEmpty
        ? resolveStageColor(c, _activePulseTone, deepenInLight: false)
        : baseTone;

    Widget content = Stack(
      fit: StackFit.expand,
      children: [
        if (widget.backdropLayer != null)
          Positioned.fill(child: widget.backdropLayer!),
        if (ambientLayer != null) ambientLayer,
        widget.child,
        if (activePulse != null &&
            activePulse != TextStagePulseFx.quake &&
            pulseCtrl != null)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                key: Key('text-studio-canvas-pulse-${activePulse.name}'),
                animation: pulseCtrl,
                builder: (_, _) => CustomPaint(
                  painter: _CanvasPulseOverlayPainter(
                    kind: activePulse,
                    tone: pulseTone,
                    progress: pulseCtrl.value,
                    dark: c.dark,
                    shaderProgram: _ambientShaderProgram,
                  ),
                ),
              ),
            ),
          ),
      ],
    );

    if (activePulse == TextStagePulseFx.quake && pulseCtrl != null) {
      content = AnimatedBuilder(
        key: const Key('text-studio-canvas-pulse-quake'),
        animation: pulseCtrl,
        builder: (_, child) {
          final p = pulseCtrl.value;
          final decay = 1.0 - p;
          final dx = math.sin(p * math.pi * 10) * 5.0 * decay;
          final dy = math.cos(p * math.pi * 8) * 2.5 * decay;
          return Transform.translate(offset: Offset(dx, dy), child: child);
        },
        child: content,
      );
    }

    return ClipRect(child: content);
  }
}

class _CanvasAmbientFxPainter extends CustomPainter {
  const _CanvasAmbientFxPainter({
    required this.fx,
    required this.tone,
    required this.intensity,
    required this.dark,
    required this.phase,
    this.shaderProgram,
  });

  final TextStageBgFx fx;
  final Color tone;
  final TextStageBgIntensity intensity;
  final bool dark;
  final double phase;
  final ui.FragmentProgram? shaderProgram;

  static double _hash(int seed) {
    final x = math.sin(seed * 12.9898 + 78.233) * 43758.5453;
    return x - x.floorToDouble();
  }

  bool _paintWithShader(
    Canvas canvas,
    Size size, {
    required double mode,
    required double alpha,
  }) {
    final prog = shaderProgram;
    if (prog == null) return false;
    final shader = prog.fragmentShader()
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, phase)
      ..setFloat(3, tone.r)
      ..setFloat(4, tone.g)
      ..setFloat(5, tone.b)
      ..setFloat(6, alpha)
      ..setFloat(7, mode)
      ..setFloat(8, dark ? 1.0 : 0.0);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
    return true;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || fx == TextStageBgFx.none) return;
    final w = size.width;
    final h = size.height;
    final t = phase * 24.0; // seconds over 24s cycle
    final intFactor = switch (intensity) {
      TextStageBgIntensity.low => 0.62,
      TextStageBgIntensity.mid => 1.0,
      TextStageBgIntensity.high => 1.45,
    };
    final themeCap = dark ? 1.0 : 0.72;

    switch (fx) {
      case TextStageBgFx.none:
        return;

      case TextStageBgFx.vignette:
        final breathe = 0.78 + 0.22 * math.sin(phase * math.pi * 8);
        final edgeAlpha = (0.24 * intFactor * themeCap * breathe).clamp(
          0.0,
          0.42,
        );
        if (_paintWithShader(canvas, size, mode: 1.0, alpha: edgeAlpha)) {
          break;
        }
        // Shader 未就绪时的无损降级回退：按画布宽高比绘真椭圆暗角
        canvas.save();
        canvas.translate(w * 0.5, h * 0.49);
        canvas.scale(w / math.max(h, 1.0), 1.0);
        final r = h * 0.74;
        final circle = Rect.fromCircle(center: Offset.zero, radius: r);
        final paint = Paint()
          ..shader = RadialGradient(
            colors: [
              tone.withValues(alpha: 0.0),
              tone.withValues(alpha: edgeAlpha * 0.18),
              tone.withValues(alpha: edgeAlpha * 0.54),
              tone.withValues(alpha: edgeAlpha),
            ],
            stops: const [0.36, 0.58, 0.80, 1.0],
          ).createShader(circle);
        canvas.drawRect(
          Rect.fromCenter(center: Offset.zero, width: h * 1.1, height: h * 1.1),
          paint,
        );
        canvas.restore();

      case TextStageBgFx.mist:
        final alpha = (0.14 * intFactor * themeCap).clamp(0.0, 0.26);
        if (_paintWithShader(canvas, size, mode: 0.0, alpha: alpha)) {
          break;
        }
        // Shader 未就绪时的优雅回退（平滑高斯多段 stops 缓解折线马赫带）
        for (var i = 0; i < 3; i++) {
          final cx =
              w * (0.25 + i * 0.28) +
              math.sin(phase * math.pi * 2 * (1 + i * 0.5) + i * 2.0) *
                  (w * 0.14);
          final cy =
              h * (0.86 - i * 0.12) +
              math.cos(phase * math.pi * 2 + i * 1.0) * 24.0;
          final rad = math.max(w, h) * (0.42 + i * 0.08);
          final rect = Rect.fromCircle(center: Offset(cx, cy), radius: rad);
          final paint = Paint()
            ..shader = RadialGradient(
              colors: [
                tone.withValues(alpha: alpha),
                tone.withValues(alpha: alpha * 0.72),
                tone.withValues(alpha: alpha * 0.36),
                tone.withValues(alpha: alpha * 0.10),
                tone.withValues(alpha: 0.0),
              ],
              stops: const [0.0, 0.26, 0.54, 0.78, 1.0],
            ).createShader(rect);
          canvas.drawRect(Offset.zero & size, paint);
        }

      case TextStageBgFx.embers:
        // Subtle warm/crimson underglow along lower edge (dithered shader with fallback)
        final underAlpha = (0.14 * intFactor * themeCap).clamp(0.0, 0.24);
        if (!_paintWithShader(canvas, size, mode: 2.0, alpha: underAlpha)) {
          final underRect = Rect.fromLTWH(0, h * 0.48, w, h * 0.52);
          final underPaint = Paint()
            ..shader = LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [
                tone.withValues(alpha: underAlpha),
                tone.withValues(alpha: underAlpha * 0.42),
                tone.withValues(alpha: 0.0),
              ],
              stops: const [0.0, 0.48, 1.0],
            ).createShader(underRect);
          canvas.drawRect(underRect, underPaint);
        }

        final count = (26 * intFactor).round().clamp(14, 42);
        final sparkPaint = Paint()..style = PaintingStyle.fill;
        final glowPaint = Paint()
          ..style = PaintingStyle.fill
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5);
        for (var i = 0; i < count; i++) {
          final seedX = _hash(i * 13 + 1);
          final seedY = _hash(i * 17 + 2);
          final speed = 0.04 + _hash(i * 19 + 3) * 0.06;
          final r = 1.1 + _hash(i * 23 + 4) * 1.9;
          final yNorm = (seedY - phase * (2.0 + speed * 25.0)) % 1.0;
          final y = (yNorm < 0 ? yNorm + 1.0 : yNorm) * h;
          final x =
              ((seedX * w + math.sin(phase * math.pi * 6 + i * 1.3) * 18.0) %
                  w);
          final flicker =
              (0.35 + 0.50 * math.sin(phase * math.pi * 10 + i * 2.7).abs()) *
              intFactor.clamp(0.6, 1.0) *
              themeCap;
          final pos = Offset(x < 0 ? x + w : x, y);
          glowPaint.color = tone.withValues(alpha: (flicker * 0.55).clamp(0, 0.7));
          canvas.drawCircle(pos, r * 2.1, glowPaint);
          sparkPaint.color = tone.withValues(alpha: flicker.clamp(0, 0.85));
          canvas.drawCircle(pos, r, sparkPaint);
        }

      case TextStageBgFx.rain:
        final count = (48 * intFactor).round().clamp(24, 78);
        final paint = Paint()
          ..color = tone.withValues(alpha: (0.22 * intFactor * themeCap).clamp(0, 0.34))
          ..strokeWidth = 1.0
          ..strokeCap = StrokeCap.round;
        for (var i = 0; i < count; i++) {
          final seedX = _hash(i * 11 + 5);
          final seedY = _hash(i * 13 + 7);
          final len = 14.0 + _hash(i * 7 + 9) * 18.0;
          final speed = 12.0 + _hash(i * 5 + 3) * 8.0;
          final y = ((seedY + phase * speed) % 1.0) * (h + 40) - 20;
          final x = ((seedX * (w + 80) - phase * speed * 140) % (w + 80));
          final px = x < -20 ? x + w + 80 : x;
          canvas.drawLine(Offset(px, y), Offset(px - 3.2, y + len), paint);
        }

      case TextStageBgFx.snow:
        final count = (36 * intFactor).round().clamp(18, 60);
        final paint = Paint()..style = PaintingStyle.fill;
        for (var i = 0; i < count; i++) {
          final seedX = _hash(i * 31 + 3);
          final seedY = _hash(i * 29 + 5);
          final r = 1.2 + _hash(i * 37 + 7) * 2.0;
          final y = ((seedY + phase * (1.8 + _hash(i * 41) * 1.4)) % 1.0) * h;
          final x =
              (seedX * w + math.sin(phase * math.pi * 4 + i * 1.7) * 22.0) % w;
          paint.color = tone.withValues(
            alpha: ((0.24 + _hash(i * 43) * 0.16) * intFactor * themeCap)
                .clamp(0.0, 0.42),
          );
          canvas.drawCircle(Offset(x < 0 ? x + w : x, y), r, paint);
        }

      case TextStageBgFx.staticNoise:
        final lineA = (0.055 * intFactor * themeCap).clamp(0.0, 0.10);
        final linePaint = Paint()..color = tone.withValues(alpha: lineA);
        final offset = (t * 28.0) % 6.0;
        for (var y = offset; y < h; y += 6.0) {
          canvas.drawRect(Rect.fromLTWH(0, y, w, 1.0), linePaint);
        }
        final speckCount = (28 * intFactor).round().clamp(14, 48);
        final tickBucket = (phase * 180).floor();
        final speckPaint = Paint()
          ..color = tone.withValues(alpha: (0.14 * themeCap).clamp(0.0, 0.22));
        for (var i = 0; i < speckCount; i++) {
          final sx = _hash(tickBucket * 31 + i * 17) * w;
          final sy = _hash(tickBucket * 29 + i * 23) * h;
          final sw = 2.0 + _hash(tickBucket * 13 + i * 7) * 8.0;
          canvas.drawRect(Rect.fromLTWH(sx, sy, sw, 1.0), speckPaint);
        }
    }
  }

  @override
  bool shouldRepaint(covariant _CanvasAmbientFxPainter old) =>
      old.fx != fx ||
      old.tone != tone ||
      old.intensity != intensity ||
      old.dark != dark ||
      old.phase != phase ||
      old.shaderProgram != shaderProgram;
}

class _CanvasPulseOverlayPainter extends CustomPainter {
  const _CanvasPulseOverlayPainter({
    required this.kind,
    required this.tone,
    required this.progress,
    required this.dark,
    this.shaderProgram,
  });

  final TextStagePulseFx kind;
  final Color tone;
  final double progress;
  final bool dark;
  final ui.FragmentProgram? shaderProgram;

  bool _paintWithShader(
    Canvas canvas,
    Size size, {
    required double mode,
    required Color color,
    required double alpha,
  }) {
    final prog = shaderProgram;
    if (prog == null) return false;
    final shader = prog.fragmentShader()
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, progress)
      ..setFloat(3, color.r)
      ..setFloat(4, color.g)
      ..setFloat(5, color.b)
      ..setFloat(6, alpha)
      ..setFloat(7, mode)
      ..setFloat(8, dark ? 1.0 : 0.0);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
    return true;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    if (kind == TextStagePulseFx.flash) {
      // Two sharp lightning peaks then fade out
      double opacity;
      if (progress < 0.14) {
        opacity = (progress / 0.14) * 0.70;
      } else if (progress < 0.30) {
        opacity = 0.70 - ((progress - 0.14) / 0.16) * 0.52;
      } else if (progress < 0.45) {
        opacity = 0.18 + ((progress - 0.30) / 0.15) * 0.26;
      } else {
        opacity = 0.44 * (1.0 - ((progress - 0.45) / 0.55));
      }
      final clamped = opacity.clamp(0.0, 0.75);
      if (_paintWithShader(
        canvas,
        size,
        mode: 3.0,
        color: Colors.white,
        alpha: clamped,
      )) {
        return;
      }
      final flashRect = Rect.fromCircle(
        center: Offset(size.width * 0.5, size.height * 0.35),
        radius: math.max(size.width, size.height) * 0.72,
      );
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: clamped),
            const Color(0xFFD2E6FF).withValues(alpha: (opacity * 0.45).clamp(0, 0.4)),
            Colors.transparent,
          ],
          stops: const [0.0, 0.62, 1.0],
        ).createShader(flashRect);
      canvas.drawRect(rect, paint);
    } else if (kind == TextStagePulseFx.heartbeat) {
      // Double lub-dub crimson radial vignette pulse (true viewport ellipse)
      double opacity;
      if (progress < 0.16) {
        opacity = (progress / 0.16) * 0.48;
      } else if (progress < 0.34) {
        opacity = 0.48 - ((progress - 0.16) / 0.18) * 0.34;
      } else if (progress < 0.50) {
        opacity = 0.14 + ((progress - 0.34) / 0.16) * 0.24;
      } else {
        opacity = 0.38 * (1.0 - ((progress - 0.50) / 0.50));
      }
      final clamped = opacity.clamp(0.0, 0.52);
      if (_paintWithShader(
        canvas,
        size,
        mode: 1.0,
        color: tone,
        alpha: clamped,
      )) {
        return;
      }
      final w = size.width;
      final h = size.height;
      canvas.save();
      canvas.translate(w * 0.5, h * 0.5);
      canvas.scale(w / math.max(h, 1.0), 1.0);
      final r = h * 0.74;
      final circle = Rect.fromCircle(center: Offset.zero, radius: r);
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.transparent,
            tone.withValues(alpha: clamped),
          ],
          stops: const [0.42, 1.0],
        ).createShader(circle);
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: h * 1.1, height: h * 1.1),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _CanvasPulseOverlayPainter old) =>
      old.kind != kind ||
      old.tone != tone ||
      old.progress != progress ||
      old.dark != dark ||
      old.shaderProgram != shaderProgram;
}
