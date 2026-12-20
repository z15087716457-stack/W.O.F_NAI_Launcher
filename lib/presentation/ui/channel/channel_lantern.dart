part of 'channel_shader_worlds.dart';

/// 浮灯古城 · 长夜未央。远灯与雾在着色器里按深度分层，
/// 近灯、点击放飞的灯和屋檐都使用同一套 2000 × 1000 投影。
class _LanternDrift {
  _LanternDrift(this.state, this.stageWidth);

  final double stageWidth;

  final ChannelShaderInteractionState state;

  static Rect lens(
    double aspect,
    ({double left, double width}) stage,
    bool gallery,
    double mouseX,
    double mouseY,
  ) {
    final w = .967 * math.min(4 / 3, aspect / 2);
    final h = .967 * math.min(1.0, 8 / (3 * aspect));
    final tight = ((.94 - w * stage.width) / .58).clamp(0.0, 1.0);
    // Keep the moon and the silk lamp in the exposed part of the gallery.
    final center =
        .5 - (gallery ? .179 - .021 * (1 - stage.width) : .003) * tight;
    final left = center - (stage.left + stage.width * .5) * w;
    final top = math.min((1 - h) * .5, gallery ? .061 : .089);
    return Rect.fromLTWH(
      (left + .008 * mouseX).clamp(-.148, 1.148 - w),
      top + .006 * mouseY,
      w,
      h,
    );
  }

  // Projected position, width, sway phase and vertical speed. The ten
  // nearest lanterns are placed relative to the roofs, bridge and moon.
  static final _paths = _makePaths();
  static List<(double, double, double, double, double)> _makePaths() {
    final r = math.Random(720);
    return [
      for (int i = 0; i < 40; i++)
        (
          r.nextDouble() * 2090 - 45,
          r.nextDouble() * 1400 - 175,
          9 + r.nextDouble() * 11,
          r.nextDouble() * 6.283,
          5 + r.nextDouble() * 6,
        ),
      (731, 308, 19, 2.416, 6.70),
      (1046, 183, 24, 4.569, 13.73),
      (839, 906, 24, 2.34, 8.22),
      (303, 479, 27, 1.67, 11.32),
      (1175, 645, 26, 4.725, 13.46),
      (1835, 932, 31, .425, 10.68),
      (588, 846, 40, .423, 21.17),
      (1448, 401, 74, 4.572, 34.38),
      (1632, -82, 87, 3.451, 33.6),
      (728, 1190, 121, 5.503, 35.45),
    ];
  }

  // The largest lanterns blend the two elevations at eye height.
  // drawRawAtlas records the values synchronously; reuse the scratch buffer.
  static const _burst = 7;
  static final _capacity =
      _paths.length * 2 + _burst * ChannelShaderInteractionState._waveCount;
  static final _transforms = Float32List(_capacity * 4);
  static final _rects = Float32List(_capacity * 4);
  static final _colors = Int32List(_capacity);
  int _count = 0;
  // Sprite coordinates are in the original sheet, independent of quality.
  late final double _density;

  void _lamp(
    double x,
    double y,
    double width,
    double roll,
    double opacity,
    double glow,
  ) {
    if (opacity <= 0 || y < -width * 2 || y > 1000 + width * 2) return;
    final edge = width > 21 ? 256.0 : 96.0;
    final topView = width <= 21
        ? (y > 410 ? 1.0 : 0.0)
        : ((y - 294) / 260).clamp(0.0, 1.0);
    // Keep the opaque paper continuous as the flame comes into view.
    if (topView < 1) {
      _sprite(
        x,
        y,
        width,
        roll,
        opacity * (1 - topView * topView),
        glow,
        edge,
        1256,
      );
    }
    if (topView > 0) {
      _sprite(x, y, width, roll, opacity * topView, glow, edge, 1256 + edge);
    }
  }

  void _sprite(
    double x,
    double y,
    double width,
    double roll,
    double opacity,
    double glow,
    double edge,
    double left,
  ) {
    final top = edge == 256 ? 2528.0 : 2784.0;
    left *= _density;
    edge *= _density;
    final s = 5.12 * width / edge;
    final a = s * math.cos(roll), b = s * math.sin(roll);
    final i = 4 * _count;
    _transforms[i] = a;
    _transforms[i + 1] = b;
    _transforms[i + 2] = x - (a - b) * edge * .5;
    _transforms[i + 3] = y - (b + a) * edge * .5;
    _rects[i] = left;
    _rects[i + 1] = top * _density;
    _rects[i + 2] = left + edge;
    _rects[i + 3] = top * _density + edge;
    final alpha = (opacity.clamp(0.0, 1.0) * 255).round();
    _colors[_count++] =
        (alpha << 24) |
        0xff0000 |
        ((224 + 30 * glow).round() << 8) |
        (174 + 78 * glow).round();
  }

  void paint(
    Canvas canvas,
    Size size,
    Rect lens,
    ui.Image atlas,
    double t,
    bool gallery,
  ) {
    canvas.save();
    _density = atlas.width / 2048;
    canvas.scale(
      size.width / (2000 * lens.width),
      size.height / (1000 * lens.height),
    );
    canvas.translate(-2000 * lens.left, -1000 * lens.top);
    if (!gallery) {
      // Draw the nearest lanterns inside the open canvas on compact layouts.
      final framing = ((.56 - lens.width * stageWidth) / .24).clamp(0.0, 1.0);
      for (final (x, y, s, k, speed) in _paths) {
        final v = 1225 - (1225 - y + t * speed) % 1400;
        if (v < -s * 2 || v > 1000 + s * 2) continue;
        final gust = math.sin(t * .24 + k) + .37 * math.sin(t * .41 + k * .61);
        final u =
            x +
            (s >= 40 ? (1000 - x) * .42 * framing : 0) +
            (5 + s * .42) * (gust - math.sin(k) - .37 * math.sin(k * .61)) +
            (y - v) * .043;
        final parallax = math.min(2.0, s * .055);
        final fade = s < 18 ? (.5 + v * .006).clamp(.15, 1.0) : 1.0;
        _lamp(
          u - 8 * state.mouseX * parallax,
          v - 3 * state.mouseY * parallax,
          s,
          .091 * math.sin(t * .87 + k) + .042 * gust,
          fade,
          .52 + .24 * math.sin(t * 3 + k) + .23 * math.cos(k * 13),
        );
      }
    }
    for (final wave in state._waves) {
      if (wave.age >= 1) continue;
      final origin =
          lens.topLeft +
          Offset(
            (wave.x + 1) * .5 * lens.width,
            (wave.y + 1) * .5 * lens.height,
          );
      // Launch from the open bay, never through a column or the floor.
      final x = gallery
          ? (origin.dx * 2000).clamp(687.0, 905.0)
          : origin.dx * 2000;
      final y = gallery
          ? (origin.dy * 1000).clamp(327.0, 650.0)
          : origin.dy * 1000;
      for (int i = 0; i < _burst; i++) {
        final p = wave.age, k = i * 5.37;
        final a =
            x +
            (i - 3) * (gallery ? 16 + 9 * p : 22 + 43 * p) +
            7 * math.sin(p * 4 + k);
        final b = y - p * (158 + 65 * math.sin(k)) + 17 * math.cos(k);
        _lamp(
          a,
          b,
          (gallery ? 5.0 : 9.0) + i * 1.2,
          .12 * math.sin(k + 4 * p),
          wave.env() * (gallery ? .72 : 1),
          .7,
        );
      }
    }
    final ink = Paint()..filterQuality = FilterQuality.low;
    if (_count > 0) {
      canvas.drawRawAtlas(
        atlas,
        Float32List.sublistView(_transforms, 0, _count * 4),
        Float32List.sublistView(_rects, 0, _count * 4),
        Int32List.sublistView(_colors, 0, _count),
        BlendMode.modulate,
        null,
        ink,
      );
    }
    canvas.translate(-17.2 * state.mouseX, -7.3 * state.mouseY);
    if (!gallery) {
      // Transparent corners belong in front of passing lanterns. Store
      // just their occupied rectangles, in pixels of the 2048 × 768 plate.
      void corner(Rect source, double left, double top) {
        canvas.drawImageRect(
          atlas,
          Rect.fromLTRB(
            source.left * _density,
            source.top * _density,
            source.right * _density,
            source.bottom * _density,
          ),
          Rect.fromLTWH(
            (left - 256) * 1000 / 768,
            top * 1000 / 768,
            source.width * 1000 / 768,
            source.height * 1000 / 768,
          ),
          ink,
        );
      }

      corner(const Rect.fromLTWH(1280, 1824, 712, 202), 0, 0);
      corner(const Rect.fromLTWH(1240, 2028, 808, 256), 0, 512);
      corner(
        const Rect.fromLTWH(1280, 2286, 352, 220),
        1480 + 1.9 * math.sin(.83 * t),
        0,
      );
    }
    _drips(canvas, t, gallery);
    canvas.restore();
  }

  static void _drips(Canvas canvas, double t, bool gallery) {
    final path = ui.Path();
    final count = gallery ? 128 : 42;
    for (int i = 0; i < count; i++) {
      final q =
          (t * (gallery ? .52 + .06 * (i % 7) : .15 + .029 * (i % 7)) +
              i * .61803399) %
          1;
      final u = (i * .29411791 + i * i * .08123) % 1;
      if (gallery) {
        if (q > .21) continue;
        final x = 298 + 827 * u, y = 504 + (1596 - x) * .248;
        final h = 1.24 - x * .00065;
        if (q < .064) {
          final d = (1 - q / .064) * 99 * h;
          path
            ..moveTo(x + d * .09, y - d)
            ..relativeLineTo(-1, 9 * h);
        } else {
          final r = (q - .064) / .146;
          for (int k = -2; k <= 2; k++) {
            path
              ..moveTo(
                x + r * k * 9 * h,
                y - r * (1 - r) * h * (42 - 6 * k.abs()),
              )
              ..relativeLineTo(.7 * k * h, .62 * h);
          }
        }
      } else if (q < .15) {
        final x = 54 + 413 * u;
        final d = q / .15;
        path
          ..moveTo(x - d * 10, 131 - x * .225 + d * d * 938)
          ..relativeLineTo(-.31, 1 + d * 20);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.56
        ..strokeCap = StrokeCap.round
        ..color = const Color(0x91cce8ff),
    );
  }
}
