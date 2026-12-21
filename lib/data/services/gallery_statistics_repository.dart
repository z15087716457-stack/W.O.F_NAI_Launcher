import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/database/datasources/gallery_data_source.dart';
import '../../core/utils/app_logger.dart';
import '../models/gallery/gallery_dashboard_snapshot.dart';
import 'anlas_statistics_service.dart';
import 'statistics_cache_service.dart';

class GalleryStatisticsRepository {
  static const _calendarDailyAllKey = 'statistics_calendar_daily_all';
  static const _calendarDailyNaiKey = 'statistics_calendar_daily_nai';

  GalleryStatisticsRepository({
    required this.readDataSource,
    required this.cache,
    required this.preferences,
    required this.readAnlas,
    this.lookupNonArtistTags,
  });

  final Future<GalleryDataSource> Function() readDataSource;
  final StatisticsCacheService cache;
  final SharedPreferences preferences;
  final Future<List<DailyAnlasStat>> Function() readAnlas;
  final Future<Set<String>> Function(Iterable<String> catalogKeys)?
      lookupNonArtistTags;
  Future<void> _selectionWrite = Future<void>.value();
  Future<void> _calendarWrite = Future<void>.value();

  String? get savedRange => preferences.getString('statistics_range');
  bool get savedNaiOnly => preferences.getBool('statistics_nai_only') ?? false;
  Future<String> readSignature() async =>
      (await readDataSource()).getStatisticsSignature();

  static String _calendarKey(bool naiOnly) =>
      naiOnly ? _calendarDailyNaiKey : _calendarDailyAllKey;

  /// Pure high-water merge: every day keeps `max(stored, current)`.
  static Map<int, int> mergeDailyHighWater(
    Map<int, int> stored,
    Map<int, int> current,
  ) {
    final merged = <int, int>{};
    for (final entry in stored.entries) {
      if (entry.key > 0 && entry.value > 0) {
        merged[entry.key] = entry.value;
      }
    }
    for (final entry in current.entries) {
      if (entry.key <= 0 || entry.value <= 0) continue;
      final existing = merged[entry.key] ?? 0;
      if (entry.value > existing) {
        merged[entry.key] = entry.value;
      }
    }
    return Map<int, int>.unmodifiable(merged);
  }

  Map<int, int> readCalendarDailyCounts({required bool naiOnly}) =>
      _readCalendarMap(_calendarKey(naiOnly));

  Future<Map<int, int>> mergeCalendarDailyCounts(
    Map<int, int> current, {
    required bool naiOnly,
  }) {
    final next = _calendarWrite.then((_) async {
      final key = _calendarKey(naiOnly);
      final stored = _readCalendarMap(key);
      final merged = mergeDailyHighWater(stored, current);
      if (_hasGrowth(stored, merged)) {
        await _writeCalendarMap(key, merged);
      }
      if (naiOnly) {
        final storedAll = _readCalendarMap(_calendarDailyAllKey);
        final mergedAll = mergeDailyHighWater(storedAll, merged);
        if (_hasGrowth(storedAll, mergedAll)) {
          await _writeCalendarMap(_calendarDailyAllKey, mergedAll);
        }
      }
      return merged;
    });
    _calendarWrite = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Map<int, int> _readCalendarMap(String key) {
    final raw = preferences.getString(key);
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final result = <int, int>{};
      for (final entry in decoded.entries) {
        final day = int.tryParse(entry.key.toString());
        final value = entry.value is num ? (entry.value as num).toInt() : null;
        if (day != null && day > 0 && value != null && value > 0) {
          result[day] = math.max(result[day] ?? 0, value);
        }
      }
      return Map<int, int>.unmodifiable(result);
    } catch (e, stack) {
      AppLogger.e(
        'Failed to read calendar high-water counts ($key)',
        e,
        stack,
        'Statistics',
      );
      return const {};
    }
  }

  static bool _hasGrowth(Map<int, int> before, Map<int, int> after) {
    if (after.length != before.length) return true;
    for (final entry in after.entries) {
      if ((before[entry.key] ?? 0) < entry.value) return true;
    }
    return false;
  }

  Future<void> _writeCalendarMap(String key, Map<int, int> counts) async {
    try {
      final encoded = jsonEncode({
        for (final entry in counts.entries) entry.key.toString(): entry.value,
      });
      await preferences.setString(key, encoded);
    } catch (e, stack) {
      AppLogger.e(
        'Failed to save calendar high-water counts ($key)',
        e,
        stack,
        'Statistics',
      );
    }
  }

  Future<void> saveSelection(String range, bool naiOnly) {
    final next = _selectionWrite.then((_) async {
      final rangeSaved = await preferences.setString('statistics_range', range);
      final naiSaved = await preferences.setBool(
        'statistics_nai_only',
        naiOnly,
      );
      if (!rangeSaved || !naiSaved) {
        throw StateError('Unable to save statistics selection');
      }
    });
    _selectionWrite = next.catchError((Object _) {});
    return next;
  }

  StatisticsDashboardCache? cached(String key) => cache.getDashboardCache(key);
  Future<void> clearCache(String key) => cache.clearDashboardCache(key);
  Future<void> saveCache(String key, StatisticsDashboardCache value) =>
      cache.saveDashboardCache(key, value);
  Future<int> countImages() async => (await readDataSource()).countImages();

  Future<GalleryDashboardSnapshot> load({
    DateTime? start,
    DateTime? end,
    required bool naiOnly,
  }) async => (await readDataSource()).getDashboardStatistics(
    dateStart: start,
    dateEnd: end,
    naiOnly: naiOnly,
  );

  Future<Map<DateTime, int>> loadAnlas() async => {
    for (final stat in await readAnlas())
      DateTime(stat.date.year, stat.date.month, stat.date.day): stat.cost,
  };

  Future<GalleryArtistStatistics> loadArtists({
    DateTime? start,
    DateTime? end,
    required bool naiOnly,
    required bool Function() isCancelled,
  }) async {
    final counts = <String, int>{};
    var imagesWithArtist = 0;
    var cursor = 0;
    final checkedCatalogKeys = <String>{};
    final nonArtistCatalogKeys = <String>{};
    var catalogLookupDisabled = lookupNonArtistTags == null;
    final source = await readDataSource();
    while (!isCancelled()) {
      final rows = await source.getStatisticsArtistPrompts(
        dateStart: start,
        dateEnd: end,
        naiOnly: naiOnly,
        afterId: cursor,
      );
      if (isCancelled() || rows.isEmpty) break;
      cursor = (rows.last['id'] as num).toInt();
      final prompts = rows.map((row) => row['prompt'] as String).toList();
      final extracted = await compute(extractStatisticsArtistPrompts, prompts);
      if (isCancelled()) break;
      if (!catalogLookupDisabled) {
        final unchecked = <String>{};
        for (final artists in extracted) {
          for (final name in artists) {
            final key = statisticsArtistCatalogKey(name);
            if (!checkedCatalogKeys.contains(key)) unchecked.add(key);
          }
        }
        if (unchecked.isNotEmpty) {
          try {
            final rejected = await lookupNonArtistTags!(unchecked);
            if (isCancelled()) break;
            checkedCatalogKeys.addAll(unchecked);
            for (final key in rejected) {
              nonArtistCatalogKeys.add(statisticsArtistCatalogKey(key));
            }
          } catch (e, stack) {
            catalogLookupDisabled = true;
            AppLogger.w(
              'Artist tag catalog lookup unavailable, falling back to regex filter: $e',
              'Statistics',
            );
            AppLogger.d('$stack', 'Statistics');
          }
        }
      }
      for (final artists in extracted) {
        var matched = false;
        for (final name in artists) {
          if (nonArtistCatalogKeys.contains(statisticsArtistCatalogKey(name))) {
            continue;
          }
          matched = true;
          counts[name] = (counts[name] ?? 0) + 1;
        }
        if (matched) imagesWithArtist++;
      }
      await Future<void>.delayed(Duration.zero);
    }
    final sorted = counts.entries.toList()
      ..sort((a, b) {
        final order = b.value.compareTo(a.value);
        return order == 0 ? a.key.compareTo(b.key) : order;
      });
    return GalleryArtistStatistics(
      counts: Map.unmodifiable(Map.fromEntries(sorted.take(10))),
      imagesWithArtist: imagesWithArtist,
    );
  }
}

const _ignoredArtistTokens = <String>{
  'artist',
  'artist name',
  'artist request',
  'unknown',
  'unknown artist',
  'anonymous',
  'anonymous artist',
  'none',
  'various',
};

final _artistPattern = RegExp(
  r'(?:^|[,{}\[\]|:\s])(?:artist:\s*)+([^,{}\[\]|:\r\n]+)',
  caseSensitive: false,
);

final _numericWeightPattern = RegExp(r'^(?:[+-]?\d+\.\d+|[+-]\d+)$');

/// Canonical underscore key used to check extracted artist names against the
/// local tag catalog.
String statisticsArtistCatalogKey(String name) => name
    .trim()
    .toLowerCase()
    .replaceAll(r'\(', '(')
    .replaceAll(r'\)', ')')
    .replaceAll(RegExp(r'\s+'), '_');

List<Set<String>> extractStatisticsArtistPrompts(List<String> prompts) {
  return [
    for (final prompt in prompts)
      _artistPattern
          .allMatches(prompt)
          .map(
            (match) => match
                .group(1)!
                .trim()
                .toLowerCase()
                .replaceAll(r'\(', '(')
                .replaceAll(r'\)', ')')
                .replaceAll('_', ' ')
                .replaceAll(RegExp(r'\s+'), ' '),
          )
          .where(
            (name) =>
                name.isNotEmpty &&
                !_ignoredArtistTokens.contains(name) &&
                !_numericWeightPattern.hasMatch(name),
          )
          .toSet(),
  ];
}

GalleryArtistStatistics countStatisticsArtists(
  List<String> prompts, {
  Set<String> nonArtistCatalogKeys = const {},
}) {
  final normalizedNonArtists = nonArtistCatalogKeys.isEmpty
      ? const <String>{}
      : nonArtistCatalogKeys.map(statisticsArtistCatalogKey).toSet();
  final counts = <String, int>{};
  var imagesWithArtist = 0;
  for (final artists in extractStatisticsArtistPrompts(prompts)) {
    var matched = false;
    for (final name in artists) {
      if (normalizedNonArtists.contains(statisticsArtistCatalogKey(name))) {
        continue;
      }
      matched = true;
      counts[name] = (counts[name] ?? 0) + 1;
    }
    if (matched) imagesWithArtist++;
  }
  return GalleryArtistStatistics(
    counts: counts,
    imagesWithArtist: imagesWithArtist,
  );
}
