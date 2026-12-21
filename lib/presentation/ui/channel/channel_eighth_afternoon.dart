part of 'channel_shader_worlds.dart';

/// 星期八的午后。草地、窗外云层和镜中月夜在着色器里绘制。
/// 纱帘与浮尘沿用烘焙时的 1800 × 900 投影坐标。
abstract final class _EighthAfternoon {
  static Rect lens(
    double aspect,
    ({double left, double width}) stage,
    bool hall,
    double mouseX,
    double mouseY,
  ) {
    final w = .972 * math.min(1.0, aspect / 2);
    final h = .972 * math.min(1.0, 2 / aspect);
    final focus = hall ? .59 : .408;
    final left = (focus - w * (stage.left + .5 * stage.width)).clamp(
      .009,
      1 - w - .009,
    );
    final top = (1 - h) * (hall ? .52 : .427);
    return Rect.fromLTWH(left + .009 * mouseX, top + .007 * mouseY, w, h);
  }

  static void paint(
    Canvas c,
    Size size,
    Rect lens,
    ui.Image atlas,
    double t,
    bool hall,
  ) {
    c.save();
    c.scale(
      size.width / (1800 * lens.width),
      size.height / (900 * lens.height),
    );
    c.translate(-1800 * lens.left, -900 * lens.top);
    if (hall) {
      for (var i = 3; i >= 0; i--) {
        _drape(
          c,
          t,
          true,
          342 + 258.0 * i,
          69,
          const [61.0, 51.0, 43.0, 23.0][i],
          i,
        );
      }
    } else {
      _drape(c, t, false, 563, 103, 91, 0);
    }
    _pollen(c, t);
    final a = t * .431 + 1.68, b = t * .347 - .77;
    _butterfly(
      c,
      (hall ? 946 : 977) + 212 * math.sin(a) + 44 * math.cos(2.1 * a),
      (hall ? 682 : 652) + 76 * math.cos(1.62 * a) + 26 * math.sin(t * 1.74),
      16.1 + 3 * math.sin(a * 1.44),
      t,
      math.cos(a) > 0,
      -.23 + .26 * math.sin(1.86 * a),
      true,
    );
    _butterfly(
      c,
      (hall ? 665 : 355) +
          (hall ? 142 : 146) * math.sin(b) +
          22 * math.cos(t * 1.43),
      (hall ? 543 : 487) + 92 * math.sin(b * 1.513) + 14 * math.sin(2.48 * t),
      10 + 2 * math.cos(1.54 * b),
      t * 1.21,
      math.cos(b) > 0,
      -.14 + .28 * math.cos(t * .93),
      false,
    );
    c.restore();
  }

  // A pinned grid with staggered folds. Reuse its topology and scratch buffers
  // across windows. Vertices.raw copies the data before the next panel.
  static const _cols = 56, _rows = 16, _count = (_cols + 1) * (_rows + 1);
  static final _positions = Float32List(2 * _count);
  static final _colors = Int32List(_count);
  static final _indices = Uint16List.fromList([
    for (var i = 0; i < _cols; i++)
      for (var j = 0; j < _rows; j++) ..._cell(i * (_rows + 1) + j),
  ]);
  static List<int> _cell(int k) {
    final next = k + _rows + 1;
    return [k, next, next + 1, next + 1, k + 1, k];
  }

  static void _drape(
    Canvas canvas,
    double time,
    bool hall,
    double rail,
    double width,
    double depth,
    int lag,
  ) {
    final t = time * .875 - lag * .81;
    final a = hall ? -.164 : .021;
    final focal = hall ? .661 : .612;
    final height = hall ? 133 : 140;
    final horizon = hall ? .399 : .318;
    final zScale = 1800 * focal * math.sqrt(1 + a * a);
    for (var row = 0; row <= _rows; row++) {
      final v = row / _rows;
      final force =
          .74 +
          .22 * math.sin(t - .74 * v) +
          .117 * math.sin(2.11 * t - .36 - 2.1 * v);
      final wind = force * v * v;
      final lift =
          4 * v * math.sin(t * 1.04 + 3.7 * v) + .294 * depth * wind * force;
      final drape = 15 * math.sin(v * math.pi);
      for (var col = 0; col <= _cols; col++) {
        final u = col / _cols;
        final offset = col * (_rows + 1) + row;
        final ripple = math.sin(4 * u + 5 * v - 1.4 * t);
        final fold =
            2 *
            math.pi *
            (5.69 * u +
                .085 * math.sin(15.2 * u + 1.74 * v) +
                .091 * ripple +
                .121 * v * math.sin(t * 1.91 - 3.67 * v + u * 4.66));
        final sheet = math.sin(fold) + .265 * math.sin(2 * fold + .44 * v);
        final dx =
            (hall ? -185 : -338) +
            sheet * (2.37 + 2.51 * v) +
            v * v * 13.3 +
            depth * wind * (1 - .063 * u) +
            v * 9.6 * ripple +
            (.61 * math.sin(5 * v + 4 * u - t) * v + .59 * force) * drape;
        final y =
            rail -
            width * u * (.64 + .39 * v) -
            10 * wind +
            1.42 * v * math.sin(fold * .621 - 1.92 * v + t);
        final z =
            264 -
            245 * v +
            v * v * (3.74 * math.sin(12.5 * u + t - .82) + 2.5 * sheet) +
            lift;
        final inv = 1 / (dx * a + y);
        _positions[2 * offset] = 900 + 1800 * focal * (dx - y * a) * inv;
        _positions[2 * offset + 1] =
            900 * horizon - zScale * (z - height) * inv;
        final side = math.sin(fold + .44 * math.sin(fold));
        final hem = row == _rows;
        final edge = col == 0 || col == _cols;
        final brightness =
            .902 +
            .066 * side +
            .071 * math.cos(fold - .63) +
            .017 * math.sin(2 * fold + v * 1.74) +
            .043 * math.sin(v * 5.2 + u * 4 + .22 * time) -
            (hem ? .074 : 0) -
            (edge ? .018 : 0);
        final opacity =
            .546 +
            .142 * side +
            .068 * math.cos(fold * 1.565) +
            (hem ? .182 : 0) +
            (edge ? .11 : 0);
        _colors[offset] =
            (_byte(opacity) << 24) |
            (_byte(brightness * (hall ? 1.029 : 1.076)) << 16) |
            (_byte(brightness * (hall ? 1.024 : 1.036)) << 8) |
            _byte(brightness * (hall ? 1.002 : .947));
      }
    }
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      _positions,
      colors: _colors,
      indices: _indices,
    );
    canvas.drawVertices(mesh, BlendMode.dst, Paint());
    mesh.dispose();
  }

  static int _byte(double value) => (value * 255).round().clamp(0, 255);
  static final _dust = List<double>.generate(
    124 * 5,
    (i) => (math.sin(i * 34.13 + 93.8) * 31757.34) % 1,
    growable: false,
  );

  static void _pollen(Canvas c, double t) {
    // Keep every mote in the same render pass. On Windows Impeller,
    // screen blending can flush the entire backdrop for each tiny oval.
    // With near-white pollen, source-over looks virtually identical.
    final paint = Paint();
    for (var j = 0; j < _dust.length; j += 5) {
      final size = _dust[j + 2], phase = _dust[j + 3], h = _dust[j + 4];
      final x =
          (_dust[j] * 1940 + t * (8 + 13 * size)) % 1940 -
          65 +
          16 * math.sin(phase * 18 + t * .35);
      final y =
          59 +
          _dust[j + 1] * 834 +
          29 * math.sin(t * .54 + 17 * phase) +
          18 * math.cos(t * .21 + x * .0043);
      final d = (y - x * .541 - 106) / 230;
      final alpha =
          (.49 +
              .29 * math.cos(14 * h + t * .96) +
              .18 * math.sin(phase * 5 + t * 1.21)) *
          (.43 + .64 * math.exp(-d * d));
      if (alpha < .048) continue;
      final r = .58 + 2.23 * size * size;
      paint.color = const Color(0xFFFFFEF6).withAlpha(_byte(alpha));
      c.save();
      c.translate(x, y);
      c.rotate(phase * 6 + math.sin(t * .89 + 10 * h));
      c.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 2.88 * r, height: 1.14 * r),
        paint,
      );
      c.restore();
    }
  }

  static final _wing = Path()
    ..moveTo(-.11, 0)
    ..cubicTo(.26, .52, .71, 1.23, .13, 1.25)
    ..cubicTo(-.34, 1.22, -.43, .76, -.45, .68)
    ..cubicTo(-1.13, .81, -1.05, .19, -.11, 0)
    ..close();
  static void _butterfly(
    Canvas c,
    double x,
    double y,
    double size,
    double t,
    bool right,
    double tilt,
    bool orange,
  ) {
    final beat = .37 + .96 * math.sin(29 * t + .46 * math.sin(6 * t));
    final fill = Paint()
      ..color = orange ? const Color(0xEDD85D13) : const Color(0xD6EACE45);
    final line = Paint()
      ..color = orange ? const Color(0xED702615) : const Color(0xD6BE8B21)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .083;
    c.save();
    c.translate(x, y + math.sin(t * 29) * size * .087);
    c.rotate(tilt);
    c.scale(right ? size : -size, size);
    for (final side in const [-1, 1]) {
      final flap = beat + side * .09;
      final spread = side * math.cos(flap);
      c.save();
      c.scale(1, spread * .49 - math.sin(flap) * .79);
      c.skew(math.sin(tilt) * .12 - .324 * spread, .129);
      c.drawPath(_wing, fill);
      c.drawPath(_wing, line);
      c.drawCircle(
        const Offset(.26, 1.12),
        .075,
        Paint()..color = const Color(0xFFFFEFB2),
      );
      c.restore();
    }
    c.drawLine(
      const Offset(-.46, 0),
      const Offset(.21, 0),
      line
        ..strokeWidth = .106
        ..color = const Color(0xFF482215),
    );
    c.restore();
  }
}
