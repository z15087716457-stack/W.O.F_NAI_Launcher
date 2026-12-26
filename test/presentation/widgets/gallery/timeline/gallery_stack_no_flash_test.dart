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
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/cache/thumbnail_cache_service.dart';
import 'package:nai_launcher/data/models/gallery/local_image_record.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/services/gallery/unified_gallery_service.dart';
import 'package:nai_launcher/data/services/thumbnail_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/gallery_stacks_provider.dart';
import 'package:nai_launcher/presentation/providers/gallery_trash_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_notifier.dart';
import 'package:nai_launcher/presentation/providers/local_gallery_provider.dart';
import 'package:nai_launcher/presentation/widgets/gallery/local_image_card.dart';
import 'package:nai_launcher/presentation/widgets/gallery/timeline/gallery_timeline_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/app_logger_test_isolation.dart';
import '../../../../helpers/fake_local_gallery_service.dart';
import '../../../ui/refs/refs_test_harness.dart' show refsApp;

class _GalleryStub extends LocalGalleryNotifier {
  @override
  LocalGalleryState build() => const LocalGalleryState();
}

class _TestKritaBridgeNotifier extends KritaBridgeNotifier {
  @override
  Future<void> close() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppLoggerTestIsolation.setUp);
  tearDownAll(AppLoggerTestIsolation.tearDown);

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

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> waitFor(WidgetTester t, bool Function() done) async {
    for (var i = 0; i < 40 && !done(); i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 20));
    }
  }

  ({Directory dir, List<File> files}) createSampleImages(int count) {
    final dir = Directory.systemTemp.createTempSync('stack_no_flash_');
    final thumbs = Directory(
      '${dir.path}/${ThumbnailCacheService.thumbsDirName}/'
      '${ThumbnailCacheService.cacheVersionDirName}',
    )..createSync(recursive: true);
    final jpeg = img.encodeJpg(img.Image(width: 320, height: 180));
    final files = <File>[];
    final baseTime = DateTime(2026, 12, 25, 12, 0);
    for (var i = 0; i < count; i++) {
      final original = File('${dir.path}/shot_$i.png')
        ..writeAsBytesSync(jpeg)
        ..setLastModifiedSync(baseTime.subtract(Duration(minutes: i * 5)));
      files.add(original);
      for (final size in ThumbnailSize.values) {
        File(
            '${thumbs.path}/${ThumbnailCacheService.buildThumbnailFileNameForTest(original.path, size: size)}',
          )
          ..writeAsBytesSync(jpeg)
          ..setLastModifiedSync(baseTime.add(const Duration(seconds: 30)));
      }
    }
    return (dir: dir, files: files);
  }

  testWidgets(
    'placeholder record hydration (size 0 -> real) does not blank or evict loaded card',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1000, 700);
      addTearDown(t.view.reset);

      final sample = createSampleImages(1);
      final file = sample.files.first;
      final mtime = file.lastModifiedSync();
      final placeholder = LocalImageRecord(
        path: file.path,
        size: 0,
        modifiedAt: mtime,
      );
      final hydrated = LocalImageRecord(
        path: file.path,
        size: file.lengthSync(),
        modifiedAt: mtime,
      );

      Widget buildCard(LocalImageRecord record) => ProviderScope(
        overrides: [
          localGalleryNotifierProvider.overrideWith(_GalleryStub.new),
        ],
        child: refsApp(
          Center(
            child: LocalImageCard(
              key: const Key('hydrated-card'),
              record: record,
              width: 320,
              height: 180,
              imageWidth: 1920,
              imageHeight: 1080,
              isVisible: true,
            ),
          ),
        ),
      );

      bool hasDecodedImage() => t
          .widgetList<RawImage>(find.byType(RawImage))
          .any((w) => w.image != null);

      try {
        await t.pumpWidget(buildCard(placeholder));
        await waitFor(t, hasDecodedImage);
        expect(hasDecodedImage(), isTrue);

        final cache = ThumbnailCacheService.instance;
        final verifiedBefore = cache.peekVerifiedThumbnailPath(
          file.path,
          size: ThumbnailSize.large,
          originalModifiedAt: mtime,
        );
        expect(verifiedBefore, isNotNull);

        // 模拟 SQLite 回填完整记录（size: 0 -> 真实字节数，path/modifiedAt 不变）
        await t.pumpWidget(buildCard(hydrated));
        // 下一帧画面必须立刻保持可见，不能清成灰块或失效路径缓存
        expect(hasDecodedImage(), isTrue);
        expect(
          cache.peekVerifiedThumbnailPath(
            file.path,
            size: ThumbnailSize.large,
            originalModifiedAt: mtime,
          ),
          verifiedBefore,
        );

        // 若磁盘文件真实被改写（modifiedAt 变化），仍需失效路径缓存以重新核验
        await t.pumpWidget(
          buildCard(
            hydrated.copyWith(
              modifiedAt: mtime.add(const Duration(seconds: 5)),
            ),
          ),
        );
        expect(
          cache.peekVerifiedThumbnailPath(file.path, size: ThumbnailSize.large),
          isNull,
        );
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        ThumbnailService.instance.cancelAll();
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        sample.dir.deleteSync(recursive: true);
      }
    },
  );

  testWidgets(
    'hover prewarm and real member records let first stack expand paint decoded images without flash',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1200, 800);
      addTearDown(t.view.reset);

      final sample = createSampleImages(3);
      final files = sample.files;
      final records = [
        for (var i = 0; i < files.length; i++)
          LocalImageRecord(
            path: files[i].path,
            size: files[i].lengthSync(),
            modifiedAt: files[i].lastModifiedSync(),
            metadata: const NaiImageMetadata(width: 1920, height: 1080),
          ),
      ];
      final service = FakeLocalGalleryService(records);
      final stacks = GalleryStacks(
        initial: GalleryStackBook([
          for (final r in records) {'file_path': r.path, 'stack': 's1'},
        ]),
      );
      final container = ProviderContainer(
        overrides: [
          galleryServiceProvider.overrideWith(
            () => FakeGalleryServiceNotifier(service),
          ),
          galleryStacksProvider.overrideWith((ref) => stacks),
          galleryTrashTimelineProvider.overrideWith((ref) async => const []),
          kritaBridgeNotifierProvider.overrideWith(
            (ref) => _TestKritaBridgeNotifier(),
          ),
        ],
      );

      try {
        await container
            .read(localGalleryNotifierProvider.notifier)
            .initialize();
        container
            .read(localGalleryNotifierProvider.notifier)
            .setColumnWidth(200);

        await t.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: GalleryTimelineView(
                  onOpenViewer: (_) {},
                  onContextMenu: (_, __) {},
                  onUseImage: (_) async {},
                  onFavoriteMenu: (_, __) {},
                  onClearFilters: () {},
                ),
              ),
            ),
          ),
        );
        await t.pump();
        await t.pump();

        // 悬停折叠封面：轻量预热所有隐藏成员的缩略图路径缓存与 SQLite 记录
        final coverFinder = find.byWidgetPredicate(
          (w) =>
              w is LocalImageCard &&
              w.stackCover &&
              w.record.path == records.first.path,
        );
        expect(coverFinder, findsOneWidget);
        final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);
        await mouse.moveTo(t.getCenter(coverFinder));
        await t.pump();

        final cache = ThumbnailCacheService.instance;
        final imageCache = PaintingBinding.instance.imageCache;
        await waitFor(
          t,
          () =>
              imageCache.currentSize >= records.length &&
              records.every(
                (r) =>
                    cache.peekVerifiedThumbnailPath(
                      r.path,
                      size: ThumbnailSize.large,
                      originalModifiedAt: r.modifiedAt,
                    ) !=
                    null,
              ),
        );
        for (final r in records) {
          expect(
            cache.peekVerifiedThumbnailPath(
              r.path,
              size: ThumbnailSize.large,
              originalModifiedAt: r.modifiedAt,
            ),
            isNotNull,
            reason: 'hover prewarm should warm ${r.path}',
          );
        }

        // 点击展开：推进一小步让抽屉滑出成员行，验证成员使用真实 modifiedAt/size 且首帧即有已解码图像
        await t.tap(coverFinder);
        await t.pump();
        await t.pump(const Duration(milliseconds: 50));

        for (final r in records) {
          final memberCard = find.descendant(
            of: find.byKey(ValueKey('panel:s1:${r.path}')),
            matching: find.byType(LocalImageCard),
          );
          expect(memberCard, findsOneWidget);
          final widget = t.widget<LocalImageCard>(memberCard);
          expect(widget.record.modifiedAt, r.modifiedAt);
          expect(widget.record.size, r.size);
          final rawImages = t
              .widgetList<RawImage>(
                find.descendant(
                  of: memberCard,
                  matching: find.byType(RawImage),
                ),
              )
              .toList();
          expect(
            rawImages.any((img) => img.image != null),
            isTrue,
            reason:
                'prewarmed drawer member ${r.path} should paint without gray flash',
          );
        }

        // 等动画完全结束，确保无异常且所有成员仍保持已解码状态
        await t.pump(const Duration(milliseconds: 260));
        expect(t.takeException(), isNull);

        // 收起首帧与中途重新展开时，抽屉成员 LocalImageCard 状态应保持同构不重建
        final firstMemberFinder = find.descendant(
          of: find.byKey(ValueKey('panel:s1:${records.first.path}')),
          matching: find.byType(LocalImageCard),
        );
        final memberStateBeforeClose = t.state(firstMemberFinder);
        await t.tap(coverFinder);
        await t.pump();
        await t.pump(const Duration(milliseconds: 40));
        expect(t.state(firstMemberFinder), same(memberStateBeforeClose));
        // 中途再次点击重开，仍复用同一张卡片状态
        await t.tap(coverFinder);
        await t.pump();
        await t.pump(const Duration(milliseconds: 40));
        expect(t.state(firstMemberFinder), same(memberStateBeforeClose));
        expect(t.takeException(), isNull);
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await t.pump(const Duration(seconds: 1));
        ThumbnailService.instance.cancelAll();
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        sample.dir.deleteSync(recursive: true);
      }
    },
  );
}
