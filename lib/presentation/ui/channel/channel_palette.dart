import 'package:flutter/painting.dart';

import 'channel_contract.dart';
import 'channel_geometry.dart';

/// 每个画布通道主题的配色基调（浅色 / 深色）：
/// 用于设置卡片色块、着色器加载前平滑兜底底色与字符主题过渡融合。
class ChannelPalette {
  const ChannelPalette({
    required this.swatch,
    required this.bg,
    this.bg2,
    required this.ink,
    required this.accent,
    required this.code,
  });

  final Color swatch;
  final (Color, Color) bg;

  /// 第二底色，用于卡片占位渐变或背景过渡。
  final (Color, Color)? bg2;
  final (Color, Color) ink;
  final (Color, Color) accent;

  /// 装饰用的英文代号（像素字，不翻译）。
  final String code;

  Color bgOf(bool dark) => dark ? bg.$2 : bg.$1;
  Color inkOf(bool dark) => dark ? ink.$2 : ink.$1;
  Color accentOf(bool dark) => dark ? accent.$2 : accent.$1;

  static ChannelPalette of(ChannelTheme t) => switch (t) {
    // ── 14 景实时世界 ──
    ChannelTheme.level0 => const ChannelPalette(
      swatch: Color(0xFFE6C55C),
      bg: (Color(0xFF473A19), Color(0xFF28200D)),
      bg2: (Color(0xFF8C732C), Color(0xFF56471C)),
      ink: (Color(0xFFFDE68A), Color(0xFFFDE68A)),
      accent: (Color(0xFFE6C55C), Color(0xFFE6C55C)),
      code: 'LEVEL 0',
    ),
    ChannelTheme.fogbound => const ChannelPalette(
      swatch: Color(0xFFFBBF24),
      bg: (Color(0xFF1A2836), Color(0xFF0C151F)),
      bg2: (Color(0xFF394D5C), Color(0xFF22313F)),
      ink: (Color(0xFFFDE68A), Color(0xFFFDE68A)),
      accent: (Color(0xFFFBBF24), Color(0xFFFBBF24)),
      code: 'BEACON',
    ),
    ChannelTheme.conservatory => const ChannelPalette(
      swatch: Color(0xFFFB923C),
      bg: (Color(0xFF2A261F), Color(0xFF161410)),
      bg2: (Color(0xFF6B4C2C), Color(0xFF3E2D1A)),
      ink: (Color(0xFFFED7AA), Color(0xFFFED7AA)),
      accent: (Color(0xFFFB923C), Color(0xFFFB923C)),
      code: 'GLASS',
    ),
    ChannelTheme.analog0333 => const ChannelPalette(
      swatch: Color(0xFFE2E8F0),
      bg: (Color(0xFF182028), Color(0xFF0B0F14)),
      bg2: (Color(0xFF323E4C), Color(0xFF1B232C)),
      ink: (Color(0xFFE2E8F0), Color(0xFFE2E8F0)),
      accent: (Color(0xFFEF4444), Color(0xFFEF4444)),
      code: '03:33',
    ),
    ChannelTheme.eldritchgaze => const ChannelPalette(
      swatch: Color(0xFF34D399),
      bg: (Color(0xFF0D2224), Color(0xFF061113)),
      bg2: (Color(0xFF194943), Color(0xFF0F2D2A)),
      ink: (Color(0xFF6EE7B7), Color(0xFF6EE7B7)),
      accent: (Color(0xFF34D399), Color(0xFF34D399)),
      code: 'RLYEH',
    ),
    ChannelTheme.leviathanWall => const ChannelPalette(
      swatch: Color(0xFF22D3EE),
      bg: (Color(0xFF071B26), Color(0xFF030D14)),
      bg2: (Color(0xFF10374A), Color(0xFF08202E)),
      ink: (Color(0xFF67E8F9), Color(0xFF67E8F9)),
      accent: (Color(0xFF22D3EE), Color(0xFF22D3EE)),
      code: 'TITAN',
    ),
    ChannelTheme.searail => const ChannelPalette(
      swatch: Color(0xFFF9A8D4),
      bg: (Color(0xFF3A5F9E), Color(0xFF1E3664)),
      bg2: (Color(0xFFE7A2B6), Color(0xFF8C5A76)),
      ink: (Color(0xFFFDF2F8), Color(0xFFFDF2F8)),
      accent: (Color(0xFFF9A8D4), Color(0xFFF9A8D4)),
      code: 'SEARAIL',
    ),
    ChannelTheme.lanterndrift => const ChannelPalette(
      swatch: Color(0xFFFBBF24),
      bg: (Color(0xFF111C34), Color(0xFF091020)),
      bg2: (Color(0xFF3E2D24), Color(0xFF241A18)),
      ink: (Color(0xFFFDE68A), Color(0xFFFDE68A)),
      accent: (Color(0xFFFBBF24), Color(0xFFFBBF24)),
      code: 'LANTERN',
    ),
    ChannelTheme.moonmeadow => const ChannelPalette(
      swatch: Color(0xFFA5F3FC),
      bg: (Color(0xFF14213A), Color(0xFF0B1324)),
      bg2: (Color(0xFF2E4968), Color(0xFF1C3048)),
      ink: (Color(0xFFE0F2FE), Color(0xFFE0F2FE)),
      accent: (Color(0xFFA5F3FC), Color(0xFFA5F3FC)),
      code: 'MEADOW',
    ),
    ChannelTheme.nuclearWinter => const ChannelPalette(
      swatch: Color(0xFFF87171),
      bg: (Color(0xFF2B3138), Color(0xFF181C21)),
      bg2: (Color(0xFF4F5760), Color(0xFF30363D)),
      ink: (Color(0xFFE2E8F0), Color(0xFFE2E8F0)),
      accent: (Color(0xFFF87171), Color(0xFFF87171)),
      code: 'WINTER',
    ),
    ChannelTheme.subterraneanCistern => const ChannelPalette(
      swatch: Color(0xFF67E8F9),
      bg: (Color(0xFF1C272E), Color(0xFF0E151A)),
      bg2: (Color(0xFF394B54), Color(0xFF202D35)),
      ink: (Color(0xFFCFFAFE), Color(0xFFCFFAFE)),
      accent: (Color(0xFF67E8F9), Color(0xFF67E8F9)),
      code: 'CISTERN',
    ),
    ChannelTheme.brutalistDam => const ChannelPalette(
      swatch: Color(0xFF94A3B8),
      bg: (Color(0xFF2F3740), Color(0xFF1A2026)),
      bg2: (Color(0xFF5D6976), Color(0xFF39424B)),
      ink: (Color(0xFFE2E8F0), Color(0xFFE2E8F0)),
      accent: (Color(0xFF94A3B8), Color(0xFF94A3B8)),
      code: 'MEGADAM',
    ),
    ChannelTheme.oneillColony => const ChannelPalette(
      swatch: Color(0xFF60A5FA),
      bg: (Color(0xFF2E77D0), Color(0xFF194B8E)),
      bg2: (Color(0xFF9AC9F8), Color(0xFF4886C8)),
      ink: (Color(0xFFFFFFFF), Color(0xFFEFF6FF)),
      accent: (Color(0xFF60A5FA), Color(0xFF93C5FD)),
      code: 'ISLAND 3',
    ),
    ChannelTheme.sunkenMegacity => const ChannelPalette(
      swatch: Color(0xFF38BDF8),
      bg: (Color(0xFF125A8B), Color(0xFF0A3759)),
      bg2: (Color(0xFF289AD6), Color(0xFF166999)),
      ink: (Color(0xFFE0F2FE), Color(0xFFE0F2FE)),
      accent: (Color(0xFF38BDF8), Color(0xFF38BDF8)),
      code: 'SUNKEN',
    ),

    // ── 5 景字符艺术 ──
    ChannelTheme.pelagic => const ChannelPalette(
      swatch: Color(0xFF38BDF8),
      bg: (Color(0xFFF3F8FD), Color(0xFF06101C)),
      bg2: (Color(0xFFE5EFF8), Color(0xFF03070F)),
      ink: (Color(0xFF1A527A), Color(0xFF72D6F4)),
      accent: (Color(0xFF0E7490), Color(0xFF67E8F9)),
      code: 'PELAGIC',
    ),
    ChannelTheme.nimbus => const ChannelPalette(
      swatch: Color(0xFFF472B6),
      bg: (Color(0xFFF4EFF8), Color(0xFF0F132A)),
      bg2: (Color(0xFFFCEFE8), Color(0xFF2B1B3B)),
      ink: (Color(0xFF6B3F7A), Color(0xFFF5B8CC)),
      accent: (Color(0xFFD97757), Color(0xFFFDE68A)),
      code: 'NIMBUS',
    ),
    ChannelTheme.cumulus => const ChannelPalette(
      swatch: Color(0xFF2563EB),
      bg: (Color(0xFF2A6BE4), Color(0xFF123482)),
      bg2: (Color(0xFF8EC0FB), Color(0xFF2A62C8)),
      ink: (Color(0xFFFFFFFF), Color(0xFFEAF4FF)),
      accent: (Color(0xFF1D4ED8), Color(0xFF93C5FD)),
      code: 'CUMULUS',
    ),
    ChannelTheme.aurora => const ChannelPalette(
      swatch: Color(0xFF34D399),
      bg: (Color(0xFFDCECF9), Color(0xFF061322)),
      bg2: (Color(0xFFC7E0F6), Color(0xFF0C2036)),
      ink: (Color(0xFF0F5E6B), Color(0xFF7AFAD0)),
      accent: (Color(0xFF6D28D9), Color(0xFFB484FF)),
      code: 'AURORA',
    ),
    ChannelTheme.strata => const ChannelPalette(
      swatch: Color(0xFF2DD4BF),
      bg: (Color(0xFFF4F6F1), Color(0xFF040D11)),
      bg2: (Color(0xFFE7ECE2), Color(0xFF03070A)),
      ink: (Color(0xFF145C56), Color(0xFF5EEAD4)),
      accent: (Color(0xFFC2410C), Color(0xFFFEF08A)),
      code: 'STRATA',
    ),
  };

  /// 画布底色：按当前生效主题底色与生图页原底色平滑混合。
  static Color tint(
    ChannelEnv env,
    double y,
    Color base,
    bool dark,
    double level,
  ) {
    if (env.off) return base;
    final k = ChannelGeo.zoneOf(y);
    final p = of(env.themeOf(k));
    var c = p.bgOf(dark);
    if (p.bg2 case final b2?) {
      final f = ((y - ChannelGeo.zoneStart(k)) / ChannelGeo.zone).clamp(
        0.0,
        1.0,
      );
      c = lerpColor(c, dark ? b2.$2 : b2.$1, f);
    }
    return lerpColor(base, c, env.weight(k, y) * level.clamp(0.0, 1.0));
  }
}
