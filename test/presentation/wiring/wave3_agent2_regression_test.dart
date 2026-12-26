import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint_service.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/pill_workspace_storage.dart';
import 'package:nai_launcher/core/nai_agent/settings_tools.dart';
import 'package:nai_launcher/core/storage/prompt_block_storage.dart';
import 'package:nai_launcher/data/models/character/character_prompt.dart'
    as role;
import 'package:nai_launcher/data/models/prompt/prompt_preset_mode.dart';
import 'package:nai_launcher/data/models/prompt_block/pill_document.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block_collection.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block_folder.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block_palette_entry.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/repositories/character_prompt_repository.dart';
import 'package:nai_launcher/data/repositories/prompt_block_repository.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/bridge_draft_snapshot.dart';
import 'package:nai_launcher/presentation/providers/krita/bridge_draft_writer.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_notifier.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_settings_binding.dart';
import 'package:nai_launcher/presentation/providers/pill_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_translation_provider.dart';
import 'package:nai_launcher/presentation/providers/quality_preset_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/providers/translation_adjustment_provider.dart';
import 'package:nai_launcher/presentation/providers/uc_preset_provider.dart';
import 'package:nai_launcher/presentation/providers/workspace_text_settings_provider.dart';
import 'package:nai_launcher/presentation/ui/blocks/blocks_contract.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_contract.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_studio_dialog.dart';
import 'package:nai_launcher/presentation/widgets/prompt/nai_syntax_controller.dart';
import 'package:nai_launcher/presentation/widgets/prompt/unified/inline_prompt_readings.dart';
import 'package:nai_launcher/presentation/utils/text_selection_utils.dart';
import 'package:nai_launcher/presentation/wiring/blocks_actions.dart';
import 'package:nai_launcher/presentation/wiring/blocks_platform.dart';
import 'package:nai_launcher/presentation/wiring/generation_backend.dart';
import 'package:nai_launcher/presentation/wiring/generation_settings.dart';
import 'package:nai_launcher/presentation/wiring/translation_adjustment_overlay.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/app_logger_test_isolation.dart';
import '../providers/krita/agent_bridge_draft_test.dart'
    show MemoryCharacters, MemoryDraftSettings, OfflineAuth;
import 'generation_backend_test.dart'
    show MemoryGenerationPlatform, RecordingGeneration;
import 'generation_data_wiring_test.dart' show DataSubscription;

class _TestBridge extends KritaBridgeNotifier {
  _TestBridge() : super(persistEnabled: (_) {});
}

class _TestAuth extends OfflineAuth {
  @override
  AuthState build() =>
      const AuthState(status: AuthStatus.authenticated, accountId: 'acct-1');
}

class _MemoryPillStorage extends PillWorkspaceStorage {
  final saved = <String, PillDocument>{};
  @override
  PillDocument? tryLoadSync(String scope) => saved[scope];
  @override
  Future<void> persist(
    String scope,
    PillDocument document, {
    int? expectedGeneration,
  }) async {
    saved[scope] = document;
  }

  @override
  Future<void> flush({String? scope}) async {}
}

class _MutableBlockLibrary extends PromptBlockLibraryNotifier {
  _MutableBlockLibrary(this._blocks);
  List<PromptBlock> _blocks;

  @override
  Future<PromptBlockLibraryState> build() async =>
      PromptBlockLibraryState(blocks: _blocks, folders: const []);

  void replaceBlocks(List<PromptBlock> blocks) {
    _blocks = blocks;
    state = AsyncData(
      PromptBlockLibraryState(blocks: blocks, folders: const []),
    );
  }
}

class _PresetSettings extends MemoryDraftSettings {
  @override
  Future<void> deleteSetting(String key) async {
    values.remove(key);
  }
}

class _MemoryPromptBlockStorage extends PromptBlockStorage {
  final _blocks = <String, PromptBlock>{};
  final _folders = <String, PromptBlockFolder>{};
  final _collections = <String, PromptBlockCollection>{};
  final _meta = <String, String>{
    'fixedTagMigrationDone': '1',
    'tagLibraryMigrationDone': '1',
    'promptBlockThumbnailStorageMigratedV1': '1',
  };
  List<PromptBlockPaletteEntry> _palette = const [];

  @override
  Future<void> init() async {}
  @override
  Future<void> close() async {}
  @override
  Future<String?> getMeta(String name) async => _meta[name];
  @override
  Future<void> putMeta(String name, String value) async {
    _meta[name] = value;
  }

  @override
  Future<List<PromptBlock>> getBlocks() async => _blocks.values.toList();
  @override
  Future<PromptBlock?> getBlock(String id) async => _blocks[id];
  @override
  Future<void> putBlock(PromptBlock block) async {
    _blocks[block.id] = block;
  }

  @override
  Future<void> deleteBlock(String id) async {
    _blocks.remove(id);
  }

  @override
  Future<void> deleteBlocks(Iterable<String> ids) async {
    for (final id in ids) {
      _blocks.remove(id);
    }
  }

  @override
  Future<PromptBlock?> transformBlock(
    String id,
    PromptBlock? Function(PromptBlock?) transform,
  ) async {
    final current = _blocks[id];
    final next = transform(current);
    if (next == null) {
      _blocks.remove(id);
    } else {
      _blocks[id] = next;
    }
    return next;
  }

  @override
  Future<int> getSchemaVersion() async => PromptBlockStorage.schemaVersion;
  @override
  Future<void> clear() async {
    _blocks.clear();
    _folders.clear();
    _collections.clear();
    _meta.clear();
    _palette = const [];
  }

  @override
  Future<void> putBlocks(
    Iterable<PromptBlock> blocks, {
    void Function()? beforeWrite,
  }) async {
    beforeWrite?.call();
    for (final block in blocks) {
      _blocks[block.id] = block;
    }
  }

  @override
  Future<List<PromptBlockFolder>> getFolders() async =>
      _folders.values.toList();
  @override
  Future<PromptBlockFolder?> getFolder(String id) async => _folders[id];
  @override
  Future<void> putFolder(
    PromptBlockFolder folder, {
    void Function()? beforeWrite,
  }) async {
    beforeWrite?.call();
    _folders[folder.id] = folder;
  }

  @override
  Future<void> putFolders(
    Iterable<PromptBlockFolder> folders, {
    void Function()? beforeWrite,
  }) async {
    beforeWrite?.call();
    for (final folder in folders) {
      _folders[folder.id] = folder;
    }
  }

  @override
  Future<void> deleteFolder(String id, {void Function()? beforeWrite}) async {
    beforeWrite?.call();
    _folders.remove(id);
  }

  @override
  Future<void> deleteFolders(Iterable<String> ids) async {
    for (final id in ids) {
      _folders.remove(id);
    }
  }

  @override
  Future<List<PromptBlockCollection>> getCollections() async =>
      _collections.values.toList();
  @override
  Future<PromptBlockCollection?> getCollection(String id) async =>
      _collections[id];
  @override
  Future<void> putCollection(
    PromptBlockCollection collection, {
    void Function()? beforeWrite,
  }) async {
    beforeWrite?.call();
    _collections[collection.id] = collection;
  }

  @override
  Future<void> putCollections(
    Iterable<PromptBlockCollection> collections, {
    void Function()? beforeWrite,
  }) async {
    beforeWrite?.call();
    for (final collection in collections) {
      _collections[collection.id] = collection;
    }
  }

  @override
  Future<void> deleteCollection(String id) async {
    _collections.remove(id);
  }

  @override
  Future<void> deleteCollections(
    Iterable<String> ids, {
    void Function()? beforeWrite,
  }) async {
    beforeWrite?.call();
    for (final id in ids) {
      _collections.remove(id);
    }
  }

  @override
  Future<PromptBlockCollection?> transformCollection(
    String id,
    PromptBlockCollection? Function(PromptBlockCollection?) transform,
  ) async {
    final current = _collections[id];
    final next = transform(current);
    if (identical(next, current)) return current;
    if (next == null) {
      _collections.remove(id);
    } else {
      _collections[id] = next;
    }
    return next;
  }

  @override
  Future<void> setCollectionMembership(
    String collectionId,
    String blockId,
    bool member, {
    void Function()? beforeWrite,
  }) async {
    beforeWrite?.call();
    final collection = _collections[collectionId];
    final block = _blocks[blockId];
    if (collection == null || collection.isFolder || block == null) {
      throw StateError('Collection or block does not exist');
    }
    final ids = [...collection.blockIds]..removeWhere((id) => id == blockId);
    if (member) ids.add(blockId);
    final now = DateTime.now();
    _collections[collectionId] = collection.copyWith(
      blockIds: ids,
      updatedAt: now,
    );
    if (member && !block.isFavorite) {
      _blocks[blockId] = block.copyWith(isFavorite: true, updatedAt: now);
    }
  }

  @override
  Future<void> importLibraryEntities({
    Iterable<PromptBlockFolder> folders = const [],
    Iterable<PromptBlock> blocks = const [],
    Iterable<PromptBlockCollection> collections = const [],
    void Function()? beforeWrite,
  }) async {
    beforeWrite?.call();
    for (final folder in folders) {
      _folders[folder.id] = folder;
    }
    for (final block in blocks) {
      _blocks[block.id] = block;
    }
    for (final collection in collections) {
      _collections[collection.id] = collection;
    }
  }

  @override
  Future<List<PromptBlockPaletteEntry>> getPaletteEntries() async =>
      List.of(_palette);
  @override
  Future<void> putPaletteEntries(List<PromptBlockPaletteEntry> entries) async {
    _palette = List.of(entries);
  }

  @override
  Future<bool> updatePaletteEntries(
    List<PromptBlockPaletteEntry>? Function(
      List<PromptBlockPaletteEntry> entries,
    )
    transform,
  ) async {
    final next = transform(List.of(_palette));
    if (next == null) return false;
    _palette = List.of(next);
    return true;
  }

  @override
  ({
    List<PromptBlock> blocks,
    List<PromptBlockFolder> folders,
    List<PromptBlockCollection> collections,
  })
  get currentLibrary => (
    blocks: _blocks.values.toList(),
    folders: _folders.values.toList(),
    collections: _collections.values.toList(),
  );
}

void main() {
  setUpAll(AppLoggerTestIsolation.setUp);
  tearDownAll(AppLoggerTestIsolation.tearDown);

  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('wave3-agent2-');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'B08: generate flushes queued step edit and unsynced pill projection before backup/quote/submit',
    () async {
      final platform = MemoryGenerationPlatform();
      final recorder = RecordingGeneration();
      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(MemoryDraftSettings()),
          characterPromptRepositoryProvider.overrideWithValue(
            MemoryCharacters(),
          ),
          promptBlockLibraryNotifierProvider.overrideWith(
            () => _MutableBlockLibrary(const []),
          ),
          imageGenerationNotifierProvider.overrideWith(() => recorder),
          kritaBridgeNotifierProvider.overrideWith((ref) => _TestBridge()),
          authNotifierProvider.overrideWith(_TestAuth.new),
          subscriptionNotifierProvider.overrideWith(DataSubscription.new),
          generationPlatformProvider.overrideWithValue(platform),
          pillWorkspaceStorageProvider.overrideWithValue(_MemoryPillStorage()),
        ],
      );
      addTearDown(container.dispose);
      await container.read(promptBlockLibraryNotifierProvider.future);
      container
          .read(naiApiEndpointServiceProvider)
          .setCurrent(
            NaiApiEndpointConfig.fromInput(
              mainBaseUrl: 'https://relay.example/v1',
            ),
          );

      final params = container.read(generationParamsNotifierProvider.notifier);
      params.updatePromptImmediately('current draft');
      params.updateSteps(19);

      // Block backup of queued step change 19 -> 28.
      final stepBackupGate = Completer<void>();
      platform.pending = stepBackupGate;
      final editFuture = container
          .read(generationSettingsProvider)
          .param(GenParam.steps, 28);

      // Also update pill workspace projection without firing post-frame callback.
      container
          .read(pillWorkspaceProvider(PillScopes.main).notifier)
          .replaceWithPlainText('revised prompt');
      expect(
        container.read(generationParamsNotifierProvider).prompt,
        'current draft',
      );

      // Submit immediately in same turn while edit backup is blocked.
      final submitFuture = container
          .read(generationBackendProvider)
          .generate(confirm: (_) async => true);

      stepBackupGate.complete();
      platform.pending = null;
      await Future.wait([editFuture, submitFuture]);

      expect(recorder.requests, hasLength(1));
      expect(recorder.requests.single.prompt, 'revised prompt');
      expect(recorder.requests.single.steps, 28);
      final backupFields =
          platform.backups.last['fields'] as Map<String, dynamic>;
      expect(backupFields['prompt'], 'revised prompt');
      expect(backupFields['steps'], 28);
      expect(
        (platform.backups.last['generation'] as Map<String, dynamic>)['steps'],
        28,
      );
    },
  );

  test(
    'B09: unmounted negative block edit, same-value bridge write, and character negative adjustment stay consistent',
    () async {
      const negBlockId = 'neg-block-1';
      const marker = '\ue000';
      final pillStorage = _MemoryPillStorage()
        ..saved[PillScopes.negative] = const PillDocument(
          text: marker,
          instances: {marker: PillInstance(blockId: negBlockId)},
        );
      final library = _MutableBlockLibrary([
        PromptBlock(
          id: negBlockId,
          title: 'neg',
          content: 'amber, cobalt',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      ]);
      final recorder = RecordingGeneration();
      final charRepo = MemoryCharacters()
        ..value = const role.CharacterPromptConfig(
          characters: [
            role.CharacterPrompt(
              id: 'c1',
              name: 'Hero',
              gender: role.CharacterGender.female,
              prompt: '1girl',
              negativePrompt: 'bad hands',
              enabled: true,
            ),
          ],
        );
      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(MemoryDraftSettings()),
          characterPromptRepositoryProvider.overrideWithValue(charRepo),
          promptBlockLibraryNotifierProvider.overrideWith(() => library),
          imageGenerationNotifierProvider.overrideWith(() => recorder),
          kritaBridgeNotifierProvider.overrideWith((ref) => _TestBridge()),
          authNotifierProvider.overrideWith(_TestAuth.new),
          subscriptionNotifierProvider.overrideWith(DataSubscription.new),
          generationPlatformProvider.overrideWithValue(
            MemoryGenerationPlatform(),
          ),
          pillWorkspaceStorageProvider.overrideWithValue(pillStorage),
        ],
      );
      addTearDown(container.dispose);
      await container.read(promptBlockLibraryNotifierProvider.future);
      container
          .read(naiApiEndpointServiceProvider)
          .setCurrent(
            NaiApiEndpointConfig.fromInput(
              mainBaseUrl: 'https://relay.example/v1',
            ),
          );

      // Seed cached params directly without initializing or mounting the negative pill lane.
      container
          .read(generationParamsNotifierProvider.notifier)
          .state = container
          .read(generationParamsNotifierProvider)
          .copyWith(prompt: 'portrait', negativePrompt: 'amber, cobalt');

      // Negative editor lane is NEVER mounted in this container.
      expect(
        container.exists(pillWorkspaceProvider(PillScopes.negative)),
        isFalse,
      );

      // Update library block content.
      library.replaceBlocks([
        PromptBlock(
          id: negBlockId,
          title: 'neg',
          content: 'updated block',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026, 1, 2),
        ),
      ]);

      await container
          .read(generationBackendProvider)
          .generate(confirm: (_) async => true);

      expect(recorder.requests, hasLength(1));
      expect(recorder.requests.single.negativePrompt, 'updated block');

      // Direct regression for #7 writer half: writing cached value 'amber, cobalt'
      // via bridge_draft_writer must still update unmounted lane projections
      // instead of returning early with 'updated block' left behind.
      final writerContainer = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(MemoryDraftSettings()),
          characterPromptRepositoryProvider.overrideWithValue(charRepo),
          promptBlockLibraryNotifierProvider.overrideWith(
            () => _MutableBlockLibrary([
              PromptBlock(
                id: negBlockId,
                title: 'neg',
                content: 'updated block',
                createdAt: DateTime(2026),
                updatedAt: DateTime(2026, 1, 2),
              ),
            ]),
          ),
          imageGenerationNotifierProvider.overrideWith(RecordingGeneration.new),
          kritaBridgeNotifierProvider.overrideWith((ref) => _TestBridge()),
          authNotifierProvider.overrideWith(_TestAuth.new),
          subscriptionNotifierProvider.overrideWith(DataSubscription.new),
          generationPlatformProvider.overrideWithValue(
            MemoryGenerationPlatform(),
          ),
          pillWorkspaceStorageProvider.overrideWithValue(
            _MemoryPillStorage()
              ..saved[PillScopes.negative] = const PillDocument(
                text: marker,
                instances: {marker: PillInstance(blockId: negBlockId)},
              )
              ..saved[PillScopes.main] = const PillDocument(
                text: marker,
                instances: {marker: PillInstance(blockId: negBlockId)},
              ),
          ),
        ],
      );
      addTearDown(writerContainer.dispose);
      await writerContainer.read(promptBlockLibraryNotifierProvider.future);
      writerContainer
          .read(generationParamsNotifierProvider.notifier)
          .state = writerContainer
          .read(generationParamsNotifierProvider)
          .copyWith(prompt: 'amber, cobalt', negativePrompt: 'amber, cobalt');
      expect(
        writerContainer.exists(pillWorkspaceProvider(PillScopes.negative)),
        isFalse,
      );
      expect(
        writerContainer.exists(pillWorkspaceProvider(PillScopes.main)),
        isFalse,
      );
      final bridgeSnapshotBefore = writerContainer.read(
        bridgeDraftBaseSnapshotProvider,
      );
      expect(bridgeSnapshotBefore.fields['negative_prompt'], 'updated block');
      expect(bridgeSnapshotBefore.fields['prompt'], 'updated block');

      final applied = writerContainer.read(bridgeDraftWriterProvider)({
        'prompt': 'amber, cobalt',
        'negative_prompt': 'amber, cobalt',
      });
      expect(applied, containsAll(['prompt', 'negative_prompt']));
      final bridgeSnapshotAfter = writerContainer.read(
        bridgeDraftBaseSnapshotProvider,
      );
      expect(bridgeSnapshotAfter.fields['negative_prompt'], 'amber, cobalt');
      expect(bridgeSnapshotAfter.fields['prompt'], 'amber, cobalt');
      expect(
        writerContainer.read(generationParamsNotifierProvider).negativePrompt,
        'amber, cobalt',
      );
      expect(
        writerContainer.read(generationParamsNotifierProvider).prompt,
        'amber, cobalt',
      );

      // Character negative adjustment without mounting its editor syncs on apply & undo.
      final charNegScope = PillScopes.charNeg('c1');
      const charMarker = '\ue010';
      container
          .read(pillWorkspaceProvider(charNegScope).notifier)
          .restoreDocument(
            const PillDocument(
              text: charMarker,
              instances: {
                charMarker: PillInstance(
                  blockId: '',
                  translation: TranslationPill(source: 'bad hands', zh: '坏手'),
                ),
              },
            ),
          );
      final coordinator = container.read(promptTranslationCoordinatorProvider);
      final before = coordinator.readAdjustment(true);
      coordinator.editAdjustment(true, before['version'] as String, [
        {'scope': charNegScope, 'op': 'rejoin', 'marker': charMarker},
      ]);
      expect(
        container
            .read(characterPromptNotifierProvider)
            .findCharacterById('c1')!
            .negativePrompt,
        'bad hands',
      );
      coordinator.undoAdjustment(true);
      expect(
        container.read(pillWorkspaceProvider(charNegScope)).document.instances,
        contains(charMarker),
      );
      expect(
        container
            .read(characterPromptNotifierProvider)
            .findCharacterById('c1')!
            .negativePrompt,
        'bad hands',
      );
    },
  );

  testWidgets(
    'C09: zero-length composing bracket wrap keeps display value aligned with source',
    (tester) async {
      final source = NaiSyntaxController(text: 'silver hair');
      final view = ReadingEditingController(source);
      addTearDown(() {
        view.dispose();
        source.dispose();
      });

      final formatter = view.sourceFormatter(
        TextInputFormatter.withFunction(
          (oldValue, newValue) =>
              TextSelectionUtils.wrapSelectionOnBracketReplacement(
                oldValue,
                newValue,
              ),
        ),
      );

      // Select "silver hair" and send '{' with zero-length composing range.
      source.selection = const TextSelection(baseOffset: 0, extentOffset: 11);
      final before = view.value;
      const incoming = TextEditingValue(
        text: '{',
        selection: TextSelection.collapsed(offset: 1),
        composing: TextRange.collapsed(1),
      );
      final formatted = formatter.formatEditUpdate(before, incoming);
      view.value = formatted;

      expect(source.text, '{silver hair}');
      expect(view.value.text, '{silver hair}');

      // Positive control: active non-empty IME composing keeps platform preedit text.
      const composingEdit = TextEditingValue(
        text: '{silver hair}n',
        selection: TextSelection.collapsed(offset: 14),
        composing: TextRange(start: 13, end: 14),
      );
      view.value = composingEdit;
      expect(view.value.text, '{silver hair}n');
      expect(view.value.composing, const TextRange(start: 13, end: 14));
    },
  );

  testWidgets(
    'C10: toggling translation adjustment overlay to opposite face switches target immediately',
    (tester) async {
      final overlay = TranslationAdjustmentOverlay();
      addTearDown(overlay.close);
      late BuildContext hostContext;
      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(MemoryDraftSettings()),
          characterPromptRepositoryProvider.overrideWithValue(
            MemoryCharacters(),
          ),
          promptBlockLibraryNotifierProvider.overrideWith(
            () => _MutableBlockLibrary(const []),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('zh'),
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  hostContext = context;
                  return const SizedBox(width: 400, height: 400);
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      overlay.toggle(hostContext, const Rect.fromLTWH(20, 20, 40, 20), false);
      await tester.pump();
      expect(container.read(translationReferencesProvider).negative, isFalse);
      expect(
        tester
            .widget<TranslationAdjustmentWiring>(
              find.byType(TranslationAdjustmentWiring),
            )
            .negative,
        isFalse,
      );

      // Switching directly from positive to negative replaces overlay in one click.
      overlay.toggle(hostContext, const Rect.fromLTWH(20, 20, 40, 20), true);
      await tester.pump();
      expect(container.read(translationReferencesProvider).negative, isTrue);
      expect(
        tester
            .widget<TranslationAdjustmentWiring>(
              find.byType(TranslationAdjustmentWiring),
            )
            .negative,
        isTrue,
      );

      // Clicking the same target again closes it.
      overlay.toggle(hostContext, const Rect.fromLTWH(20, 20, 40, 20), true);
      await tester.pumpAndSettle();
      expect(find.byType(TranslationAdjustmentWiring), findsNothing);
    },
  );

  // Confirmation routes complete on Flutter's binding, while persistence
  // continuations may still be queued on the provider's original zone.
  Future<void> finishAction(
    WidgetTester tester,
    Future<void> work,
    String label,
  ) async {
    var finished = false;
    final done = work.whenComplete(() {
      finished = true;
    });
    for (var i = 0; i < 50 && !finished; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(finished, isTrue, reason: '$label did not finish');
    await done;
  }

  testWidgets(
    'C12: BlocksActions.transfer passes replaceConflicts after dialog confirmation',
    (tester) async {
      final storage = _MemoryPromptBlockStorage();
      final folderA = PromptBlockFolder(
        id: 'fa',
        name: 'A',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final folderB = PromptBlockFolder(
        id: 'fb',
        name: 'B',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final source = PromptBlock(
        id: 'src',
        title: 'Shared',
        content: 'new_content',
        folderId: 'fa',
        lineageId: 'lineage-1',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026, 1, 2),
      );
      final target = PromptBlock(
        id: 'dst',
        title: 'Shared',
        content: 'old_content',
        folderId: 'fb',
        lineageId: 'lineage-1',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      await storage.putFolder(folderA);
      await storage.putFolder(folderB);
      await storage.putBlock(source);
      await storage.putBlock(target);
      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(_PresetSettings()),
          promptBlockStorageProvider.overrideWithValue(storage),
          promptBlockRepositoryProvider.overrideWithValue(
            PromptBlockRepository(storage),
          ),
          blocksPlatformProvider.overrideWithValue(BlocksPlatform()),
        ],
      );
      addTearDown(container.dispose);
      await tester.runAsync(
        () => container.read(promptBlockLibraryNotifierProvider.future),
      );

      late WidgetRef capturedRef;
      late BuildContext capturedContext;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('zh'),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  capturedRef = ref;
                  capturedContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final actions = BlocksActions(capturedRef, capturedContext, () => true);
      const dest = PromptBlockTransferTarget(
        PromptBlockTransferKind.folder,
        'fb',
      );
      final notifier = container.read(
        promptBlockLibraryNotifierProvider.notifier,
      );
      expect(notifier.transferConflictIds(['src'], dest), {'dst'});

      // Cancel first: target must remain untouched.
      final cancelFuture = actions.transfer(['src'], dest, BlocksDropMode.move);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(StudioDialogBtn, '取消'));
      await tester.pumpAndSettle();
      await finishAction(tester, cancelFuture, 'cancelFuture');
      expect(
        container
            .read(promptBlockLibraryNotifierProvider)
            .value!
            .blockById('dst')!
            .content,
        'old_content',
      );

      // Confirm replacement through real BlocksActions dialog path.
      final confirmFuture = actions.transfer(
        ['src'],
        dest,
        BlocksDropMode.move,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(StudioDialogBtn, '确定'));
      await tester.pumpAndSettle();
      await finishAction(tester, confirmFuture, 'confirmFuture');
      ScaffoldMessenger.maybeOf(capturedContext)?.clearSnackBars();
      await tester.pumpAndSettle();

      final after = container.read(promptBlockLibraryNotifierProvider).value!;
      expect(after.blockById('dst')!.content, 'new_content');
      // The old ID must still resolve for documents referencing that block,
      // but it must no longer be visible in the source or destination folder.
      final archived = after.blockById('src')!;
      expect(archived.isArchived, isTrue);
      expect(archived.folderId, isNull);
      final reloaded = await PromptBlockRepository(storage).load();
      expect(
        reloaded.blocks.singleWhere((b) => b.id == 'src').isArchived,
        isTrue,
      );
      final visible = reloaded.blocks.where((b) => !b.isArchived);
      expect(visible.single.id, 'dst');
      expect(visible.single.folderId, 'fb');
      expect(visible.single.content, 'new_content');
    },
  );

  testWidgets(
    'C13: BlocksActions.delete warns before deleting active presets and falls back on confirm',
    (tester) async {
      final storage = _MemoryPromptBlockStorage();
      final qualityBlock = PromptBlock(
        id: 'q1',
        title: 'Quality',
        content: 'masterpiece, custom',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final ucBlock = PromptBlock(
        id: 'u1',
        title: 'UC',
        content: 'bad anatomy, custom',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      await storage.putBlock(qualityBlock);
      await storage.putBlock(ucBlock);
      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(_PresetSettings()),
          promptBlockStorageProvider.overrideWithValue(storage),
          promptBlockRepositoryProvider.overrideWithValue(
            PromptBlockRepository(storage),
          ),
          blocksPlatformProvider.overrideWithValue(BlocksPlatform()),
        ],
      );
      addTearDown(container.dispose);
      await tester.runAsync(
        () => container.read(promptBlockLibraryNotifierProvider.future),
      );

      late WidgetRef capturedRef;
      late BuildContext capturedContext;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('zh'),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  capturedRef = ref;
                  capturedContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final qNotifier = container.read(qualityPresetNotifierProvider.notifier);
      final uNotifier = container.read(ucPresetNotifierProvider.notifier);
      qNotifier.setCustomEntry('q1');
      uNotifier.setCustomEntry('u1');

      final actions = BlocksActions(capturedRef, capturedContext, () => true);

      // Cancel keeps both custom presets intact.
      final cancelDelete = actions.delete(['q1', 'u1']);
      await tester.pumpAndSettle();
      expect(find.textContaining('质量词预设'), findsOneWidget);
      expect(find.textContaining('负面预设'), findsOneWidget);
      await tester.tap(find.widgetWithText(StudioDialogBtn, '取消'));
      await tester.pumpAndSettle();
      await finishAction(tester, cancelDelete, 'cancelDelete');
      expect(container.read(qualityPresetNotifierProvider).isCustom, isTrue);
      expect(container.read(ucPresetNotifierProvider).isCustom, isTrue);

      // Confirm deletes blocks and falls both presets back to defaults.
      final confirmDelete = actions.delete(['q1', 'u1']);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(StudioDialogBtn, '确定'));
      await tester.pumpAndSettle();
      await finishAction(tester, confirmDelete, 'confirmDelete');
      ScaffoldMessenger.maybeOf(capturedContext)?.clearSnackBars();
      await tester.pumpAndSettle();

      final qState = container.read(qualityPresetNotifierProvider);
      final uState = container.read(ucPresetNotifierProvider);
      expect(qState.isCustom, isFalse);
      expect(qState.mode, PromptPresetMode.naiDefault);
      expect(qState.customEntryIds, isEmpty);
      expect(uState.isCustom, isFalse);
      expect(uState.customEntryId, isNull);
      expect(uState.customEntryIds, isEmpty);
      expect(
        qNotifier.getEffectiveContent(ImageModels.animeDiffusionV4Full),
        isNotNull,
      );
      expect(
        uNotifier.getEffectiveContent(ImageModels.animeDiffusionV4Full),
        isNotNull,
      );
    },
  );

  test(
    'C30: Agent settings refresh invalidates active prompt autocomplete and cooccurrence providers',
    () async {
      final settings = MemoryDraftSettings();
      final provider = Provider<NaiAgentSettingsTools>((ref) {
        return bindNaiAgentSettings(ref, tempDir, () => true);
      });
      final container = ProviderContainer(
        overrides: [localStorageServiceProvider.overrideWithValue(settings)],
      );
      addTearDown(container.dispose);

      final autocompleteEvents = <bool>[];
      final cooccurrenceEvents = <bool>[];
      container.listen<bool>(
        promptAutocompleteEnabledProvider,
        (_, next) => autocompleteEvents.add(next),
        fireImmediately: true,
      );
      container.listen<bool>(
        cooccurrenceSettingsProvider,
        (_, next) => cooccurrenceEvents.add(next),
        fireImmediately: true,
      );

      expect(autocompleteEvents, [true]);
      expect(cooccurrenceEvents, [true]);

      // Simulate Agent persisting false directly to storage and calling refresh.
      await settings.setSetting(StorageKeys.promptAutocompleteEnabled, false);
      await settings.setEnableCooccurrenceRecommendation(false);
      container.read(provider).refresh.call();

      expect(container.read(promptAutocompleteEnabledProvider), isFalse);
      expect(container.read(cooccurrenceSettingsProvider), isFalse);
      expect(autocompleteEvents, [true, false]);
      expect(cooccurrenceEvents, [true, false]);
    },
  );
}
