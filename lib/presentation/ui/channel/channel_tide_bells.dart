part of 'channel_shader_worlds.dart';

/// 千瀑水都 · 潮汐钟。水门和花港共享 1800 × 900 镜头与一次惊鸥的时钟。
class _TideBells {
  const _TideBells(this.elapsed);

  static const duration = 12.0;
  static const retrigger = 1.55;
  final double elapsed;

  static Rect lens(
    double aspect,
    ({double left, double width}) stage,
    bool harbor,
    double mouseX,
    double mouseY,
  ) {
    final w = .972 * math.min(1.0, aspect / 2);
    final h = .972 * math.min(1.0, 2 / aspect);
    final tight = ((.94 - stage.width * w) / .63).clamp(0.0, 1.0);
    // Keep the lamp and clock in the opening between the glass side panels.
    final center = .5 + (harbor ? -.124 : .107) * tight;
    final left = center - w * (stage.left + .5 * stage.width);
    // Leave room for pointer movement even with a wide, asymmetric viewport.
    final x = left.clamp(.009, 1 - w - .009) + .009 * mouseX;
    final y = (1 - h) * (harbor ? .602 : .44) + .007 * mouseY;
    return Rect.fromLTWH(x, y.clamp(0.0, 1 - h), w, h);
  }

  static void bind(ui.FragmentShader s, double t, double progress) {
    final age = progress * duration;
    final glow = progress >= 1
        ? 0.0
        : math.exp(-.91 * age) * (.56 + .44 * math.cos(6.3 * age));
    final u = (t * .013 + .339) % 1;
    final near = 1.095 + .211 * u;
    final bob = 1.28 * math.sin(t * 1.41);
    s
      ..setFloat(8, glow)
      ..setFloat(9, 221 + 2026 * u)
      ..setFloat(10, 714 + 92 * u + bob)
      ..setFloat(11, near)
      ..setFloat(12, 787 - 121 * math.sin(t * .021 + .9))
      ..setFloat(13, 643 + 9 * math.cos(t * .039) + bob)
      ..setFloat(14, -.39)
      ..setFloat(15, (t * 1.57 / (2 * math.pi) * 48).floor() % 48.0);
  }

  // Deterministic offsets from the selected prototype, shared by all frames.
  static final _random = List<double>.generate(
    258,
    (i) => (math.sin(i * 213.4 + 75.32) * 84001) % 1,
    growable: false,
  );

  void paint(
    Canvas canvas,
    Size size,
    Rect lens,
    ui.Image atlas,
    double t,
    bool harbor,
  ) {
    final clip = Rect.fromLTWH(
      lens.left * 1800,
      lens.top * 900,
      lens.width * 1800,
      lens.height * 900,
    );
    canvas.save();
    canvas.scale(size.width / clip.width, size.height / clip.height);
    canvas.translate(-clip.left, -clip.top);
    _sails(canvas, atlas, t, harbor);
    _flock(canvas, clip.inflate(42), t, harbor);
    if (harbor) _petals(canvas, t);
    canvas.restore();
  }

  static void _sails(Canvas c, ui.Image atlas, double t, bool harbor) {
    final paint = Paint()..filterQuality = FilterQuality.low;
    final wake = ui.Path(), reflection = ui.Path();
    final sx = atlas.width / 1800;
    final sy = atlas.height / 3960;
    void sail(
      double x,
      double y,
      double scale, {
      bool reverse = false,
      bool ochre = false,
    }) {
      final dir = reverse ? -1.0 : 1.0;
      final water = y + .34 * math.sin(t * 2 + x);
      c.save();
      c.translate(x, water);
      c.rotate(.035 * math.sin(t * 1.3 + x) * dir);
      c.scale(scale * dir, scale);
      c.drawImageRect(
        atlas,
        Rect.fromLTWH(1710 * sx, (ochre ? 3700 : 3600) * sy, 86 * sx, 96 * sy),
        const Rect.fromLTWH(-43 / 1.8, -87 / 1.8, 86 / 1.8, 96 / 1.8),
        paint,
      );
      c.restore();
      for (var j = 0; j < 12; j++) {
        final f = (_random[j] + .21 * t) % 1;
        final dx = x - (5 + 53 * f) * scale * dir;
        final dy = water + (2 + 8 * f) * scale * (j.isEven ? -1 : 1);
        wake
          ..moveTo(dx, dy)
          ..lineTo(dx - 8 * dir * scale, dy);
        final v = _random[j * 4 + 80];
        final rx = x + math.sin(v * 47 + t * 2.3) * (1.5 + 6 * v) * scale;
        final ry = water + (v * 31 + 2) * scale;
        reflection
          ..moveTo(rx - 10 * (1 - v) * scale, ry)
          ..lineTo(rx + 8 * (1 - v) * scale, ry);
      }
    }

    if (harbor) {
      sail(872 + 47 * math.sin(.044 * t), 601 + 14 * math.sin(.044 * t), .49);
    } else {
      sail(536 + 41 * math.sin(t * .043), 614 + 18 * math.sin(t * .043), .66);
      sail(
        766 + 70 * math.cos(.056 * t),
        567 + 20 * math.sin(t * .056),
        .39,
        reverse: true,
      );
      sail(
        768 + 53 * math.sin(t * .043),
        647 - 8 * math.sin(t * .043),
        .79,
        reverse: true,
        ochre: true,
      );
      sail(493 - 33 * math.sin(t * .073), 547, .32);
      sail(818 + 22 * math.sin(t * .071), 600, .42, reverse: true);
      sail(49 + 31 * math.cos(.06 * t), 656, .41);
      sail(965 + 18 * math.sin(.034 * t), 375, .146);
      sail(462 + 42 * math.cos(.023 * t), 263, .21);
    }
    c.drawPath(
      wake,
      paint
        ..color = const Color(0x5adfffff)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .65,
    );
    c.drawPath(reflection, paint..color = const Color(0x39f3e9ca));
  }

  void _flock(Canvas canvas, Rect clip, double t, bool harbor) {
    final dark = ui.Path(),
        white = ui.Path(),
        shade = ui.Path(),
        tips = ui.Path();
    void gull(
      double x,
      double y,
      double s,
      double phase,
      double bank,
      bool light,
    ) {
      if (x < clip.left || x > clip.right || y < clip.top || y > clip.bottom) {
        return;
      }
      final a = math.sin(phase), b = math.sin(phase - .81);
      final turn = math.sin(bank) * s, span = math.cos(bank) * s;
      for (final i in const [-1.0, 1.0]) {
        final f = i > 0 ? .89 : 1.07;
        final elbow = -.105 - .323 * a * f, tip = -.014 - .58 * b * f;
        final dx = i * span, dy = i * turn;
        final wing = light ? (i > 0 ? white : shade) : dark;
        wing
          ..moveTo(x - .095 * s, y)
          ..quadraticBezierTo(
            x + dx * .21 - turn * elbow,
            y + dy * .21 + (elbow - .05) * span,
            x + dx * .52 - turn * elbow,
            y + dy * .52 + elbow * span,
          )
          ..quadraticBezierTo(
            x + dx * .79,
            y + dy * .79 + (elbow * .51 + tip * .46 - .045) * span,
            x + dx - turn * tip,
            y + dy + tip * span,
          )
          ..quadraticBezierTo(
            x + dx * .74,
            y + dy * .74 + (.51 * elbow + .49 * tip + .081) * span,
            x + dx * .48 - turn * elbow,
            y + dy * .48 + (elbow + .082) * span,
          )
          ..quadraticBezierTo(
            x + dx * .25,
            y + dy * .25 + (elbow + .079) * span,
            x + .071 * s,
            y + .074 * s,
          )
          ..lineTo(x - .18 * s, y + .143 * s)
          ..close();
        if (light) {
          tips
            ..moveTo(
              x + dx * .85 - turn * tip,
              y + dy * .85 + (tip * .71 + elbow * .29) * span,
            )
            ..lineTo(x + dx - turn * tip, y + dy + tip * span);
        }
      }
    }

    for (var i = 0; i < 19; i++) {
      final r = _random[i + 17], sp = _random[i + 128];
      final f = (t * (.013 + .008 * r) + i * .16 + sp * .23) % 1;
      final a = 6.1 * i + t * .46;
      final x = harbor ? 87 + f * 1430 : -90 + f * 2000;
      final y = harbor
          ? 124 + 199 * sp + 32 * math.sin(a * .46)
          : 119 + 106 * sp + 38 * math.sin(a * .39) + r * 12;
      if (harbor && (x < 435 || x > 1335)) continue;
      final k = harbor
          ? math.min(1.0, math.min((x - 435) / 53, (1335 - x) / 51))
          : 1.0;
      gull(
        x,
        y,
        k * (4.3 + 8.6 * r) * (.56 + .44 * math.sin(f * math.pi)),
        math.sin(a * .78) > .23 ? t * (8 + r * 3) + i : math.sin(a) * .23,
        .28 * math.sin(a),
        false,
      );
    }
    for (var i = 0; i < 4; i++) {
      final a = (t * .028 + i * .247 + .07) % 1;
      final wing = math.sin(math.pi * a);
      gull(
        2020 - 2310 * a,
        307 + 114 * math.sin(math.pi * a + i) + 36 * math.cos(t * .59 + 3 * i),
        (11 + 17 * wing * wing) * (.56 + _random[167 + i] * .64),
        .3 + math.sin(t * 8 + i) * math.max(.1, math.cos(a * 21 + i)),
        .29 * math.sin(a * 18 + i),
        true,
      );
    }
    if (elapsed < duration) {
      for (var i = 0; i < 58; i++) {
        final a = elapsed - _random[i + 200] * 1.16;
        if (a <= 0 || a >= 10) continue;
        final dx = (_random[i + 13] - .5) * 2;
        final x =
            (harbor ? 817.0 : 1227.0) +
            dx * (62 + 112 * a + 6 * a * a) +
            31 * math.sin(1.77 * a + 3 * i);
        final y =
            (harbor ? 509.0 : 384.0) -
            a * (51 + 78 * _random[i + 81]) +
            a * a * .96 +
            33 * math.sin(2.36 * a + i);
        gull(
          x,
          y,
          (5.7 + 1.77 * a + _random[i] * 3.7) *
              math.min(1.0, math.min(a * 3, 10 - a)),
          a * 11 + i,
          math.cos(a * 3 + 12 * i) * .44,
          i % 3 != 1,
        );
      }
    }
    final brush = Paint();
    canvas.drawPath(dark, brush..color = const Color(0xff253946));
    canvas.drawPath(shade, brush..color = const Color(0xffbdd2da));
    canvas.drawPath(white, brush..color = const Color(0xfffffbec));
    canvas.drawPath(
      tips,
      brush
        ..color = const Color(0xff314655)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .56,
    );
  }

  static void _petals(Canvas c, double t) {
    final brush = Paint();
    for (var i = 0; i < 17; i++) {
      final f = (_random[i + 35] + t * (.069 + .038 * _random[i + 74])) % 1;
      final x = 218 + 241 * _random[i] + f * 368 + 66 * math.sin(i + f * 9);
      final y = 238 + f * 588 + 11 * math.cos(i + 14 * f);
      final r = 2.96 * math.min(1.0, math.min(5 * f, 9 * (1 - f)));
      c.save();
      c.translate(x, y);
      c.rotate(i + 7.75 * f);
      c.drawOval(
        Rect.fromCenter(
          center: Offset.zero,
          width: 1.36 * r,
          height: 2 * r * (1 + .53 * math.sin(i + f * 22)),
        ),
        brush
          ..color = i.isOdd ? const Color(0xffee4884) : const Color(0xfffa939e),
      );
      c.restore();
    }
  }
}
