import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/network/dio_client.dart';
import 'package:nai_launcher/core/services/desktop_app_shutdown_service.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/pill_workspace_storage.dart';
import 'package:nai_launcher/core/tag_expansion/tag_semantics_store.dart';
import 'package:nai_launcher/core/wiki/visible_tag_translation_cache.dart';
import 'package:nai_launcher/data/models/character/character_prompt.dart';
import 'package:nai_launcher/data/models/prompt_block/pill_document.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block.dart';
import 'package:nai_launcher/data/repositories/character_prompt_repository.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/pill_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_auto_translation_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/tips_provider.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_contract.dart';
import 'package:nai_launcher/presentation/widgets/common/text_editing_shortcuts.dart';
import 'package:nai_launcher/presentation/wiring/generation_editor_wiring.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/app_logger_test_isolation.dart';
import '../../helpers/empty_tag_expansion.dart';
import '../../helpers/generation_drop_platform.dart';
import '../../helpers/studio_capture_fonts.dart';

class _IsolatedPathProvider extends PathProviderPlatform {
  _IsolatedPathProvider(this.rootPath);

  final String rootPath;

  @override
  Future<String?> getApplicationSupportPath() async =>
      p.join(rootPath, 'support');

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      p.join(rootPath, 'documents');

  @override
  Future<String?> getTemporaryPath() async => p.join(rootPath, 'tmp');
}

class _IdleGeneration extends ImageGenerationNotifier {
  @override
  ImageGenerationState build() => const ImageGenerationState();
}

class _FixedBlockLibrary extends PromptBlockLibraryNotifier {
  _FixedBlockLibrary(this._blocks);

  final List<PromptBlock> _blocks;

  @override
  Future<PromptBlockLibraryState> build() async =>
      PromptBlockLibraryState(blocks: _blocks, folders: const []);
}

class _DelayedPromptStorage extends LocalStorageService {
  _DelayedPromptStorage({
    String initialPrompt = '',
    String initialNegative = '',
  }) : _lastPrompt = initialPrompt,
       _lastNegative = initialNegative;

  String _lastPrompt;
  String _lastNegative;
  final List<String> promptWrites = [];
  final List<String> negativeWrites = [];
  final List<Completer<void>> promptGates = [];
  final List<Completer<void>> negativeGates = [];

  @override
  String getLastPrompt() => _lastPrompt;

  @override
  String getLastNegativePrompt() => _lastNegative;

  @override
  Future<void> setLastPrompt(String prompt) async {
    promptWrites.add('start:$prompt');
    if (promptGates.isNotEmpty) {
      await promptGates.removeAt(0).future;
    }
    _lastPrompt = prompt;
    promptWrites.add('done:$prompt');
  }

  @override
  Future<void> setLastNegativePrompt(String negativePrompt) async {
    negativeWrites.add('start:$negativePrompt');
    if (negativeGates.isNotEmpty) {
      await negativeGates.removeAt(0).future;
    }
    _lastNegative = negativePrompt;
    negativeWrites.add('done:$negativePrompt');
  }
}

class _DelayedPillStorage extends PillWorkspaceStorage {
  final Map<String, Completer<void>> gates = {};
  final List<String> operations = [];

  @override
  Future<void> writeRaw(String key, String encoded) async {
    operations.add('start:$key');
    final gate = gates.remove(key);
    if (gate != null) {
      await gate.future;
    }
    await super.writeRaw(key, encoded);
    operations.add('done:$key');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await loadStudioCaptureFonts();
    AppLoggerTestIsolation.setUp();
  });
  tearDownAll(AppLoggerTestIsolation.tearDown);

  late Directory tempRoot;
  late PathProviderPlatform previousPaths;

  Future<void> openBoxes(Directory hiveDir) async {
    Hive.init(hiveDir.path);
    await Hive.openBox(StorageKeys.settingsBox);
    await Hive.openBox<String>(PillWorkspaceStorage.boxName);
  }

  Future<ProviderContainer> createContainer({
    List<PromptBlock> blocks = const [],
    List<Override> extraOverrides = const [],
    bool awaitBlockLibrary = true,
  }) async {
    final container = ProviderContainer(
      overrides: [
        emptyTagExpansionOverride,
        bundledPromptTagNamesProvider.overrideWith((_) async => const {}),
        supplementalTagNamesProvider.overrideWith((_) async => const {}),
        savedTagNamesProvider.overrideWith((_, __) async => const {}),
        dioClientProvider.overrideWith((_) => throw StateError('offline')),
        imageGenerationDioClientProvider.overrideWith(
          (_) => throw StateError('offline'),
        ),
        imageGenerationNotifierProvider.overrideWith(_IdleGeneration.new),
        promptBlockLibraryNotifierProvider.overrideWith(
          () => _FixedBlockLibrary(blocks),
        ),
        tipDeckProvider.overrideWithValue(TipDeck(seed: 19)),
        tipEpochProvider.overrideWith((_) => Stream.value(0)),
        ...extraOverrides,
      ],
    );
    if (awaitBlockLibrary) {
      await container.read(promptBlockLibraryNotifierProvider.future);
    }
    return container;
  }

  Future<void> mountEditor(
    WidgetTester t,
    ProviderContainer container, {
    required GenEditorTarget target,
    String? characterId,
  }) async {
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: GeistTheme.light,
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: TextEditingShortcuts(
              child: SizedBox(
                width: 420,
                height: 360,
                child: GenerationEditorWiring(
                  target: target,
                  characterId: characterId,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pump();
    await t.pump();
  }

  Future<void> drain(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await t.pump();
    }
  }

  Future<void> closeBoxesWithPump(
    WidgetTester t, {
    bool backgroundShutdown = false,
  }) async {
    var done = false;
    Object? error;
    await t.runAsync(() async {
      unawaited(
        (backgroundShutdown
                ? DesktopAppShutdownService.prepareBackgroundShutdown().then(
                    (_) => Hive.close(),
                  )
                : Hive.close())
            .then<void>(
              (_) => done = true,
              onError: (Object e) {
                error = e;
                done = true;
              },
            ),
      );
    });
    for (var i = 0; i < 250 && !done; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 6)),
      );
      await t.pump();
    }
    expect(error, isNull);
    expect(done, isTrue);
  }

  setUp(() async {
    prepareGenerationDropTestPlatform();
    SharedPreferences.setMockInitialValues({});
    DesktopAppShutdownService.resetForTesting();
    tempRoot = await Directory.systemTemp.createTemp('draft_pending_write_');
    previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _IsolatedPathProvider(tempRoot.path);
  });

  tearDown(() async {
    DesktopAppShutdownService.resetForTesting();
    for (final scope in [
      PillScopes.main,
      PillScopes.negative,
      PillScopes.charPos('char-1'),
      PillScopes.charNeg('char-1'),
      PillScopes.charPos('char-2'),
      PillScopes.charNeg('char-2'),
    ]) {
      PillWorkspaceNotifier.forgetScope(scope);
    }
    await Hive.close();
    PathProviderPlatform.instance = previousPaths;
    if (await tempRoot.exists()) {
      try {
        await tempRoot.delete(recursive: true);
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 80));
        if (await tempRoot.exists()) {
          await tempRoot.delete(recursive: true);
        }
      }
    }
  });

  group(
    'P1-2 & P3-1 · GenerationParamsNotifier pending microtask, reset & same-value flush',
    () {
      test(
        'cold-start updatePrompt/updateNegativePrompt microtasks and lazy PillWorkspaceStorage writes are awaited by shutdown',
        () async {
          final hiveDir = Directory(p.join(tempRoot.path, 'cold_microtask'))
            ..createSync(recursive: true);
          await openBoxes(hiveDir);

          final promptStorage = _DelayedPromptStorage();
          final pillStorage = _DelayedPillStorage();
          final container = await createContainer(
            awaitBlockLibrary: false,
            extraOverrides: [
              localStorageServiceProvider.overrideWithValue(promptStorage),
              pillWorkspaceStorageProvider.overrideWithValue(pillStorage),
            ],
          );
          addTearDown(container.dispose);

          // Cold start: pillWorkspaceProvider has never been mounted/read yet.
          expect(container.exists(pillWorkspaceNotifierProvider), isFalse);
          expect(
            container.exists(pillWorkspaceProvider(PillScopes.negative)),
            isFalse,
          );

          final notifier = container.read(
            generationParamsNotifierProvider.notifier,
          );
          final posGate = Completer<void>();
          final negGate = Completer<void>();
          final pillPosGate = Completer<void>();
          promptStorage.promptGates.add(posGate);
          promptStorage.negativeGates.add(negGate);
          pillStorage.gates['pillworkspace:main'] = pillPosGate;

          // Metadata-import style async microtask updates immediately followed by shutdown.
          notifier.updatePrompt('imported-pos');
          notifier.updateNegativePrompt('imported-neg');

          var shutdownDone = false;
          final shutdownFuture =
              DesktopAppShutdownService.prepareBackgroundShutdown().then(
                (_) => shutdownDone = true,
              );
          await Future<void>.delayed(Duration.zero);
          expect(shutdownDone, isFalse);
          expect(promptStorage.promptWrites, ['start:imported-pos']);
          // Immediate writes are serialized in submission order.
          expect(promptStorage.negativeWrites, isEmpty);
          posGate.complete();
          await Future<void>.delayed(Duration.zero);
          expect(promptStorage.promptWrites, [
            'start:imported-pos',
            'done:imported-pos',
          ]);
          expect(promptStorage.negativeWrites, ['start:imported-neg']);
          expect(shutdownDone, isFalse);
          negGate.complete();
          await Future<void>.delayed(Duration.zero);
          // Must still wait for the lazily-initialized PillWorkspaceStorage write.
          expect(shutdownDone, isFalse);
          expect(pillStorage.operations, contains('start:pillworkspace:main'));

          pillPosGate.complete();
          await shutdownFuture;
          expect(shutdownDone, isTrue);
          expect(promptStorage.getLastPrompt(), 'imported-pos');
          expect(promptStorage.getLastNegativePrompt(), 'imported-neg');
          expect(
            PillWorkspaceStorage().tryLoadSync(PillScopes.main)?.text,
            'imported-pos',
          );
          expect(
            PillWorkspaceStorage().tryLoadSync(PillScopes.negative)?.text,
            'imported-neg',
          );
        },
      );

      test(
        'reset cancels armed 300ms prompt debounce and same-value updatePromptImmediately flushes pending write',
        () async {
          final hiveDir = Directory(p.join(tempRoot.path, 'reset_same_value'))
            ..createSync(recursive: true);
          await openBoxes(hiveDir);

          final promptStorage = _DelayedPromptStorage(
            initialPrompt: 'saved-pos',
            initialNegative: 'saved-neg',
          );
          final container = await createContainer(
            extraOverrides: [
              localStorageServiceProvider.overrideWithValue(promptStorage),
            ],
          );
          addTearDown(container.dispose);

          final notifier = container.read(
            generationParamsNotifierProvider.notifier,
          );

          // 1. Same-value immediate write while debounced edit is still pending must persist now.
          container
              .read(pillWorkspaceProvider(PillScopes.main).notifier)
              .setText('pending-pos', userEdit: true);
          container
              .read(pillWorkspaceProvider(PillScopes.negative).notifier)
              .setText('pending-neg', userEdit: true);
          notifier.updatePromptFromPill('pending-pos');
          notifier.updateNegativePromptFromPill('pending-neg');
          await Future<void>.microtask(() {});

          expect(promptStorage.getLastPrompt(), 'saved-pos');
          expect(promptStorage.getLastNegativePrompt(), 'saved-neg');

          notifier.updatePromptImmediately('pending-pos');
          notifier.updateNegativePromptImmediately('pending-neg');
          await notifier.flushPendingGenerationState();

          expect(promptStorage.getLastPrompt(), 'pending-pos');
          expect(promptStorage.getLastNegativePrompt(), 'pending-neg');

          // 2. reset() while a new 300ms debounce is armed must clear pending values and never resurrect them.
          container
              .read(pillWorkspaceProvider(PillScopes.main).notifier)
              .setText('stale-before-reset-pos', userEdit: true);
          container
              .read(pillWorkspaceProvider(PillScopes.negative).notifier)
              .setText('stale-before-reset-neg', userEdit: true);
          notifier.updatePromptFromPill('stale-before-reset-pos');
          notifier.updateNegativePromptFromPill('stale-before-reset-neg');
          await Future<void>.microtask(() {});

          notifier.reset();
          await Future<void>.delayed(const Duration(milliseconds: 350));
          await notifier.flushPendingGenerationState();

          expect(promptStorage.getLastPrompt(), '');
          expect(promptStorage.getLastNegativePrompt(), '');
          expect(container.read(generationParamsNotifierProvider).prompt, '');
          expect(
            container.read(generationParamsNotifierProvider).negativePrompt,
            '',
          );
          expect(
            container
                .read(pillWorkspaceProvider(PillScopes.main))
                .document
                .text,
            '',
          );
          expect(
            container
                .read(pillWorkspaceProvider(PillScopes.negative))
                .document
                .text,
            '',
          );
        },
      );
    },
  );

  group(
    'P1-4 · CharacterPromptNotifier external write protection & structured document safety',
    () {
      testWidgets(
        'blur microtask and restart remount never overwrite later external CharacterPromptNotifier update',
        (t) async {
          final hiveDir = Directory(p.join(tempRoot.path, 'char_blur_external'))
            ..createSync(recursive: true);
          await t.runAsync(() => openBoxes(hiveDir));

          const charId = 'char-1';
          final posScope = PillScopes.charPos(charId);

          final first = (await t.runAsync(() async {
            await CharacterPromptRepository().save(
              const CharacterPromptConfig(
                characters: [
                  CharacterPrompt(
                    id: charId,
                    name: 'Hero',
                    prompt: 'initial',
                    negativePrompt: 'init-neg',
                  ),
                ],
              ),
            );
            await PillWorkspaceStorage().persist(
              posScope,
              const PillDocument(text: 'initial', instances: {}),
            );
            return createContainer();
          }))!;

          await mountEditor(
            t,
            first,
            target: const GenEditorTarget.character(0),
            characterId: charId,
          );

          // User types, then blurs (scheduling closeTypingGroup microtask) and an external
          // updateCharacter arrives before the microtask runs.
          await t.enterText(find.byType(EditableText), 'old-typing');
          FocusManager.instance.primaryFocus?.unfocus();
          final current = first
              .read(characterPromptNotifierProvider)
              .findCharacterById(charId)!;
          first
              .read(characterPromptNotifierProvider.notifier)
              .updateCharacter(current.copyWith(prompt: 'external-latest'));

          await t.pump();
          await t.pump(const Duration(milliseconds: 350));

          expect(
            first
                .read(characterPromptNotifierProvider)
                .findCharacterById(charId)!
                .prompt,
            'external-latest',
          );

          await closeBoxesWithPump(t, backgroundShutdown: true);
          await t.pumpWidget(const SizedBox.shrink());
          first.dispose();

          // Restart AND mount the real character editor: external-latest must survive mount.
          final second = (await t.runAsync(() async {
            await openBoxes(hiveDir);
            return createContainer();
          }))!;

          expect(
            second
                .read(characterPromptNotifierProvider)
                .findCharacterById(charId)!
                .prompt,
            'external-latest',
          );
          expect(
            PillWorkspaceStorage().tryLoadSync(posScope)?.text,
            'external-latest',
          );

          await mountEditor(
            t,
            second,
            target: const GenEditorTarget.character(0),
            characterId: charId,
          );
          await t.pump(const Duration(milliseconds: 350));

          expect(
            t.widget<EditableText>(find.byType(EditableText)).controller.text,
            'external-latest',
          );
          expect(
            second
                .read(characterPromptNotifierProvider)
                .findCharacterById(charId)!
                .prompt,
            'external-latest',
          );

          await t.pumpWidget(const SizedBox.shrink());
          second.dispose();
          await drain(t);
          await closeBoxesWithPump(t);
          expect(t.takeException(), isNull);
        },
      );

      testWidgets(
        'external character update while editor is unmounted updates stored pill lane so later mount does not revert',
        (t) async {
          final hiveDir = Directory(
            p.join(tempRoot.path, 'char_unmounted_external'),
          )..createSync(recursive: true);
          await t.runAsync(() => openBoxes(hiveDir));

          const charId = 'char-1';
          final posScope = PillScopes.charPos(charId);

          final first = (await t.runAsync(() async {
            await CharacterPromptRepository().save(
              const CharacterPromptConfig(
                characters: [
                  CharacterPrompt(
                    id: charId,
                    name: 'Hero',
                    prompt: 'edit-1',
                    negativePrompt: '',
                  ),
                ],
              ),
            );
            await PillWorkspaceStorage().persist(
              posScope,
              const PillDocument(text: 'edit-1', instances: {}),
            );
            return createContainer();
          }))!;

          // Character editor is NOT mounted in this session; external caller updates prompt.
          expect(first.exists(pillWorkspaceProvider(posScope)), isFalse);
          final current = first
              .read(characterPromptNotifierProvider)
              .findCharacterById(charId)!;
          first
              .read(characterPromptNotifierProvider.notifier)
              .updateCharacter(current.copyWith(prompt: 'external-2'));

          await closeBoxesWithPump(t, backgroundShutdown: true);
          first.dispose();

          // Cold restart and mount character editor.
          final second = (await t.runAsync(() async {
            await openBoxes(hiveDir);
            return createContainer();
          }))!;

          await mountEditor(
            t,
            second,
            target: const GenEditorTarget.character(0),
            characterId: charId,
          );
          await t.pump(const Duration(milliseconds: 350));

          expect(
            PillWorkspaceStorage().tryLoadSync(posScope)?.text,
            'external-2',
          );
          expect(
            t.widget<EditableText>(find.byType(EditableText)).controller.text,
            'external-2',
          );
          expect(
            second
                .read(characterPromptNotifierProvider)
                .findCharacterById(charId)!
                .prompt,
            'external-2',
          );

          await t.pumpWidget(const SizedBox.shrink());
          second.dispose();
          await drain(t);
          await closeBoxesWithPump(t);
          expect(t.takeException(), isNull);
        },
      );

      test(
        'metadata-only character edits and equal-projection updates keep structured pill document intact without build-time mutations',
        () async {
          final hiveDir = Directory(
            p.join(tempRoot.path, 'char_structured_safe'),
          )..createSync(recursive: true);
          await openBoxes(hiveDir);

          final now = DateTime.utc(2026, 12, 25);
          final block = PromptBlock(
            id: 'blk-char-style',
            title: 'CharStyle',
            content: 'watercolor, soft light',
            createdAt: now,
            updatedAt: now,
          );
          const charId = 'char-1';
          final posScope = PillScopes.charPos(charId);
          const marker = '\uE000';
          const structuredDoc = PillDocument(
            text: '$marker, tail',
            instances: {marker: PillInstance(blockId: 'blk-char-style')},
          );

          await CharacterPromptRepository().save(
            const CharacterPromptConfig(
              globalAiChoice: false,
              characters: [
                CharacterPrompt(
                  id: charId,
                  name: 'Hero',
                  prompt: 'watercolor, soft light, tail',
                  negativePrompt: '',
                  // Leave customPosition null so build() normalizes positions without touching pill providers.
                  positionMode: CharacterPositionMode.custom,
                ),
                CharacterPrompt(
                  id: 'char-2',
                  name: 'Sidekick',
                  prompt: '1boy',
                  negativePrompt: '',
                ),
              ],
            ),
          );
          await PillWorkspaceStorage().persist(posScope, structuredDoc);

          final container = await createContainer(blocks: [block]);
          addTearDown(container.dispose);

          // Reading characterPromptNotifierProvider triggers build() + position normalization;
          // must NOT initialize or mutate pillWorkspaceProvider during build.
          final initialConfig = container.read(characterPromptNotifierProvider);
          expect(initialConfig.characters, hasLength(2));
          expect(container.exists(pillWorkspaceProvider(posScope)), isFalse);

          // Now load the structured pill lane and perform metadata-only updates.
          final beforeDoc = container
              .read(pillWorkspaceProvider(posScope))
              .document;
          expect(beforeDoc.text, '$marker, tail');
          expect(beforeDoc.instances.containsKey(marker), isTrue);

          final charNotifier = container.read(
            characterPromptNotifierProvider.notifier,
          );
          final c1 = container
              .read(characterPromptNotifierProvider)
              .findCharacterById(charId)!;

          // Rename, toggle enabled, change gender, move position, reorder, globalAiChoice:
          // none may flatten the structured pill document to plain text.
          charNotifier.updateCharacter(
            c1.copyWith(
              name: 'Hero Renamed',
              nameIsCustom: true,
              gender: CharacterGender.male,
              customPosition: const CharacterPosition(
                mode: CharacterPositionMode.custom,
                row: 0.25,
                column: 0.75,
              ),
            ),
          );
          charNotifier.toggleCharacterEnabled(charId);
          charNotifier.reorderCharacters(0, 2);
          charNotifier.setGlobalAiChoice(true);

          // Equal-projection replaceAll preserving character ID must also keep structured pills.
          charNotifier.replaceAll(
            container.read(characterPromptNotifierProvider).characters,
          );

          final afterDoc = container
              .read(pillWorkspaceProvider(posScope))
              .document;
          expect(afterDoc.text, '$marker, tail');
          expect(afterDoc.instances.containsKey(marker), isTrue);
          expect(
            container.read(pillWorkspaceProvider(posScope)).projection,
            'watercolor, soft light, tail',
          );

          // Only when external prompt text actually diverges should the lane sync to the new text.
          final latestC1 = container
              .read(characterPromptNotifierProvider)
              .findCharacterById(charId)!;
          charNotifier.updateCharacter(
            latestC1.copyWith(prompt: 'brand-new-plain-prompt'),
          );
          await charNotifier.flushPendingSave();
          expect(
            CharacterPromptRepository()
                .load()
                .findCharacterById(charId)!
                .prompt,
            'brand-new-plain-prompt',
          );
          expect(
            container.read(pillWorkspaceProvider(posScope)).document.text,
            'brand-new-plain-prompt',
          );
          expect(
            container.read(pillWorkspaceProvider(posScope)).document.instances,
            isEmpty,
          );
        },
      );
    },
  );
}
