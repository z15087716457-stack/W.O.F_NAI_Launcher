import 'package:flutter/material.dart';

import '../kit/ui_colors.dart';
import '../kit/ui_svg_icon.dart';
import '../kit/ui_text.dart';

/// 组件维护（原组件工匠）专属雾面沙金强调色，深浅主题统一克制融洽的工业维护视觉。
Color maintenanceAccentColor(UiColors c) =>
    c.dark ? const Color(0xFFB49D68) : const Color(0xFF8A723B);

/// 组件维护标题文字色（低饱和暖沙灰，与界面中性白字处于同一视觉权重）。
Color maintenanceTextColor(UiColors c) =>
    c.dark ? const Color(0xFFC9C0A8) : const Color(0xFF6E5B30);

/// 「组件维护」线稿扳手矢量图标（沿用 `SceneForgeIcon` 类名保持内部引用与单测兼容）。
class SceneForgeIcon extends StatelessWidget {
  const SceneForgeIcon({
    super.key,
    this.size = 14,
    this.color,
  });

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return UiSvgIcon.asset(
      'assets/icons/scene-forge-icon.svg',
      size: size,
      colorFilter: ColorFilter.mode(
        color ?? maintenanceAccentColor(c),
        BlendMode.srcIn,
      ),
      excludeFromSemantics: true,
    );
  }
}

/// 45° 黄黑斜纹警戒条带（抗锯齿自绘，供方案 B 胶囊袖口与侧栏维护横幅顶缘共用）。
class MaintenanceHazardStripe extends StatelessWidget {
  const MaintenanceHazardStripe({
    super.key,
    this.width,
    this.height,
    this.stripeWidth = 3.5,
    this.yellowColor = const Color(0xFF9A8552),
    this.darkColor = const Color(0xFF171718),
    this.opacity = 1.0,
  });

  final double? width;
  final double? height;
  final double stripeWidth;
  final Color yellowColor;
  final Color darkColor;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final child = CustomPaint(
      size: Size(width ?? double.infinity, height ?? double.infinity),
      painter: _HazardStripePainter(
        stripeWidth: stripeWidth,
        yellowColor: yellowColor,
        darkColor: darkColor,
      ),
    );
    return SizedBox(
      width: width,
      height: height,
      child: opacity < 0.999 ? Opacity(opacity: opacity, child: child) : child,
    );
  }
}

class _HazardStripePainter extends CustomPainter {
  const _HazardStripePainter({
    required this.stripeWidth,
    required this.yellowColor,
    required this.darkColor,
  });

  final double stripeWidth;
  final Color yellowColor;
  final Color darkColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRect(rect);

    final bgPaint = Paint()..color = darkColor;
    canvas.drawRect(rect, bgPaint);

    final stripePaint = Paint()
      ..color = yellowColor
      ..isAntiAlias = true
      ..style = PaintingStyle.fill;

    // 45° 向右上斜切（视觉等同 CSS repeating-linear-gradient(-45deg, ...)）
    final step = stripeWidth * 2.0;
    final diag = stripeWidth * 1.41421356;
    final period = step * 1.41421356;
    final span = size.width + size.height + period * 2;
    for (var x = -size.height - period; x < span; x += period) {
      final path = Path()
        ..moveTo(x, size.height)
        ..lineTo(x + diag, size.height)
        ..lineTo(x + diag + size.height, 0)
        ..lineTo(x + size.height, 0)
        ..close();
      canvas.drawPath(path, stripePaint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HazardStripePainter oldDelegate) =>
      oldDelegate.stripeWidth != stripeWidth ||
      oldDelegate.yellowColor != yellowColor ||
      oldDelegate.darkColor != darkColor;
}

/// 方案 B · 双端警戒条袖口胶囊按钮（左右 6px 黄黑 45° 警戒条纹收口 + 纯净深黑文字核心）。
class MaintenanceHazardButton extends StatefulWidget {
  const MaintenanceHazardButton({
    super.key,
    required this.label,
    required this.onTap,
    this.active = false,
    this.height = 24,
  });

  final String label;
  final VoidCallback onTap;
  final bool active;
  final double height;

  @override
  State<MaintenanceHazardButton> createState() =>
      _MaintenanceHazardButtonState();
}

class _MaintenanceHazardButtonState extends State<MaintenanceHazardButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final yellow = widget.active
        ? const Color(0xFFC4A75C)
        : (_hover ? const Color(0xFFB69B56) : const Color(0xFF9A8552));
    const stripeDark = Color(0xFF171718);
    final coreBg = widget.active
        ? const Color(0xFF211F18)
        : (_hover ? const Color(0xFF1E1D18) : const Color(0xFF191918));
    final iconColor = widget.active
        ? const Color(0xFFD6BC74)
        : (_hover ? const Color(0xFFCBB16D) : const Color(0xFFB49D68));
    final textColor = widget.active
        ? const Color(0xFFE2D5AE)
        : (_hover ? const Color(0xFFD8CCA9) : const Color(0xFFC9C0A8));
    final borderColor = widget.active
        ? const Color(0xFFC4A75C).withValues(alpha: .62)
        : (_hover
              ? const Color(0xFFC4A75C).withValues(alpha: .48)
              : (c.dark
                    ? const Color(0xFF9A8552).withValues(alpha: .27)
                    : const Color(0xFF8A723B).withValues(alpha: .42)));
    final cuffDivider = widget.active
        ? const Color(0xFFC4A75C).withValues(alpha: .38)
        : (_hover
              ? const Color(0xFFC4A75C).withValues(alpha: .30)
              : const Color(0xFF9A8552).withValues(alpha: .20));
    final cuffOpacity = widget.active ? 0.86 : (_hover ? 0.78 : 0.62);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: widget.height,
          decoration: BoxDecoration(
            color: coreBg,
            borderRadius: BorderRadius.circular(6),
            boxShadow: widget.active
                ? [
                    BoxShadow(
                      color: const Color(0xFFC4A75C).withValues(alpha: .10),
                      blurRadius: 8,
                    ),
                  ]
                : null,
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: borderColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MaintenanceHazardStripe(
                width: 6,
                height: widget.height,
                stripeWidth: 3.4,
                yellowColor: yellow,
                darkColor: stripeDark,
                opacity: cuffOpacity,
              ),
              Container(width: 1, color: cuffDivider),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6.5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    SceneForgeIcon(size: 12.5, color: iconColor),
                    Text(
                      widget.label,
                      style: UiText.sans(
                        11,
                        weight: FontWeight.w600,
                        color: textColor,
                      ),
                    ),
                  ],
                ),
              ),
              Container(width: 1, color: cuffDivider),
              MaintenanceHazardStripe(
                width: 6,
                height: widget.height,
                stripeWidth: 3.4,
                yellowColor: yellow,
                darkColor: stripeDark,
                opacity: cuffOpacity,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _colorToCssHex(Color color) {
  final r = (color.r * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  final g = (color.g * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  final b = (color.b * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  return '#$r$g$b';
}

/// 将 Studio 当前深/浅色 `UiColors` 映射为供 `svg` 语义色替换及 `scene` 沙盒注入的标准 CSS 变量表。
Map<String, String> buildStudioThemeCssVars(UiColors c) => {
  '--bg': _colorToCssHex(c.bg),
  '--panel': _colorToCssHex(c.panel),
  '--card': _colorToCssHex(c.card),
  '--raised': _colorToCssHex(c.raised),
  '--control': _colorToCssHex(c.control),
  '--hover': _colorToCssHex(c.hover),
  '--border': _colorToCssHex(c.border),
  '--strong': _colorToCssHex(c.strong),
  '--ink': _colorToCssHex(c.ink),
  '--muted': _colorToCssHex(c.muted),
  '--faint': _colorToCssHex(c.faint),
  '--accent': _colorToCssHex(c.accent),
  '--ok': _colorToCssHex(c.ok),
  '--warn': _colorToCssHex(c.warn),
  '--err': _colorToCssHex(c.error),
  '--evo': _colorToCssHex(c.evo),
};
