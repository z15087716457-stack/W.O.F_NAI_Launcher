import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Tianhe uses the same 2:1 camera gate for both views and 30% overscan
/// on each side. Project train and birds in gate coordinates before cropping.
abstract final class ChannelDam {
  static ui.Rect lens(
    double aspect,
    ({double left, double width}) stage,
    bool below,
    double mouseX,
    double mouseY,
  ) {
    final tight = ((1 - stage.width) / .53).clamp(0.0, 1.0);
    final width = math.min(
      math.min(1.54, aspect * .77),
      math.max(.978, aspect * (.489 + .281 * tight)),
    );
    final height = 2 * width / aspect;
    final visible = width * stage.width;
    final focus = ((.95 - visible) / .41).clamp(0.0, 1.0);
    final portrait = ((.51 - visible) / .24).clamp(0.0, 1.0);
    // Favor the first pylon and the tracks above, and the nearest
    // spillway between the station light and the "07" buttress below.
    final center = below
        ? .5 + .025 * focus + .036 * portrait
        : .5 - .114 * focus - .054 * portrait;
    final left = center - (stage.left + stage.width / 2) * width;
    return ui.Rect.fromLTWH(
      (left + .008 * mouseX).clamp(-.28, 1.28 - width),
      .5 - height / 2 + .006 * mouseY,
      width,
      height,
    );
  }

  // Reframe the near deck independently when panels cover the left
  // edge. Keep the lamp and its reflection together, clear of the spillway.
  static ui.Offset deckOffset(
    ui.Rect crop,
    double stageLeft,
    double mouseX,
    double mouseY,
  ) {
    final visibleLeft = crop.left + crop.width * stageLeft;
    final shift = (visibleLeft - .109).clamp(0.0, .26);
    return ui.Offset(
      (.013 * mouseX - shift).clamp(-.295 - crop.left, 1.295 - crop.right),
      .018 * mouseY,
    );
  }

  static void paintTraffic(
    ui.Canvas canvas,
    ui.Size size,
    ui.Rect lens,
    ui.Image atlas,
    double t,
    bool below,
  ) {
    if (below) return;
    canvas
      ..save()
      ..scale(size.width / lens.width, size.height / lens.height)
      ..translate(-lens.left, -lens.top);
    _DamTrain(atlas.width / 2304).paint(canvas, atlas, t);
    _birds(canvas, t);
    canvas.restore();
  }

  static void _birds(ui.Canvas canvas, double t) {
    final path = ui.Path();
    final paint = ui.Paint();
    for (var j = 0; j < 10; j++) {
      final far = j ~/ 5;
      final x =
          (.0154 * t * (1 + .06 * far) +
                  .529 +
                  .42 * far +
                  .0235 * (j % 5) +
                  .012 * math.sin(j * 33) +
                  .34) %
              1.68 -
          .34;
      final y =
          .196 +
          .0058 * (j % 5) +
          .077 * far +
          .021 * math.cos(j * 6.94) +
          .027 * math.sin(x * 8 + far) +
          .012 * math.sin(j * 17.87 + .73 * t);
      final span = (.0042 + .0033 * (j * .617 % 1)) * (1 - .36 * far);
      final flap = (3 * math.sin(.771 * t + 2 * j)).clamp(0.0, 1.0);
      final phase = 3.98 * t + j * 2.8;
      final up = math.sin(phase) * flap + .22;
      final tip = math.sin(phase - 1.1) * flap - .5;
      path.reset();
      for (final dir in const [-1.0, 1.0]) {
        path
          ..moveTo(.09, 0)
          ..quadraticBezierTo(
            dir * .36,
            -.39 * up - .18,
            dir * .55,
            -.31 * up - .123,
          )
          ..lineTo(dir, -.31 * up - .18 * tip)
          ..quadraticBezierTo(dir * .6, -.31 * up - .049, 0, .148)
          ..close();
      }
      paint.color = far == 0
          ? const ui.Color(0xe80d2b49)
          : const ui.Color(0xd6445970);
      canvas
        ..save()
        ..translate(x, y)
        ..scale(span, 2 * span)
        ..rotate(.34 * math.sin(.33 * t + j * 2.26))
        ..drawPath(path, paint)
        ..restore();
    }
  }
}

/// Batch the shadows, sides, roofs, cab and headlight into one textured mesh.
class _DamTrain {
  _DamTrain(this._density);
  final double _density;

  static const _cars = [0, 1, 4, 4, 3, 2, 2, 1];
  // At most two consists are on the visible reach of track.
  static final _maxFaces = 2 * (3 * _cars.length + 2);
  static final _indices = Uint16List.fromList([
    for (var i = 0; i < _maxFaces * 4; i += 4) ...[
      i,
      i + 1,
      i + 2,
      i,
      i + 2,
      i + 3,
    ],
  ]);
  static final _identity = Float64List.fromList(const [
    1,
    0,
    0,
    0,
    0,
    1,
    0,
    0,
    0,
    0,
    1,
    0,
    0,
    0,
    0,
    1,
  ]);
  final _xy = Float32List(_maxFaces * 8);
  final _uv = Float32List(_maxFaces * 8);
  final _colors = Int32List(_maxFaces * 4);
  final _depth = Float64List(_cars.length + 1);
  int _vertices = 0;

  // The dam axis is x(z) = -114 - .15z + .00092z². Use the same
  // projection and camera elevation as the pre-rendered rails.
  static ui.Offset _project(double x, double y, double z) => ui.Offset(
    .5 + .82 * ((x - 114) / z - .15 + .00092 * z),
    .39 + 1.64 * (47 - y) / z,
  );

  void _point(ui.Offset p, double u, double v, int tint) {
    final i = 2 * _vertices;
    _xy[i] = p.dx;
    _xy[i + 1] = p.dy;
    _uv[i] = u * _density;
    _uv[i + 1] = v * _density;
    _colors[_vertices++] = tint;
  }

  void _face(
    ui.Offset a,
    ui.Offset b,
    ui.Offset c,
    ui.Offset d,
    double x,
    double y,
    double w,
    double h,
    double opacity,
  ) {
    final tint = (opacity * 255).round() << 24 | 0xffffff;
    _point(a, x + .5, y + .5, tint);
    _point(b, x + w - .5, y + .5, tint);
    _point(c, x + w - .5, y + h - .5, tint);
    _point(d, x + .5, y + h - .5, tint);
  }

  void _consist(double start) {
    _depth[0] = start;
    for (int i = 0; i < _cars.length; i++) {
      final z = _depth[i];
      final slope = -.15 + .00184 * z;
      _depth[i + 1] = z + 17.1 / math.sqrt(1 + slope * slope);
    }
    for (int i = _cars.length - 1; i >= 0; i--) {
      final z = _depth[i], end = _depth[i + 1];
      if (end <= 100 || z >= 660) continue;
      final h = i == 0 || i == _cars.length - 1 ? 5.63 : 4.94;
      final fade = ((660 - z) / 276).clamp(0.0, 1.0) * .97;
      final front = _project(12, h, z);
      final back = _project(12, h, end);
      final other = _project(8, h, z);
      final bottom = _project(12, .67, z);
      final u = 2049.0 + 128 * (_cars[i] % 2);
      final v = 3713.0 + 85 * (_cars[i] ~/ 2);
      _face(
        _project(8.3, .46, z),
        _project(8.3, .46, end),
        _project(14.22, .46, end + 1.2),
        _project(14.22, .46, z + 1.2),
        2178,
        3949,
        40,
        12,
        fade * .64,
      );
      _face(front, back, _project(12, .67, end), bottom, u, v, 126, 36, fade);
      _face(other, _project(8, h, end), back, front, u, v + 38, 126, 30, fade);
      if (i != 0) continue;
      _face(
        other,
        front,
        bottom,
        _project(8, .67, z),
        2177,
        3883,
        48,
        58,
        fade,
      );
      final center = _project(9.9, 3.11, z);
      final light = ui.Rect.fromCenter(
        center: center,
        width: 5.45 / z,
        height: 10.9 / z,
      );
      _face(
        light.topLeft,
        light.topRight,
        light.bottomRight,
        light.bottomLeft,
        2230,
        3884,
        64,
        64,
        fade,
      );
    }
  }

  void paint(ui.Canvas canvas, ui.Image atlas, double t) {
    final lead = 644 - (t * 6.9 + 415) % 520;
    for (int i = 1; i >= -1; i--) {
      final z = lead + i * 520;
      if (z <= 660 && z >= -40) _consist(z);
    }
    if (_vertices == 0) return;
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      Float32List.sublistView(_xy, 0, 2 * _vertices),
      textureCoordinates: Float32List.sublistView(_uv, 0, 2 * _vertices),
      colors: Int32List.sublistView(_colors, 0, _vertices),
      indices: Uint16List.sublistView(_indices, 0, 6 * (_vertices ~/ 4)),
    );
    final shader = ui.ImageShader(
      atlas,
      ui.TileMode.clamp,
      ui.TileMode.clamp,
      _identity,
      filterQuality: ui.FilterQuality.low,
    );
    canvas.drawVertices(
      mesh,
      ui.BlendMode.modulate,
      ui.Paint()..shader = shader,
    );
    mesh.dispose();
    shader.dispose();
  }
}
