import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/network/dio_client.dart';
import 'package:nai_launcher/core/services/app_installation_service.dart';
import 'package:nai_launcher/core/services/desktop_app_shutdown_service.dart';
import 'package:nai_launcher/core/services/update_installer_service.dart';
import 'package:nai_launcher/core/shortcuts/default_shortcuts.dart';
import 'package:nai_launcher/core/shortcuts/shortcut_config.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/pill_workspace_storage.dart';
import 'package:nai_launcher/core/tag_expansion/tag_semantics_store.dart';
import 'package:nai_launcher/core/wiki/visible_tag_translation_cache.dart';
import 'package:nai_launcher/data/models/character/character_prompt.dart';
import 'package:nai_launcher/data/models/prompt_block/pill_document.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block.dart';
import 'package:nai_launcher/data/models/version/release_asset_info.dart';
import 'package:nai_launcher/data/repositories/character_prompt_repository.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/main.dart' show AppTrayListener, AppWindowListener;
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/pill_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_auto_translation_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/rag_provider.dart';
import 'package:nai_launcher/presentation/providers/shortcuts_provider.dart';
import 'package:nai_launcher/presentation/providers/tips_provider.dart';
import 'package:nai_launcher/presentation/providers/update_task_busy_provider.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_contract.dart';
import 'package:nai_launcher/presentation/widgets/common/text_editing_shortcuts.dart';
import 'package:nai_launcher/presentation/widgets/prompt/pills/prompt_pill_editor.dart';
import 'package:nai_launcher/presentation/widgets/prompt/unified/unified_prompt_config.dart';
import 'package:nai_launcher/presentation/widgets/shortcuts/shortcut_aware_widget.dart';
import 'package:nai_launcher/presentation/wiring/generation_editor_wiring.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_system.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tray_manager/tray_manager.dart';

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

class _DefaultShortcuts extends ShortcutConfigNotifier {
  @override
  Future<ShortcutConfig> build() async => ShortcutConfig.createDefault();
}

class _IdleRag extends RagController {
  @override
  RagStatus build() => const RagStatus();
}

class _DelayedPromptStorage extends LocalStorageService {
  String _lastPrompt = '';
  String _lastNegative = '';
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

class _DelayedCharacterRepository extends CharacterPromptRepository {
  _DelayedCharacterRepository(this._stored);

  CharacterPromptConfig _stored;
  int saveCalls = 0;
  final List<String> saveLog = [];
  final List<Completer<void>> saveGates = [];
  Completer<void>? onNextSaveStarted;

  CharacterPromptConfig get stored => _stored;

  @override
  CharacterPromptConfig load() => _stored;

  @override
  Future<bool> save(CharacterPromptConfig config) async {
    saveCalls += 1;
    final started = onNextSaveStarted;
    onNextSaveStarted = null;
    if (started != null && !started.isCompleted) {
      started.complete();
    }
    final summary = config.characters.map((c) => '${c.id}:${c.prompt}').join();
    saveLog.add('start:$summary');
    if (saveGates.isNotEmpty) {
      await saveGates.removeAt(0).future;
    }
    _stored = config;
    saveLog.add('done:$summary');
    return true;
  }

  @override
  Future<bool> clear() async {
    _stored = const CharacterPromptConfig();
    return true;
  }

  @override
  bool hasConfig() => _stored.characters.isNotEmpty;
}

class _ExitCaptured {
  const _ExitCaptured(this.code);
  final int code;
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
    await container.read(promptBlockLibraryNotifierProvider.future);
    return container;
  }

  Future<void> mountEditor(
    WidgetTester t,
    ProviderContainer container, {
    required GenEditorTarget target,
    String? characterId,
    Map<String, VoidCallback>? globalShortcuts,
  }) async {
    final body = TextEditingShortcuts(
      child: SizedBox(
        width: 420,
        height: 360,
        child: GenerationEditorWiring(target: target, characterId: characterId),
      ),
    );
    Widget app = MaterialApp(
      theme: GeistTheme.light,
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: body),
    );
    if (globalShortcuts != null) {
      app = GlobalShortcuts(shortcuts: globalShortcuts, child: app);
    }
    await t.pumpWidget(
      UncontrolledProviderScope(container: container, child: app),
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
    bool fullPipeline = false,
    bool backgroundShutdown = false,
  }) async {
    var done = false;
    Object? error;
    await t.runAsync(() async {
      unawaited(
        (fullPipeline
                ? DesktopAppShutdownService.prepareForExit()
                : backgroundShutdown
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

  Future<void> runShutdownAndClose(
    WidgetTester t, {
    bool fullPipeline = false,
  }) => closeBoxesWithPump(
    t,
    fullPipeline: fullPipeline,
    backgroundShutdown: !fullPipeline,
  );

  Future<void> closeBoxesOnly(WidgetTester t) async {
    await closeBoxesWithPump(t);
    // After reopening, a read-only autoDispose provider may still have its
    // zero-delay Riverpod disposal tick queued even when close was synchronous.
    await t.pump(Duration.zero);
  }

  Future<int> runExitActionAndCapture(
    WidgetTester t,
    Future<void> Function() trigger,
  ) async {
    int? exitCode;
    var finished = false;
    Object? unexpectedError;
    await t.runAsync(() async {
      runZonedGuarded(
        () {
          IOOverrides.runZoned(
            () => unawaited(
              trigger().then<void>(
                (_) => finished = true,
                onError: (Object error, StackTrace stack) {
                  if (error is _ExitCaptured) {
                    exitCode ??= error.code;
                  } else {
                    unexpectedError = error;
                  }
                  finished = true;
                },
              ),
            ),
            exit: (code) {
              exitCode = code;
              throw _ExitCaptured(code);
            },
          );
        },
        (error, stack) {
          if (error is _ExitCaptured) {
            exitCode ??= error.code;
          } else {
            unexpectedError = error;
          }
          finished = true;
        },
      );
    });
    for (var i = 0; i < 250 && exitCode == null && !finished; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 6)),
      );
      await t.pump();
    }
    for (var i = 0; i < 60 && !finished; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 6)),
      );
      await t.pump();
    }
    expect(unexpectedError, isNull);
    expect(exitCode, isNotNull);
    return exitCode!;
  }

  void installDesktopChannelMocks(
    List<String> order, {
    bool recordBoxState = true,
  }) {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in [
      'window_manager',
      'tray_manager',
      'com.nailauncher/resource_window_native',
      'com.pichillilorenzo/flutter_inappwebview_manager',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
        final short = switch (name) {
          'window_manager' => 'window',
          'tray_manager' => 'tray',
          'com.nailauncher/resource_window_native' => 'resource',
          _ => 'webview',
        };
        order.add(
          recordBoxState
              ? '$short.${call.method}:${Hive.isBoxOpen(PillWorkspaceStorage.boxName)}'
              : '$short.${call.method}',
        );
        return null;
      });
    }
    addTearDown(() {
      for (final name in [
        'window_manager',
        'tray_manager',
        'com.nailauncher/resource_window_native',
        'com.pichillilorenzo/flutter_inappwebview_manager',
      ]) {
        messenger.setMockMethodCallHandler(MethodChannel(name), null);
      }
    });
  }

  setUp(() async {
    prepareGenerationDropTestPlatform();
    SharedPreferences.setMockInitialValues({});
    DesktopAppShutdownService.resetForTesting();
    tempRoot = await Directory.systemTemp.createTemp('a01_exit_persistence_');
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
      'lane-fresh',
      'lane-existing',
      'lane-race',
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

  group('A01/S1 · Base positive & negative prompt exit persistence', () {
    for (final negative in [false, true]) {
      for (final mode in [
        'sameFrame',
        'focused',
        'at299',
        'at300',
        'blur',
        'fresh',
        'cleared',
      ]) {
        testWidgets(
          'negative=$negative mode=$mode preserves latest edit across restart',
          (t) async {
            final hiveDir = Directory(
              p.join(tempRoot.path, 'base_${negative}_$mode'),
            )..createSync(recursive: true);
            await t.runAsync(() => openBoxes(hiveDir));

            final scope = negative ? PillScopes.negative : PillScopes.main;
            final storage = LocalStorageService();
            final start = mode == 'fresh' ? '' : 'original';
            final targetText = mode == 'cleared' ? '' : 'latest';

            final first = (await t.runAsync(() async {
              if (negative) {
                await storage.setLastNegativePrompt(start);
              } else {
                await storage.setLastPrompt(start);
              }
              if (start.isNotEmpty) {
                await PillWorkspaceStorage().persist(
                  scope,
                  PillDocument(text: start, instances: const {}),
                );
              }
              return createContainer();
            }))!;

            await mountEditor(
              t,
              first,
              target: GenEditorTarget.base(negative: negative),
            );

            await t.enterText(find.byType(EditableText), targetText);
            if (mode != 'sameFrame') {
              await t.pump();
              await t.pump();
            }
            if (mode == 'at299') {
              await t.pump(const Duration(milliseconds: 299));
              // Debounce timer must remain 300ms (not shortened): before shutdown
              // the existing disk record still has the previous value.
              expect(
                PillWorkspaceStorage().tryLoadSync(scope)?.text,
                'original',
              );
            } else if (mode == 'at300') {
              await t.pump(const Duration(milliseconds: 300));
            } else if (mode == 'blur') {
              FocusManager.instance.primaryFocus?.unfocus();
              await t.pump();
            }

            await runShutdownAndClose(t);
            await t.pumpWidget(const SizedBox.shrink());
            first.dispose();

            final second = (await t.runAsync(() async {
              await openBoxes(hiveDir);
              return createContainer();
            }))!;

            // Verify BEFORE mounting editor (unmounted cold restart read).
            final rawBeforeMount = negative
                ? storage.getLastNegativePrompt()
                : storage.getLastPrompt();
            final docBeforeMount = PillWorkspaceStorage().tryLoadSync(scope);
            final paramsBeforeMount = negative
                ? second.read(generationParamsNotifierProvider).negativePrompt
                : second.read(generationParamsNotifierProvider).prompt;

            expect(rawBeforeMount, targetText);
            expect(docBeforeMount?.text, targetText);
            expect(paramsBeforeMount, targetText);

            // Verify AFTER mounting editor (visible field + request projection).
            await mountEditor(
              t,
              second,
              target: GenEditorTarget.base(negative: negative),
            );
            final visible = t
                .widget<EditableText>(find.byType(EditableText))
                .controller
                .text;
            final paramsAfterMount = negative
                ? second.read(generationParamsNotifierProvider).negativePrompt
                : second.read(generationParamsNotifierProvider).prompt;

            expect(visible, targetText);
            expect(paramsAfterMount, targetText);

            await t.pumpWidget(const SizedBox.shrink());
            second.dispose();
            await t.pump(const Duration(milliseconds: 400));
            await drain(t);
            await closeBoxesOnly(t);
            expect(t.takeException(), isNull);
          },
        );
      }
    }
  });

  group('A01/S1 · Character positive & negative prompt exit persistence', () {
    for (final negative in [false, true]) {
      for (final mode in ['sameFrame', 'at299', 'at300', 'blur', 'fresh']) {
        testWidgets(
          'character negative=$negative mode=$mode preserves edit across restart',
          (t) async {
            final hiveDir = Directory(
              p.join(tempRoot.path, 'char_${negative}_$mode'),
            )..createSync(recursive: true);
            await t.runAsync(() => openBoxes(hiveDir));

            const charId = 'char-1';
            final scope = negative
                ? PillScopes.charNeg(charId)
                : PillScopes.charPos(charId);
            final originalPos = mode == 'fresh' ? '' : 'char-orig-pos';
            final originalNeg = mode == 'fresh' ? '' : 'char-orig-neg';

            final first = (await t.runAsync(() async {
              await CharacterPromptRepository().save(
                CharacterPromptConfig(
                  characters: [
                    CharacterPrompt(
                      id: charId,
                      name: 'Hero',
                      prompt: originalPos,
                      negativePrompt: originalNeg,
                    ),
                  ],
                ),
              );
              if (mode != 'fresh') {
                await PillWorkspaceStorage().persist(
                  scope,
                  PillDocument(
                    text: negative ? originalNeg : originalPos,
                    instances: const {},
                  ),
                );
              }
              return createContainer();
            }))!;

            await mountEditor(
              t,
              first,
              target: GenEditorTarget.character(0, negative: negative),
              characterId: charId,
            );

            await t.enterText(find.byType(EditableText), 'char-latest');
            if (mode != 'sameFrame') {
              await t.pump();
              await t.pump();
            }
            if (mode == 'at299') {
              await t.pump(const Duration(milliseconds: 299));
              expect(
                PillWorkspaceStorage().tryLoadSync(scope)?.text,
                negative ? originalNeg : originalPos,
              );
            } else if (mode == 'at300') {
              await t.pump(const Duration(milliseconds: 300));
            } else if (mode == 'blur') {
              FocusManager.instance.primaryFocus?.unfocus();
              await t.pump();
            }

            await runShutdownAndClose(t);
            await t.pumpWidget(const SizedBox.shrink());
            first.dispose();

            final second = (await t.runAsync(() async {
              await openBoxes(hiveDir);
              return createContainer();
            }))!;

            final beforeChar = second
                .read(characterPromptNotifierProvider)
                .findCharacterById(charId)!;
            expect(
              negative ? beforeChar.negativePrompt : beforeChar.prompt,
              'char-latest',
            );
            expect(
              PillWorkspaceStorage().tryLoadSync(scope)?.text,
              'char-latest',
            );

            await mountEditor(
              t,
              second,
              target: GenEditorTarget.character(0, negative: negative),
              characterId: charId,
            );
            final visible = t
                .widget<EditableText>(find.byType(EditableText))
                .controller
                .text;
            final afterChar = second
                .read(characterPromptNotifierProvider)
                .findCharacterById(charId)!;
            expect(visible, 'char-latest');
            expect(
              negative ? afterChar.negativePrompt : afterChar.prompt,
              'char-latest',
            );

            await t.pumpWidget(const SizedBox.shrink());
            second.dispose();
            await t.pump(const Duration(milliseconds: 400));
            await drain(t);
            await closeBoxesOnly(t);
            expect(t.takeException(), isNull);
          },
        );
      }
    }
  });

  group('A01/S1 · Structured PromptBlock & sectioned documents', () {
    for (final mode in ['sameFrame', 'at299', 'at300', 'blur']) {
      testWidgets(
        'block pill + surrounding typing mode=$mode survives exit and restart',
        (t) async {
          final hiveDir = Directory(p.join(tempRoot.path, 'block_$mode'))
            ..createSync(recursive: true);
          await t.runAsync(() => openBoxes(hiveDir));

          final now = DateTime.utc(2026, 12, 25);
          final block = PromptBlock(
            id: 'blk-style-1',
            title: 'StyleBlock',
            content: 'watercolor, soft light',
            createdAt: now,
            updatedAt: now,
          );
          const marker = '\uE000';
          const initialDoc = PillDocument(
            text: '$marker, original tail',
            instances: {marker: PillInstance(blockId: 'blk-style-1')},
          );

          final first = (await t.runAsync(() async {
            await PillWorkspaceStorage().persist(PillScopes.main, initialDoc);
            return createContainer(blocks: [block]);
          }))!;

          await mountEditor(t, first, target: const GenEditorTarget.base());
          await t.enterText(find.byType(EditableText), '$marker, latest tail');
          if (mode != 'sameFrame') {
            await t.pump();
            await t.pump();
          }
          if (mode == 'at299') {
            await t.pump(const Duration(milliseconds: 299));
            expect(
              PillWorkspaceStorage().tryLoadSync(PillScopes.main)?.text,
              '$marker, original tail',
            );
          } else if (mode == 'at300') {
            await t.pump(const Duration(milliseconds: 300));
          } else if (mode == 'blur') {
            FocusManager.instance.primaryFocus?.unfocus();
            await t.pump();
          }

          await runShutdownAndClose(t);
          await t.pumpWidget(const SizedBox.shrink());
          first.dispose();

          final second = (await t.runAsync(() async {
            await openBoxes(hiveDir);
            return createContainer(blocks: [block]);
          }))!;

          final reloadedDoc = PillWorkspaceStorage().tryLoadSync(
            PillScopes.main,
          );
          expect(reloadedDoc?.text, '$marker, latest tail');
          expect(reloadedDoc?.instances.containsKey(marker), isTrue);
          expect(
            second.read(generationParamsNotifierProvider).prompt,
            'watercolor, soft light, latest tail',
          );

          await mountEditor(t, second, target: const GenEditorTarget.base());
          expect(
            second.read(generationParamsNotifierProvider).prompt,
            'watercolor, soft light, latest tail',
          );
          expect(
            t.widget<EditableText>(find.byType(EditableText)).controller.text,
            '$marker, latest tail',
          );

          await t.pumpWidget(const SizedBox.shrink());
          second.dispose();
          await t.pump(const Duration(milliseconds: 400));
          await drain(t);
          await closeBoxesOnly(t);
          expect(t.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'sectioned document edit at 299ms preserves sections and projection',
      (t) async {
        final hiveDir = Directory(p.join(tempRoot.path, 'section_299'))
          ..createSync(recursive: true);
        await t.runAsync(() => openBoxes(hiveDir));

        const source = '1girl, solo, beach, sunset';
        final initialDoc = const PillDocument(
          text: source,
          instances: {},
        ).addSection(0, 'Subject').addSection(source.indexOf('beach'), 'Scene');

        final first = (await t.runAsync(() async {
          await LocalStorageService().setLastPrompt(source);
          await PillWorkspaceStorage().persist(PillScopes.main, initialDoc);
          return createContainer();
        }))!;

        await mountEditor(t, first, target: const GenEditorTarget.base());
        final fields = find.byType(EditableText);
        expect(fields, findsNWidgets(2));
        await t.enterText(fields.last, 'mountain, moonlight');
        await t.pump();
        await t.pump(const Duration(milliseconds: 299));

        await runShutdownAndClose(t);
        await t.pumpWidget(const SizedBox.shrink());
        first.dispose();

        final second = (await t.runAsync(() async {
          await openBoxes(hiveDir);
          return createContainer();
        }))!;

        final reloaded = PillWorkspaceStorage().tryLoadSync(PillScopes.main);
        expect(reloaded?.sections, hasLength(2));
        expect(reloaded?.text, contains('mountain, moonlight'));
        expect(
          second.read(generationParamsNotifierProvider).prompt,
          contains('mountain, moonlight'),
        );

        await t.pumpWidget(const SizedBox.shrink());
        second.dispose();
        await t.pump(const Duration(milliseconds: 400));
        await drain(t);
        await closeBoxesOnly(t);
        expect(t.takeException(), isNull);
      },
    );
  });

  group('A01/S1 · Real shutdown pipelines & exit entrypoints', () {
    testWidgets(
      'prepareForExit flushes pill doc before regular cleanups and Hive.close',
      (t) async {
        final hiveDir = Directory(p.join(tempRoot.path, 'pipeline'))
          ..createSync(recursive: true);
        await t.runAsync(() => openBoxes(hiveDir));

        final order = <String>[];
        installDesktopChannelMocks(order);

        final first = (await t.runAsync(() async {
          await LocalStorageService().setLastPrompt('original');
          await PillWorkspaceStorage().persist(
            PillScopes.main,
            const PillDocument(text: 'original', instances: {}),
          );
          return createContainer();
        }))!;

        await mountEditor(t, first, target: const GenEditorTarget.base());
        await t.enterText(find.byType(EditableText), 'pipeline-latest');
        await t.pump();
        await t.pump(const Duration(milliseconds: 299));

        addTearDown(
          DesktopAppShutdownService.registerCleanup(() async {
            order.add(
              'cleanup:${Hive.isBoxOpen(PillWorkspaceStorage.boxName)}:'
              '${PillWorkspaceStorage().tryLoadSync(PillScopes.main)?.text}',
            );
          }, name: 'Order probe'),
        );

        await runShutdownAndClose(t, fullPipeline: true);
        expect(order, [
          'window.hide:true',
          'cleanup:true:pipeline-latest',
          'tray.destroy:false',
        ]);
        expect(Hive.isBoxOpen(StorageKeys.settingsBox), isFalse);
        expect(Hive.isBoxOpen(PillWorkspaceStorage.boxName), isFalse);

        await t.pumpWidget(const SizedBox.shrink());
        first.dispose();

        final second = (await t.runAsync(() async {
          await openBoxes(hiveDir);
          return createContainer();
        }))!;
        expect(
          PillWorkspaceStorage().tryLoadSync(PillScopes.main)?.text,
          'pipeline-latest',
        );
        expect(
          second.read(generationParamsNotifierProvider).prompt,
          'pipeline-latest',
        );
        second.dispose();
        await drain(t);
        await closeBoxesOnly(t);
      },
    );

    testWidgets(
      'Ctrl+Q while focused at 0ms flushes editor before Hive.close and exit',
      (t) async {
        final hiveDir = Directory(p.join(tempRoot.path, 'ctrlq'))
          ..createSync(recursive: true);
        await t.runAsync(() => openBoxes(hiveDir));
        final order = <String>[];
        installDesktopChannelMocks(order);

        final first = (await t.runAsync(() async {
          await LocalStorageService().setLastPrompt('before-ctrl-q');
          await PillWorkspaceStorage().persist(
            PillScopes.main,
            const PillDocument(text: 'before-ctrl-q', instances: {}),
          );
          final c = await createContainer(
            extraOverrides: [
              shortcutConfigNotifierProvider.overrideWith(
                _DefaultShortcuts.new,
              ),
            ],
          );
          await c.read(shortcutConfigNotifierProvider.future);
          return c;
        }))!;

        var focusedAtQuit = false;
        int? exitCode;
        Object? unexpectedError;

        await mountEditor(
          t,
          first,
          target: const GenEditorTarget.base(),
          globalShortcuts: {
            ShortcutIds.quitApp: () {
              focusedAtQuit = t
                  .widget<EditableText>(find.byType(EditableText))
                  .focusNode
                  .hasFocus;
              runZonedGuarded(
                () {
                  IOOverrides.runZoned(
                    () =>
                        unawaited(DesktopAppShutdownService.shutdownAndExit(0)),
                    exit: (code) {
                      exitCode = code;
                      throw _ExitCaptured(code);
                    },
                  );
                },
                (error, stack) {
                  if (error is _ExitCaptured) {
                    exitCode ??= error.code;
                  } else {
                    unexpectedError = error;
                  }
                },
              );
            },
          },
        );

        await t.enterText(find.byType(EditableText), 'typed-before-ctrl-q');
        await t.pump();

        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyDownEvent(LogicalKeyboardKey.keyQ);
        await t.sendKeyUpEvent(LogicalKeyboardKey.keyQ);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pump();

        for (
          var i = 0;
          i < 250 && exitCode == null && unexpectedError == null;
          i++
        ) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 6)),
          );
          await t.pump();
        }
        expect(unexpectedError, isNull);
        expect(focusedAtQuit, isTrue);
        expect(exitCode, 0);
        expect(Hive.isBoxOpen(PillWorkspaceStorage.boxName), isFalse);

        await t.pumpWidget(const SizedBox.shrink());
        first.dispose();

        final second = (await t.runAsync(() async {
          await openBoxes(hiveDir);
          return createContainer();
        }))!;
        expect(
          PillWorkspaceStorage().tryLoadSync(PillScopes.main)?.text,
          'typed-before-ctrl-q',
        );
        expect(
          second.read(generationParamsNotifierProvider).prompt,
          'typed-before-ctrl-q',
        );
        second.dispose();
        await drain(t);
        await closeBoxesOnly(t);
      },
    );

    testWidgets('tray exit flushes focused 299ms edit before exit', (t) async {
      final hiveDir = Directory(p.join(tempRoot.path, 'tray_exit'))
        ..createSync(recursive: true);
      await t.runAsync(() => openBoxes(hiveDir));
      final order = <String>[];
      installDesktopChannelMocks(order);

      final first = (await t.runAsync(() async {
        await LocalStorageService().setLastPrompt('before-tray');
        await PillWorkspaceStorage().persist(
          PillScopes.main,
          const PillDocument(text: 'before-tray', instances: {}),
        );
        return createContainer();
      }))!;

      await mountEditor(t, first, target: const GenEditorTarget.base());
      await t.enterText(find.byType(EditableText), 'typed-before-tray');
      await t.pump();
      await t.pump(const Duration(milliseconds: 299));

      final code = await runExitActionAndCapture(
        t,
        () => AppTrayListener().onTrayMenuItemClick(MenuItem(key: 'exit')),
      );
      expect(code, 0);
      expect(Hive.isBoxOpen(PillWorkspaceStorage.boxName), isFalse);

      await t.pumpWidget(const SizedBox.shrink());
      first.dispose();

      final second = (await t.runAsync(() async {
        await openBoxes(hiveDir);
        return createContainer();
      }))!;
      expect(
        PillWorkspaceStorage().tryLoadSync(PillScopes.main)?.text,
        'typed-before-tray',
      );
      expect(
        second.read(generationParamsNotifierProvider).prompt,
        'typed-before-tray',
      );
      second.dispose();
      await drain(t);
      await closeBoxesOnly(t);
    });

    testWidgets(
      'update installAndRestart flushes focused 299ms edit before exit',
      (t) async {
        if (!Platform.isWindows) return;
        final hiveDir = Directory(p.join(tempRoot.path, 'update_restart'))
          ..createSync(recursive: true);
        final updateDir = Directory(p.join(tempRoot.path, 'update_dir'))
          ..createSync(recursive: true);
        final pkg = File(p.join(updateDir.path, 'studio-synthetic.zip'));
        await t.runAsync(
          () => pkg.writeAsBytes(List<int>.filled(16, 42), flush: true),
        );
        await t.runAsync(() => openBoxes(hiveDir));
        final order = <String>[];
        installDesktopChannelMocks(order);

        final first = (await t.runAsync(() async {
          await LocalStorageService().setLastPrompt('before-update');
          await PillWorkspaceStorage().persist(
            PillScopes.main,
            const PillDocument(text: 'before-update', instances: {}),
          );
          return createContainer();
        }))!;

        await mountEditor(t, first, target: const GenEditorTarget.base());
        await t.enterText(find.byType(EditableText), 'typed-before-update');
        await t.pump();
        await t.pump(const Duration(milliseconds: 299));

        const syntheticSha =
            'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
        final launchedScripts = <String>[];
        final installer = UpdateInstallerService(
          dio: Dio(),
          installationService: AppInstallationService(),
          updateDirectory: updateDir,
          sha256Calculator: (_) async => syntheticSha,
          scriptLauncher: (scriptPath) async {
            launchedScripts.add(scriptPath);
          },
        );
        const asset = ReleaseAssetInfo(
          type: ReleaseAssetType.windowsPortable,
          platform: 'windows',
          fileName: 'studio-synthetic.zip',
          downloadUrl: 'https://offline.invalid/studio-synthetic.zip',
          sha256: syntheticSha,
          size: 16,
        );
        final update = DownloadedUpdate(
          file: pkg,
          asset: asset,
          version: '9.9.9',
        );

        final code = await runExitActionAndCapture(
          t,
          () => installer.installAndRestart(update),
        );
        expect(code, 0);
        expect(launchedScripts, hasLength(1));
        expect(Hive.isBoxOpen(PillWorkspaceStorage.boxName), isFalse);

        await t.pumpWidget(const SizedBox.shrink());
        first.dispose();

        final second = (await t.runAsync(() async {
          await openBoxes(hiveDir);
          return createContainer();
        }))!;
        expect(
          PillWorkspaceStorage().tryLoadSync(PillScopes.main)?.text,
          'typed-before-update',
        );
        expect(
          second.read(generationParamsNotifierProvider).prompt,
          'typed-before-update',
        );
        second.dispose();
        await drain(t);
        await closeBoxesOnly(t);
      },
    );

    testWidgets(
      'settings restart path flushes focused 299ms edit via DesktopAppShutdownService',
      (t) async {
        final hiveDir = Directory(p.join(tempRoot.path, 'settings_restart'))
          ..createSync(recursive: true);
        await t.runAsync(() => openBoxes(hiveDir));
        final order = <String>[];
        installDesktopChannelMocks(order);

        final first = (await t.runAsync(() async {
          await LocalStorageService().setLastPrompt('before-restart');
          await PillWorkspaceStorage().persist(
            PillScopes.main,
            const PillDocument(text: 'before-restart', instances: {}),
          );
          return createContainer(
            extraOverrides: [
              updateTaskBusyProvider.overrideWithValue(false),
              ragControllerProvider.overrideWith(_IdleRag.new),
              settingsRestartProvider.overrideWithValue(
                () => DesktopAppShutdownService.shutdownAndExit(0),
              ),
            ],
          );
        }))!;

        late SettingsSystemActions actions;
        await t.pumpWidget(
          UncontrolledProviderScope(
            container: first,
            child: MaterialApp(
              theme: GeistTheme.light,
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    actions = SettingsSystemActions(context, ref);
                    return const TextEditingShortcuts(
                      child: SizedBox(
                        width: 420,
                        height: 320,
                        child: GenerationEditorWiring(
                          target: GenEditorTarget.base(),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await t.pump();
        await t.pump();

        await t.enterText(find.byType(EditableText), 'typed-before-restart');
        await t.pump();
        await t.pump(const Duration(milliseconds: 299));

        final code = await runExitActionAndCapture(t, actions.restart);
        expect(code, 0);
        expect(Hive.isBoxOpen(PillWorkspaceStorage.boxName), isFalse);

        await t.pumpWidget(const SizedBox.shrink());
        first.dispose();

        final second = (await t.runAsync(() async {
          await openBoxes(hiveDir);
          return createContainer();
        }))!;
        expect(
          PillWorkspaceStorage().tryLoadSync(PillScopes.main)?.text,
          'typed-before-restart',
        );
        expect(
          second.read(generationParamsNotifierProvider).prompt,
          'typed-before-restart',
        );
        second.dispose();
        await drain(t);
        await closeBoxesOnly(t);
      },
    );

    testWidgets(
      'hiding to tray is NOT treated as exit and keeps stores and editor alive',
      (t) async {
        final hiveDir = Directory(p.join(tempRoot.path, 'hide_to_tray'))
          ..createSync(recursive: true);
        await t.runAsync(() => openBoxes(hiveDir));
        final order = <String>[];
        installDesktopChannelMocks(order, recordBoxState: false);

        final container = (await t.runAsync(() async {
          await LocalStorageService().setLastPrompt('start');
          await PillWorkspaceStorage().persist(
            PillScopes.main,
            const PillDocument(text: 'start', instances: {}),
          );
          return createContainer();
        }))!;

        await mountEditor(t, container, target: const GenEditorTarget.base());
        await t.enterText(find.byType(EditableText), 'before-hide');
        await t.pump();

        await t.runAsync(() => AppWindowListener().onWindowClose());
        expect(DesktopAppShutdownService.isShuttingDown, isFalse);
        expect(Hive.isBoxOpen(StorageKeys.settingsBox), isTrue);
        expect(Hive.isBoxOpen(PillWorkspaceStorage.boxName), isTrue);
        expect(order, containsAll(['window.setPreventClose', 'window.hide']));

        // App stays alive and subsequent edits still persist on later real exit.
        await t.enterText(find.byType(EditableText), 'after-restore');
        await t.pump();
        await runShutdownAndClose(t);

        await t.pumpWidget(const SizedBox.shrink());
        container.dispose();

        final reopened = (await t.runAsync(() async {
          await openBoxes(hiveDir);
          return createContainer();
        }))!;
        expect(
          PillWorkspaceStorage().tryLoadSync(PillScopes.main)?.text,
          'after-restore',
        );
        expect(
          reopened.read(generationParamsNotifierProvider).prompt,
          'after-restore',
        );
        reopened.dispose();
        await drain(t);
        await closeBoxesOnly(t);
      },
    );
  });

  group('A01/S1 · Stale write, cancel, unmounted, and seed protections', () {
    testWidgets(
      'stale debounced edit does not overwrite newer external updatePromptImmediately',
      (t) async {
        final hiveDir = Directory(p.join(tempRoot.path, 'stale_external'))
          ..createSync(recursive: true);
        await t.runAsync(() => openBoxes(hiveDir));

        final first = (await t.runAsync(() async {
          await LocalStorageService().setLastPrompt('original');
          await PillWorkspaceStorage().persist(
            PillScopes.main,
            const PillDocument(text: 'original', instances: {}),
          );
          return createContainer();
        }))!;

        await mountEditor(t, first, target: const GenEditorTarget.base());
        await t.enterText(find.byType(EditableText), 'old-typing');
        await t.pump(const Duration(milliseconds: 100));

        // External write arrives while typing debounce is still armed.
        first
            .read(generationParamsNotifierProvider.notifier)
            .updatePromptImmediately('external-newer');
        await t.pump(const Duration(milliseconds: 350));

        await runShutdownAndClose(t);
        await t.pumpWidget(const SizedBox.shrink());
        first.dispose();

        final second = (await t.runAsync(() async {
          await openBoxes(hiveDir);
          return createContainer();
        }))!;
        expect(
          PillWorkspaceStorage().tryLoadSync(PillScopes.main)?.text,
          'external-newer',
        );
        expect(
          second.read(generationParamsNotifierProvider).prompt,
          'external-newer',
        );
        second.dispose();
        await drain(t);
        await closeBoxesOnly(t);
      },
    );

    testWidgets(
      'synced lane does not overwrite later direct CharacterPromptNotifier edit on shutdown',
      (t) async {
        final hiveDir = Directory(p.join(tempRoot.path, 'char_no_clobber'))
          ..createSync(recursive: true);
        await t.runAsync(() => openBoxes(hiveDir));

        const charId = 'char-1';
        final scope = PillScopes.charPos(charId);

        final first = (await t.runAsync(() async {
          await CharacterPromptRepository().save(
            const CharacterPromptConfig(
              characters: [
                CharacterPrompt(
                  id: charId,
                  name: 'Hero',
                  prompt: 'initial',
                  negativePrompt: '',
                ),
              ],
            ),
          );
          await PillWorkspaceStorage().persist(
            scope,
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
        await t.enterText(find.byType(EditableText), 'edit-1');
        await t.pump();
        await t.pump(const Duration(milliseconds: 350));

        // Later external character update without touching the pill editor.
        final currentChar = first
            .read(characterPromptNotifierProvider)
            .findCharacterById(charId)!;
        first
            .read(characterPromptNotifierProvider.notifier)
            .updateCharacter(currentChar.copyWith(prompt: 'external-2'));
        await drain(t);

        await runShutdownAndClose(t);
        await t.pumpWidget(const SizedBox.shrink());
        first.dispose();

        final second = (await t.runAsync(() async {
          await openBoxes(hiveDir);
          return createContainer();
        }))!;
        expect(
          second
              .read(characterPromptNotifierProvider)
              .findCharacterById(charId)!
              .prompt,
          'external-2',
        );
        second.dispose();
        await drain(t);
        await closeBoxesOnly(t);
      },
    );

    testWidgets(
      'deleting a character cancels pending debounced write and prevents resurrection',
      (t) async {
        final hiveDir = Directory(p.join(tempRoot.path, 'char_delete'))
          ..createSync(recursive: true);
        await t.runAsync(() => openBoxes(hiveDir));

        const charId = 'char-1';
        final scope = PillScopes.charPos(charId);

        final first = (await t.runAsync(() async {
          await CharacterPromptRepository().save(
            const CharacterPromptConfig(
              characters: [
                CharacterPrompt(
                  id: charId,
                  name: 'Hero',
                  prompt: 'initial',
                  negativePrompt: '',
                ),
              ],
            ),
          );
          await PillWorkspaceStorage().persist(
            scope,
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
        await t.enterText(find.byType(EditableText), 'typing-before-delete');
        await t.pump(const Duration(milliseconds: 100));

        // Delete character before debounce timer fires.
        first
            .read(characterPromptNotifierProvider.notifier)
            .removeCharacter(charId);
        await t.pump(const Duration(milliseconds: 350));

        await runShutdownAndClose(t);
        await t.pumpWidget(const SizedBox.shrink());
        first.dispose();

        await t.runAsync(() => openBoxes(hiveDir));
        expect(PillWorkspaceStorage().tryLoadSync(scope), isNull);
        expect(CharacterPromptRepository().load().characters, isEmpty);
        await closeBoxesOnly(t);
      },
    );

    testWidgets(
      'undo before immediate exit persists reverted document and projection',
      (t) async {
        final hiveDir = Directory(p.join(tempRoot.path, 'undo_cancel'))
          ..createSync(recursive: true);
        await t.runAsync(() => openBoxes(hiveDir));

        final first = (await t.runAsync(() async {
          await LocalStorageService().setLastPrompt('original');
          await PillWorkspaceStorage().persist(
            PillScopes.main,
            const PillDocument(text: 'original', instances: {}),
          );
          return createContainer();
        }))!;

        await mountEditor(t, first, target: const GenEditorTarget.base());
        await t.enterText(find.byType(EditableText), 'temporary-edit');
        await t.pump();
        await t.pump();

        // Undo reverts to original right before exit (same frame).
        first.read(pillWorkspaceProvider(PillScopes.main).notifier).undo();

        await runShutdownAndClose(t);
        await t.pumpWidget(const SizedBox.shrink());
        first.dispose();

        final second = (await t.runAsync(() async {
          await openBoxes(hiveDir);
          return createContainer();
        }))!;
        expect(
          PillWorkspaceStorage().tryLoadSync(PillScopes.main)?.text,
          'original',
        );
        expect(
          second.read(generationParamsNotifierProvider).prompt,
          'original',
        );
        second.dispose();
        await drain(t);
        await closeBoxesOnly(t);
      },
    );

    testWidgets(
      'unmounted existing document is preserved untouched, and same-frame tab unmount syncs latest edit',
      (t) async {
        final hiveDir = Directory(p.join(tempRoot.path, 'unmounted'))
          ..createSync(recursive: true);
        await t.runAsync(() => openBoxes(hiveDir));

        final first = (await t.runAsync(() async {
          await LocalStorageService().setLastPrompt('main-orig');
          await LocalStorageService().setLastNegativePrompt('neg-orig');
          await PillWorkspaceStorage().persist(
            PillScopes.main,
            const PillDocument(text: 'main-orig', instances: {}),
          );
          await PillWorkspaceStorage().persist(
            PillScopes.negative,
            const PillDocument(text: 'neg-orig', instances: {}),
          );
          return createContainer();
        }))!;

        // Mount negative editor, edit, and immediately unmount in same frame.
        await mountEditor(
          t,
          first,
          target: const GenEditorTarget.base(negative: true),
        );
        await t.enterText(find.byType(EditableText), 'neg-unmount-latest');
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        await drain(t);

        expect(
          first.read(generationParamsNotifierProvider).negativePrompt,
          'neg-unmount-latest',
        );

        await runShutdownAndClose(t);
        first.dispose();

        final second = (await t.runAsync(() async {
          await openBoxes(hiveDir);
          return createContainer();
        }))!;
        // Unmounted main document remained untouched; unmounted negative edit persisted.
        expect(
          PillWorkspaceStorage().tryLoadSync(PillScopes.main)?.text,
          'main-orig',
        );
        expect(
          PillWorkspaceStorage().tryLoadSync(PillScopes.negative)?.text,
          'neg-unmount-latest',
        );
        expect(
          second.read(generationParamsNotifierProvider).prompt,
          'main-orig',
        );
        expect(
          second.read(generationParamsNotifierProvider).negativePrompt,
          'neg-unmount-latest',
        );
        second.dispose();
        await drain(t);
        await closeBoxesOnly(t);
      },
    );

    testWidgets(
      'pending seed does not clobber immediate edit or new non-empty scope on switch',
      (t) async {
        final hiveDir = Directory(p.join(tempRoot.path, 'seed_guard'))
          ..createSync(recursive: true);
        await t.runAsync(() => openBoxes(hiveDir));

        final container = (await t.runAsync(() async {
          await PillWorkspaceStorage().persist(
            'lane-existing',
            const PillDocument(
              text: '\uE000, keep me',
              instances: {'\uE000': PillInstance(blockId: 'blk-1')},
            ),
          );
          return createContainer();
        }))!;

        final scopeNotifier = ValueNotifier<String>('lane-fresh');
        addTearDown(scopeNotifier.dispose);

        await t.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: GeistTheme.light,
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: ValueListenableBuilder<String>(
                  valueListenable: scopeNotifier,
                  builder: (_, scope, __) => SizedBox(
                    width: 420,
                    height: 300,
                    child: PromptPillEditor(
                      pillScope: scope,
                      initialPlainText: 'old-seed-value',
                      config: const UnifiedPromptConfig(
                        enableSyntaxHighlight: false,
                        enableAutoFormat: false,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        // Switch from the seeded lane to an existing structured lane; didUpdateWidget
        // must clear _pendingSeed and never overwrite lane-existing.
        scopeNotifier.value = 'lane-existing';
        await t.pump();
        await t.pump();

        expect(
          container.read(pillWorkspaceProvider('lane-existing')).document.text,
          '\uE000, keep me',
        );
        expect(
          container
              .read(pillWorkspaceProvider('lane-existing'))
              .document
              .instances
              .containsKey('\uE000'),
          isTrue,
        );

        // Direct seedFromPlainText guard against a structured document and an
        // immediate user edit before post-frame seed runs.
        final seededExisting = container
            .read(pillWorkspaceProvider('lane-existing').notifier)
            .seedFromPlainText('should-not-overwrite');
        expect(seededExisting, isFalse);
        expect(
          container.read(pillWorkspaceProvider('lane-existing')).document.text,
          '\uE000, keep me',
        );

        final raceLane = container.read(
          pillWorkspaceProvider('lane-race').notifier,
        );
        raceLane.setText('user-typed-first', userEdit: true);
        expect(raceLane.seedFromPlainText('stale-initial-seed'), isFalse);
        expect(
          container.read(pillWorkspaceProvider('lane-race')).document.text,
          'user-typed-first',
        );

        await t.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await drain(t);
        await closeBoxesOnly(t);
        expect(t.takeException(), isNull);
      },
    );
  });

  group('A01/S1 · Delayed writes, serialization, and no duplicate saves', () {
    test(
      'GenerationParamsNotifier serializes delayed prompt writes, awaits in-flight blur flush before shutdown, and restoreAgentSnapshot cancels stale debounce',
      () async {
        final hiveDir = Directory(p.join(tempRoot.path, 'delayed_params'))
          ..createSync(recursive: true);
        await openBoxes(hiveDir);

        final delayedStorage = _DelayedPromptStorage();
        final container = await createContainer(
          extraOverrides: [
            localStorageServiceProvider.overrideWithValue(delayedStorage),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(
          generationParamsNotifierProvider.notifier,
        );

        // 1. Overlapping immediate writes serialize & coalesce superseded values.
        final gate1 = Completer<void>();
        delayedStorage.promptGates.add(gate1);
        notifier.updatePromptImmediately('v1');
        notifier.updatePromptImmediately('v2');
        notifier.updatePromptImmediately('v3');
        expect(delayedStorage.promptWrites, ['start:v1']);

        var shutdownFinished = false;
        final shutdownFuture =
            DesktopAppShutdownService.prepareBackgroundShutdown().then(
              (_) => shutdownFinished = true,
            );
        await Future<void>.delayed(Duration.zero);
        expect(shutdownFinished, isFalse);

        gate1.complete();
        await shutdownFuture;
        expect(shutdownFinished, isTrue);
        expect(delayedStorage.getLastPrompt(), 'v3');
        expect(delayedStorage.promptWrites, [
          'start:v1',
          'done:v1',
          'start:v3',
          'done:v3',
        ]);

        // 2. Blur flush starts a delayed write; shutdown awaits that in-flight future.
        container
            .read(pillWorkspaceProvider(PillScopes.main).notifier)
            .setText('blur-value', userEdit: true);
        notifier.updatePromptFromPill('blur-value');
        await Future<void>.microtask(() {});
        final blurGate = Completer<void>();
        delayedStorage.promptGates.add(blurGate);
        notifier.flushPromptPersist();

        var secondShutdownFinished = false;
        final secondShutdown =
            DesktopAppShutdownService.prepareBackgroundShutdown().then(
              (_) => secondShutdownFinished = true,
            );
        await Future<void>.delayed(Duration.zero);
        expect(secondShutdownFinished, isFalse);
        blurGate.complete();
        await secondShutdown;
        expect(secondShutdownFinished, isTrue);
        expect(delayedStorage.getLastPrompt(), 'blur-value');

        // 3. restoreAgentSnapshot clears armed 300ms debounce so old text cannot resurrect.
        container
            .read(pillWorkspaceProvider(PillScopes.main).notifier)
            .setText('debounced-stale', userEdit: true);
        notifier.updatePromptFromPill('debounced-stale');
        container
            .read(pillWorkspaceProvider(PillScopes.negative).notifier)
            .setText('debounced-stale-neg', userEdit: true);
        notifier.updateNegativePromptFromPill('debounced-stale-neg');
        await Future<void>.microtask(() {});

        final snapshot = container
            .read(generationParamsNotifierProvider)
            .copyWith(
              prompt: 'restored-snapshot-pos',
              negativePrompt: 'restored-snapshot-neg',
            );
        notifier.restoreAgentSnapshot(snapshot);
        await Future<void>.delayed(const Duration(milliseconds: 350));
        await notifier.flushPendingGenerationState();

        expect(delayedStorage.getLastPrompt(), 'restored-snapshot-pos');
        expect(delayedStorage.getLastNegativePrompt(), 'restored-snapshot-neg');
      },
    );

    test(
      'CharacterPromptNotifier serializes delayed saves, awaits in-flight save on shutdown, and avoids duplicate save during lane flush',
      () async {
        final hiveDir = Directory(p.join(tempRoot.path, 'delayed_char'))
          ..createSync(recursive: true);
        await openBoxes(hiveDir);

        const charId = 'char-1';
        final repo = _DelayedCharacterRepository(
          const CharacterPromptConfig(
            characters: [
              CharacterPrompt(
                id: charId,
                name: 'Hero',
                prompt: 'initial',
                negativePrompt: '',
              ),
            ],
          ),
        );
        final container = await createContainer(
          extraOverrides: [
            characterPromptRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);

        final charNotifier = container.read(
          characterPromptNotifierProvider.notifier,
        );
        final laneNotifier = container.read(
          pillWorkspaceProvider(PillScopes.charPos(charId)).notifier,
        );

        // 1. Overlapping character writes serialize & coalesce; shutdown waits.
        final gate1 = Completer<void>();
        repo.saveGates.add(gate1);
        final baseChar = container
            .read(characterPromptNotifierProvider)
            .findCharacterById(charId)!;
        charNotifier.updateCharacter(baseChar.copyWith(prompt: 'c1'));
        charNotifier.updateCharacter(baseChar.copyWith(prompt: 'c2'));
        charNotifier.updateCharacter(baseChar.copyWith(prompt: 'c3'));
        expect(repo.saveLog, ['start:char-1:c1']);

        var shutdownDone = false;
        final shutdownFuture =
            DesktopAppShutdownService.prepareBackgroundShutdown().then(
              (_) => shutdownDone = true,
            );
        await Future<void>.delayed(Duration.zero);
        expect(shutdownDone, isFalse);

        gate1.complete();
        await shutdownFuture;
        expect(shutdownDone, isTrue);
        expect(repo.stored.findCharacterById(charId)!.prompt, 'c3');
        expect(repo.saveLog, [
          'start:char-1:c1',
          'done:char-1:c1',
          'start:char-1:c3',
          'done:char-1:c3',
        ]);

        // 2. Single lane edit + shutdown triggers exactly ONE repo.save (no duplicate save).
        final savesBefore = repo.saveCalls;
        final gate2Started = Completer<void>();
        final gate2 = Completer<void>();
        repo.onNextSaveStarted = gate2Started;
        repo.saveGates.add(gate2);
        laneNotifier.setText('pill-char-edit', userEdit: true);

        var laneShutdownDone = false;
        final laneShutdown =
            DesktopAppShutdownService.prepareBackgroundShutdown().then(
              (_) => laneShutdownDone = true,
            );
        await gate2Started.future;
        await Future<void>.delayed(Duration.zero);
        expect(laneShutdownDone, isFalse);

        gate2.complete();
        await laneShutdown;
        expect(laneShutdownDone, isTrue);
        expect(repo.saveCalls - savesBefore, 1);
        expect(repo.stored.findCharacterById(charId)!.prompt, 'pill-char-edit');
      },
    );
  });
}
