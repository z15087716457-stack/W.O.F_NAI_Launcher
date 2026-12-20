import 'dart:math' as math;
import 'dart:ui' as ui;

/// Shared timing, camera and atlas layout for Level 0 and the atrium.
abstract final class ChannelBackrooms {
  static const duration = 3.82;
  static const chairChange = 1.72 / duration;

  static double _smooth(double a, double b, double t) {
    final x = ((t - a) / (b - a)).clamp(0.0, 1.0);
    return x * x * (3 - 2 * x);
  }

  static double _off(double t, double a, double b, double c, double d) =>
      _smooth(a, b, t) * (1 - _smooth(c, d, t));

  // The seat moves entirely inside the 660 ms interruption.
  static double blackout(double progress) =>
      _off(progress * duration, 1.19, 1.42, 2.08, 2.34);

  static double _dip(double t, double center, double width) {
    final x = (t - center) / width;
    return math.exp(-x * x);
  }

  // Each 2304 × 1600 band stores a 2:1 room, then three inset renders.
  // The last 800 rows store both matching light/depth maps at half scale.
  static const _office = [
    ui.Rect.fromLTWH(1160, 592, 432, 352),
    ui.Rect.fromLTWH(880, 536, 256, 192),
    ui.Rect.fromLTWH(560, 576, 472, 424),
  ];
  static const _atrium = [
    ui.Rect.fromLTWH(1248, 384, 544, 424),
    ui.Rect.fromLTWH(864, 304, 160, 128),
    ui.Rect.fromLTWH(1296, 336, 544, 424),
  ];
  static const _insets = [16.0, 608.0, 912.0];
  static int get chairCount => _insets.length;

  static void bind(
    ui.FragmentShader shader, {
    required double w,
    required double h,
    required double t,
    required ({double left, double width}) stage,
    required bool atrium,
    required double mouseX,
    required double mouseY,
    required int chair,
    required double progress,
  }) {
    // Hold the vanishing point and the chair between the side panels.
    final aspect = w / h;
    final tight = ((1 - stage.width) / .53).clamp(0.0, 1.0);
    final halfHeight = atrium ? .768 : .68;
    final width = math.min(
      math.min(1.54, aspect * halfHeight),
      math.max(.963, aspect * (.4815 + (halfHeight - .4815) * tight)),
    );
    final height = 2 * width / aspect;
    final visible = stage.width * width;
    final focus = ((.96 - visible) / .425).clamp(0.0, 1.0);
    // Keep the top of the chair below the welcome hint in the office.
    // On portrait surfaces leave room for both near seats at the edges.
    final center = atrium
        ? math.max(.5 + .11 * focus, .903 - visible / 2)
        : .5 - .06 * focus;
    final offset = (.5 - stage.left - stage.width / 2) * width;
    final margin = width / 2 - .28;
    final centerX = (center + offset).clamp(margin, 1 - margin);
    final centerY =
        .5 -
        (atrium ? 0 : .075) * focus +
        (atrium ? -.06 : .1) * (1 - height).clamp(0.0, 1.0);
    final panX =
        .0086 * mouseX + .0026 * math.sin(.39 * t) + .0017 * math.sin(.717 * t);
    final panY =
        .0092 * mouseY +
        .0033 * math.sin(.484 * t) +
        .0011 * math.sin(1.67 * t);

    // The ballasts drift independently. Distant circuits go dark first.
    final elapsed = duration * progress;
    final near =
        (.988 +
            .024 * math.sin(1.31 * t) +
            .007 * math.cos(3.57 * t) -
            .075 * _dip(t % 13.5, 6.02, .33)) *
        (1 - _off(elapsed, .96, 1.39, 2.13, 2.68));
    final middle =
        (.937 +
            .052 * math.sin(1.872 * t + 1.143) -
            .485 * _dip(t % 16.4, 4.6, .47)) *
        (1 - _off(elapsed, .47, .88, 2.62, 3.14));
    final far =
        (.917 + .071 * math.cos(1.731 * t) - .625 * _dip(t % 21.1, 11.5, .68)) *
        (1 - _off(elapsed, .015, .42, 3.07, 3.77));
    final box = (atrium ? _atrium : _office)[chair];
    shader
      ..setFloat(0, w)
      ..setFloat(1, h)
      ..setFloat(2, t)
      ..setFloat(3, centerX)
      ..setFloat(4, centerY)
      ..setFloat(5, width)
      ..setFloat(6, height)
      ..setFloat(7, atrium ? 1 : 0)
      ..setFloat(8, panX)
      ..setFloat(9, panY)
      ..setFloat(10, near)
      ..setFloat(11, middle)
      ..setFloat(12, far)
      ..setFloat(13, box.left)
      ..setFloat(14, box.top)
      ..setFloat(15, box.width)
      ..setFloat(16, box.height)
      ..setFloat(17, _insets[chair])
      ..setFloat(18, 1164);
  }
}
