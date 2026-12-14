import 'package:flutter/material.dart';

/// 统计标题旁的微型线描。只在已有纪念记录并留有空间时出现。
enum StudioEngraving { gallery, pages, portal }

class StudioPrint extends StatelessWidget {
  const StudioPrint({
    super.key,
    required this.subject,
    required this.tier,
    required this.ink,
  });
  final StudioEngraving subject;
  final int tier;
  final Color ink;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: const Size(59, 32),
      painter: _Engraving(subject, tier, ink),
    ),
  );
}

class _Engraving extends CustomPainter {
  const _Engraving(this.subject, this.tier, this.ink);
  final StudioEngraving subject;
  final int tier;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.05
      ..color = ink;
    void line(double x, double y, double u, double v) =>
        canvas.drawLine(Offset(x, y), Offset(u, v), pen);
    void star(double x, double y, double r) {
      final p = Path()
        ..moveTo(x, y - r)
        ..quadraticBezierTo(x, y, x + r * .74, y)
        ..quadraticBezierTo(x, y, x, y + r)
        ..quadraticBezierTo(x, y, x - r * .74, y)
        ..quadraticBezierTo(x, y, x, y - r);
      canvas.drawPath(p, Paint()..color = ink);
    }

    switch (subject) {
      case StudioEngraving.gallery:
        for (var i = tier - 1; i >= 0; i--) {
          final shift = i * 4.0;
          canvas.drawPath(
            Path()
              ..moveTo(16 + shift, i == 0 ? 24 : 12 - shift * .5)
              ..lineTo(16 + shift, 10 - shift * .5)
              ..lineTo(39 + shift, 10 - shift * .5)
              ..lineTo(39 + shift, 24 - shift * .5)
              ..lineTo(i == 0 ? 16 : 35 + shift, 24 - shift * .5),
            pen..color = ink.withValues(alpha: 1 - i * .31),
          );
        }
        canvas.drawRect(
          const Rect.fromLTWH(17, 11, 21, 12),
          Paint()..color = ink.withValues(alpha: .08),
        );
        canvas.drawPath(
          Path()
            ..moveTo(17, 22)
            ..lineTo(23, 17)
            ..lineTo(28, 21)
            ..lineTo(33, 15)
            ..lineTo(39, 21),
          pen,
        );
        canvas.drawCircle(const Offset(26, 14.5), 1.4, Paint()..color = ink);
        star(11, 10, 4);
        star(48, 21, 2);
      case StudioEngraving.pages:
        for (var i = 0; i < tier; i++) {
          final x = 9 + (i % 2) * 2.0;
          final y = 26 - i * 4.0;
          canvas.drawPath(
            Path()
              ..moveTo(x + 18, y)
              ..lineTo(x, y)
              ..quadraticBezierTo(x - 4, y - 2, x, y - 4)
              ..lineTo(x + 18, y - 4),
            pen,
          );
          line(x + 16, y - 3, x + 16, y - 1);
        }
        canvas.drawPath(
          Path()
            ..moveTo(31, 23)
            ..quadraticBezierTo(34, 15, 46, 6)
            ..moveTo(33, 18)
            ..quadraticBezierTo(34, 6, 50, 3)
            ..quadraticBezierTo(47, 10, 43, 12)
            ..lineTo(40, 12)
            ..lineTo(42, 13)
            ..quadraticBezierTo(38, 17, 33, 17),
          pen,
        );
        star(21, 8, 4);
        star(14, 11, 1.8);
      case StudioEngraving.portal:
        for (final r in [9.0, 12.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(29 - r, 26)
              ..lineTo(29 - r, 15)
              ..cubicTo(
                29 - r,
                15 - r * 1.32,
                29 + r,
                15 - r * 1.32,
                29 + r,
                15,
              )
              ..lineTo(29 + r, 26),
            pen,
          );
        }
        line(20, 15, 27, 12);
        line(27, 12, 27, 24);
        line(27, 24, 20, 26);
        line(34, 26, 39, 29);
        star(33, 16, 3.5);
        star(47, 10, 3);
        star(11, 17, 2);
    }
    pen
      ..color = ink.withValues(alpha: .52)
      ..strokeWidth = .7;
    line(6, 27, 45, 27);
    line(47, 27, 52, 27);
    line(11, 29, 22, 29);
  }

  @override
  bool shouldRepaint(_Engraving old) =>
      subject != old.subject || tier != old.tier || ink != old.ink;
}
