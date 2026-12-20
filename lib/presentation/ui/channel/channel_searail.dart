import 'dart:math' as math;
import 'dart:ui' as ui;

/// 晴空线的取景和海鸥。镜头与着色器共用 2000 × 1000 的投影坐标。
abstract final class ChannelSearail {
  static ui.Rect lens(
    double aspect,
    ({double left, double width}) stage,
    bool _,
    double mouseX,
    double mouseY,
  ) {
    // The sky and catenary extend 600 units past both edges of the preview.
    final w = math.min(1.52, .51 * aspect);
    final h = math.min(1.02, 3.04 / aspect);
    final visibleWidth = w * stage.width;
    final weight = ((.95 - visibleWidth) / .55).clamp(0.0, 1.0);
    // Preserve the tail lamps and cloud summit in between the two panels.
    final center = .5 + .105 * weight;
    final left = center - (stage.left + .5 * stage.width) * w;
    // Keep the train beneath the welcome text as the side panels close in.
    final panelWeight = ((1 - stage.width) / .50).clamp(0.0, 1.0);
    final shift = .056 * panelWeight * weight;
    final top = math.max(.827 - h, math.min(.519 - h * .5 - shift, .015));
    return ui.Rect.fromLTWH(
      (left + .011 * mouseX).clamp(-.26, 1.26 - w),
      top + .011 * mouseY,
      w,
      h,
    );
  }

  static void paintGulls(
    ui.Canvas canvas,
    ui.Size size,
    ui.Rect lens,
    ui.Image _,
    double t,
    bool _,
  ) {
    final wings = ui.Path(), highlights = ui.Path();
    final bounds = ui.Rect.fromLTWH(
      2000 * lens.left,
      1000 * lens.top,
      2000 * lens.width,
      1000 * lens.height,
    );
    final clip = bounds.inflate(18);
    for (var j = 0; j < 10; j++) {
      final f = (.145 + j * .572) % 1;
      final d = (.033 + math.sin(j * 7.82) * 7.153) % 1;
      final drift = (.324 + t / 329 + .051 * math.sin(j * 14.92)) % 1;
      // Cross the entire extended sky before wrapping out of sight.
      final x = drift * 3400 - 656;
      final y =
          400 +
          d * 108 +
          13 * math.sin(.38 * t + j) +
          44 * math.sin(drift * 9.4);
      if (!clip.contains(ui.Offset(x, y))) continue;
      final scale = 4.5 + f * f * 8.5;
      final flap =
          .26 +
          .48 * math.cos(t * 1.5 + j) +
          .64 * math.sin(7.2 * t + j * 20) * math.max(0, math.sin(.92 * t + j));
      final bank = .27 * math.sin(.84 * t + j * 3) - .05;
      for (var side = -1; side <= 1; side += 2) {
        final span = side * scale;
        final tip = y - (flap * .76 - bank * side) * scale;
        final mid = y - (flap * .94 + .27 - bank * side * .39) * scale;
        wings
          ..moveTo(x - .08 * span, y + .08 * scale)
          ..quadraticBezierTo(x + .39 * span, mid, x + span, tip)
          ..quadraticBezierTo(
            x + .56 * span,
            mid + .18 * scale,
            x + .18 * span,
            y + .08 * scale,
          )
          ..lineTo(x, y + .145 * scale)
          ..close();
        highlights
          ..moveTo(x + .05 * span, y)
          ..quadraticBezierTo(x + .44 * span, mid, x + .84 * span, tip);
      }
    }
    canvas.save();
    canvas.scale(size.width / bounds.width, size.height / bounds.height);
    canvas.translate(-bounds.left, -bounds.top);
    final paint = ui.Paint()..color = const ui.Color(0xcf1d4660);
    canvas.drawPath(wings, paint);
    canvas.drawPath(
      highlights,
      paint
        ..color = const ui.Color(0xdff4ffff)
        ..strokeWidth = .73
        ..style = ui.PaintingStyle.stroke,
    );
    canvas.restore();
  }
}
