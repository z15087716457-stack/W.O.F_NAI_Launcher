import 'package:flutter/material.dart';

import '../../../data/models/game_project.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_text.dart';

/// All left-rail navigation destinations for the `wof-game/2` Node Workshop.
enum NodeWorkshopPage {
  // 制作 (Build)
  create('create', '创作台', UiGlyphs.clapperboard),
  graph('graph', '节点画布', UiGlyphs.branch),
  stage('stage', '舞台与声场', UiGlyphs.layers),
  state('state', '状态与存档', UiGlyphs.disk),
  subgraphs('subgraphs', '子图与节点库', UiGlyphs.stack),

  // 项目资产 (6 Preset Key Rows)
  assetChars('assetChars', '角色与立绘', UiGlyphs.user),
  assetScenes('assetScenes', '场景与地图', UiGlyphs.landscape),
  assetScripts('assetScripts', '剧情与台本', UiGlyphs.file),
  assetTables('assetTables', '数据与道具', UiGlyphs.grid),
  assetMedia('assetMedia', '音频与 CG', UiGlyphs.image),
  assetWorld('assetWorld', '世界书与词条', UiGlyphs.book),

  // 制作管理 (Manage)
  art('art', '美术托单', UiGlyphs.palette),
  worldline('worldline', '分支世界线', UiGlyphs.evo),
  overview('overview', '项目概览', UiGlyphs.cover),

  // Footer Utilities
  diagnostics('diagnostics', '检查与诊断', UiGlyphs.check),
  collab('collab', '协作与防剧透', UiGlyphs.wrench),

  // Fullscreen play preview
  play('play', '全屏试玩', UiGlyphs.play);

  const NodeWorkshopPage(this.id, this.label, this.glyph);
  final String id;
  final String label;
  final String glyph;
}

/// Option-B Visual System:
/// - Outer Studio shell (rail, header, buttons, tabs, inputs, node focus ring)
///   stays strictly unified in Geist Champagne Gold (`shellGold`).
/// - Per-project cover accent tint (`projectTint`) is scoped exclusively to
///   creative/stage surfaces (blurred stage ambience, scene number & speaker
///   nameplate, active filmstrip ring, SLG fort/selected tile, TRPG dice glow).
abstract final class NodeWorkshopPalette {
  static Color shellGold(UiColors c) => c.goldInk;

  static Color shellGoldBg(UiColors c) =>
      c.goldInk.withValues(alpha: c.dark ? 0.14 : 0.12);

  static Color shellGoldBorder(UiColors c) =>
      c.goldInk.withValues(alpha: c.dark ? 0.42 : 0.36);

  static Color projectTint(GameProject p, UiColors c) {
    final raw = Color(p.nodeEngine?.effectiveTintHex ?? 0xFFD9B98C);
    if (c.dark) return raw;
    return Color.lerp(raw, const Color(0xFF1A1410), 0.36)!;
  }

  static Color portColor(NodePortType type, UiColors c) => switch (type) {
    NodePortType.exec => c.goldInk,
    NodePortType.state => c.dark ? const Color(0xFF6B9FE8) : const Color(0xFF2563EB),
    NodePortType.value => c.dark ? const Color(0xFF4CC38A) : const Color(0xFF1F8A5B),
    NodePortType.ai => c.dark ? const Color(0xFFB49AFF) : const Color(0xFF6E56CF),
  };

  static Color groupColor(String group, UiColors c) => switch (group) {
    'event' => c.goldInk,
    'data' => c.dark ? const Color(0xFF6B9FE8) : const Color(0xFF2563EB),
    'render' => c.dark ? const Color(0xFF4CC38A) : const Color(0xFF1F8A5B),
    _ => c.dark ? const Color(0xFFB49AFF) : const Color(0xFF6E56CF),
  };

  /// Resolves bundled `assets/...`, `art:<digest>`, or bare digest strings to an [ImageProvider].
  static ImageProvider? resolveImage(
    String raw,
    ImageProvider Function(String) artwork,
  ) {
    final clean = raw.trim();
    if (clean.isEmpty) return null;
    if (clean.startsWith('assets/')) return AssetImage(clean);
    if (clean.startsWith('art:')) {
      final digest = clean.substring(4).trim();
      return digest.isEmpty ? null : artwork(digest);
    }
    return artwork(clean);
  }
}

/// Transparent PNG alpha checkerboard backdrop (used on character sprite cards).
class NodeCheckerboard extends StatelessWidget {
  const NodeCheckerboard({super.key, required this.child, this.tileSize = 10});

  final Widget child;
  final double tileSize;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return CustomPaint(
      painter: _CheckerPainter(
        tileSize: tileSize,
        a: c.dark ? const Color(0xFF19191C) : const Color(0xFFF3F3F5),
        b: c.dark ? const Color(0xFF222227) : const Color(0xFFE5E5EA),
      ),
      child: child,
    );
  }
}

class _CheckerPainter extends CustomPainter {
  const _CheckerPainter({
    required this.tileSize,
    required this.a,
    required this.b,
  });

  final double tileSize;
  final Color a;
  final Color b;

  @override
  void paint(Canvas canvas, Size size) {
    final pa = Paint()..color = a;
    final pb = Paint()..color = b;
    canvas.drawRect(Offset.zero & size, pa);
    for (double y = 0; y < size.height; y += tileSize) {
      final row = (y / tileSize).floor();
      for (double x = 0; x < size.width; x += tileSize) {
        final col = (x / tileSize).floor();
        if ((row + col).isOdd) {
          canvas.drawRect(Rect.fromLTWH(x, y, tileSize, tileSize), pb);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CheckerPainter oldDelegate) =>
      oldDelegate.a != a || oldDelegate.b != b || oldDelegate.tileSize != tileSize;
}

class NodeTagPill extends StatelessWidget {
  const NodeTagPill({
    super.key,
    required this.label,
    this.color,
    this.mono = false,
  });

  final String label;
  final Color? color;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final fg = color ?? c.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: c.dark ? 0.14 : 0.10),
        border: Border.all(color: fg.withValues(alpha: c.dark ? 0.34 : 0.28)),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: mono
            ? UiText.mono(10.5, color: fg, weight: FontWeight.w500)
            : UiText.sans(11, color: fg, weight: FontWeight.w500),
      ),
    );
  }
}

class NodeSectionCard extends StatelessWidget {
  const NodeSectionCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderColor,
    this.backgroundColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor ?? c.card,
        border: Border.all(color: borderColor ?? c.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }
}

class NodePageHeader extends StatelessWidget {
  const NodePageHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.trailing = const [],
  });

  final String title;
  final String subtitle;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Wrap(
        spacing: 12,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(
                title,
                style: UiText.sans(18, color: c.ink, weight: FontWeight.w600),
              ),
              Text(subtitle, style: UiText.sans(12.5, color: c.muted)),
            ],
          ),
          if (trailing.isNotEmpty)
            Wrap(spacing: 8, runSpacing: 8, children: trailing),
        ],
      ),
    );
  }
}
