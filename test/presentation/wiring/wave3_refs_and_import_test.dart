import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/enums/precise_ref_type.dart';
import 'package:nai_launcher/core/enums/quality_tag_preset.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/utils/vibe_file_parser.dart';
import 'package:nai_launcher/data/repositories/character_prompt_repository.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/precise_ref/precise_ref_library_entry.dart';
import 'package:nai_launcher/data/models/vibe/vibe_library_entry.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/services/precise_ref_library_storage_service.dart';
import 'package:nai_launcher/data/services/vibe_import_service.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:nai_launcher/presentation/providers/generation/generation_params_notifier.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/precise_ref_library_provider.dart';
import 'package:nai_launcher/presentation/providers/vibe_library_provider.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_contract.dart';
import 'package:nai_launcher/presentation/ui/refs/refs_contract.dart';
import 'package:nai_launcher/presentation/utils/dropped_file_reader.dart';
import 'package:nai_launcher/presentation/utils/metadata_import_coordinator.dart';
import 'package:nai_launcher/presentation/wiring/generation_backend.dart';
import 'package:nai_launcher/presentation/wiring/generation_reference_identity.dart';
import 'package:nai_launcher/presentation/wiring/generation_reference_imports.dart';
import 'package:nai_launcher/presentation/wiring/generation_references.dart';
import 'package:nai_launcher/presentation/wiring/refs_exporter.dart';
import 'package:nai_launcher/presentation/wiring/refs_generation_target.dart';
import 'package:nai_launcher/presentation/wiring/refs_import_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/krita/agent_bridge_draft_test.dart'
    show MemoryCharacters, MemoryDraftSettings, OfflineAuth;
import 'generation_backend_test.dart' show MemoryGenerationPlatform;
import 'generation_reference_imports_test.dart' show ImportStorage;

Uint8List _pngBytes({int width = 8, int height = 8, int r = 40}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(r, 80, 140));
  return Uint8List.fromList(img.encodePng(image));
}

class _MemoryImportRepository implements VibeLibraryImportRepository {
  final entries = <VibeLibraryEntry>[];

  @override
  Future<List<VibeLibraryEntry>> getAllEntries() async => entries;

  @override
  Future<VibeLibraryEntry?> findEntryByName(String name) async => entries
      .where((e) => e.name.toLowerCase() == name.toLowerCase())
      .firstOrNull;

  @override
  Future<VibeLibraryEntry> saveEntry(VibeLibraryEntry entry) async {
    entries.removeWhere((e) => e.id == entry.id);
    entries.add(entry);
    return entry;
  }

  @override
  Future<VibeLibraryEntry> saveBundleEntry(
    List<VibeReference> vibes, {
    required String name,
    String? categoryId,
    List<String>? tags,
    VibeLibraryEntry? replaceEntry,
  }) async {
    var entry = VibeLibraryEntry.fromVibeReference(
      name: name,
      vibeData: vibes.first,
      categoryId: categoryId,
      tags: tags,
    );
    if (replaceEntry != null) entry = entry.copyWith(id: replaceEntry.id);
    return saveEntry(entry);
  }
}

class _FakeBackup extends RefsDraftBackup {
  @override
  Future<void> save(String snapshot) async {}
}

class _FakeVibeStorage extends VibeLibraryStorageService {
  final entries = <String, VibeLibraryEntry>{};

  @override
  Future<VibeLibraryEntry?> getEntry(
    String id, {
    String? preferredModel,
  }) async => entries[id];

  @override
  Future<String?> loadGenerationStateJson() async => null;

  @override
  Future<void> saveGenerationStateJson(String jsonString) async {}

  @override
  bool trySaveGenerationStateJsonSync(String jsonString) => true;
}

class _FakeVibeLibrary extends VibeLibraryNotifier {
  @override
  VibeLibraryState build() => const VibeLibraryState();

  @override
  Future<VibeLibraryEntry?> recordUsage(String id) async => null;
}

class _FakePreciseStorage extends PreciseRefLibraryStorageService {
  final images = <String, Uint8List>{};

  @override
  Future<Uint8List?> readImageBytes(String id) async => images[id];
}

class _FakePreciseLibrary extends PreciseRefLibraryNotifier {
  @override
  PreciseRefLibraryState build() => const PreciseRefLibraryState();

  @override
  Future<PreciseRefLibraryEntry?> recordUsage(String id) async => null;
}

class _SwitchableAuth extends AuthNotifier {
  @override
  AuthState build() =>
      const AuthState(status: AuthStatus.authenticated, accountId: 'acc-1');

  void setAccount(String id) {
    state = AuthState(status: AuthStatus.authenticated, accountId: id);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory hiveDir;

  setUpAll(() async {
    hiveDir = await Directory.systemTemp.createTemp('wave3_refs_test_');
    Hive.init(hiveDir.path);
    await Hive.openBox(StorageKeys.settingsBox);
    await Hive.openBox(StorageKeys.historyBox);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Hive.box(StorageKeys.settingsBox).clear();
    await Hive.box(StorageKeys.historyBox).clear();
  });

  tearDownAll(() async {
    await Hive.close();
    if (await hiveDir.exists()) {
      await hiveDir.delete(recursive: true);
    }
  });

  group('B15 manual vibe encoding resilience', () {
    test(
      'editing unrelated prompt still applies completed encoding; swapping vibe rejects stale writeback',
      () async {
        final started = Completer<void>();
        final release = Completer<String?>();
        final container = ProviderContainer(
          overrides: [
            localStorageServiceProvider.overrideWithValue(
              MemoryDraftSettings(),
            ),
            vibeLibraryStorageServiceProvider.overrideWithValue(
              ImportStorage(),
            ),
            characterPromptRepositoryProvider.overrideWithValue(
              MemoryCharacters(),
            ),
            authNotifierProvider.overrideWith(OfflineAuth.new),
            generationPlatformProvider.overrideWithValue(
              MemoryGenerationPlatform(),
            ),
            generationVibeEncoderProvider.overrideWithValue((
              vibe,
              model,
            ) async {
              if (!started.isCompleted) started.complete();
              return release.future;
            }),
          ],
        );
        addTearDown(container.dispose);

        final params = container.read(
          generationParamsNotifierProvider.notifier,
        );
        params.updateModel(ImageModels.animeDiffusionV45Full);
        params.setVibeReferences([
          VibeReference(
            displayName: 'v',
            vibeEncoding: '',
            rawImageData: _pngBytes(r: 12),
          ),
        ]);
        final identity = container.read(generationReferenceIdentityProvider)
          ..sync(container.read(generationParamsNotifierProvider));
        final id = identity.vibes.single;

        final run = container
            .read(generationReferenceImportsProvider)
            .encode(id, confirm: (_) async => true);
        await started.future;
        params.updatePromptImmediately('unrelated prompt edit');
        release.complete('encoded-ok');
        await run;

        final stateAfter = container.read(generationParamsNotifierProvider);
        expect(stateAfter.prompt, 'unrelated prompt edit');
        expect(stateAfter.vibeReferencesV4.single.vibeEncoding, 'encoded-ok');

        // Now swap reference while encoding is in flight: stale result must NOT backfill.
        final started2 = Completer<void>();
        final release2 = Completer<String?>();
        final container2 = ProviderContainer(
          overrides: [
            localStorageServiceProvider.overrideWithValue(
              MemoryDraftSettings(),
            ),
            vibeLibraryStorageServiceProvider.overrideWithValue(
              ImportStorage(),
            ),
            characterPromptRepositoryProvider.overrideWithValue(
              MemoryCharacters(),
            ),
            authNotifierProvider.overrideWith(OfflineAuth.new),
            generationPlatformProvider.overrideWithValue(
              MemoryGenerationPlatform(),
            ),
            generationVibeEncoderProvider.overrideWithValue((
              vibe,
              model,
            ) async {
              if (!started2.isCompleted) started2.complete();
              return release2.future;
            }),
          ],
        );
        addTearDown(container2.dispose);
        final params2 = container2.read(
          generationParamsNotifierProvider.notifier,
        );
        params2.updateModel(ImageModels.animeDiffusionV45Full);
        params2.setVibeReferences([
          VibeReference(
            displayName: 'first',
            vibeEncoding: '',
            rawImageData: _pngBytes(r: 11),
          ),
        ]);
        final id2 =
            (container2.read(generationReferenceIdentityProvider)
                  ..sync(container2.read(generationParamsNotifierProvider)))
                .vibes
                .single;
        final run2 = container2
            .read(generationReferenceImportsProvider)
            .encode(id2, confirm: (_) async => true);
        await started2.future;
        params2.setVibeReferences([
          VibeReference(
            displayName: 'replacement',
            vibeEncoding: '',
            rawImageData: _pngBytes(r: 99),
          ),
        ]);
        release2.complete('stale-encoding');
        await expectLater(run2, throwsStateError);
        expect(
          container2
              .read(generationParamsNotifierProvider)
              .vibeReferencesV4
              .single
              .vibeEncoding,
          isEmpty,
        );
      },
    );

    test('switching account mid-encoding rejects stale writeback', () async {
      final started = Completer<void>();
      final release = Completer<String?>();
      final auth = _SwitchableAuth();
      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(MemoryDraftSettings()),
          vibeLibraryStorageServiceProvider.overrideWithValue(ImportStorage()),
          characterPromptRepositoryProvider.overrideWithValue(
            MemoryCharacters(),
          ),
          authNotifierProvider.overrideWith(() => auth),
          generationPlatformProvider.overrideWithValue(
            MemoryGenerationPlatform(),
          ),
          generationVibeEncoderProvider.overrideWithValue((vibe, model) async {
            if (!started.isCompleted) started.complete();
            return release.future;
          }),
        ],
      );
      addTearDown(container.dispose);
      final params = container.read(generationParamsNotifierProvider.notifier);
      params.updateModel(ImageModels.animeDiffusionV45Full);
      params.setVibeReferences([
        VibeReference(
          displayName: 'v',
          vibeEncoding: '',
          rawImageData: _pngBytes(r: 22),
        ),
      ]);
      final id = (container.read(
        generationReferenceIdentityProvider,
      )..sync(container.read(generationParamsNotifierProvider))).vibes.single;
      final run = container
          .read(generationReferenceImportsProvider)
          .encode(id, confirm: (_) async => true);
      await started.future;
      auth.setAccount('acc-2');
      release.complete('wrong-account-encoding');
      await expectLater(run, throwsStateError);
      expect(
        container
            .read(generationParamsNotifierProvider)
            .vibeReferencesV4
            .single
            .vibeEncoding,
        isEmpty,
      );
    });
  });

  group('B17 view state & picker status consistency', () {
    test(
      'generationRefsView hides vibe on V3, marks cross-model no-raw as pending, clamps displayed strength on V4.5',
      () {
        final v3 = generationRefsView(
          const ImageParams(model: ImageModels.animeDiffusionV3),
          const ImageWorkflowState(),
          GenerationReferenceIdentity(),
        );
        expect(v3.vibes, isNull);

        final v45 = generationRefsView(
          ImageParams(
            model: ImageModels.animeDiffusionV45Full,
            vibeReferencesV4: const [
              VibeReference(
                displayName: 'v4-only',
                vibeEncoding: 'abc',
                encodingModel: ImageModels.animeDiffusionV4Full,
              ),
            ],
            preciseReferences: [
              PreciseReference(
                image: _pngBytes(),
                type: PreciseRefType.character,
                strength: 4.5,
              ),
            ],
          ),
          const ImageWorkflowState(),
          GenerationReferenceIdentity(),
        );
        expect(v45.vibes!.list.single.state, GenVibeState.unavailable);
        expect(v45.precise!.strengthMax, 1.0);
        expect(v45.precise!.hasOverLimitStrength, isTrue);
        expect(v45.precise!.list.single.strength, 1.0);

        final v45WithRaw = generationRefsView(
          ImageParams(
            model: ImageModels.animeDiffusionV45Full,
            vibeReferencesV4: [
              VibeReference(
                displayName: 'v4-with-raw',
                vibeEncoding: 'abc',
                encodingModel: ImageModels.animeDiffusionV4Full,
                rawImageData: _pngBytes(),
              ),
            ],
          ),
          const ImageWorkflowState(),
          GenerationReferenceIdentity(),
        );
        expect(v45WithRaw.vibes!.list.single.state, GenVibeState.pending);
      },
    );
  });

  group('B19 full replacement resets omitted model toggles', () {
    test(
      'alternating V5 furry+transparent and plain V4.5/V5 resets flags without leaking',
      () async {
        final container = ProviderContainer(
          overrides: [
            localStorageServiceProvider.overrideWithValue(
              MemoryDraftSettings(),
            ),
            vibeLibraryStorageServiceProvider.overrideWithValue(
              ImportStorage(),
            ),
            characterPromptRepositoryProvider.overrideWithValue(
              MemoryCharacters(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final params = container.read(
          generationParamsNotifierProvider.notifier,
        );
        params.updateModel(ImageModels.animeDiffusionV5Full);
        params.updateModelMode(true);
        params.updateTransparentBackground(true);
        params.updateVarietyPlus(true);
        params.updateSmea(true);

        final plainV5 = NaiImageMetadata(
          prompt: 'plain portrait',
          model: ImageModels.animeDiffusionV5Full,
          qualityTagHint: QualityTags.toTagHintValue(QualityTagPreset.standard),
          rawJson: jsonEncode({
            'Comment': jsonEncode({
              'prompt': 'plain portrait',
              'model': ImageModels.animeDiffusionV5Full,
            }),
          }),
        );
        await MetadataImportCoordinator.applyOfficialFullReplacement(
          read: container.read,
          metadata: plainV5,
        );
        final afterPlainV5 = container.read(generationParamsNotifierProvider);
        expect(afterPlainV5.furryMode, isFalse);
        expect(afterPlainV5.transparentBackground, isFalse);
        expect(afterPlainV5.varietyPlus, isFalse);
        expect(afterPlainV5.smea, isFalse);

        // Turn back on, replace with plain V4.5, then switch back to V5.
        params.updateModelMode(true);
        params.updateTransparentBackground(true);
        final plainV45 = NaiImageMetadata(
          prompt: 'plain v45',
          model: ImageModels.animeDiffusionV45Full,
          rawJson: jsonEncode({
            'Comment': jsonEncode({
              'prompt': 'plain v45',
              'model': ImageModels.animeDiffusionV45Full,
            }),
          }),
        );
        await MetadataImportCoordinator.applyOfficialFullReplacement(
          read: container.read,
          metadata: plainV45,
        );
        expect(
          container.read(generationParamsNotifierProvider).furryMode,
          isFalse,
        );
        expect(
          container
              .read(generationParamsNotifierProvider)
              .transparentBackground,
          isFalse,
        );
        params.updateModel(ImageModels.animeDiffusionV5Full);
        expect(
          container
              .read(generationParamsNotifierProvider)
              .transparentBackground,
          isFalse,
        );

        // Explicit V5 furry + transparent restores both flags.
        final furryTransparentV5 = NaiImageMetadata(
          prompt: 'fur dataset, wolf',
          model: ImageModels.animeDiffusionV5Full,
          rawJson: jsonEncode({
            'Comment': jsonEncode({
              'prompt': 'fur dataset, wolf',
              'model': ImageModels.animeDiffusionV5Full,
              'furry_mode': true,
              'tag_hint_transparent_background': true,
            }),
          }),
        );
        await MetadataImportCoordinator.applyOfficialFullReplacement(
          read: container.read,
          metadata: furryTransparentV5,
        );
        expect(
          container.read(generationParamsNotifierProvider).furryMode,
          isTrue,
        );
        expect(
          container
              .read(generationParamsNotifierProvider)
              .transparentBackground,
          isTrue,
        );
      },
    );
  });

  group('C14 shared origin identity across library and workbench', () {
    test(
      'library add syncs generationLibraryOriginsProvider and tray reads workbench origins',
      () async {
        final vibeStorage = _FakeVibeStorage();
        final preciseStorage = _FakePreciseStorage();
        final entry = VibeLibraryEntry(
          id: 'lib-vibe-1',
          name: 'v1',
          vibeDisplayName: 'v1',
          vibeEncoding: 'enc-1',
          encodingModel: ImageModels.animeDiffusionV45Full,
          createdAt: DateTime(2026, 12, 1),
        );
        vibeStorage.entries[entry.id] = entry;
        final preciseBytes = _pngBytes(r: 55);
        final preciseEntry = PreciseRefLibraryEntry(
          id: 'lib-pr-1',
          name: 'pr1',
          imagePath: 'pr1.png',
          typeIndex: PreciseRefType.character.index,
          createdAt: DateTime(2026, 12, 1),
        );
        preciseStorage.images[preciseEntry.id] = preciseBytes;

        final container = ProviderContainer(
          overrides: [
            localStorageServiceProvider.overrideWithValue(
              MemoryDraftSettings(),
            ),
            vibeLibraryStorageServiceProvider.overrideWithValue(vibeStorage),
            vibeLibraryNotifierProvider.overrideWith(_FakeVibeLibrary.new),
            preciseRefLibraryStorageServiceProvider.overrideWithValue(
              preciseStorage,
            ),
            preciseRefLibraryNotifierProvider.overrideWith(
              _FakePreciseLibrary.new,
            ),
            characterPromptRepositoryProvider.overrideWithValue(
              MemoryCharacters(),
            ),
            refsDraftBackupProvider.overrideWithValue(_FakeBackup()),
          ],
        );
        addTearDown(container.dispose);

        container
            .read(generationParamsNotifierProvider.notifier)
            .updateModel(ImageModels.animeDiffusionV45Full);

        final target = container.read(refsGenerationTargetProvider);
        await target.addVibes([entry.id], alive: () => true);
        final identity = container.read(generationReferenceIdentityProvider)
          ..sync(container.read(generationParamsNotifierProvider));
        final origins = container.read(generationLibraryOriginsProvider);
        expect(origins[identity.vibes.single], entry.id);

        // Reverse direction: simulate workbench setting origin directly.
        container
            .read(generationParamsNotifierProvider.notifier)
            .setVibeReferences([
              const VibeReference(
                displayName: 'wb',
                vibeEncoding: 'enc-wb',
                encodingModel: ImageModels.animeDiffusionV45Full,
              ),
            ]);
        final wbIdentity = container.read(generationReferenceIdentityProvider)
          ..sync(container.read(generationParamsNotifierProvider));
        container.read(generationLibraryOriginsProvider.notifier).state = {
          wbIdentity.vibes.single: 'wb-origin-99',
        };
        expect(
          target.tray(RefsKind.vibe).items.single.entryKey,
          'wb-origin-99',
        );
      },
    );
  });

  group('C15 partial-preview bundle PNG export', () {
    test(
      'exports readable PNG when only one bundle member has a preview',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('wave3_c15_');
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });
        final preview = _pngBytes(r: 180);
        final bundleFile = File('${tempDir.path}/partial.naiv4vibebundle');
        final bundleJson = {
          'identifier': 'novelai-vibe-transfer-bundle',
          'version': 1,
          'vibes': [
            {
              'identifier': 'novelai-vibe-transfer',
              'version': 1,
              'type': 'encoding',
              'id':
                  '0000000000000000000000000000000000000000000000000000000000000001',
              'name': 'no-preview',
              'encodings': {
                'v4-5full': {
                  'unknown': {
                    'encoding': 'enc-a',
                    'params': {'information_extracted': 0.7},
                  },
                },
              },
              'importInfo': {
                'model': ImageModels.animeDiffusionV45Full,
                'information_extracted': 0.7,
                'strength': 0.6,
              },
            },
            {
              'identifier': 'novelai-vibe-transfer',
              'version': 1,
              'type': 'encoding',
              'id':
                  '0000000000000000000000000000000000000000000000000000000000000002',
              'name': 'has-preview',
              'thumbnail': 'data:image/png;base64,${base64Encode(preview)}',
              'encodings': {
                'v4-5full': {
                  'unknown': {
                    'encoding': 'enc-b',
                    'params': {'information_extracted': 0.7},
                  },
                },
              },
              'importInfo': {
                'model': ImageModels.animeDiffusionV45Full,
                'information_extracted': 0.7,
                'strength': 0.6,
              },
            },
          ],
        };
        await bundleFile.writeAsString(jsonEncode(bundleJson));
        final entry = VibeLibraryEntry(
          id: 'bundle-partial',
          name: 'partial-bundle',
          vibeDisplayName: 'partial-bundle',
          vibeEncoding: '',
          filePath: bundleFile.path,
          encodingModel: ImageModels.animeDiffusionV45Full,
          bundledVibeNames: const ['no-preview', 'has-preview'],
          bundledVibeEncodings: const ['enc-a', 'enc-b'],
          bundledVibeEncodingModels: const [
            ImageModels.animeDiffusionV45Full,
            ImageModels.animeDiffusionV45Full,
          ],
          createdAt: DateTime(2026, 12, 1),
        );
        final files = await RefsExporter.build(
          [entry],
          const RefsExportPlan(
            keys: ['bundle-partial'],
            folder: 'ignored',
            format: RefsExportFormat.png,
          ),
          model: ImageModels.animeDiffusionV45Full,
        );
        expect(files, hasLength(1));
        final extracted = await VibeFileParser.parseFileDetailed(
          files.single.name,
          files.single.bytes,
          preferredModel: ImageModels.animeDiffusionV45Full,
        );
        expect(extracted, hasLength(2));
        expect(extracted.map((item) => item.vibe.vibeEncoding), [
          'enc-a',
          'enc-b',
        ]);
      },
    );
  });

  group('C16 batch duplicate skip count', () {
    test(
      'resolveSkippedRows deduplicates within the same batch before counting encodings',
      () async {
        final repo = _MemoryImportRepository();
        final importer = VibeImportService(repository: repo);
        final session = await RefsImportSession.prepare([
          DroppedFileData(fileName: 'dup.png', bytes: _pngBytes(r: 1)),
          DroppedFileData(fileName: 'dup.jpg', bytes: _pngBytes(r: 2)),
        ], model: ImageModels.animeDiffusionV45Full);
        final plan = RefsImportPlan(
          rows: [
            for (final row in session.draft.rows)
              RefsImportRowPlan(
                id: row.id,
                name: row.name,
                duplicate: RefsDuplicate.skip,
              ),
          ],
          encodeNow: true,
        );
        final resolved = await session.resolveSkippedRows(plan, importer);
        expect(resolved.rows, hasLength(1));
        expect(session.encodingCount(resolved), 1);

        var encodeCalls = 0;
        final result = await session.execute(
          resolved,
          importer,
          alive: () => true,
          encode: (vibe) async {
            encodeCalls++;
            return vibe.withEncodedVibe(
              'encoded-$encodeCalls',
              model: ImageModels.animeDiffusionV45Full,
            );
          },
        );
        expect(encodeCalls, 1);
        expect(result.success, 1);
      },
    );
  });
}
