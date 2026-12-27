part of 'channel_shader_worlds.dart';

/// 北海环城。烘焙母版横向扩至 3600 × 1000，正中 2500 × 1000 是选稿画幅。
/// 交通使用建模时的米制坐标，沿用固定机位和同一时钟。
abstract final class _NorthCoast {
  static Rect lens(
    double aspect,
    ({double left, double width}) stage,
    bool alternate,
    double mouseX,
    double mouseY,
  ) => Rect.fromCenter(
    center: const Offset(.5, .5),
    width: math.min(1.0, aspect / 3.6),
    height: math.min(1.0, 3.6 / aspect),
  );

  static final _cos = .95 / math.sqrt(.95 * .95 + .312 * .312);
  static final _sin = .312 / math.sqrt(.95 * .95 + .312 * .312);
  static const _turn = math.pi * 2;
  static const _east = Offset(4250, -11060);
  static const _capital = Offset(1100, 580);

  static Offset project(Offset p, double z) {
    final y = p.dy + 23000;
    final h = 4670 - z;
    final f = 2170 / (_cos * y + _sin * h);
    return Offset(1250 + p.dx * f, 471 + (_cos * h - _sin * y) * f);
  }

  static Offset _orbit(Offset center, double r, double angle, double h) =>
      project(center + Offset.fromDirection(angle, r), h);

  static final _cars = _fleet().toList(growable: false);
  static Iterable<({double phase, double speed, bool far, Color color})>
  _fleet() sync* {
    final random = math.Random(1729);
    for (var i = 0; i < 419; i++) {
      yield (
        phase: random.nextDouble() * _turn,
        speed: (14 + random.nextDouble() * 15) * (random.nextBool() ? 1 : -1),
        far: random.nextDouble() > .7,
        color: random.nextDouble() < .62
            ? const Color(0xC7FFEEDA)
            : const Color(0xC751332B),
      );
    }
  }

  static void paint(
    Canvas canvas,
    Size size,
    Rect lens,
    ui.Image atlas,
    double time,
    bool alternate,
  ) {
    canvas.save();
    canvas.scale(
      size.width / (3600 * lens.width),
      size.height / (1000 * lens.height),
    );
    canvas.translate(550 - 3600 * lens.left, -1000 * lens.top);
    final pen = Paint()..strokeCap = StrokeCap.round;
    for (final car in _cars) {
      final radius = car.far ? 5970.0 : 4216.0;
      final angle = car.phase + time * car.speed / radius;
      if (math.sin(angle) > (car.far ? -.12 : .38)) continue;
      final lane = radius + car.speed.sign * (car.far ? 9 : 11);
      final center = car.far ? _capital : _east;
      canvas.drawLine(
        _orbit(center, lane, angle, 27),
        _orbit(center, lane, angle + car.speed.sign * 10 / radius, 27),
        pen
          ..strokeWidth = car.far ? .89 : 1.28
          ..color = car.color,
      );
    }
    for (var i = 0; i < 4; i++) {
      final phase = i * math.pi / 2;
      _ringTrain(canvas, pen, 3.64 + phase + time * 48 / 3274, east: true);
      _ringTrain(canvas, pen, 4 + phase + time * 66 / 6594, east: false);
    }
    _shuttle(canvas, pen, time);
    pen.strokeCap = StrokeCap.butt;
    _CoastExpress.paint(canvas, pen, time, direction: 1);
    _CoastExpress.paint(canvas, pen, time, direction: -1);
    canvas.restore();
  }

  // The three longer eastern terminals replace the short shelters at 4, 5 and 6.
  static double _stationVisibility(double a, bool east) {
    final station = ((a - .326) / (math.pi / 4)).round() % 8;
    if (east && station >= 4 && station <= 6) {
      final stop = const [3.07, 3.89, 4.87][station - 4];
      return (((a % _turn - stop).abs() - .043) * 228).clamp(0.0, 1.0);
    }
    final distance = ((a - .326 + math.pi / 8) % (math.pi / 4) - math.pi / 8)
        .abs();
    return ((distance - (east ? .018 : .009)) * (east ? 228 : 327)).clamp(
      0.0,
      1.0,
    );
  }

  static void _ringTrain(
    Canvas c,
    Paint pen,
    double phase, {
    required bool east,
  }) {
    final r = east ? 3274.0 : 6594.0;
    final z = east ? 72.0 : 97.0;
    final center = east ? _east : _capital;
    for (var j = 0; j < (east ? 14 : 17); j++) {
      final u = phase - j * 27 / r;
      final visibility = (((east ? .33 : -.08) - math.sin(u)) * (east ? 5 : 6))
          .clamp(0.0, 1.0);
      if (visibility == 0) continue;
      final alpha = visibility * _stationVisibility(u, east);
      if (alpha == 0) continue;
      final v = u - 25 / r;
      final width = (east ? 2.35 : 1.65) * (j == 0 ? .92 : 1);
      void stripe(double height, double w, Color color) {
        c.drawLine(
          _orbit(center, r, u, z + height),
          _orbit(center, r, v, z + height),
          pen
            ..strokeWidth = w
            ..color = color.withValues(alpha: alpha * color.a),
        );
      }

      stripe(4, width * 1.56, const Color(0xD62A4350));
      stripe(9, width * 1.04, const Color(0xFFFEFFFA));
      stripe(6, .82, east ? const Color(0xE3BD6030) : const Color(0xE3B0CEDE));
    }
  }

  static void _shuttle(Canvas c, Paint pen, double t) {
    final phase = ((t + 17) % 49) / 39 - .015;
    Offset at(double f, double h) {
      final b = 1 - f;
      return project(
        Offset(
          -1610 * b * b - 1838 * f * b - 251 * f * f,
          -11228 * b * b - 23036 * f * b - 12070 * f * f,
        ),
        77 * b * b + 416 * f * b + 84 * f * f + h,
      );
    }

    for (var j = 0; j < 10; j++) {
      final a = phase - j * .0164;
      final b = a - .015;
      final opacity = (math.min(a - .081, .915 - a) * 46).clamp(0.0, 1.0);
      if (opacity == 0) continue;
      void stripe(double h, double width, Color color) {
        c.drawLine(
          at(a, h),
          at(b, h),
          pen
            ..strokeWidth = width
            ..color = color.withValues(alpha: opacity),
        );
      }

      stripe(4, 3.2, const Color(0xFF365563));
      stripe(10, 2.1, const Color(0xFFF9FFFF));
      stripe(8, .68, const Color(0xFFDC773E));
    }
  }
}

/// Sample the elevated approach once by arc length. Cars stay coupled through
/// the bend, and the last visible segment ends at the front of the glass roof.
abstract final class _CoastExpress {
  static const _steps = 512;
  static final _track = _sample();

  static List<({Offset point, double height, double distance})> _sample() {
    var last = const Offset(-8420, -13310);
    var z = 98.0;
    var distance = 0.0;
    return List.generate(_steps + 1, (i) {
      final f = i / _steps;
      final b = 1 - f;
      final p = Offset(
        -8420 * b * b * b -
            13230 * b * b * f -
            5880 * b * f * f +
            840 * f * f * f,
        -13310 * b * b * b -
            40800 * b * b * f -
            49800 * b * f * f -
            14135 * f * f * f,
      );
      final height =
          98 * b * b * b + 615 * b * b * f + 759 * b * f * f + 81 * f * f * f;
      distance += math.sqrt(
        (p - last).distanceSquared + (height - z) * (height - z),
      );
      last = p;
      z = height;
      return (point: p, height: height, distance: distance);
    }, growable: false);
  }

  static Offset _at(double distance, double height, double side) {
    var lo = 0;
    var hi = _steps;
    while (hi - lo > 1) {
      final mid = (lo + hi) ~/ 2;
      if (distance < _track[mid].distance) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    final a = _track[lo];
    final b = _track[hi];
    final t = (distance - a.distance) / (b.distance - a.distance);
    final d = b.point - a.point;
    final across = Offset(-d.dy, d.dx) * (side / d.distance);
    return _NorthCoast.project(
      a.point + d * t + across,
      a.height + t * (b.height - a.height) + height,
    );
  }

  static void paint(
    Canvas canvas,
    Paint pen,
    double time, {
    required int direction,
  }) {
    final inbound = direction > 0;
    final length = _track.last.distance;
    final progress =
        ((inbound ? 8040 : 5200) + time * (inbound ? 66 : 71)) %
            (length + 1080) -
        535;
    final head = inbound ? progress : length - progress;
    final door = length - 217 + (inbound ? 9 : -6);
    final stripe = inbound ? const Color(0xFFD95724) : const Color(0xFF237798);
    final side = direction * 9.8;
    final path = Path();
    for (var i = 17; i >= 0; i--) {
      final d = head - direction * 29.4 * i;
      if (d < 0 || d > length + 26) continue;
      final front = math.min(d, door);
      final end = math.min(d - 28.2 * direction, door);
      if ((front - end).abs() < .01) continue;
      final nose = _at(front, 5, side);
      if (nose.dx < -16) continue;
      final tint = .78 + .22 * ((nose.dx - 615) / 504).clamp(0.0, 1.0);
      Offset at(double back, double across, double height) =>
          _at(math.min(d - back * direction, door), height, side + across);
      final a = i == 0 ? 6.0 : .3;
      final b = i == 17 ? 22.0 : 28.2;
      final topA = at(a, -5.5, 14);
      final topB = at(b, -5.5, 14);
      void face(Offset p, Offset q, Offset r, Offset s, Color color) {
        path
          ..reset()
          ..moveTo(p.dx, p.dy)
          ..lineTo(q.dx, q.dy)
          ..lineTo(r.dx, r.dy)
          ..lineTo(s.dx, s.dy)
          ..close();
        canvas.drawPath(path, pen..color = color.withValues(alpha: tint));
      }

      canvas.drawLine(
        nose,
        _at(end, 5, side),
        pen
          ..strokeWidth = 3.3
          ..color = const Color(0xCB142E41),
      );
      final farA = at(a, 5.5, 14);
      face(topA, topB, at(b, 5.5, 14), farA, const Color(0xFFFFFBE9));
      canvas.drawLine(
        at(a, -5.5, 11),
        at(b, -5.5, 11),
        pen
          ..strokeWidth = 1.2
          ..color = const Color(0xFF173448),
      );
      canvas.drawLine(
        at(a, -5.5, 7),
        at(b, -5.5, 7),
        pen
          ..strokeWidth = 1.1
          ..color = stripe,
      );
      if (i == 0 || i == 17) {
        final tip = at(i == 0 ? 0 : 28.2, 0, 7.5);
        final back = i == 0 ? a : b;
        face(
          at(back, -5.5, 5),
          at(back, -5.5, 14),
          at(back, 5.5, 14),
          tip,
          const Color(0xFFFFF4D6),
        );
      }
    }
  }
}
