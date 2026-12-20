import 'dart:math' as math;
import 'dart:ui' as ui;

/// Both factory cameras are framed in the same 2000 × 1000 coordinate
/// system as the architecture. The plate extends 400 units to each side.
abstract final class ChannelFoundry {
  static ui.Rect lens(
    double aspect,
    ({double left, double width}) stage,
    bool inside,
    double mouseX,
    double mouseY,
  ) {
    final w = .966 * math.min(1.4, aspect / 2);
    final h = .966 * math.min(1.0, 2.8 / aspect);
    final center = .5 * (1 - w);
    // Keep the main fin clear of the right panel and the crane lane over
    // the open channel, even when the two side panels differ in width.
    final focus = inside ? .519 : .660;
    final target = stage.left + stage.width * (inside ? .50 : .67);
    final shift = ((1 - stage.width) / .32).clamp(0.0, 1.0);
    final left = center + (focus - w * target - center) * shift;
    return ui.Rect.fromLTWH(
      (left + .013 * mouseX).clamp(-.2, 1.2 - w),
      (1 - h) / 2 + .012 * mouseY,
      w,
      h,
    );
  }

  static void paintTraffic(
    ui.Canvas canvas,
    ui.Size size,
    ui.Rect lens,
    ui.Image atlas,
    double t,
    bool inside,
  ) {
    canvas.save();
    canvas.scale(
      size.width / (2000 * lens.width),
      size.height / (1000 * lens.height),
    );
    canvas.translate(-lens.left * 2000, -lens.top * 1000);
    if (inside) {
      final lane = _TransferLane(canvas, atlas, t);
      lane.train(113, 815, -.18, true, .037, -236, 169, .93);
      lane.train(55, 737, -.13, false, .023, -233, 170, .94);
      final offset = t * 3.51 - 90;
      for (
        var i = ((offset - 270) / 88).ceil();
        i <= ((offset + 196) / 88).floor();
        i++
      ) {
        lane.hoist(88 * i - offset, i);
      }
    } else {
      _birds(canvas, t);
    }
    canvas.restore();
  }

  static void _birds(ui.Canvas canvas, double t) {
    final ink = ui.Paint()..color = const ui.Color(0x88244156);
    final path = ui.Path();
    for (var i = 0; i < 9; i++) {
      final u = .275 + .00247 * i + math.sin(47 * i) * .022 - .0121 * t;
      // Loop outside the extended plate on ultrawide displays.
      final x = (2350 * u + 249) % 2880 - 440;
      final y =
          399 -
          74 * math.sin(i * 127.94) -
          41 * math.cos(t * .295 + i * 36) +
          52 * math.sin(t * .14 + 2.2) -
          81 * ((x + 191) / 2350 - .3);
      final s =
          (.45 + .42 * (i * .374 % 1)) *
          (1.14 - .26 * math.cos(i * 45 + t * .23));
      final flap = math.max(0.0, math.cos(t * 1.6 + i * 4));
      final a =
          1.9 + 1.95 * (math.cos(4.86 * t + i * 43) + 1) * flap * flap * flap;
      path
        ..reset()
        ..moveTo(-10, -a)
        ..quadraticBezierTo(-4, -a - 2.1, 0, -.7)
        ..quadraticBezierTo(3, -a - 5, 11, -a - 2)
        ..quadraticBezierTo(4, -a - 3, 1, .8)
        ..lineTo(0, 1.8)
        ..quadraticBezierTo(-5, -a, -10, -a)
        ..close();
      canvas
        ..save()
        ..translate(x, y)
        ..scale(s)
        ..rotate(.11 + .35 * math.sin(i * 42 + .679 * t))
        ..drawPath(path, ink)
        ..restore();
    }
  }
}

/// The two railways and the overhead lift use the camera pitch, focal length
/// and world-space rail equations from the interior render.
class _TransferLane {
  _TransferLane(this.canvas, this.atlas, this.t);
  final ui.Canvas canvas;
  final ui.Image atlas;
  final double t;
  final ui.Paint paint = ui.Paint();
  final ui.Paint sprite = ui.Paint()..filterQuality = ui.FilterQuality.low;
  static final double _cos = math.cos(.184), _sin = math.sin(.184);

  static ui.Offset _project(double x, double height, double z) {
    final p = 1070 / ((height - 14) * _sin + z * _cos);
    return ui.Offset(824 + p * x, 678 - p * (height - 14) / _cos);
  }

  void _image(
    ui.Rect src,
    ui.Offset center,
    double w,
    double h, [
    double opacity = 1,
  ]) {
    sprite.color = ui.Color.fromRGBO(255, 255, 255, opacity);
    final density = atlas.width / 2240;
    canvas.drawImageRect(
      atlas,
      ui.Rect.fromLTRB(
        src.left * density,
        src.top * density,
        src.right * density,
        src.bottom * density,
      ),
      ui.Rect.fromCenter(center: center, width: w, height: h),
      sprite,
    );
  }

  void train(
    double height,
    double z,
    double slope,
    bool east,
    double speed,
    double lo,
    double hi,
    double scale,
  ) {
    ui.Offset at(double x, double up) =>
        _project(x, height + up * scale, z + slope * x);
    final head = east
        ? lo - 10 + ((.69 + t * speed) % 1) * (hi - lo + 315)
        : hi + 20 - ((.477 + t * speed) % 1) * (hi - lo + 325);
    final sign = east ? 1.0 : -1.0;
    final a = at(lo, 0), b = at(hi, 0);
    canvas
      ..save()
      ..clipRect(ui.Rect.fromLTRB(a.dx, b.dy - 35, b.dx, a.dy + 35));
    for (var i = 0; i < 11; i++) {
      final x = head - sign * 19 * i * scale;
      final end = x - sign * 18.6 * scale;
      if (math.max(x, end) < lo || math.min(x, end) > hi) continue;
      final nose = i == 0 ? (end - x) * .23 : 0.0;
      void stripe(double up, double width, int color, {double inset = 0}) {
        canvas.drawLine(
          at(x + inset, up),
          at(end, up),
          paint
            ..strokeWidth = width
            ..color = ui.Color(color),
        );
      }

      stripe(
        5,
        6,
        i == 0
            ? 0xFFD24C1B
            : i % 4 == 3
            ? 0xFFB64114
            : 0xFFC4CED0,
      );
      stripe(2.44, 1.7, 0xFF344052);
      stripe(5.8, 2.3, 0xFF334D60, inset: nose);
      stripe(7.7, 1.2, 0xFFFFFDEC, inset: nose);
      stripe(3.54, 1.03, 0xFFF0712D);
      if (i == 0) {
        _image(const ui.Rect.fromLTWH(1912, 2265, 96, 96), at(x, 4), 32, 32);
      } else if (i == 10) {
        _image(
          const ui.Rect.fromLTWH(2025, 2265, 96, 96),
          at(end, 3.9),
          14,
          14,
        );
      }
    }
    canvas.restore();
  }

  void hoist(double x, int index) {
    final z = 360 - 1.32 * x;
    final scale = 1070 / z;
    final alpha =
        ((x + 270) / 33).clamp(0.0, 1.0) *
        (.55 + .45 * ((x + 98) / 178).clamp(0.0, 1.0));
    final h =
        68 +
        14.5 * math.sin(index * 65.91) +
        .52 * math.cos(t * .89 + index * 1.17);
    final angle = .74 + .201 * math.sin(t * .39 + index * 37.9);
    final sin = math.sin(angle), cos = math.cos(angle);
    final swing =
        .17 * math.sin(.923 * t + 1.08 * index) +
        .44 * math.sin(.71 * t + 2.35 * index);
    ui.Offset point(double u, double height, double d) {
      final s = height > 135 ? .7971 : sin, c = height > 135 ? .60385 : cos;
      final sway = (160 - height) / 105 * swing;
      return _project(
        x + c * u + s * d + sway,
        height,
        z - s * u + c * d + .51 * sway,
      );
    }

    // Trolley elevation changes along the track. Sample the nearest of
    // twelve perspectives while keeping the cable anchors continuous.
    final pose = ((x / z + .38) / .145).round().clamp(0, 11);
    final car = point(0, 153, 0);
    if (car.dy > -25 * scale) {
      _image(
        ui.Rect.fromLTWH(
          1601 + 212.0 * (pose % 3),
          1603 + 156.0 * (pose ~/ 3),
          208,
          150,
        ),
        car,
        52 * scale,
        37.5 * scale,
        alpha,
      );
    }
    paint.color = ui.Color.fromRGBO(28, 43, 57, alpha * .78);
    for (final side in const [-1.0, 1.0]) {
      for (final depth in const [-1.0, 1.0]) {
        canvas.drawLine(
          point(side * 5.9, 148, depth * 2.1),
          point(side * 11.8, h + 5.2, depth * 1.8),
          paint..strokeWidth = math.max(.66, .164 * scale),
        );
        canvas.drawLine(
          point(side * 4.2, 148, depth * 2.3),
          point(side * 10.72, h + 5.2, depth * 1.8),
          paint..strokeWidth = math.max(.59, .112 * scale),
        );
      }
      canvas.drawLine(
        point(side * 2, 148, -2),
        point(side * 4.1, h + 5, 0),
        paint..strokeWidth = .56,
      );
    }
    final glimmer = .5 + .5 * math.sin(t * .75 + index * 2.72 + 1.17);
    final strength = glimmer * glimmer * glimmer;
    final corners = [
      point(-19.6, h - .75, 0),
      point(19.6, h - .75, 0),
      point(19.6, h - 17.65, 0),
      point(-19.6, h - 17.65, 0),
    ];
    final path = ui.Path()..addPolygon(corners, true);
    final film = alpha * (.24 + .76 * strength);
    final p = corners.first, r = corners[2];
    final gleam =
        .5 + .44 * math.sin(.022 * x - .595 * t + 1.64 * index - 1.89);
    paint
      ..color = ui.Color.fromRGBO(255, 255, 255, film)
      ..shader = ui.Gradient.linear(
        p,
        r,
        const [
          ui.Color(0xA45379BE),
          ui.Color(0x88AB88D9),
          ui.Color(0xAAE5B9FF),
          ui.Color(0xE6FFF5FF),
          ui.Color(0x9FD4AEF6),
          ui.Color(0x836DB8DD),
          ui.Color(0xADDCA8EA),
        ],
        [0, gleam * .3, gleam - .04, gleam, gleam + .05, .94 + .06 * gleam, 1],
      );
    canvas.drawPath(path, paint);
    paint
      ..shader = null
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = .22 * scale
      ..color = ui.Color.fromRGBO(229, 238, 255, film);
    canvas.drawPath(path, paint);
    canvas.save();
    canvas.translate(-1.49 * scale * sin, .26 * scale);
    canvas.drawPath(path, paint..strokeWidth = .12 * scale);
    canvas.restore();
    paint.style = ui.PaintingStyle.fill;
    final radius = scale * (3.24 + strength * 3.1);
    _image(
      const ui.Rect.fromLTWH(2132, 2265, 96, 96),
      r,
      2 * radius,
      2 * radius,
      alpha,
    );
    final left = point(-17, h, 0), right = point(17, h, 0);
    final span = right - left;
    canvas
      ..save()
      ..translate((left.dx + right.dx) / 2, (left.dy + right.dy) / 2)
      ..rotate(span.direction);
    _image(
      const ui.Rect.fromLTWH(1612, 2254, 252, 132),
      ui.Offset.zero,
      span.distance * 42 / 34,
      22 * scale,
      alpha,
    );
    canvas.restore();
  }
}
