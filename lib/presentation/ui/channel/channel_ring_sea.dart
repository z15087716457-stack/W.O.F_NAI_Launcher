part of 'channel_shader_worlds.dart';

/// 环海。以画面高度为基准，海面、环带与海鸟共用 3600 × 1000 的投影。
abstract final class _RingSea {
  static Rect lens(
    double aspect,
    ({double left, double width}) stage,
    bool alternate,
    double mouseX,
    double mouseY,
  ) {
    // 横屏只向两侧展开。固定地平线，侧栏、鼠标和画布操作不移动镜头。
    final h = math.min(1.0, 3.6 / aspect);
    final w = math.min(1.0, aspect / 3.6);
    return Rect.fromCenter(center: const Offset(.5, .5), width: w, height: h);
  }

  static final _birds = _flock().toList(growable: false);

  static Iterable<_SeaGull> _flock() sync* {
    // Keep the same flock across sessions, including when motion is disabled.
    var seed = 28393;
    double next() {
      seed = (seed * 1664525 + 1013904223) & 0xffffffff;
      return seed / 4294967296;
    }

    const counts = [7, 9, 4];
    const scales = [.89, .47, .67];
    for (var group = 0; group < counts.length; group++) {
      for (var i = 0; i < counts[group]; i++) {
        yield _SeaGull(
          group: group,
          dx: 47 * i + next() * 38,
          dy: next() * 73 - 36 + 12 * math.sin(.61 * i),
          phase: next() * 2 * math.pi,
          speed: 6.4 + next() * 3,
          scale: scales[group] * (.68 + .52 * next()),
        );
      }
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
    final ink = Paint();
    final path = Path();
    canvas.save();
    canvas.scale(
      size.width / (3600 * lens.width),
      size.height / (1000 * lens.height),
    );
    canvas.translate(800 - 3600 * lens.left, -1000 * lens.top);
    for (final bird in _birds) {
      bird.paint(canvas, ink, path, time);
    }
    canvas.restore();
  }
}

class _SeaGull {
  const _SeaGull({
    required this.group,
    required this.dx,
    required this.dy,
    required this.phase,
    required this.speed,
    required this.scale,
  });

  final int group;
  final double dx, dy, phase, speed, scale;

  void paint(Canvas c, Paint ink, Path path, double t) {
    const origin = [733, 1424, 513];
    const velocity = [30, 18, 26];
    const elevation = [275, 398, 136];
    final u = (origin[group] - dx + velocity[group] * t) % 2180 - 90;
    final x = group == 2 ? 2000 - u : u;
    final fade =
        ((x - 115) / 247).clamp(0.0, 1.0) * ((1786 - x) / 253).clamp(0.0, 1.0);
    if (fade < .01) return;
    final z = t * .41 + phase;
    final y =
        elevation[group] +
        dy +
        26 * math.sin(x * .007 + group * 4.9) +
        8 * math.sin(z) +
        5 * math.sin(z * .72);
    final beat =
        (.27 +
                1.17 * math.sin(t * 1.06 + phase) +
                .84 * math.cos(t * .73 + 2 * phase))
            .clamp(0.0, 1.0);
    final angle = t * speed + phase * 29;
    final lift = math.sin(angle);
    final elbow = -3.56 - (lift * 5 - 2.12) * beat;
    final tip = elbow + 1.2 - beat * math.sin(angle - .83) * 5;
    final span = 12 - 2.62 * beat * lift * lift;
    final alpha = fade * (group == 1 ? .53 : .81);

    c.save();
    c.translate(x, y);
    c.rotate(.22 * math.sin(z) + .2 * math.cos(t * .25 + dx));
    c.scale(group == 2 ? -scale : scale, scale);
    ink.color = Color(
      group == 1 ? 0xff435366 : 0xff162131,
    ).withValues(alpha: alpha);
    path.reset();
    for (final side in const [-1.0, 1.0]) {
      path
        ..moveTo(0, .61)
        ..quadraticBezierTo(side * 4, elbow + .62, side * span, tip)
        ..quadraticBezierTo(side * 5.1, elbow - 2.53, 0, -.6)
        ..close();
    }
    c.drawPath(path, ink);
    path
      ..reset()
      ..moveTo(-2.8, .96)
      ..lineTo(-.12, -.79)
      ..lineTo(3.5, .08)
      ..lineTo(.21, 1.17)
      ..close();
    c.drawPath(path, ink);
    ink.color = const Color(0xffffe8b1).withValues(alpha: alpha);
    c.drawRect(const Rect.fromLTWH(-2.16, -1.17, .72, .49), ink);
    c.restore();
  }
}
