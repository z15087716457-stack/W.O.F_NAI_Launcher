import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
// ignore: depend_on_referenced_packages
import 'package:irondash_message_channel/irondash_message_channel.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/services/resource_window_host.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/utils/image_share_sanitizer.dart';
import 'package:nai_launcher/data/models/director/director_tool_type.dart';
import 'package:nai_launcher/data/models/gallery/local_image_record.dart';
import 'package:nai_launcher/data/models/precise_ref/precise_ref_library_entry.dart';
import 'package:nai_launcher/data/models/resources/floating_window_data.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/models/vibe/vibe_library_entry.dart';
import 'package:nai_launcher/data/services/director/pixel_snap_service.dart';
import 'package:nai_launcher/data/services/gallery/gallery_delete_pool_store.dart';
import 'package:nai_launcher/data/services/gallery/gallery_trash_service.dart';
import 'package:nai_launcher/data/services/gallery/unified_gallery_service.dart';
import 'package:nai_launcher/data/services/metadata/unified_metadata_parser.dart';
import 'package:nai_launcher/data/services/precise_ref_library_storage_service.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/canvas_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/director_tools_notifier.dart';
import 'package:nai_launcher/presentation/providers/gallery_category_provider.dart';
import 'package:nai_launcher/presentation/providers/gallery_trash_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/local_gallery_provider.dart';
import 'package:nai_launcher/presentation/providers/precise_ref_library_provider.dart';
import 'package:nai_launcher/presentation/providers/share_image_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/providers/vibe_library_category_provider.dart';
import 'package:nai_launcher/presentation/providers/vibe_library_provider.dart';
import 'package:nai_launcher/presentation/resource_window/resource_window_controller.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/canvas/canvas_feed_layout.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/canvas/canvas_tile_toolbar.dart';
import 'package:nai_launcher/presentation/services/image_clipboard_service.dart';
import 'package:nai_launcher/presentation/ui/refs/refs_contract.dart';
import 'package:nai_launcher/presentation/ui/refs/refs_page.dart';
import 'package:nai_launcher/presentation/ui/resource_window/resource_window_contract.dart';
import 'package:nai_launcher/presentation/ui/tools/tools_director.dart';
import 'package:nai_launcher/presentation/ui/viewer/viewer_contract.dart';
import 'package:nai_launcher/presentation/widgets/common/draggable_memory_image.dart';
import 'package:nai_launcher/presentation/widgets/common/selectable_image_card.dart';
import 'package:nai_launcher/presentation/widgets/gallery/draggable_image_card.dart';
import 'package:nai_launcher/presentation/wiring/floating_resource_drag.dart';
import 'package:nai_launcher/presentation/wiring/generation_operations.dart';
import 'package:nai_launcher/presentation/wiring/image_viewer_gallery.dart';
import 'package:nai_launcher/presentation/wiring/refs_library_wiring.dart';
import 'package:nai_launcher/presentation/wiring/refs_platform.dart';
import 'package:nai_launcher/presentation/wiring/resource_window_backend.dart';
import 'package:nai_launcher/presentation/wiring/tools_director_wiring.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';
// ignore: implementation_imports, depend_on_referenced_packages
import 'package:super_native_extensions/src/native/context.dart';

import '../../helpers/app_logger_test_isolation.dart';
import '../../helpers/fake_local_gallery_service.dart';

class _TempPaths extends PathProviderPlatform {
  _TempPaths(this.path);
  final String path;

  @override
  Future<String?> getTemporaryPath() async => path;
}

class _StubShareSettings extends ShareImageSettingsNotifier {
  _StubShareSettings({bool initialStrip = false})
    : _initialStrip = initialStrip;
  final bool _initialStrip;

  void setStrip(bool value) =>
      state = state.copyWith(stripMetadataForCopyAndDrag: value);

  @override
  ShareImageSettings build() =>
      ShareImageSettings(stripMetadataForCopyAndDrag: _initialStrip);
}

class _MemorySettings extends LocalStorageService {
  final values = <String, Object?>{};

  @override
  T? getSetting<T>(String key, {T? defaultValue}) =>
      values[key] as T? ?? defaultValue;

  @override
  Future<void> setSetting<T>(String key, T value) async {
    values[key] = value;
  }

  @override
  Future<void> deleteSetting(String key) async {
    values.remove(key);
  }
}

class _StubGenerationNotifier extends ImageGenerationNotifier {
  _StubGenerationNotifier(this._initial);
  final List<GeneratedImage> _initial;

  @override
  ImageGenerationState build() => ImageGenerationState(history: _initial);
}

class _StubDirectorNotifier extends DirectorToolsNotifier {
  _StubDirectorNotifier(this._initial);
  final DirectorToolsState _initial;

  @override
  DirectorToolsState build() => _initial;

  @override
  Future<void> init(Uint8List sourceBytes, {String? initialPrompt}) async {}
}

class _StubAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState();
}

class _StubSubscriptionNotifier extends SubscriptionNotifier {
  @override
  SubscriptionState build() => const SubscriptionState.initial();
}

class _StubCanvasPinnedNotifier extends CanvasPinnedNotifier {
  @override
  Set<String> build() => const {};
}

class _StubVibeLibraryNotifier extends VibeLibraryNotifier {
  _StubVibeLibraryNotifier(this._entries);
  final List<VibeLibraryEntry> _entries;

  @override
  VibeLibraryState build() => VibeLibraryState(entries: _entries);

  @override
  Future<void> initialize() async {}

  @override
  Future<void> reload({
    bool showLoading = false,
    bool syncFileSystem = false,
  }) async {}
}

class _StubVibeCategoryNotifier extends VibeLibraryCategoryNotifier {
  @override
  VibeLibraryCategoryState build() => const VibeLibraryCategoryState();
}

class _StubVibeStorage extends VibeLibraryStorageService {
  _StubVibeStorage(this._entries);
  final List<VibeLibraryEntry> _entries;

  @override
  Future<VibeLibraryEntry?> getEntry(
    String id, {
    String? preferredModel,
  }) async => _entries.where((e) => e.id == id).firstOrNull;

  @override
  Future<VibeLibraryEntry?> getEntrySnapshot(String id) => getEntry(id);

  @override
  Future<Uint8List?> getDisplayThumbnail(String id) async =>
      _entries.where((e) => e.id == id).firstOrNull?.thumbnail;
}

class _StubPreciseLibraryNotifier extends PreciseRefLibraryNotifier {
  _StubPreciseLibraryNotifier(this._entries);
  final List<PreciseRefLibraryEntry> _entries;

  @override
  PreciseRefLibraryState build() => PreciseRefLibraryState(entries: _entries);

  @override
  Future<void> initialize() async {}

  @override
  Future<void> reload({bool showLoading = false}) async {}
}

class _StubPreciseStorage extends PreciseRefLibraryStorageService {
  _StubPreciseStorage(this._files);
  final Map<String, File> _files;

  @override
  Future<Uint8List?> readImageBytes(String id) async {
    final file = _files[id];
    if (file == null || !await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  Future<Uint8List?> getDisplayThumbnail(String id) => readImageBytes(id);
}

class _StubRefsPlatform extends RefsPlatform {
  final errors = <Object>[];

  @override
  Future<String> libraryFolder(RefsKind kind) async => 'synthetic-library';

  @override
  void error(BuildContext context, Object error) => errors.add(error);
}

class _StubLocalGalleryNotifier extends LocalGalleryNotifier {
  @override
  LocalGalleryState build() => const LocalGalleryState();

  @override
  Future<void> reloadTimeline() async {}

  @override
  Future<void> clearRecentlyDeleted(List<String> paths) async {}

  @override
  Future<void> refresh({bool scan = true}) async {}
}

class _StubGalleryCategoryNotifier extends GalleryCategoryNotifier {
  @override
  GalleryCategoryState build() => const GalleryCategoryState();

  @override
  Future<void> refresh() async {}
}

class _StubViewerGallery extends ImageViewerGallery {
  _StubViewerGallery(super.ref);
  final deleted = <String>[];

  @override
  Future<bool> delete(String path) async {
    deleted.add(path);
    return true;
  }

  @override
  Future<void> restore(String path) async {}
}

class _ControllableGallery extends FakeLocalGalleryService {
  _ControllableGallery(super.records);
  final softDeleted = <String>{};
  Completer<void>? recordGate;

  @override
  Future<List<LocalImageRecord>> getLibraryRecordsForPaths(
    List<String> paths,
  ) async {
    if (recordGate != null) {
      await recordGate!.future;
    }
    final visible = paths.where((e) => !softDeleted.contains(e)).toList();
    return super.getLibraryRecordsForPaths(visible);
  }
}

class _FakeDragSession extends DragSession {
  final _dragging = ValueNotifier<bool>(true);
  final _completed = ValueNotifier<DropOperation?>(null);
  final _location = ValueNotifier<Offset?>(null);

  @override
  ValueListenable<bool> get dragging => _dragging;

  @override
  ValueListenable<DropOperation?> get dragCompleted => _completed;

  @override
  ValueListenable<Offset?> get lastScreenLocation => _location;

  @override
  Future<List<Object?>?> getLocalData() async => null;

  void finish(DropOperation op) {
    _dragging.value = false;
    _completed.value = op;
  }

  void dispose() {
    _dragging.dispose();
    _completed.dispose();
    _location.dispose();
  }
}

class _MapDataProvider implements PlatformDataProvider {
  _MapDataProvider(this.values);
  final Map<String, dynamic> values;

  @override
  Future<Object?> getData(String format) async => values[format];

  @override
  List<String> getAllFormats() => values.keys.toList();
}

Future<({Uint8List? pngBytes, Uri? fileUri})> _decodeDragItem(
  DragItem item,
) async {
  Uint8List? pngBytes;
  Uri? fileUri;
  final pngFormat = Formats.png.providerFormat;
  final uriFormats = Formats.fileUri.codec.encodingFormats.toSet();

  for (final future in item.data) {
    final encoded = await future;
    final values = {
      for (final rep in encoded.representations)
        rep.format: (rep as dynamic).data,
    };
    final provider = _MapDataProvider(values);
    for (final format in values.keys) {
      if (pngBytes == null && format == pngFormat) {
        final raw = values[format];
        if (raw is Uint8List) pngBytes = raw;
      }
      if (fileUri == null && uriFormats.contains(format)) {
        final decoded = await Formats.fileUri.codec.decode(provider, format);
        if (decoded is Uri) fileUri = decoded;
      }
    }
  }
  return (pngBytes: pngBytes, fileUri: fileUri);
}

Future<Uint8List> _pngWithTextAndStealth({
  required String prompt,
  required int seed,
  int width = 32,
  int height = 160,
}) async {
  final image = img.Image(width: width, height: height, numChannels: 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      image.setPixelRgba(x, y, 110, 150, 210, 255);
    }
  }
  final raw = Uint8List.fromList(img.encodePng(image));
  final comment = jsonEncode({
    'prompt': prompt,
    'uc': 'negative-secret',
    'seed': seed,
    'steps': 28,
    'width': width,
    'height': height,
  });
  return UnifiedMetadataParser.embedMetadata(raw, comment, useStealth: true);
}

Uint8List _syntheticJpeg({int width = 16, int height = 16}) {
  final image = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      image.setPixelRgba(x, y, 200, 120, 80, 255);
    }
  }
  return Uint8List.fromList(img.encodeJpg(image));
}

void _expectFullyStrippedPng(Uint8List bytes) {
  final parsed = UnifiedMetadataParser.parseFromPng(bytes);
  expect(parsed.metadata?.prompt, isNull);
  expect(parsed.metadata?.seed, isNull);
  final decoded = img.decodePng(bytes);
  expect(decoded, isNotNull);
  expect(decoded!.textData, anyOf(isNull, isEmpty));
  expect(decoded.iccProfile, isNull);
}

void _expectMetadataPreserved(
  Uint8List bytes, {
  required String prompt,
  required int seed,
}) {
  final parsed = UnifiedMetadataParser.parseFromPng(bytes);
  expect(parsed.metadata?.prompt, prompt);
  expect(parsed.metadata?.seed, seed);
}

// File I/O completes on the real clock. Its continuations, queued by the
// widget callback, must also get a turn on the test binding's fake clock.
Future<void> _pumpUntil(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 100 && !ready(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
}

Future<void> _waitUntilDeleted(WidgetTester tester, File file) =>
    _pumpUntil(tester, () => !file.existsSync());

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

  setUpAll(AppLoggerTestIsolation.setUp);
  tearDownAll(AppLoggerTestIsolation.tearDown);

  late Directory temp;
  late PathProviderPlatform originalPaths;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    temp = await Directory.systemTemp.createTemp('share-privacy-regression-');
    originalPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TempPaths(temp.path);
  });

  tearDown(() async {
    await ShareTempFileLeaseRegistry.instance.flushCompletedForTest();
    PathProviderPlatform.instance = originalPaths;
    if (await temp.exists()) {
      await temp.delete(recursive: true);
    }
  });

  test(
    'startup cleanup removes only expired owned copies, never active files or unrelated images',
    () async {
      const age = Duration(days: 1);
      final registry = ShareTempFileLeaseRegistry();
      final image = SanitizedShareImage(
        bytes: await _pngWithTextAndStealth(prompt: 'sample', seed: 1),
        fileName: 'sample.png',
        mimeType: 'image/png',
      );
      final expired = await ImageShareSanitizer.writeTempShareFile(image);
      final recent = await ImageShareSanitizer.writeTempShareFile(image);
      final held = await ImageShareSanitizer.writeTempShareFile(image);
      final other = await File(
        p.join(expired.parent.path, 'original.png'),
      ).writeAsBytes(image.bytes);
      for (final file in [expired, held, other]) {
        await file.setLastModified(
          DateTime.now().subtract(const Duration(days: 2)),
        );
      }
      final lease = registry.acquire(held);
      expect(
        await ImageShareSanitizer.cleanupStaleShareTempFiles(
          olderThan: age,
          leaseRegistry: registry,
        ),
        1,
      );
      expect(await expired.exists(), isFalse);
      for (final file in [recent, held, other]) {
        expect(await file.readAsBytes(), orderedEquals(image.bytes));
      }
      lease.release(immediately: true);
    },
  );

  group('A02 (#1): 全入口复制脱敏、隐写清除与原件保护', () {
    testWidgets(
      '工作台 GenerationOperations.copyImage 随隐私开关双清/保留且不改原件，损坏图 fail-closed',
      (tester) async {
        final secretPng = (await tester.runAsync(
          () => _pngWithTextAndStealth(prompt: 'workbench-secret', seed: 1001),
        ))!;
        final origFile = File(p.join(temp.path, 'wb_orig.png'))
          ..writeAsBytesSync(secretPng);

        final writes = <Uint8List>[];
        final settings = _StubShareSettings(initialStrip: true);
        final container = ProviderContainer(
          overrides: [
            shareImageSettingsProvider.overrideWith(() => settings),
            imageClipboardWriterProvider.overrideWithValue(
              (bytes) async => writes.add(bytes),
            ),
            imageGenerationNotifierProvider.overrideWith(
              () => _StubGenerationNotifier([
                GeneratedImage(
                  id: 'wb-1',
                  bytes: secretPng,
                  width: 32,
                  height: 160,
                  filePath: origFile.path,
                ),
                GeneratedImage(
                  id: 'wb-bad',
                  bytes: Uint8List.fromList(const [1, 2, 3, 4]),
                  width: 32,
                  height: 32,
                ),
              ]),
            ),
          ],
        );
        addTearDown(container.dispose);

        late GenerationOperations ops;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Consumer(
                builder: (context, ref, _) {
                  ops = GenerationOperations(ref, context, () => true);
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );

        await tester.runAsync(() => ops.copyImage('wb-1'));
        expect(writes, hasLength(1));
        _expectFullyStrippedPng(writes.last);
        expect(origFile.readAsBytesSync(), orderedEquals(secretPng));

        settings.setStrip(false);
        await tester.runAsync(() => ops.copyImage('wb-1'));
        expect(writes, hasLength(2));
        expect(writes.last, orderedEquals(secretPng));
        _expectMetadataPreserved(
          writes.last,
          prompt: 'workbench-secret',
          seed: 1001,
        );

        settings.setStrip(true);
        Object? badError;
        await tester.runAsync(() async {
          try {
            await ops.copyImage('wb-bad');
          } catch (e) {
            badError = e;
          }
        });
        expect(badError, isA<ImageSanitizeException>());
        expect(writes, hasLength(2));
      },
    );

    testWidgets('导演工具 ToolsDirectorWiring 复制随隐私开关双清/保留且不改原件', (tester) async {
      final secretPng = (await tester.runAsync(
        () => _pngWithTextAndStealth(prompt: 'director-secret', seed: 2002),
      ))!;
      final source = DirectorSource(
        id: 'src-1',
        bytes: secretPng,
        width: 32,
        height: 160,
      );
      final resultImage = GeneratedImage(
        id: 'dir-res-1',
        bytes: secretPng,
        width: 32,
        height: 160,
      );
      final initialDirectorState = DirectorToolsState(
        sources: [source],
        sourceIndex: 0,
        runs: [
          DirectorResultRun(
            source: source,
            tool: DirectorToolType.colorize,
            images: [resultImage],
            prompt: 'director-secret',
            defry: 0,
            emotion: 'neutral',
            pixelOptions: const PixelSnapOptions(),
          ),
        ],
        selectedRunIndex: 0,
      );

      final writes = <Uint8List>[];
      final settings = _StubShareSettings(initialStrip: true);
      final container = ProviderContainer(
        overrides: [
          shareImageSettingsProvider.overrideWith(() => settings),
          imageClipboardWriterProvider.overrideWithValue(
            (bytes) async => writes.add(bytes),
          ),
          localStorageServiceProvider.overrideWithValue(_MemorySettings()),
          authNotifierProvider.overrideWith(_StubAuthNotifier.new),
          subscriptionNotifierProvider.overrideWith(
            _StubSubscriptionNotifier.new,
          ),
          imageGenerationNotifierProvider.overrideWith(
            () => _StubGenerationNotifier(const []),
          ),
          directorToolsNotifierProvider.overrideWith(
            () => _StubDirectorNotifier(initialDirectorState),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ToolsDirectorWiring(
              sourceImage: secretPng,
              writeDraft: (fn) async => fn(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      final page = tester.widget<ToolsDirectorPage>(
        find.byType(ToolsDirectorPage),
      );
      page.actions.onCopy();
      await tester.pump();
      await tester.pump();
      expect(writes, hasLength(1));
      _expectFullyStrippedPng(writes.last);
      expect(resultImage.bytes, orderedEquals(secretPng));

      settings.setStrip(false);
      page.actions.onCopy();
      await tester.pump();
      await tester.pump();
      expect(writes, hasLength(2));
      expect(writes.last, orderedEquals(secretPng));
      _expectMetadataPreserved(
        writes.last,
        prompt: 'director-secret',
        seed: 2002,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets(
      '参考库 Vibe 与 PreciseRef 复制及 refsPlatformProvider.copyImage 随隐私开关双清/保留且不改原件',
      (tester) async {
        final secretVibePng = (await tester.runAsync(
          () => _pngWithTextAndStealth(prompt: 'vibe-secret', seed: 3003),
        ))!;
        final secretPrecisePng = (await tester.runAsync(
          () => _pngWithTextAndStealth(prompt: 'precise-secret', seed: 3004),
        ))!;
        final preciseFile = File(p.join(temp.path, 'precise_orig.png'))
          ..writeAsBytesSync(secretPrecisePng);
        final jpegWithPngExt = _syntheticJpeg();
        final misnamedFile = File(p.join(temp.path, 'misnamed.png'))
          ..writeAsBytesSync(jpegWithPngExt);

        final vibeEntry = VibeLibraryEntry(
          id: 'v1',
          name: 'v1',
          vibeDisplayName: 'v1',
          vibeEncoding: 'enc',
          encodingModel: ImageModels.animeDiffusionV45Full,
          filePath: p.join(temp.path, 'v1.naiv4vibe'),
          createdAt: DateTime(2026),
          rawImageData: secretVibePng,
          thumbnail: secretVibePng,
        );
        final preciseEntry = PreciseRefLibraryEntry(
          id: 'p1',
          name: 'p1',
          imagePath: preciseFile.path,
          createdAt: DateTime(2026),
        );
        final misnamedEntry = PreciseRefLibraryEntry(
          id: 'p2',
          name: 'p2',
          imagePath: misnamedFile.path,
          createdAt: DateTime(2026),
        );

        final writes = <Uint8List>[];
        final settings = _StubShareSettings(initialStrip: true);
        final platform = _StubRefsPlatform();
        final container = ProviderContainer(
          overrides: [
            shareImageSettingsProvider.overrideWith(() => settings),
            imageClipboardWriterProvider.overrideWithValue(
              (bytes) async => writes.add(bytes),
            ),
            localStorageServiceProvider.overrideWithValue(_MemorySettings()),
            vibeLibraryNotifierProvider.overrideWith(
              () => _StubVibeLibraryNotifier([vibeEntry]),
            ),
            vibeLibraryCategoryNotifierProvider.overrideWith(
              _StubVibeCategoryNotifier.new,
            ),
            vibeLibraryStorageServiceProvider.overrideWithValue(
              _StubVibeStorage([vibeEntry]),
            ),
            preciseRefLibraryNotifierProvider.overrideWith(
              () => _StubPreciseLibraryNotifier([preciseEntry, misnamedEntry]),
            ),
            preciseRefLibraryStorageServiceProvider.overrideWithValue(
              _StubPreciseStorage({'p1': preciseFile, 'p2': misnamedFile}),
            ),
            refsPlatformProvider.overrideWithValue(platform),
          ],
        );
        addTearDown(container.dispose);

        await tester.binding.setSurfaceSize(const Size(1400, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // 1) Vibe 库复制
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              locale: Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(body: VibeLibraryWiring()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final vibePage = tester.widget<RefsLibraryPage>(
          find.byType(RefsLibraryPage),
        );
        vibePage.actions.onCopyImage('v1');
        await tester.pumpAndSettle();
        expect(writes, hasLength(1));
        _expectFullyStrippedPng(writes.last);

        settings.setStrip(false);
        vibePage.actions.onCopyImage('v1');
        await tester.pumpAndSettle();
        expect(writes, hasLength(2));
        expect(writes.last, orderedEquals(secretVibePng));
        _expectMetadataPreserved(
          writes.last,
          prompt: 'vibe-secret',
          seed: 3003,
        );

        // 2) 精准参考库复制（含伪 .png 扩展名 JPEG 正常脱敏）
        settings.setStrip(true);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              locale: Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(body: PreciseRefLibraryWiring()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final prPage = tester.widget<RefsLibraryPage>(
          find.byType(RefsLibraryPage),
        );
        prPage.actions.onCopyImage('p1');
        await _pumpUntil(
          tester,
          () => writes.length == 3 || platform.errors.isNotEmpty,
        );
        expect(platform.errors, isEmpty);
        expect(writes, hasLength(3));
        _expectFullyStrippedPng(writes.last);
        expect(preciseFile.readAsBytesSync(), orderedEquals(secretPrecisePng));

        prPage.actions.onCopyImage('p2');
        await _pumpUntil(
          tester,
          () => writes.length == 4 || platform.errors.isNotEmpty,
        );
        expect(writes, hasLength(4));
        expect(img.decodePng(writes.last), isNotNull);
        expect(misnamedFile.readAsBytesSync(), orderedEquals(jpegWithPngExt));
        expect(platform.errors, isEmpty);

        // 3) 默认 refsPlatformProvider.copyImage 同样走脱敏通道
        final defaultPlatformContainer = ProviderContainer(
          overrides: [
            shareImageSettingsProvider.overrideWith(
              () => _StubShareSettings(initialStrip: true),
            ),
            imageClipboardWriterProvider.overrideWithValue(
              (bytes) async => writes.add(bytes),
            ),
          ],
        );
        addTearDown(defaultPlatformContainer.dispose);
        await defaultPlatformContainer
            .read(refsPlatformProvider)
            .copyImage(secretPrecisePng);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 1));
        expect(writes, hasLength(5));
        _expectFullyStrippedPng(writes.last);
      },
    );

    testWidgets('未挂载替身 CanvasEdgeToolbar 与 SelectableImageCard 复制均遵守实时隐私开关', (
      tester,
    ) async {
      final secretPng = (await tester.runAsync(
        () => _pngWithTextAndStealth(prompt: 'unmounted-secret', seed: 4004),
      ))!;
      final writes = <Uint8List>[];
      final settings = _StubShareSettings(initialStrip: true);
      final image = GeneratedImage(
        id: 'edge-1',
        bytes: secretPng,
        width: 32,
        height: 160,
        createdAt: DateTime(2026),
        kind: GeneratedImageKind.completed,
        generationRunId: 1,
      );
      final group = CanvasFeedGroup(
        key: 'run:1',
        runId: 1,
        tiles: [CanvasTileSpec.image(image)],
        requestedCount: 1,
      );

      final container = ProviderContainer(
        overrides: [
          shareImageSettingsProvider.overrideWith(() => settings),
          imageClipboardWriterProvider.overrideWithValue(
            (bytes) async => writes.add(bytes),
          ),
          localStorageServiceProvider.overrideWithValue(_MemorySettings()),
          canvasPinnedNotifierProvider.overrideWith(
            _StubCanvasPinnedNotifier.new,
          ),
        ],
      );
      addTearDown(container.dispose);

      late WidgetRef capturedRef;
      late BuildContext capturedContext;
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
                  capturedRef = ref;
                  capturedContext = context;
                  return CanvasEdgeToolbar(
                    zone: CanvasToolbarZone.bottomEnd,
                    image: image,
                    group: group,
                    focus: null,
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l = AppLocalizations.of(capturedContext)!;
      await tester.tap(find.byTooltip(l.image_copy));
      await tester.pumpAndSettle();
      expect(writes, hasLength(1));
      _expectFullyStrippedPng(writes.last);

      settings.setStrip(false);
      await tester.tap(find.byTooltip(l.image_copy));
      await tester.pumpAndSettle();
      expect(writes, hasLength(2));
      expect(writes.last, orderedEquals(secretPng));

      settings.setStrip(true);
      await tester.runAsync(
        () => SelectableImageCard.copyImageBytesToClipboard(
          capturedContext,
          capturedRef,
          secretPng,
        ),
      );
      expect(writes, hasLength(3));
      _expectFullyStrippedPng(writes.last);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    test('图库 ImageClipboardService.copyFile 隐私开双清、隐私关保留、原件逐字节不变', () async {
      final secretPng = await _pngWithTextAndStealth(
        prompt: 'gallery-copy-secret',
        seed: 5005,
      );
      final orig = await File(
        p.join(temp.path, 'gallery_copy.png'),
      ).writeAsBytes(secretPng);

      final writes = <Uint8List>[];
      var strip = true;
      final service = ImageClipboardService(
        stripMetadata: () => strip,
        write: (bytes) async => writes.add(bytes),
      );

      await service.copyFile(orig.path);
      expect(writes, hasLength(1));
      _expectFullyStrippedPng(writes.last);
      expect(await orig.readAsBytes(), orderedEquals(secretPng));

      strip = false;
      await service.copyFile(orig.path);
      expect(writes, hasLength(2));
      expect(writes.last, orderedEquals(secretPng));
      expect(await orig.readAsBytes(), orderedEquals(secretPng));
    });
  });

  group('A14 (#24): DraggableMemoryImage 拖出脱敏与活跃拖拽保护', () {
    testWidgets('拖拽进行中遭遇 sourceFilePath 更新或卸载不会过早删除临时副本，取消立即清理、投放宽限后清理，原件不变', (
      tester,
    ) async {
      final secretPng = (await tester.runAsync(
        () => _pngWithTextAndStealth(prompt: 'history-drag-secret', seed: 6006),
      ))!;
      final savedOrig = File(p.join(temp.path, 'history_orig.png'))
        ..writeAsBytesSync(secretPng);
      final settings = _StubShareSettings(initialStrip: true);

      final container = ProviderContainer(
        overrides: [shareImageSettingsProvider.overrideWith(() => settings)],
      );
      addTearDown(container.dispose);
      Widget buildWidget({String? sourceFilePath}) {
        return UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: DraggableMemoryImage(
                imageId: 'hist-1',
                imageBytes: secretPng,
                fileName: 'hist_1.png',
                sourceFilePath: sourceFilePath,
                child: const SizedBox(width: 80, height: 80),
              ),
            ),
          ),
        );
      }

      // 1) 拖拽进行中触发 didUpdateWidget(sourceFilePath 回填) 与卸载，文件持续存活；取消后立即清理
      await tester.pumpWidget(buildWidget());
      await tester.pump();
      final drag1 = tester.widget<DragItemWidget>(find.byType(DragItemWidget));
      final session1 = _FakeDragSession();
      addTearDown(session1.dispose);
      final item1 = (await tester.runAsync(
        () async => await drag1.dragItemProvider(
          DragItemRequest(location: Offset.zero, session: session1),
        ),
      ))!;
      final payload1 = (await tester.runAsync(() => _decodeDragItem(item1)))!;
      expect(payload1.pngBytes, isNotNull);
      expect(payload1.fileUri, isNotNull);
      _expectFullyStrippedPng(payload1.pngBytes!);
      final tempFile1 = File.fromUri(payload1.fileUri!);
      expect(tempFile1.existsSync(), isTrue);
      _expectFullyStrippedPng(tempFile1.readAsBytesSync());

      // 自动保存回填 sourceFilePath 替换缓存 + 随后卸载组件：拖拽未结束，不得删除
      await tester.pumpWidget(buildWidget(sourceFilePath: savedOrig.path));
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(tempFile1.existsSync(), isTrue);

      // 取消拖拽 -> 立即清理临时副本，原件完好
      session1.finish(DropOperation.userCancelled);
      await _waitUntilDeleted(tester, tempFile1);
      expect(tempFile1.existsSync(), isFalse);
      expect(savedOrig.readAsBytesSync(), orderedEquals(secretPng));

      // 2) 拖拽投放成功 -> 卸载后宽限期内仍供接收方读取，宽限期满后自动清理
      await tester.pumpWidget(buildWidget(sourceFilePath: savedOrig.path));
      await tester.pump();
      final drag2 = tester.widget<DragItemWidget>(find.byType(DragItemWidget));
      final session2 = _FakeDragSession();
      addTearDown(session2.dispose);
      final item2 = (await tester.runAsync(
        () async => await drag2.dragItemProvider(
          DragItemRequest(location: Offset.zero, session: session2),
        ),
      ))!;
      final payload2 = (await tester.runAsync(() => _decodeDragItem(item2)))!;
      final tempFile2 = File.fromUri(payload2.fileUri!);
      expect(tempFile2.existsSync(), isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      session2.finish(DropOperation.copy);
      await tester.pump();
      // 投放刚完成，接收方仍可读
      expect(tempFile2.existsSync(), isTrue);
      _expectFullyStrippedPng(tempFile2.readAsBytesSync());

      // 推进宽限期后自动删除
      await tester.pump(
        ShareTempFileLeaseRegistry.instance.completedGracePeriod +
            const Duration(seconds: 1),
      );
      await _waitUntilDeleted(tester, tempFile2);
      expect(tempFile2.existsSync(), isFalse);
      expect(savedOrig.readAsBytesSync(), orderedEquals(secretPng));

      // 3) 关闭隐私 -> 直接指向已保存原件 URI，卸载不删原件
      settings.setStrip(false);
      await tester.pumpWidget(buildWidget(sourceFilePath: savedOrig.path));
      await tester.pump();
      final drag3 = tester.widget<DragItemWidget>(find.byType(DragItemWidget));
      final session3 = _FakeDragSession();
      addTearDown(session3.dispose);
      final item3 = (await tester.runAsync(
        () async => await drag3.dragItemProvider(
          DragItemRequest(location: Offset.zero, session: session3),
        ),
      ))!;
      final payload3 = (await tester.runAsync(() => _decodeDragItem(item3)))!;
      expect(File.fromUri(payload3.fileUri!).path, savedOrig.path);
      session3.finish(DropOperation.copy);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(savedOrig.existsSync(), isTrue);
      expect(savedOrig.readAsBytesSync(), orderedEquals(secretPng));
    });
  });

  group('A15 (DND): 图库 DraggableImageCard 与时间线/浮窗包装器拖拽归属清理与内部拖放保真', () {
    for (final entry
        in <String, Widget Function(LocalImageRecord, List<String>)>{
          'DraggableImageCard': (record, selected) => DraggableImageCard(
            record: record,
            selectedPaths: selected,
            child: const SizedBox(width: 80, height: 80),
          ),
          'createDragWrapper': (record, selected) =>
              DraggableImageCard.createDragWrapper(
                record: record,
                selectedPaths: selected,
              )(const SizedBox(width: 80, height: 80)),
          'FloatingResourceDrag.gallery': (record, selected) =>
              FloatingResourceDrag.gallery(
                record: record,
                selectedPaths: selected,
                child: const SizedBox(width: 80, height: 80),
              ),
        }.entries) {
      testWidgets('${entry.key}: 脱敏拖出保留内部拖放协议，进行中卸载不提前删，取消立清、投放宽限后清，关隐私复用原件', (
        tester,
      ) async {
        final secretPng = (await tester.runAsync(
          () =>
              _pngWithTextAndStealth(prompt: 'gallery-dnd-secret', seed: 7007),
        ))!;
        final orig = File(p.join(temp.path, '${entry.key}_orig.png'))
          ..writeAsBytesSync(secretPng);
        final selected = [orig.path, p.join(temp.path, 'second.png')];
        final record = LocalImageRecord(
          path: orig.path,
          size: secretPng.length,
          modifiedAt: DateTime(2026),
        );
        final settings = _StubShareSettings(initialStrip: true);

        final container = ProviderContainer(
          overrides: [shareImageSettingsProvider.overrideWith(() => settings)],
        );
        addTearDown(container.dispose);
        Future<void> mount() async {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                locale: const Locale('zh'),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: Scaffold(body: entry.value(record, selected)),
              ),
            ),
          );
          await tester.pump();
        }

        // A. 脱敏开启 + 拖拽中卸载 + 取消拖拽 -> 立即清理
        await mount();
        final drag1 = tester.widget<DragItemWidget>(
          find.byType(DragItemWidget),
        );
        final session1 = _FakeDragSession();
        addTearDown(session1.dispose);
        final item1 = (await tester.runAsync(
          () async => await drag1.dragItemProvider(
            DragItemRequest(location: Offset.zero, session: session1),
          ),
        ))!;
        expect(item1.localData, {
          'source': 'gallery_internal',
          'path': orig.path,
          'paths': selected,
          'externalPayload': 'gallery_sanitized',
        });
        final payload1 = (await tester.runAsync(() => _decodeDragItem(item1)))!;
        _expectFullyStrippedPng(payload1.pngBytes!);
        final tempFile1 = File.fromUri(payload1.fileUri!);
        expect(tempFile1.path, isNot(orig.path));
        expect(tempFile1.existsSync(), isTrue);
        _expectFullyStrippedPng(tempFile1.readAsBytesSync());

        // 卸载组件但拖拽未结束：文件不得提前删除
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(tempFile1.existsSync(), isTrue);

        // 取消拖拽：立即清理
        session1.finish(DropOperation.userCancelled);
        await _waitUntilDeleted(tester, tempFile1);
        expect(tempFile1.existsSync(), isFalse);
        expect(orig.readAsBytesSync(), orderedEquals(secretPng));

        // B. 脱敏开启 + 成功投放 -> 接收方读完前存在，宽限期后清理
        await mount();
        final drag2 = tester.widget<DragItemWidget>(
          find.byType(DragItemWidget),
        );
        final session2 = _FakeDragSession();
        addTearDown(session2.dispose);
        final item2 = (await tester.runAsync(
          () async => await drag2.dragItemProvider(
            DragItemRequest(location: Offset.zero, session: session2),
          ),
        ))!;
        final payload2 = (await tester.runAsync(() => _decodeDragItem(item2)))!;
        final tempFile2 = File.fromUri(payload2.fileUri!);
        expect(tempFile2.existsSync(), isTrue);

        session2.finish(DropOperation.copy);
        await tester.pump();
        // 接收方在 drop 完成瞬间读取仍可读且脱敏有效
        expect(tempFile2.existsSync(), isTrue);
        _expectFullyStrippedPng(tempFile2.readAsBytesSync());

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(
          ShareTempFileLeaseRegistry.instance.completedGracePeriod +
              const Duration(seconds: 1),
        );
        await _waitUntilDeleted(tester, tempFile2);
        expect(tempFile2.existsSync(), isFalse);
        expect(orig.readAsBytesSync(), orderedEquals(secretPng));

        // C. 脱敏关闭 -> 直接原件 URI，零临时副本，原件完好
        settings.setStrip(false);
        await mount();
        final drag3 = tester.widget<DragItemWidget>(
          find.byType(DragItemWidget),
        );
        final session3 = _FakeDragSession();
        addTearDown(session3.dispose);
        final item3 = (await tester.runAsync(
          () async => await drag3.dragItemProvider(
            DragItemRequest(location: Offset.zero, session: session3),
          ),
        ))!;
        expect(item3.localData, {
          'source': 'gallery_internal',
          'path': orig.path,
          'paths': selected,
        });
        final payload3 = (await tester.runAsync(() => _decodeDragItem(item3)))!;
        expect(File.fromUri(payload3.fileUri!).path, orig.path);
        session3.finish(DropOperation.copy);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(orig.existsSync(), isTrue);
        expect(orig.readAsBytesSync(), orderedEquals(secretPng));

        final shareDir = Directory(p.join(temp.path, 'nai_launcher_share'));
        final remaining = shareDir.existsSync()
            ? shareDir.listSync().whereType<File>().toList()
            : <File>[];
        expect(remaining, isEmpty);
      });
    }
  });

  group('A14b (V2) & A16 (V1): ResourceLibraryBackend 导出缓存与回收站后端只读收口', () {
    test('A14b: exportGallery 支持失败重试、外删重建、在途释放零残留、彻删/软删/关闭清理，且绝不删原件', () async {
      final secretPng = await _pngWithTextAndStealth(
        prompt: 'v2-export-secret',
        seed: 8008,
      );
      final fileA = await File(
        p.join(temp.path, 'v2_a.png'),
      ).writeAsBytes(secretPng);
      final fileB = await File(
        p.join(temp.path, 'v2_b.png'),
      ).writeAsBytes(secretPng);
      final gallery = _ControllableGallery([
        LocalImageRecord(
          path: fileA.path,
          size: secretPng.length,
          modifiedAt: fileA.lastModifiedSync(),
        ),
        LocalImageRecord(
          path: fileB.path,
          size: secretPng.length,
          modifiedAt: fileB.lastModifiedSync(),
        ),
      ]);
      final settings = _StubShareSettings(initialStrip: false);
      var writeAttempts = 0;
      var failNextWrite = false;
      Completer<void>? writeGate;
      final writeStarted = Completer<void>();
      File? lateWrittenFile;

      final container = ProviderContainer(
        overrides: [
          galleryServiceProvider.overrideWith(
            () => FakeGalleryServiceNotifier(gallery),
          ),
          shareImageSettingsProvider.overrideWith(() => settings),
          galleryTrashServiceProvider.overrideWithValue(
            GalleryTrashService(restoreIndex: (_) async {}),
          ),
          localGalleryNotifierProvider.overrideWith(
            _StubLocalGalleryNotifier.new,
          ),
          galleryCategoryNotifierProvider.overrideWith(
            _StubGalleryCategoryNotifier.new,
          ),
          imageViewerGalleryProvider.overrideWith(_StubViewerGallery.new),
          resourceWindowBackendProvider.overrideWith(
            (ref) => ResourceLibraryBackend(
              ref,
              writeExportTempFile: (image) async {
                writeAttempts++;
                if (failNextWrite) {
                  failNextWrite = false;
                  throw const FileSystemException('simulated write failure');
                }
                if (writeGate != null) {
                  writeStarted.complete();
                  await writeGate.future;
                }
                final f = await ImageShareSanitizer.writeTempShareFile(image);
                lateWrittenFile = f;
                return f;
              },
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final backend = container.read(resourceWindowBackendProvider);

      // 1) strip=false 直接返回原件 URI，dispose 绝不删除原件
      final rawUri = await backend.exportGallery(fileB.path);
      expect(File.fromUri(rawUri).path, fileB.path);
      await backend.dispose();
      expect(await fileB.exists(), isTrue);

      // 2) strip=true 失败重试 + 最终脱敏字节验证 + 外删自动重建
      settings.setStrip(true);
      failNextWrite = true;
      await expectLater(
        backend.exportGallery(fileA.path),
        throwsA(isA<FileSystemException>()),
      );
      final uri1 = await backend.exportGallery(fileA.path);
      final temp1 = File.fromUri(uri1);
      expect(writeAttempts, 2);
      expect(await temp1.exists(), isTrue);
      _expectFullyStrippedPng(await temp1.readAsBytes());
      expect(await fileA.readAsBytes(), orderedEquals(secretPng));

      // 外部删除临时副本 -> 再次导出自动重建有效文件
      await temp1.delete();
      expect(await temp1.exists(), isFalse);
      final uri2 = await backend.exportGallery(fileA.path);
      final temp2 = File.fromUri(uri2);
      expect(await temp2.exists(), isTrue);
      expect(temp2.path, isNot(temp1.path));

      // 3) 挂在 galleryRecord 期间遭遇 dispose -> 放行后抛 cancelled 且不生成孤儿文件
      final recordGate = Completer<void>();
      gallery.recordGate = recordGate;
      final writesBeforeRecordRace = writeAttempts;
      final pendingRecord = backend.exportGallery(fileB.path);
      await Future<void>.delayed(Duration.zero);
      await backend.dispose();
      expect(await temp2.exists(), isFalse);
      recordGate.complete();
      gallery.recordGate = null;
      await expectLater(
        pendingRecord,
        throwsA(
          isA<PlatformException>().having((e) => e.code, 'code', 'cancelled'),
        ),
      );
      expect(writeAttempts, writesBeforeRecordRace);

      // 4) 挂在 writeExportTempFile 期间遭遇 dispose -> 落盘后立刻自删，零孤儿残留
      writeGate = Completer<void>();
      lateWrittenFile = null;
      final pendingWrite = backend.exportGallery(fileB.path);
      await writeStarted.future.timeout(const Duration(seconds: 5));
      await backend.dispose();
      writeGate.complete();
      writeGate = null;
      await expectLater(
        pendingWrite,
        throwsA(
          isA<PlatformException>().having((e) => e.code, 'code', 'cancelled'),
        ),
      );
      expect(lateWrittenFile, isNotNull);
      expect(await lateWrittenFile!.exists(), isFalse);
      expect(await fileB.exists(), isTrue);

      // 5) 彻删原件后，已生成的临时导出副本立刻清理
      final uriForPurge = await backend.exportGallery(fileA.path);
      final tempForPurge = File.fromUri(uriForPurge);
      expect(await tempForPurge.exists(), isTrue);
      await const GalleryDeletePoolStore().addAll([fileA.path]);
      await backend.galleryViewer({
        'operation': 'trashPurge',
        'ids': [fileA.path],
      });
      expect(await fileA.exists(), isFalse);
      expect(await tempForPurge.exists(), isFalse);

      // 6) 软删（viewer delete）后，对应临时导出副本立刻清理，原件仍在磁盘
      final uriForSoftDelete = await backend.exportGallery(fileB.path);
      final tempForSoftDelete = File.fromUri(uriForSoftDelete);
      expect(await tempForSoftDelete.exists(), isTrue);
      await backend.galleryViewer({'operation': 'delete', 'id': fileB.path});
      expect(await tempForSoftDelete.exists(), isFalse);
      expect(await fileB.exists(), isTrue);

      // 7) 无关图变更不会过早删除仍在使用的导出副本；关闭最后一个图库窗后清理
      final uriForClose = await backend.exportGallery(fileB.path);
      final tempForClose = File.fromUri(uriForClose);
      expect(await tempForClose.exists(), isTrue);
      backend.windowKinds['win-gallery'] = FloatingResourceKind.gallery;
      backend.changed(FloatingResourceKind.gallery);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(await tempForClose.exists(), isTrue);

      backend.closed('win-gallery');
      for (var i = 0; i < 30 && await tempForClose.exists(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(await tempForClose.exists(), isFalse);
      expect(await fileB.exists(), isTrue);

      await backend.dispose();
    });

    test(
      'A16 (V1): 回收站后端按主图库 readOnlyGalleryActions 严格收口，拦下所有非只读动作、saveVibe、export 与 open',
      () async {
        final secretPng = await _pngWithTextAndStealth(
          prompt: 'trash-v1-secret',
          seed: 9009,
        );
        final trashedFile = await File(
          p.join(temp.path, 'trashed_v1.png'),
        ).writeAsBytes(secretPng);
        final gallery = _ControllableGallery([
          LocalImageRecord(
            path: trashedFile.path,
            size: secretPng.length,
            modifiedAt: trashedFile.lastModifiedSync(),
          ),
        ]);
        final performed = <String>[];
        final container = ProviderContainer(
          overrides: [
            galleryServiceProvider.overrideWith(
              () => FakeGalleryServiceNotifier(gallery),
            ),
            shareImageSettingsProvider.overrideWith(
              () => _StubShareSettings(initialStrip: true),
            ),
            imageViewerGalleryProvider.overrideWith(_StubViewerGallery.new),
          ],
        );
        addTearDown(container.dispose);
        container.read(resourceMainActionsProvider).perform =
            (kind, id, action) async => performed.add('${kind.name}:$action');
        final backend = container.read(resourceWindowBackendProvider);
        addTearDown(backend.dispose);

        gallery.softDeleted.add(trashedFile.path);
        await const GalleryDeletePoolStore().addAll([trashedFile.path]);

        // 1) 白名单 4 项只读动作放行
        for (final allowed in readOnlyGalleryActions) {
          await backend.galleryViewer({
            'operation': 'action',
            'id': trashedFile.path,
            'action': allowed.name,
          });
        }
        expect(
          performed,
          unorderedEquals([
            for (final allowed in readOnlyGalleryActions)
              'gallery:viewer:${allowed.name}',
          ]),
        );
        performed.clear();

        // 2) 非只读查看器动作全部拒绝（含 moveTo/copyTo/reuse/img2img 等）
        for (final forbidden in ViewerAction.values.where(
          (a) => !readOnlyGalleryActions.contains(a),
        )) {
          await expectLater(
            backend.galleryViewer({
              'operation': 'action',
              'id': trashedFile.path,
              'action': forbidden.name,
            }),
            throwsA(
              isA<PlatformException>().having(
                (e) => e.code,
                'code',
                'unsupported',
              ),
            ),
            reason: 'Trash should reject ViewerAction.${forbidden.name}',
          );
        }

        // 3) saveVibe / favorite / setCollection / createCollection / delete / collections / exportGallery / open 全拒绝
        for (final op in [
          {'operation': 'saveVibe', 'id': trashedFile.path, 'index': 0},
          {'operation': 'favorite', 'id': trashedFile.path, 'value': true},
          {
            'operation': 'setCollection',
            'id': trashedFile.path,
            'collectionId': 'c1',
            'member': true,
          },
          {
            'operation': 'createCollection',
            'id': trashedFile.path,
            'name': 'New',
          },
          {'operation': 'delete', 'id': trashedFile.path},
          {'operation': 'collections', 'id': trashedFile.path},
        ]) {
          await expectLater(
            backend.galleryViewer(op),
            throwsA(
              isA<PlatformException>().having(
                (e) => e.code,
                'code',
                'unsupported',
              ),
            ),
          );
        }

        await expectLater(
          backend.exportGallery(trashedFile.path),
          throwsA(
            isA<PlatformException>().having(
              (e) => e.code,
              'code',
              'unsupported',
            ),
          ),
        );
        await expectLater(
          backend.open(FloatingResourceKind.gallery, trashedFile.path),
          throwsA(
            isA<PlatformException>().having(
              (e) => e.code,
              'code',
              'unsupported',
            ),
          ),
        );
        expect(performed, isEmpty);

        // 4) 回收池条目仍允许只读 metadata 与 detail(restore/purge)
        final metadata = await backend.galleryViewer({
          'operation': 'metadata',
          'id': trashedFile.path,
        });
        expect(metadata, isNotNull);
        final detail = await backend.detail(
          FloatingResourceKind.gallery,
          trashedFile.path,
        );
        expect((detail['actions'] as List).map((a) => (a as Map)['id']), [
          'restore',
          'purge',
        ]);
      },
    );

    test('F2: 资源窗真实拖出投放享宽限、取消/未拖出/切Tab立即清理且原件不入租约', () async {
      final secretPng = await _pngWithTextAndStealth(
        prompt: 'rw-drag-grace-secret',
        seed: 9101,
      );
      final fileA = await File(
        p.join(temp.path, 'rw_grace_a.png'),
      ).writeAsBytes(secretPng);
      final fileB = await File(
        p.join(temp.path, 'rw_grace_b.png'),
      ).writeAsBytes(secretPng);
      final gallery = _ControllableGallery([
        LocalImageRecord(
          path: fileA.path,
          size: secretPng.length,
          modifiedAt: fileA.lastModifiedSync(),
        ),
        LocalImageRecord(
          path: fileB.path,
          size: secretPng.length,
          modifiedAt: fileB.lastModifiedSync(),
        ),
      ]);
      final settings = _StubShareSettings(initialStrip: true);
      final registry = ShareTempFileLeaseRegistry(
        completedGracePeriod: const Duration(milliseconds: 60),
      );

      final container = ProviderContainer(
        overrides: [
          galleryServiceProvider.overrideWith(
            () => FakeGalleryServiceNotifier(gallery),
          ),
          shareImageSettingsProvider.overrideWith(() => settings),
          imageViewerGalleryProvider.overrideWith(_StubViewerGallery.new),
          resourceWindowBackendProvider.overrideWith(
            (ref) => ResourceLibraryBackend(ref, exportLeaseRegistry: registry),
          ),
        ],
      );
      addTearDown(container.dispose);
      final backend = container.read(resourceWindowBackendProvider);
      final host = ResourceWindowHost()..backend = backend;
      final controller = ResourceWindowController(
        windowId: 'win-drag',
        kind: FloatingResourceKind.gallery,
        invoke: (method, args) => host.handle(MethodCall(method, args)),
      );
      addTearDown(controller.dispose);
      addTearDown(backend.dispose);

      DragItemWidget dragWidgetFor(String id) {
        final wrapped =
            controller.dragWrap(
                  ResourceItem(id: id, title: id),
                  const SizedBox(),
                )
                as MouseRegion;
        return (wrapped.child as Listener).child as DragItemWidget;
      }

      // 1) 仅预热从未拖出的副本：离开最后一个图库窗（切 Tab）后立刻删除，零残留
      backend.setWindowKind('win-drag', FloatingResourceKind.gallery);
      backend.setWindowKind('win-other', FloatingResourceKind.blocks);
      final unusedUri = await backend.exportGallery(fileA.path);
      final unusedFile = File.fromUri(unusedUri);
      expect(await unusedFile.exists(), isTrue);
      backend.setWindowKind('win-drag', FloatingResourceKind.blocks);
      for (var i = 0; i < 30 && await unusedFile.exists(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(await unusedFile.exists(), isFalse);
      expect(await fileA.exists(), isTrue);

      // 2) 真实拖出投放（DropOperation.copy）：立刻关窗 + dispose 仍在宽限期存活，
      // cleanupStaleShareTempFiles 不误删，宽限期满自动清理，原件完好
      backend.setWindowKind('win-drag', FloatingResourceKind.gallery);
      await controller.prepareExport(fileA.path);
      final dropSession = _FakeDragSession();
      addTearDown(dropSession.dispose);
      final dropItem = await dragWidgetFor(fileA.path).dragItemProvider(
        DragItemRequest(location: Offset.zero, session: dropSession),
      );
      expect(dropItem, isNotNull);
      final dropPayload = await _decodeDragItem(dropItem!);
      final droppedFile = File.fromUri(dropPayload.fileUri!);
      expect(await droppedFile.exists(), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(registry.isHeld(droppedFile.path), isTrue);

      dropSession.finish(DropOperation.copy);
      await Future<void>.delayed(Duration.zero);

      backend.closed('win-drag');
      await backend.dispose();
      expect(await droppedFile.exists(), isTrue);
      expect(registry.hasPendingGraceTimer(droppedFile.path), isTrue);

      final cleanedDuringGrace =
          await ImageShareSanitizer.cleanupStaleShareTempFiles(
            leaseRegistry: registry,
          );
      expect(cleanedDuringGrace, 0);
      expect(await droppedFile.exists(), isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(await droppedFile.exists(), isFalse);
      expect(await fileA.readAsBytes(), orderedEquals(secretPng));

      // 3) 真实拖出后取消（DropOperation.userCancelled）：不给宽限，关窗后立即清理
      DragItemWidget dragWidgetForController(
        ResourceWindowController ctrl,
        String id,
      ) {
        final wrapped =
            ctrl.dragWrap(ResourceItem(id: id, title: id), const SizedBox())
                as MouseRegion;
        return (wrapped.child as Listener).child as DragItemWidget;
      }

      final controllerCancel = ResourceWindowController(
        windowId: 'win-cancel',
        kind: FloatingResourceKind.gallery,
        invoke: (method, args) => host.handle(MethodCall(method, args)),
      );
      addTearDown(controllerCancel.dispose);
      backend.setWindowKind('win-cancel', FloatingResourceKind.gallery);
      await controllerCancel.prepareExport(fileB.path);
      final cancelSession = _FakeDragSession();
      addTearDown(cancelSession.dispose);
      final cancelItem =
          await dragWidgetForController(
            controllerCancel,
            fileB.path,
          ).dragItemProvider(
            DragItemRequest(location: Offset.zero, session: cancelSession),
          );
      final cancelPayload = await _decodeDragItem(cancelItem!);
      final cancelledFile = File.fromUri(cancelPayload.fileUri!);
      await Future<void>.delayed(Duration.zero);
      expect(registry.isHeld(cancelledFile.path), isTrue);

      cancelSession.finish(DropOperation.userCancelled);
      await Future<void>.delayed(Duration.zero);
      expect(registry.hasPendingGraceTimer(cancelledFile.path), isFalse);
      backend.closed('win-cancel');
      for (var i = 0; i < 30 && await cancelledFile.exists(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(await cancelledFile.exists(), isFalse);
      expect(await fileB.readAsBytes(), orderedEquals(secretPng));

      // 4) 拖出进行中窗口被直接关闭（未收到 exportDragEnd）：释放为宽限期，宽限后清理
      final controllerAbrupt = ResourceWindowController(
        windowId: 'win-abrupt',
        kind: FloatingResourceKind.gallery,
        invoke: (method, args) => host.handle(MethodCall(method, args)),
      );
      addTearDown(controllerAbrupt.dispose);
      backend.setWindowKind('win-abrupt', FloatingResourceKind.gallery);
      await controllerAbrupt.prepareExport(fileB.path);
      final abruptSession = _FakeDragSession();
      addTearDown(abruptSession.dispose);
      final abruptItem =
          await dragWidgetForController(
            controllerAbrupt,
            fileB.path,
          ).dragItemProvider(
            DragItemRequest(location: Offset.zero, session: abruptSession),
          );
      final abruptPayload = await _decodeDragItem(abruptItem!);
      final abruptFile = File.fromUri(abruptPayload.fileUri!);
      await Future<void>.delayed(Duration.zero);
      expect(registry.isHeld(abruptFile.path), isTrue);

      backend.closed('win-abrupt');
      await Future<void>.delayed(Duration.zero);
      expect(await abruptFile.exists(), isTrue);
      expect(registry.hasPendingGraceTimer(abruptFile.path), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(await abruptFile.exists(), isFalse);
      expect(await fileB.readAsBytes(), orderedEquals(secretPng));

      // 5) 隐私关闭直返原件 URI：拖出/投放/dispose 均不入租约、不删原件
      settings.setStrip(false);
      final controllerRaw = ResourceWindowController(
        windowId: 'win-raw',
        kind: FloatingResourceKind.gallery,
        invoke: (method, args) => host.handle(MethodCall(method, args)),
      );
      addTearDown(controllerRaw.dispose);
      await controllerRaw.prepareExport(fileB.path);
      final rawSession = _FakeDragSession();
      addTearDown(rawSession.dispose);
      final rawItem = await dragWidgetForController(controllerRaw, fileB.path)
          .dragItemProvider(
            DragItemRequest(location: Offset.zero, session: rawSession),
          );
      final rawPayload = await _decodeDragItem(rawItem!);
      expect(File.fromUri(rawPayload.fileUri!).path, fileB.path);
      rawSession.finish(DropOperation.copy);
      await Future<void>.delayed(Duration.zero);
      expect(registry.isHeld(fileB.path), isFalse);
      await backend.dispose();
      expect(await fileB.readAsBytes(), orderedEquals(secretPng));
    });

    test('F2: exportGallery 在 _isTrashed 异步间隙失效或抛异常时不返回过期 URI 且零孤儿残留', () async {
      final secretPng = await _pngWithTextAndStealth(
        prompt: 'export-trashed-race',
        seed: 9202,
      );
      final fileA = await File(
        p.join(temp.path, 'race_a.png'),
      ).writeAsBytes(secretPng);
      final gallery = _ControllableGallery([
        LocalImageRecord(
          path: fileA.path,
          size: secretPng.length,
          modifiedAt: fileA.lastModifiedSync(),
        ),
      ]);
      final settings = _StubShareSettings(initialStrip: true);
      var throwAfterWrite = false;
      var gateAfterWrite = false;
      var trashCalls = 0;
      int? gateOnCall;
      Completer<void>? trashGate;
      Completer<void>? trashEntered;
      File? lastCreated;

      final container = ProviderContainer(
        overrides: [
          galleryServiceProvider.overrideWith(
            () => FakeGalleryServiceNotifier(gallery),
          ),
          shareImageSettingsProvider.overrideWith(() => settings),
          imageViewerGalleryProvider.overrideWith(_StubViewerGallery.new),
          resourceWindowBackendProvider.overrideWith(
            (ref) => ResourceLibraryBackend(
              ref,
              writeExportTempFile: (image) async {
                final f = await ImageShareSanitizer.writeTempShareFile(image);
                lastCreated = f;
                return f;
              },
              isTrashed: (_) async {
                final call = ++trashCalls;
                if (throwAfterWrite && lastCreated != null) {
                  throwAfterWrite = false;
                  throw const FileSystemException('trash store read failed');
                }
                if (gateAfterWrite && lastCreated != null) {
                  gateAfterWrite = false;
                  trashEntered?.complete();
                  await trashGate!.future;
                } else if (call == gateOnCall) {
                  trashEntered?.complete();
                  await trashGate!.future;
                }
                return false;
              },
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final backend = container.read(resourceWindowBackendProvider);
      addTearDown(backend.dispose);

      // 1) writeExportTempFile 刚写完后查回收站抛异常 -> 自动删除 created，零孤儿
      lastCreated = null;
      throwAfterWrite = true;
      await expectLater(
        backend.exportGallery(fileA.path),
        throwsA(isA<FileSystemException>()),
      );
      expect(lastCreated, isNotNull);
      expect(await lastCreated!.exists(), isFalse);
      expect(await fileA.exists(), isTrue);

      // 2) writeExportTempFile 刚写完后在 await _isTrashed 期间遭遇 dispose -> 核对失效后自删并抛 cancelled
      lastCreated = null;
      gateAfterWrite = true;
      trashGate = Completer<void>();
      trashEntered = Completer<void>();
      final pendingWriteRace = backend.exportGallery(fileA.path);
      await trashEntered.future.timeout(const Duration(seconds: 5));
      expect(lastCreated, isNotNull);
      expect(await lastCreated!.exists(), isTrue);
      await backend.dispose();
      trashGate.complete();
      await expectLater(
        pendingWriteRace,
        throwsA(
          isA<PlatformException>().having((e) => e.code, 'code', 'cancelled'),
        ),
      );
      expect(await lastCreated!.exists(), isFalse);

      // 3) 缓存命中路径：在 await _isTrashed 期间遭遇 dispose -> 不得返回已删文件 URI
      lastCreated = null;
      final cachedUri = await backend.exportGallery(fileA.path);
      final cachedFile = File.fromUri(cachedUri);
      expect(await cachedFile.exists(), isTrue);

      // 缓存命中 _isTrashed 顺序: 1=id, 2=record.path, 3=cache-hit
      trashCalls = 0;
      gateOnCall = 3;
      trashGate = Completer<void>();
      trashEntered = Completer<void>();
      final pendingCacheRace = backend.exportGallery(fileA.path);
      await trashEntered.future.timeout(const Duration(seconds: 5));
      await backend.dispose();
      expect(await cachedFile.exists(), isFalse);
      trashGate.complete();
      await expectLater(
        pendingCacheRace,
        throwsA(
          isA<PlatformException>().having((e) => e.code, 'code', 'cancelled'),
        ),
      );
      expect(await fileA.exists(), isTrue);
    });

    test('F4b: _viewerDeleted 路径键归一化后撤销删除不因分隔符或大小写形态失效', () async {
      final secretPng = await _pngWithTextAndStealth(
        prompt: 'viewer-deleted-key',
        seed: 9303,
      );
      final fileA = await File(
        p.join(temp.path, 'NormCase.png'),
      ).writeAsBytes(secretPng);
      final gallery = _ControllableGallery([
        LocalImageRecord(
          path: fileA.path,
          size: secretPng.length,
          modifiedAt: fileA.lastModifiedSync(),
        ),
      ]);
      final container = ProviderContainer(
        overrides: [
          galleryServiceProvider.overrideWith(
            () => FakeGalleryServiceNotifier(gallery),
          ),
          shareImageSettingsProvider.overrideWith(
            () => _StubShareSettings(initialStrip: true),
          ),
          imageViewerGalleryProvider.overrideWith(_StubViewerGallery.new),
        ],
      );
      addTearDown(container.dispose);
      final backend = container.read(resourceWindowBackendProvider);
      addTearDown(backend.dispose);

      await backend.galleryViewer({'operation': 'delete', 'id': fileA.path});
      final alternate = Platform.isWindows
          ? fileA.path.replaceAll('\\', '/').toLowerCase()
          : '${p.dirname(fileA.path)}/./${p.basename(fileA.path)}';
      await backend.galleryViewer({'operation': 'restore', 'id': alternate});
    });

    testWidgets('F5: SelectableImageCard 悬停不再落盘无人使用的临时 PNG 文件', (tester) async {
      final secretPng = (await tester.runAsync(
        () => _pngWithTextAndStealth(prompt: 'hover-no-disk', seed: 9404),
      ))!;
      final settings = _StubShareSettings(initialStrip: true);
      final container = ProviderContainer(
        overrides: [shareImageSettingsProvider.overrideWith(() => settings)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 120,
                  height: 120,
                  child: SelectableImageCard(
                    imageBytes: secretPng,
                    shareWarmupEnabled: true,
                    isSelected: false,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(gesture.removePointer);
      await gesture.addPointer(location: Offset.zero);
      await tester.pump();
      await gesture.moveTo(tester.getCenter(find.byType(SelectableImageCard)));
      await tester.pump(const Duration(milliseconds: 50));

      final shareDir = Directory(p.join(temp.path, 'nai_launcher_share'));
      final files = shareDir.existsSync()
          ? shareDir.listSync().whereType<File>().toList()
          : <File>[];
      expect(files, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
