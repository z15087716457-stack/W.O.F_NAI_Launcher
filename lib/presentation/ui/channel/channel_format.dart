import 'package:flutter/widgets.dart';

import '../../../core/utils/localization_extension.dart';
import 'channel_contract.dart';

abstract final class ChannelFormat {
  static String name(BuildContext context, ChannelTheme t) {
    final l = context.l10n;
    return switch (t) {
      ChannelTheme.level0 => l.channel_themeLevel0,
      ChannelTheme.leviathanWall => l.channel_themeLeviathanWall,
      ChannelTheme.searail => l.channel_themeSearail,
      ChannelTheme.lanterndrift => l.channel_themeLanterndrift,
      ChannelTheme.nuclearWinter => l.channel_themeNuclearWinter,
      ChannelTheme.subterraneanCistern => l.channel_themeSubterraneanCistern,
      ChannelTheme.brutalistDam => l.channel_themeBrutalistDam,
      ChannelTheme.oneillColony => l.channel_themeOneillColony,
      ChannelTheme.tidalAtrium => l.channel_themeTidalAtrium,
      ChannelTheme.hangingCity => l.channel_themeHangingCity,
      ChannelTheme.districtZero => l.channel_themeDistrictZero,
      ChannelTheme.whiteFoundry => l.channel_themeWhiteFoundry,
      ChannelTheme.tideBells => l.channel_themeTideBells,
      ChannelTheme.sleepingHarbor => l.channel_themeSleepingHarbor,
      ChannelTheme.eighthAfternoon => l.channel_themeEighthAfternoon,
      ChannelTheme.afterTheEbb => l.channel_themeAfterTheEbb,
      ChannelTheme.ringSea => l.channel_themeRingSea,
      ChannelTheme.northCoast => l.channel_themeNorthCoast,
      ChannelTheme.deepBlue => l.channel_themeDeepBlue,
      ChannelTheme.glassAge => l.channel_themeGlassAge,
      ChannelTheme.seaWall => l.channel_themeSeaWall,
      ChannelTheme.warmBed => l.channel_themeWarmBed,
      ChannelTheme.pelagic => l.channel_themePelagic,
      ChannelTheme.nimbus => l.channel_themeNimbus,
      ChannelTheme.cumulus => l.channel_themeCumulus,
      ChannelTheme.aurora => l.channel_themeAurora,
      ChannelTheme.strata => l.channel_themeStrata,
    };
  }

  static Map<ChannelTheme, String> names(BuildContext context) => {
    for (final t in ChannelTheme.values) t: name(context, t),
  };

  /// “固定一个”时卡片下面的一句介绍。
  static String description(BuildContext context, ChannelTheme t) {
    final l = context.l10n;
    return switch (t) {
      ChannelTheme.level0 => l.channel_descLevel0,
      ChannelTheme.leviathanWall => l.channel_descLeviathanWall,
      ChannelTheme.searail => l.channel_descSearail,
      ChannelTheme.lanterndrift => l.channel_descLanterndrift,
      ChannelTheme.nuclearWinter => l.channel_descNuclearWinter,
      ChannelTheme.subterraneanCistern => l.channel_descSubterraneanCistern,
      ChannelTheme.brutalistDam => l.channel_descBrutalistDam,
      ChannelTheme.oneillColony => l.channel_descOneillColony,
      ChannelTheme.tidalAtrium => l.channel_descTidalAtrium,
      ChannelTheme.hangingCity => l.channel_descHangingCity,
      ChannelTheme.districtZero => l.channel_descDistrictZero,
      ChannelTheme.whiteFoundry => l.channel_descWhiteFoundry,
      ChannelTheme.tideBells => l.channel_descTideBells,
      ChannelTheme.sleepingHarbor => l.channel_descSleepingHarbor,
      ChannelTheme.eighthAfternoon => l.channel_descEighthAfternoon,
      ChannelTheme.afterTheEbb => l.channel_descAfterTheEbb,
      ChannelTheme.ringSea => l.channel_descRingSea,
      ChannelTheme.northCoast => l.channel_descNorthCoast,
      ChannelTheme.deepBlue => l.channel_descDeepBlue,
      ChannelTheme.glassAge => l.channel_descGlassAge,
      ChannelTheme.seaWall => l.channel_descSeaWall,
      ChannelTheme.warmBed => l.channel_descWarmBed,
      ChannelTheme.pelagic => l.channel_descPelagic,
      ChannelTheme.nimbus => l.channel_descNimbus,
      ChannelTheme.cumulus => l.channel_descCumulus,
      ChannelTheme.aurora => l.channel_descAurora,
      ChannelTheme.strata => l.channel_descStrata,
    };
  }

  /// 专属双视角文案。
  static String? altViewLabel(
    BuildContext context,
    ChannelTheme t, {
    required bool altView,
  }) {
    final l = context.l10n;
    return switch (t) {
      ChannelTheme.level0 =>
        altView ? l.channel_viewBottomlessAtrium : l.channel_viewLevelZero,
      ChannelTheme.brutalistDam =>
        altView ? l.channel_viewBelowDam : l.channel_viewAboveDam,
      ChannelTheme.nuclearWinter =>
        altView ? l.channel_viewLastWarmth : l.channel_viewSnowline,
      ChannelTheme.lanterndrift =>
        altView ? l.channel_viewRainGallery : l.channel_viewCityLights,
      ChannelTheme.oneillColony =>
        altView ? l.channel_viewZenith : l.channel_viewOverlook,
      ChannelTheme.glassAge =>
        altView ? l.channel_viewBedroom : l.channel_viewLivingRoom,
      ChannelTheme.seaWall =>
        altView ? l.channel_viewOldTownRoof : l.channel_viewSeaWall,
      ChannelTheme.warmBed =>
        altView ? l.channel_viewUnderCrown : l.channel_viewWarmBed,
      ChannelTheme.afterTheEbb =>
        altView ? l.channel_viewFirstClass : l.channel_viewVanishedSea,
      ChannelTheme.eighthAfternoon =>
        altView ? l.channel_viewEndlessSummer : l.channel_viewNobodyHome,
      ChannelTheme.sleepingHarbor =>
        altView ? l.channel_viewSilentDistrict : l.channel_viewClosedWaters,
      ChannelTheme.tideBells =>
        altView ? l.channel_viewFlowerQuay : l.channel_viewSkyGate,
      ChannelTheme.whiteFoundry =>
        altView ? l.channel_viewUnmanned : l.channel_viewOpenSea,
      _ => null,
    };
  }

  static String level(BuildContext context, ChannelLevel v) {
    final l = context.l10n;
    return switch (v) {
      ChannelLevel.soft => l.channel_levelSoft,
      ChannelLevel.standard => l.channel_levelStandard,
      ChannelLevel.strong => l.channel_levelStrong,
    };
  }

  static String mode(BuildContext context, ChannelMode v) {
    final l = context.l10n;
    return switch (v) {
      ChannelMode.off => l.channel_modeOff,
      ChannelMode.fixed => l.channel_modeFixed,
      ChannelMode.random => l.channel_modeRandom,
    };
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  static String clock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

  static DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

  // Calendar comparison does not need two new local DateTimes. Constructing
  // those queries the Windows time-zone rules for every mark on every frame.
  static bool sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// 换日分隔线上的日期：“今天 · 10月14日 周二”“昨天 · …”“10月12日 周日”。
  static String day(BuildContext context, DateTime t, DateTime now) {
    final l = context.l10n;
    final weekday = switch (t.weekday) {
      DateTime.monday => l.channel_weekday1,
      DateTime.tuesday => l.channel_weekday2,
      DateTime.wednesday => l.channel_weekday3,
      DateTime.thursday => l.channel_weekday4,
      DateTime.friday => l.channel_weekday5,
      DateTime.saturday => l.channel_weekday6,
      _ => l.channel_weekday7,
    };
    final date = l.channel_monthDayWeek(t.month, t.day, weekday);
    final diff = _day(now).difference(_day(t)).inDays;
    return switch (diff) {
      0 => l.channel_dayToday(date),
      1 => l.channel_dayYesterday(date),
      _ => date,
    };
  }

  /// 每批左上角：“23:10 · 1 张”，最新一批加“· 最新”，生成中写“生成中 · 4 张”。
  static String? batch(
    BuildContext context,
    ChannelBatch b, {
    required bool newest,
  }) {
    final l = context.l10n;
    if (b.pending) return l.channel_batchPending(b.count);
    final t = b.time;
    if (t == null) return null;
    return newest
        ? l.channel_batchNewest(clock(t), b.count)
        : l.channel_batch(clock(t), b.count);
  }
}
