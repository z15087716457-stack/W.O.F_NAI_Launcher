import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/network/dio_client.dart';
import 'package:nai_launcher/core/services/desktop_app_shutdown_service.dart';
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
import 'package:nai_launcher/presentation/utils/prompt_block_bundle_insertion.dart';
import 'package:nai_launcher/presentation/widgets/common/text_editing_shortcuts.dart';
import 'package:nai_launcher/presentation/widgets/prompt/pills/prompt_pill_editor.dart';
import 'package:nai_launcher/presentation/widgets/prompt/pills/prompt_section_editor.dart';
import 'package:nai_launcher/presentation/widgets/prompt/unified/unified_prompt_config.dart';
import 'package:nai_launcher/presentation/wiring/blocks_platform.dart';
import 'package:nai_launcher/presentation/wiring/blocks_preferences.dart';
import 'package:nai_launcher/presentation/wiring/blocks_quick_save_wiring.dart';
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

class _ControllableBlockLibrary extends PromptBlockLibraryNotifier {
  _ControllableBlockLibrary({
    List<PromptBlock> initialBlocks = const [],
    this.loadGate,
  }) : _blocks = List<PromptBlock>.of(initialBlocks);

  final List<PromptBlock> _blocks;
  final Completer<List<PromptBlock>>? loadGate;
  int _createdSeq = 0;

  @override
  Future<PromptBlockLibraryState> build() async {
    final gate = loadGate;
    if (gate != null) {
      final loaded = await gate.future;
      _blocks
        ..clear()
        ..addAll(loaded);
    }
    return PromptBlockLibraryState(
      blocks: List.unmodifiable(_blocks),
      folders: const [],
    );
  }

  @override
  Future<PromptBlock> createBlock({
    required String title,
    required String content,
    String? folderId,
    String color = '#FF607D8B',
    String appearance = 'classic',
    String? readingTranslationZh,
    List<Map<String, dynamic>>? readingTranslationMarks,
    bool readingTranslationNeedsReview = false,
    String readingTranslationLanguageCode = 'zh',
    bool readingTranslationEdited = false,
    String? iconName,
    String? thumbnail,
    double thumbnailOffsetX = 0.0,
    double thumbnailOffsetY = 0.0,
    double thumbnailScale = 1.0,
    List<PromptBlockThumbnail> additionalThumbnails = const [],
    int? sortOrder,
    List<String>? atoms,
    String negativeContent = '',
    List<String>? negativeAtoms,
    PromptBlockGenerationSettings? generationSettings,
    List<PromptBlockTag> tags = const [],
    bool isFavorite = false,
    void Function()? beforeWrite,
  }) async {
    beforeWrite?.call();
    final created = PromptBlock(
      id: 'created-${++_createdSeq}',
      title: title,
      content: content,
      negativeContent: negativeContent,
      folderId: folderId,
      color: color,
      appearance: appearance,
      iconName: iconName,
      atoms: atoms,
      negativeAtoms: negativeAtoms,
      tags: tags,
      generationSettings: generationSettings,
      createdAt: DateTime(2026, 12, 25),
      updatedAt: DateTime(2026, 12, 25),
    );
    _blocks.add(created);
    state = AsyncData(
      PromptBlockLibraryState(
        blocks: List.unmodifiable(_blocks),
        folders: const [],
      ),
    );
    return created;
  }

  @override
  Future<void> incrementUseCount(String id) async {}
}

class _StubBlocksPlatform extends BlocksPlatform {
  @override
  Future<void> backupDraft(String snapshot) async {}
}

class _MemoryBlocksPreferences extends BlocksPreferencesNotifier {
  _MemoryBlocksPreferences(this._initial);

  final BlocksPreferences _initial;

  @override
  Future<BlocksPreferences> build() async => _initial;

  @override
  Future<void> change(
    BlocksPreferences Function(BlocksPreferences current) update,
  ) async {
    final current = state.valueOrNull ?? _initial;
    state = AsyncData(update(current));
  }

  @override
  Future<void> recordUse(String id) async {}
}

PromptBlock _block(
  String id,
  String title,
  String content, {
  String negativeContent = '',
}) => PromptBlock(
  id: id,
  title: title,
  content: content,
  negativeContent: negativeContent,
  createdAt: DateTime(2026, 12, 25),
  updatedAt: DateTime(2026, 12, 25),
);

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

  Future<void> closeBoxesWithPump(WidgetTester t) async {
    var done = false;
    Object? error;
    await t.runAsync(() async {
      unawaited(
        Hive.close().then<void>(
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
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await t.pump(Duration.zero);
    }
    await t.pump(Duration.zero);
    expect(error, isNull);
    expect(done, isTrue);
  }

  Future<void> initHiveForTest(WidgetTester t, String name) async {
    final hiveDir = Directory(p.join(tempRoot.path, name))
      ..createSync(recursive: true);
    await t.runAsync(() => openBoxes(hiveDir));
    addTearDown(() => closeBoxesWithPump(t));
  }

  Future<T> drive<T>(WidgetTester t, Future<T> task) async {
    var settled = false;
    final result = task.whenComplete(() => settled = true);
    for (var i = 0; i < 300 && !settled; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(settled, isTrue, reason: 'isolated operation did not settle');
    return result;
  }

  Future<void> drain(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await t.pump(Duration.zero);
    }
  }

  ProviderContainer buildContainer({
    List<PromptBlock> blocks = const [],
    Completer<List<PromptBlock>>? loadGate,
    List<Override> extraOverrides = const [],
  }) {
    return ProviderContainer(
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
          () => _ControllableBlockLibrary(
            initialBlocks: blocks,
            loadGate: loadGate,
          ),
        ),
        tipDeckProvider.overrideWithValue(TipDeck(seed: 19)),
        tipEpochProvider.overrideWith((_) => Stream.value(0)),
        ...extraOverrides,
      ],
    );
  }

  setUp(() async {
    prepareGenerationDropTestPlatform();
    SharedPreferences.setMockInitialValues({});
    DesktopAppShutdownService.resetForTesting();
    PillWorkspaceNotifier.activeScopes.clear();
    tempRoot = await Directory.systemTemp.createTemp(
      'prompt_editor_projection_safety_',
    );
    previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _IsolatedPathProvider(tempRoot.path);
  });

  tearDown(() async {
    DesktopAppShutdownService.resetForTesting();
    for (final scope in [
      PillScopes.main,
      PillScopes.negative,
      PillScopes.charPos('char-cold-1'),
      PillScopes.charNeg('char-cold-1'),
      'lane-fresh',
      'lane-cleared',
      'lane-undone',
      'lane-persisted-empty',
    ]) {
      PillWorkspaceNotifier.forgetScope(scope);
    }
    PillWorkspaceNotifier.activeScopes.clear();
    await Hive.close();
    PathProviderPlatform.instance = previousPaths;
    if (tempRoot.existsSync()) {
      for (var i = 0; i < 10; i++) {
        try {
          await tempRoot.delete(recursive: true);
          break;
        } on FileSystemException {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      }
    }
  });

  group('P1-1: 清空后同帧切全屏与 seedFromPlainText 防复活', () {
    testWidgets('清空已有提示词后同帧切换全屏重建编辑器，不得用陈旧 initialPlainText 复活并分裂双源', (
      t,
    ) async {
      await initHiveForTest(t, 'p1_1_fullscreen');
      final container = buildContainer();
      await t.runAsync(
        () => container.read(promptBlockLibraryNotifierProvider.future),
      );

      // 预置已有主提示词（模拟老用户或上轮存档）
      container
          .read(generationParamsNotifierProvider.notifier)
          .updatePromptImmediately('existing-prompt');
      await drain(t);

      Widget buildEditor(bool fullscreen) => UncontrolledProviderScope(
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
                  target: GenEditorTarget.base(fullscreen: fullscreen),
                ),
              ),
            ),
          ),
        ),
      );

      await t.pumpWidget(buildEditor(false));
      await t.pump();
      await t.pump();
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).document.text,
        'existing-prompt',
      );

      // 用户清空提示词（此时 GenerationParamsNotifier 仍保留旧值等待帧末/微任务）
      container
          .read(pillWorkspaceProvider(PillScopes.main).notifier)
          .setText('', userEdit: true);
      expect(
        container.read(generationParamsNotifierProvider).prompt,
        'existing-prompt',
      );

      // 同帧切全屏重建 PromptPillEditor（触发新 initState 携带陈旧 initialPlainText）
      await t.pumpWidget(buildEditor(true));
      await drain(t);

      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).document.text,
        isEmpty,
      );
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).projection,
        isEmpty,
      );
      expect(container.read(generationParamsNotifierProvider).prompt, isEmpty);
      final field = t.widget<TextField>(find.byType(TextField).first);
      expect(field.controller!.text, isEmpty);

      // 刷盘并检查持久化文档仍为空，未复活旧文本
      await t.runAsync(
        () => container
            .read(pillWorkspaceProvider(PillScopes.main).notifier)
            .flushPendingPersistAsync(),
      );
      final stored = container
          .read(pillWorkspaceStorageProvider)
          .tryLoadSync(PillScopes.main);
      expect(stored, isNotNull);
      expect(stored!.text, isEmpty);

      await t.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await drain(t);
      await closeBoxesWithPump(t);
      expect(t.takeException(), isNull);
    });

    testWidgets('seedFromPlainText 仅允许首次空白 lane 播种，对已清空/已撤回空/已落盘空文档均不得复活', (
      t,
    ) async {
      await initHiveForTest(t, 'p1_1_seed');
      final container = buildContainer();
      await t.runAsync(
        () => container.read(promptBlockLibraryNotifierProvider.future),
      );

      // 1) 全新未存档 lane：空串调用为 no-op，随后非空播种成功，二次播种被拒
      final fresh = container.read(
        pillWorkspaceProvider('lane-fresh').notifier,
      );
      expect(fresh.seedFromPlainText(''), isFalse);
      expect(fresh.seedFromPlainText('legacy-neg'), isTrue);
      expect(
        container.read(pillWorkspaceProvider('lane-fresh')).document.text,
        'legacy-neg',
      );
      expect(fresh.seedFromPlainText('second-seed'), isFalse);

      // 2) 编辑后清空（含未投递清空）：绝不复活
      final cleared = container.read(
        pillWorkspaceProvider('lane-cleared').notifier,
      );
      cleared.setText('temp-text', userEdit: true);
      cleared.setText('', userEdit: true);
      expect(cleared.seedFromPlainText('stale-plain'), isFalse);
      expect(
        container.read(pillWorkspaceProvider('lane-cleared')).document.text,
        isEmpty,
      );

      // 3) 输入后撤销回空（存在 redo 历史）：绝不复活
      final undone = container.read(
        pillWorkspaceProvider('lane-undone').notifier,
      );
      undone.setText('typed-once', userEdit: true);
      undone.undo();
      expect(
        container.read(pillWorkspaceProvider('lane-undone')).document.text,
        isEmpty,
      );
      expect(undone.seedFromPlainText('stale-after-undo'), isFalse);

      // 4) 磁盘已有空文档存档（重启恢复场景）：绝不复活
      await drive(
        t,
        container
            .read(pillWorkspaceStorageProvider)
            .persist('lane-persisted-empty', PillDocument.empty()),
      );
      final restoredEmpty = container.read(
        pillWorkspaceProvider('lane-persisted-empty').notifier,
      );
      expect(restoredEmpty.seedFromPlainText('stale-on-restart'), isFalse);
      expect(
        container
            .read(pillWorkspaceProvider('lane-persisted-empty'))
            .document
            .text,
        isEmpty,
      );

      container.dispose();
      await drain(t);
      await closeBoxesWithPump(t);
      expect(t.takeException(), isNull);
    });
  });

  group('P1-3: 冷启动块库 AsyncLoading 期间绝不覆写缺词投影且不阻断普通编辑', () {
    testWidgets('块库加载中挂载主/角色/分节编辑器不向外覆写缺词投影；普通纯文本可正常编辑；块库就绪后自动对齐完整投影', (
      t,
    ) async {
      await initHiveForTest(t, 'p1_3_cold');
      final loadGate = Completer<List<PromptBlock>>();
      const charId = 'char-cold-1';
      final container = buildContainer(loadGate: loadGate);

      // Seed the persisted projection before mounting any providers, as on
      // cold startup. A live updatePromptImmediately would already create a
      // plain-text lane that masks the structured data in the box.
      await t.runAsync(() async {
        final box = Hive.box(StorageKeys.settingsBox);
        await box.put(StorageKeys.lastPrompt, 'watercolor, soft light, tail');
        await CharacterPromptRepository().save(
          const CharacterPromptConfig(
            characters: [
              CharacterPrompt(
                id: charId,
                name: 'Alice',
                prompt: 'watercolor, soft light, char-tail',
              ),
            ],
          ),
        );
      });
      // 磁盘预存含固定模式库块的文档（主框含分节 + 角色框）
      const mainDoc = PillDocument(
        text: '\uE000, tail',
        instances: {'\uE000': PillInstance(blockId: 'blk-1')},
        sections: [PromptSection(id: 'sec-1', title: 'S1', offset: 0)],
      );
      const charDoc = PillDocument(
        text: '\uE000, char-tail',
        instances: {'\uE000': PillInstance(blockId: 'blk-1')},
      );
      final storage = container.read(pillWorkspaceStorageProvider);
      await t.runAsync(() async {
        await storage.persist(PillScopes.main, mainDoc);
        await storage.persist(PillScopes.charPos(charId), charDoc);
      });

      // 冷启动：块库仍处于 AsyncLoading，同时挂载主框（含 PromptSectionEditor）与角色框
      expect(
        container.read(promptBlockLibraryNotifierProvider).isLoading,
        isTrue,
      );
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
                child: Column(
                  children: [
                    Expanded(
                      child: PromptSectionEditor(
                        scope: PillScopes.main,
                        target: const GenEditorTarget.base(),
                        field: (sectionId) => PromptPillEditor(
                          pillScope: PillScopes.main,
                          sectionId: sectionId,
                          config: const UnifiedPromptConfig(),
                          onChanged: (value) => container
                              .read(generationParamsNotifierProvider.notifier)
                              .updatePromptFromPill(value),
                        ),
                      ),
                    ),
                    const Expanded(
                      child: GenerationEditorWiring(
                        target: GenEditorTarget.character(0),
                        characterId: charId,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await drain(t);

      final mainNotifier = container.read(
        pillWorkspaceProvider(PillScopes.main).notifier,
      );
      final charNotifier = container.read(
        pillWorkspaceProvider(PillScopes.charPos(charId)).notifier,
      );
      expect(mainNotifier.hasUnresolvedLibraryBlocks, isTrue);
      expect(charNotifier.hasUnresolvedLibraryBlocks, isTrue);

      // 首帧后外部完整投影绝不被缺词投影 ', tail' / ', char-tail' 覆写
      expect(
        container.read(generationParamsNotifierProvider).prompt,
        'watercolor, soft light, tail',
      );
      expect(
        container
            .read(characterPromptNotifierProvider)
            .findCharacterById(charId)!
            .prompt,
        'watercolor, soft light, char-tail',
      );

      // 块库未就绪时，不含库块的普通纯文本 lane（negative）编辑与同步不受阻断
      final negNotifier = container.read(
        pillWorkspaceProvider(PillScopes.negative).notifier,
      );
      expect(negNotifier.hasUnresolvedLibraryBlocks, isFalse);
      negNotifier.setText('bad hands', userEdit: true);
      negNotifier.closeTypingGroup();
      await drain(t);
      expect(
        container.read(generationParamsNotifierProvider).negativePrompt,
        'bad hands',
      );

      // 在块库未就绪期间编辑含库块的主文档并失焦/刷盘：
      // 结构化文档保留用户新编辑，但绝不把缺词投影写回 GenerationParamsNotifier
      mainNotifier.setText('\uE000, tail, edited', userEdit: true);
      mainNotifier.closeTypingGroup();
      await drive(t, mainNotifier.flushForShutdown());
      await drain(t);
      expect(
        storage.tryLoadSync(PillScopes.main)?.text,
        '\uE000, tail, edited',
      );
      expect(
        container.read(generationParamsNotifierProvider).prompt,
        'watercolor, soft light, tail',
      );

      // 块库加载完成：自动解析完整投影并同步用户此前的新编辑
      loadGate.complete([_block('blk-1', 'Style', 'watercolor, soft light')]);
      await drain(t);
      expect(mainNotifier.hasUnresolvedLibraryBlocks, isFalse);
      expect(charNotifier.hasUnresolvedLibraryBlocks, isFalse);
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).projection,
        'watercolor, soft light, tail, edited',
      );
      expect(
        container.read(generationParamsNotifierProvider).prompt,
        'watercolor, soft light, tail, edited',
      );

      await t.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await drain(t);
      await closeBoxesWithPump(t);
      expect(t.takeException(), isNull);
    });
  });

  group('P2-2: IME 组合删块 / 副本存为新块 / 快捷存块替换选区的双面合并事务', () {
    testWidgets('P2-2.1: IME composing=true 删除双面块仍走共享事务，单步撤销恢复两侧', (t) async {
      await initHiveForTest(t, 'p2_2_ime');
      final pairedBlock = _block(
        'blk-pair',
        'Paired',
        'masterpiece',
        negativeContent: 'lowres',
      );
      final container = buildContainer(blocks: [pairedBlock]);
      await t.runAsync(
        () => container.read(promptBlockLibraryNotifierProvider.future),
      );

      insertPromptBlockBundleWithReader(
        container.read,
        scope: PillScopes.main,
        offset: 0,
        blockId: pairedBlock.id,
      );
      final posNotifier = container.read(
        pillWorkspaceProvider(PillScopes.main).notifier,
      );
      final negNotifier = container.read(
        pillWorkspaceProvider(PillScopes.negative).notifier,
      );
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).document.text,
        '\uE000',
      );
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.negative))
            .document
            .text,
        '\uE000',
      );

      // IME 组合态输入覆盖删除正向双面块标记
      posNotifier.setText('n', userEdit: true, composing: true);
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).document.text,
        'n',
      );
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.negative))
            .document
            .text,
        isEmpty,
      );
      expect(posNotifier.currentTransactionId, isNotNull);
      expect(
        posNotifier.currentTransactionId,
        equals(negNotifier.currentTransactionId),
      );

      // 单步撤销：两侧同步恢复双面块
      posNotifier.undo();
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).document.text,
        '\uE000',
      );
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.negative))
            .document
            .text,
        '\uE000',
      );
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.negative))
            .document
            .instances,
        contains('\uE000'),
      );

      // 单步重做：两侧再次同步删除
      posNotifier.redo();
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).document.text,
        'n',
      );
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.negative))
            .document
            .text,
        isEmpty,
      );

      container.dispose();
      await drain(t);
      await closeBoxesWithPump(t);
      expect(t.takeException(), isNull);
    });

    testWidgets(
      'P2-2.2: saveTempAsNewBlock(occurrence: ...) 将拆分与替换合入同一双面事务，单次 Ctrl+Z 还原原共享副本',
      (t) async {
        await initHiveForTest(t, 'p2_2_save_temp');
        final container = buildContainer();
        await t.runAsync(
          () => container.read(promptBlockLibraryNotifierProvider.future),
        );

        final temp = PillTempContent(
          content: 'edited pos',
          negativeContent: 'edited neg',
          originalContent: 'orig pos',
          originalNegativeContent: 'orig neg',
          editedAt: DateTime(2026, 12, 25),
          editedBy: 'user',
          title: 'Temp Pair',
        );
        final posDoc = PillDocument(
          text: '\uE000, \uE000',
          instances: {
            '\uE000': PillInstance(
              blockId: 'orig-blk',
              bundleId: 'bundle-1',
              temp: temp,
            ),
          },
        );
        final negDoc = PillDocument(
          text: '\uE000, \uE000',
          instances: {
            '\uE000': PillInstance(
              blockId: 'orig-blk',
              bundleId: 'bundle-1',
              useNegativeContent: true,
              temp: temp,
            ),
          },
        );

        final posNotifier = container.read(
          pillWorkspaceProvider(PillScopes.main).notifier,
        );
        final negNotifier = container.read(
          pillWorkspaceProvider(PillScopes.negative).notifier,
        );
        posNotifier.restoreDocument(posDoc);
        negNotifier.restoreDocument(negDoc);

        final created = await drive(
          t,
          posNotifier.saveTempAsNewBlock(
            '\uE000',
            occurrence: 1,
            title: 'Saved Occurrence',
          ),
        );
        expect(created, isNotNull);

        final afterPos = container
            .read(pillWorkspaceProvider(PillScopes.main))
            .document;
        final afterNeg = container
            .read(pillWorkspaceProvider(PillScopes.negative))
            .document;
        expect(afterPos.instances.length, 2);
        expect(afterNeg.instances.length, 2);
        expect(posNotifier.currentTransactionId, isNotNull);
        expect(
          posNotifier.currentTransactionId,
          equals(negNotifier.currentTransactionId),
        );

        // 仅撤销 1 次：两侧一步直接回到未拆分的 '\uE000, \uE000'，不残留孤立临时块
        posNotifier.undo();
        expect(
          container.read(pillWorkspaceProvider(PillScopes.main)).document,
          posDoc,
        );
        expect(
          container.read(pillWorkspaceProvider(PillScopes.negative)).document,
          negDoc,
        );

        // 仅重做 1 次：两侧同步回到拆分+保存后的状态
        posNotifier.redo();
        expect(
          container.read(pillWorkspaceProvider(PillScopes.main)).document,
          afterPos,
        );
        expect(
          container.read(pillWorkspaceProvider(PillScopes.negative)).document,
          afterNeg,
        );

        container.dispose();
        await drain(t);
        await closeBoxesWithPump(t);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'P2-2.3: showBlockQuickSave 替换选区为双面块与 editAsSingleStep 内嵌事务均保持双面单步撤销',
      (t) async {
        await initHiveForTest(t, 'p2_2_quick_save');
        final pairedBlock = _block(
          'blk-quick-pair',
          'Quick Pair',
          'sunlit meadow',
          negativeContent: 'blurry',
        );
        final container = buildContainer(
          blocks: [pairedBlock],
          extraOverrides: [
            blocksPlatformProvider.overrideWithValue(_StubBlocksPlatform()),
            blocksPreferencesProvider.overrideWith(
              () => _MemoryBlocksPreferences(
                const BlocksPreferences(replaceSelection: true),
              ),
            ),
          ],
        );
        await t.runAsync(
          () => container.read(promptBlockLibraryNotifierProvider.future),
        );
        await t.runAsync(
          () => container.read(blocksPreferencesProvider.future),
        );

        // 1) editAsSingleStep 内嵌 insertPromptBlockBundle 仍捕获并保留同一 transactionId
        final posNotifier = container.read(
          pillWorkspaceProvider(PillScopes.main).notifier,
        );
        final negNotifier = container.read(
          pillWorkspaceProvider(PillScopes.negative).notifier,
        );
        posNotifier.setText('keep, sunlit meadow, end', userEdit: true);
        final beforePos = container
            .read(pillWorkspaceProvider(PillScopes.main))
            .document;
        final beforeNeg = container
            .read(pillWorkspaceProvider(PillScopes.negative))
            .document;

        posNotifier.editAsSingleStep(() {
          posNotifier.setText('keep, , end');
          insertPromptBlockBundleWithReader(
            container.read,
            scope: PillScopes.main,
            offset: 6,
            blockId: pairedBlock.id,
          );
        });
        expect(posNotifier.currentTransactionId, isNotNull);
        expect(
          posNotifier.currentTransactionId,
          equals(negNotifier.currentTransactionId),
        );
        expect(
          container
              .read(pillWorkspaceProvider(PillScopes.negative))
              .document
              .instances,
          isNotEmpty,
        );

        posNotifier.undo();
        expect(
          container.read(pillWorkspaceProvider(PillScopes.main)).document,
          beforePos,
        );
        expect(
          container.read(pillWorkspaceProvider(PillScopes.negative)).document,
          beforeNeg,
        );

        // 2) 通过真实 showBlockQuickSave 对话框路径（含选区已带旧双面块替换为新双面块）
        // 验证外层 runTransaction + 双侧 editAsSingleStep 仍为严格单步可撤销
        final oldPair = _block(
          'blk-old-pair',
          'Old Pair',
          'old pos',
          negativeContent: 'old neg',
        );
        final container2 = buildContainer(
          blocks: [oldPair],
          extraOverrides: [
            blocksPlatformProvider.overrideWithValue(_StubBlocksPlatform()),
            blocksPreferencesProvider.overrideWith(
              () => _MemoryBlocksPreferences(
                const BlocksPreferences(replaceSelection: true),
              ),
            ),
          ],
        );
        await t.runAsync(
          () => container2.read(promptBlockLibraryNotifierProvider.future),
        );
        await t.runAsync(
          () => container2.read(blocksPreferencesProvider.future),
        );

        final pos2 = container2.read(
          pillWorkspaceProvider(PillScopes.main).notifier,
        );
        final neg2 = container2.read(
          pillWorkspaceProvider(PillScopes.negative).notifier,
        );
        insertPromptBlockBundleWithReader(
          container2.read,
          scope: PillScopes.main,
          offset: 0,
          blockId: oldPair.id,
        );
        pos2.setText('\uE000, fresh tag', userEdit: true);
        final initialPosDoc = container2
            .read(pillWorkspaceProvider(PillScopes.main))
            .document;
        final initialNegDoc = container2
            .read(pillWorkspaceProvider(PillScopes.negative))
            .document;
        final controller = TextEditingController.fromValue(
          TextEditingValue(
            text: initialPosDoc.text,
            selection: TextSelection(
              baseOffset: 0,
              extentOffset: initialPosDoc.text.length,
            ),
          ),
        );
        addTearDown(controller.dispose);

        t.view.physicalSize = const Size(1280, 900);
        t.view.devicePixelRatio = 1.0;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);

        late BuildContext capturedContext;
        late WidgetRef capturedRef;
        await t.pumpWidget(
          UncontrolledProviderScope(
            container: container2,
            child: MaterialApp(
              theme: GeistTheme.light,
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    capturedContext = context;
                    capturedRef = ref;
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        );
        await t.pump();

        // 打开快捷存块弹窗，切到负面页填入 'new neg' 并保存替换选区
        final quickSaveFuture = showBlockQuickSave(
          capturedContext,
          capturedRef,
          controller,
          scope: PillScopes.main,
        );
        await t.pumpAndSettle();

        await t.tap(find.byKey(const Key('block-edit-tab-negative')));
        await t.pumpAndSettle();
        final negInput = find.descendant(
          of: find.byKey(const Key('block-edit-negative')),
          matching: find.byKey(const Key('block-atom-input')),
        );
        expect(negInput, findsOneWidget);
        await t.enterText(negInput, 'new neg');
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pumpAndSettle();

        final saveButton = find.byKey(const Key('block-edit-save'));
        expect(saveButton, findsOneWidget);
        await t.tap(saveButton);
        await t.pumpAndSettle();
        await drive(t, quickSaveFuture);
        await t.pumpAndSettle();

        expect(pos2.currentTransactionId, isNotNull);
        expect(pos2.currentTransactionId, equals(neg2.currentTransactionId));
        expect(
          container2.read(pillWorkspaceProvider(PillScopes.main)).document,
          isNot(equals(initialPosDoc)),
        );
        expect(
          container2.read(pillWorkspaceProvider(PillScopes.negative)).document,
          isNot(equals(initialNegDoc)),
        );

        // 单步撤销：两侧直接回到替换前的旧双面块 + 文本
        pos2.undo();
        expect(
          container2.read(pillWorkspaceProvider(PillScopes.main)).document,
          initialPosDoc,
        );
        expect(
          container2.read(pillWorkspaceProvider(PillScopes.negative)).document,
          initialNegDoc,
        );

        // 排空 AppToast 定时浮层
        await t.pump(const Duration(seconds: 4));
        await t.pumpAndSettle();

        await t.pumpWidget(const SizedBox.shrink());
        container.dispose();
        container2.dispose();
        await drain(t);
        await closeBoxesWithPump(t);
        expect(t.takeException(), isNull);
      },
    );
  });
}
