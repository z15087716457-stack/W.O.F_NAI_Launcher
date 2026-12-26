import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:nai_launcher/core/constants/model_spec.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/enums/precise_ref_type.dart';
import 'package:nai_launcher/core/services/desktop_app_shutdown_service.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:nai_launcher/presentation/providers/generation/generation_params_notifier.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/app_logger_test_isolation.dart';

class _IsolatedPathProvider extends PathProviderPlatform {
  _IsolatedPathProvider(this.rootPath);

  final String rootPath;

  @override
  Future<String?> getApplicationSupportPath() async =>
      p.join(rootPath, 'support');

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      p.join(rootPath, 'documents');
}

class _DelayedGenerationStateStorage extends VibeLibraryStorageService {
  _DelayedGenerationStateStorage({this.loadGate});

  Completer<void>? loadGate;

  @override
  Future<String?> loadGenerationStateJson() async {
    final gate = loadGate;
    if (gate != null) {
      await gate.future;
    }
    return super.loadGenerationStateJson();
  }
}

Uint8List _syntheticPngBytes(int tag) => Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  tag & 0xFF,
  (tag >> 8) & 0xFF,
  0x11,
  0x22,
  0x33,
  0x44,
  0x55,
  0x66,
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempRoot;
  late PathProviderPlatform previousPaths;

  setUpAll(AppLoggerTestIsolation.setUp);
  tearDownAll(AppLoggerTestIsolation.tearDown);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempRoot = await Directory.systemTemp.createTemp(
      'generation_state_persistence_test_',
    );
    previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _IsolatedPathProvider(tempRoot.path);
    final hiveDir = await Directory(
      p.join(tempRoot.path, 'hive'),
    ).create(recursive: true);
    Hive.init(hiveDir.path);
    await Hive.openBox(StorageKeys.settingsBox);
    await Hive.openBox(StorageKeys.historyBox);
  });

  tearDown(() async {
    await Hive.close();
    PathProviderPlatform.instance = previousPaths;
    if (await tempRoot.exists()) {
      try {
        await tempRoot.delete(recursive: true);
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        if (await tempRoot.exists()) {
          await tempRoot.delete(recursive: true);
        }
      }
    }
  });

  File stateFile() => File(
    p.join(
      tempRoot.path,
      'support',
      'generation_state',
      'generation_state.json',
    ),
  );

  Directory stateDir() =>
      Directory(p.join(tempRoot.path, 'support', 'generation_state'));

  ProviderContainer createContainer([VibeLibraryStorageService? storage]) {
    final container = ProviderContainer(
      overrides: [
        vibeLibraryStorageServiceProvider.overrideWithValue(
          storage ?? VibeLibraryStorageService(),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  group('Issue #12 · corrupt recovery, atomic write & close flush', () {
    test(
      'corrupt JSON is quarantined with exact copy and subsequent saves succeed',
      () async {
        const corruptContent = '{"vibeReferences":[';
        final file = stateFile();
        await file.parent.create(recursive: true);
        await file.writeAsString(corruptContent);

        final container = createContainer();
        final notifier = container.read(
          generationParamsNotifierProvider.notifier,
        );

        await notifier.restoreGenerationState();

        final report = notifier.lastGenerationStateRestoreReport;
        expect(report, isNotNull);
        expect(report!.hadCorruption, isTrue);
        expect(report.corruptBackupPath, isNotNull);

        final backupFile = File(report.corruptBackupPath!);
        expect(await backupFile.exists(), isTrue);
        expect(backupFile.parent.path, stateDir().path);
        expect(await backupFile.readAsString(), corruptContent);

        notifier.setVibeReferences([
          const VibeReference(
            displayName: 'recovered-vibe',
            vibeEncoding: 'Zg==',
            strength: 0.75,
          ),
        ]);
        await notifier.saveGenerationState();

        expect(await file.exists(), isTrue);
        expect(await file.readAsString(), contains('recovered-vibe'));
        expect(await backupFile.readAsString(), corruptContent);
        expect(
          stateDir().listSync().where((e) => e.path.endsWith('.tmp')),
          isEmpty,
        );

        // Reload in a brand-new container to verify persisted recovery.
        final reloaded = createContainer();
        final reloadedNotifier = reloaded.read(
          generationParamsNotifierProvider.notifier,
        );
        await reloadedNotifier.restoreGenerationState();
        final restoredState = reloaded.read(generationParamsNotifierProvider);
        expect(restoredState.vibeReferencesV4, hasLength(1));
        expect(
          restoredState.vibeReferencesV4.single.displayName,
          'recovered-vibe',
        );
        expect(restoredState.vibeReferencesV4.single.strength, 0.75);
        expect(reloadedNotifier.lastGenerationStateRestoreReport, isNull);
      },
    );

    test(
      'invalid UTF-8 and non-object JSON are quarantined without resurrecting legacy prefs',
      () async {
        SharedPreferences.setMockInitialValues({
          'generation_state': jsonEncode({
            'vibeReferences': [
              {'displayName': 'stale-legacy', 'vibeEncoding': 'b2xk'},
            ],
          }),
        });
        final invalidUtf8 = Uint8List.fromList([0xFF, 0xFE, 0x00, 0x80]);
        final file = stateFile();
        await file.parent.create(recursive: true);
        await file.writeAsBytes(invalidUtf8);

        final container = createContainer();
        final notifier = container.read(
          generationParamsNotifierProvider.notifier,
        );
        await notifier.restoreGenerationState();

        final report = notifier.lastGenerationStateRestoreReport;
        expect(report?.hadCorruption, isTrue);
        expect(report?.corruptBackupPath, isNotNull);
        expect(
          await File(report!.corruptBackupPath!).readAsBytes(),
          invalidUtf8,
        );
        expect(
          container.read(generationParamsNotifierProvider).vibeReferencesV4,
          isEmpty,
        );

        // Non-object JSON root is also quarantined and unblocked.
        await file.writeAsString('[]');
        final second = createContainer();
        final secondNotifier = second.read(
          generationParamsNotifierProvider.notifier,
        );
        await secondNotifier.restoreGenerationState();
        final secondReport = secondNotifier.lastGenerationStateRestoreReport;
        expect(secondReport?.hadCorruption, isTrue);
        expect(
          await File(secondReport!.corruptBackupPath!).readAsString(),
          '[]',
        );

        secondNotifier.addVibeReference(
          const VibeReference(
            displayName: 'fresh-after-array',
            vibeEncoding: 'YQ==',
          ),
        );
        await secondNotifier.saveGenerationState();
        expect(await file.readAsString(), contains('fresh-after-array'));
      },
    );

    test(
      'a malformed reference keeps healthy siblings and an exact recovery file',
      () async {
        final file = stateFile();
        await file.parent.create(recursive: true);
        final original = jsonEncode({
          'vibeReferences': [
            {'displayName': 'intact', 'vibeEncoding': 'abc='},
          ],
          'preciseReferences': [
            {'imageBase64': '%%%not-base64%%%'},
            {'imageBase64': base64Encode(_syntheticPngBytes(123))},
          ],
        });
        await file.writeAsString(original);
        final container = createContainer();
        final notifier = container.read(
          generationParamsNotifierProvider.notifier,
        );
        await notifier.restoreGenerationState();
        await notifier.saveGenerationState();
        final report = notifier.lastGenerationStateRestoreReport;
        expect(await File(report!.corruptBackupPath!).readAsString(), original);
        final restored = container.read(generationParamsNotifierProvider);
        expect(restored.vibeReferencesV4.single.displayName, 'intact');
        expect(
          restored.preciseReferences.single.image,
          _syntheticPngBytes(123),
        );
        expect(await file.readAsString(), isNot(contains('not-base64')));
      },
    );

    test(
      'corrupt legacy SharedPreferences payload is backed up and cleared',
      () async {
        const badLegacy = '{"preciseReferences":"not-a-list"}';
        SharedPreferences.setMockInitialValues({'generation_state': badLegacy});

        final container = createContainer();
        final notifier = container.read(
          generationParamsNotifierProvider.notifier,
        );
        await notifier.restoreGenerationState();

        final report = notifier.lastGenerationStateRestoreReport;
        expect(report?.hadCorruption, isTrue);
        expect(report?.corruptBackupPath, isNotNull);
        expect(
          await File(report!.corruptBackupPath!).readAsString(),
          badLegacy,
        );

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.containsKey('generation_state'), isFalse);

        notifier.setVibeReferences([
          const VibeReference(
            displayName: 'after-legacy',
            vibeEncoding: 'Yg==',
          ),
        ]);
        await notifier.saveGenerationState();
        expect(await stateFile().readAsString(), contains('after-legacy'));
      },
    );

    test(
      'failed writes stay dirty, warn, and retry without a stale preference',
      () async {
        final store = VibeLibraryStorageService();
        final notifier = createContainer(
          store,
        ).read(generationParamsNotifierProvider.notifier);
        await notifier.restoreGenerationState();
        final blocked = await Directory(
          stateFile().path,
        ).create(recursive: true);
        notifier.setVibeReferences([
          const VibeReference(displayName: 'retry-me', vibeEncoding: 'YQ=='),
        ]);
        await notifier.saveGenerationState();
        expect(notifier.referenceStorageFailed.value, isTrue);
        expect(
          (await SharedPreferences.getInstance()).containsKey(
            'generation_state',
          ),
          isFalse,
        );
        await blocked.delete();
        await notifier.flushPendingGenerationState();
        expect(notifier.referenceStorageFailed.value, isFalse);
        expect(await stateFile().readAsString(), contains('retry-me'));
      },
    );

    test(
      'atomic file save removes legacy SharedPreferences and leaves no temp files',
      () async {
        SharedPreferences.setMockInitialValues({
          'generation_state': '{"vibeReferences":[]}',
        });
        final storage = VibeLibraryStorageService();

        await Future.wait([
          storage.saveGenerationStateJson(
            '{"vibeReferences":[{"displayName":"first"}]}',
          ),
          storage.saveGenerationStateJson(
            '{"vibeReferences":[{"displayName":"second"}]}',
          ),
        ]);

        final disk = await stateFile().readAsString();
        expect(disk, contains('"second"'));
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.containsKey('generation_state'), isFalse);
        expect(
          stateDir().listSync().where((e) => e.path.endsWith('.tmp')),
          isEmpty,
        );
      },
    );

    test(
      'immediate disposal after debounced slider edits flushes latest values to disk',
      () async {
        final container = ProviderContainer(
          overrides: [
            vibeLibraryStorageServiceProvider.overrideWithValue(
              VibeLibraryStorageService(),
            ),
          ],
        );
        final notifier = container.read(
          generationParamsNotifierProvider.notifier,
        );
        notifier.setVibeReferences([
          const VibeReference(
            displayName: 'saved',
            vibeEncoding: 'Zg==',
            strength: 0.2,
          ),
        ]);
        notifier.addPreciseReference(
          _syntheticPngBytes(42),
          type: PreciseRefType.style,
          strength: 0.5,
        );
        await notifier.saveGenerationState();
        expect(await stateFile().readAsString(), contains('"strength":0.2'));

        // Debounced edits followed by immediate disposal (0 ms wait).
        notifier.updateVibeReference(0, strength: 0.9);
        notifier.updatePreciseReference(0, strength: 1.4);
        container.dispose();

        // Already flushed synchronously before dispose returned.
        final persisted = await stateFile().readAsString();
        expect(persisted, contains('"strength":0.9'));
        expect(persisted, contains('"strength":1.4'));
        expect(
          stateDir().listSync().where((e) => e.path.endsWith('.tmp')),
          isEmpty,
        );

        final reloaded = createContainer();
        await reloaded
            .read(generationParamsNotifierProvider.notifier)
            .restoreGenerationState();
        final state = reloaded.read(generationParamsNotifierProvider);
        expect(state.vibeReferencesV4.single.strength, 0.9);
        expect(state.preciseReferences.single.strength, 1.4);
      },
    );

    test(
      'DesktopAppShutdownService cleanup flushes debounced edits before exit',
      () async {
        final container = createContainer();
        final notifier = container.read(
          generationParamsNotifierProvider.notifier,
        );
        notifier.setVibeReferences([
          const VibeReference(
            displayName: 'shutdown-vibe',
            vibeEncoding: 'Zg==',
            strength: 0.3,
          ),
        ]);
        await notifier.saveGenerationState();

        notifier.updateVibeReference(0, strength: 0.85);
        await DesktopAppShutdownService.prepareBackgroundShutdown();

        expect(await stateFile().readAsString(), contains('"strength":0.85'));
      },
    );
  });

  group('Issue #119 · async restore race, limits & no clear resurrection', () {
    Future<void> seedSavedReferences({
      required int preciseCount,
      required int vibeCount,
      bool normalizeVibeStrength = true,
    }) async {
      final container = createContainer();
      final notifier = container.read(
        generationParamsNotifierProvider.notifier,
      );
      await notifier.restoreGenerationState();
      // Each race starts from exactly the requested fixture, even after a
      // previous step deliberately saved a different reference.
      notifier.clearPreciseReferences();
      notifier.clearVibeReferences();
      for (var i = 0; i < preciseCount; i++) {
        notifier.addPreciseReference(
          _syntheticPngBytes(100 + i),
          type: PreciseRefType.characterAndStyle,
        );
      }
      for (var i = 0; i < vibeCount; i++) {
        notifier.addVibeReference(
          VibeReference(
            displayName: 'SavedVibe_$i',
            vibeEncoding: 'saved-encoding-$i',
            sourceType: VibeSourceType.naiv4vibe,
          ),
        );
      }
      notifier.setNormalizeVibeStrength(normalizeVibeStrength);
      await notifier.saveGenerationState();
    }

    test(
      'adding references during delayed full restore keeps new edits within max limits and reports omitted items',
      () async {
        await seedSavedReferences(
          preciseCount: ModelSpec.maxPreciseReferences,
          vibeCount: GenerationParamsNotifier.maxVibeReferences,
        );

        final gate = Completer<void>();
        final container = createContainer(
          _DelayedGenerationStateStorage(loadGate: gate),
        );
        final notifier = container.read(
          generationParamsNotifierProvider.notifier,
        );
        final restoreFuture = notifier.restoreGenerationState();

        final newPreciseBytes = _syntheticPngBytes(999);
        notifier.addPreciseReference(
          newPreciseBytes,
          type: PreciseRefType.style,
        );
        notifier.addVibeReference(
          const VibeReference(
            displayName: 'UserNewVibeDuringRestore',
            vibeEncoding: 'new-vibe-encoding-999',
            sourceType: VibeSourceType.naiv4vibe,
          ),
        );

        gate.complete();
        await restoreFuture;
        await notifier.saveGenerationState();

        final state = container.read(generationParamsNotifierProvider);
        expect(
          state.preciseReferences,
          hasLength(ModelSpec.maxPreciseReferences),
        );
        expect(state.preciseReferences.last.image, newPreciseBytes);
        expect(
          state.vibeReferencesV4,
          hasLength(GenerationParamsNotifier.maxVibeReferences),
        );
        expect(
          state.vibeReferencesV4.map((v) => v.displayName),
          contains('UserNewVibeDuringRestore'),
        );

        final report = notifier.lastGenerationStateRestoreReport;
        expect(report, isNotNull);
        expect(report!.hadCapacityConflict, isTrue);
        expect(report.omittedVibeNames, ['SavedVibe_15']);
        expect(report.omittedPreciseReferenceCount, 1);

        // Reload from disk and verify limits and new items persisted cleanly.
        final reloaded = createContainer();
        await reloaded
            .read(generationParamsNotifierProvider.notifier)
            .restoreGenerationState();
        final reloadedState = reloaded.read(generationParamsNotifierProvider);
        expect(
          reloadedState.preciseReferences,
          hasLength(ModelSpec.maxPreciseReferences),
        );
        expect(reloadedState.preciseReferences.last.image, newPreciseBytes);
        expect(
          reloadedState.vibeReferencesV4,
          hasLength(GenerationParamsNotifier.maxVibeReferences),
        );
        expect(
          reloadedState.vibeReferencesV4.map((v) => v.displayName),
          contains('UserNewVibeDuringRestore'),
        );
      },
    );

    test(
      'clear, clear-then-add, and duplicate edits during delayed restore do not resurrect or duplicate old items',
      () async {
        await seedSavedReferences(
          preciseCount: 2,
          vibeCount: 2,
          normalizeVibeStrength: false,
        );

        // 1. Explicit clear + toggle normalize during delayed restore.
        final clearGate = Completer<void>();
        final clearContainer = createContainer(
          _DelayedGenerationStateStorage(loadGate: clearGate),
        );
        final clearNotifier = clearContainer.read(
          generationParamsNotifierProvider.notifier,
        );
        final clearRestore = clearNotifier.restoreGenerationState();
        clearNotifier.clearVibeReferences();
        clearNotifier.clearPreciseReferences();
        clearNotifier.setNormalizeVibeStrength(true);
        clearGate.complete();
        await clearRestore;
        await clearNotifier.saveGenerationState();

        final afterClear = clearContainer.read(
          generationParamsNotifierProvider,
        );
        expect(afterClear.vibeReferencesV4, isEmpty);
        expect(afterClear.preciseReferences, isEmpty);
        expect(afterClear.normalizeVibeStrength, isTrue);

        // Verify persisted disk state also stays empty on reload.
        final verifyClear = createContainer();
        await verifyClear
            .read(generationParamsNotifierProvider.notifier)
            .restoreGenerationState();
        expect(
          verifyClear.read(generationParamsNotifierProvider).vibeReferencesV4,
          isEmpty,
        );
        expect(
          verifyClear.read(generationParamsNotifierProvider).preciseReferences,
          isEmpty,
        );

        // 2. Re-seed, then clear + add fresh vibe during delayed restore.
        await seedSavedReferences(preciseCount: 1, vibeCount: 2);
        final replaceGate = Completer<void>();
        final replaceContainer = createContainer(
          _DelayedGenerationStateStorage(loadGate: replaceGate),
        );
        final replaceNotifier = replaceContainer.read(
          generationParamsNotifierProvider.notifier,
        );
        final replaceRestore = replaceNotifier.restoreGenerationState();
        replaceNotifier.clearVibeReferences();
        replaceNotifier.addVibeReference(
          const VibeReference(
            displayName: 'OnlyFresh',
            vibeEncoding: 'fresh-only',
            sourceType: VibeSourceType.naiv4vibe,
          ),
        );
        replaceGate.complete();
        await replaceRestore;
        await replaceNotifier.saveGenerationState();
        expect(
          replaceContainer
              .read(generationParamsNotifierProvider)
              .vibeReferencesV4
              .map((v) => v.displayName),
          ['OnlyFresh'],
        );

        // 3. Re-seed, then add duplicate vibe with updated strength during delayed restore.
        await seedSavedReferences(preciseCount: 1, vibeCount: 2);
        final dupGate = Completer<void>();
        final dupContainer = createContainer(
          _DelayedGenerationStateStorage(loadGate: dupGate),
        );
        final dupNotifier = dupContainer.read(
          generationParamsNotifierProvider.notifier,
        );
        final dupRestore = dupNotifier.restoreGenerationState();
        dupNotifier.addVibeReference(
          const VibeReference(
            displayName: 'SavedVibe_0',
            vibeEncoding: 'saved-encoding-0',
            strength: 0.91,
            sourceType: VibeSourceType.naiv4vibe,
          ),
        );
        dupGate.complete();
        await dupRestore;
        await dupNotifier.saveGenerationState();

        final dupVibes = dupContainer
            .read(generationParamsNotifierProvider)
            .vibeReferencesV4;
        expect(dupVibes, hasLength(2));
        final updatedVibe = dupVibes.singleWhere(
          (v) => v.vibeEncoding == 'saved-encoding-0',
        );
        expect(updatedVibe.strength, 0.91);
      },
    );

    test(
      'over-limit legacy archive on disk is clamped on restore and save',
      () async {
        final file = stateFile();
        await file.parent.create(recursive: true);
        await file.writeAsString(
          jsonEncode({
            'vibeReferences': [
              for (var i = 0; i < 18; i++)
                {
                  'displayName': 'LegacyVibe_$i',
                  'vibeEncoding': 'enc-$i',
                  'sourceType': VibeSourceType.naiv4vibe.name,
                },
            ],
            'preciseReferences': [
              for (var i = 0; i < 18; i++)
                {
                  'type': 'style',
                  'imageBase64': base64Encode(_syntheticPngBytes(300 + i)),
                },
            ],
            'normalizeVibeStrength': true,
          }),
        );

        final container = createContainer();
        final notifier = container.read(
          generationParamsNotifierProvider.notifier,
        );
        await notifier.restoreGenerationState();
        await notifier.saveGenerationState();

        final state = container.read(generationParamsNotifierProvider);
        expect(
          state.vibeReferencesV4,
          hasLength(GenerationParamsNotifier.maxVibeReferences),
        );
        expect(
          state.preciseReferences,
          hasLength(ModelSpec.maxPreciseReferences),
        );
        final report = notifier.lastGenerationStateRestoreReport;
        expect(report?.omittedVibeNames, ['LegacyVibe_16', 'LegacyVibe_17']);
        expect(report?.omittedPreciseReferenceCount, 2);
        final original =
            jsonDecode(await File(report!.overflowBackupPath!).readAsString())
                as Map;
        expect(original['vibeReferences'], hasLength(18));
        expect(original['preciseReferences'], hasLength(18));

        final savedMap = jsonDecode(await file.readAsString()) as Map;
        expect(
          savedMap['vibeReferences'] as List,
          hasLength(GenerationParamsNotifier.maxVibeReferences),
        );
        expect(
          savedMap['preciseReferences'] as List,
          hasLength(ModelSpec.maxPreciseReferences),
        );
      },
    );
  });
}
