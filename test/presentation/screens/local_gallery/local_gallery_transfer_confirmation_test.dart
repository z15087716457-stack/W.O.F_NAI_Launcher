// ignore: depend_on_referenced_packages
import 'package:irondash_message_channel/irondash_message_channel.dart';
// ignore: implementation_imports, depend_on_referenced_packages
import 'package:super_native_extensions/src/native/context.dart';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/cache/thumbnail_cache_service.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/shortcuts/shortcut_config.dart';
import 'package:nai_launcher/data/models/gallery/gallery_category.dart';
import 'package:nai_launcher/data/models/gallery/local_image_record.dart';
import 'package:nai_launcher/data/services/gallery/unified_gallery_service.dart';
import 'package:nai_launcher/data/services/thumbnail_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/collection_provider.dart';
import 'package:nai_launcher/presentation/providers/font_provider.dart';
import 'package:nai_launcher/presentation/providers/gallery_category_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_notifier.dart';
import 'package:nai_launcher/presentation/providers/local_gallery_provider.dart';
import 'package:nai_launcher/presentation/providers/selection_mode_provider.dart';
import 'package:nai_launcher/presentation/providers/share_image_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/shortcuts_provider.dart';
import 'package:nai_launcher/presentation/screens/local_gallery/local_gallery_screen.dart';
import 'package:nai_launcher/presentation/themes/app_theme.dart';
import 'package:nai_launcher/presentation/ui/viewer/viewer_contract.dart';
import 'package:nai_launcher/presentation/widgets/common/image_detail/image_detail_data.dart';
import 'package:nai_launcher/presentation/widgets/common/text_editing_shortcuts.dart';
import 'package:nai_launcher/presentation/widgets/gallery/category_picker_dialog.dart';
import 'package:nai_launcher/presentation/widgets/gallery/gallery_category_tree_view.dart';
import 'package:nai_launcher/presentation/widgets/gallery/local_image_card.dart';
import 'package:nai_launcher/presentation/widgets/navigation/window_chrome_layout.dart';
import 'package:nai_launcher/presentation/wiring/image_viewer_actions.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/fake_local_gallery_service.dart';

class _ProtectedSettingsNotifier extends ShareImageSettingsNotifier {
  @override
  ShareImageSettings build() => const ShareImageSettings(
    protectionMode: true,
    confirmDangerousActions: true,
  );
}

class _TestKritaBridgeNotifier extends KritaBridgeNotifier {
  @override
  Future<void> close() async {}
}

class _FakeShortcutConfigNotifier extends ShortcutConfigNotifier {
  @override
  Future<ShortcutConfig> build() async => ShortcutConfig.createDefault();
}

class _FakeCollectionNotifier extends CollectionNotifier {
  @override
  CollectionState build() => const CollectionState();

  @override
  Future<void> initialize() async {}

  @override
  Future<void> refresh() async {}
}

class _NoopLocalGalleryNotifier extends LocalGalleryNotifier {
  _NoopLocalGalleryNotifier(this.onRefresh);

  final VoidCallback onRefresh;

  @override
  LocalGalleryState build() => const LocalGalleryState();

  @override
  Future<void> refresh({bool scan = true}) async {
    onRefresh();
  }
}

class _RecordingCategoryNotifier extends GalleryCategoryNotifier {
  _RecordingCategoryNotifier(this._initialCategories, {this.onRefresh});

  final List<GalleryCategory> _initialCategories;
  final VoidCallback? onRefresh;
  final List<String> deletedCategoryIds = [];
  int refreshCalls = 0;

  @override
  GalleryCategoryState build() =>
      GalleryCategoryState(categories: _initialCategories);

  @override
  Future<void> refresh() async {
    refreshCalls++;
    onRefresh?.call();
  }

  @override
  Future<void> syncWithFileSystem() async {}

  @override
  Future<void> applyDeletedPaths(List<String> paths) async {}

  @override
  Future<bool> deleteCategory(
    String id, {
    bool deleteFolder = false,
    bool recursive = false,
  }) async {
    deletedCategoryIds.add(id);
    return true;
  }
}

Future<void> _settle(WidgetTester tester, {int rounds = 12}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 40));
  }
}

Future<void> _waitUntil(
  WidgetTester tester,
  Future<bool> Function() predicate, {
  int maxRounds = 60,
}) async {
  for (var i = 0; i < maxRounds; i++) {
    final matched = await tester.runAsync(predicate);
    if (matched == true) {
      await tester.pump(const Duration(milliseconds: 40));
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 40));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setContextOverride(
    MockMessageChannelContext()
      ..registerMockMethodCallHandler('DropManager', (_) async => null)
      ..registerMockMethodCallHandler('DragManager', (_) async => null),
  );
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('dev.irondash.engine_context'),
        (_) async => 1,
      );

  late Directory hiveDir;
  late Directory galleryRoot;
  late Directory externalRoot;
  late Directory externalAlbum;
  late List<int> pngBytes;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      StorageKeys.hasSeenLocalGalleryTip: true,
    });
    CategoryPickerDialog.debugClearSessionExpandedIds();
    hiveDir = await Directory.systemTemp.createTemp(
      'nai_transfer_confirm_hive_',
    );
    galleryRoot = await Directory.systemTemp.createTemp(
      'nai_transfer_confirm_root_',
    );
    externalRoot = await Directory.systemTemp.createTemp(
      'nai_transfer_confirm_ext_',
    );
    externalAlbum = await Directory(
      p.join(externalRoot.path, 'atmosphere'),
    ).create(recursive: true);

    Hive.init(hiveDir.path);
    final box = await Hive.openBox(StorageKeys.settingsBox);
    await box.put(StorageKeys.imageSavePath, galleryRoot.path);
    await box.put(StorageKeys.galleryExtraRoots, [externalRoot.path]);
    await box.put(StorageKeys.protectionMode, true);
    await box.put(StorageKeys.protectionConfirmDangerousActions, true);

    final image = img.Image(width: 64, height: 64);
    img.fill(image, color: img.ColorRgb8(120, 140, 200));
    pngBytes = img.encodePng(image);
  });

  tearDown(() async {
    ThumbnailService.instance.cancelAll();
    await Hive.close();
    for (final dir in [hiveDir, galleryRoot, externalRoot]) {
      try {
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      } on FileSystemException {
        // Ignore transient Windows file locks from image decoding.
      }
    }
  });

  Future<(List<LocalImageRecord>, Map<String, (int, int)>)> seedImages(
    List<String> names,
  ) async {
    final thumbs = Directory(
      p.join(
        galleryRoot.path,
        ThumbnailCacheService.thumbsDirName,
        ThumbnailCacheService.cacheVersionDirName,
      ),
    )..createSync(recursive: true);
    final records = <LocalImageRecord>[];
    final dimensions = <String, (int, int)>{};
    final now = DateTime(2026, 11, 26, 10);

    for (var i = 0; i < names.length; i++) {
      final path = p.join(galleryRoot.path, names[i]);
      await File(path).writeAsBytes(pngBytes, flush: true);
      for (final size in ThumbnailSize.values) {
        final thumbPath = p.join(
          thumbs.path,
          ThumbnailCacheService.buildThumbnailFileNameForTest(path, size: size),
        );
        await File(thumbPath).writeAsBytes(pngBytes, flush: true);
      }
      dimensions[path] = (64, 64);
      records.add(
        LocalImageRecord(
          path: path,
          size: pngBytes.length,
          modifiedAt: now.subtract(Duration(minutes: i)),
        ),
      );
    }
    return (records, dimensions);
  }

  List<GalleryCategory> makeCategories() {
    final now = DateTime(2026, 11, 26);
    return [
      GalleryCategory(
        id: 'local-cat',
        name: '本地分类',
        folderPath: 'local_cat',
        createdAt: now,
        updatedAt: now,
      ),
      GalleryCategory(
        id: 'ext-cat',
        name: '氛围图',
        folderPath: externalAlbum.path,
        createdAt: now,
        updatedAt: now,
      ),
    ];
  }

  Future<(ProviderContainer, _RecordingCategoryNotifier)> pumpGallery(
    WidgetTester tester, {
    required List<LocalImageRecord> records,
    required Map<String, (int, int)> dimensions,
    required List<GalleryCategory> categories,
  }) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final categoryNotifier = _RecordingCategoryNotifier(categories);
    final service = FakeLocalGalleryService(records, dimensions: dimensions);
    final container = ProviderContainer(
      overrides: [
        shareImageSettingsProvider.overrideWith(_ProtectedSettingsNotifier.new),
        galleryFileMonitorProvider.overrideWith(
          (ref) => fakeGalleryFileMonitor(),
        ),
        galleryServiceProvider.overrideWith(
          () => FakeGalleryServiceNotifier(service),
        ),
        galleryCategoryNotifierProvider.overrideWith(() => categoryNotifier),
        collectionNotifierProvider.overrideWith(_FakeCollectionNotifier.new),
        shortcutConfigNotifierProvider.overrideWith(
          _FakeShortcutConfigNotifier.new,
        ),
        kritaBridgeNotifierProvider.overrideWith(
          (ref) => _TestKritaBridgeNotifier(),
        ),
      ],
    );

    final theme = AppTheme.getTheme(
      AppStyle.geist,
      Brightness.dark,
      fontConfig: FontConfig.defaultFont,
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: theme,
          builder: (context, child) =>
              TextEditingShortcuts(child: WindowChromeScope(child: child!)),
          home: const LocalGalleryScreen(),
        ),
      ),
    );
    await _settle(tester, rounds: 18);
    return (container, categoryNotifier);
  }

  testWidgets(
    'single and batch drops into external category move directly without confirmation dialogs',
    (tester) async {
      final (records, dimensions) =
          await tester.runAsync(
                () => seedImages(['drop_1.png', 'drop_2.png', 'drop_3.png']),
              )
              as (List<LocalImageRecord>, Map<String, (int, int)>);
      final (container, categoryNotifier) = await pumpGallery(
        tester,
        records: records,
        dimensions: dimensions,
        categories: makeCategories(),
      );

      final tree = tester.widget<GalleryCategoryTreeView>(
        find.byType(GalleryCategoryTreeView),
      );

      // 1. 单图拖拽到外部图库源分类：直接移动，不弹任何确认框
      tree.onImageDrop!(records[0].path, 'ext-cat');
      await _waitUntil(tester, () async => categoryNotifier.refreshCalls >= 1);

      expect(find.byType(AlertDialog), findsNothing);
      expect(
        await tester.runAsync(() => File(records[0].path).exists()),
        isFalse,
      );
      expect(
        await tester.runAsync(
          () => File(p.join(externalAlbum.path, 'drop_1.png')).exists(),
        ),
        isTrue,
      );

      // 2. 批量拖拽到外部图库源分类：直接移动且退出多选，不弹任何确认框
      final batchPaths = [records[1].path, records[2].path];
      container.read(localGallerySelectionNotifierProvider.notifier)
        ..enter()
        ..selectAll(batchPaths);
      await tester.pump();

      tree.onBatchImageDrop!(batchPaths, 'ext-cat');
      await _waitUntil(tester, () async => categoryNotifier.refreshCalls >= 2);

      expect(find.byType(AlertDialog), findsNothing);
      expect(
        container.read(localGallerySelectionNotifierProvider).isActive,
        isFalse,
      );
      for (final name in ['drop_2.png', 'drop_3.png']) {
        expect(
          await tester.runAsync(
            () => File(p.join(galleryRoot.path, name)).exists(),
          ),
          isFalse,
        );
        expect(
          await tester.runAsync(
            () => File(p.join(externalAlbum.path, name)).exists(),
          ),
          isTrue,
        );
      }

      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets(
    'context menu move and copy to external category run immediately after picking category',
    (tester) async {
      final (records, dimensions) =
          await tester.runAsync(
                () => seedImages(['ctx_move.png', 'ctx_copy.png']),
              )
              as (List<LocalImageRecord>, Map<String, (int, int)>);
      final (container, categoryNotifier) = await pumpGallery(
        tester,
        records: records,
        dimensions: dimensions,
        categories: makeCategories(),
      );

      Finder cardFor(LocalImageRecord record) => find.byWidgetPredicate(
        (w) => w is LocalImageCard && w.record.path == record.path,
      );

      // 1. 右键「文件操作 → 移动到…」：选完外部分类直接移动，不再弹确认框
      await tester.tap(cardFor(records[0]), buttons: kSecondaryMouseButton);
      await _settle(tester, rounds: 6);
      await tester.tap(find.text('文件操作'));
      await _settle(tester, rounds: 6);
      await tester.tap(find.text('移动到…'));
      await _settle(tester, rounds: 6);
      expect(find.byType(CategoryPickerDialog), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('category_picker_item_ext-cat')),
      );
      await _waitUntil(tester, () async => categoryNotifier.refreshCalls >= 1);

      expect(find.byType(AlertDialog), findsNothing);
      expect(
        await tester.runAsync(() => File(records[0].path).exists()),
        isFalse,
      );
      expect(
        await tester.runAsync(
          () => File(p.join(externalAlbum.path, 'ctx_move.png')).exists(),
        ),
        isTrue,
      );

      // 2. 右键「文件操作 → 复制到…」：选完外部分类直接复制，不再弹确认框
      await tester.tap(cardFor(records[1]), buttons: kSecondaryMouseButton);
      await _settle(tester, rounds: 6);
      await tester.tap(find.text('文件操作'));
      await _settle(tester, rounds: 6);
      await tester.tap(find.text('复制到…'));
      await _settle(tester, rounds: 6);
      expect(find.byType(CategoryPickerDialog), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('category_picker_item_ext-cat')),
      );
      await _waitUntil(tester, () async => categoryNotifier.refreshCalls >= 2);

      expect(find.byType(AlertDialog), findsNothing);
      expect(
        await tester.runAsync(() => File(records[1].path).exists()),
        isTrue,
      );
      expect(
        await tester.runAsync(
          () => File(p.join(externalAlbum.path, 'ctx_copy.png')).exists(),
        ),
        isTrue,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets(
    'category delete confirms only once even when protection mode is enabled',
    (tester) async {
      final (records, dimensions) =
          await tester.runAsync(() => seedImages(['cat_keep.png']))
              as (List<LocalImageRecord>, Map<String, (int, int)>);
      final (container, categoryNotifier) = await pumpGallery(
        tester,
        records: records,
        dimensions: dimensions,
        categories: makeCategories(),
      );

      final tree = tester.widget<GalleryCategoryTreeView>(
        find.byType(GalleryCategoryTreeView),
      );
      tree.onCategoryDelete!('local-cat');
      await _settle(tester, rounds: 6);

      expect(find.text('确认删除'), findsOneWidget);
      await tester.tap(find.text('删除'));
      await _settle(tester, rounds: 6);

      expect(find.byType(AlertDialog), findsNothing);
      expect(categoryNotifier.deletedCategoryIds, ['local-cat']);

      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets(
    'image viewer moveTo and copyTo execute directly after picking external category',
    (tester) async {
      final (records, _) =
          await tester.runAsync(
                () => seedImages(['viewer_move.png', 'viewer_copy.png']),
              )
              as (List<LocalImageRecord>, Map<String, (int, int)>);
      final categories = makeCategories();
      var galleryRefreshCalls = 0;
      var categoryRefreshCalls = 0;
      late BuildContext hostContext;
      late WidgetRef hostRef;

      final container = ProviderContainer(
        overrides: [
          shareImageSettingsProvider.overrideWith(
            _ProtectedSettingsNotifier.new,
          ),
          localGalleryNotifierProvider.overrideWith(
            () => _NoopLocalGalleryNotifier(() => galleryRefreshCalls++),
          ),
          galleryCategoryNotifierProvider.overrideWith(
            () => _RecordingCategoryNotifier(
              categories,
              onRefresh: () => categoryRefreshCalls++,
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  hostContext = context;
                  hostRef = ref;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final host = ImageViewerActionHost(hostContext, hostRef, () => true);

      // 1. 大图查看器「移动到…」
      var moveDone = false;
      Object? moveError;
      () async {
        try {
          await host.perform(
            LocalImageDetailData(records[0]),
            ViewerAction.moveTo,
            null,
          );
        } catch (error) {
          moveError = error;
        } finally {
          moveDone = true;
        }
      }();
      await _settle(tester, rounds: 6);
      expect(find.byType(CategoryPickerDialog), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('category_picker_item_ext-cat')),
      );
      await _waitUntil(tester, () async => moveDone);

      expect(moveError, isNull);
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        await tester.runAsync(() => File(records[0].path).exists()),
        isFalse,
      );
      expect(
        await tester.runAsync(
          () => File(p.join(externalAlbum.path, 'viewer_move.png')).exists(),
        ),
        isTrue,
      );

      // 2. 大图查看器「复制到…」
      var copyDone = false;
      Object? copyError;
      () async {
        try {
          await host.perform(
            LocalImageDetailData(records[1]),
            ViewerAction.copyTo,
            null,
          );
        } catch (error) {
          copyError = error;
        } finally {
          copyDone = true;
        }
      }();
      await _settle(tester, rounds: 6);
      expect(find.byType(CategoryPickerDialog), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('category_picker_item_ext-cat')),
      );
      await _waitUntil(tester, () async => copyDone);

      expect(copyError, isNull);
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        await tester.runAsync(() => File(records[1].path).exists()),
        isTrue,
      );
      expect(
        await tester.runAsync(
          () => File(p.join(externalAlbum.path, 'viewer_copy.png')).exists(),
        ),
        isTrue,
      );
      expect(galleryRefreshCalls, 2);
      expect(categoryRefreshCalls, 2);

      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(seconds: 5));
    },
  );
}
