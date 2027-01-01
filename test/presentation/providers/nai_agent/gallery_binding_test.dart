import 'dart:io';
import 'package:nai_launcher/core/rag/rag_client.dart';
import 'package:nai_launcher/core/rag/rag_gallery_search.dart';
import 'package:nai_launcher/core/rag/rag_settings.dart';
import 'package:nai_launcher/data/models/gallery/gallery_category.dart';
import 'package:nai_launcher/data/repositories/gallery_category_repository.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_search_binding.dart';
import 'package:nai_launcher/presentation/providers/rag_provider.dart';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/database/connection_pool_holder.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/krita/bridge_draft_guard.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/core/nai_agent/studio_tools.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/data/services/gallery/gallery_filter_service.dart';
import 'package:nai_launcher/data/services/gallery/gallery_sort.dart';
import 'package:nai_launcher/data/services/gallery/unified_gallery_service.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/preview_selection_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_gallery_binding.dart';
import '../../../helpers/fake_local_gallery_service.dart';

class _Settings extends RagSettingsController {
  @override
  RagSettings build() => const RagSettings(enabled: true);
}

class _Folders extends Fake implements GalleryCategoryRepository {
  _Folders(this.path);
  final String path;
  @override
  Future<List<GalleryCategory>> loadCategories() async => [
    GalleryCategory(
      id: 'folder',
      name: 'folder',
      folderPath: path,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
  ];
  @override
  Future<String?> getCategoryAbsolutePath(GalleryCategory category) async =>
      path;
}

class _Rag extends RagController {
  List<String>? candidates;
  List<RagGalleryHit> hits = [];
  @override
  RagStatus build() => const RagStatus(
    sources: {
      RagSource.gallery: RagStatus(indexed: 3, complete: true, phase: 'ready'),
    },
  );
  @override
  Future<List<RagGalleryHit>> searchGallery({
    required String query,
    required List<String> allowed,
    required RagCancellation cancellation,
    String image = '',
    RagGalleryMode mode = RagGalleryMode.mixed,
  }) async {
    candidates = allowed;
    return hits;
  }
}

class _History extends ImageGenerationNotifier {
  @override
  ImageGenerationState build() {
    GeneratedImage image(String id) => GeneratedImage(
      id: id,
      bytes: Uint8List.fromList(img.encodePng(img.Image(width: 7, height: 5))),
      width: 7,
      height: 5,
    );
    return ImageGenerationState(
      currentImages: [image('current')],
      history: [image('current'), image('old')],
      displayImages: [image('display-only')],
    );
  }
}

void main() {
  late Directory temp, root;
  late GalleryDataSource source;
  late LocalGalleryServiceImpl service;
  late ProviderContainer container;
  late NaiAgentGalleryBinding binding;
  late List<File> files;
  late List<int> ids;
  late bool alive;
  const token = NaiAgentCancellation.new;
  Matcher code(String code) =>
      throwsA(isA<NaiAgentToolError>().having((e) => e.code, 'code', code));

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await AppLogger.initialize(isTestEnvironment: true);
  });
  setUp(() async {
    alive = true;
    temp = await Directory.systemTemp.createTemp('nai-agent-gallery-');
    root = await Directory(p.join(temp.path, 'gallery')).create();
    Hive.init(p.join(temp.path, 'hive'));
    final settings = await Hive.openBox(StorageKeys.settingsBox);
    await settings.put(StorageKeys.imageSavePath, root.path);
    await ConnectionPoolHolder.initialize(
      dbPath: p.join(temp.path, 'gallery.db'),
      maxConnections: 2,
    );
    source = GalleryDataSource();
    await source.initialize();
    files = [];
    ids = [];
    for (var i = 0; i < 3; i++) {
      final file = File(p.join(root.path, '${['a', 'b', 'c'][i]}.png'));
      await file.writeAsBytes(
        img.encodePng(img.Image(width: 16 + i, height: 12)),
      );
      final date = DateTime(2026, 8, i + 1, 12);
      await file.setLastModified(date);
      await source.upsertImage(
        filePath: file.path,
        fileName: p.basename(file.path),
        fileSize: await file.length(),
        width: 16 + i,
        height: 12,
        createdAt: date,
        modifiedAt: date,
      );
      files.add(file);
      ids.add((await source.getImageIdByPath(file.path))!);
    }
    service = LocalGalleryServiceImpl(
      dataSource: source,
      filterService: GalleryFilterService(source),
    );
    await service.initialize();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await source.setImageTags(ids[0], ['blue_eyes', 'solo']);
    await source.setImageTags(ids[1], ['solo']);
    await service.toggleFavorite(files[0].path);
    final provider = Provider(
      (ref) => NaiAgentGalleryBinding(ref, () => alive),
    );
    container = ProviderContainer(
      overrides: [
        galleryServiceProvider.overrideWith(
          () => FakeGalleryServiceNotifier(service),
        ),
        naiAgentGalleryDataSourceProvider.overrideWithValue(source),
        ragSettingsProvider.overrideWith(_Settings.new),
        ragControllerProvider.overrideWith(_Rag.new),
        imageGenerationNotifierProvider.overrideWith(_History.new),
      ],
    );
    binding = container.read(provider);
  });
  tearDown(() async {
    alive = false;
    container.dispose();
    await service.dispose();
    await source.dispose();
    await ConnectionPoolHolder.dispose();
    await Hive.close();
    await temp.delete(recursive: true);
  });

  test(
    'native filters constrain candidates before ranking and never widen on missing folder',
    () async {
      final repo = _Folders(root.path);
      final search = container.read(
        Provider(
          (ref) => NaiAgentSearchBinding(
            ref,
            temp,
            (_, _) => throw StateError('no image input'),
            () => alive,
            categoryRepository: repo,
          ),
        ),
      );
      final query = container.read(
        Provider(
          (ref) => NaiAgentGalleryBinding(
            ref,
            () => alive,
            categoryRepository: repo,
          ),
        ),
      );
      final rag = container.read(ragControllerProvider.notifier) as _Rag;
      rag.hits = [
        for (final n in [1, 0])
          RagGalleryHit(
            id: '${ids[n]}',
            path: files[n].path,
            channel: 'visual',
          ),
      ];
      final filters = {
        'folder_id': 'folder',
        'tags': ['blue_eyes'],
      };
      final direct = (await query.query({
        'scope': 'library',
        ...filters,
      }, token()))['details'];
      final ranked = (await search.search({
        'source': 'gallery',
        'query': 'rain',
        ...filters,
        'limit': 1,
      }, token()))['details'];
      expect(rag.candidates, [files.first.path]);
      expect(
        ranked['items'].single['image_id'],
        direct['images'].single['image_id'],
      );
      rag.candidates = null;
      await expectLater(
        search.search({
          'source': 'gallery',
          'query': 'rain',
          'folder_id': 'missing',
        }, token()),
        code('folder_missing'),
      );
      expect(rag.candidates, isNull);
      final noModel = (await search.search({
        'source': 'gallery',
        'query': 'rain',
        ...filters,
        'models': ['missing-model'],
      }, token()))['details'];
      expect(noModel['items'], isEmpty);
      expect(rag.candidates, isNull);
    },
  );

  test(
    'library paging and filters preserve visible criteria/order/timeline',
    () async {
      await service.setSort(
        const GallerySort(
          field: GallerySortField.fileName,
          direction: GallerySortDirection.ascending,
        ),
      );
      await service.setShowFavoritesOnly(true);
      final filter = service.currentFilter;
      final visible = await service.getFilteredImagePaths();
      final timeline = await service.getTimelineEntries();
      final first = (await binding.query({
        'scope': 'library',
        'limit': 1,
      }, token()))['details'];
      expect(first['total'], 3);
      final row = first['images'].single;
      final found = (await binding.query({
        'scope': 'library',
        'file_path': row['file_path'],
      }, token()))['details'];
      expect(found['index'], 'ready');
      expect(found['images'].single['image_id'], row['image_id']);
      final absent = (await binding.query({
        'scope': 'library',
        'file_path': "${row['file_path']}.missing",
      }, token()))['details'];
      expect(absent['index'], 'not_found');
      expect(absent['images'], isEmpty);
      expect(first['images'].single['image_id'], 'gallery:${ids[2]}');
      expect(first['images'].single['width'], 18);
      expect(first['next_offset'], 1);
      final second = (await binding.query({
        'scope': 'library',
        'offset': 1,
        'limit': 2,
      }, token()))['details'];
      expect(second['images'].map((r) => r['image_id']), [
        'gallery:${ids[1]}',
        'gallery:${ids[0]}',
      ]);
      expect(second['next_offset'], isNull);
      final tags = (await binding.query({
        'scope': 'library',
        'tags': ['blue_eyes'],
      }, token()))['details'];
      expect(tags['images'].single['image_id'], 'gallery:${ids[0]}');
      final favorites = (await binding.query({
        'scope': 'library',
        'favorites': true,
      }, token()))['details'];
      expect(favorites['images'].single['favorite'], true);
      final dates = (await binding.query({
        'scope': 'library',
        'date_start': '2026-08-02',
        'date_end': '2026-08-03',
      }, token()))['details'];
      expect(dates['total'], 2);
      expect(service.currentFilter, same(filter));
      expect(await service.getFilteredImagePaths(), visible);
      expect(
        (await service.getTimelineEntries()).map((r) => r.path),
        timeline.map((r) => r.path),
      );
    },
  );

  test(
    'history deduplicates and includes display-only selection without gallery init',
    () async {
      container
          .read(generationPreviewSelectionProvider.notifier)
          .select('display-only');
      final result = (await binding.query({}, token()))['details'];
      expect(result['images'].map((r) => r['image_id']), [
        'current',
        'old',
        'display-only',
      ]);
      final selected = (await binding.query({
        'image_id': 'selected',
      }, token()))['details'];
      expect(selected['images'].single['image_id'], 'display-only');
      expect(selected['images'].single['metadata'], isNull);
      expect(selected['images'].single['width'], 7);
      final missing = (await binding.query({
        'image_id': 'missing',
      }, token()))['details'];
      expect(missing['total'], 0);
      expect(service.currentFilter.hasFilters, false);
    },
  );

  test('gallery ID supplies original bytes and actual vision pixels', () async {
    final original = await files[0].readAsBytes();
    final loaded = await binding.loadImage('gallery:${ids[0]}', token());
    expect(loaded!.bytes, original);
    final tools = NaiAgentStudioTools(
      workspaceDirectory: temp,
      readDraft: () => BridgeDraftSnapshot(fields: {}),
      readSummary: (_) => {},
      isGenerating: () => false,
      backupDraft: (_) async => '',
      writeDraft: (_) => [],
      readImage: (_) => null,
      loadImageById: (id, token, {preview = false}) =>
          binding.loadImage(id, token),
      allowsImages: true,
    );
    final read = await tools.execute('image_read', {
      'image_id': loaded.id,
    }, token());
    expect(read['details']['width'], 16);
    expect(read['details']['height'], 12);
    expect(read['content'][1]['type'], 'image');
    expect(read['details']['metadata'], isNull);
    original[0] = 0;
    expect(loaded.bytes[0], 137);
  });

  test(
    'deleted pool and stale off-root rows never resolve or enter queries',
    () async {
      await source.markAsDeleted(files[0].path);
      final outside = File(p.join(temp.path, 'outside.png'));
      await outside.writeAsBytes(await files[1].readAsBytes());
      await source.upsertImage(
        filePath: outside.path,
        fileName: 'outside.png',
        fileSize: await outside.length(),
        createdAt: DateTime.now(),
        modifiedAt: DateTime.now(),
      );
      final outsideId = (await source.getImageIdByPath(outside.path))!;
      final page = (await binding.query({
        'scope': 'library',
      }, token()))['details'];
      expect(page['total'], 2);
      expect(await binding.loadImage('gallery:${ids[0]}', token()), isNull);
      expect(await binding.loadImage('gallery:$outsideId', token()), isNull);
      final detail = (await binding.query({
        'scope': 'library',
        'image_id': 'gallery:$outsideId',
      }, token()))['details'];
      expect(detail['total'], 0);
      await files[1].delete();
      expect(await binding.loadImage('gallery:${ids[1]}', token()), isNull);
    },
  );

  test('changed configured roots exclude previously tracked files', () async {
    final newRoot = await Directory(p.join(temp.path, 'new-root')).create();
    await Hive.box(
      StorageKeys.settingsBox,
    ).put(StorageKeys.imageSavePath, newRoot.path);
    final page = (await binding.query({
      'scope': 'library',
    }, token()))['details'];
    expect(page['total'], 0);
    expect(await binding.loadImage('gallery:${ids[0]}', token()), isNull);
  });

  test(
    'missing files are replaced on the same page without repeating images',
    () async {
      final before = (await binding.query({
        'scope': 'library',
        'limit': 1,
      }, token()))['details'];
      expect(before['total'], 3);
      expect(before['images'].single['image_id'], 'gallery:${ids[2]}');
      await files[2].delete();
      final result = (await binding.query({
        'scope': 'library',
        'limit': 1,
      }, token()))['details'];
      expect(result['total'], 2);
      expect(result['images'].single['image_id'], 'gallery:${ids[1]}');
      expect(result['next_offset'], 1);
      final next = (await binding.query({
        'scope': 'library',
        'limit': 1,
        'offset': result['next_offset'],
      }, token()))['details'];
      expect(next['total'], 2);
      expect(next['images'].single['image_id'], 'gallery:${ids[0]}');
      expect(next['next_offset'], isNull);
    },
  );

  test(
    'history queries never read or initialize the gallery service',
    () async {
      final separate = ProviderContainer(
        overrides: [
          imageGenerationNotifierProvider.overrideWith(_History.new),
          galleryServiceProvider.overrideWith(
            () => throw StateError('Unexpected gallery initialization'),
          ),
        ],
      );
      try {
        final provider = Provider(
          (ref) => NaiAgentGalleryBinding(ref, () => true),
        );
        final result = (await separate
            .read(provider)
            .query({}, token()))['details'];
        expect(result['total'], 3);
        expect(separate.exists(galleryServiceProvider), false);
      } finally {
        separate.dispose();
      }
    },
  );

  test(
    'read-only original loader works when vision input is disabled',
    () async {
      final tools = NaiAgentStudioTools(
        workspaceDirectory: temp,
        readDraft: () => BridgeDraftSnapshot(fields: {}),
        readSummary: (_) => {},
        isGenerating: () => false,
        backupDraft: (_) async => '',
        writeDraft: (_) => [],
        readImage: (_) => null,
        loadImageById: (id, token, {preview = false}) =>
            binding.loadImage(id, token),
        allowsImages: false,
      );
      final original = await tools.loadImage({
        'image_id': 'gallery:${ids[0]}',
      }, token());
      expect(original.bytes, await files[0].readAsBytes());
      await expectLater(
        tools.execute('image_read', {'image_id': original.id}, token()),
        code('vision_unavailable'),
      );
    },
  );

  test(
    'validation/cancellation/closed binding refuse before ref access',
    () async {
      for (final params in [
        {'limit': 101},
        {'offset': -1},
        {'scope': 'bad'},
        {'invented_filter': true},
        {'file_path': 'C:/a.png'},
        {'scope': 'library', 'file_path': '../a.png'},
        {'scope': 'library', 'file_path': 'C:/a.png', 'image_id': 'gallery:2'},
        {
          'tags': ['solo'],
        },
        {'scope': 'library', 'date_start': '2026-02-30'},
        {
          'scope': 'library',
          'date_start': '2026-08-03',
          'date_end': '2026-08-01',
        },
        {'scope': 'library', 'favorites': 1},
        {
          'scope': 'library',
          'tags': [4],
        },
      ]) {
        await expectLater(
          binding.query(params, token()),
          code('invalid_query'),
        );
      }
      await expectLater(
        binding.loadImage('gallery:0', token()),
        code('invalid_image'),
      );
      final cancelled = token()..cancel();
      await expectLater(binding.query({}, cancelled), code('cancelled'));
      alive = false;
      container.dispose();
      await expectLater(binding.query({}, token()), code('closed'));
    },
  );
}
