import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/autocomplete/completion_models.dart'
    show TagCategory;
import 'package:nai_launcher/core/autocomplete/tag_catalog_repository.dart';
import 'package:nai_launcher/core/autocomplete/unified_tag_repository.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/data/services/gallery_statistics_repository.dart';
import 'package:nai_launcher/data/services/statistics_cache_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Source extends Mock implements GalleryDataSource {}

class _Cache extends Mock implements StatisticsCacheService {}

class _PagedArtistDb extends Fake implements Database {
  _PagedArtistDb(this.pages);
  final Map<int, List<Map<String, Object?>>> pages;

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    final afterId = (arguments![0] as num).toInt();
    return pages[afterId] ?? const [];
  }
}

class _PagedArtistSource extends Fake implements GalleryDataSource {
  _PagedArtistSource(Map<int, List<Map<String, Object?>>> pages)
    : _db = _PagedArtistDb(pages);
  final _PagedArtistDb _db;

  @override
  Future<T> execute<T>(
    String operationName,
    Future<T> Function(Database db) operation, {
    Duration? timeout,
    int? maxRetries,
  }) => operation(_db);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({'local_gallery_nai_only': true});
  });

  test(
    'artist counts are per image and normalize case, underscores and weights',
    () {
      final result = countStatisticsArtists([
        '1.5::artist:Example_Name::, {{artist:example name}}, artist:SECOND',
        'artist:EXAMPLE_NAME, artist:second',
        'notartist:wrong, artist:   , landscape',
        'artist:name_(artist)',
        'landscape',
      ]);
      expect(result.counts, {
        'example name': 2,
        'second': 2,
        'name (artist)': 1,
      });
      expect(result.imagesWithArtist, 3);
    },
  );

  test(
    'collapses repeated artist: prefixes and drops artist keyword and numeric weights',
    () {
      final result = countStatisticsArtists([
        'artist:artist:yuizaki_kazuya, 1.5::artist:artist:ciloranko::',
        'artist: artist: freng, artist:artist, artist:artist_name',
        'artist: 1.5::ignored::, artist:-1, artist:none, artist:unknown',
        'artist:119, artist:hoji_(hooooooooji1029)',
        'artist:artist:',
      ]);
      expect(result.counts, {
        'yuizaki kazuya': 1,
        'ciloranko': 1,
        'freng': 1,
        '119': 1,
        'hoji (hooooooooji1029)': 1,
      });
      expect(result.imagesWithArtist, 3);
    },
  );

  test(
    'loadArtists filters known non-artist tags while keeping unknown artists and caching lookups',
    () async {
      final preferences = await SharedPreferences.getInstance();
      final source = _PagedArtistSource({
        0: [
          {'id': 1, 'prompt': 'artist:1girl, artist:blue_eyes'},
          {
            'id': 2,
            'prompt':
                r'artist:artist:ciloranko, artist:ozaki_imari, artist:hoji_\(hooooooooji1029\)',
          },
        ],
        2: [
          {'id': 3, 'prompt': 'artist:ciloranko, artist:1girl, artist:sketch'},
        ],
      });

      final queriedBatches = <Set<String>>[];
      final repository = GalleryStatisticsRepository(
        readDataSource: () async => source,
        cache: _Cache(),
        preferences: preferences,
        readAnlas: () async => [],
        lookupNonArtistTags: (keys) async {
          final batch = keys.toSet();
          queriedBatches.add(batch);
          const nonArtists = {'1girl', 'blue_eyes', 'sketch'};
          return batch.intersection(nonArtists);
        },
      );

      final result = await repository.loadArtists(
        naiOnly: false,
        isCancelled: () => false,
      );
      expect(result.counts, {
        'ciloranko': 2,
        'hoji (hooooooooji1029)': 1,
        'ozaki imari': 1,
      });
      // Image 1 had only non-artist tags (1girl, blue_eyes) so it is excluded.
      expect(result.imagesWithArtist, 2);
      // Page 2 only queries newly seen key `sketch` (ciloranko and 1girl cached).
      expect(queriedBatches.length, 2);
      expect(queriedBatches[0], {
        '1girl',
        'blue_eyes',
        'ciloranko',
        'ozaki_imari',
        'hoji_(hooooooooji1029)',
      });
      expect(queriedBatches[1], {'sketch'});
    },
  );

  test(
    'loadArtists falls back cleanly if tag catalog lookup throws',
    () async {
      final preferences = await SharedPreferences.getInstance();
      final source = _PagedArtistSource({
        0: [
          {'id': 1, 'prompt': 'artist:artist:ciloranko, artist:artist'},
        ],
      });

      var lookupCalls = 0;
      final repository = GalleryStatisticsRepository(
        readDataSource: () async => source,
        cache: _Cache(),
        preferences: preferences,
        readAnlas: () async => [],
        lookupNonArtistTags: (_) async {
          lookupCalls++;
          throw StateError('catalog unavailable');
        },
      );

      final result = await repository.loadArtists(
        naiOnly: false,
        isCancelled: () => false,
      );
      expect(lookupCalls, 1);
      expect(result.counts, {'ciloranko': 1});
      expect(result.imagesWithArtist, 1);
    },
  );

  test(
    'loadArtists rejects bundled non-artist tags while preserving known and niche artists',
    () async {
      final dbFile = File('assets/databases/tag_catalog.db').absolute;
      if (!dbFile.existsSync()) return;
      final dbPath = dbFile.path;
      sqfliteFfiInit();
      final preferences = await SharedPreferences.getInstance();
      final catalog = TagCatalogRepository(path: () async => dbPath);
      addTearDown(catalog.dispose);
      final unified = UnifiedTagRepository(
        catalog: catalog,
        runtime: () => throw StateError('runtime db unused'),
        unionDatabase: ({required bool includeWiki}) =>
            databaseFactoryFfi.openDatabase(
              dbPath,
              options: OpenDatabaseOptions(
                readOnly: true,
                singleInstance: false,
              ),
            ),
      );
      final source = _PagedArtistSource({
        0: [
          {'id': 1, 'prompt': 'artist:artist, artist:1girl, artist:sketch'},
          {
            'id': 2,
            'prompt':
                'artist:artist:yuizaki_kazuya, artist:ozaki_imari, artist:ciloranko, artist:119, artist:artist_collaboration',
          },
        ],
      });

      final repository = GalleryStatisticsRepository(
        readDataSource: () async => source,
        cache: _Cache(),
        preferences: preferences,
        readAnlas: () async => [],
        lookupNonArtistTags: (catalogKeys) async {
          final resolved = await unified.resolveExact(catalogKeys);
          return {
            for (final entry in resolved.entries)
              if (entry.value.category != TagCategory.artist) entry.key,
          };
        },
      );

      final result = await repository.loadArtists(
        naiOnly: false,
        isCancelled: () => false,
      );
      expect(result.counts, {
        '119': 1,
        'ciloranko': 1,
        'ozaki imari': 1,
        'yuizaki kazuya': 1,
      });
      expect(result.imagesWithArtist, 1);
    },
  );

  test(
    'statistics preferences default independently and serialize latest choices',
    () async {
      final preferences = await SharedPreferences.getInstance();
      final source = _Source();
      when(
        () => source.getStatisticsSignature(),
      ).thenAnswer((_) async => 'test:10');
      final repository = GalleryStatisticsRepository(
        readDataSource: () async => source,
        cache: _Cache(),
        preferences: preferences,
        readAnlas: () async => [],
      );
      expect(repository.savedRange, isNull);
      expect(repository.savedNaiOnly, isFalse);
      final oldSignature = await repository.readSignature();
      when(
        () => source.getStatisticsSignature(),
      ).thenAnswer((_) async => 'test:11');
      expect(await repository.readSignature(), isNot(oldSignature));
      await Future.wait([
        repository.saveSelection('days7', true),
        repository.saveSelection('days30', false),
      ]);
      expect(repository.savedRange, 'days30');
      expect(repository.savedNaiOnly, isFalse);
      expect(preferences.getBool('local_gallery_nai_only'), isTrue);
    },
  );

  test(
    'calendar daily counts are monotonic high-water marks separated by naiOnly',
    () async {
      final preferences = await SharedPreferences.getInstance();
      final repository = GalleryStatisticsRepository(
        readDataSource: () async => _Source(),
        cache: _Cache(),
        preferences: preferences,
        readAnlas: () async => [],
      );

      // Initial gallery scan seeds high-water mark.
      final first = await repository.mergeCalendarDailyCounts({
        20261001: 10,
        20261002: 5,
      }, naiOnly: false);
      expect(first, {20261001: 10, 20261002: 5});

      // Deleting images (lower or missing day) never reduces calendar counts,
      // while growth on another day is recorded.
      final afterDelete = await repository.mergeCalendarDailyCounts({
        20261001: 3,
        20261003: 7,
      }, naiOnly: false);
      expect(afterDelete, {20261001: 10, 20261002: 5, 20261003: 7});

      // NAI-only track stays independent and raises `all` floor if higher.
      final naiFirst = await repository.mergeCalendarDailyCounts({
        20261001: 4,
        20261004: 9,
      }, naiOnly: true);
      expect(naiFirst, {20261001: 4, 20261004: 9});
      expect(repository.readCalendarDailyCounts(naiOnly: false), {
        20261001: 10,
        20261002: 5,
        20261003: 7,
        20261004: 9,
      });

      // Persists across fresh repository instances.
      final reloaded = GalleryStatisticsRepository(
        readDataSource: () async => _Source(),
        cache: _Cache(),
        preferences: preferences,
        readAnlas: () async => [],
      );
      expect(reloaded.readCalendarDailyCounts(naiOnly: false), {
        20261001: 10,
        20261002: 5,
        20261003: 7,
        20261004: 9,
      });
      expect(reloaded.readCalendarDailyCounts(naiOnly: true), {
        20261001: 4,
        20261004: 9,
      });
    },
  );

  test(
    'calendar daily high-water gracefully ignores corrupted stored json',
    () async {
      SharedPreferences.setMockInitialValues({
        'statistics_calendar_daily_all': '{not valid json',
      });
      final preferences = await SharedPreferences.getInstance();
      final repository = GalleryStatisticsRepository(
        readDataSource: () async => _Source(),
        cache: _Cache(),
        preferences: preferences,
        readAnlas: () async => [],
      );

      expect(repository.readCalendarDailyCounts(naiOnly: false), isEmpty);
      final merged = await repository.mergeCalendarDailyCounts({
        20261005: 12,
        -1: 5,
        20261006: 0,
      }, naiOnly: false);
      expect(merged, {20261005: 12});
    },
  );
}
