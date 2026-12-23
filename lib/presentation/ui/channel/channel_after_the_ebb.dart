part of 'channel_shader_worlds.dart';

/// 退潮之后。画面在 1800 × 900 的构图坐标下运动，图集坐标以轻量档为准。
class _AfterTheEbb {
  _AfterTheEbb(this.canvas, this.atlas, this.t);

  final Canvas canvas;
  final ui.Image atlas;
  final double t;
  final _ink = Paint();
  final _texture = Paint()..filterQuality = FilterQuality.low;

  static Rect lens(
    double aspect,
    ({double left, double width}) stage,
    bool salon,
    double mouseX,
    double mouseY,
  ) {
    final w = .972 * math.min(1.0, aspect / 2);
    final h = .972 * math.min(1.0, 2 / aspect);
    // On a narrow canvas, keep the piano or the name on the bow in view.
    final focus = salon ? .588 : .414;
    final left = (focus - w * (stage.left + .5 * stage.width)).clamp(
      .014,
      1 - w - .014,
    );
    return Rect.fromLTWH(
      left + .006 * mouseX,
      (1 - h) * (salon ? .455 : .414) + .004 * mouseY,
      w,
      h,
    );
  }

  static void paint(
    Canvas c,
    Size size,
    Rect lens,
    ui.Image atlas,
    double time,
    bool salon,
  ) {
    final world = _AfterTheEbb(c, atlas, time);
    c.save();
    c.scale(
      size.width / (1800 * lens.width),
      size.height / (900 * lens.height),
    );
    c.translate(-1800 * lens.left, -900 * lens.top);
    if (salon) {
      world._musicRoom();
    } else {
      world._sandSea();
    }
    c.restore();
  }

  static const _buoy = Rect.fromLTWH(944, 2310, 244, 244);
  static const _chandelier = Rect.fromLTWH(680, 2310, 244, 244);
  static const _glow = Rect.fromLTWH(1552, 2312, 86, 86);
  static const _sand = Rect.fromLTWH(1216, 2312, 320, 76);

  void _sprite(Rect region, Rect destination, [double opacity = 1]) {
    if (opacity < .004) return;
    final k = atlas.width / 1920;
    final src = Rect.fromLTWH(
      region.left * k,
      region.top * k,
      region.width * k,
      region.height * k,
    );
    _texture.color = const Color(
      0xffffffff,
    ).withValues(alpha: opacity.clamp(0.0, 1.0));
    canvas.drawImageRect(atlas, src, destination, _texture);
  }

  void _flare(double x, double y, double radius, double alpha) {
    _sprite(
      _glow,
      Rect.fromCircle(center: Offset(x, y), radius: radius),
      alpha,
    );
  }

  void _pennant(
    double x,
    double y,
    double length,
    double height,
    double phase,
    Color color,
  ) {
    final path = Path()..moveTo(x, y);
    final width = length * (1 + .067 * math.sin(2.93 * t));
    double edge(double u) =>
        y +
        height *
            u *
            (.59 +
                .34 * math.sin(6.2 * u - t * 4.4 + phase) +
                .17 * math.sin(14 * u - t * 4.82 + phase));
    for (var j = 1; j <= 24; j++) {
      final u = j / 24;
      path.lineTo(x + width * u, edge(u));
    }
    for (var j = 24; j >= 0; j--) {
      final u = j / 24;
      path.lineTo(x + width * u, edge(u) + height * (1 - .82 * u));
    }
    canvas.drawPath(path..close(), _ink..color = color);
  }

  // Projection of a buoy onto the dune, including the slant of the crest.
  static final _shadow = Path()
    ..moveTo(-.186, 0)
    ..lineTo(-.092, -.266)
    ..lineTo(-.058, -.781)
    ..lineTo(-.037, -.915)
    ..lineTo(.037, -.915)
    ..lineTo(.062, -.794)
    ..lineTo(.078, -.317)
    ..lineTo(.178, 0)
    ..close();

  void _marker(
    double x,
    double y,
    double size,
    double phase, {
    bool distant = true,
  }) {
    final a = t * 1.32 + phase;
    final z = math.sin(a) + .31 * math.sin(1.73 * a + 1.4);
    final roll = math.cos(a) * .073 + .031 * math.sin(.84 * t + phase) + .006;
    final drift = math.cos(a) * .023;
    final lift = .038 + .032 * z;
    final c = canvas;
    c.save();
    c.translate(x, y);
    c.scale(size);
    // The contact shadow stays on the dune as the hull rises.
    c.save();
    c.transform(
      Float64List.fromList([
        1,
        -.102,
        0,
        0,
        -1.011 + roll,
        -.176,
        0,
        0,
        0,
        0,
        1,
        0,
        0,
        -.008,
        0,
        1,
      ]),
    );
    c.drawPath(_shadow, _ink..color = Color(distant ? 0x384a241a : 0x504a241a));
    c.restore();
    c.save();
    c.scale(1, .267);
    final gradient = ui.Gradient.radial(
      Offset.zero,
      .298,
      const [Color(0xe03a1311), Color(0x9c5e301c), Color(0x006b2f0a)],
      const [0, .62, 1],
    );
    c.drawCircle(
      Offset.zero,
      .30,
      Paint()
        ..shader = gradient
        ..color = const Color(
          0xffffffff,
        ).withValues(alpha: (.88 - .147 * z).clamp(0.0, 1.0)),
    );
    gradient.dispose();
    c.restore();
    c.translate(drift, -lift);
    c.rotate(roll);
    _sprite(_buoy, const Rect.fromLTWH(-.5, -.979, 1, 1), distant ? .77 : 1);
    if (!distant) {
      _pennant(.037, -.891, .276, .046, phase, const Color(0xffae2f12));
      _pennant(.039, -.884, .275, .031, phase, const Color(0xfff24a20));
      final glint = math.pow(math.max(0.0, math.cos(a + .5)), 10).toDouble();
      _flare(-.024, -.743, .058, .28 * glint);
      _flare(-.16, -.144, .047, .48 * glint);
    }
    c.restore();
  }

  // Match the prototype's deterministic sequence. No particle is re-seeded
  // when switching cameras. Keep source-over for all foreground elements.
  static final _randoms = () {
    // State immediately after generating the baked sand texture.
    var seed = 2637203187;
    double next() {
      seed = (seed * 1664525 + 1013904223) & 0xffffffff;
      return seed / 4294967296;
    }

    return List<double>.generate(
      _sandStart + 254 * 5,
      (_) => next(),
      growable: false,
    );
  }();
  static const _glintStart = 118 * 5;
  static const _sandStart = _glintStart + 43 * 3;

  void _sandSea() {
    _pennant(421.8, 189, 81, 13.4, .48, const Color(0xff9c3925));
    _pennant(421.8, 189.3, 57, 4.8, .48, const Color(0xffe79e6c));
    for (var i = 0; i < 9; i++) {
      final a = (t * .072 + i * .389) % 1;
      final fade = math.sin(a * math.pi);
      _sprite(
        _sand,
        Rect.fromLTWH(
          75 + i * 168 + 301 * a,
          554 + i % 3 * 10 - 33 * a,
          380 + 270 * a,
          52 + 37 * a,
        ),
        (.025 + .149 * fade) * fade,
      );
    }
    _marker(220, 626, 49, 4.42);
    _marker(764, 653, 89, 1.88);
    _marker(1332, 768, 246, .67, distant: false);

    for (int j = _sandStart; j < _randoms.length; j += 5) {
      final h = _randoms[j + 2], speed = _randoms[j + 3], v = _randoms[j + 1];
      final u = (_randoms[j] + t * (.083 + .073 * speed)) % 1;
      final x = u * 1860 - 60;
      final y =
          615 +
          v * 276 +
          24 * math.sin(7.14 * u + speed * 5) +
          h * 6 * math.sin(4.9 * t + _randoms[j + 4] * 13);
      final opacity =
          (math.sin(t * 1.56 + h * 21) * .2 + .22) * (.18 + v * .69);
      if (opacity < .025) continue;
      _ink.color = Color(
        h > .31 ? 0xffffecbb : 0xffcc7028,
      ).withValues(alpha: opacity);
      canvas.drawRect(
        Rect.fromLTWH(x, y, 1 + 6.82 * speed, .3 + _randoms[j + 4] * 1.18),
        _ink,
      );
    }
    for (var i = 0; i < 18; i++) {
      final x = const [403, 1112, 1310][i % 3];
      final y = const [676, 602, 767][i % 3];
      final u = (i * .141 + .114 * t) % 1;
      final fade = math.sin(math.pi * u);
      _sprite(
        _sand,
        Rect.fromLTWH(
          x - 101 + u * 268,
          y - 32 - 27 * u + 13 * math.sin(u * math.pi + i * 3.95),
          194 + 188 * u,
          56 + 39 * u,
        ),
        .211 * fade * (.77 + .23 * math.cos(.68 * t + i * 4.9)),
      );
    }
  }

  void _lamp(
    double x,
    double y,
    double size,
    double phase, {
    bool distant = true,
  }) {
    canvas.save();
    canvas.translate(x, y);
    canvas.scale(size);
    final theta = t * (distant ? 1.73 : 1.38) + phase;
    canvas.rotate(
      .044 * math.sin(theta) + .014 * math.sin(.67 * t + .49 + phase),
    );
    _sprite(
      _chandelier,
      const Rect.fromLTWH(-.5, -.054, 1, 1),
      distant ? .73 : 1,
    );
    if (!distant) {
      for (var i = 0; i < 43; i++) {
        final j = _glintStart + i * 3;
        final a = 2 * math.pi * i / 43;
        final start = _randoms[j + 2] * 2 * math.pi;
        final c = math.cos(
          math.cos(theta + .19) * 1.2 + start + t * .48 * _randoms[j + 1],
        );
        if (c < .934) continue;
        _flare(
          math.cos(a) * .386 +
              .009 * math.sin(2.51 * t + start) * math.cos(theta),
          .729 + math.sin(a) * .103,
          (.029 + .067 * _randoms[j]) * .77,
          .92 * math.pow(c, 44),
        );
      }
      for (var i = 0; i < 13; i++) {
        final a = 2 * math.pi * (i + .14) / 13;
        final c = math.sin(theta * .61 + i * 8.13);
        if (c > .92) {
          _flare(
            .384 * math.cos(a),
            .568 + .07 * math.sin(a),
            .092,
            .76 * math.pow(c, 34),
          );
        }
      }
      _flare(-.21, .553, .49, .083 + .054 * math.sin(theta));
    }
    canvas.restore();
  }

  void _musicRoom() {
    _lamp(1023, 219, 85, 2.46);
    _lamp(925, 155, 137, 1.82);
    _lamp(726, 51, 278, .27, distant: false);
    for (int j = 0; j < _glintStart; j += 5) {
      final u = _randoms[j],
          v = _randoms[j + 1],
          z = _randoms[j + 2],
          k = _randoms[j + 4];
      final x =
          (u * 2004 + t * (4 + 12 * z)) % 2004 -
          96 +
          math.sin(7 * v + .37 * t) * 22;
      final y =
          44 +
          v * 773 +
          23 * math.cos(t * .49 + k * 17) +
          19 * math.sin(6.29 * u + .28 * t);
      final d = (y - .245 * x - 186) / 226;
      final r = .52 + 2.03 * z * z;
      final alpha =
          (.094 + .66 * math.exp(-d * d)) *
          (.68 + .29 * math.cos(k * 17 + .79 * t));
      _ink.color = const Color(0xfffff4d9).withValues(alpha: alpha);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(t * .71 + k * 18);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 1.94 * r, height: .90 * r),
        _ink,
      );
      canvas.restore();
    }
  }
}
