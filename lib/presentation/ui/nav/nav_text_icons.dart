import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../widgets/common/studio_animated_icon.dart';
import '../../widgets/common/studio_icons.dart';
import 'nav_contract.dart';

/// 文本工作区导航栏原创矢量图标（与 StudioIcons 共用 24×24、1.7 线宽、圆端帽设计规范，
/// 母版留存于 `tool/branding/studio_icons/text_*.svg`）。
///
/// - [NavTextPage.writing]：稿纸页框 · 钢笔尖（点击时笔尖飞入行尾划出新一行墨迹再落回）；
/// - [NavTextPage.stories]：游戏库 · 手柄按键；
/// - [NavTextPage.lorebook]：星徽典籍（点击时书身微压轻弹，封面四芒星徽顺时针旋亮 90°）；
class TextNavAnimatedIcon extends StatefulWidget {
  const TextNavAnimatedIcon({
    super.key,
    required this.page,
    this.trigger = 0,
    this.size = 20,
    required this.color,
    this.reducedMotion = false,
  });

  final NavTextPage page;
  final int trigger;
  final double size;
  final Color color;
  final bool reducedMotion;

  @override
  State<TextNavAnimatedIcon> createState() => _TextNavAnimatedIconState();
}

class _TextNavAnimatedIconState extends State<TextNavAnimatedIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _playing = false;
  bool _motionAllowed = true;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() => _playing = false);
        }
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motionAllowed =
        !widget.reducedMotion &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (!_motionAllowed) _stop();
  }

  void _stop() {
    _controller.stop();
    _controller.value = 0;
    _playing = false;
  }

  @override
  void didUpdateWidget(covariant TextNavAnimatedIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reducedMotion != widget.reducedMotion) {
      _motionAllowed =
          !widget.reducedMotion &&
          !MediaQuery.disableAnimationsOf(context) &&
          TickerMode.valuesOf(context).enabled;
      if (!_motionAllowed) _stop();
    }
    if (oldWidget.page != widget.page) _stop();
    if (widget.page == NavTextPage.statistics) return;
    if (oldWidget.trigger != widget.trigger && _motionAllowed && !_playing) {
      _controller.duration = Duration(
        milliseconds: switch (widget.page) {
          NavTextPage.writing => 600,
          NavTextPage.novels ||
          NavTextPage.characters ||
          NavTextPage.stories => 600,
          NavTextPage.lorebook => 580,
          NavTextPage.workshop || NavTextPage.statistics => 560,
        },
      );
      _playing = true;
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.page == NavTextPage.statistics) {
      return StudioAnimatedIcon(
        icon: StudioIcons.statistics,
        trigger: widget.trigger,
        size: widget.size,
        color: widget.color,
        reducedMotion: widget.reducedMotion,
      );
    }

    final theme = IconTheme.of(context);
    final effectiveColor = widget.color.withValues(
      alpha: widget.color.a * (theme.opacity ?? 1),
    );
    return SizedBox.square(
      dimension: widget.size,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: TextNavIconPainter(
            page: widget.page,
            progress: _controller,
            playing: _playing,
            color: effectiveColor,
          ),
        ),
      ),
    );
  }
}

/// 文本工作区三枚原创导航图标矢量与分部件点击动效绘制器。
class TextNavIconPainter extends CustomPainter {
  TextNavIconPainter({
    required this.page,
    required this.progress,
    required this.playing,
    required this.color,
  }) : super(repaint: progress);

  final NavTextPage page;
  final Animation<double> progress;
  final bool playing;
  final Color color;

  static double _ease(double t) {
    final x = t.clamp(0.0, 1.0);
    return x * x * (3 - 2 * x);
  }

  static double _mix(double a, double b, double t) => a + (b - a) * t;

  static double _keys(double t, List<(double, double)> frames) {
    if (t <= frames.first.$1) return frames.first.$2;
    for (var i = 1; i < frames.length; i++) {
      if (t <= frames[i].$1) {
        final a = frames[i - 1];
        final b = frames[i];
        return _mix(a.$2, b.$2, _ease((t - a.$1) / (b.$1 - a.$1)));
      }
    }
    return frames.last.$2;
  }

  static double _pulse(double t, double start, double end) =>
      t <= start || t >= end
      ? 0
      : math.sin(math.pi * (t - start) / (end - start));

  void _around(
    Canvas canvas,
    double x,
    double y, {
    double sx = 1,
    double sy = 1,
    double angle = 0,
  }) {
    canvas.translate(x, y);
    if (angle != 0) canvas.rotate(angle);
    if (sx != 1 || sy != 1) canvas.scale(sx, sy);
    canvas.translate(-x, -y);
  }

  Paint _stroke(double width, {double opacity = 1}) => Paint()
    ..color = color.withValues(alpha: color.a * opacity.clamp(0.0, 1.0))
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = width;

  Paint _fill({double opacity = 1}) => Paint()
    ..color = color.withValues(alpha: color.a * opacity.clamp(0.0, 1.0))
    ..style = PaintingStyle.fill;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = playing ? progress.value.clamp(0.0, 1.0) : 0.0;
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    switch (page) {
      case NavTextPage.writing:
        _paintWriting(canvas, t);
      case NavTextPage.stories:
        _gamepad(canvas, t);
      case NavTextPage.novels:
        _book(canvas, t);
      case NavTextPage.characters:
        final k = _pulse(t, 0, 1);
        canvas.drawCircle(Offset(9, 8 - k * 2), 3.5, _stroke(1.7));
        canvas.drawPath(
          Path()
            ..moveTo(2, 20)
            ..cubicTo(2, 11, 16, 11, 16, 20)
            ..moveTo(16, 5)
            ..cubicTo(21, 5, 21, 12, 16, 12)
            ..moveTo(17, 15)
            ..quadraticBezierTo(22, 15, 22, 20),
          _stroke(1.7),
        );
      case NavTextPage.lorebook:
        _paintLorebook(canvas, t);
      case NavTextPage.workshop:
        _paintWorkshop(canvas, t);
      case NavTextPage.statistics:
        break;
    }
    canvas.restore();
  }

  void _book(Canvas c, double t) {
    final a = _pulse(t, 0, 1);
    c.translate(0, -a * 1.2);
    for (final e in [-1, 1]) {
      c.save();
      c.translate(12, 0);
      c.scale(e.toDouble(), 1);
      c.drawPath(
        Path()
          ..moveTo(0, 7)
          ..quadraticBezierTo(4, 3, 10, 5)
          ..lineTo(10, 18)
          ..quadraticBezierTo(4, 16, 0, 20)
          ..close(),
        _stroke(1.65),
      );
      c.restore();
    }
    c.drawPath(
      Path()
        ..moveTo(12, 7)
        ..lineTo(12 + 6 * math.cos(t * math.pi * 2), 3 - a * 2)
        ..relativeLineTo(0, 12)
        ..lineTo(12, 20),
      _stroke(1.4, opacity: .62 + .38 * a),
    );
  }

  void _gamepad(Canvas c, double t) {
    _around(
      c,
      12,
      12,
      angle: _keys(t, const [(0, 0), (.3, -.14), (.67, .087), (1, 0)]),
    );
    final shell = Path()
      ..moveTo(8, 5.8)
      ..cubicTo(4.8, 5, 3.6, 7, 2.7, 10.6)
      ..cubicTo(1.8, 14.3, .7, 19, 3.6, 19)
      ..cubicTo(5.2, 19, 7.1, 15.4, 8.7, 15.4)
      ..lineTo(15.3, 15.4)
      ..cubicTo(16.9, 15.4, 18.8, 19, 20.4, 19)
      ..cubicTo(23.3, 19, 22.2, 14.3, 21.3, 10.6)
      ..cubicTo(20.4, 7, 19.2, 5, 16, 5.8)
      ..quadraticBezierTo(12, 6.8, 8, 5.8)
      ..close()
      ..moveTo(5.7, 10.9)
      ..relativeLineTo(4, 0)
      ..moveTo(7.7, 8.9)
      ..relativeLineTo(0, 4);
    c.drawPath(shell, _stroke(1.7));
    void key(Offset center, double offset) {
      final press = _pulse(t, offset, offset + .42);
      c.drawCircle(center, 1.25 - .55 * press, _fill(opacity: 1 - .4 * press));
    }

    key(const Offset(15.1, 11.9), .1);
    key(const Offset(17.9, 9.7), .32);
  }

  /// ① 写作工坊：稿纸页框 · 钢笔尖（与生图「画框 + 画笔」成双子对偶）。
  void _paintWriting(Canvas canvas, double t) {
    final pagePath = Path()
      ..moveTo(9.2, 20.5)
      ..lineTo(5, 20.5)
      ..quadraticBezierTo(3, 20.5, 3, 18.5)
      ..lineTo(3, 5)
      ..quadraticBezierTo(3, 3, 5, 3)
      ..lineTo(16.5, 3)
      ..quadraticBezierTo(18.5, 3, 18.5, 5)
      ..lineTo(18.5, 8.8);
    canvas.drawPath(pagePath, _stroke(1.7));

    final linesPath = Path()
      ..moveTo(6.4, 7.6)
      ..lineTo(14.6, 7.6)
      ..moveTo(6.4, 11.4)
      ..lineTo(12.2, 11.4);
    canvas.drawPath(
      linesPath,
      _stroke(1.55, opacity: 1 - 0.2 * _pulse(t, 0.15, 0.75)),
    );

    final trim = t == 0
        ? 1.0
        : _keys(t, [(0, 1), (0.16, 0.0), (0.24, 0.0), (0.64, 1), (1, 1)]);
    final line3Alpha = t == 0
        ? 1.0
        : _keys(t, [(0, 1), (0.16, 0.08), (0.26, 1), (1, 1)]);
    if (trim > 0.01) {
      final inkPath = Path()
        ..moveTo(6.4, 15.2)
        ..lineTo(6.4 + 3.8 * trim, 15.2);
      canvas.drawPath(inkPath, _stroke(1.55, opacity: line3Alpha));
    }

    canvas.save();
    var tipX = 11.6;
    var tipY = 21.0;
    var angleDeg = 0.0;
    var scale = 1.0;
    if (t > 0) {
      if (t < 0.24) {
        tipX = _keys(t, [(0, 11.6), (0.1, 10.6), (0.24, 6.4)]);
        tipY = _keys(t, [(0, 21.0), (0.1, 19.2), (0.24, 15.2)]);
        angleDeg = _keys(t, [(0, 0), (0.1, -6), (0.24, 12)]);
        scale = _keys(t, [(0, 1), (0.24, 0.86)]);
      } else if (t < 0.64) {
        final v = _ease((t - 0.24) / 0.40);
        tipX = _mix(6.4, 10.4, v);
        tipY = 15.2 - math.sin(v * math.pi * 2) * 0.65;
        angleDeg = 12 + math.sin(v * math.pi * 2) * 4;
        scale = 0.86;
      } else {
        tipX = _keys(t, [(0.64, 10.4), (0.76, 11.8), (0.92, 11.5), (1, 11.6)]);
        tipY = _keys(t, [(0.64, 15.2), (0.76, 13.8), (0.92, 21.2), (1, 21.0)]);
        angleDeg = _keys(t, [(0.64, 12), (0.76, 8), (0.92, -2), (1, 0)]);
        scale = _keys(t, [(0.64, 0.86), (0.9, 1), (1, 1)]);
      }
    }
    canvas.translate(tipX, tipY);
    if (angleDeg != 0) canvas.rotate(angleDeg * math.pi / 180);
    if (scale != 1) canvas.scale(scale);
    canvas.translate(-11.6, -21.0);

    final nibOutline = Path()
      ..moveTo(11.6, 21.0)
      ..lineTo(13.5, 15.3)
      ..lineTo(18.1, 10.7)
      ..lineTo(20.9, 13.5)
      ..lineTo(16.3, 18.1)
      ..close();
    canvas.drawPath(nibOutline, _stroke(1.65));

    final nibSlit = Path()
      ..moveTo(11.6, 21.0)
      ..lineTo(15.6, 17.0);
    canvas.drawPath(nibSlit, _stroke(1.35));
    canvas.restore();
  }

  /// ② 故事设定库：星徽典籍（方案 B，硬壳典籍 + 封面四芒星徽）。
  void _paintLorebook(Canvas canvas, double t) {
    final hop = t == 0
        ? 0.0
        : _keys(t, [(0, 0), (0.15, 0.5), (0.42, -1.1), (0.75, 0.15), (1, 0)]);
    final sy = t == 0
        ? 1.0
        : _keys(t, [(0, 1), (0.15, 0.94), (0.42, 1.04), (1, 1)]);

    canvas.save();
    if (hop != 0) canvas.translate(0, hop);
    if (sy != 1) _around(canvas, 12, 20, sy: sy);

    final cover = Path()
      ..moveTo(4.5, 18.5)
      ..lineTo(4.5, 5.2)
      ..quadraticBezierTo(4.5, 3.2, 6.5, 3.2)
      ..lineTo(18.2, 3.2)
      ..quadraticBezierTo(19.6, 3.2, 19.6, 4.6)
      ..lineTo(19.6, 16.8)
      ..lineTo(6.8, 16.8)
      ..quadraticBezierTo(4.5, 16.8, 4.5, 18.8)
      ..quadraticBezierTo(4.5, 20.8, 6.8, 20.8)
      ..lineTo(19.2, 20.8);
    canvas.drawPath(cover, _stroke(1.7));

    final spine = Path()
      ..moveTo(7.8, 3.5)
      ..lineTo(7.8, 16.5);
    canvas.drawPath(spine, _stroke(1.35));

    canvas.save();
    final starAngle = (math.pi / 2) * _ease(t);
    final starScale = 1 + 0.2 * _pulse(t, 0.12, 0.82);
    _around(canvas, 13.7, 10, sx: starScale, sy: starScale, angle: starAngle);
    final star = Path()
      ..moveTo(13.7, 6.7)
      ..lineTo(14.6, 9.1)
      ..lineTo(17.0, 10)
      ..lineTo(14.6, 10.9)
      ..lineTo(13.7, 13.3)
      ..lineTo(12.8, 10.9)
      ..lineTo(10.4, 10)
      ..lineTo(12.8, 9.1)
      ..close();
    canvas.drawPath(star, _fill());
    canvas.restore();

    canvas.restore();
  }

  /// ③ 预设与剧本：叠层剧本推子卡（方案 A，后倾剧本副卡 + 前卡双微调推子）。
  void _paintWorkshop(Canvas canvas, double t) {
    canvas.save();
    final fanAngle =
        (t == 0
            ? 0.0
            : _keys(t, [
                (0, 0),
                (0.32, -6.5),
                (0.58, -6.5),
                (0.86, 1.2),
                (1, 0),
              ])) *
        math.pi /
        180;
    final fanY = t == 0
        ? 0.0
        : _keys(t, [(0, 0), (0.32, -0.35), (0.58, -0.35), (1, 0)]);
    if (fanY != 0) canvas.translate(0, fanY);
    if (fanAngle != 0) _around(canvas, 6.2, 7.6, angle: fanAngle);
    final backCard = Path()
      ..moveTo(6.1, 7.5)
      ..quadraticBezierTo(5.9, 5.7, 7.5, 5.4)
      ..lineTo(17.1, 3.6)
      ..quadraticBezierTo(18.8, 3.3, 19.1, 5.0)
      ..lineTo(20.5, 13.7)
      ..quadraticBezierTo(20.7, 15.1, 19.3, 15.4)
      ..lineTo(18.1, 15.6);
    canvas.drawPath(backCard, _stroke(1.7));
    canvas.restore();

    final frontCard = Path()
      ..moveTo(4.6, 7.6)
      ..lineTo(16.2, 7.6)
      ..quadraticBezierTo(18.0, 7.6, 18.0, 9.4)
      ..lineTo(18.0, 19.0)
      ..quadraticBezierTo(18.0, 20.8, 16.2, 20.8)
      ..lineTo(4.6, 20.8)
      ..quadraticBezierTo(2.8, 20.8, 2.8, 19.0)
      ..lineTo(2.8, 9.4)
      ..quadraticBezierTo(2.8, 7.6, 4.6, 7.6)
      ..close();
    canvas.drawPath(frontCard, _stroke(1.7));

    final tracks = Path()
      ..moveTo(6.0, 12.1)
      ..lineTo(14.8, 12.1)
      ..moveTo(6.0, 16.3)
      ..lineTo(14.8, 16.3);
    canvas.drawPath(tracks, _stroke(1.45));

    final shiftTop = t == 0
        ? 0.0
        : _keys(t, [(0, 0), (0.34, -3.6), (0.64, -3.6), (0.88, 0.3), (1, 0)]);
    final shiftBot = t == 0
        ? 0.0
        : _keys(t, [
            (0, 0),
            (0.1, 0),
            (0.44, 3.6),
            (0.72, 3.6),
            (0.92, -0.3),
            (1, 0),
          ]);
    final knobPaint = _fill();
    canvas.drawCircle(Offset(12.2 + shiftTop, 12.1), 1.55, knobPaint);
    canvas.drawCircle(Offset(8.6 + shiftBot, 16.3), 1.55, knobPaint);
  }

  @override
  bool shouldRepaint(covariant TextNavIconPainter oldDelegate) =>
      page != oldDelegate.page ||
      playing != oldDelegate.playing ||
      color != oldDelegate.color ||
      progress != oldDelegate.progress;
}
