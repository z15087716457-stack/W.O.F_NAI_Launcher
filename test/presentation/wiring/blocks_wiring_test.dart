import 'package:nai_launcher/presentation/ui/kit/ui_studio_dialog.dart';
import 'dart:io';

import '../../helpers/app_logger_test_isolation.dart';
import '../../helpers/empty_tag_expansion.dart';
import '../../helpers/drop_session_fixture.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block_palette_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';
import 'package:nai_launcher/presentation/wiring/blocks_actions.dart';
import 'package:nai_launcher/presentation/wiring/blocks_instance_wiring.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nai_launcher/core/rag/rag_client.dart';
import 'package:nai_launcher/core/rag/rag_settings.dart';
import 'package:nai_launcher/core/rag/rag_text_search.dart';
import 'package:nai_launcher/presentation/providers/rag_provider.dart';
import 'package:nai_launcher/presentation/providers/tips_provider.dart';
import 'package:nai_launcher/core/storage/prompt_block_storage.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/models/character/character_prompt.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block_folder.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block_collection.dart';
import 'package:nai_launcher/data/services/image_metadata_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/pill_workspace_provider.dart';
import 'package:nai_launcher/presentation/utils/prompt_block_bundle_insertion.dart';
import 'package:nai_launcher/presentation/widgets/prompt/blocks/prompt_block_drag_data.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/ui/blocks/blocks_contract.dart';
import 'package:nai_launcher/presentation/ui/blocks/blocks_edit.dart';
import 'package:nai_launcher/presentation/ui/blocks/blocks_page.dart';
import 'package:nai_launcher/presentation/ui/blocks/blocks_dock.dart';
import 'package:nai_launcher/presentation/ui/blocks/blocks_instance.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_block_pill.dart';
import 'package:nai_launcher/presentation/wiring/blocks_dock_wiring.dart';
import 'package:nai_launcher/presentation/wiring/block_thumbnail_drop_region.dart';
import 'package:nai_launcher/presentation/wiring/blocks_library_wiring.dart';
import 'package:nai_launcher/presentation/wiring/blocks_library_backend.dart';
import 'package:nai_launcher/presentation/wiring/blocks_platform.dart';
import 'package:nai_launcher/presentation/wiring/blocks_preferences.dart';
import 'package:nai_launcher/presentation/wiring/blocks_quick_save_wiring.dart';
import 'package:nai_launcher/presentation/wiring/generation_backend.dart';
import 'package:nai_launcher/presentation/widgets/navigation/window_chrome_layout.dart';
import 'package:nai_launcher/presentation/widgets/drop/global_drop_handler.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_image_drop_overlay.dart';
import 'package:nai_launcher/presentation/widgets/prompt/pills/prompt_pill_editor.dart';
import 'package:nai_launcher/presentation/widgets/prompt/unified/unified_prompt_config.dart';
import 'package:nai_launcher/data/models/prompt_block/pill_document.dart';
import 'package:nai_launcher/data/models/style_explore/style_book.dart';
import 'package:nai_launcher/presentation/ui/style_lab/style_lab_page.dart';
import 'package:nai_launcher/presentation/wiring/style_lab_wiring.dart'
    show styleLabBlockById;

class MemoryCharacters extends CharacterPromptNotifier {
  @override
  CharacterPromptConfig build() => const CharacterPromptConfig();
}

class MemoryRagSettings extends RagSettingsController {
  @override
  RagSettings build() => const RagSettings();
  @override
  Future<void> update(RagSettings value) async {
    state = value;
  }
}

class MemoryRag extends RagController {
  final ids = <String>[];
  final requests = <RagTextQuery>[];
  @override
  RagStatus build() => const RagStatus(
    sources: {
      RagSource.blocks: RagStatus(
        phase: 'ready',
        indexed: 10,
        total: 10,
        complete: true,
      ),
    },
  );
  @override
  Future<List<RagSearchHit>> searchText(
    RagTextQuery query, {
    required RagCancellation cancellation,
    bool throwOnError = false,
  }) async {
    requests.add(query);
    return [
      for (final id in ids)
        RagSearchHit(
          id: id,
          title: 'Saved',
          snippet: 'rain',
          section: 'positive',
        ),
    ];
  }
}

class MemorySettings extends LocalStorageService {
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

class MemoryBlockStorage extends PromptBlockStorage {
  final blocks = <String, PromptBlock>{};
  final folders = <String, PromptBlockFolder>{};
  final collections = <String, PromptBlockCollection>{};
  final meta = <String, String>{};
  List<PromptBlockPaletteEntry> palette = [];
  @override
  Future<void> init() async {}
  @override
  Future<List<PromptBlock>> getBlocks() async => blocks.values.toList();
  @override
  Future<PromptBlock?> getBlock(String id) async => blocks[id];
  @override
  Future<PromptBlock?> transformBlock(
    String id,
    PromptBlock? Function(PromptBlock?) transform,
  ) async {
    final next = transform(blocks[id]);
    if (next == null) {
      blocks.remove(id);
    } else {
      blocks[id] = next;
    }
    return next;
  }

  @override
  Future<void> putBlock(PromptBlock value) async {
    blocks[value.id] = value;
  }

  @override
  Future<void> putBlocks(
    Iterable<PromptBlock> values, {
    void Function()? beforeWrite,
  }) async {
    beforeWrite?.call();
    for (final value in values) {
      blocks[value.id] = value;
    }
  }

  @override
  Future<void> deleteBlock(String id) async {
    blocks.remove(id);
  }

  @override
  Future<void> deleteBlocks(Iterable<String> ids) async {
    for (final id in ids) {
      blocks.remove(id);
    }
  }

  @override
  Future<List<PromptBlockFolder>> getFolders() async => folders.values.toList();
  @override
  Future<PromptBlockFolder?> getFolder(String id) async => folders[id];
  @override
  Future<void> putFolder(
    PromptBlockFolder value, {
    void Function()? beforeWrite,
  }) async {
    beforeWrite?.call();
    folders[value.id] = value;
  }

  @override
  Future<void> putFolders(
    Iterable<PromptBlockFolder> values, {
    void Function()? beforeWrite,
  }) async {
    beforeWrite?.call();
    for (final value in values) {
      folders[value.id] = value;
    }
  }

  @override
  Future<void> deleteFolder(String id, {void Function()? beforeWrite}) async {
    beforeWrite?.call();
    folders.remove(id);
  }

  @override
  Future<void> deleteFolders(Iterable<String> ids) async {
    for (final id in ids) {
      folders.remove(id);
    }
  }

  @override
  Future<List<PromptBlockCollection>> getCollections() async =>
      collections.values.toList();
  @override
  Future<PromptBlockCollection?> getCollection(String id) async =>
      collections[id];
  @override
  Future<void> putCollection(
    PromptBlockCollection value, {
    void Function()? beforeWrite,
  }) async {
    beforeWrite?.call();
    collections[value.id] = value;
  }

  @override
  Future<void> putCollections(
    Iterable<PromptBlockCollection> values, {
    void Function()? beforeWrite,
  }) async {
    beforeWrite?.call();
    for (final value in values) {
      collections[value.id] = value;
    }
  }

  @override
  Future<void> deleteCollection(String id) async {
    collections.remove(id);
  }

  @override
  Future<void> deleteCollections(
    Iterable<String> ids, {
    void Function()? beforeWrite,
  }) async {
    beforeWrite?.call();
    for (final id in ids) {
      collections.remove(id);
    }
  }

  @override
  Future<List<PromptBlockPaletteEntry>> getPaletteEntries() async =>
      List.of(palette);
  @override
  Future<void> putPaletteEntries(List<PromptBlockPaletteEntry> entries) async {
    palette = List.of(entries);
  }

  @override
  Future<String?> getMeta(String name) async => meta[name];
  @override
  Future<void> putMeta(String name, String value) async {
    meta[name] = value;
  }
}

class TestPlatform extends BlocksPlatform {
  final calls = <String>[];
  final backups = <String>[];
  @override
  Future<void> backupDraft(String snapshot) async {
    backups.add(snapshot);
  }

  @override
  Future<BlockThumbPick?> pickThumbnail() async {
    calls.add('thumbnail');
    return null;
  }

  @override
  Future<List<BlockThumbPick>> pickThumbnails() async {
    calls.add('thumbnails');
    return [];
  }

  @override
  Future<List<String>> pickTxt(String title) async {
    calls.add('txt');
    return [];
  }

  @override
  Future<String?> pickDirectory(String title) async {
    calls.add('folder');
    return null;
  }

  @override
  Future<Map<String, dynamic>?> pickBackup(String title) async {
    calls.add('importBackup');
    return null;
  }

  @override
  Future<void> exportBackup(Map<String, dynamic> data, String title) async {
    calls.add('exportBackup');
  }

  @override
  Future<void> exportTxt(List<PromptBlock> blocks, String title) async {
    calls.add('export:${blocks.length}');
  }
}

class _MemoryGenerationPlatform extends GenerationPlatform {
  @override
  Future<void> backupDraft(Map<String, dynamic> snapshot) async {}
}

class _BlockDropPaths extends PathProviderPlatform {
  _BlockDropPaths(this.directory);
  final Directory directory;

  @override
  Future<String?> getApplicationSupportPath() async => directory.path;

  @override
  Future<String?> getApplicationDocumentsPath() async => directory.path;
}

void main() {
  prepareDropTestPlatform();
  setUpAll(AppLoggerTestIsolation.setUp);
  tearDownAll(AppLoggerTestIsolation.tearDown);
  late PromptBlockStorage storage;
  late ProviderContainer container;
  late BlocksLibraryBackend backend;
  late TestPlatform platform;
  late String blockId;
  ProviderContainer createContainer() => ProviderContainer(
    overrides: [
      emptyTagExpansionOverride,
      promptBlockStorageProvider.overrideWithValue(storage),
      localStorageServiceProvider.overrideWithValue(MemorySettings()),
      characterPromptNotifierProvider.overrideWith(MemoryCharacters.new),
      blocksPlatformProvider.overrideWithValue(platform),
      generationPlatformProvider.overrideWithValue(_MemoryGenerationPlatform()),
      ragSettingsProvider.overrideWith(MemoryRagSettings.new),
      ragControllerProvider.overrideWith(MemoryRag.new),
      tipEpochProvider.overrideWith((ref) => const Stream.empty()),
    ],
  );
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = MemoryBlockStorage();
    await storage.init();
    platform = TestPlatform();
    container = createContainer();
    await container.read(promptBlockLibraryNotifierProvider.future);
    await container.read(blocksPreferencesProvider.future);
    backend = container.read(blocksLibraryBackendProvider);
    blockId = (await backend.save(
      const BlockDraft(
        title: 'Style',
        atoms: ['a', 'b'],
        negativeAtoms: ['bad'],
        params: BlockParams(steps: 12),
      ),
    )).id;
  });
  tearDown(() async {
    container.dispose();
    await Future<void>.delayed(Duration.zero);
  });

  Future<void> mount(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(body: WindowChromeScope(child: child)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pumpAndSettle();
  }

  BlocksLibraryPage page(WidgetTester t) =>
      t.widget<BlocksLibraryPage>(find.byType(BlocksLibraryPage));

  testWidgets('library drop opens a draft and open editors own later drops', (
    tester,
  ) async {
    final firstImage = img.encodePng(
      img.Image(
        width: 16,
        height: 20,
        textData: {
          'Software': 'NovelAI',
          'Description': 'rain, umbrella',
          'Comment': '{"prompt":"rain, umbrella","seed":42}',
        },
      ),
    );
    final temp = (await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp(
        'block-drop-wiring-',
      );
      Hive.init(directory.path);
      await ImageMetadataService().initialize();
      await ImageMetadataService().getMetadataFromBytes(firstImage);
      await Hive.close();
      return directory;
    }))!;
    final originalPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _BlockDropPaths(temp);
    addTearDown(() async {
      PathProviderPlatform.instance = originalPaths;
      await temp.delete(recursive: true);
    });

    final router = GoRouter(
      initialLocation: '/prompt-block-library',
      routes: [
        GoRoute(
          path: '/prompt-block-library',
          builder: (_, _) => const GlobalDropHandler(
            child: Scaffold(
              body: WindowChromeScope(child: BlocksLibraryWiring()),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await mount(
      tester,
      MaterialApp.router(
        routerConfig: router,
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
      ),
    );

    final editor = find.byType(BlockEditDialog);
    final editorTarget = find.descendant(
      of: find.byType(BlockThumbnailDropRegion),
      matching: find.byType(DropRegion),
    );
    final title = find.byKey(const Key('block-edit-title'));
    final preview = find.byKey(const Key('block-edit-preview-image'));
    Future<void> waitFor(bool Function() condition) async {
      for (var i = 0; i < 10 && !condition(); i++) {
        await flush(tester);
      }
      expect(condition(), isTrue);
    }

    Future<void> dropImage(
      Finder target,
      Offset at,
      HeldDropReader reader, {
      bool expectPreviewHighlight = false,
    }) async {
      final hit = HitTestResult();
      tester.binding.hitTestInView(hit, at, tester.view.viewId);
      final render = tester.renderObject(target);
      expect(hit.path.any((entry) => entry.target == render), isTrue);
      final session = FixtureDropSession([reader]);
      final drop = tester.widget<DropRegion>(target);
      final position = DropPosition(local: Offset.zero, global: at);
      expect(
        await drop.onDropOver(
          DropOverEvent(session: session, position: position),
        ),
        DropOperation.copy,
      );
      await tester.pump();
      if (expectPreviewHighlight) {
        expect(
          tester.widget<Container>(preview).foregroundDecoration,
          isNotNull,
        );
      }
      await drop.onPerformDrop(
        PerformDropEvent(
          session: session,
          position: position,
          acceptedOperation: DropOperation.copy,
        ),
      );
      expect(reader.fileReads, 1);
      reader.callbackReturned = true;
      reader.release.complete();
      session.items.clear();
      await flush(tester);
      if (expectPreviewHighlight) {
        expect(tester.widget<Container>(preview).foregroundDecoration, isNull);
      }
    }

    final png = img.encodePng(img.Image(width: 16, height: 20));
    await dropImage(
      find.byType(DropRegion),
      tester.getCenter(find.byType(BlocksLibraryPage)),
      HeldDropReader(bytes: firstImage, name: 'from-drop.png'),
    );
    await waitFor(() => editor.evaluate().isNotEmpty);
    expect(editor, findsOneWidget);
    expect(find.byType(UiImageDropOverlay), findsNothing);
    final initialDraft = tester.widget<BlockEditDialog>(editor).data.draft;
    expect(initialDraft.title, 'from-drop');
    expect(initialDraft.text, 'rain, umbrella');
    expect(find.text('1 / 1'), findsOneWidget);
    expect(backend.library.blocks, hasLength(1));
    await tester.enterText(title, 'Draft name');

    await dropImage(
      editorTarget,
      tester.getCenter(title),
      HeldDropReader(bytes: png),
      expectPreviewHighlight: true,
    );
    expect(editor, findsOneWidget);
    expect(find.text('2 / 2'), findsOneWidget);
    expect(backend.library.blocks, hasLength(1));
    await tester.tap(find.byKey(const Key('block-edit-save')));
    await flush(tester);
    expect(editor, findsNothing);
    await waitFor(() => backend.library.blocks.length == 2);
    final saved = backend.library.blocks.singleWhere((b) => b.id != blockId);
    expect(saved.title, 'Draft name');
    expect(saved.content, 'rain, umbrella');
    expect(saved.thumbnails, hasLength(2));
    expect(
      saved.thumbnails.every((image) => File(image.path).existsSync()),
      isTrue,
    );

    tester
        .state<BlocksLibraryPageState>(find.byType(BlocksLibraryPage))
        .openEdit(saved.id);
    await tester.pumpAndSettle();
    await dropImage(
      editorTarget,
      tester.getCenter(title),
      HeldDropReader(bytes: png),
      expectPreviewHighlight: true,
    );
    expect(find.text('3 / 3'), findsOneWidget);
    await tester.tap(find.byKey(const Key('block-edit-save')));
    await waitFor(() => backend.requireBlock(saved.id).thumbnails.length == 3);
    final edited = backend.requireBlock(saved.id);
    expect(edited.thumbnails.take(2), saved.thumbnails);

    tester.view.physicalSize = const Size(860, 800);
    tester
        .state<BlocksLibraryPageState>(find.byType(BlocksLibraryPage))
        .openEdit(saved.id);
    await tester.pumpAndSettle();
    await dropImage(
      editorTarget,
      tester.getCenter(title),
      HeldDropReader(bytes: png),
    );
    expect(find.byTooltip('4 张预览图'), findsOneWidget);
    await tester.tap(find.byKey(const Key('block-edit-cancel')));
    await flush(tester);
    expect(backend.requireBlock(saved.id).thumbnails, edited.thumbnails);
    expect(tester.takeException(), isNull);
  });

  testWidgets('library mounts real data and preference callbacks persist', (
    tester,
  ) async {
    await mount(tester, const BlocksLibraryWiring());
    expect(page(tester).data.counts.all, 1);
    final actions = page(tester).actions;
    actions.onViewChanged(BlocksView.list);
    actions.onSidebarChanged(false);
    actions.onInspectorChanged(false);
    actions.onCardSizeChanged(.8);
    actions.onSortChanged(BlocksSort.title, descending: false);
    actions.onToggleFolder('folder', true);
    await flush(tester);
    expect(page(tester).data.view, BlocksView.list);
    expect(page(tester).data.sidebarOpen, isFalse);
    expect(page(tester).data.inspectorOpen, isFalse);
    expect(page(tester).data.cardSize, .8);
    actions.onSelect(blockId);
    actions.onQueryChanged('missing');
    await flush(tester);
    expect(page(tester).data.selectedId, isNull);
    page(tester).actions.onQueryChanged('');
    await flush(tester);
    expect(page(tester).data.selectedId, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'management mutation hooks use real storage and preserve other fields',
    (tester) async {
      await mount(tester, const BlocksLibraryWiring());
      await tester.runAsync(
        () => page(
          tester,
        ).actions.onCreate(const BlockDraft(title: 'New', atoms: ['x'])),
      );
      final actions = page(tester).actions;
      actions.onSetFavorite([blockId], true);
      actions.onUpdate(blockId, const BlockPatch(title: 'Updated'));
      actions.onBatchStyle(
        [blockId],
        color: Colors.red,
        look: BlockAppearance.dots,
      );
      actions.onAddTag([blockId], const BlockTag('tag', Colors.blue));
      await flush(tester);
      expect(backend.requireBlock(blockId).title, 'Updated');
      expect(backend.requireBlock(blockId).isFavorite, isTrue);
      expect(backend.requireBlock(blockId).appearance, 'dots');
      actions.onRenameTag('tag', 'renamed');
      actions.onSetTagColor('renamed', Colors.green);
      await flush(tester);
      expect(backend.requireBlock(blockId).tags.single.name, 'renamed');
      expect(backend.requireBlock(blockId).tags.single.color, '#FF4CAF50');
      actions.onRemoveTag([blockId], 'renamed');
      actions.onAddToPalette([blockId]);
      actions.onDuplicate(blockId);
      await flush(tester);
      expect(backend.requireBlock(blockId).tags, isEmpty);
      expect(
        (await tester.runAsync(
          storage.getPaletteEntries,
        ))!.map((entry) => entry.id).toList(),
        contains(blockId),
      );
      expect(backend.library.blocks, hasLength(3));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'folder and collection hooks create rename move reorder and add/remove references',
    (tester) async {
      await mount(tester, const BlocksLibraryWiring());
      final a = page(tester).actions;
      final folder = await tester.runAsync(() => a.onCreateFolder('Folder'));
      final parent = await tester.runAsync(() => a.onCreateFolder('Parent'));
      final collection = await tester.runAsync(
        () => a.onCreateCollection('Collection', isFolder: false),
      );
      a.onRenameFolder(folder!, 'Renamed');
      a.onMoveFolder(folder, parent);
      a.onRenameCollection(collection!, 'New collection');
      a.onDropToFolder([blockId], folder, BlocksDropMode.move);
      await flush(tester);
      a.onDropToCollection([blockId], collection, BlocksDropMode.copy);
      await flush(tester);
      expect(backend.library.folderById(folder)!.parentId, parent);
      expect(backend.requireBlock(blockId).folderId, folder);
      expect(backend.library.collectionById(collection)!.blockIds, [blockId]);
      a.onRemoveFromCollection([blockId], collection);
      a.onReorderFolder(folder, -1);
      await flush(tester);
      expect(backend.library.collectionById(collection)!.blockIds, isEmpty);
      a.onInsertFolderBeside(folder, parent!, after: false);
      await flush(tester);
      expect(backend.library.folderById(folder)!.parentId, isNull);
      final roots = backend.library.foldersIn(null).map((f) => f.id).toList();
      expect(roots.indexOf(folder) + 1, roots.indexOf(parent));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'folder deletion requires a path selection and moves blocks out of the subtree',
    (tester) async {
      final library = backend.notifier;
      final (source, child, archiveTarget) = (await tester.runAsync(() async {
        final source = await library.createFolder(name: 'V5');
        final child = await library.createFolder(
          name: '保留内容',
          parentId: source.id,
        );
        final archive = await library.createFolder(name: '归档');
        final archiveTarget = await library.createFolder(
          name: '角色',
          parentId: archive.id,
        );
        final other = await library.createFolder(name: '素材');
        await library.createFolder(name: '角色', parentId: other.id);
        await backend.patch(blockId, BlockPatch(folderId: child.id));
        return (source, child, archiveTarget);
      }))!;
      await mount(tester, const BlocksLibraryWiring());

      page(tester).actions.onDeleteFolder(source.id);
      await tester.pumpAndSettle();
      final dialog = find.byType(Dialog);
      Finder inDialog(Finder matching) =>
          find.descendant(of: dialog, matching: matching);
      final confirm = inDialog(
        find.widgetWithText(StudioDialogBtn, '移动块并删除文件夹'),
      );
      expect(tester.widget<StudioDialogBtn>(confirm).onPressed, isNotNull);
      await tester.tap(inDialog(find.text('将块移到其他文件夹')));
      await tester.pumpAndSettle();
      expect(tester.widget<StudioDialogBtn>(confirm).onPressed, isNull);

      final search = inDialog(find.byType(TextField));
      await tester.enterText(search, '保留内容');
      await tester.pumpAndSettle();
      expect(inDialog(find.text('没有匹配的文件夹')), findsOneWidget);
      await tester.enterText(search, '角色');
      await tester.pumpAndSettle();
      expect(inDialog(find.text('归档 / 角色')), findsOneWidget);
      expect(inDialog(find.text('素材 / 角色')), findsOneWidget);
      await tester.enterText(search, '归档/角色');
      await tester.pumpAndSettle();
      expect(inDialog(find.text('素材 / 角色')), findsNothing);
      await tester.tap(inDialog(find.text('归档 / 角色')));
      await tester.pumpAndSettle();
      expect(tester.widget<StudioDialogBtn>(confirm).onPressed, isNotNull);
      await tester.tap(confirm);
      await flush(tester);

      expect(backend.library.folderById(source.id), isNull);
      expect(backend.library.folderById(child.id), isNull);
      expect(backend.requireBlock(blockId).folderId, archiveTarget.id);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'folder deletion defaults to moving blocks to root after cancellation',
    (tester) async {
      final library = backend.notifier;
      final source = (await tester.runAsync(() async {
        final folder = await library.createFolder(name: 'V5');
        await backend.patch(blockId, BlockPatch(folderId: folder.id));
        return folder;
      }))!;
      await mount(tester, const BlocksLibraryWiring());

      Future<void> show(String id) async {
        page(tester).actions.onDeleteFolder(id);
        await tester.pumpAndSettle();
      }

      await show(source.id);
      expect(find.text('没有可选的其他文件夹'), findsOneWidget);
      await tester.tap(find.text('永久删除块'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(StudioDialogBtn, '删除文件夹和块'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await flush(tester);
      expect(find.byType(Dialog), findsNothing);
      expect(backend.requireBlock(blockId).folderId, source.id);

      await show(source.id);
      await tester.tap(find.widgetWithText(StudioDialogBtn, '移动块并删除文件夹'));
      await flush(tester);
      expect(backend.library.folderById(source.id), isNull);
      expect(backend.requireBlock(blockId).folderId, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('folder deletion can explicitly delete its nested blocks', (
    tester,
  ) async {
    final source = (await tester.runAsync(() async {
      final library = backend.notifier;
      final folder = await library.createFolder(name: 'V5');
      final child = await library.createFolder(
        name: '子文件夹',
        parentId: folder.id,
      );
      await backend.patch(blockId, BlockPatch(folderId: child.id));
      return folder;
    }))!;
    await mount(tester, const BlocksLibraryWiring());
    page(tester).actions.onDeleteFolder(source.id);
    await tester.pumpAndSettle();
    await tester.tap(find.text('永久删除块'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(StudioDialogBtn, '删除文件夹和块'));
    await flush(tester);
    expect(backend.library.folders, isEmpty);
    expect(backend.library.blockById(blockId), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'import/export/thumbnail cancellation routes through injected platform',
    (tester) async {
      await mount(tester, const BlocksLibraryWiring());
      final a = page(tester).actions;
      a.onImportTxt();
      a.onImportFolder();
      a.onImportCuration();
      a.onImportBackup();
      a.onExportBackup();
      a.onExport([blockId]);
      await tester.runAsync(a.onPickThumbnail);
      expect(await tester.runAsync(a.onPickThumbnails!), isEmpty);
      final params = await tester.runAsync(a.onCaptureParams);
      await flush(tester);
      expect(
        platform.calls,
        containsAll([
          'txt',
          'folder',
          'folder',
          'importBackup',
          'exportBackup',
          'export:1',
          'thumbnail',
          'thumbnails',
        ]),
      );
      expect(params, isNotNull);
      expect(backend.library.blocks, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'library insertion backs up before paired insertion and preserves existing drafts',
    (tester) async {
      final params = container.read(generationParamsNotifierProvider.notifier);
      params.updatePrompt('existing');
      params.updateNegativePrompt('existing bad');
      await mount(tester, const BlocksLibraryWiring());
      page(tester).actions.onInsert([blockId, blockId]);
      await flush(tester);
      expect(platform.backups, hasLength(1));
      final main = container.read(pillWorkspaceProvider(PillScopes.main));
      final negative = container.read(
        pillWorkspaceProvider(PillScopes.negative),
      );
      expect(main.projection, contains('existing'));
      expect(negative.projection, contains('existing bad'));
      expect(
        main.document.instances.values.single.bundleId,
        negative.document.instances.values.single.bundleId,
      );
      expect(container.read(blocksPreferencesProvider).requireValue.recentIds, [
        blockId,
      ]);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'explicit resource lane overrides stale focus and preserves paired bundle insertion',
    (tester) async {
      final params = container.read(generationParamsNotifierProvider.notifier);
      params.updatePromptImmediately('keep positive');
      params.updateNegativePromptImmediately('keep negative');
      await mount(tester, const BlocksLibraryWiring());
      container.read(pillActiveEditorTargetProvider.notifier).state = (
        scope: PillScopes.main,
        caret: 0,
      );
      final host = tester.state<ConsumerState>(
        find.byType(BlocksLibraryWiring),
      );
      await tester.runAsync(
        () => BlocksActions(host.ref, host.context, () => host.mounted).insert(
          [blockId],
          targetScope: PillScopes.negative,
          propagateErrors: true,
        ),
      );
      await flush(tester);
      expect(platform.backups, hasLength(1));
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).projection,
        contains('keep positive'),
      );
      expect(
        container.read(pillActiveEditorTargetProvider)?.scope,
        PillScopes.negative,
      );
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.negative))
            .document
            .instances,
        isNotEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'style picker reads whole bodies across folders without inserting or rolling',
    (tester) async {
      late String parentId, childId, poolId;
      await tester.runAsync(() async {
        parentId = (await backend.notifier.createFolder(name: 'Artist')).id;
        childId = (await backend.notifier.createFolder(
          name: 'Core',
          parentId: parentId,
        )).id;
        poolId = (await backend.save(
          BlockDraft(
            title: 'Pool',
            folderId: childId,
            atoms: const [
              'artist:River',
              '1.2::artist:Night::',
              'artist:River',
            ],
            negativeAtoms: const ['excluded'],
            params: const BlockParams(steps: 46),
          ),
        )).id;
        await backend.notifier.setFavorite([poolId], true);
        await container
            .read(blocksPreferencesProvider.notifier)
            .recordUse(poolId);
      });
      final book = StyleBook.empty('Test');
      final scene = book.scene;
      final main = container.read(pillWorkspaceProvider(PillScopes.main));
      final before = container
          .read(promptBlockLibraryNotifierProvider)
          .requireValue;
      int changes = 0;
      await mount(
        tester,
        StyleLabPage(
          book: book,
          quota: ({required openRight}) => const SizedBox.shrink(),
          blockPicker: (selection) => BlocksDockWiring(selection: selection),
          readBlock: (id) => styleLabBlockById(
            container.read(promptBlockLibraryNotifierProvider).valueOrNull,
            id,
          ),
          changed: () => changes++,
          generate: () => fail('Unexpected generation'),
          cancel: () {},
          pick: () async => null,
        ),
      );
      Future<void> tap(String key) async {
        await tester.tap(find.byKey(Key(key)).first);
        await tester.pumpAndSettle();
      }

      BlocksDock dock() => tester.widget<BlocksDock>(find.byType(BlocksDock));
      await tap('style-start');
      final pool = find.byKey(Key('dock-pill-$poolId'));
      expect(pool, findsNWidgets(2));
      expect(dock().actions.onInsertWithMode, isNull);
      await tap('dock-pill-$poolId');
      await tap('dock-group-toggle-$parentId');
      await tap('dock-group-toggle-$childId');
      expect(pool, findsNWidgets(3));
      await tester.tap(pool.last);
      await tester.pumpAndSettle();
      expect(dock().selection!.selected, isEmpty);
      await tap('dock-chip-fav');
      expect(pool, findsOneWidget);
      await tap('dock-pill-$poolId');
      await tap('dock-chip-$parentId');
      expect(dock().data.groups.single.blocks.single.id, poolId);
      expect(dock().selection!.selected, {poolId});
      await tap('dock-chip-all');
      final search = find.descendant(
        of: find.byKey(const Key('dock-search')),
        matching: find.byType(TextField),
      );
      await tester.enterText(search, 'Style');
      await tester.pump(const Duration(milliseconds: 350));
      await flush(tester);
      expect(dock().data.results.single.id, blockId);
      await tap('dock-pill-$blockId');
      expect(dock().selection!.selected, {poolId, blockId});
      expect(changes, 0);
      await tap('style-picker-add');
      expect(changes, 1);
      expect(book.active.blocks.map((b) => b.title), ['Pool', 'Style']);
      expect(book.active.blocks.first.names, ['River', 'Night']);
      expect(book.active.blocks.last.names, ['a', 'b']);
      expect(book.active.firstId, 'true/$poolId');
      expect(book.scene, same(scene));
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)),
        same(main),
      );
      expect(
        container.read(promptBlockLibraryNotifierProvider).requireValue,
        same(before),
      );
      expect(container.read(blocksPreferencesProvider).requireValue.recentIds, [
        poolId,
      ]);
      await mount(
        tester,
        const SizedBox(width: 300, child: BlocksDockWiring()),
      );
      expect(find.byKey(Key('dock-group-toggle-$childId')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('dock remembers expansion across pages and resets on restart', (
    tester,
  ) async {
    const sidebar = SizedBox(width: 300, child: BlocksDockWiring());
    await mount(tester, sidebar);
    final dock = tester.widget<BlocksDock>(find.byType(BlocksDock));
    expect(dock.data.total, 1);
    final pill = find.byKey(Key('dock-pill-$blockId'));
    final toggle = find.byKey(const Key('dock-group-toggle-'));
    expect(pill, findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(pill, findsOneWidget);
    await mount(tester, const SizedBox());
    expect(pill, findsNothing);
    await mount(tester, sidebar);
    expect(pill, findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(pill, findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(pill, findsOneWidget);
    await mount(tester, const SizedBox());
    container.dispose();
    container = createContainer();
    await tester.runAsync(() async {
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('blocks_dock_expanded'), isNull);
      await container.read(promptBlockLibraryNotifierProvider.future);
      await container.read(blocksPreferencesProvider.future);
    });
    await mount(tester, sidebar);
    expect(pill, findsNothing);
    await tester.tap(find.byKey(const Key('dock-group-all-')));
    await flush(tester);
    expect(pill, findsOneWidget);
    expect(
      tester.widget<BlocksDock>(find.byType(BlocksDock)).data.filter,
      const BlocksDockFilter.uncategorized(),
    );
    expect(dock.actions.dragDataOf(blockId), isNotNull);
    expect(tester.takeException(), isNull);
  });

  for (final dock in [false, true]) {
    testWidgets(
      '${dock ? 'dock' : 'library'} supplements literal search with saved semantic blocks',
      (tester) async {
        late String semanticId;
        await tester.runAsync(() async {
          semanticId = (await backend.save(
            const BlockDraft(title: 'Storm', text: 'umbrella, rain'),
          )).id;
          await container
              .read(ragSettingsProvider.notifier)
              .update(const RagSettings(enabled: true));
        });
        final rag = container.read(ragControllerProvider.notifier) as MemoryRag;
        rag.ids.addAll([semanticId, 'deleted']);
        await mount(
          tester,
          dock
              ? const SizedBox(width: 300, child: BlocksDockWiring())
              : const BlocksLibraryWiring(),
        );
        if (dock) {
          tester
              .widget<BlocksDock>(find.byType(BlocksDock))
              .actions
              .onQueryChanged('weather');
        } else {
          tester
              .widget<BlocksLibraryPage>(find.byType(BlocksLibraryPage))
              .actions
              .onQueryChanged('weather');
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await flush(tester);
        final results = dock
            ? tester.widget<BlocksDock>(find.byType(BlocksDock)).data.results
            : tester
                  .widget<BlocksLibraryPage>(find.byType(BlocksLibraryPage))
                  .data
                  .blocks;
        expect(results.map((b) => b.id), [semanticId]);
        expect(find.byKey(const Key('blocks-rag-badge')), findsOneWidget);
        expect(rag.requests.last.source, RagSource.blocks);
        expect(rag.requests.last.allowed, containsAll([blockId, semanticId]));
        if (dock) {
          tester
              .widget<BlocksDock>(find.byType(BlocksDock))
              .actions
              .onQueryChanged('Style');
        } else {
          tester
              .widget<BlocksLibraryPage>(find.byType(BlocksLibraryPage))
              .actions
              .onQueryChanged('Style');
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await flush(tester);
        final mixed = dock
            ? tester.widget<BlocksDock>(find.byType(BlocksDock)).data.results
            : tester
                  .widget<BlocksLibraryPage>(find.byType(BlocksLibraryPage))
                  .data
                  .blocks;
        expect(mixed.map((b) => b.id), [blockId, semanticId]);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('dock follows the library tree and filters a whole subtree', (
    tester,
  ) async {
    late String parentId;
    late String childId;
    late String leafId;
    late String emptyId;
    await tester.runAsync(() async {
      final parent = await backend.notifier.createFolder(
        name: 'Parent',
        sortOrder: 1,
      );
      parentId = parent.id;
      emptyId = (await backend.notifier.createFolder(
        name: 'Empty',
        sortOrder: 0,
      )).id;
      final child = await backend.notifier.createFolder(
        name: 'Child',
        parentId: parentId,
      );
      childId = child.id;
      leafId = (await backend.notifier.createFolder(
        name: 'Leaf',
        parentId: childId,
      )).id;
      await backend.patch(blockId, BlockPatch(folderId: leafId));
    });
    await mount(tester, const SizedBox(width: 300, child: BlocksDockWiring()));
    BlocksDockViewData dockData() =>
        tester.widget<BlocksDock>(find.byType(BlocksDock)).data;
    Finder row(String id) => find.byKey(Key('dock-group-$id'));
    Finder toggle(String id) => find.byKey(Key('dock-group-toggle-$id'));
    final pill = find.byKey(Key('dock-pill-$blockId'));
    expect(dockData().groups.map((g) => g.id), ['', emptyId, parentId]);
    expect(dockData().groups.last.count, 1);
    expect(row(childId), findsNothing);
    await tester.tap(toggle(parentId));
    await flush(tester);
    expect(row(childId), findsOneWidget);
    expect(row(leafId), findsNothing);
    expect(
      tester.getTopLeft(toggle(childId)).dx,
      greaterThan(tester.getTopLeft(toggle(parentId)).dx),
    );
    await tester.tap(toggle(childId));
    await flush(tester);
    expect(row(leafId), findsOneWidget);
    expect(pill, findsNothing);
    await tester.tap(find.byKey(Key('dock-group-all-$parentId')));
    await flush(tester);
    expect(dockData().groups.single.blocks.map((b) => b.id), [blockId]);
    expect(pill, findsOneWidget);
    await tester.tap(find.byKey(const Key('dock-folder-back')));
    await flush(tester);
    expect(row(leafId), findsOneWidget);
    expect(pill, findsNothing);

    await tester.tap(find.byKey(Key('dock-chip-$parentId')));
    await flush(tester);
    expect(pill, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'quick save in a section uses global offsets without copying neighbors into the field',
    (tester) async {
      final controller = TextEditingController.fromValue(
        const TextEditingValue(
          text: 'left selected right',
          selection: TextSelection(baseOffset: 5, extentOffset: 13),
        ),
      );
      addTearDown(controller.dispose);
      final provider = pillWorkspaceProvider(PillScopes.main);
      final doc = const PillDocument(
        text: 'start, left selected right, end',
        instances: {},
      ).addSection(7, 'center').addSection(28, 'tail');
      container.read(provider.notifier).restoreDocument(doc);
      await mount(
        tester,
        Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () => showBlockQuickSave(
              context,
              ref,
              controller,
              scope: PillScopes.main,
              sectionId: doc.sections.first.id,
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('block-edit-save')));
      await flush(tester);
      expect(controller.text, 'left \uE000 right');
      expect(container.read(provider).projection, doc.text);
      expect(container.read(provider).document.bodies.last.text, 'end');
      container.read(provider.notifier).undo();
      expect(container.read(provider).document, doc);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    },
  );

  for (final stale in [false, true]) {
    testWidgets(
      'quick save preserves surrounding text and refuses changed selection: $stale',
      (tester) async {
        final controller = TextEditingController.fromValue(
          const TextEditingValue(
            text: 'left selected right',
            selection: TextSelection(baseOffset: 5, extentOffset: 13),
          ),
        );
        addTearDown(controller.dispose);
        container
            .read(pillWorkspaceProvider(PillScopes.main).notifier)
            .setText(controller.text);
        await mount(
          tester,
          Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => showBlockQuickSave(
                context,
                ref,
                controller,
                scope: PillScopes.main,
              ),
              child: const Text('open'),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('block-edit')), findsOneWidget);
        expect(
          find.byKey(const Key('block-edit-replace-selection')),
          findsOneWidget,
        );
        if (stale) {
          controller.value = const TextEditingValue(
            text: 'new user edit',
            selection: TextSelection.collapsed(offset: 3),
          );
          container
              .read(pillWorkspaceProvider(PillScopes.main).notifier)
              .setText(controller.text);
        }
        await tester.tap(find.byKey(const Key('block-edit-save')));
        await flush(tester);
        expect(backend.library.blocks, hasLength(2));
        final lane = container.read(pillWorkspaceProvider(PillScopes.main));
        if (stale) {
          expect(controller.text, 'new user edit');
          expect(lane.document.instances, isEmpty);
          expect(platform.backups, isEmpty);
        } else {
          expect(lane.document.instances, hasLength(1));
          expect(lane.projection, 'left selected right');
          expect(platform.backups, hasLength(1));
          expect(controller.text, 'left \uE000 right');
          final notifier = container.read(
            pillWorkspaceProvider(PillScopes.main).notifier,
          );
          notifier.undo();
          final restored = container.read(
            pillWorkspaceProvider(PillScopes.main),
          );
          expect(
            restored.document.text,
            'left selected right',
            reason: 'selection-to-block must undo as a single operation',
          );
          expect(restored.document.instances, isEmpty);
          notifier.redo();
          expect(
            container.read(pillWorkspaceProvider(PillScopes.main)).document,
            lane.document,
          );
        }
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'quick save with replaceSelection toggled off saves via BlockEditDialog without mutating text',
    (tester) async {
      final controller = TextEditingController.fromValue(
        const TextEditingValue(
          text: 'left selected right',
          selection: TextSelection(baseOffset: 5, extentOffset: 13),
        ),
      );
      addTearDown(controller.dispose);
      container
          .read(pillWorkspaceProvider(PillScopes.main).notifier)
          .setText(controller.text);
      await mount(
        tester,
        Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () => showBlockQuickSave(
              context,
              ref,
              controller,
              scope: PillScopes.main,
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('block-edit-replace-selection')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('block-edit-save')));
      await flush(tester);

      expect(backend.library.blocks, hasLength(2));
      expect(controller.text, 'left selected right');
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.main))
            .document
            .instances,
        isEmpty,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('delete and undo operate only on this deletion snapshot', (
    tester,
  ) async {
    await mount(tester, const BlocksLibraryWiring());
    page(tester).actions.onDelete([blockId]);
    await flush(tester);
    expect(backend.library.blocks, isEmpty);
    await tester.tap(find.text('撤销'));
    await flush(tester);
    expect(backend.library.blocks.single.id, blockId);
    expect(tester.takeException(), isNull);
  });

  testWidgets('delete undo notice dismisses itself after a few seconds', (
    tester,
  ) async {
    await mount(tester, const BlocksLibraryWiring());
    page(tester).actions.onDelete([blockId]);
    await flush(tester);
    expect(find.text('撤销'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('撤销'), findsNothing);
    expect(backend.library.blocks, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'repeated library reveal clears filters and reselects the same block',
    (tester) async {
      late BlocksActions host;
      final router = GoRouter(
        initialLocation: '/prompt-block-library',
        routes: [
          GoRoute(
            path: '/prompt-block-library',
            builder: (context, state) => Consumer(
              builder: (context, ref, _) {
                host = BlocksActions(ref, context, () => context.mounted);
                return const BlocksLibraryWiring();
              },
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await mount(
        tester,
        MaterialApp.router(
          routerConfig: router,
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
        ),
      );
      host.showInLibrary(blockId);
      await flush(tester);
      page(tester).actions.onQueryChanged('missing');
      await flush(tester);
      expect(page(tester).data.selectedId, isNull);
      host.showInLibrary(blockId);
      await flush(tester);
      expect(page(tester).data.query, '');
      expect(page(tester).data.selectedId, blockId);
      expect(tester.takeException(), isNull);
    },
  );

  for (final changedBeforeOpen in [false, true]) {
    testWidgets(
      'management editor matches its displayed revision: $changedBeforeOpen',
      (tester) async {
        await mount(tester, const BlocksLibraryWiring());
        if (changedBeforeOpen) {
          await tester.runAsync(
            () =>
                backend.patch(blockId, const BlockPatch(title: 'Latest title')),
          );
          await flush(tester);
        }
        tester
            .state<BlocksLibraryPageState>(find.byType(BlocksLibraryPage))
            .openEdit(blockId);
        await tester.pumpAndSettle();
        if (!changedBeforeOpen) {
          await tester.runAsync(
            () => backend.notifier.updateBlock(
              backend.requireBlock(blockId).copyWith(useCount: 7),
            ),
          );
          await flush(tester);
        }
        await tester.tap(find.byKey(const Key('block-edit-save')));
        await flush(tester);
        expect(
          backend.requireBlock(blockId).title,
          changedBeforeOpen ? 'Latest title' : 'Style',
        );
        expect(
          backend.requireBlock(blockId).useCount,
          changedBeforeOpen ? 0 : 7,
        );
        expect(platform.backups, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'management editor refuses a newer library edit and retains the rejected draft',
    (tester) async {
      await mount(tester, const BlocksLibraryWiring());
      page(tester).actions.onSelect(blockId);
      await tester.pump();
      tester
          .state<BlocksLibraryPageState>(find.byType(BlocksLibraryPage))
          .openEdit(blockId);
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => backend.patch(
          blockId,
          const BlockPatch(title: 'New external edit'),
        ),
      );
      await flush(tester);
      await tester.tap(find.byKey(const Key('block-edit-save')));
      await flush(tester);
      expect(backend.requireBlock(blockId).title, 'New external edit');
      expect(platform.backups, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'editor opens locked instance card and saves complete roll settings',
    (tester) async {
      await mount(
        tester,
        const SizedBox(
          width: 960,
          height: 360,
          child: PromptPillEditor(
            config: UnifiedPromptConfig(
              enableSyntaxHighlight: false,
              enableAutoFormat: false,
            ),
          ),
        ),
      );
      container
          .read(pillWorkspaceProvider(PillScopes.main).notifier)
          .insertBlockAt(offset: 0, blockId: blockId);
      await flush(tester);
      await tester.tap(find.byType(UiBlockPill).first);
      await tester.pumpAndSettle();
      expect(find.byType(BlockInstanceCard), findsOneWidget);
      expect(find.byKey(const Key('block-card-genetic')), findsNothing);
      final card = tester.widget<BlockInstanceCard>(
        find.byType(BlockInstanceCard),
      );
      card.actions.onSaveSettings(
        const BlockRollSettings(
          mode: BlockMode.random,
          countMin: 2,
          countMax: 2,
          probability: .7,
        ),
      );
      await flush(tester);
      final instance = container
          .read(pillWorkspaceProvider(PillScopes.main))
          .document
          .instances
          .values
          .single;
      expect(instance.settings.mode, PillRollMode.random);
      expect(instance.settings.triggerProbability, .7);
      expect(instance.settings.countMin, 2);
      final current = tester.widget<BlockInstanceCard>(
        find.byType(BlockInstanceCard),
      );
      final before = container
          .read(pillWorkspaceProvider(PillScopes.main))
          .document;
      current.actions.sample(
        const BlockRollSettings(mode: BlockMode.random),
        3,
      );
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).document,
        before,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'exploration prompt instance backs up genetic toggle without changing rolls',
    (tester) async {
      final notifier = container.read(
        pillWorkspaceProvider(PillScopes.main).notifier,
      );
      notifier.insertBlockAt(offset: 0, blockId: blockId);
      final marker = container
          .read(pillWorkspaceProvider(PillScopes.main))
          .document
          .instances
          .keys
          .single;
      notifier.updateInstanceSettings(
        marker,
        const PillInstanceSettings(mode: PillRollMode.sequential),
      );
      final before = container
          .read(pillWorkspaceProvider(PillScopes.main))
          .document
          .instances[marker]!;
      await mount(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: BlockInstanceWiring(
            scope: PillScopes.main,
            marker: marker,
            onDismiss: () {},
            allowEvolutionToggle: true,
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('block-card-genetic')));
      await flush(tester);
      final after = container
          .read(pillWorkspaceProvider(PillScopes.main))
          .document
          .instances[marker]!;
      expect(after.evolutionEnabled, isTrue);
      expect(after.currentRoll, before.currentRoll);
      expect(after.sequenceCursor, before.sequenceCursor);
      expect(platform.backups, hasLength(1));
      await tester.tap(find.byKey(const Key('block-card-genetic')));
      await flush(tester);
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.main))
            .document
            .instances[marker]!
            .evolutionEnabled,
        isFalse,
      );
      expect(platform.backups, hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'standalone temporary instance shows its own title and no revert in the card',
    (tester) async {
      const marker = '';
      final notifier = container.read(
        pillWorkspaceProvider(PillScopes.main).notifier,
      );
      notifier.restoreDocument(
        PillDocument(
          text: 'masterpiece, $marker',
          instances: {
            marker: PillInstance(
              blockId: '',
              temp: PillTempContent(
                content: 'white dress, straw hat',
                originalContent: '',
                editedAt: DateTime(2026, 10, 28, 9, 5),
                editedBy: 'agent',
                title: '服装',
                color: '#FF1E88E5',
              ),
            ),
          },
        ),
      );
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).projection,
        'masterpiece, white dress, straw hat',
      );
      await mount(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: BlockInstanceWiring(
            scope: PillScopes.main,
            marker: marker,
            onDismiss: () {},
          ),
        ),
      );
      expect(find.byKey(const Key('block-temp-card')), findsOneWidget);
      expect(find.text('服装'), findsWidgets);
      expect(find.text('块已删除'), findsNothing);
      expect(find.byKey(const Key('block-temp-revert')), findsNothing);
      expect(find.byKey(const Key('block-temp-compare')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'formatPromptTextInsertion handles commas, spaces, and mid-text insertion cleanly',
    () {
      final r1 = formatPromptTextInsertion('', 0, 'silver hair');
      expect(''.replaceRange(r1.start, r1.end, r1.text), 'silver hair');

      final r2 = formatPromptTextInsertion('masterpiece', 11, 'silver hair');
      expect(
        'masterpiece'.replaceRange(r2.start, r2.end, r2.text),
        'masterpiece, silver hair',
      );

      final r3 = formatPromptTextInsertion('masterpiece, ', 13, 'silver hair');
      expect(
        'masterpiece, '.replaceRange(r3.start, r3.end, r3.text),
        'masterpiece, silver hair',
      );

      final r4 = formatPromptTextInsertion('left right', 5, 'mid');
      expect(
        'left right'.replaceRange(r4.start, r4.end, r4.text),
        'left, mid, right',
      );
    },
  );

  testWidgets(
    'BlocksDock header toggle switches between block and plain-text insertion (including dual-sided blocks & drag data)',
    (tester) async {
      late PromptBlock dual;
      await tester.runAsync(() async {
        dual = await backend.save(
          const BlockDraft(
            title: '雨夜巨构',
            atoms: ['rain', 'neon reflection'],
            negativeAtoms: ['flat lighting', 'washed out'],
          ),
        );
      });
      container
          .read(pillWorkspaceProvider(PillScopes.main).notifier)
          .setText('masterpiece');
      container
          .read(pillWorkspaceProvider(PillScopes.negative).notifier)
          .setText('lowres');

      await mount(
        tester,
        const SizedBox(width: 300, height: 640, child: BlocksDockWiring()),
      );
      await flush(tester);

      // Expand uncategorized root so our dual block pill is visible
      await tester.tap(find.byKey(const Key('dock-group-toggle-')));
      await flush(tester);

      final toggle = find.byKey(const Key('dock-insert-mode-toggle'));
      expect(toggle, findsOneWidget);
      expect(
        find.descendant(of: toggle, matching: find.text('块')),
        findsOneWidget,
      );

      // Default drag data has insertAsText == false
      Draggable<Object> dragFor(String id) => tester.widget<Draggable<Object>>(
        find.descendant(
          of: find.byKey(Key('dock-pill-$id')).first,
          matching: find.byType(Draggable<Object>),
        ),
      );
      expect(
        (dragFor(dual.id).data as PromptBlockDragData).insertAsText,
        isFalse,
      );

      // Right-click in block mode -> temporary plain-text insert does NOT flip toggle
      await tester.tap(
        find.byKey(Key('dock-pill-${dual.id}')).first,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('临时以纯文本插入'), findsOneWidget);
      await tester.tap(find.text('临时以纯文本插入'));
      await flush(tester);
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).document.text,
        'masterpiece, rain, neon reflection',
      );
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.main))
            .document
            .instances,
        isEmpty,
      );
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.negative))
            .document
            .text,
        'lowres, flat lighting, washed out',
      );
      expect(
        container.read(blocksPreferencesProvider).requireValue.dockInsertMode,
        BlockInsertMode.block,
      );

      // Reset lanes before testing persistent plain-text mode toggle
      container
          .read(pillWorkspaceProvider(PillScopes.main).notifier)
          .setText('masterpiece');
      container
          .read(pillWorkspaceProvider(PillScopes.negative).notifier)
          .setText('lowres');

      // Switch to Plain Text mode
      await tester.tap(toggle);
      await flush(tester);
      expect(
        find.descendant(of: toggle, matching: find.text('文本')),
        findsOneWidget,
      );
      expect(find.text('单击 / 拖拽：直接展开纯文本插入 · 右键更多'), findsOneWidget);
      expect(
        container.read(blocksPreferencesProvider).requireValue.dockInsertMode,
        BlockInsertMode.text,
      );
      expect(
        (dragFor(dual.id).data as PromptBlockDragData).insertAsText,
        isTrue,
      );

      // Clicking the dual-sided block expands BOTH positive & negative as plain text (zero pill instances!)
      await tester.tap(find.byKey(Key('dock-pill-${dual.id}')).first);
      await flush(tester);

      final mainLane = container.read(pillWorkspaceProvider(PillScopes.main));
      final negLane = container.read(
        pillWorkspaceProvider(PillScopes.negative),
      );
      expect(mainLane.document.instances, isEmpty);
      expect(negLane.document.instances, isEmpty);
      expect(mainLane.document.text, 'masterpiece, rain, neon reflection');
      expect(negLane.document.text, 'lowres, flat lighting, washed out');

      // Single-step undo restores main text cleanly
      container.read(pillWorkspaceProvider(PillScopes.main).notifier).undo();
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).document.text,
        'masterpiece',
      );

      // Right-click in text mode -> temporary block insert creates a real pill instance without flipping toggle
      await tester.tap(
        find.byKey(Key('dock-pill-${dual.id}')).first,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('临时以块插入'), findsOneWidget);
      await tester.tap(find.text('临时以块插入'));
      await flush(tester);
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.main))
            .document
            .instances,
        isNotEmpty,
      );
      expect(
        container.read(blocksPreferencesProvider).requireValue.dockInsertMode,
        BlockInsertMode.text,
      );
      // Flush GenerationParamsNotifier._schedulePromptPersist (300ms debounce)
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);
    },
  );
}
