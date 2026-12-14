import 'dart:math' as math;

import 'package:flutter/material.dart';

enum RidgeSky {
  clear,
  dawn,
  snow,
  meteor,
  celebration;

  static RidgeSky choose(DateTime now, int roll) {
    if ((now.month == 1 && now.day == 1) ||
        (now.month == 12 && now.day == 31 && now.hour >= 18)) {
      return celebration;
    }
    if (roll < 5 && (now.month == 12 || now.month <= 2)) return snow;
    if (roll < 9 && now.hour >= 5 && now.hour < 9) return dawn;
    if (roll < 7 && (now.hour >= 21 || now.hour < 5)) return meteor;
    return clear;
  }
}

/// 山景是静态底图，天空只画一次短动画。禁用动画时保持原图。
class RidgeSkyArt extends StatelessWidget {
  const RidgeSkyArt({
    super.key,
    required this.sky,
    required this.color,
    required this.child,
  });
  final RidgeSky sky;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (sky == RidgeSky.clear || MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    return TweenAnimationBuilder<double>(
      key: ValueKey(sky),
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: sky == RidgeSky.meteor ? 2400 : 5400),
      child: RepaintBoundary(child: child),
      builder: (_, t, base) => CustomPaint(
        foregroundPainter: _SkyPainter(sky, color, t),
        child: base,
      ),
    );
  }
}

class _SkyPainter extends CustomPainter {
  const _SkyPainter(this.sky, this.color, this.t);
  final RidgeSky sky;
  final Color color;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1 || size.isEmpty) return;
    final w = size.width, h = size.height;
    final fade = math.sin(t * math.pi);
    final ink = Paint()..strokeCap = StrokeCap.round;
    void line(Offset a, Offset b, double opacity) {
      ink.color = color.withValues(alpha: opacity * fade);
      canvas.drawLine(a, b, ink);
    }

    Offset at(double x, double y) => Offset(w * x, h * y);
    switch (sky) {
      case RidgeSky.clear:
        return;
      case RidgeSky.meteor:
        final p = at(.9 - .52 * t, .09 + .31 * t);
        for (var i = 0; i < 16; i++) {
          final step = at(.009, -.0054);
          line(
            p + step * i.toDouble(),
            p + step * (i + 1.0),
            .83 * (1 - i / 16),
          );
        }
        canvas.drawCircle(p, 1.4, ink..color = color.withValues(alpha: fade));
      case RidgeSky.dawn:
        for (var i = 0; i < 4; i++) {
          final p = at(
            .28 + .52 * t - i * .03,
            .27 - .11 * t + .042 * math.sin(i * 2),
          );
          final dy = 1.9 * math.cos(t * 31 + i);
          line(p, p + Offset(-3.2, dy), .82);
          line(p, p + Offset(3.2, dy), .82);
        }
      case RidgeSky.snow:
        for (var i = 0; i < 26; i++) {
          final y = ((i * .31) % 1) * .34 + .42 * t;
          final x = .25 + (i * .413 % 1) * .67 + .016 * math.sin(i + t * 9);
          canvas.drawCircle(
            at(x, y),
            .55 + i % 3 * .24,
            ink..color = color.withValues(alpha: fade * (.33 + i % 4 * .14)),
          );
        }
      case RidgeSky.celebration:
        for (var i = 0; i < 3; i++) {
          final u = (t - i * .21) * 1.8;
          if (u <= 0 || u >= 1) continue;
          final p = at(.38 + i * .21, .24 - .08 * (i % 2) + u * u * .15);
          for (var j = 0; j < 14; j++) {
            final radius = h * (.1 + j % 2 * .05) * math.sqrt(u);
            final d = Offset.fromDirection(
              j * math.pi / 7 + i.toDouble(),
              radius,
            );
            line(p + d * (.64 + u * .35), p + d, 1 - u * u);
          }
        }
    }
  }

  @override
  bool shouldRepaint(_SkyPainter old) =>
      sky != old.sky || color != old.color || t != old.t;
}
