part of 'channel_shader_worlds.dart';

/// 玻璃纪元。使用原相机的成像平面坐标，横向以画面中心为零，高度为 1000。
/// 两个房间共用时钟，视角切换只改变取景和可见物。
abstract final class _GlassAge {
  static Rect lens(
    double aspect,
    ({double left, double width}) stage,
    bool bedroom,
    double mouseX,
    double mouseY,
  ) {
    // 窄窗稍向左取景，完整保留卧室玻璃巨幕的左缘。
    final shift = bedroom ? (1.08 - aspect).clamp(0.0, .66) * .1 : 0.0;
    return Rect.fromCenter(
      center: Offset(.5 - shift, .5),
      width: math.min(1.0, aspect / 3.6),
      height: math.min(1.0, 3.6 / aspect),
    );
  }

  static const _turn = math.pi * 2;
  static const _plain = [
    _GlassTurbine(-126, 683, 64, .27, 1.216, .465, .98),
    _GlassTurbine(-44, 679, 22, .35, 1, .72, .73),
    _GlassTurbine(265, 682, 20, .4, 2, .658, .79),
    _GlassTurbine(359, 675, 24, .285, .18, .68, .78),
    _GlassTurbine(510, 675, 17, .122, .65, .709, .71),
    _GlassTurbine(607, 676, 15, .27, 3.38, .82, .61),
    _GlassTurbine(633, 675, 12, .243, 4.31, .85, .61),
  ];

  // 固定种子与原稿相同。先构建整组，避免两种视角的加载顺序影响布局。
  static final _scene = _layout();
  static ({
    List<_GlassTurbine> farm,
    List<(double, double, double, double, double)> dust,
    List<(double, double, double)> glints,
  })
  _layout() {
    var seed = 4327;
    double random() {
      seed = (1664525 * seed + 1013904223) & 0xffffffff;
      return seed / 4294967296;
    }

    return (
      farm: [
        for (var i = 0; i < 64; i++)
          _GlassTurbine(
            -835 + i * 26.2 + random() * 9,
            696 + random() * 4,
            7 + random() * 9,
            .24 + random() * .5,
            _turn * random(),
            .59 + random() * .35,
            .23 + random() * .29,
          ),
      ],
      dust: List.generate(
        97,
        (_) => (random(), random(), random(), random(), random()),
      ),
      glints: List.generate(116, (_) => (random(), random(), random())),
    );
  }

  // 玻璃栏杆的立缝、水瓶和窗框在风机之前。
  static final _balcony = Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(const Rect.fromLTRB(-889, 98, 880, 702))
    ..addRect(const Rect.fromLTWH(442, 664, 21, 36))
    ..addRect(const Rect.fromLTWH(786, 101, 10, 600))
    ..addRect(const Rect.fromLTWH(-744.91, 657, 1.82, 43))
    ..addRect(const Rect.fromLTWH(-319.91, 657, 1.82, 43))
    ..addRect(const Rect.fromLTWH(103.09, 657, 1.82, 43))
    ..addRect(const Rect.fromLTWH(527.09, 657, 1.82, 43));

  static final _light = ui.Gradient.radial(
    Offset.zero,
    1,
    const [
      Color(0xffffffff),
      Color(0x9cffffff),
      Color(0x31ffffff),
      Color(0x00ffffff),
    ],
    const [0, .2, .55, 1],
  );

  static void paint(
    Canvas canvas,
    Size size,
    Rect lens,
    ui.Image atlas,
    double time,
    bool bedroom,
  ) {
    canvas.save();
    canvas.scale(
      size.width / (3600 * lens.width),
      size.height / (1000 * lens.height),
    );
    canvas.translate(1800 - 3600 * lens.left, -1000 * lens.top);
    final pen = Paint();
    if (bedroom) {
      canvas.save();
      canvas.clipPath(_balcony);
    }
    for (final mill in bedroom ? _scene.farm : _plain) {
      mill.draw(canvas, pen, time);
    }
    if (bedroom) canvas.restore();

    pen.shader = _light;
    void glow(double x, double y, double rx, double ry, double alpha) {
      canvas.save();
      canvas.translate(x, y);
      canvas.scale(rx, ry);
      pen.color = const Color(0xffffffff).withValues(alpha: alpha);
      canvas.drawRect(const Rect.fromLTRB(-1, -1, 1, 1), pen);
      canvas.restore();
    }

    void pin(double x, double y, double power) {
      glow(x, y, 16, 1.6, power * .59);
      glow(x, y, 2.8, 4.7, power);
      glow(x, y, 1.1, 1.3, power);
    }

    if (bedroom) {
      // 按原模型的变半径弧面和透视投影分布高光，贴地段隐入薄雾。
      for (final (a, b, q) in _scene.glints) {
        final u = .063 + .887 * a,
            radius = 38 + 98 * u,
            z = radius * .885 + (b - .5) * 31;
        final h = math.max(0.0, 1 - z / radius);
        final f = 1 - math.sqrt(1 - h * h), depth = math.max(0.0, 1 - z / 163);
        final k = 1 / (1 + (12 + 153 * u - f * (13 + 68 * u)) / 2161.61616);
        final x =
            (-390 +
                251 * u +
                f * radius * (.72 + .29 * u) +
                depth * depth * (3 - 2 * depth) * u * 7) *
            k;
        final cosine = math.cos(q * 18.2 + time * (.33 + .83 * b) + x * .018);
        if (cosine < .839) continue;
        final y = 689.1 - (z - 7.75) * k + 1.82 * math.sin(time * .5 + 7 * b);
        if (y > 651) continue;
        final power = math.pow(cosine, 21).toDouble();
        pin(x, y, power * .63);
        glow(x, y, 1.46, 18, power * .21);
      }
      canvas.save();
      canvas.clipPath(_glass);
      for (var i = 0; i < 9; i++) {
        final x = -259 + 122 * math.sin(.067 * time + 4.11 * i);
        final y = 160 + .117 * (x + 261) + (i * .618 + time * .035) % 1 * 310;
        glow(x, y, 1.1, 101, .19);
      }
      canvas.restore();
    } else {
      const tracks = [83.0, 94.0, 152.0, 49.0, 70.0, 122.0, 41.0, 135.0];
      for (var i = 0; i < tracks.length; i++) {
        final end = i == 6
            ? 141
            : i == 3
            ? 370
            : 526;
        final f = (.124 + i * .618 + time * (i.isOdd ? -.021 : .0187)) % 1;
        final y = 628 - f * end, pulse = math.sin(f * math.pi);
        glow(tracks[i], y, 1.45, 5.8, .65 * pulse * pulse);
        glow(tracks[i], y, 4.3, 1.2, .59 * pulse * pulse);
      }
      for (var i = 0; i < 30; i++) {
        final (u, v, p) = _scene.glints[i];
        final cosine = math.cos(6.28 * p + time * (.51 + v * .34));
        if (cosine > .848) {
          pin(
            i.isOdd ? -7 + 167 * u : -662 + 181 * u,
            586 + 70 * v,
            .54 * math.pow(cosine, 14),
          );
        }
      }
      _leaves(canvas, time);
    }
    for (final (a, b, r, v, k) in _scene.dust) {
      final f = (v + time * (.014 + .016 * r)) % 1;
      final fade =
          math.sin(f * math.pi) * (.5 + .5 * math.cos(k * 48 + time * .74));
      final power = .58 * fade * fade * (.48 + .52 * r);
      if (power < .046) continue;
      final x =
          (bedroom ? -642 : -376) +
          468 * (2 * a - 1) +
          74 * (f - .5) +
          11 * math.sin(v * 24 + time * .51);
      final y = 430 + 502 * b - 66 * f + 7 * math.cos(v * 16 + time * .32);
      glow(x, y, .73 + 1.33 * k, .73 + 1.33 * k, power);
    }
    canvas.restore();
  }

  static final _glass = Path()
    ..addPolygon(const [
      Offset(-389, 149),
      Offset(-130, 184),
      Offset(-130, 540),
      Offset(-389, 540),
    ], true);

  // 每个枝梢只建模一次。风从树冠两端扫过，枝根固定在室内烘焙层上。
  static const _roots = [
    (593.0, 408.0, -2.8, 55.0),
    (596.0, 509.0, -2.96, 51.0),
    (653.0, 604.0, -2.78, 46.0),
    (643.0, 367.0, -2.42, 43.0),
    (-613.0, 514.0, -.13, 44.0),
    (-676.0, 642.0, -.93, 44.0),
    (-752.0, 391.0, -.1, 39.0),
  ];
  static final _sprigs = List.generate(_roots.length, (i) {
    final random = math.Random(4327 + i);
    final branch = Path();
    void shoot(Offset root, double angle, double length, int depth) {
      final stem = Offset.fromDirection(angle, length);
      final end = root + stem;
      final side = Offset(-stem.dy, stem.dx) * .012;
      branch.addPolygon([root - side, root + side, end], true);
      if (depth > 0) {
        for (var j = 0; j < 3; j++) {
          shoot(
            root + stem * (.37 + .61 * random.nextDouble()),
            angle + (random.nextDouble() - .5) * 1.69,
            length * (.42 + .24 * random.nextDouble()),
            depth - 1,
          );
        }
      }
      if (depth == 2) return;
      for (var j = 0; j < 9; j++) {
        final start = root + stem * (.24 + .76 * random.nextDouble());
        final leaf = Offset.fromDirection(
          angle + random.nextDouble() * 3.4 - 1.7,
          5 + random.nextDouble() * 6,
        );
        final width =
            Offset(-leaf.dy, leaf.dx) * (.05 + random.nextDouble() * .08);
        branch.addPolygon([
          start,
          start + leaf * .52 + width,
          start + leaf,
          start + leaf * .33 - width,
        ], true);
      }
    }

    shoot(Offset.zero, _roots[i].$3, _roots[i].$4, 2);
    return branch;
  });
  static void _leaves(Canvas canvas, double time) {
    final pen = Paint()..color = const Color(0xff0f221e);
    for (var i = 0; i < _roots.length; i++) {
      final (x, y, _, _) = _roots[i];
      final gust =
          math.sin(.57 * time + i * 1.71) +
          .35 * math.sin(1.41 * time + i * .84) +
          .24 * math.sin(1.82 * time + i * .21);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(.031 * gust);
      canvas.drawPath(_sprigs[i], pen);
      canvas.restore();
    }
  }
}

class _GlassTurbine {
  const _GlassTurbine(
    this.x,
    this.y,
    this.height,
    this.yaw,
    this.phase,
    this.speed,
    this.alpha,
  );
  final double x, y, height, yaw, phase, speed, alpha;

  void draw(Canvas canvas, Paint pen, double t) {
    final top = y - height;
    final r = height * .515;
    final d = math.max(height * .016, .49);
    final skew = math.sin(yaw), projection = math.cos(yaw);
    final hub = Offset(x - 1.2 * d * skew, top);
    pen
      ..strokeWidth = d * 2
      ..color = const Color(0xffc9d4d2).withValues(alpha: alpha);
    canvas.drawLine(Offset(x, y), Offset(x, top), pen);
    canvas.drawLine(
      Offset(x + 1.21 * d, top),
      Offset(x - 1.9 * d * skew, top),
      pen,
    );
    pen
      ..color = const Color(0xffe7eff0).withValues(alpha: alpha)
      ..strokeWidth = math.max(.55, r * .047);
    for (var i = 0; i < 3; i++) {
      final angle = phase + t * speed + i * math.pi * 2 / 3;
      final u = math.cos(angle), v = math.sin(angle);
      // 沿偏航轴旋转后，叶片远端有轻微透视缩短。
      Offset point(double along, double across) {
        final lateral = r * (u * along - v * across);
        final k = 1 / (1 + skew * lateral / 2150);
        return Offset(
          x + k * (lateral * projection - 1.2 * d * skew),
          top + k * r * (v * along + u * across),
        );
      }

      final tip = point(1, 0);
      if (height < 30) {
        canvas.drawLine(hub, tip, pen);
      } else {
        canvas.drawPath(
          Path()..addPolygon([
            point(.05, -.013),
            point(.28, -.032),
            tip,
            point(.91, .013),
            point(.31, .041),
            point(.22, .037),
            point(.04, .013),
          ], true),
          pen,
        );
      }
    }
    canvas.drawCircle(
      hub,
      1.36 * d,
      pen..color = const Color(0xfffff6d9).withValues(alpha: alpha),
    );
  }
}
