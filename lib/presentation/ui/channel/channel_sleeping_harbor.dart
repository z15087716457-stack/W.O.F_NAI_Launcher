part of 'channel_shader_worlds.dart';

/// 沉眠之城。两台相机共用 1800 × 900 的构图坐标和不带灯光的巡航剪影。
abstract final class _SleepingHarbor {
  static Rect lens(
    double aspect,
    ({double left, double width}) stage,
    bool district,
    double mouseX,
    double mouseY,
  ) {
    final w = .972 * math.min(1.0, aspect / 2);
    final h = .972 * math.min(1.0, 2 / aspect);
    // Keep the buoy or the canal in the opening between the glass panels.
    final target = district ? .55 : .425;
    final left = target - (stage.left + stage.width / 2) * w;
    final x = left.clamp(.009, 1 - w - .009) + .009 * mouseX;
    final y = (1 - h) * (district ? .55 : .53) + .007 * mouseY;
    return Rect.fromLTWH(x, y.clamp(0.0, 1 - h), w, h);
  }

  static final _body = Path()
    ..moveTo(1, 0)
    ..lineTo(-.1, -.17)
    ..lineTo(-.68, -.7)
    ..lineTo(-.61, -.26)
    ..lineTo(-.91, -.19)
    ..lineTo(-.91, .2)
    ..lineTo(-.18, .24)
    ..close();
  static final _arms = Path()
    ..moveTo(-.55, .02)
    ..lineTo(-.81, -.49)
    ..moveTo(-.55, .02)
    ..lineTo(.81, -.49);
  static final _wing = Path()
    ..moveTo(-.02, .096)
    ..lineTo(-.6, .44)
    ..lineTo(-.77, .47)
    ..lineTo(-.61, .13)
    ..close();

  static void paintDrone(
    Canvas canvas,
    Size size,
    Rect lens,
    ui.Image atlas,
    double t,
    bool district,
  ) {
    final f = ((t + (district ? 4 : 3.7)) % 28) / 13;
    if (f >= 1) return;
    final x = district ? 655 + 1190 * f : -90 + 1980 * f;
    final y = district
        ? 563 - 51 * f + 12 * math.sin(f * math.pi * 2)
        : 302 - 166 * f + 23 * math.cos(f * 4);
    final r = district ? 13 + 16 * f : 13 + 4 * f;
    final opacity = .86 * math.min(f / .14, (1 - f) / .22).clamp(0.0, 1.0);
    final ink = Paint()
      ..color = const Color(0xFF172438).withValues(alpha: opacity);
    canvas.save();
    canvas.scale(
      size.width / (1800 * lens.width),
      size.height / (900 * lens.height),
    );
    canvas.translate(x - 1800 * lens.left, y - 900 * lens.top);
    canvas.rotate(.07 * math.cos(t));
    canvas.scale(r);
    canvas.drawPath(_body, ink);
    canvas.drawPath(
      _arms,
      ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = .083,
    );
    ink.style = PaintingStyle.fill;
    for (final side in [-.81, .81]) {
      canvas.drawRect(Rect.fromLTWH(side - .31, -.52, .6, .13), ink);
    }
    ink.color = const Color(0xFF374858).withValues(alpha: opacity);
    canvas.drawPath(_wing, ink);
    ink.color = const Color(0xFF112839).withValues(alpha: opacity * .55);
    for (final side in [-.81, .81]) {
      canvas.drawRect(Rect.fromLTWH(side - .63, -.54, 1.27, .042), ink);
    }
    canvas.restore();
  }
}
