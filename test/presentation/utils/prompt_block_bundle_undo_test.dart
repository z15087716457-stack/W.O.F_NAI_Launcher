// Formal offline regressions for A06 (#86):
// Paired (dual-sided) prompt block insert / R02 keyboard delete / paired remove /
// plain-text expand undo and redo bind both lanes directly via DraftHistory
// transactionId (single history, no value-equality matching, no double peer undo).

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/pill_workspace_storage.dart';
import 'package:nai_launcher/core/storage/prompt_block_storage.dart';
import 'package:nai_launcher/data/models/character/character_prompt.dart';
import 'package:nai_launcher/data/models/image/image_params.dart'
    show ImageParams;
import 'package:nai_launcher/data/models/prompt_block/prompt_block.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/repositories/character_prompt_repository.dart';
import 'package:nai_launcher/data/repositories/prompt_block_repository.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/pill_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/utils/prompt_block_bundle_insertion.dart';
import 'package:nai_launcher/presentation/utils/prompt_block_bundle_undo.dart';
import 'package:nai_launcher/presentation/utils/prompt_block_instance_bundle.dart';
import 'package:nai_launcher/presentation/wiring/generation_backend.dart';
import 'package:nai_launcher/presentation/wiring/generation_blocks_dock.dart';

class _MemorySettings extends LocalStorageService {
  final _map = <String, dynamic>{};

  @override
  T? getSetting<T>(String key, {T? defaultValue}) =>
      (_map[key] as T?) ?? defaultValue;

  @override
  Future<void> setSetting<T>(String key, T value) async {
    _map[key] = value;
  }
}

class _FakeGenerationParamsNotifier extends GenerationParamsNotifier {
  _FakeGenerationParamsNotifier({
    this.initialPrompt = '',
    this.initialNegativePrompt = '',
  });

  final String initialPrompt;
  final String initialNegativePrompt;

  @override
  ImageParams build() =>
      ImageParams(prompt: initialPrompt, negativePrompt: initialNegativePrompt);

  @override
  void updatePromptFromPill(String prompt) {
    state = state.copyWith(prompt: prompt);
  }

  @override
  void updateNegativePromptFromPill(String prompt) {
    state = state.copyWith(negativePrompt: prompt);
  }
}

class _OfflineAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState();
}

class _IdleImageGenerationNotifier extends ImageGenerationNotifier {
  @override
  ImageGenerationState build() => const ImageGenerationState();
}

class _MemoryGenerationPlatform extends GenerationPlatform {
  const _MemoryGenerationPlatform();

  @override
  Future<void> backupDraft(Map<String, dynamic> snapshot) async {}
}

class _MemoryCharactersRepo extends CharacterPromptRepository {
  _MemoryCharactersRepo({CharacterPromptConfig? initial})
    : value =
          initial ??
          const CharacterPromptConfig(
            characters: [
              CharacterPrompt(
                id: 'c1',
                name: 'Hero',
                prompt: '',
                negativePrompt: '',
              ),
            ],
          );

  CharacterPromptConfig value;

  @override
  CharacterPromptConfig load() => value;

  @override
  Future<bool> save(CharacterPromptConfig config) async {
    value = config;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late ProviderContainer container;
  late PromptBlock dualBlock;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('a06-bundle-undo-');
    Hive.init(tempDir.path);
    await Hive.openBox(StorageKeys.settingsBox);
    await Hive.openBox<String>(PillWorkspaceStorage.boxName);
    final storage = PromptBlockStorage(hivePath: tempDir.path);
    await storage.init();
    container = ProviderContainer(
      overrides: [
        promptBlockStorageProvider.overrideWithValue(storage),
        promptBlockRepositoryProvider.overrideWithValue(
          PromptBlockRepository(storage),
        ),
        localStorageServiceProvider.overrideWithValue(_MemorySettings()),
        characterPromptRepositoryProvider.overrideWithValue(
          _MemoryCharactersRepo(),
        ),
        generationParamsNotifierProvider.overrideWith(
          _FakeGenerationParamsNotifier.new,
        ),
      ],
    );
    await container.read(promptBlockLibraryNotifierProvider.future);
    container.read(generationParamsNotifierProvider);
    dualBlock = await container
        .read(promptBlockLibraryNotifierProvider.notifier)
        .createBlock(
          title: '双面画风块',
          content: 'masterpiece, painterly',
          negativeContent: 'lowres, worst quality',
        );
  });

  tearDown(() async {
    container.dispose();
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'dual-sided insert binds shared DraftHistory transactionId; single undo/redo restores both faces, instances, projections, and caret',
    () {
      final mainNotifier = container.read(
        pillWorkspaceProvider(PillScopes.main).notifier,
      );
      final negNotifier = container.read(
        pillWorkspaceProvider(PillScopes.negative).notifier,
      );
      mainNotifier.setText('1girl, solo', userEdit: true);
      negNotifier.setText('blurry', userEdit: true);

      insertPromptBlockBundleWithReader(
        container.read,
        scope: PillScopes.main,
        offset: 5,
        blockId: dualBlock.id,
      );
      final txId = mainNotifier.currentTransactionId;
      expect(txId, isNotNull);
      expect(negNotifier.currentTransactionId, txId);

      final insertedMain = container.read(
        pillWorkspaceProvider(PillScopes.main),
      );
      final insertedNeg = container.read(
        pillWorkspaceProvider(PillScopes.negative),
      );
      final bundleId = insertedMain.document.instances.values.single.bundleId;
      expect(bundleId, isNotNull);
      expect(insertedNeg.document.instances.values.single.bundleId, bundleId);
      expect(
        container.read(generationParamsNotifierProvider).negativePrompt,
        insertedNeg.projection,
      );

      // Single undo on main restores both faces, syncs unmounted negative, and restores caret.
      mainNotifier.undo();
      expect(mainNotifier.currentHistoryCaret, 5);
      expect(negNotifier.currentHistoryCaret, 'blurry'.length);
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).projection,
        '1girl, solo',
      );
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.main))
            .document
            .instances,
        isEmpty,
      );
      expect(
        container.read(pillWorkspaceProvider(PillScopes.negative)).projection,
        'blurry',
      );
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.negative))
            .document
            .instances,
        isEmpty,
      );
      expect(
        container.read(generationParamsNotifierProvider).prompt,
        '1girl, solo',
      );
      expect(
        container.read(generationParamsNotifierProvider).negativePrompt,
        'blurry',
      );
      // Peer must have stepped back ONCE, not twice (still retains 'blurry' -> '' step).
      expect(negNotifier.canUndo, isTrue);

      // Single redo on main restores both faces, identical bundleId, projections, and caret.
      mainNotifier.redo();
      expect(mainNotifier.currentHistoryCaret, 6);
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).document,
        insertedMain.document,
      );
      expect(
        container.read(pillWorkspaceProvider(PillScopes.negative)).document,
        insertedNeg.document,
      );
      expect(
        container.read(generationParamsNotifierProvider).negativePrompt,
        insertedNeg.projection,
      );
    },
  );

  test(
    'R02 keyboard setText deletion and paired remove bind transactionId; single undo/redo restores both faces',
    () {
      final mainNotifier = container.read(
        pillWorkspaceProvider(PillScopes.main).notifier,
      );
      final negNotifier = container.read(
        pillWorkspaceProvider(PillScopes.negative).notifier,
      );
      insertPromptBlockBundleWithReader(
        container.read,
        scope: PillScopes.main,
        offset: 0,
        blockId: dualBlock.id,
      );
      final bundleId = container
          .read(pillWorkspaceProvider(PillScopes.main))
          .document
          .instances
          .values
          .single
          .bundleId;

      // R02 deletion via setText('') clears both faces under one transactionId.
      mainNotifier.setText('', userEdit: true);
      expect(mainNotifier.currentTransactionId, isNotNull);
      expect(
        negNotifier.currentTransactionId,
        mainNotifier.currentTransactionId,
      );
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).projection,
        isEmpty,
      );
      expect(
        container.read(pillWorkspaceProvider(PillScopes.negative)).projection,
        isEmpty,
      );
      expect(
        container.read(generationParamsNotifierProvider).negativePrompt,
        isEmpty,
      );

      // Single undo revives both faces with original bundleId and syncs negative prompt.
      mainNotifier.undo();
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).projection,
        'masterpiece, painterly',
      );
      expect(
        container.read(pillWorkspaceProvider(PillScopes.negative)).projection,
        'lowres, worst quality',
      );
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.main))
            .document
            .instances
            .values
            .single
            .bundleId,
        bundleId,
      );
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.negative))
            .document
            .instances
            .values
            .single
            .bundleId,
        bundleId,
      );
      expect(
        container.read(generationParamsNotifierProvider).negativePrompt,
        'lowres, worst quality',
      );

      // Single redo removes both faces again.
      mainNotifier.redo();
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).projection,
        isEmpty,
      );
      expect(
        container.read(pillWorkspaceProvider(PillScopes.negative)).projection,
        isEmpty,
      );
      expect(
        container.read(generationParamsNotifierProvider).negativePrompt,
        isEmpty,
      );

      // Undo from negative face also restores both faces symmetrically.
      negNotifier.undo();
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).projection,
        'masterpiece, painterly',
      );
      expect(
        container.read(pillWorkspaceProvider(PillScopes.negative)).projection,
        'lowres, worst quality',
      );

      // Explicit removePromptBlockBundleWithReader also pairs both faces.
      final marker = container
          .read(pillWorkspaceProvider(PillScopes.main))
          .document
          .instances
          .keys
          .single;
      removePromptBlockBundleWithReader(
        container.read,
        PillScopes.main,
        marker,
      );
      expect(mainNotifier.currentTransactionId, isNotNull);
      expect(
        negNotifier.currentTransactionId,
        mainNotifier.currentTransactionId,
      );
      mainNotifier.undo();
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).projection,
        'masterpiece, painterly',
      );
      expect(
        container.read(pillWorkspaceProvider(PillScopes.negative)).projection,
        'lowres, worst quality',
      );
    },
  );

  test(
    'peer subsequent edit — even reverting to identical document content — prevents false peer undo',
    () {
      final mainNotifier = container.read(
        pillWorkspaceProvider(PillScopes.main).notifier,
      );
      final negNotifier = container.read(
        pillWorkspaceProvider(PillScopes.negative).notifier,
      );
      insertPromptBlockBundleWithReader(
        container.read,
        scope: PillScopes.main,
        offset: 0,
        blockId: dualBlock.id,
      );
      final negDocAfterInsert = container
          .read(pillWorkspaceProvider(PillScopes.negative))
          .document;

      // User independently edits negative lane, then manually reverts it back
      // to the exact same text/document (new DraftHistory entry, txId == null).
      negNotifier.setText('${negDocAfterInsert.text}, extra', userEdit: true);
      negNotifier.closeTypingGroup();
      negNotifier.setText(negDocAfterInsert.text, userEdit: true);
      expect(
        container.read(pillWorkspaceProvider(PillScopes.negative)).document,
        negDocAfterInsert,
      );
      expect(negNotifier.currentTransactionId, isNull);

      // Undo on main MUST NOT mis-undo negative's newer history entry!
      mainNotifier.undo();
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).projection,
        isEmpty,
      );
      expect(
        container.read(pillWorkspaceProvider(PillScopes.negative)).document,
        negDocAfterInsert,
      );
      // Verify negative's own history top is still the manual revert (its undo
      // returns to ', extra', proving main.undo did NOT touch negative's stack).
      negNotifier.undo();
      expect(
        container.read(pillWorkspaceProvider(PillScopes.negative)).projection,
        contains('extra'),
      );
    },
  );

  test(
    'character paired lanes sync unmounted character negative prompt on insert, undo, and redo',
    () {
      container.read(characterPromptNotifierProvider);
      final posNotifier = container.read(
        pillWorkspaceProvider(PillScopes.charPos('c1')).notifier,
      );
      insertPromptBlockBundleWithReader(
        container.read,
        scope: PillScopes.charPos('c1'),
        offset: 0,
        blockId: dualBlock.id,
      );
      expect(
        container
            .read(characterPromptNotifierProvider)
            .characters
            .single
            .negativePrompt,
        'lowres, worst quality',
      );

      posNotifier.undo();
      expect(
        container
            .read(characterPromptNotifierProvider)
            .characters
            .single
            .prompt,
        isEmpty,
      );
      expect(
        container
            .read(characterPromptNotifierProvider)
            .characters
            .single
            .negativePrompt,
        isEmpty,
      );

      posNotifier.redo();
      expect(
        container
            .read(characterPromptNotifierProvider)
            .characters
            .single
            .prompt,
        'masterpiece, painterly',
      );
      expect(
        container
            .read(characterPromptNotifierProvider)
            .characters
            .single
            .negativePrompt,
        'lowres, worst quality',
      );
    },
  );

  test(
    'dual-sided plain-text insertion binds transactionId and undoes/redoes both faces and caret',
    () {
      final mainNotifier = container.read(
        pillWorkspaceProvider(PillScopes.main).notifier,
      );
      final negNotifier = container.read(
        pillWorkspaceProvider(PillScopes.negative).notifier,
      );
      final caretAfter = insertPromptBlockAsTextWithReader(
        container.read,
        scope: PillScopes.main,
        offset: 0,
        blockId: dualBlock.id,
      );
      expect(caretAfter, 'masterpiece, painterly'.length);
      expect(mainNotifier.currentTransactionId, isNotNull);
      expect(
        negNotifier.currentTransactionId,
        mainNotifier.currentTransactionId,
      );
      expect(
        container.read(generationParamsNotifierProvider).negativePrompt,
        'lowres, worst quality',
      );

      mainNotifier.undo();
      expect(mainNotifier.currentHistoryCaret, 0);
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).projection,
        isEmpty,
      );
      expect(
        container.read(pillWorkspaceProvider(PillScopes.negative)).projection,
        isEmpty,
      );
      expect(
        container.read(generationParamsNotifierProvider).negativePrompt,
        isEmpty,
      );

      mainNotifier.redo();
      expect(mainNotifier.currentHistoryCaret, 'masterpiece, painterly'.length);
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).projection,
        'masterpiece, painterly',
      );
      expect(
        container.read(pillWorkspaceProvider(PillScopes.negative)).projection,
        'lowres, worst quality',
      );
    },
  );

  group('P1-5: unmounted peer/target plain-text preservation and undo restore', () {
    test(
      'paired bundle insert preserves unmounted negative plain text and single undo/redo restores original text',
      () async {
        final storage = PromptBlockStorage(hivePath: tempDir.path);
        await storage.init();
        final seededContainer = ProviderContainer(
          overrides: [
            promptBlockStorageProvider.overrideWithValue(storage),
            promptBlockRepositoryProvider.overrideWithValue(
              PromptBlockRepository(storage),
            ),
            localStorageServiceProvider.overrideWithValue(_MemorySettings()),
            characterPromptRepositoryProvider.overrideWithValue(
              _MemoryCharactersRepo(),
            ),
            generationParamsNotifierProvider.overrideWith(
              () => _FakeGenerationParamsNotifier(
                initialPrompt: 'existing main',
                initialNegativePrompt: 'lowres, bad anatomy',
              ),
            ),
          ],
        );
        addTearDown(seededContainer.dispose);
        await seededContainer.read(promptBlockLibraryNotifierProvider.future);
        seededContainer.read(generationParamsNotifierProvider);

        // Main lane is mounted; negative lane is unmounted with no Hive record.
        final mainNotifier = seededContainer.read(
          pillWorkspaceProvider(PillScopes.main).notifier,
        );
        mainNotifier.setText('existing main', userEdit: true);
        expect(
          seededContainer.exists(pillWorkspaceProvider(PillScopes.negative)),
          isFalse,
        );

        // Dual-sided pill insert appends to existing negative text rather than overwriting it.
        insertPromptBlockBundleWithReader(
          seededContainer.read,
          scope: PillScopes.main,
          offset: 'existing main'.length,
          blockId: dualBlock.id,
        );
        expect(
          seededContainer.read(generationParamsNotifierProvider).negativePrompt,
          'lowres, bad anatomy, lowres, worst quality',
        );
        expect(
          seededContainer
              .read(pillWorkspaceProvider(PillScopes.negative))
              .projection,
          'lowres, bad anatomy, lowres, worst quality',
        );

        // Single undo restores both faces back to their original pre-insert text.
        mainNotifier.undo();
        expect(
          seededContainer
              .read(pillWorkspaceProvider(PillScopes.main))
              .projection,
          'existing main',
        );
        expect(
          seededContainer
              .read(pillWorkspaceProvider(PillScopes.negative))
              .projection,
          'lowres, bad anatomy',
        );
        expect(
          seededContainer
              .read(pillWorkspaceProvider(PillScopes.negative))
              .document
              .instances,
          isEmpty,
        );
        expect(
          seededContainer.read(generationParamsNotifierProvider).negativePrompt,
          'lowres, bad anatomy',
        );

        // Single redo brings back both faces without losing baseline text.
        mainNotifier.redo();
        expect(
          seededContainer.read(generationParamsNotifierProvider).negativePrompt,
          'lowres, bad anatomy, lowres, worst quality',
        );
      },
    );

    test(
      'paired plain-text insertion from negative preserves unmounted main plain text and undo restores original main text',
      () async {
        final storage = PromptBlockStorage(hivePath: tempDir.path);
        await storage.init();
        final seededContainer = ProviderContainer(
          overrides: [
            promptBlockStorageProvider.overrideWithValue(storage),
            promptBlockRepositoryProvider.overrideWithValue(
              PromptBlockRepository(storage),
            ),
            localStorageServiceProvider.overrideWithValue(_MemorySettings()),
            characterPromptRepositoryProvider.overrideWithValue(
              _MemoryCharactersRepo(),
            ),
            generationParamsNotifierProvider.overrideWith(
              () => _FakeGenerationParamsNotifier(
                initialPrompt: 'existing main',
                initialNegativePrompt: 'existing neg',
              ),
            ),
          ],
        );
        addTearDown(seededContainer.dispose);
        await seededContainer.read(promptBlockLibraryNotifierProvider.future);
        seededContainer.read(generationParamsNotifierProvider);

        final negNotifier = seededContainer.read(
          pillWorkspaceProvider(PillScopes.negative).notifier,
        );
        negNotifier.setText('existing neg', userEdit: true);
        expect(
          seededContainer.exists(pillWorkspaceProvider(PillScopes.main)),
          isFalse,
        );

        insertPromptBlockAsTextWithReader(
          seededContainer.read,
          scope: PillScopes.negative,
          offset: 'existing neg'.length,
          blockId: dualBlock.id,
        );
        expect(
          seededContainer.read(generationParamsNotifierProvider).prompt,
          'existing main, masterpiece, painterly',
        );
        expect(
          seededContainer
              .read(pillWorkspaceProvider(PillScopes.negative))
              .projection,
          'existing neg, lowres, worst quality',
        );

        negNotifier.undo();
        expect(
          seededContainer.read(generationParamsNotifierProvider).prompt,
          'existing main',
        );
        expect(
          seededContainer
              .read(pillWorkspaceProvider(PillScopes.main))
              .projection,
          'existing main',
        );
        expect(
          seededContainer
              .read(pillWorkspaceProvider(PillScopes.negative))
              .projection,
          'existing neg',
        );
      },
    );

    test(
      'paired insertion on character lanes preserves unmounted character positive/negative plain text and undo restores both',
      () async {
        final storage = PromptBlockStorage(hivePath: tempDir.path);
        await storage.init();
        final seededContainer = ProviderContainer(
          overrides: [
            promptBlockStorageProvider.overrideWithValue(storage),
            promptBlockRepositoryProvider.overrideWithValue(
              PromptBlockRepository(storage),
            ),
            localStorageServiceProvider.overrideWithValue(_MemorySettings()),
            characterPromptRepositoryProvider.overrideWithValue(
              _MemoryCharactersRepo(
                initial: const CharacterPromptConfig(
                  characters: [
                    CharacterPrompt(
                      id: 'c1',
                      name: 'Hero',
                      prompt: 'hero_pos',
                      negativePrompt: 'hero_neg',
                    ),
                  ],
                ),
              ),
            ),
            generationParamsNotifierProvider.overrideWith(
              _FakeGenerationParamsNotifier.new,
            ),
          ],
        );
        addTearDown(seededContainer.dispose);
        await seededContainer.read(promptBlockLibraryNotifierProvider.future);
        seededContainer.read(characterPromptNotifierProvider);

        expect(
          seededContainer.exists(
            pillWorkspaceProvider(PillScopes.charPos('c1')),
          ),
          isFalse,
        );
        expect(
          seededContainer.exists(
            pillWorkspaceProvider(PillScopes.charNeg('c1')),
          ),
          isFalse,
        );

        insertPromptBlockBundleWithReader(
          seededContainer.read,
          scope: PillScopes.charPos('c1'),
          offset: 'hero_pos'.length,
          blockId: dualBlock.id,
        );
        final posNotifier = seededContainer.read(
          pillWorkspaceProvider(PillScopes.charPos('c1')).notifier,
        );
        expect(
          seededContainer
              .read(pillWorkspaceProvider(PillScopes.charPos('c1')))
              .projection,
          'hero_pos, masterpiece, painterly',
        );
        expect(
          seededContainer
              .read(characterPromptNotifierProvider)
              .characters
              .single
              .negativePrompt,
          'hero_neg, lowres, worst quality',
        );

        posNotifier.undo();
        expect(
          seededContainer
              .read(pillWorkspaceProvider(PillScopes.charPos('c1')))
              .projection,
          'hero_pos',
        );
        expect(
          seededContainer
              .read(characterPromptNotifierProvider)
              .characters
              .single
              .prompt,
          'hero_pos',
        );
        expect(
          seededContainer
              .read(characterPromptNotifierProvider)
              .characters
              .single
              .negativePrompt,
          'hero_neg',
        );
      },
    );

    test(
      'mounted empty lane cleared by user is never re-seeded with stale external text',
      () async {
        final storage = PromptBlockStorage(hivePath: tempDir.path);
        await storage.init();
        final seededContainer = ProviderContainer(
          overrides: [
            promptBlockStorageProvider.overrideWithValue(storage),
            promptBlockRepositoryProvider.overrideWithValue(
              PromptBlockRepository(storage),
            ),
            localStorageServiceProvider.overrideWithValue(_MemorySettings()),
            characterPromptRepositoryProvider.overrideWithValue(
              _MemoryCharactersRepo(),
            ),
            generationParamsNotifierProvider.overrideWith(
              () => _FakeGenerationParamsNotifier(
                initialPrompt: 'existing main',
                initialNegativePrompt: 'stale-cleared-neg',
              ),
            ),
          ],
        );
        addTearDown(seededContainer.dispose);
        await seededContainer.read(promptBlockLibraryNotifierProvider.future);
        seededContainer.read(generationParamsNotifierProvider);

        final negNotifier = seededContainer.read(
          pillWorkspaceProvider(PillScopes.negative).notifier,
        );
        negNotifier.setText('', userEdit: true);

        seededContainer
            .read(promptBlockTransactionCoordinatorProvider)
            .seedScopeFromPlainTextIfUnmounted(PillScopes.negative);
        expect(
          seededContainer
              .read(pillWorkspaceProvider(PillScopes.negative))
              .projection,
          isEmpty,
        );
      },
    );

    testWidgets(
      'insertGenerationDockBlock preserves unmounted negative/main/character plain text for both single-sided and dual-sided blocks and supports single undo restore',
      (tester) async {
        Future<T> drive<T>(Future<T> task) async {
          var settled = false;
          final result = task.whenComplete(() => settled = true);
          for (var i = 0; i < 300 && !settled; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 5)),
            );
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(
            settled,
            isTrue,
            reason: 'Isolated Hive operation did not complete',
          );
          return result;
        }

        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await drive(Hive.close());
        });
        final storage = PromptBlockStorage(hivePath: tempDir.path);
        await drive(storage.init());
        final singleBlock = await drive(
          container
              .read(promptBlockLibraryNotifierProvider.notifier)
              .createBlock(title: '单面画风块', content: 'solo_tag'),
        );

        late WidgetRef widgetRef;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              promptBlockStorageProvider.overrideWithValue(storage),
              promptBlockRepositoryProvider.overrideWithValue(
                PromptBlockRepository(storage),
              ),
              localStorageServiceProvider.overrideWithValue(_MemorySettings()),
              characterPromptRepositoryProvider.overrideWithValue(
                _MemoryCharactersRepo(
                  initial: const CharacterPromptConfig(
                    characters: [
                      CharacterPrompt(
                        id: 'c1',
                        name: 'Hero',
                        prompt: 'hero_pos',
                        negativePrompt: 'hero_neg',
                      ),
                    ],
                  ),
                ),
              ),
              generationParamsNotifierProvider.overrideWith(
                () => _FakeGenerationParamsNotifier(
                  initialPrompt: 'existing main',
                  initialNegativePrompt: 'lowres, bad anatomy',
                ),
              ),
              authNotifierProvider.overrideWith(_OfflineAuthNotifier.new),
              imageGenerationNotifierProvider.overrideWith(
                _IdleImageGenerationNotifier.new,
              ),
              generationPlatformProvider.overrideWithValue(
                const _MemoryGenerationPlatform(),
              ),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                widgetRef = ref;
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        await drive(widgetRef.read(promptBlockLibraryNotifierProvider.future));
        widgetRef.read(generationParamsNotifierProvider);
        widgetRef.read(characterPromptNotifierProvider);

        // 1) Inserting a single-sided block from the dock into an unmounted
        //    main lane seeds main plain text and MUST NOT initialize or wipe
        //    unmounted negative plain text.
        await drive(
          insertGenerationDockBlock(
            widgetRef,
            singleBlock.id,
            fallbackScope: PillScopes.main,
          ),
        );
        expect(
          widgetRef.exists(pillWorkspaceProvider(PillScopes.negative)),
          isFalse,
        );
        expect(
          widgetRef.read(generationParamsNotifierProvider).prompt,
          'existing main, solo_tag',
        );
        expect(
          widgetRef.read(generationParamsNotifierProvider).negativePrompt,
          'lowres, bad anatomy',
        );
        widgetRef.read(pillWorkspaceProvider(PillScopes.main).notifier).undo();
        expect(
          widgetRef.read(generationParamsNotifierProvider).prompt,
          'existing main',
        );
        expect(
          widgetRef.read(generationParamsNotifierProvider).negativePrompt,
          'lowres, bad anatomy',
        );

        // 2) Inserting a dual-sided block from the dock appends to unmounted
        //    negative plain text and single undo restores both faces.
        await drive(
          insertGenerationDockBlock(
            widgetRef,
            dualBlock.id,
            fallbackScope: PillScopes.main,
          ),
        );
        expect(
          widgetRef.read(generationParamsNotifierProvider).prompt,
          'existing main, masterpiece, painterly',
        );
        expect(
          widgetRef.read(generationParamsNotifierProvider).negativePrompt,
          'lowres, bad anatomy, lowres, worst quality',
        );
        widgetRef.read(pillWorkspaceProvider(PillScopes.main).notifier).undo();
        expect(
          widgetRef.read(generationParamsNotifierProvider).prompt,
          'existing main',
        );
        expect(
          widgetRef.read(generationParamsNotifierProvider).negativePrompt,
          'lowres, bad anatomy',
        );

        // 3) Inserting a dual-sided block as text into an unmounted character
        //    positive lane preserves both character positive and negative
        //    plain text, and single undo restores both.
        await drive(
          insertGenerationDockBlock(
            widgetRef,
            dualBlock.id,
            fallbackScope: PillScopes.charPos('c1'),
            asText: true,
          ),
        );
        expect(
          widgetRef
              .read(characterPromptNotifierProvider)
              .characters
              .single
              .prompt,
          'hero_pos, masterpiece, painterly',
        );
        expect(
          widgetRef
              .read(characterPromptNotifierProvider)
              .characters
              .single
              .negativePrompt,
          'hero_neg, lowres, worst quality',
        );
        widgetRef
            .read(pillWorkspaceProvider(PillScopes.charPos('c1')).notifier)
            .undo();
        expect(
          widgetRef
              .read(characterPromptNotifierProvider)
              .characters
              .single
              .prompt,
          'hero_pos',
        );
        expect(
          widgetRef
              .read(characterPromptNotifierProvider)
              .characters
              .single
              .negativePrompt,
          'hero_neg',
        );
      },
    );
  });
}
