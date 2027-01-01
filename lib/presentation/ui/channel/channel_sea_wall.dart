part of 'channel_shader_worlds.dart';

/// 海平面以下。原稿居中占 2040 × 1000，两边补足 32:9。
/// 海堤、电梯、列车与货轮使用着色器中的深度遮挡。近景和车流共用其时钟。
abstract final class _SeaWall {
  static Rect lens(
    double aspect,
    ({double left, double width}) stage,
    bool roof,
    double mouseX,
    double mouseY,
  ) => Rect.fromCenter(
    center: const Offset(.5, .5),
    width: math.min(1.0, aspect / 3.6),
    height: math.min(1.0, 3.6 / aspect),
  );

  static const _tau = math.pi * 2;
  static final _cos = 1 / math.sqrt(1 + .236 * .236);
  static final _tilt = 1 / math.sqrt(1 + .288 * .288);

  // 米制模型的长焦相机，海面 z=680，旧城 z=0。
  static Offset _project(double x, double y, double z) {
    final v = (y + .236 * x) * _cos;
    final h = z - 341;
    final k = 4024 / (4650 + _tilt * (v - .288 * h));
    return Offset((x - .236 * y) * _cos * k, 528 - (.288 * v + h) * _tilt * k);
  }

  // Keep the seed of each layer independent of the first view visited.
  static final _traffic = math.Random(4721);
  static final _water = math.Random(121);
  static final _air = math.Random(774);
  static const _laneSpeeds = [17.5, 20.6, 26.2, 25.4, 21.2, 16.7];
  static final _cars = List.generate(
    156,
    (i) => (
      start: (i ~/ 6 + .79 * _traffic.nextDouble()) / 26,
      speed: _laneSpeeds[i % 6],
      length: _traffic.nextBool() ? 14 + 6 * _traffic.nextDouble() : 5.2,
      color: _colors[_traffic.nextInt(_colors.length)],
    ),
  );
  static const _colors = [
    Color(0xffe0deda),
    Color(0xffb0c0c5),
    Color(0xff4483a2),
    Color(0xffc0b28b),
    Color(0xff875743),
    Color(0xff415568),
    Color(0xffe7e1d6),
  ];
  static final _flock = List.generate(
    23,
    (i) => (
      x: _air.nextDouble(),
      y: _air.nextDouble(),
      size: _air.nextDouble(),
      phase: _tau * _air.nextDouble(),
    ),
  );
  static final _foam = List.generate(
    180,
    (i) => (
      x: _water.nextDouble(),
      y: _water.nextDouble(),
      phase: _tau * _water.nextDouble(),
    ),
  );

  static void paint(
    Canvas c,
    Size size,
    Rect lens,
    ui.Image atlas,
    double time,
    bool roof,
  ) {
    c.save();
    c.scale(
      size.width / (3600 * lens.width),
      size.height / (1000 * lens.height),
    );
    c.translate(1800 - 3600 * lens.left, -1000 * lens.top);
    final pen = Paint()..strokeCap = StrokeCap.round;
    if (roof) {
      _laundry(c, time, pen);
    } else {
      _highway(c, time, pen, 1800 * lens.width);
      _harbour(c, time, pen);
    }
    _birds(c, time, pen, roof);
    c.restore();
  }

  static void _highway(Canvas c, double t, Paint p, double limit) {
    // Match the deck centre and grade in routes.h, including each lane's depth.
    Offset at(double x, double lane, double h) {
      final u = ((x + 653) / 2073).clamp(0.0, 1.0);
      return _project(
        x,
        -132 + 28 * math.sin(x / 404) + lane,
        28 + 242 * u * u * (3 - 2 * u) + h,
      );
    }

    for (int i = 0; i < _cars.length; i++) {
      final car = _cars[i];
      final lane = i % 6;
      final dir = lane < 3 ? -1.0 : 1.0;
      final y = (lane - 2.5) * 3.9;
      final x = (car.start * 4780 + t * dir * car.speed) % 4780 - 2390;
      final a = at(x, y, 1);
      if (a.dx.abs() > limit + 27) continue;
      final truck = car.length > 9;
      final h = truck ? 4.3 : 1.8;
      final front = x + car.length * dir;
      final back = front - (truck ? 3.5 : 1.5) * dir;
      final b = at(front, y, 1);
      c.drawLine(
        a,
        b,
        p
          ..color = const Color(0xcd122535)
          ..strokeWidth = truck ? 3.8 : 2,
      );
      c.drawLine(
        at(x, y, h * .55),
        at(back, y, h * .55),
        p
          ..color = car.color
          ..strokeWidth = h * .85,
      );
      c.drawLine(
        at(x, y, h),
        at(back, y, h),
        p
          ..color = const Color(0xbee2e7e6)
          ..strokeWidth = truck ? .96 : .61,
      );
      if (truck) {
        c.drawLine(
          at(back, y, 2),
          at(front, y, 1.86),
          p
            ..color = _colors[(i + 1) % _colors.length]
            ..strokeWidth = 2.4,
        );
      }
      c.drawCircle(
        b,
        .83,
        p..color = dir < 0 ? const Color(0xffffe8b3) : const Color(0xffff8051),
      );
    }
  }

  static void _harbour(Canvas c, double t, Paint p) {
    // The pilot launch stays in open water between the two quays.
    final f = (t / 144 + .33) % 1;
    final fade = math.min(1.0, math.min(f, 1 - f) * 7);
    final x = 364 - 1180 * f, y = 827 - 66 * math.cos(_tau * f);
    Offset at(double dx, double dy, double h) =>
        _project(x + dx, y + dy, 680 + h);
    for (final fleck in _foam) {
      final s = (fleck.x + t * .23) % 1;
      final delta = 148 * s;
      final side = (fleck.y < .5 ? -1 : 1) * (5 + .14 * delta + 4 * fleck.y);
      c.drawLine(
        at(delta, side, 0),
        at(delta + 7, side + .3, 0),
        p
          ..color = const Color(
            0xffbee3ee,
          ).withValues(alpha: fade * .39 * (1 - s))
          ..strokeWidth = .82,
      );
      final glint = math.sin(t * (1 + fleck.x) + fleck.phase);
      if (glint < .79) continue;
      final a = _project((fleck.x - .5) * 2800, 540 + fleck.y * 970, 680);
      c.drawLine(
        a,
        a + const Offset(3, -.2),
        p
          ..color = const Color(
            0xfffef9e3,
          ).withValues(alpha: .49 * (glint - .79) / .21)
          ..strokeWidth = .69,
      );
    }
    void line(Offset a, Offset b, double width, int col) {
      c.drawLine(
        a,
        b,
        p
          ..strokeWidth = width
          ..color = Color(col).withValues(alpha: fade),
      );
    }

    line(at(-21, 0, 2), at(16, 0, 2), 4.3, 0xff1b303e);
    line(at(-20, 0, 5), at(16, 0, 5), 2.6, 0xffb66441);
    line(at(-10, 0, 10), at(1, 0, 10), 6.6, 0xffc9caba);
    line(at(-11, 0, 11), at(2, 0, 11), 1.6, 0xff314856);
    line(at(-8, 0, 14), at(-8, 0, 21), .83, 0xffd8dfce);
  }

  static void _birds(Canvas c, double t, Paint p, bool roof) {
    final path = Path();
    for (int i = 0; i < _flock.length; i++) {
      final bird = _flock[i];
      final close = i < 6;
      final x =
          (t * (close ? 16.4 : 8.8) +
                  bird.x * (close ? 374 : 670) +
                  (close ? 1270 : 2330) +
                  44 * math.sin(bird.phase + .064 * t)) %
              3720 -
          1860;
      final y =
          (roof
              ? 129
              : close
              ? 536
              : 85) +
          bird.y * (close ? 118 : 54) +
          18 * math.sin(.47 * t + bird.phase);
      final s = (close ? (roof ? 10 : 6.5) : 2.45) * (.51 + .96 * bird.size);
      final flap =
          math.sin(t * (4.91 + bird.x) + bird.phase) *
          math.max(0.0, math.cos(.57 * t + bird.phase));
      final dy = s * (.33 + .64 * flap),
          lean = s * (.31 * math.sin(t * .61 + bird.phase) - .14);
      path.reset();
      path
        ..moveTo(x - s, y - dy - lean)
        ..quadraticBezierTo(x - s * .4, y - dy - .1 * s - lean, x, y)
        ..quadraticBezierTo(
          x + s * .39,
          y - dy - .1 * s + lean,
          x + s,
          y - dy + lean,
        )
        ..quadraticBezierTo(
          x + s * .39,
          y - dy + .14 * s + lean,
          x,
          y + .19 * s,
        )
        ..quadraticBezierTo(
          x - s * .4,
          y - dy + .14 * s - lean,
          x - s,
          y - dy - lean,
        )
        ..close();
      c.drawPath(
        path,
        p
          ..color = roof || i % 3 == 0
              ? const Color(0xc323303b)
              : const Color(0xc9f3f1df),
      );
    }
  }

  // Fixed topology. Each pin follows the sag of the cable in the roof model.
  static const _cols = 28, _rows = 20;
  static final _faces = [
    for (int y = 0; y < _rows; y++)
      for (int i = y * (_cols + 1); i < y * (_cols + 1) + _cols; i++) ...[
        i,
        i + 1,
        i + _cols + 1,
        i + 1,
        i + _cols + 2,
        i + _cols + 1,
      ],
  ];
  static void _laundry(Canvas c, double t, Paint p) {
    for (final dark in [true, false]) {
      final start = dark ? .238 : .052;
      final width = dark ? .125 : .148;
      final height = dark ? .849 : 1.085;
      final phase = dark ? -.51 : .62;
      final wind =
          .39 +
          .18 * math.sin(t * .95 + phase) +
          .09 * math.sin(t * 1.85 + phase * .4);
      final points = <Offset>[];
      final colors = <Color>[];
      for (int j = 0; j <= _rows; j++) {
        final v = j / _rows, drift = height * v * math.min(1.0, 1.53 * v);
        final flutter = t * 1.09 - 3.9 * v + phase;
        final stripe = j == 3 || j == 6 || j == 15 || j == 18;
        final fabric = dark
            ? (stripe ? const Color(0xff7a8884) : const Color(0xff3f4c52))
            : (stripe ? const Color(0xff78513e) : const Color(0xffb39583));
        for (int i = 0; i <= _cols; i++) {
          final u = i / _cols, k = start + width * u;
          final a = u * 19.4 + math.sin(flutter) * v * .93,
              b = u * 38 + 1.7 * v + flutter * .23;
          final ripple = math.sin(a) + .45 * math.sin(b);
          final swing =
              (dark ? .69 : .74) *
              (wind +
                  .09 * math.sin(flutter + u * 2.3) +
                  .075 * math.sin(u * 7.6 + flutter * 1.25));
          final x = 1.68 + k * 4.12 + drift * swing;
          final y =
              8.66 -
              k * 1.03 +
              ripple * (.039 + .026 * v) * math.min(1.0, v * 9) +
              drift *
                  (.29 * math.sin(flutter * .58) +
                      .07 * math.sin(u * 17 + flutter));
          final z =
              1.19 +
              k * .79 -
              .72 * k * (1 - k) -
              height * v +
              drift * math.min(.47, (swing * swing + .04) * .57) +
              v * (.033 * ripple + .03 * math.sin(t * 2.1 + u * 8)) -
              .025 * math.sin(u * math.pi) * (1 - v);
          final l = 1280 / (y + .287 * z);
          points.add(Offset(x * l * 1.04036965, 483 + l * (.287 * y - z)));
          final light =
              (.66 +
                      .13 * (math.cos(a) + .46 * math.cos(b)) +
                      .07 * math.sin(v * 7 + phase) +
                      .064 * math.sin(u * 47 + v * 1.6) +
                      .08 * math.sin(v * 4 - t * 1.29 + u * 3.14))
                  .clamp(.34, 1.0);
          colors.add(
            Color.from(
              alpha: 1,
              red: fabric.r * light,
              green: fabric.g * light,
              blue: fabric.b * light + .05,
            ),
          );
        }
      }
      final mesh = ui.Vertices(
        ui.VertexMode.triangles,
        points,
        colors: colors,
        indices: _faces,
      );
      c.drawVertices(mesh, BlendMode.src, p..color = const Color(0xffffffff));
      mesh.dispose();
      for (final i in [1, _cols - 1]) {
        final a = points[i];
        c.drawLine(
          a,
          a + const Offset(-1, -10),
          p
            ..strokeWidth = 2.17
            ..color = const Color(0xff9d7754),
        );
      }
    }
  }
}
