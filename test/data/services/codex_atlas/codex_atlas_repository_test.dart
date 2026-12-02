import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/codex_atlas/codex_atlas_models.dart';
import 'package:nai_launcher/data/services/codex_atlas/codex_atlas_repository.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  late Directory cacheDir;

  setUp(() async {
    cacheDir = await Directory.systemTemp.createTemp('codex_repo_test_');
  });

  tearDown(() async {
    if (await cacheDir.exists()) {
      await cacheDir.delete(recursive: true);
    }
  });

  ResponseBody okText(String text) => ResponseBody.fromString(
    text,
    200,
    headers: {Headers.contentTypeHeader: ['application/json; charset=utf-8']},
  );

  ResponseBody okBytes(Uint8List bytes) => ResponseBody.fromBytes(
    bytes,
    200,
    headers: {Headers.contentTypeHeader: ['application/octet-stream']},
  );

  test('bootstraps via v2 CAS with SHA-256 verification and serves offline cache', () async {
    final codexesJson = jsonEncode([
      {
        'id': 'artist_nai5_personal',
        'type': 'codex',
        'title': 'V5 画师词典',
        'entryCount': 1,
        'hasOriginal': true,
      },
    ]);
    final bookJson = jsonEncode({
      'noteTemplates': ['模板备注零', '精选厚涂'],
      'entries': [
        {
          'id': 'artist_nai5_personal_a1',
          'title': 'Alpha',
          'tags': 'artist:alpha',
          'note': 1,
          'path': ['单画师词典', '苍穹词典'],
          'image': 'a1.jpg',
          'original': 'a1.png',
          'imageWidth': 832,
          'imageHeight': 1216,
          'assetRev': 'rev1',
        },
      ],
    });

    final codexBytes = Uint8List.fromList(utf8.encode(codexesJson));
    final bookBytes = Uint8List.fromList(utf8.encode(bookJson));
    final codexHash = sha256.convert(codexBytes).toString();
    final bookHash = sha256.convert(bookBytes).toString();

    final manifestJson = jsonEncode({
      'files': {
        'codexes.json': {'sha256': codexHash, 'size': codexBytes.length},
        'artist_nai5_personal.json': {
          'sha256': bookHash,
          'size': bookBytes.length,
        },
      },
    });

    final requestedUrls = <String>[];
    final dio = Dio()
      ..httpClientAdapter = _FakeAdapter((opt) async {
        final url = opt.uri.toString();
        requestedUrls.add(url);
        if (url.endsWith('/data-source.json')) {
          return okText(
            jsonEncode({
              'baseUrl': 'https://assets.quicktagcloud.com/data',
              'v2Pointer': 'v2/current.json',
            }),
          );
        }
        if (url.contains('v2/current.json')) {
          return okText(
            jsonEncode({'release': 'r2-test123456', 'publishedAt': '2026-12-01'}),
          );
        }
        if (url.contains('manifest.json')) {
          return okText(manifestJson);
        }
        if (url.contains(codexHash)) return okBytes(codexBytes);
        if (url.contains(bookHash)) return okBytes(bookBytes);
        throw DioException(requestOptions: opt, type: DioExceptionType.badResponse);
      });

    final repo = CodexAtlasRepository(
      dio: dio,
      cacheDirectoryProvider: () async => cacheDir,
    );
    final boot = await repo.bootstrap();
    expect(boot.release.v2, isTrue);
    expect(boot.release.release, 'r2-test123456');
    expect(boot.codexes.single.id, 'artist_nai5_personal');

    final book = await repo.loadBook(boot.codexes.single);
    expect(book.entries.single.title, 'Alpha');
    expect(book.entries.single.note, '精选厚涂');
    expect(
      repo.imageUrl('artist_nai5_personal', 'a1.jpg', assetRev: 'rev1'),
      'https://assets.quicktagcloud.com/images/artist_nai5_personal/a1.jpg?v=rev1',
    );

    // 第二个离线实例（所有网络请求都报错）仍能命中本地 release 磁盘缓存
    final offlineDio = Dio()
      ..httpClientAdapter = _FakeAdapter(
        (opt) async => throw DioException(
          requestOptions: opt,
          type: DioExceptionType.connectionError,
        ),
      );
    final offlineRepo = CodexAtlasRepository(
      dio: offlineDio,
      cacheDirectoryProvider: () async => cacheDir,
    );
    final offlineBoot = await offlineRepo.bootstrap();
    expect(offlineBoot.release.fromDiskCache, isTrue);
    expect(offlineBoot.codexes.single.title, 'V5 画师词典');
    final offlineBook = await offlineRepo.loadBook(offlineBoot.codexes.single);
    expect(offlineBook.entries.single.id, 'artist_nai5_personal_a1');
  });

  test('falls back from R2 to same-origin Pages Proxy when R2 fails', () async {
    final dio = Dio()
      ..httpClientAdapter = _FakeAdapter((opt) async {
        final url = opt.uri.toString();
        if (url.startsWith('https://assets.quicktagcloud.com/')) {
          throw DioException(
            requestOptions: opt,
            type: DioExceptionType.connectionError,
          );
        }
        if (url.endsWith('/data-source.json')) {
          return okText(
            jsonEncode({
              'baseUrl': 'https://assets.quicktagcloud.com/data',
              'pointer': 'current.json',
            }),
          );
        }
        if (url.contains('novelai.quicktagcloud.com/data/current.json')) {
          return okText(
            jsonEncode({'release': 'r-proxy001', 'publishedAt': '2026-12-01'}),
          );
        }
        if (url.contains('releases/r-proxy001/codexes.json')) {
          return okText(
            jsonEncode([
              {'id': 'style_book', 'type': 'string', 'title': '画风串测试'},
            ]),
          );
        }
        throw DioException(requestOptions: opt, type: DioExceptionType.badResponse);
      });

    final repo = CodexAtlasRepository(
      dio: dio,
      cacheDirectoryProvider: () async => cacheDir,
    );
    final boot = await repo.bootstrap();
    expect(boot.release.viaProxy, isTrue);
    expect(boot.codexes.single.type, CodexVolumeType.string);
  });

  test('parses schema:1 tiered tag_zh (a -> d -> m precedence) and book shard', () async {
    final dio = Dio()
      ..httpClientAdapter = _FakeAdapter((opt) async {
        final url = opt.uri.toString();
        if (url.endsWith('/data-source.json')) {
          return okText(
            jsonEncode({
              'baseUrl': 'https://assets.quicktagcloud.com/data',
              'pointer': 'current.json',
            }),
          );
        }
        if (url.endsWith('/current.json')) {
          return okText(
            jsonEncode({'release': 'r-tagzh01', 'publishedAt': '2026-12-02'}),
          );
        }
        if (url.endsWith('/codexes.json')) {
          return okText(
            jsonEncode([
              {'id': 'suozhang_nai5', 'type': 'codex', 'title': '所长常规法典'},
            ]),
          );
        }
        if (url.endsWith('/tag_zh/core.json')) {
          return okText(
            jsonEncode({
              'schema': 1,
              'a': {
                'cowboy shot': 'AI旧译',
                'left hand holding folding fan': '左手持折扇',
              },
              'd': {
                '1girl': '单人女性',
                'cowboy shot': '牛仔镜头',
              },
              'm': {
                'cowboy shot': '七分身（大腿以上）',
              },
              'shards': ['suozhang_nai5'],
            }),
          );
        }
        if (url.endsWith('/tag_zh/suozhang_nai5.json')) {
          return okText(
            jsonEncode({
              'schema': 1,
              'm': {},
              'd': {'4coma': '四格漫画'},
              'a': {'right hand kuji-in': '右手结九字印'},
            }),
          );
        }
        throw DioException(requestOptions: opt, type: DioExceptionType.badResponse);
      });

    final repo = CodexAtlasRepository(
      dio: dio,
      cacheDirectoryProvider: () async => cacheDir,
    );
    final zh = await repo.loadTagZh('suozhang_nai5');
    expect(zh['1girl'], '单人女性');
    expect(zh['cowboy shot'], '七分身（大腿以上）');
    expect(zh['left hand holding folding fan'], '左手持折扇');
    expect(zh['4coma'], '四格漫画');
    expect(zh['right hand kuji-in'], '右手结九字印');
  });

  test(
    'loads artist_styles, artist_strings (median & n45), and array noteTemplates via top-level Isolate trampolines',
    () async {
      final dio = Dio()
        ..httpClientAdapter = _FakeAdapter((opt) async {
          final url = opt.uri.toString();
          if (url.endsWith('/data-source.json')) {
            return okText(
              jsonEncode({
                'baseUrl': 'https://assets.quicktagcloud.com/data',
                'pointer': 'current.json',
              }),
            );
          }
          if (url.endsWith('/current.json')) {
            return okText(
              jsonEncode({'release': 'r-aux01', 'publishedAt': '2026-12-02'}),
            );
          }
          if (url.endsWith('/codexes.json')) {
            return okText(
              jsonEncode([
                {
                  'id': 'artist_nai5_personal',
                  'type': 'string',
                  'title': 'NovelAI v5画师词典',
                },
              ]),
            );
          }
          if (url.endsWith('/artist_nai5_personal.json')) {
            return okText(
              jsonEncode({
                'noteTemplates': [
                  '普通模板备注',
                  ['portrait (seed ', '): ', ' / landscape (seed ', '): ', ''],
                ],
                'entries': [
                  {
                    'id': 'artist_nai5_personal_agizt_00572',
                    'title': 'nonco, 2025',
                    'tags': 'artist:nonco',
                    'path': ['单画师词典', 'AgIzT', '横竖例图'],
                    'note': [1, '537775200', 'artist:nonco', '953101395', 'artist:nonco'],
                    'image': 'a.jpg',
                  },
                  {
                    'id': 'artist_nai5_personal_baolong_07883',
                    'title': 'nonco',
                    'tags': 'artist:nonco',
                    'path': ['单画师词典', 'MayRain', 'V5单画师'],
                    'note': 0,
                    'image': 'b.jpg',
                  },
                ],
              }),
            );
          }
          if (url.endsWith('/artist_styles.json')) {
            return okText(
              jsonEncode({
                'idPrefix': 'artist_nai5_personal_',
                'nearRevision': 'rev01',
                'nearShard': 512,
                'rankModel': 'Kaloscope 3.0',
                'parents': [
                  {
                    'name': '高光二次元',
                    'desc': '亮边清晰',
                    'groups': [0],
                    'size': 10,
                  },
                ],
                'groups': [
                  {
                    'name': '逆光半厚涂',
                    'desc': '细线勾勒并带明显逆光亮边。',
                    'tags': ['辨识度高'],
                    'parent': 0,
                    'size': 5,
                    'reps': [0],
                    'famous': [0],
                  },
                ],
                'artists': [
                  {
                    'e': 'agizt_00572',
                    'c': 'baolong_07883',
                    'x': ['baolong_07883'],
                    'p': 1056,
                    'g': 0,
                    'r': 1,
                    's': 'agizt_00572',
                    't': 'nonco',
                  },
                ],
              }),
            );
          }
          if (url.endsWith('/artist_strings.json')) {
            return okText(
              jsonEncode({
                'schema': 1,
                'versions': {
                  'n5': {
                    'books': ['artist_nai5_personal'],
                    'artists': ['nonco', 'other'],
                    'strings': [
                      [[[0, 0.6], 1], 0, 'str_1', 's1.jpg', 'rev1', ''],
                      [[[0, 0.8], 1], 0, 'str_2', 's2.jpg', 'rev2', ''],
                      [[[0, 1.2], 1], 0, 'str_3', 's3.jpg', 'rev3', ''],
                    ],
                  },
                  'n45': {
                    'books': ['artist_nai45_personal'],
                    'artists': ['nonco'],
                    'strings': [
                      [[[0, 0.9]], 0, 'v45_1', 'v45.jpg', '', ''],
                    ],
                  },
                },
              }),
            );
          }
          throw DioException(requestOptions: opt, type: DioExceptionType.badResponse);
        });

      final repo = CodexAtlasRepository(
        dio: dio,
        cacheDirectoryProvider: () async => cacheDir,
      );
      final boot = await repo.bootstrap();
      final book = await repo.loadBook(boot.codexes.single);
      expect(
        book.entries.first.note,
        'portrait (seed 537775200): artist:nonco / landscape (seed 953101395): artist:nonco',
      );
      expect(book.entries[1].note, '普通模板备注');

      final styles = await repo.loadArtistStyles();
      expect(styles, isNotNull);
      final rec = styles!.artistForEntry('artist_nai5_personal_agizt_00572');
      expect(rec, isNotNull);
      expect(rec!.post, 1056);
      expect(rec.rank, 1);
      expect(rec.rankSampleId, 'artist_nai5_personal_agizt_00572');
      expect(rec.seenAs, 'nonco');

      final strings = await repo.loadArtistStrings();
      expect(strings.lookupForTags('artist:nonco').length, 3);
      final stats = strings.statsForTags('artist:nonco');
      expect(stats, isNotNull);
      expect(stats!.count, 3);
      expect(stats.median, closeTo(0.8, 0.001));
      expect(strings.lookupForTags('artist:nonco', v45: true).length, 1);
      expect(strings.statsForTags('artist:nonco', v45: true)!.median, closeTo(0.9, 0.001));
    },
  );
}
