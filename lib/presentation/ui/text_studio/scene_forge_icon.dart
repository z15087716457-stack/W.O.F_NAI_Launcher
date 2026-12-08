import 'package:flutter/widgets.dart';

import '../kit/ui_colors.dart';
import '../kit/ui_svg_icon.dart';

/// 定制手绘「组件工匠（Scene Forge）」矢量徽标（裁剪画幅 + 像素粒子 + 棱镜四芒星）。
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
      colorFilter: ColorFilter.mode(color ?? c.evo, BlendMode.srcIn),
      excludeFromSemantics: true,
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
