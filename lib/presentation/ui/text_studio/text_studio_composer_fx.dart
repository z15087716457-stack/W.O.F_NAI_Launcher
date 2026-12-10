import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/app_visibility_scope.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_text.dart';
import 'text_pixel_icon.dart';
import 'text_studio_stage_ui.dart';

/// 构建与定稿原型一致的磨砂玻璃滤镜（`blur(sigma)` + 温和饱和度提升）。
///
/// T3 Code 性能铁律：当透明度/动效关闭时**绝不**挂载 `blur(0)` 的 `BackdropFilter`，
/// 调用方应直接省略 `BackdropFilter` 节点，避免 Skia 分配无意义的离屏合成层。
ui.ImageFilter buildTextStudioGlassFilter({
  double sigma = 20.0,
  double saturation = 1.48,
}) {
  final inv = 1.0 - saturation;
  final r = 0.2126 * inv;
  final g = 0.7152 * inv;
  final b = 0.0722 * inv;
  final satMatrix = <double>[
    r + saturation, g, b, 0, 0,
    r, g + saturation, b, 0, 0,
    r, g, b + saturation, 0, 0,
    0, 0, 0, 1, 0,
  ];
  return ui.ImageFilter.compose(
    outer: ui.ColorFilter.matrix(satMatrix),
    inner: ui.ImageFilter.blur(
      sigmaX: sigma,
      sigmaY: sigma,
      tileMode: ui.TileMode.clamp,
    ),
  );
}

/// 统一深浅色磨砂玻璃底色、细边框、顶部高光与悬浮投影（对齐原型方案 C 实测参数）。
class TextStudioGlassStyle {
  const TextStudioGlassStyle._();

  static Color composerFill(UiColors c, {required bool frosted}) {
    if (c.dark) {
      return frosted
          ? const Color(0xB818181A) // rgba(24,24,26,0.72)
          : const Color(0xF218181A);
    }
    return frosted
        ? const Color(0xC2FFFFFF) // rgba(255,255,255,0.76)
        : const Color(0xFAFFFFFF);
  }

  static Color pillFill(UiColors c, {required bool frosted}) {
    if (c.dark) {
      return frosted
          ? const Color(0xC21C1C1F) // rgba(28,28,31,0.76)
          : const Color(0xF51C1C1F);
    }
    return frosted
        ? const Color(0xD6FFFFFF) // rgba(255,255,255,0.84)
        : const Color(0xFCFFFFFF);
  }

  static Color choiceFill(
    UiColors c, {
    required bool frosted,
    required bool hovered,
  }) {
    if (c.dark) {
      if (hovered) {
        return frosted ? const Color(0xE024252A) : const Color(0xF524252A);
      }
      return frosted ? const Color(0xC21A1B1E) : const Color(0xEB1A1B1E);
    }
    if (hovered) {
      return frosted ? const Color(0xF5FFFFFF) : const Color(0xFFFFFFFF);
    }
    return frosted ? const Color(0xD1FFFFFF) : const Color(0xF5FFFFFF);
  }

  static Color rim(UiColors c) => c.dark
      ? const Color(0x18FFFFFF) // rgba(255,255,255,0.095)
      : const Color(0x1A121216); // rgba(18,18,22,0.10)

  static Color topHighlight(UiColors c) => c.dark
      ? const Color(0x12FFFFFF) // rgba(255,255,255,0.07)
      : const Color(0xE6FFFFFF); // rgba(255,255,255,0.90)

  static Color segHoverFill(UiColors c) => c.dark
      ? const Color(0x0CFFFFFF) // rgba(255,255,255,0.045)
      : const Color(0x0C0F172A); // rgba(15,23,42,0.045)

  static Color segActiveFill(UiColors c) => c.dark
      ? const Color(0x1CFFFFFF) // rgba(255,255,255,0.11)
      : const Color(0xF2FFFFFF);

  static List<BoxShadow> composerShadows(UiColors c) => c.dark
      ? const [
          BoxShadow(
            color: Color(0x9E000000),
            blurRadius: 44,
            spreadRadius: -10,
            offset: Offset(0, 18),
          ),
          BoxShadow(
            color: Color(0x57000000),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ]
      : const [
          BoxShadow(
            color: Color(0x240F172A),
            blurRadius: 40,
            spreadRadius: -10,
            offset: Offset(0, 16),
          ),
          BoxShadow(
            color: Color(0x0F0F172A),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ];

  static List<BoxShadow> pillShadows(UiColors c) => c.dark
      ? const [
          BoxShadow(
            color: Color(0x42000000),
            blurRadius: 20,
            offset: Offset(0, 6),
          ),
        ]
      : const [
          BoxShadow(
            color: Color(0x1A0F172A),
            blurRadius: 18,
            offset: Offset(0, 5),
          ),
        ];
}

// =============================================================================
// 1. Expressive Narrative Choice Chip (4 Shapes × 6 FX × 204 Pixel Icons)
// =============================================================================

/// 叙事语义选项微签（彻底取代旧 99px 椭圆胶囊）：
/// - 默认 `clean` 为 8px 软角微磨砂签；
/// - 关键抉择支持 `chamfer`（战术切角）/ `seal`（双细线圣印）/ `jagged`（碎裂异变）与
///   `blood` / `ember` / `glint` / `tremor` / `glitch` / `pulse` 六种克制边缘动效；
/// - 普通无动效选项零 `AnimationController`，关闭 `enableStageFx` 或前台不可见时自动停帧。
class TextNarrativeChoiceChip extends StatefulWidget {
  const TextNarrativeChoiceChip({
    super.key,
    required this.suggestion,
    required this.onTap,
    this.enableStageFx = true,
    this.allowAnimatedFx = true,
  });

  final TextAdventureSuggestion suggestion;
  final VoidCallback? onTap;
  final bool enableStageFx;
  final bool allowAnimatedFx;

  @override
  State<TextNarrativeChoiceChip> createState() =>
      _TextNarrativeChoiceChipState();
}

class _TextNarrativeChoiceChipState extends State<TextNarrativeChoiceChip>
    with TickerProviderStateMixin {
  bool _hover = false;
  AnimationController? _ctrl;
  ValueListenable<bool>? _visibility;
  bool _didInitDeps = false;

  TextChoiceFx get _effectiveFx {
    if (!widget.enableStageFx || !widget.allowAnimatedFx) {
      return TextChoiceFx.none;
    }
    return widget.suggestion.fx;
  }

  Duration _durationFor(TextChoiceFx fx) => switch (fx) {
    TextChoiceFx.blood => const Duration(milliseconds: 4900),
    TextChoiceFx.ember => const Duration(milliseconds: 3400),
    TextChoiceFx.glint => const Duration(milliseconds: 3600),
    TextChoiceFx.tremor => const Duration(milliseconds: 220),
    TextChoiceFx.glitch => const Duration(milliseconds: 2600),
    TextChoiceFx.pulse => const Duration(milliseconds: 1800),
    TextChoiceFx.none => const Duration(seconds: 2),
  };

  @override
  void didUpdateWidget(covariant TextNarrativeChoiceChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_didInitDeps &&
        (oldWidget.suggestion.fx != widget.suggestion.fx ||
            oldWidget.enableStageFx != widget.enableStageFx ||
            oldWidget.allowAnimatedFx != widget.allowAnimatedFx)) {
      _syncController();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _didInitDeps = true;
    final visibility = AppVisibilityScope.maybeOf(context);
    if (_visibility != visibility) {
      _visibility?.removeListener(_syncRunning);
      _visibility = visibility;
      visibility?.addListener(_syncRunning);
    }
    _syncController();
  }

  void _syncController() {
    final fx = _effectiveFx;
    if (fx == TextChoiceFx.none) {
      _ctrl?.dispose();
      _ctrl = null;
      return;
    }
    final dur = _durationFor(fx);
    if (_ctrl == null) {
      _ctrl = AnimationController(vsync: this, duration: dur);
    } else if (_ctrl!.duration != dur) {
      _ctrl!.duration = dur;
    }
    _syncRunning();
  }

  void _syncRunning() {
    final ctrl = _ctrl;
    if (ctrl == null || !mounted || !_didInitDeps) return;
    final visible = _visibility?.value ?? true;
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (visible && tickerEnabled && !reducedMotion) {
      if (!ctrl.isAnimating) ctrl.repeat();
    } else {
      if (ctrl.isAnimating) ctrl.stop();
    }
  }

  @override
  void dispose() {
    _visibility?.removeListener(_syncRunning);
    _ctrl?.dispose();
    super.dispose();
  }

  Color? _resolveTone(UiColors c) {
    final raw = widget.suggestion.tone.trim();
    if (raw.isNotEmpty) {
      return resolveStageColor(c, raw, deepenInLight: !c.dark);
    }
    // 未显式指定 tone 时，仅对带特殊动效或特殊框形的选项提供克制语义默认色
    final fx = widget.suggestion.fx;
    if (fx != TextChoiceFx.none) {
      return switch (fx) {
        TextChoiceFx.blood =>
          c.dark ? const Color(0xFFDC2626) : const Color(0xFFB91C1C),
        TextChoiceFx.ember =>
          c.dark ? const Color(0xFFF97316) : const Color(0xFFC2410C),
        TextChoiceFx.glint =>
          c.dark ? const Color(0xFFEAB308) : const Color(0xFF9A7426),
        TextChoiceFx.tremor => c.error,
        TextChoiceFx.glitch =>
          c.dark ? const Color(0xFF9E8CFC) : const Color(0xFF6E56CF),
        TextChoiceFx.pulse => c.accent,
        TextChoiceFx.none => null,
      };
    }
    return switch (widget.suggestion.shape) {
      TextChoiceShape.clean => null,
      TextChoiceShape.chamfer => c.accent,
      TextChoiceShape.seal =>
        c.dark ? const Color(0xFFD4B475) : const Color(0xFF9A7426),
      TextChoiceShape.jagged =>
        c.dark ? const Color(0xFFDC2626) : const Color(0xFFB91C1C),
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final s = widget.suggestion;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final useBlur = widget.enableStageFx && !reducedMotion;
    final fx = reducedMotion ? TextChoiceFx.none : _effectiveFx;
    final tone = _resolveTone(c);
    final hasTone = tone != null;
    final effectiveTone = tone ?? c.ink;

    final labelColor = hasTone
        ? (_hover
              ? Color.lerp(effectiveTone, c.ink, c.dark ? 0.22 : 0.14)!
              : Color.lerp(
                  effectiveTone,
                  c.dark ? c.ink : const Color(0xFF111111),
                  c.dark ? 0.12 : 0.16,
                )!)
        : (_hover ? c.ink : c.muted);

    final baseFill = TextStudioGlassStyle.choiceFill(
      c,
      frosted: useBlur,
      hovered: _hover,
    );
    final tintAlpha = switch (s.shape) {
      TextChoiceShape.clean => _hover ? 0.14 : 0.09,
      TextChoiceShape.chamfer => _hover ? 0.17 : 0.11,
      TextChoiceShape.seal => _hover ? 0.16 : 0.10,
      TextChoiceShape.jagged => _hover ? 0.20 : 0.13,
    };
    final fillColor = hasTone
        ? Color.alphaBlend(effectiveTone.withValues(alpha: tintAlpha), baseFill)
        : baseFill;

    final rim = TextStudioGlassStyle.rim(c);
    final borderColor = hasTone
        ? Color.lerp(
            rim,
            effectiveTone,
            _hover
                ? 0.72
                : (s.shape == TextChoiceShape.clean ? 0.40 : 0.54),
          )!
        : (_hover ? c.strong : rim);

    final horizontalPad = switch (s.shape) {
      TextChoiceShape.clean => 11.0,
      TextChoiceShape.chamfer => 13.0,
      TextChoiceShape.seal => 14.0,
      TextChoiceShape.jagged => 13.0,
    };

    final iconKey = s.icon.trim();
    final tooltipMsg = s.hint.trim().isNotEmpty && s.hint.trim() != s.text.trim()
        ? '${s.hint.trim()}\n${s.text.trim()}'
        : s.text.trim();

    Widget buildChipCore(double t) {
      // Tremor jitter offset
      var dx = 0.0;
      var dy = _hover ? -1.0 : 0.0;
      if (fx == TextChoiceFx.tremor) {
        final phase = t * 4.0;
        final idx = phase.floor() % 4;
        switch (idx) {
          case 0:
            dx = -0.65;
            dy += 0.4;
          case 1:
            dx = 0.7;
            dy += -0.4;
          case 2:
            dx = -0.4;
            dy += -0.5;
          default:
            dx = 0.5;
            dy += 0.4;
        }
      }

      // Glitch chromatic text split during 85%..91%
      var glitchShift = 0.0;
      List<Shadow>? glitchShadows;
      var bodyOpacity = 1.0;
      if (fx == TextChoiceFx.glitch) {
        if (t >= 0.855 && t < 0.885) {
          glitchShift = 1.5;
          glitchShadows = const [
            Shadow(color: Color(0xD9FF285F), offset: Offset(-1.5, 0)),
            Shadow(color: Color(0xD900DCFF), offset: Offset(1.5, 0)),
          ];
        } else if (t >= 0.885 && t < 0.915) {
          glitchShift = -1.5;
          bodyOpacity = 0.84;
          glitchShadows = const [
            Shadow(color: Color(0xD9FF285F), offset: Offset(1.5, 0)),
            Shadow(color: Color(0xD900DCFF), offset: Offset(-1.5, 0)),
          ];
        }
      }

      Widget bodyRow = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (iconKey.isNotEmpty) ...[
            TextPixelIcon(iconKey: iconKey, size: 14, color: labelColor),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              s.displayLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: UiText.sans(
                12,
                weight: hasTone ? FontWeight.w500 : FontWeight.w400,
                color: labelColor,
              ).copyWith(shadows: glitchShadows),
            ),
          ),
        ],
      );
      if (fx == TextChoiceFx.glitch) {
        bodyRow = Opacity(
          opacity: bodyOpacity,
          child: Transform.translate(
            offset: Offset(glitchShift, 0),
            transformHitTests: false,
            child: bodyRow,
          ),
        );
      }

      // Clipped frosted background + optional glint sweep inside the exact shape
      Widget surfaceContent = CustomPaint(
        painter: _ChoiceShapePainter(
          shape: s.shape,
          fillColor: fillColor,
          borderColor: borderColor,
          topHighlight: TextStudioGlassStyle.topHighlight(c),
          innerLineColor: s.shape == TextChoiceShape.seal
              ? effectiveTone.withValues(alpha: _hover ? 0.36 : 0.24)
              : null,
          glintProgress: fx == TextChoiceFx.glint ? t : null,
          glintTone: effectiveTone,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 230),
          child: SizedBox(
            height: 30,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: horizontalPad),
              child: bodyRow,
            ),
          ),
        ),
      );

      if (useBlur) {
        surfaceContent = BackdropFilter(
          filter: buildTextStudioGlassFilter(sigma: 16, saturation: 1.44),
          child: surfaceContent,
        );
      }

      final clippedSurface = ClipPath(
        clipper: _ChoiceShapeClipper(s.shape),
        child: surfaceContent,
      );

      final chipStack = Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          // Under-glow / pulse halo behind chip
          if (fx == TextChoiceFx.blood ||
              fx == TextChoiceFx.ember ||
              fx == TextChoiceFx.pulse)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _ChoiceUnderFxPainter(
                    fx: fx,
                    tone: effectiveTone,
                    progress: t,
                    dark: c.dark,
                  ),
                ),
              ),
            ),
          // Soft grounding shadow for clean/seal chips
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(
                s.shape == TextChoiceShape.seal ? 4 : 8,
              ),
              boxShadow: c.dark
                  ? const [
                      BoxShadow(
                        color: Color(0x29000000),
                        blurRadius: 14,
                        offset: Offset(0, 4),
                      ),
                    ]
                  : const [
                      BoxShadow(
                        color: Color(0x140F172A),
                        blurRadius: 12,
                        offset: Offset(0, 3),
                      ),
                    ],
            ),
            child: clippedSurface,
          ),
          // Over-edge blood micro-droplets or rising ember sparks
          if (fx == TextChoiceFx.blood || fx == TextChoiceFx.ember)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _ChoiceParticleFxPainter(
                    fx: fx,
                    tone: effectiveTone,
                    progress: t,
                  ),
                ),
              ),
            ),
        ],
      );

      // 始终保持 Transform 节点拓扑稳定且不偏移命中区，避免 hover 抬升或 tremor 抖动造成鼠标进出振荡与 Tooltip 闪烁
      return Transform.translate(
        offset: Offset(dx, dy),
        transformHitTests: false,
        child: chipStack,
      );
    }

    final ctrl = _ctrl;
    final interactive = MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) {
        if (!_hover) setState(() => _hover = true);
      },
      onExit: (_) {
        if (_hover) setState(() => _hover = false);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: ctrl != null
            ? AnimatedBuilder(
                animation: ctrl,
                builder: (_, __) => buildChipCore(ctrl.value),
              )
            : buildChipCore(0.0),
      ),
    );

    if (tooltipMsg.isEmpty) return interactive;
    return Tooltip(
      message: tooltipMsg,
      preferBelow: false,
      waitDuration: const Duration(milliseconds: 360),
      child: interactive,
    );
  }
}

Path _buildChoiceShapePath(TextChoiceShape shape, Size size) {
  final w = size.width;
  final h = size.height;
  switch (shape) {
    case TextChoiceShape.clean:
      return Path()..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)),
      );
    case TextChoiceShape.seal:
      return Path()..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(4)),
      );
    case TextChoiceShape.chamfer:
      final cut = math.min(7.0, math.min(w, h) * 0.3);
      return Path()
        ..moveTo(cut, 0)
        ..lineTo(w - cut, 0)
        ..lineTo(w, cut)
        ..lineTo(w, h - cut)
        ..lineTo(w - cut, h)
        ..lineTo(cut, h)
        ..lineTo(0, h - cut)
        ..lineTo(0, cut)
        ..close();
    case TextChoiceShape.jagged:
      return Path()
        ..moveTo(2, 1)
        ..lineTo(w * 0.34, 0)
        ..lineTo(w * 0.38, 2)
        ..lineTo(w * 0.68, 0)
        ..lineTo(w - 3, 1)
        ..lineTo(w, h * 0.35)
        ..lineTo(w - 2, h * 0.62)
        ..lineTo(w, h - 2)
        ..lineTo(w * 0.74, h)
        ..lineTo(w * 0.70, h - 2)
        ..lineTo(w * 0.26, h)
        ..lineTo(2, h - 1)
        ..lineTo(0, h * 0.66)
        ..lineTo(2, h * 0.38)
        ..close();
  }
}

class _ChoiceShapeClipper extends CustomClipper<Path> {
  const _ChoiceShapeClipper(this.shape);
  final TextChoiceShape shape;

  @override
  Path getClip(Size size) => _buildChoiceShapePath(shape, size);

  @override
  bool shouldReclip(covariant _ChoiceShapeClipper oldClipper) =>
      oldClipper.shape != shape;
}

class _ChoiceShapePainter extends CustomPainter {
  const _ChoiceShapePainter({
    required this.shape,
    required this.fillColor,
    required this.borderColor,
    required this.topHighlight,
    this.innerLineColor,
    this.glintProgress,
    required this.glintTone,
  });

  final TextChoiceShape shape;
  final Color fillColor;
  final Color borderColor;
  final Color topHighlight;
  final Color? innerLineColor;
  final double? glintProgress;
  final Color glintTone;

  @override
  void paint(Canvas canvas, Size size) {
    final path = _buildChoiceShapePath(shape, size);
    canvas.drawPath(path, Paint()..color = fillColor);

    // Subtle top hairline highlight for glass depth
    canvas.save();
    canvas.clipPath(path);
    canvas.drawLine(
      const Offset(4, 0.7),
      Offset(size.width - 4, 0.7),
      Paint()
        ..color = topHighlight
        ..strokeWidth = 1.0,
    );

    // Optional diagonal glint beam sweeping across 58%..92%
    final gp = glintProgress;
    if (gp != null && gp >= 0.58 && gp <= 0.92) {
      final norm = ((gp - 0.58) / 0.34).clamp(0.0, 1.0);
      final alpha = norm < 0.18
          ? norm / 0.18
          : (norm > 0.82 ? (1.0 - norm) / 0.18 : 1.0);
      final beamX = -42.0 + norm * (size.width + 88.0);
      final rect = Rect.fromLTWH(beamX, -10, 34, size.height + 20);
      final glintColor = Color.lerp(glintTone, Colors.white, 0.45)!;
      canvas.save();
      canvas.translate(beamX + 17, size.height / 2);
      canvas.skew(-0.26, 0);
      canvas.translate(-(beamX + 17), -size.height / 2);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(rect.left, 0),
            Offset(rect.right, 0),
            [
              Colors.transparent,
              glintColor.withValues(alpha: 0.36 * alpha),
              Colors.transparent,
            ],
            const [0.0, 0.5, 1.0],
          ),
      );
      canvas.restore();
    }
    canvas.restore();

    // Outer crisp stroke (jagged uses CSS fractured dash breaks "42 5 18 4")
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = shape == TextChoiceShape.clean ? 1.0 : 1.15
      ..color = borderColor;
    if (shape == TextChoiceShape.jagged) {
      const pattern = [42.0, 5.0, 18.0, 4.0];
      for (final metric in path.computeMetrics()) {
        var dist = 0.0;
        var idx = 0;
        while (dist < metric.length) {
          final segLen = pattern[idx % pattern.length];
          final draw = idx.isEven;
          final next = math.min(dist + segLen, metric.length);
          if (draw) {
            canvas.drawPath(metric.extractPath(dist, next), strokePaint);
          }
          dist = next;
          idx++;
        }
      }
    } else {
      canvas.drawPath(path, strokePaint);
    }

    // Seal inner double hairline + side notches
    if (shape == TextChoiceShape.seal && innerLineColor != null) {
      final innerRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(2.5, 2.5, size.width - 5, size.height - 5),
        const Radius.circular(2),
      );
      canvas.drawRRect(
        innerRect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9
          ..color = innerLineColor!,
      );
      final tickPaint = Paint()
        ..color = borderColor
        ..strokeWidth = 1.2;
      final cy = size.height / 2;
      canvas.drawLine(Offset(0, cy - 3), Offset(0, cy + 3), tickPaint);
      canvas.drawLine(
        Offset(size.width, cy - 3),
        Offset(size.width, cy + 3),
        tickPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ChoiceShapePainter oldDelegate) =>
      oldDelegate.shape != shape ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.borderColor != borderColor ||
      oldDelegate.innerLineColor != innerLineColor ||
      oldDelegate.glintProgress != glintProgress ||
      oldDelegate.glintTone != glintTone;
}

class _ChoiceUnderFxPainter extends CustomPainter {
  const _ChoiceUnderFxPainter({
    required this.fx,
    required this.tone,
    required this.progress,
    required this.dark,
  });

  final TextChoiceFx fx;
  final Color tone;
  final double progress;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    if (fx == TextChoiceFx.pulse) {
      final norm = (progress / 0.72).clamp(0.0, 1.0);
      if (progress > 0.78) return;
      final eased = Curves.easeOut.transform(norm);
      final opacity = (1.0 - eased) * (dark ? 0.72 : 0.56);
      final sx = 1.0 + eased * 0.06;
      final sy = 1.0 + eased * 0.24;
      canvas.save();
      canvas.translate(size.width / 2, size.height / 2);
      canvas.scale(sx, sy);
      canvas.translate(-size.width / 2, -size.height / 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).inflate(2.5),
          const Radius.circular(10),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = tone.withValues(alpha: opacity),
      );
      canvas.restore();
      return;
    }

    // blood / ember: soft blurred elliptical underglow beneath bottom edge
    final breathe = 0.55 + 0.45 * (0.5 - 0.5 * math.cos(progress * math.pi * 2));
    final rx = math.max(16.0, (size.width - 12) * 0.52) * (0.95 + 0.09 * breathe);
    const ry = 7.0;
    final center = Offset(size.width / 2, size.height + 1.0);
    final bounds = Rect.fromCenter(center: center, width: rx * 2, height: ry * 2);

    canvas.saveLayer(
      bounds.inflate(18),
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: 5.0,
          sigmaY: 5.0,
          tileMode: ui.TileMode.decal,
        ),
    );
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(rx / ry, 1.0);
    final peakAlpha = (dark ? 0.56 : 0.34) * breathe;
    canvas.drawCircle(
      Offset.zero,
      ry,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          ry,
          [tone.withValues(alpha: peakAlpha), Colors.transparent],
          const [0.0, 1.0],
        ),
    );
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ChoiceUnderFxPainter oldDelegate) =>
      oldDelegate.fx != fx ||
      oldDelegate.tone != tone ||
      oldDelegate.progress != progress ||
      oldDelegate.dark != dark;
}

class _ChoiceParticleFxPainter extends CustomPainter {
  const _ChoiceParticleFxPainter({
    required this.fx,
    required this.tone,
    required this.progress,
  });

  final TextChoiceFx fx;
  final Color tone;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (fx == TextChoiceFx.blood) {
      _paintDroplet(canvas, size.width * 0.22, size.height, progress, 3.0, 5.0);
      _paintDroplet(
        canvas,
        size.width * 0.78,
        size.height,
        (progress + 0.42) % 1.0,
        2.4,
        4.2,
      );
    } else if (fx == TextChoiceFx.ember) {
      _paintSpark(canvas, size.width * 0.18, progress, 2.5);
      _paintSpark(canvas, size.width * 0.54, (progress + 0.34) % 1.0, 2.0);
      _paintSpark(canvas, size.width * 0.82, (progress + 0.68) % 1.0, 2.4);
    }
  }

  void _paintDroplet(
    Canvas canvas,
    double x,
    double baseY,
    double p,
    double w,
    double h,
  ) {
    if (p < 0.14 || p > 0.88) return;
    double dy;
    double scaleY;
    double opacity;
    if (p < 0.28) {
      final k = (p - 0.14) / 0.14;
      dy = 1.5 * k;
      scaleY = 0.4 + 0.55 * k;
      opacity = 0.92 * k;
    } else if (p < 0.46) {
      final k = (p - 0.28) / 0.18;
      dy = 1.5 + 2.2 * k;
      scaleY = 0.95 + 0.20 * k;
      opacity = 0.95;
    } else if (p < 0.74) {
      final k = Curves.easeIn.transform((p - 0.46) / 0.28);
      dy = 3.7 + 11.8 * k;
      scaleY = 1.15 + 0.10 * k;
      opacity = 0.95 - 0.40 * k;
    } else {
      final k = (p - 0.74) / 0.14;
      dy = 15.5 + 4.5 * k;
      scaleY = 1.25 - 0.55 * k;
      opacity = 0.55 * (1.0 - k);
    }

    final darkTop = Color.lerp(tone, const Color(0xFF3B0404), 0.35)!;
    final hh = h * scaleY;
    final dropPath = Path()
      ..moveTo(x, baseY + dy - hh * 0.35)
      ..quadraticBezierTo(
        x + w * 0.65,
        baseY + dy + hh * 0.3,
        x,
        baseY + dy + hh * 0.65,
      )
      ..quadraticBezierTo(
        x - w * 0.65,
        baseY + dy + hh * 0.3,
        x,
        baseY + dy - hh * 0.35,
      )
      ..close();

    // Soft crimson glow
    canvas.drawCircle(
      Offset(x, baseY + dy + hh * 0.25),
      w * 1.4,
      Paint()
        ..color = tone.withValues(alpha: 0.32 * opacity)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
    canvas.drawPath(
      dropPath,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(x, baseY + dy - hh * 0.35),
          Offset(x, baseY + dy + hh * 0.65),
          [darkTop.withValues(alpha: opacity), tone.withValues(alpha: opacity)],
        ),
    );
  }

  void _paintSpark(Canvas canvas, double startX, double p, double radius) {
    final opacity = p < 0.20
        ? (p / 0.20) * 0.95
        : (p < 0.85
              ? 0.95 - ((p - 0.20) / 0.65) * 0.60
              : 0.35 * (1.0 - (p - 0.85) / 0.15));
    if (opacity <= 0.01) return;
    final eased = Curves.easeOut.transform(p);
    final x = startX + eased * 9.0 + math.sin(p * math.pi * 2) * 1.5;
    final y = 2.0 - eased * 19.0;
    final scale = p < 0.2 ? 0.5 + 0.5 * (p / 0.2) : 1.0 - 0.65 * p;
    final core = Color.lerp(tone, const Color(0xFFFFE4B5), 0.35)!;

    canvas.drawCircle(
      Offset(x, y),
      radius * 2.1 * scale,
      Paint()
        ..color = tone.withValues(alpha: 0.45 * opacity)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.8),
    );
    canvas.drawCircle(
      Offset(x, y),
      radius * 0.62 * scale,
      Paint()..color = core.withValues(alpha: opacity),
    );
  }

  @override
  bool shouldRepaint(covariant _ChoiceParticleFxPainter oldDelegate) =>
      oldDelegate.fx != fx ||
      oldDelegate.tone != tone ||
      oldDelegate.progress != progress;
}

// =============================================================================
// 2. Composer Outer-Rim Aura FX Host (Geometry Locked at 18px)
// =============================================================================

/// 悬浮输入框外缘氛围宿主演艺层：
/// - 死守 18px 圆角磨砂壳几何不动，仅在外廓四周渲染克制光环/雾气/火星/霜晶/心跳/扫光/干扰；
/// - `fx == none` 或 `!enabled` 时直接透传 `child`（零 Stack、零 Ticker）；
/// - 深浅色自适应透明度和真实 Skia `ImageFilter.blur` 高斯羽化，拒绝硬椭圆边缘。
class TextComposerAuraHost extends StatefulWidget {
  const TextComposerAuraHost({
    super.key,
    required this.fx,
    this.tone = '',
    this.enabled = true,
    this.borderRadius = 18.0,
    required this.child,
  });

  final TextComposerAuraFx fx;
  final String tone;
  final bool enabled;
  final double borderRadius;
  final Widget child;

  /// 解析当前外缘氛围主色（供输入框边框做克制 36% 色相呼应）。
  static Color? resolveActiveTone(
    UiColors c,
    TextComposerAuraFx fx,
    String rawTone,
  ) {
    if (fx == TextComposerAuraFx.none) return null;
    final trimmed = rawTone.trim();
    if (trimmed.isNotEmpty) {
      return resolveStageColor(c, trimmed, deepenInLight: false);
    }
    return switch (fx) {
      TextComposerAuraFx.none => null,
      TextComposerAuraFx.mist => const Color(0xFF6EA8FE),
      TextComposerAuraFx.embers => const Color(0xFFF97316),
      TextComposerAuraFx.frost => const Color(0xFF38BDF8),
      TextComposerAuraFx.pulse => const Color(0xFFDC2626),
      TextComposerAuraFx.sweep => const Color(0xFF6EA8FE),
      TextComposerAuraFx.glitch => const Color(0xFF9E8CFC),
    };
  }

  @override
  State<TextComposerAuraHost> createState() => _TextComposerAuraHostState();
}

class _TextComposerAuraHostState extends State<TextComposerAuraHost>
    with TickerProviderStateMixin {
  AnimationController? _ctrl;
  ValueListenable<bool>? _visibility;
  bool _didInitDeps = false;

  bool get _isActive => widget.enabled && widget.fx != TextComposerAuraFx.none;

  Duration _durationFor(TextComposerAuraFx fx) => switch (fx) {
    TextComposerAuraFx.mist => const Duration(milliseconds: 13000),
    TextComposerAuraFx.embers => const Duration(milliseconds: 3600),
    TextComposerAuraFx.frost => const Duration(milliseconds: 4600),
    TextComposerAuraFx.pulse => const Duration(milliseconds: 1850),
    TextComposerAuraFx.sweep => const Duration(milliseconds: 4400),
    TextComposerAuraFx.glitch => const Duration(milliseconds: 3100),
    TextComposerAuraFx.none => const Duration(seconds: 4),
  };

  @override
  void didUpdateWidget(covariant TextComposerAuraHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_didInitDeps &&
        (oldWidget.fx != widget.fx || oldWidget.enabled != widget.enabled)) {
      _syncController();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _didInitDeps = true;
    final visibility = AppVisibilityScope.maybeOf(context);
    if (_visibility != visibility) {
      _visibility?.removeListener(_syncRunning);
      _visibility = visibility;
      visibility?.addListener(_syncRunning);
    }
    _syncController();
  }

  void _syncController() {
    if (!_isActive) {
      _ctrl?.dispose();
      _ctrl = null;
      return;
    }
    final dur = _durationFor(widget.fx);
    if (_ctrl == null) {
      _ctrl = AnimationController(vsync: this, duration: dur);
    } else if (_ctrl!.duration != dur) {
      _ctrl!.duration = dur;
    }
    _syncRunning();
  }

  void _syncRunning() {
    final ctrl = _ctrl;
    if (ctrl == null || !mounted || !_didInitDeps) return;
    final visible = _visibility?.value ?? true;
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (visible && tickerEnabled && !reducedMotion) {
      if (!ctrl.isAnimating) ctrl.repeat();
    } else {
      if (ctrl.isAnimating) ctrl.stop();
    }
  }

  @override
  void dispose() {
    _visibility?.removeListener(_syncRunning);
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isActive) return widget.child;
    final c = context.ui;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final tone =
        TextComposerAuraHost.resolveActiveTone(c, widget.fx, widget.tone) ??
        c.accent;
    final ctrl = _ctrl;

    Widget buildLayers(double t) {
      final hasRimOverlay =
          widget.fx == TextComposerAuraFx.embers ||
          widget.fx == TextComposerAuraFx.frost ||
          widget.fx == TextComposerAuraFx.sweep ||
          widget.fx == TextComposerAuraFx.glitch;
      return Stack(
        key: Key('text-studio-composer-aura-${widget.fx.wireName}'),
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          // Back outer-rim aura layer (strictly behind glass shell)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _ComposerAuraBackPainter(
                    fx: widget.fx,
                    tone: tone,
                    progress: t,
                    dark: c.dark,
                    radius: widget.borderRadius,
                    reducedMotion: reducedMotion,
                  ),
                ),
              ),
            ),
          ),
          // Fixed-geometry frosted glass composer
          widget.child,
          // Rim-only foreground overlay (sparks, frost inner corners, sweep comet, glitch rim)
          if (hasRimOverlay)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _ComposerAuraFrontPainter(
                      fx: widget.fx,
                      tone: tone,
                      progress: t,
                      dark: c.dark,
                      radius: widget.borderRadius,
                      reducedMotion: reducedMotion,
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    }

    if (ctrl == null || reducedMotion) {
      return buildLayers(0.25);
    }
    return AnimatedBuilder(
      animation: ctrl,
      builder: (_, __) => buildLayers(ctrl.value),
    );
  }
}

class _ComposerAuraBackPainter extends CustomPainter {
  const _ComposerAuraBackPainter({
    required this.fx,
    required this.tone,
    required this.progress,
    required this.dark,
    required this.radius,
    required this.reducedMotion,
  });

  final TextComposerAuraFx fx;
  final Color tone;
  final double progress;
  final bool dark;
  final double radius;
  final bool reducedMotion;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    switch (fx) {
      case TextComposerAuraFx.mist:
        _paintMist(canvas, size);
      case TextComposerAuraFx.embers:
        _paintEmbersGlow(canvas, size);
      case TextComposerAuraFx.frost:
        _paintFrostGlow(canvas, size);
      case TextComposerAuraFx.pulse:
        _paintPulseGlow(canvas, size);
      case TextComposerAuraFx.sweep:
        if (!reducedMotion) _paintSweepSoft(canvas, size);
      case TextComposerAuraFx.glitch:
      case TextComposerAuraFx.none:
        break;
    }
  }

  void _drawEllipticalBlob(
    Canvas canvas, {
    required Offset center,
    required double rx,
    required double ry,
    required Color centerColor,
    bool richOuterRim = false,
  }) {
    if (rx <= 0 || ry <= 0) return;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(rx / ry, 1.0);
    final colors = richOuterRim
        ? [
            centerColor,
            centerColor.withValues(alpha: centerColor.a * 0.64),
            centerColor.withValues(alpha: centerColor.a * 0.22),
            Colors.transparent,
          ]
        : [centerColor, Colors.transparent];
    final stops = richOuterRim
        ? const [0.0, 0.48, 0.78, 1.0]
        : const [0.0, 1.0];
    canvas.drawCircle(
      Offset.zero,
      ry,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          ry,
          colors,
          stops,
        ),
    );
    canvas.restore();
  }

  void _paintMist(Canvas canvas, Size size) {
    final waveA = reducedMotion
        ? 0.5
        : (0.5 - 0.5 * math.cos(progress * math.pi * 2));
    final waveB = reducedMotion
        ? 0.5
        : (0.5 + 0.5 * math.cos(progress * math.pi * 2 * 0.85));
    final outerRect = Rect.fromLTRB(-22, -18, size.width + 22, size.height + 16);
    final outerRRect = RRect.fromRectAndRadius(
      outerRect,
      Radius.circular(radius + 10),
    );
    canvas.saveLayer(
      outerRect.inflate(56),
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: 18,
          sigmaY: 18,
          tileMode: ui.TileMode.decal,
        ),
    );
    canvas.clipRRect(outerRRect);
    final aAlpha = (dark ? 0.40 : 0.26) * (0.76 + 0.24 * waveA);
    final bAlpha = (dark ? 0.34 : 0.20) * (0.72 + 0.24 * waveB);
    final aCenter = Offset(
      outerRect.left + outerRect.width * 0.30 + (-8.0 + 26.0 * waveA),
      outerRect.center.dy + (2.0 - 5.0 * waveA),
    );
    final bCenter = Offset(
      outerRect.left + outerRect.width * 0.70 + (10.0 - 26.0 * waveB),
      outerRect.center.dy + (-2.0 + 5.0 * waveB),
    );
    _drawEllipticalBlob(
      canvas,
      center: aCenter,
      rx: outerRect.width * 0.44 * (0.96 + 0.08 * waveA),
      ry: outerRect.height * 0.68,
      centerColor: tone.withValues(alpha: aAlpha),
      richOuterRim: true,
    );
    _drawEllipticalBlob(
      canvas,
      center: bCenter,
      rx: outerRect.width * 0.42 * (0.94 + 0.08 * waveB),
      ry: outerRect.height * 0.66,
      centerColor: tone.withValues(alpha: bAlpha),
      richOuterRim: true,
    );
    canvas.restore();
  }

  void _paintEmbersGlow(Canvas canvas, Size size) {
    final breathe = reducedMotion
        ? 0.85
        : (0.68 + 0.32 * (0.5 - 0.5 * math.cos(progress * math.pi * 2)));
    final outerRect = Rect.fromLTRB(-14, -10, size.width + 14, size.height + 14);
    final outerRRect = RRect.fromRectAndRadius(
      outerRect,
      Radius.circular(radius + 8),
    );
    canvas.saveLayer(
      outerRect.inflate(44),
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: 14,
          sigmaY: 14,
          tileMode: ui.TileMode.decal,
        ),
    );
    canvas.clipRRect(outerRRect);
    _drawEllipticalBlob(
      canvas,
      center: Offset(outerRect.center.dx, outerRect.top + outerRect.height * 0.84),
      rx: outerRect.width * 0.64,
      ry: outerRect.height * 0.62,
      centerColor: tone.withValues(alpha: (dark ? 0.40 : 0.24) * breathe),
      richOuterRim: true,
    );
    canvas.restore();
  }

  void _paintFrostGlow(Canvas canvas, Size size) {
    final breathe = reducedMotion
        ? 0.85
        : (0.65 + 0.35 * (0.5 - 0.5 * math.cos(progress * math.pi * 2)));
    // Strictly mirror CSS `.cfx-frost-glow`: clip corner radial gradients to the
    // tight rounded hull (`inset: -10px -12px; border-radius: 24px`) BEFORE blur
    // so frost hugs the perimeter with zero puffball overflow beyond corners.
    final outerRect = Rect.fromLTRB(-12, -10, size.width + 12, size.height + 10);
    final outerRRect = RRect.fromRectAndRadius(
      outerRect,
      Radius.circular(radius + 6),
    );
    canvas.saveLayer(
      outerRect.inflate(36),
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: 10,
          sigmaY: 10,
          tileMode: ui.TileMode.decal,
        ),
    );
    canvas.clipRRect(outerRRect);
    final corners = [
      (
        Offset(outerRect.left + outerRect.width * 0.03, outerRect.top + outerRect.height * 0.12),
        dark ? 0.46 : 0.34,
        0.24,
      ),
      (
        Offset(outerRect.right - outerRect.width * 0.03, outerRect.top + outerRect.height * 0.12),
        dark ? 0.42 : 0.30,
        0.22,
      ),
      (
        Offset(outerRect.left + outerRect.width * 0.03, outerRect.bottom - outerRect.height * 0.12),
        dark ? 0.36 : 0.26,
        0.24,
      ),
      (
        Offset(outerRect.right - outerRect.width * 0.03, outerRect.bottom - outerRect.height * 0.12),
        dark ? 0.40 : 0.28,
        0.24,
      ),
    ];
    for (final (center, alpha, frac) in corners) {
      final r = math.max(outerRect.height * 0.72, outerRect.width * frac);
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = ui.Gradient.radial(
            center,
            r,
            [tone.withValues(alpha: alpha * breathe), Colors.transparent],
            const [0.0, 1.0],
          ),
      );
    }
    canvas.restore();
  }

  void _paintPulseGlow(Canvas canvas, Size size) {
    double opacity;
    double scale;
    if (reducedMotion) {
      opacity = 0.62;
      scale = 1.0;
    } else if (progress < 0.14) {
      final k = Curves.easeOut.transform(progress / 0.14);
      opacity = 0.24 + 0.72 * k;
      scale = 0.985 + 0.037 * k;
    } else if (progress < 0.28) {
      final k = (progress - 0.14) / 0.14;
      opacity = 0.96 - 0.62 * k;
      scale = 1.022 - 0.027 * k;
    } else if (progress < 0.42) {
      final k = Curves.easeOut.transform((progress - 0.28) / 0.14);
      opacity = 0.34 + 0.38 * k;
      scale = 0.995 + 0.017 * k;
    } else if (progress < 0.72) {
      final k = (progress - 0.42) / 0.30;
      opacity = 0.72 - 0.50 * k;
      scale = 1.012 - 0.027 * k;
    } else {
      final k = (progress - 0.72) / 0.28;
      opacity = 0.22 + 0.02 * k;
      scale = 0.985;
    }

    final outerRect = Rect.fromLTRB(-15, -13, size.width + 15, size.height + 13);
    final outerRRect = RRect.fromRectAndRadius(
      outerRect,
      Radius.circular(radius + 8),
    );
    canvas.saveLayer(
      outerRect.inflate(48),
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: 14,
          sigmaY: 14,
          tileMode: ui.TileMode.decal,
        ),
    );
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale, scale);
    canvas.translate(-size.width / 2, -size.height / 2);
    canvas.clipRRect(outerRRect);
    _drawEllipticalBlob(
      canvas,
      center: outerRect.center,
      rx: outerRect.width * 0.74,
      ry: outerRect.height * 0.68,
      centerColor: tone.withValues(alpha: (dark ? 0.50 : 0.28) * opacity),
      richOuterRim: true,
    );
    canvas.restore();
    canvas.restore();
  }

  void _paintSweepSoft(Canvas canvas, Size size) {
    final angle = progress * math.pi * 2;
    final rect = (Offset.zero & size).inflate(1.8);
    final rrect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(radius + 1.8),
    );
    canvas.saveLayer(
      rect.inflate(22),
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: 6,
          sigmaY: 6,
          tileMode: ui.TileMode.decal,
        ),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.6
      ..shader = SweepGradient(
        colors: [
          Colors.transparent,
          Colors.transparent,
          tone.withValues(alpha: dark ? 0.56 : 0.42),
          Colors.transparent,
        ],
        stops: const [0.0, 0.70, 0.93, 1.0],
        transform: GradientRotation(angle),
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ComposerAuraBackPainter oldDelegate) =>
      oldDelegate.fx != fx ||
      oldDelegate.tone != tone ||
      oldDelegate.progress != progress ||
      oldDelegate.dark != dark ||
      oldDelegate.radius != radius ||
      oldDelegate.reducedMotion != reducedMotion;
}

class _ComposerAuraFrontPainter extends CustomPainter {
  const _ComposerAuraFrontPainter({
    required this.fx,
    required this.tone,
    required this.progress,
    required this.dark,
    required this.radius,
    required this.reducedMotion,
  });

  final TextComposerAuraFx fx;
  final Color tone;
  final double progress;
  final bool dark;
  final double radius;
  final bool reducedMotion;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    switch (fx) {
      case TextComposerAuraFx.embers:
        if (!reducedMotion) _paintSparks(canvas, size);
      case TextComposerAuraFx.frost:
        _paintFrostInnerCorners(canvas, size);
      case TextComposerAuraFx.sweep:
        if (!reducedMotion) _paintSweepRing(canvas, size);
      case TextComposerAuraFx.glitch:
        if (!reducedMotion) _paintGlitchRim(canvas, size);
      case TextComposerAuraFx.mist:
      case TextComposerAuraFx.pulse:
      case TextComposerAuraFx.none:
        break;
    }
  }

  void _paintSparks(Canvas canvas, Size size) {
    const specs = [
      (0.12, 0.00, 2.6, 1.0),
      (0.28, 0.29, 2.2, 0.88),
      (0.49, 0.54, 2.7, 1.05),
      (0.68, 0.17, 2.1, 0.82),
      (0.85, 0.72, 2.5, 0.96),
    ];
    final core = Color.lerp(tone, const Color(0xFFFFE8C2), 0.38)!;
    for (final (xFrac, offset, r, drift) in specs) {
      final p = (progress + offset) % 1.0;
      final opacity = p < 0.18
          ? (p / 0.18) * 0.95
          : (p < 0.82
                ? 0.95 - ((p - 0.18) / 0.64) * 0.60
                : 0.35 * (1.0 - (p - 0.82) / 0.18));
      if (opacity <= 0.01) continue;
      final eased = Curves.easeOut.transform(p);
      final x = size.width * xFrac + eased * 12.0 * drift;
      final y = 1.0 - eased * 28.0;
      final scale = p < 0.18 ? 0.4 + 0.6 * (p / 0.18) : 1.0 - 0.72 * p;
      canvas.drawCircle(
        Offset(x, y),
        r * 2.4 * scale,
        Paint()
          ..color = tone.withValues(alpha: 0.52 * opacity)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.2),
      );
      canvas.drawCircle(
        Offset(x, y),
        r * 0.65 * scale,
        Paint()..color = core.withValues(alpha: opacity),
      );
    }
  }

  void _paintFrostInnerCorners(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    // Exact Skia reproduction of CSS `.cfx-frost-rim` inset box-shadow:
    // clip to the 18px shell and blur an inverted even-odd frame so crystalline
    // frost creeps evenly inward along all 4 rims & concentrates smoothly at corners.
    canvas.save();
    canvas.clipRRect(rrect);
    final invertedRim = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect((Offset.zero & size).inflate(32))
      ..addRRect(rrect);
    canvas.drawPath(
      invertedRim,
      Paint()
        ..color = tone.withValues(alpha: dark ? 0.38 : 0.30)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 11),
    );
    canvas.restore();
  }

  void _paintSweepRing(Canvas canvas, Size size) {
    final angle = progress * math.pi * 2;
    final rect = (Offset.zero & size).inflate(0.5);
    final rrect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(radius + 0.5),
    );
    final hot = Color.lerp(tone, Colors.white, dark ? 0.65 : 0.30)!;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..shader = SweepGradient(
        colors: [
          Colors.transparent,
          Colors.transparent,
          tone.withValues(alpha: 0.40),
          hot.withValues(alpha: 0.96),
          tone.withValues(alpha: 0.46),
          Colors.transparent,
        ],
        stops: const [0.0, 0.66, 0.84, 0.955, 0.99, 1.0],
        transform: GradientRotation(angle),
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  void _paintGlitchRim(Canvas canvas, Size size) {
    if (progress < 0.855 || progress >= 0.92) return;
    final firstHalf = progress < 0.888;
    final shift = firstHalf ? 1.5 : -1.5;
    final baseRect = (Offset.zero & size).inflate(0.5);
    final rad = Radius.circular(radius + 0.5);

    // Subtle outer glow matching CSS `0 0 14px color-mix(tone 34%)`
    canvas.drawRRect(
      RRect.fromRectAndRadius(baseRect.shift(Offset(shift, 0)), rad),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..color = tone.withValues(alpha: dark ? 0.34 : 0.24)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    // Soft translucent chromatic rim echoes (matching CSS 0.52 alpha)
    canvas.drawRRect(
      RRect.fromRectAndRadius(baseRect.shift(Offset(shift - 2.5, 0)), rad),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..color = (firstHalf
            ? const Color(0x78FF285F)
            : const Color(0x7800DCFF)),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(baseRect.shift(Offset(shift + 2.5, 0)), rad),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..color = (firstHalf
            ? const Color(0x7800DCFF)
            : const Color(0x78FF285F)),
    );
    // Primary shifted rim
    canvas.drawRRect(
      RRect.fromRectAndRadius(baseRect.shift(Offset(shift, 0)), rad),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.35
        ..color = firstHalf
            ? tone.withValues(alpha: 0.72)
            : const Color(0x9900DCFF),
    );
  }

  @override
  bool shouldRepaint(covariant _ComposerAuraFrontPainter oldDelegate) =>
      oldDelegate.fx != fx ||
      oldDelegate.tone != tone ||
      oldDelegate.progress != progress ||
      oldDelegate.dark != dark ||
      oldDelegate.radius != radius ||
      oldDelegate.reducedMotion != reducedMotion;
}
