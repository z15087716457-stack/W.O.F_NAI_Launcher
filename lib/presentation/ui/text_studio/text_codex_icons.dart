import 'package:flutter/material.dart';

import '../kit/ui_svg_icon.dart';

/// 设定集 3.1 专属原创线稿图标（方案 A · Studio 原生，与 `tool/branding/studio_icons/` 同源）。
///
/// 统一采用 `24×24` 光学网格、`1.7px` 外轮廓 + `1.35px` 次级内线 + 极克制微星点，
/// 通过 [UiSvgIcon.string] 渲染以在小尺寸（13–16px）及低分屏下保持 2× 抗锯齿锐度。
enum TextCodexIconKind {
  /// 角色与实体库：肖像卡 + 右下角实体星徽
  personas,

  /// 通用素材库：声画双格百宝箱（上景框 + 下声波）
  generalPool,

  /// 完整设定项目：经纬星穹球（通透经纬 + 右上角四芒星徽）
  worldProject,

  /// 轻量世界书：通透双页轻典（纯线稿展开书页 + 右页小书签）
  lightLorebook,

  /// 设定包文件夹：对齐 `gallery_folder.svg` 的 Studio 同款圆夹
  folder,
}

class TextCodexIcon extends StatelessWidget {
  const TextCodexIcon(
    this.kind, {
    super.key,
    this.size = 16,
    this.color,
  });

  const TextCodexIcon.personas({super.key, this.size = 16, this.color})
    : kind = TextCodexIconKind.personas;

  const TextCodexIcon.generalPool({super.key, this.size = 16, this.color})
    : kind = TextCodexIconKind.generalPool;

  const TextCodexIcon.worldProject({super.key, this.size = 16, this.color})
    : kind = TextCodexIconKind.worldProject;

  const TextCodexIcon.lightLorebook({super.key, this.size = 16, this.color})
    : kind = TextCodexIconKind.lightLorebook;

  const TextCodexIcon.folder({super.key, this.size = 16, this.color})
    : kind = TextCodexIconKind.folder;

  final TextCodexIconKind kind;
  final double size;
  final Color? color;

  static const String _personasSvg =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">'
      '<path d="M11.6 20H5.6A2.1 2.1 0 0 1 3.5 17.9V6.1A2.1 2.1 0 0 1 5.6 4H16.4A2.1 2.1 0 0 1 18.5 6.1V10.6"/>'
      '<circle cx="10.8" cy="9.6" r="2.4" stroke-width="1.35"/>'
      '<path d="M6.6 16.8C7.1 14.5 8.8 13.6 10.8 13.6C12.2 13.6 13.3 14.1 14.1 15" stroke-width="1.35"/>'
      '<path stroke="none" fill="#000" d="M17.8 12.8L18.8 15.6L21.6 16.6L18.8 17.6L17.8 20.4L16.8 17.6L14 16.6L16.8 15.6Z"/>'
      '</svg>';

  static const String _generalPoolSvg =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">'
      '<rect x="3.5" y="4.2" width="17" height="15.6" rx="2.4"/>'
      '<path d="M3.8 11.4H20.2" stroke-width="1.35"/>'
      '<circle cx="7.6" cy="7.8" r="1.05" fill="#000" stroke="none"/>'
      '<path d="M11.2 9.2L13.5 6.8L16.8 9.2" stroke-width="1.35"/>'
      '<path d="M8 14.6V16.6 M10.7 13.6V17.4 M13.4 14.4V16.8 M16.1 15V16.2" stroke-width="1.35"/>'
      '</svg>';

  static const String _worldProjectSvg =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">'
      '<path d="M19.8 11.8A8 8 0 1 1 12.2 4.2"/>'
      '<path d="M12 4.2C9.5 6.4 8.6 9.1 8.6 12C8.6 14.9 9.5 17.6 12 19.8C14.1 17.9 15.1 15.6 15.3 13.1" stroke-width="1.35"/>'
      '<path d="M4.4 12H15.2" stroke-width="1.35"/>'
      '<path stroke="none" fill="#000" d="M18.1 3.2L19 5.5L21.3 6.4L19 7.3L18.1 9.6L17.2 7.3L14.9 6.4L17.2 5.5Z"/>'
      '</svg>';

  static const String _lightLorebookSvg =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">'
      '<path d="M12 6.8C10.2 5.4 7.4 4.8 4.4 5.2A1 1 0 0 0 3.5 6.2V17.4A1 1 0 0 0 4.6 18.4C7.5 18 10.2 18.6 12 20C13.8 18.6 16.5 18 19.4 18.4A1 1 0 0 0 20.5 17.4V6.2A1 1 0 0 0 19.6 5.2C16.6 4.8 13.8 5.4 12 6.8Z"/>'
      '<path d="M12 6.8V19.6" stroke-width="1.35"/>'
      '<path d="M6.4 9.8H9.4 M6.4 13H9.1" stroke-width="1.35"/>'
      '<path d="M15.2 5.4V10.6L16.7 9.5L18.2 10.6V5.3" stroke-width="1.35"/>'
      '</svg>';

  static const String _folderSvg =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">'
      '<path d="M3.5 7.5A2 2 0 0 1 5.5 5.5H9.3L11.3 7.5H18.5A2 2 0 0 1 20.5 9.5V16.5A2 2 0 0 1 18.5 18.5H5.5A2 2 0 0 1 3.5 16.5Z"/>'
      '</svg>';

  String get _source => switch (kind) {
    TextCodexIconKind.personas => _personasSvg,
    TextCodexIconKind.generalPool => _generalPoolSvg,
    TextCodexIconKind.worldProject => _worldProjectSvg,
    TextCodexIconKind.lightLorebook => _lightLorebookSvg,
    TextCodexIconKind.folder => _folderSvg,
  };

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final base = color ?? theme.color ?? Colors.white;
    final effective = theme.opacity != null
        ? base.withValues(alpha: base.a * theme.opacity!)
        : base;
    return UiSvgIcon.string(
      _source,
      size: size,
      colorFilter: ColorFilter.mode(effective, BlendMode.srcIn),
      excludeFromSemantics: true,
    );
  }
}
