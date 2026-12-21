import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/services/gallery/gallery_filter_service.dart';
import '../../data/services/opus_battery_history.dart';
import '../../data/providers/auth_provider.dart';
import '../providers/subscription_provider.dart';
import '../providers/tips_provider.dart';
import '../providers/statistics/statistics_provider.dart';
import '../router/app_router.dart';
import '../router/gallery_navigation_request.dart';
import '../ui/statistics/statistics_contract.dart';
import '../ui/kit/ui_battery.dart';
import '../ui/statistics/statistics_page.dart';
import 'opus_battery_mapping.dart';

final statisticsNavigationProvider = Provider<StatisticsNavigation>(
  (ref) => const StatisticsNavigation(),
);

class StatisticsNavigation {
  const StatisticsNavigation();

  void generate(BuildContext context) => context.go(AppRoutes.home);
  void gallery(BuildContext context, FilterCriteria criteria) => context.go(
    AppRoutes.localGallery,
    extra: GalleryNavigationRequest(criteria: criteria),
  );
  void addFolder(BuildContext context) => context.go(
    AppRoutes.localGallery,
    extra: GalleryNavigationRequest(addFolder: true),
  );
}

class StatisticsWiring extends ConsumerStatefulWidget {
  const StatisticsWiring({super.key});

  @override
  ConsumerState<StatisticsWiring> createState() => _StatisticsWiringState();
}

class _StatisticsWiringState extends ConsumerState<StatisticsWiring> {
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(statisticsProvider);
    final controller = ref.read(statisticsProvider.notifier);
    final navigation = ref.read(statisticsNavigationProvider);
    final view = statisticsViewData(state);
    final account = ref.watch(authNotifierProvider.select((a) => a.accountId));
    final battery = statisticsBattery(
      current: uiBatteryOf(
        ref.watch(subscriptionNotifierProvider.select((s) => s.subscription)),
      ),
      samples:
          ref.watch(opusBatteryHistoryProvider).valueOrNull?[account] ??
          const [],
      dailyV5: statisticsDailyV5(view.snapshot),
      now: DateTime.now(),
    );
    return StatisticsPage(
      generated: ref.read(tipJournalProvider).images,
      data: battery == null ? view : view.withBattery(battery),
      actions: StatsActions(
        onRangeChanged: (range) => unawaited(controller.selectRange(range)),
        onNaiOnlyChanged: (value) => unawaited(controller.selectNaiOnly(value)),
        onRefresh: () => unawaited(controller.refresh()),
        onOpenGallery: (filter) => navigation.gallery(
          context,
          statisticsGalleryFilter(
            filter,
            range: state.range,
            naiOnly: state.naiOnly,
            today: state.today,
          ),
        ),
        onGoGenerate: () => navigation.generate(context),
        onAddGalleryFolder: () => navigation.addFolder(context),
      ),
    );
  }
}

List<StatsCount<T>> _counts<T>(Map<T, int> values) {
  final sorted = values.entries.toList()
    ..sort((a, b) {
      final order = b.value.compareTo(a.value);
      return order == 0 ? a.key.toString().compareTo(b.key.toString()) : order;
    });
  return List.unmodifiable(
    sorted.map((entry) => StatsCount(entry.key, entry.value)),
  );
}

DateTime _date(int value) =>
    DateTime(value ~/ 10000, (value ~/ 100) % 100, value % 100);

/// 当前 Opus 账号的电池走势：本机采样 + 采样之前按图库 V5 张数倒推的估算段。
StatsBattery? statisticsBattery({
  required UiBattery? current,
  required List<OpusBatterySample> samples,
  required Map<DateTime, int> dailyV5,
  required DateTime now,
}) {
  if (current == null) return null;
  final from = now.subtract(const Duration(days: 30));
  final kept = [
    for (final s in samples)
      if (!s.at.isBefore(from.subtract(const Duration(days: 1))) &&
          !s.at.isAfter(now))
        s,
  ];
  StatsBatteryPoint point(OpusBatterySample s) =>
      StatsBatteryPoint(s.at, s.regular, s.reserve, exhausted: s.exhausted);
  final estimated = statisticsBatteryEstimate(
    anchorAt: kept.isEmpty ? now : kept.first.at,
    anchorRegular: kept.isEmpty ? current.regular : kept.first.regular,
    anchorReserve: kept.isEmpty ? current.reserve : kept.first.reserve,
    perDay: current.perDay,
    dailyV5: dailyV5,
    from: from,
  );
  StatsBatteryWindow window(int days) {
    final start = now.subtract(Duration(days: days));
    final inWindow = [
      for (final s in kept)
        if (!s.at.isBefore(start)) s,
    ];
    final points = [
      for (final p in estimated)
        if (!p.at.isBefore(start)) p,
      ...inWindow.map(point),
    ];
    StatsBatteryPoint? low;
    for (final p in points) {
      if (low == null || p.regular < low.regular) low = p;
    }
    var empty = 0.0;
    for (var i = 1; i < kept.length; i++) {
      final a = kept[i - 1], b = kept[i];
      if (!a.exhausted || b.at.isBefore(start)) continue;
      final begin = a.at.isBefore(start) ? start : a.at;
      empty += b.at.difference(begin).inSeconds / 3600;
    }
    return StatsBatteryWindow(
      used: inWindow.length < 2
          ? null
          : opusBatteryUsage(kept, start, now).used,
      lowest: low?.regular,
      lowestAt: low?.at,
      emptyHours: empty,
    );
  }

  return StatsBattery(
    current: current,
    now: now,
    samples: List.unmodifiable(kept.map(point)),
    estimated: estimated,
    windows: {7: window(7), 30: window(30)},
  );
}

/// 从 [anchorAt] 往回按天倒推常规余量：前一刻 = 后一刻 + 当段 V5 张数 / 17.3 − 回充。
/// 只是估算（不知道每张的尺寸和步数，也不知道一天里出图的具体时刻），没有回充速度时不画。
List<StatsBatteryPoint> statisticsBatteryEstimate({
  required DateTime anchorAt,
  required double anchorRegular,
  required double anchorReserve,
  required double perDay,
  required Map<DateTime, int> dailyV5,
  required DateTime from,
}) {
  if (perDay <= 0 || !anchorAt.isAfter(from.add(const Duration(hours: 6)))) {
    return const [];
  }
  final out = <StatsBatteryPoint>[
    StatsBatteryPoint(anchorAt, anchorRegular, anchorReserve),
  ];
  var t = anchorAt;
  var r = math.min(anchorRegular, 100.0);
  while (t.isAfter(from)) {
    var dayStart = DateTime(t.year, t.month, t.day);
    if (dayStart == t) dayStart = DateTime(t.year, t.month, t.day - 1);
    final begin = dayStart.isBefore(from) ? from : dayStart;
    final hours = t.difference(begin).inSeconds / 3600;
    final images = (dailyV5[dayStart] ?? 0) * math.min(1.0, hours / 24);
    r = (r + images / UiBattery.imagesPerPercent - perDay * hours / 24).clamp(
      0.0,
      100.0,
    );
    t = begin;
    out.add(StatsBatteryPoint(t, r, anchorReserve));
  }
  return List.unmodifiable(out.reversed);
}

/// 图库每天的 V5 张数（模型 id 以 `nai-diffusion-5` 开头）。
Map<DateTime, int> statisticsDailyV5(StatsSnapshot? snapshot) {
  final out = <DateTime, int>{};
  for (final day in snapshot?.dailyModels ?? const <StatsModelDay>[]) {
    if (!day.model.startsWith('nai-diffusion-5')) continue;
    out[day.day] = (out[day.day] ?? 0) + day.count;
  }
  return out;
}

StatsViewData statisticsViewData(StatisticsState state) {
  final data = state.dashboard;
  final artists = state.artists;
  return StatsViewData(
    range: state.range,
    naiOnly: state.naiOnly,
    today: state.today,
    sync: state.sync,
    updatedAt: state.updatedAt,
    countingImages: state.countingImages,
    errorMessage: state.error,
    snapshot: data == null
        ? null
        : StatsSnapshot(
            libraryTotal: data.libraryTotal,
            images: data.totalImages,
            favorites: data.favoriteCount,
            bytes: data.totalSizeBytes,
            withMetadata: data.imagesWithMetadata,
            weekHour: List.unmodifiable(
              List.generate(168, (index) => data.weekHourCounts[index] ?? 0),
            ),
            models: _counts(data.modelCounts),
            resolutions: List.unmodifiable(
              data.resolutionCounts.entries.map((entry) {
                final dimensions = entry.key.split('x');
                return StatsResolution(
                  int.parse(dimensions[0]),
                  int.parse(dimensions[1]),
                  entry.value,
                );
              }).toList()..sort((a, b) => b.count.compareTo(a.count)),
            ),
            samplers: _counts(data.samplerCounts),
            steps: _counts(data.stepCounts),
            cfg: _counts(data.cfgCounts),
            noiseSchedules: _counts(data.noiseScheduleCounts),
            sizeBuckets: List.unmodifiable([
              for (final label in [
                '< 1 MB',
                '1-2 MB',
                '2-5 MB',
                '5-10 MB',
                '> 10 MB',
              ])
                StatsSizeBucket(
                  data.sizeCounts[label] ?? 0,
                  data.sizeBytesCounts[label] ?? 0,
                ),
            ]),
            dailyImages: Map.unmodifiable(
              data.dailyCounts.map((key, value) => MapEntry(_date(key), value)),
            ),
            calendarImages: state.calendarDailyCounts == null
                ? null
                : Map.unmodifiable(
                    state.calendarDailyCounts!.map(
                      (key, value) => MapEntry(_date(key), value),
                    ),
                  ),
            dailyModels: List.unmodifiable([
              for (final day in data.dailyModelCounts.entries)
                for (final model in day.value.entries)
                  StatsModelDay(_date(day.key), model.key, model.value),
            ]),
            monthlyBytes: Map.unmodifiable(
              data.monthlyBytes.map(
                (key, value) => MapEntry(_date(key), value),
              ),
            ),
            dailyAnlas: Map.unmodifiable(state.dailyAnlas),
            artists: artists == null
                ? null
                : StatsArtists(
                    top: _counts(
                      artists.counts,
                    ).take(10).toList(growable: false),
                    imagesWithArtist: artists.imagesWithArtist,
                  ),
          ),
  );
}

FilterCriteria statisticsGalleryFilter(
  StatsGalleryFilter filter, {
  required StatsRange range,
  required bool naiOnly,
  required DateTime today,
}) {
  final dates = statisticsDates(range, today);
  final base = FilterCriteria(
    naiOnly: naiOnly,
    dateStart: dates.start,
    dateEnd: dates.end,
    indexedDate: true,
    dateEndExclusive: true,
  );
  return switch (filter) {
    StatsDateFilter(:final start, :final end) => base.copyWith(
      dateStart: start,
      dateEnd: end,
    ),
    StatsModelFilter(:final model) => base.copyWith(filterModels: [model]),
    StatsResolutionFilter(:final width, :final height) => base.copyWith(
      filterResolutions: ['${width}x$height'],
    ),
    StatsOrientationFilter(:final orientation) => base.copyWith(
      filterOrientation: orientation.name,
    ),
    StatsSamplerFilter(:final sampler) => base.copyWith(
      filterSamplers: [sampler],
    ),
    StatsStepsFilter(:final steps) => base.copyWith(
      filterMinSteps: steps,
      filterMaxSteps: steps,
    ),
    StatsCfgFilter(:final cfg) => base.copyWith(
      filterMinCfg: cfg,
      filterMaxCfg: cfg,
    ),
    StatsArtistFilter(:final name) => base.copyWith(
      searchQuery: 'artist:$name',
    ),
    StatsNoMetadataFilter() => base.copyWith(
      metadataStatuses: ['none'],
      hasMetadata: false,
    ),
    StatsMinFileSizeFilter(:final bytes) => base.copyWith(minFileSize: bytes),
  };
}
