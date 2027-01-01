import 'dart:ui' as ui;
import 'package:flutter/material.dart';

import 'ui_colors.dart';

/// 构建与定稿原型一致的磨砂玻璃滤镜（`blur(sigma)` + 温和饱和度提升）。
///
/// T3 Code 性能铁律：当透明度/动效关闭时**绝不**挂载 `blur(0)` 的 `BackdropFilter`，
/// 调用方应直接省略 `BackdropFilter` 节点，避免 Skia 分配无意义的离屏合成层。
ui.ImageFilter buildTextStudioGlassFilter({
  double sigma = 20.0,
  double saturation = 1.48,
}) {
  final inv = 1.0 - saturation;
  final r = 0.2126 * inv;
  final g = 0.7152 * inv;
  final b = 0.0722 * inv;
  final satMatrix = <double>[
    r + saturation,
    g,
    b,
    0,
    0,
    r,
    g + saturation,
    b,
    0,
    0,
    r,
    g,
    b + saturation,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ];
  return ui.ImageFilter.compose(
    outer: ui.ColorFilter.matrix(satMatrix),
    inner: ui.ImageFilter.blur(
      sigmaX: sigma,
      sigmaY: sigma,
      tileMode: ui.TileMode.clamp,
    ),
  );
}

/// 统一深浅色磨砂玻璃底色、细边框、顶部高光与悬浮投影（对齐原型方案 C 实测参数）。
class TextStudioGlassStyle {
  const TextStudioGlassStyle._();

  static Color composerFill(UiColors c, {required bool frosted}) {
    if (c.dark) {
      return frosted
          ? const Color(0xB818181A) // rgba(24,24,26,0.72)
          : const Color(0xF218181A);
    }
    return frosted
        ? const Color(0xC2FFFFFF) // rgba(255,255,255,0.76)
        : const Color(0xFAFFFFFF);
  }

  static Color pillFill(UiColors c, {required bool frosted}) {
    if (c.dark) {
      return frosted
          ? const Color(0xC21C1C1F) // rgba(28,28,31,0.76)
          : const Color(0xF51C1C1F);
    }
    return frosted
        ? const Color(0xD6FFFFFF) // rgba(255,255,255,0.84)
        : const Color(0xFCFFFFFF);
  }

  static Color choiceFill(
    UiColors c, {
    required bool frosted,
    required bool hovered,
  }) {
    if (c.dark) {
      if (hovered) {
        return frosted ? const Color(0xE024252A) : const Color(0xF524252A);
      }
      return frosted ? const Color(0xC21A1B1E) : const Color(0xEB1A1B1E);
    }
    if (hovered) {
      return frosted ? const Color(0xF5FFFFFF) : const Color(0xFFFFFFFF);
    }
    return frosted ? const Color(0xD1FFFFFF) : const Color(0xF5FFFFFF);
  }

  static Color rim(UiColors c) => c.dark
      ? const Color(0x18FFFFFF) // rgba(255,255,255,0.095)
      : const Color(0x1A121216); // rgba(18,18,22,0.10)

  static Color topHighlight(UiColors c) => c.dark
      ? const Color(0x12FFFFFF) // rgba(255,255,255,0.07)
      : const Color(0xE6FFFFFF); // rgba(255,255,255,0.90)

  static Color segHoverFill(UiColors c) => c.dark
      ? const Color(0x0CFFFFFF) // rgba(255,255,255,0.045)
      : const Color(0x0C0F172A); // rgba(15,23,42,0.045)

  static Color segActiveFill(UiColors c) => c.dark
      ? const Color(0x1CFFFFFF) // rgba(255,255,255,0.11)
      : const Color(0xF2FFFFFF);

  static List<BoxShadow> composerShadows(UiColors c) => c.dark
      ? const [
          BoxShadow(
            color: Color(0x9E000000),
            blurRadius: 44,
            spreadRadius: -10,
            offset: Offset(0, 18),
          ),
          BoxShadow(
            color: Color(0x57000000),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ]
      : const [
          BoxShadow(
            color: Color(0x240F172A),
            blurRadius: 40,
            spreadRadius: -10,
            offset: Offset(0, 16),
          ),
          BoxShadow(
            color: Color(0x0F0F172A),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ];

  static List<BoxShadow> pillShadows(UiColors c) => c.dark
      ? const [
          BoxShadow(
            color: Color(0x42000000),
            blurRadius: 20,
            offset: Offset(0, 6),
          ),
        ]
      : const [
          BoxShadow(
            color: Color(0x1A0F172A),
            blurRadius: 18,
            offset: Offset(0, 5),
          ),
        ];
}
