import 'package:flutter/material.dart';

import '../../../data/models/text_studio/text_pixel_icons_data.dart';
import '../kit/ui_colors.dart';

export '../../../data/models/text_studio/text_pixel_icons_data.dart'
    show
        kTextPixelIconAliases,
        kTextPixelIconCategoryKeys,
        kTextPixelIconGridSize,
        kTextPixelIcons,
        resolveTextPixelIconKey;

/// 解析叙事组件（主动世界 / 掷骰检定 / 玩家交互盒）的语义色或 `#RRGGBB` 自定义色，
/// 按深浅主题自动钳位明度以确保高可读性。
Color resolveNarrativeToneColor(
  UiColors c,
  String? rawTone, {
  bool urgent = false,
  bool paused = false,
}) {
  if (paused) return c.muted;
  final s = (rawTone ?? '').trim();
  switch (s.toLowerCase()) {
    case '':
    case 'accent':
      return urgent ? c.warn : c.accent;
    case 'warn':
      return c.warn;
    case 'danger':
      return c.error;
    case 'mystic':
      return c.evo;
    case 'emerald':
      return c.ok;
    case 'muted':
      return c.muted;
  }
  final parsed = _tryParseHexColor(s);
  if (parsed == null) return urgent ? c.warn : c.accent;
  final hsl = HSLColor.fromColor(parsed);
  final clampedL = c.dark
      ? hsl.lightness.clamp(0.48, 0.80)
      : hsl.lightness.clamp(0.28, 0.54);
  return hsl.withLightness(clampedL).toColor();
}

Color? _tryParseHexColor(String s) {
  if (!s.startsWith('#')) return null;
  var hex = s.substring(1);
  if (hex.length == 3) {
    hex = '${hex[0]}${hex[0]}${hex[1]}${hex[1]}${hex[2]}${hex[2]}';
  }
  if (hex.length != 6) return null;
  final val = int.tryParse(hex, radix: 16);
  if (val == null) return null;
  return Color(0xFF000000 | val);
}

/// 16×16 三阶微雾像素叙事图标（零位图、零抗锯齿发虚，支持任意动态染色）。
class TextPixelIcon extends StatelessWidget {
  const TextPixelIcon({
    super.key,
    required this.iconKey,
    required this.color,
    this.size = 16,
    this.fallback = 'dice',
    this.hardPixel = false,
  });

  final String? iconKey;
  final Color color;
  final double size;
  final String fallback;
  final bool hardPixel;

  @override
  Widget build(BuildContext context) {
    final resolvedKey = resolveTextPixelIconKey(iconKey, fallback: fallback);
    return SizedBox.square(
      dimension: size,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: TextPixelIconPainter(
            iconKey: resolvedKey,
            color: color,
            hardPixel: hardPixel,
          ),
        ),
      ),
    );
  }
}

class TextPixelIconPainter extends CustomPainter {
  const TextPixelIconPainter({
    required this.iconKey,
    required this.color,
    this.fallback = 'dice',
    this.hardPixel = false,
  });

  final String? iconKey;
  final Color color;
  final String fallback;
  final bool hardPixel;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final key = resolveTextPixelIconKey(iconKey, fallback: fallback);
    final grid = kTextPixelIcons[key];
    if (grid == null || grid.isEmpty) return;

    final cw = size.width / kTextPixelIconGridSize;
    final ch = size.height / kTextPixelIconGridSize;
    final baseAlpha = color.a;

    final pMist = Paint()
      ..color = color.withValues(alpha: baseAlpha * 0.24)
      ..isAntiAlias = false;
    final pMid = Paint()
      ..color = color.withValues(alpha: baseAlpha * (hardPixel ? 0.88 : 0.58))
      ..isAntiAlias = false;
    final pCore = Paint()
      ..color = color.withValues(alpha: baseAlpha)
      ..isAntiAlias = false;

    for (var y = 0; y < grid.length && y < kTextPixelIconGridSize; y++) {
      final row = grid[y];
      final top = (y * ch).roundToDouble();
      final bottom = ((y + 1) * ch).roundToDouble();
      if (bottom <= top) continue;

      for (var x = 0; x < row.length && x < kTextPixelIconGridSize; x++) {
        final code = row.codeUnitAt(x);
        if (code == 0x2E /* '.' */) continue;
        final Paint? paint;
        if (code == 0x33 /* '3' */) {
          paint = pCore;
        } else if (code == 0x32 /* '2' */) {
          paint = pMid;
        } else if (code == 0x31 /* '1' */ && !hardPixel) {
          paint = pMist;
        } else {
          paint = null;
        }
        if (paint == null) continue;
        final left = (x * cw).roundToDouble();
        final right = ((x + 1) * cw).roundToDouble();
        if (right <= left) continue;
        canvas.drawRect(Rect.fromLTRB(left, top, right, bottom), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant TextPixelIconPainter oldDelegate) =>
      oldDelegate.iconKey != iconKey ||
      oldDelegate.color != color ||
      oldDelegate.fallback != fallback ||
      oldDelegate.hardPixel != hardPixel;
}
