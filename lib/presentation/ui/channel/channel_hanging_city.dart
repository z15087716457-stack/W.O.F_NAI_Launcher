import 'dart:math' as math;
import 'dart:ui' as ui;

/// 悬城 · 垂天。远景共用一台 2000 × 1000 相机，左右各预留 500 像素。
abstract final class ChannelHangingCity {
  static ui.Rect lens(
    double aspect,
    ({double left, double width}) stage,
    bool _,
    double mouseX,
    double mouseY,
  ) {
    final w = .967 * math.min(1.5, aspect / 2);
    final h = .967 * math.min(1.0, 3.0 / aspect);
    // Frame the rift against the visible canvas, keeping room for the pylons
    // to its left. On narrow layouts both halves must survive the crop.
    final center = (1 - w) * (.5 + .124 * math.min(1, w));
    final target = stage.left + .59 * stage.width;
    final weight = ((1 - stage.width) / .32).clamp(0.0, 1.0);
    final left = center + (.574 - target * w - center) * weight;
    return ui.Rect.fromLTWH(
      (left + .010 * mouseX).clamp(-.25, 1.25 - w),
      (1 - h) * .44 + .008 * mouseY,
      w,
      h,
    );
  }

  static const _tilt = .121;
  static const _zoom = 1670.0;
  static final _cos = math.cos(_tilt);
  static final _sin = math.sin(_tilt);
  static final _axisY = 775 - _zoom * _sin / _cos;
  static final _threads = _grow();
  static final _motes = List<double>.generate(1320, (i) {
    final v = 43971.652 * math.sin(i * 115.731 + .61);
    return v - v.floor();
  }, growable: false);

  static List<_Thread> _grow() {
    // Keep the projected strands attached to the same sockets as the bake.
    var seed = 91422;
    double random() {
      seed = (seed * 1664525 + 1013904223) & 0xffffffff;
      return seed / 4294967296;
    }

    final anchors = List.generate(
      32,
      (i) => (
        x: (i.isOdd ? 1 : -1) * (235 + 2660 * random()),
        z: 11140 + 1500 * random(),
        y: 1710 + 210 * random(),
        tip: 54 + 690 * random(),
      ),
    );
    final threads = <_Thread>[];
    for (final a in anchors) {
      final phase = random() * 6.28, wind = (random() - .5) * 337;
      for (var i = 0; i < 6; i++) {
        threads.add(
          _Thread(
            x: a.x + (random() - .5) * 137,
            z: a.z + 300 * random(),
            top: a.y - 34,
            length: a.y - a.tip - 318 * random(),
            phase: phase + .24 * random(),
            bend: wind + 138 * (random() - .5),
            amplitude: 18 + 39 * random(),
            speed: random(),
            radius: 1.66 * (i == 1 ? 4.2 : 1.45 * random() + .47),
          ),
        );
      }
    }
    return threads;
  }

  static double _bell(double x) => math.exp(-x * x);

  static void paintRain(
    ui.Canvas canvas,
    ui.Size size,
    ui.Rect lens,
    ui.Image _,
    double t,
    bool _,
  ) {
    canvas.save();
    canvas.scale(
      size.width / (2000 * lens.width),
      size.height / (1000 * lens.height),
    );
    canvas.translate(-lens.left * 2000, -lens.top * 1000);
    final phase = (.091 * t + .849) % 1;
    final beat =
        _bell((phase - .205) * 9) +
        .51 * _bell((phase - .437) * 16) +
        .07 * math.sin(.41 * t);
    // Batch the strokes by pigment and gauge instead of making one draw
    // call per filament and droplet. This runs only on a scene-cache miss.
    final strands = [ui.Path(), ui.Path(), ui.Path()];
    final drops = ui.Path(), glints = ui.Path();
    for (final f in _threads) {
      final path =
          strands[f.radius > 4
              ? 2
              : f.speed > .83
              ? 1
              : 0];
      final length = f.length + 35 * math.sin(.51 * t + f.phase) + 24 * beat;
      final sweep = f.bend + f.amplitude * math.sin(.89 * t + f.phase * 4);
      final q = f.phase + (.34 + .089 * f.speed) * t;
      final rise = ((f.speed * 7 - t * (.082 + .045 * f.speed)) % 1) * 9;
      var prevX = 0.0, prevY = 0.0;
      for (var j = 0; j <= 9; j++) {
        final u = j / 9, u2 = u * u;
        final y = f.top - u * length;
        final z = f.z + f.amplitude * u2 * math.cos(q + 4.3 * u);
        final k = _zoom / (_cos * z + _sin * y);
        final bend =
            sweep * u +
            f.amplitude *
                (.76 * u * math.sin(q + 6.3 * u) +
                    .85 * u2 * math.sin(9.69 * u - t * .76 + f.phase));
        final px = 1148 + (f.x + bend) * k;
        final py = _axisY + (_sin * z - _cos * y) * k;
        if (j == 0) {
          path.moveTo(px, py);
        } else {
          path.lineTo(px, py);
          if ((f.radius > 3 || f.speed > .74) && j - 1 <= rise && rise < j) {
            final v = rise - (j - 1);
            final x = prevX + (px - prevX) * v, y = prevY + (py - prevY) * v;
            final r =
                math.max(.48, f.radius * _zoom / f.z) *
                math.min(1.0, 2 * math.sin(math.pi * rise / 9));
            drops.addOval(
              ui.Rect.fromLTRB(
                x - 1.5 * r,
                y - 2.7 * r,
                x + 1.5 * r,
                y + 2.7 * r,
              ),
            );
            glints.addRect(
              ui.Rect.fromLTWH(x - .8 * r, y - 1.2 * r, .82 * r, 1.6 * r),
            );
          }
        }
        prevX = px;
        prevY = py;
      }
    }
    final paint = ui.Paint()..style = ui.PaintingStyle.stroke;
    const ink = [0x55210e19, 0x305b1919, 0x54210e19];
    for (var i = 0; i < strands.length; i++) {
      canvas.drawPath(
        strands[i],
        paint
          ..strokeWidth = i == 2 ? .98 : .48
          ..color = ui.Color(ink[i]),
      );
    }
    paint.style = ui.PaintingStyle.fill;
    canvas.drawPath(drops, paint..color = const ui.Color(0xca360c18));
    canvas.drawPath(glints, paint..color = const ui.Color(0xcfffa061));
    final dust = [ui.Path(), ui.Path(), ui.Path()];
    for (var i = 0; i < _motes.length; i += 5) {
      final depth = _motes[i + 2], n = _motes[i + 4];
      final u = (_motes[i + 1] + t * (.047 + depth * .164) * .74) % 1;
      final x =
          1148 +
          (_motes[i] - .5) * 991 * (1 - .18 * u) +
          21 * math.sin(_motes[i + 3] * 6.28 + u * 4) +
          u * (n - .5) * 31;
      final r = .86 * (.25 + depth * depth) * math.sin(math.pi * u);
      dust[n > .78
              ? 2
              : n > .55
              ? 1
              : 0]
          .addRect(
            ui.Rect.fromLTWH(x, 794 - 398 * u, r, r * (1 + 4 * _motes[i + 3])),
          );
    }
    const grit = [0x59120615, 0x59b1301c, 0x59ffdca7];
    for (var i = 0; i < dust.length; i++) {
      canvas.drawPath(dust[i], paint..color = ui.Color(grit[i]));
    }
    canvas.restore();
  }
}

class _Thread {
  const _Thread({
    required this.x,
    required this.z,
    required this.top,
    required this.length,
    required this.phase,
    required this.bend,
    required this.amplitude,
    required this.speed,
    required this.radius,
  });
  final double x, z, top, length, phase, bend, amplitude, speed, radius;
}
