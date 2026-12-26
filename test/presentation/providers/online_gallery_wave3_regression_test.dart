import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nai_launcher/data/datasources/remote/danbooru_api_service.dart';
import 'package:nai_launcher/data/models/codex_atlas/codex_atlas_models.dart';
import 'package:nai_launcher/data/models/danbooru/danbooru_user.dart';
import 'package:nai_launcher/data/models/online_gallery/gallery_item.dart';
import 'package:nai_launcher/data/models/online_gallery/gallery_source.dart';
import 'package:nai_launcher/data/services/codex_atlas/codex_atlas_repository.dart';
import 'package:nai_launcher/data/services/danbooru_auth_service.dart';
import 'package:nai_launcher/data/services/gallery/online_gallery_download_service.dart';
import 'package:nai_launcher/presentation/providers/codex_atlas_provider.dart';
import 'package:nai_launcher/presentation/providers/online_favorites_provider.dart';
import 'package:nai_launcher/presentation/providers/online_gallery_provider.dart';
import 'package:nai_launcher/presentation/wiring/online_mapping.dart';

class _StubDanbooruAuth extends DanbooruAuth {
  @override
  DanbooruAuthState build() => DanbooruAuthState(
    credentials: const DanbooruCredentials(username: 'tester', apiKey: 'key'),
    user: const DanbooruUser(id: 9, name: 'tester'),
    lastVerifiedAt: DateTime.now(),
  );

  @override
  Future<void> ensureInitialized() async {}
}

class _FakeDanbooruHttpAdapter implements HttpClientAdapter {
  _FakeDanbooruHttpAdapter({this.onPosts});
  int favoriteGetCalls = 0;
  final List<String?> requestedPages = [];
  final Future<ResponseBody> Function(RequestOptions options)? onPosts;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    if (path.endsWith('/favorites.json') && options.method == 'GET') {
      favoriteGetCalls++;
      return ResponseBody.fromString(
        jsonEncode([
          {'id': 1, 'post_id': 101},
        ]),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (path.contains('/favorites') &&
        (options.method == 'POST' || options.method == 'DELETE')) {
      return ResponseBody.fromString(
        '{}',
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (path.endsWith('/posts.json')) {
      requestedPages.add(options.queryParameters['page']?.toString());
      if (onPosts != null) return onPosts!(options);
      final page = options.queryParameters['page']?.toString() ?? '1';
      final id = page == '3' ? 301 : 101;
      return ResponseBody.fromString(
        jsonEncode([
          {
            'id': id,
            'rating': 'g',
            'image_width': 100,
            'image_height': 100,
            'file_ext': 'png',
            'preview_file_url': 'https://cdn.donmai.us/preview/$id.jpg',
            'file_url': 'https://cdn.donmai.us/original/$id.png',
          },
        ]),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    return ResponseBody.fromString(
      '[]',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }
}

class _BytesDownloadService extends OnlineGalleryDownloadService {
  _BytesDownloadService(this.bytes);
  final List<int> bytes;

  @override
  Future<List<int>> mediaBytes(GalleryMedia media) async => bytes;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory pluginTempDir;

  setUpAll(() async {
    pluginTempDir = await Directory.systemTemp.createTemp(
      'nai_wave3_online_paths_',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (call) async {
          switch (call.method) {
            case 'getTemporaryPath':
            case 'getApplicationSupportPath':
            case 'getApplicationDocumentsPath':
            case 'getTemporaryDirectory':
            case 'getApplicationSupportDirectory':
            case 'getApplicationDocumentsDirectory':
              return pluginTempDir.path;
            default:
              return null;
          }
        });
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, null);
    if (await pluginTempDir.exists()) {
      await pluginTempDir.delete(recursive: true);
    }
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'D02: setActiveSource falls back to search from Favorites/Ranking instead of stalling',
    () async {
      final container = ProviderContainer(
        overrides: [danbooruAuthProvider.overrideWith(_StubDanbooruAuth.new)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(onlineGalleryNotifierProvider.notifier);
      await notifier.setViewMode(GalleryViewMode.favorites);
      await notifier.setActiveSource(GallerySourceId.safebooru);
      expect(
        container.read(onlineGalleryNotifierProvider).currentSourceId,
        GallerySourceId.safebooru,
      );
      expect(
        container.read(onlineGalleryNotifierProvider).viewMode,
        GalleryViewMode.search,
      );

      await notifier.setViewMode(GalleryViewMode.popular);
      await notifier.setActiveSource(GallerySourceId.gelbooru);
      expect(
        container.read(onlineGalleryNotifierProvider).currentSourceId,
        GallerySourceId.gelbooru,
      );
      expect(
        container.read(onlineGalleryNotifierProvider).viewMode,
        GalleryViewMode.search,
      );
    },
  );

  test(
    'D03: blocks JPEG thumbnail disguised as mp4, marks ugoira zip, fixes empty extension',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('nai_wave3_dl_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      // 视频缺少真实原件地址时不得回退到缩略图
      const videoThumbOnly = GalleryItem(
        id: 1,
        sourceId: GallerySourceId.gelbooru,
        site: 'gelbooru',
        fileExt: 'mp4',
        previewFileUrl:
            'https://img3.gelbooru.com/thumbnails/aa/bb/thumbnail_1.jpg',
      );
      expect(videoThumbOnly.cover.downloadUrl, isEmpty);

      // 即使直接传入 JPEG 字节与 .mp4 扩展名，也必须拒绝保存
      final fakeJpegDl = _BytesDownloadService([
        0xFF,
        0xD8,
        0xFF,
        0xE0,
        0x00,
        0x10,
      ]);
      expect(
        () => fakeJpegDl.saveMedia(
          const GalleryMedia(
            id: '1:0',
            previewUrl: 'https://img3.gelbooru.com/thumbnails/1.jpg',
            displayUrl: 'https://img3.gelbooru.com/thumbnails/1.jpg',
            downloadUrl: 'https://img3.gelbooru.com/thumbnails/1.jpg',
            extension: 'mp4',
          ),
          tempDir.path,
          'gelbooru_1_p01.mp4',
        ),
        throwsStateError,
      );

      // Danbooru zip ugoira 不得作为静图 URL 交给 OnlineMedia.image
      const ugoira = GalleryItem(
        id: 2,
        sourceId: GallerySourceId.danbooru,
        site: 'danbooru',
        fileExt: 'zip',
        previewFileUrl: 'https://cdn.donmai.us/preview/ugoira.jpg',
        largeFileUrl: 'https://cdn.donmai.us/sample/ugoira.zip',
      );
      expect(ugoira.isAnimated, isTrue);
      expect(ugoira.mediaTypeLabel, 'Ugoira');
      final detail = onlineDetail(
        GalleryDetail(item: ugoira, media: [ugoira.cover]),
        const OnlineFavoritesState(),
      );
      expect(detail.media.single.image, isA<Object>());
      expect(detail.media.single.image.toString(), contains('ugoira.jpg'));

      // 空扩展名应回退到 URL 扩展名，而非错误变为 .webp
      const aiTagItem = GalleryItem(
        id: 3,
        sourceId: GallerySourceId.aiTag,
        site: 'aitag',
      );
      expect(
        OnlineGalleryDownloadService.fileName(
          aiTagItem,
          const GalleryMedia(
            id: '3:0',
            previewUrl: 'https://example.com/a.png',
            displayUrl: 'https://example.com/a.png',
            downloadUrl: 'https://example.com/a.png',
            extension: '',
          ),
          0,
        ),
        'ai_tag_3_p01.png',
      );
    },
  );

  test(
    'D04: Search toggle invalidates Danbooru favorites cache and goToPage cancels loadMore',
    () async {
      final appendStarted = Completer<void>();
      final stalledAppend = Completer<ResponseBody>();
      var b101Cancelled = false;
      final adapter = _FakeDanbooruHttpAdapter(
        onPosts: (options) async {
          final rawPage = options.queryParameters['page']?.toString();
          if (rawPage == null) {
            return ResponseBody.fromString(
              jsonEncode([
                {
                  'id': 101,
                  'rating': 'g',
                  'image_width': 100,
                  'image_height': 100,
                  'file_ext': 'png',
                  'preview_file_url': 'https://cdn.donmai.us/preview/101.jpg',
                  'file_url': 'https://cdn.donmai.us/original/101.png',
                },
              ]),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (rawPage == 'b101') {
            if (!appendStarted.isCompleted) appendStarted.complete();
            options.cancelToken?.whenCancel.then((_) {
              b101Cancelled = true;
            });
            return stalledAppend.future;
          }
          if (rawPage == '1') {
            return ResponseBody.fromString(
              jsonEncode([
                for (var id = 140; id >= 101; id--)
                  {
                    'id': id,
                    'rating': 'g',
                    'image_width': 100,
                    'image_height': 100,
                    'file_ext': 'png',
                    'preview_file_url': 'https://cdn.donmai.us/preview/$id.jpg',
                    'file_url': 'https://cdn.donmai.us/original/$id.png',
                  },
              ]),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          final id = rawPage == '3' ? 301 : 201;
          return ResponseBody.fromString(
            jsonEncode([
              {
                'id': id,
                'rating': 'g',
                'image_width': 100,
                'image_height': 100,
                'file_ext': 'png',
                'preview_file_url': 'https://cdn.donmai.us/preview/$id.jpg',
                'file_url': 'https://cdn.donmai.us/original/$id.png',
              },
            ]),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        },
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final api = DanbooruApiService(dio)..setAuthHeader('Basic dXNlcjprZXk=');
      final container = ProviderContainer(
        overrides: [
          danbooruAuthProvider.overrideWith(_StubDanbooruAuth.new),
          danbooruApiServiceProvider.overrideWithValue(api),
          onlineGalleryHttpClientProvider.overrideWithValue(dio),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(onlineGalleryNotifierProvider.notifier);
      await notifier.setActiveSource(GallerySourceId.danbooru);
      await notifier.setViewMode(GalleryViewMode.favorites);
      expect(adapter.favoriteGetCalls, 1);

      await notifier.setViewMode(GalleryViewMode.search);
      expect(await notifier.addFavorite(103), isTrue);
      await notifier.setViewMode(GalleryViewMode.favorites);
      expect(adapter.favoriteGetCalls, 2);

      // loadMore 进行中时 goToPage 不得被静默丢弃；等 b101 真正进入 HTTP 后再跳页
      await notifier.setViewMode(GalleryViewMode.search);
      final beforeAppend = container.read(onlineGalleryNotifierProvider);
      expect(beforeAppend.hasMore, isTrue);
      expect(beforeAppend.currentCache.nextCursor, 'b101');
      unawaited(notifier.loadMore());
      await appendStarted.future.timeout(const Duration(seconds: 5));
      await notifier.goToPage(3);
      expect(b101Cancelled, isTrue);
      stalledAppend.complete(
        ResponseBody.fromString(
          '[]',
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final afterJump = container.read(onlineGalleryNotifierProvider);
      expect(adapter.requestedPages, containsAll(['b101', '3']));
      expect(afterJump.isLoading, isFalse);
      expect(afterJump.isLoadingMore, isFalse);
      expect(afterJump.posts.map((e) => e.id), [301]);
    },
  );

  test(
    'D05: CodexAtlasNotifier.importFavoritesJson merges members for existing collection ID',
    () async {
      final repo = CodexAtlasRepository(dio: Dio());
      final notifier = CodexAtlasNotifier(repo);
      addTearDown(notifier.dispose);

      const entryA = CodexEntry(
        id: 'artist_a',
        codexId: 'artist_nai5_personal',
        title: 'A',
        tags: 'artist:a',
      );
      const entryB = CodexEntry(
        id: 'artist_b',
        codexId: 'artist_nai5_personal',
        title: 'B',
        tags: 'artist:b',
      );
      final initial = jsonEncode({
        'snapshots': [entryA.toSnapshotJson()],
        'collections': [
          {
            'id': 'col-1',
            'name': 'Shared',
            'keys': [entryA.stableKey],
          },
        ],
      });
      final incoming = jsonEncode({
        'snapshots': [entryB.toSnapshotJson()],
        'collections': [
          {
            'id': 'col-1',
            'name': 'Shared',
            'keys': [entryB.stableKey],
          },
        ],
      });

      await notifier.importFavoritesJson(initial);
      final res = await notifier.importFavoritesJson(incoming);
      expect(res.addedFavorites, 1);
      expect(res.addedCollections, 0);
      final merged = notifier.state.collections.singleWhere(
        (c) => c.id == 'col-1',
      );
      expect(merged.keys, containsAll([entryA.stableKey, entryB.stableKey]));
    },
  );

  test(
    'D17: OnlineGalleryDownloadService resolves multi-page codexAtlas detail and keeps _p02',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'nai_wave3_codex_dl_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      const page1 = GalleryMedia(
        id: '12345#0',
        previewUrl: 'https://example.com/1.png',
        displayUrl: 'https://example.com/1.png',
        downloadUrl: 'https://example.com/1.png',
        extension: 'png',
      );
      const page2 = GalleryMedia(
        id: '12345#1',
        previewUrl: 'https://example.com/2.png',
        displayUrl: 'https://example.com/2.png',
        downloadUrl: 'https://example.com/2.png',
        extension: 'png',
      );
      const item = GalleryItem(
        id: 12345,
        sourceId: GallerySourceId.codexAtlas,
        site: 'codex_atlas',
        cover: page1,
      );
      final service = _BytesDownloadService([
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
      ]);
      final result = await service.download(
        items: [item],
        directory: tempDir.path,
        resolve: (it) async => GalleryDetail(item: it, media: [page1, page2]),
        all: false,
        mediaIndex: 1,
      );
      expect(result, (1, 0));
      final savedNames = tempDir
          .listSync()
          .map((e) => p.basename(e.path))
          .toList();
      expect(savedNames, ['codex_atlas_12345_p02.png']);
    },
  );
}
