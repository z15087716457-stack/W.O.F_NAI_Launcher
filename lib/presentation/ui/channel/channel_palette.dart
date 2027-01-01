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
    // ── 22 景实时世界 ──
    ChannelTheme.level0 => const ChannelPalette(
      swatch: Color(0xFFE6C55C),
      bg: (Color(0xFF473A19), Color(0xFF28200D)),
      bg2: (Color(0xFF8C732C), Color(0xFF56471C)),
      ink: (Color(0xFFFDE68A), Color(0xFFFDE68A)),
      accent: (Color(0xFFE6C55C), Color(0xFFE6C55C)),
      code: 'LEVEL 0',
    ),
    ChannelTheme.leviathanWall => const ChannelPalette(
      swatch: Color(0xFF7DA8BB),
      bg: (Color(0xFF46616D), Color(0xFF122635)),
      bg2: (Color(0xFFA5BEC3), Color(0xFF4D727F)),
      ink: (Color(0xFFFFF5E2), Color(0xFFFFF5E2)),
      accent: (Color(0xFFFFA470), Color(0xFFFFBE86)),
      code: 'TITAN',
    ),
    ChannelTheme.searail => const ChannelPalette(
      swatch: Color(0xFF28B9EC),
      bg: (Color(0xFF137FC6), Color(0xFF124A83)),
      bg2: (Color(0xFF7DE9EF), Color(0xFF219AB8)),
      ink: (Color(0xFFF7FFFF), Color(0xFFF7FFFF)),
      accent: (Color(0xFF087CB5), Color(0xFF80EDFA)),
      code: 'SEARAIL',
    ),
    ChannelTheme.lanterndrift => const ChannelPalette(
      swatch: Color(0xFFFFAE54),
      bg: (Color(0xFF142748), Color(0xFF091020)),
      bg2: (Color(0xFF476F9D), Color(0xFF2C4464)),
      ink: (Color(0xFFFDE68A), Color(0xFFFDE68A)),
      accent: (Color(0xFFFBBF24), Color(0xFFFBBF24)),
      code: 'LANTERN',
    ),
    ChannelTheme.nuclearWinter => const ChannelPalette(
      swatch: Color(0xFFFFAA76),
      bg: (Color(0xFF99ACB9), Color(0xFF344857)),
      bg2: (Color(0xFFD6DBDF), Color(0xFF788F9D)),
      ink: (Color(0xFF263949), Color(0xFFF3F5F6)),
      accent: (Color(0xFF9A4620), Color(0xFFFFB377)),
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
      swatch: Color(0xFF4EC8ED),
      bg: (Color(0xFF197FC6), Color(0xFF193F58)),
      bg2: (Color(0xFFBFE8FC), Color(0xFF467487)),
      ink: (Color(0xFFFFFFFF), Color(0xFFEFFAFF)),
      accent: (Color(0xFF075988), Color(0xFF75DFFF)),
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
    ChannelTheme.tidalAtrium => const ChannelPalette(
      swatch: Color(0xFF38BDF8),
      bg: (Color(0xFF9DD7E6), Color(0xFF3D7190)),
      bg2: (Color(0xFF0D5284), Color(0xFF082452)),
      ink: (Color(0xFFE0F2FE), Color(0xFFE0F2FE)),
      accent: (Color(0xFF38BDF8), Color(0xFF38BDF8)),
      code: 'TIDAL',
    ),
    ChannelTheme.hangingCity => const ChannelPalette(
      swatch: Color(0xFFE24436),
      bg: (Color(0xFF272038), Color(0xFF151327)),
      bg2: (Color(0xFFECAA8D), Color(0xFF8A3D47)),
      ink: (Color(0xFFFFF3DF), Color(0xFFFFF3DF)),
      accent: (Color(0xFFFA7551), Color(0xFFFF956C)),
      code: 'CITADEL',
    ),

    ChannelTheme.districtZero => const ChannelPalette(
      swatch: Color(0xFFD1B484),
      bg: (Color(0xFF12191C), Color(0xFF090F11)),
      bg2: (Color(0xFF475454), Color(0xFF374040)),
      ink: (Color(0xFFF4F2E8), Color(0xFFF4F2E8)),
      accent: (Color(0xFFE9C48B), Color(0xFFE9C48B)),
      code: 'DISTRICT 0',
    ),

    ChannelTheme.whiteFoundry => const ChannelPalette(
      swatch: Color(0xFF80D0EE),
      bg: (Color(0xFFC6E3F3), Color(0xFF749BB8)),
      bg2: (Color(0xFF24597F), Color(0xFF123453)),
      ink: (Color(0xFFFFFFFF), Color(0xFFF2FBFF)),
      accent: (Color(0xFF2784BA), Color(0xFF9ADAEF)),
      code: 'FOUNDRY',
    ),

    ChannelTheme.tideBells => const ChannelPalette(
      swatch: Color(0xFF4EBCD4),
      bg: (Color(0xFFB0DFEF), Color(0xFF82ABCF)),
      bg2: (Color(0xFF116E89), Color(0xFF10435E)),
      ink: (Color(0xFFFFFFFF), Color(0xFFF0FAFF)),
      accent: (Color(0xFF08758C), Color(0xFF96EDFB)),
      code: 'TIDEBELLS',
    ),

    ChannelTheme.sleepingHarbor => const ChannelPalette(
      swatch: Color(0xFF7999AF),
      bg: (Color(0xFF475F73), Color(0xFF1E3145)),
      bg2: (Color(0xFF17283B), Color(0xFF0A1624)),
      ink: (Color(0xFFF3F7FC), Color(0xFFEDF4FC)),
      accent: (Color(0xFFA3CFED), Color(0xFFABCAE1)),
      code: 'DORMANT',
    ),

    ChannelTheme.eighthAfternoon => const ChannelPalette(
      swatch: Color(0xFF9BAC62),
      bg: (Color(0xFFDDD7B4), Color(0xFF979676)),
      bg2: (Color(0xFF53642D), Color(0xFF2A391A)),
      ink: (Color(0xFFFFFDF3), Color(0xFFFFFDF3)),
      accent: (Color(0xFF44592B), Color(0xFFF5E2AA)),
      code: 'DAY EIGHT',
    ),

    ChannelTheme.afterTheEbb => const ChannelPalette(
      swatch: Color(0xFFE4AE69),
      bg: (Color(0xFF206694), Color(0xFF143D5D)),
      bg2: (Color(0xFFFFCE84), Color(0xFFA46536)),
      ink: (Color(0xFFFFF2DA), Color(0xFFFFF2DA)),
      accent: (Color(0xFF872718), Color(0xFFFFCF80)),
      code: 'AURELIA',
    ),

    ChannelTheme.ringSea => const ChannelPalette(
      swatch: Color(0xFF57BDCC),
      bg: (Color(0xFF5586C1), Color(0xFF294D80)),
      bg2: (Color(0xFFA2D5DD), Color(0xFF226875)),
      ink: (Color(0xFFF4FCFF), Color(0xFFF4FCFF)),
      accent: (Color(0xFF12596B), Color(0xFF92E7EE)),
      code: 'RING SEA',
    ),

    ChannelTheme.northCoast => const ChannelPalette(
      swatch: Color(0xFF67978D),
      bg: (Color(0xFF8FB5C3), Color(0xFF344D60)),
      bg2: (Color(0xFFD3C9B5), Color(0xFF314F4B)),
      ink: (Color(0xFFF5FBFC), Color(0xFFF5FBFC)),
      accent: (Color(0xFF184F56), Color(0xFFA0E3D1)),
      code: 'NORTH COAST',
    ),

    ChannelTheme.deepBlue => const ChannelPalette(
      swatch: Color(0xFF306E9F),
      bg: (Color(0xFF256896), Color(0xFF102946)),
      bg2: (Color(0xFF213D58), Color(0xFF081F38)),
      ink: (Color(0xFFF5FCFF), Color(0xFFF5FCFF)),
      accent: (Color(0xFFFFDDA5), Color(0xFFF4B871)),
      code: 'DEEP BLUE',
    ),

    ChannelTheme.glassAge => const ChannelPalette(
      swatch: Color(0xFF6294B3),
      bg: (Color(0xFF4D7B9B), Color(0xFF204968)),
      bg2: (Color(0xFF334D57), Color(0xFF111C21)),
      ink: (Color(0xFFF2FBFF), Color(0xFFF2FBFF)),
      accent: (Color(0xFFFFE2B9), Color(0xFFEDC895)),
      code: 'GLASS AGE',
    ),

    ChannelTheme.seaWall => const ChannelPalette(
      swatch: Color(0xFF547689),
      bg: (Color(0xFF36576C), Color(0xFF1E3748)),
      bg2: (Color(0xFF625D55), Color(0xFF132332)),
      ink: (Color(0xFFF6F8FA), Color(0xFFF6F8FA)),
      accent: (Color(0xFFF6C68A), Color(0xFFF0B577)),
      code: 'BELOW SEA LEVEL',
    ),

    ChannelTheme.warmBed => const ChannelPalette(
      swatch: Color(0xFFCD4C4A),
      bg: (Color(0xFF241728), Color(0xFF0E0C1A)),
      bg2: (Color(0xFF923A41), Color(0xFF331326)),
      ink: (Color(0xFFFFF3E8), Color(0xFFFFF3E8)),
      accent: (Color(0xFFFFB289), Color(0xFFFF9672)),
      code: 'WARM BED',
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
