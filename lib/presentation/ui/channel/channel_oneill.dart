import 'dart:math' as math;
import 'dart:ui' as ui;

/// The two Meridian cameras use a 2:1 frame plus 20% overscan on both sides. All traffic uses the same crop
/// as the scene shader, including while the clear area between panels changes.
abstract final class ChannelOneill {
  static ui.Rect lens(
    double aspect,
    ({double left, double width}) stage,
    bool zenith,
    double mouseX,
    double mouseY,
  ) {
    final w = .969 * math.min(1.4, aspect / 2);
    final h = .969 * math.min(1.0, 2.8 / aspect);
    final hub = zenith ? .365 : .340;
    final centered = (1 - w) * (w < 1 ? .405 : .5);
    final focus = hub - w * (stage.left + stage.width * .36);
    final framing = ((1 - stage.width) / .36).clamp(0.0, 1.0);
    final left = centered + (focus - centered) * framing;
    return ui.Rect.fromLTWH(
      (left + .016 * mouseX).clamp(-.2, 1.2 - w),
      .5 * (1 - h) + .013 * mouseY,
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
    bool zenith,
  ) {
    final width = size.width / lens.width;
    final height = size.height / lens.height;
    final unit = width / 1600;
    final density = atlas.width / 2240;
    final transforms = <ui.RSTransform>[];
    final sprites = <ui.Rect>[];
    final colors = <ui.Color>[];
    final paint = ui.Paint()..filterQuality = ui.FilterQuality.low;

    void sprite(double x, double y, double scale, ui.Rect src, double opacity) {
      final left = (x - lens.left) * width - scale * src.width / 2;
      final top = (y - lens.top) * height - scale * src.height / 2;
      if (opacity < .01 ||
          left > size.width ||
          top > size.height ||
          left + scale * src.width < 0 ||
          top + scale * src.height < 0) {
        return;
      }
      transforms.add(ui.RSTransform(scale / density, 0, left, top));
      sprites.add(
        ui.Rect.fromLTRB(
          src.left * density,
          src.top * density,
          src.right * density,
          src.bottom * density,
        ),
      );
      colors.add(
        ui.Color.fromARGB((255 * opacity).round().clamp(0, 255), 255, 255, 255),
      );
    }

    void flush(ui.BlendMode blend) {
      if (sprites.isEmpty) return;
      canvas.drawAtlas(
        atlas,
        transforms,
        sprites,
        colors,
        ui.BlendMode.modulate,
        null,
        paint..blendMode = blend,
      );
      transforms.clear();
      sprites.clear();
      colors.clear();
    }

    // The sky lanes are in camera space. Each of the four strips contains
    // 24 bank angles sampled along a crossing, with a shared 1.31 px/m scale.
    final focal = zenith ? 756.8 : 780.8;
    const lanes = [
      (1070, .017, .59),
      (2540, -.127, .82),
      (3720, .184, .32),
      (4430, .16, .11),
      (5550, -.207, .91),
    ];
    for (var i = 0; i < lanes.length; i++) {
      final (distance, elevation, offset) = lanes[i];
      final phase = (t / (zenith ? 31 + i * 4 : 33 + i * 5) + offset) % 1;
      final s = phase * 1.36 - .68;
      final depth = 1 - .53 * s + .27 * s * s;
      // Enter from beyond the extra-wide frame before settling into the lane.
      final approach = math.min(0.0, s + .35);
      final offsetX = s / depth - 2.7 * approach * approach;
      final x = .5 + (i.isOdd ? -offsetX : offsetX);
      final rise =
          elevation +
          (zenith ? .058 : 0) +
          s * (i % 3 == 1 ? -.193 : .141) +
          .076 * s * s;
      final y = .5 - rise * focal / (800 * depth);
      final scale =
          unit * focal / (distance * (zenith ? .92 : 1) * depth * 1.31);
      final pose = (phase * 24).floor();
      final row = (zenith ? 8 : 0) + (i.isOdd ? 4 : 0) + pose ~/ 6;
      sprite(
        x,
        y,
        scale,
        ui.Rect.fromLTWH(1617.0 + 100 * (pose % 6), 1771.0 + row * 60, 98, 58),
        1,
      );
    }
    flush(ui.BlendMode.srcOver);

    void lamp(double x, double y, int hue, double radius, double power) {
      sprite(
        x,
        y,
        radius * unit / 39,
        ui.Rect.fromLTWH(1613.0 + 84 * hue, 1672, 78, 78),
        power,
      );
    }

    final beacons = zenith
        ? const [
            (.669, .813),
            (.766, .79),
            (.292, .815),
            (.931, .466),
            (.817, .708),
            (.752, .842),
            (.214, .887),
          ]
        : const [(.199, .620), (.965, .825), (.849, .930), (.880, .902)];
    for (var i = 0; i < beacons.length; i++) {
      final (x, y) = beacons[i];
      final blink = math.pow(.5 + .5 * math.cos(2.2 * t + i * 3.12), 14);
      lamp(x, y, 1, zenith ? 8 : 4.7, .9 * blink);
    }

    // Project the beacons from the hub plane. The port center, orbit depth
    // and radius are in metres relative to each physical observation point.
    final yaw = zenith ? .72 : .341;
    final pitch = zenith ? 1.243 : .211;
    final cy = math.cos(yaw), sy = math.sin(yaw);
    final cp = math.cos(pitch), sp = math.sin(pitch);
    final k = (zenith ? 2720 : 2540) / 2100;
    void orbit(
      double angle,
      double radius,
      double axial,
      int hue,
      double size,
      double power,
    ) {
      final x = k * radius * math.sin(angle);
      final y = (zenith ? 8349.6 : 7518) - k * radius * math.cos(angle);
      final z = (zenith ? 3810 : 15680) + k * axial;
      final d = x * sy + z * cy;
      final f = focal / (d * cp + y * sp);
      lamp(
        .5 + (x * cy - z * sy) * f / 1600,
        .5 - (y * cp - d * sp) * f / 800,
        hue,
        size,
        power,
      );
    }

    for (var i = 0; i < 12; i++) {
      final a = (zenith ? -.295 : .382) + math.pi * i / 6;
      final blink = math.pow(.5 + .5 * math.cos(3.71 * t + .7 * i), 17);
      orbit(
        a,
        i % 4 == 0 ? 2969 : 2444,
        0,
        1,
        zenith ? 8.4 : 5.7,
        (zenith ? .35 : .11) + .89 * blink,
      );
    }
    for (var j = 0; j < 3; j++) {
      final a = .067 * t + 2 * math.pi * j / 3 - .18;
      for (var i = 0; i < 5; i++) {
        orbit(a - .0105 * i, 1993, -204, 0, zenith ? 6 : 4, .74 - .12 * i);
      }
      orbit(-a * .75, 2284, -63, 2, zenith ? 10 : 6, .6);
    }
    flush(ui.BlendMode.plus);
  }
}
