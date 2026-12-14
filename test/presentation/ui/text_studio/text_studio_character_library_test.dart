import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_codex_page.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_visual_panel.dart';

Uint8List _solidPng(int r, int g, int b) {
  final image = img.Image(width: 32, height: 48, numChannels: 4);
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      image.setPixelRgba(x, y, r, g, b, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

TextStudioActions _noopActions({
  ValueChanged<TextPersona>? onUpdatePersona,
  void Function(String storyId, String? personaId)? onBindStoryPersona,
  void Function(String storyId, String personaId)? onToggleStoryMountedPersona,
  ValueChanged<String?>? onOpenCharacterLibrary,
  Future<String?> Function(String personaId)? onImportPersonaAvatar,
  void Function(String personaId, Set<String> fileNames)?
  onDeletePersonaAssetFiles,
}) => TextStudioActions(
  onSelectStory: (_) {},
  onCreateStory: ({required mode, required title, required opening, engine}) {},
  onCreateFromScenario: (_, {engine}) {},
  onDeleteStory: (_) {},
  onRenameStory: (_) {},
  onToggleStoryMode: () {},
  onSelectModel: (_) {},
  onUpdateMemory: (_) {},
  onUpdateAuthorsNote: (_) {},
  onUpdateGenreTags: ({genre, tags}) {},
  onUpdateAdventureNotes: (_) {},
  onUpdateParams: (_) {},
  onUpdateReadingPrefs: (_) {},
  onSetComposerMode: (_) {},
  onCycleComposerMode: () {},
  onSubmitGenerate: (_) {},
  onStopGeneration: () {},
  onRetryLast: () {},
  onUndoLast: () {},
  onRewindToBlock: (_) {},
  onCycleBranch: (_, _) {},
  onEditBlock: (_, _) {},
  onAttachImageToBlock: (_) {},
  onToggleIllusCollapsed: (_) {},
  onRemoveIllus: (_) {},
  onSendBlockToImageStudio: (_) {},
  onAddLorebook:
      ({required name, required keys, required content, storyId, groupId}) {},
  onUpdateLorebook: (_) {},
  onToggleLorebook: (_) {},
  onDeleteLorebook: (_) {},
  onImportStory: () {},
  onExportStory: () {},
  onImportLorebook: () {},
  onExportLorebook: () {},
  onDismissError: () {},
  onUpdatePersona: onUpdatePersona,
  onBindStoryPersona: onBindStoryPersona,
  onToggleStoryMountedPersona: onToggleStoryMountedPersona,
  onImportPersonaAvatar: onImportPersonaAvatar,
  onDeletePersonaAssetFiles: onDeletePersonaAssetFiles,
  onOpenCharacterLibrary: onOpenCharacterLibrary,
);

void main() {
  const testModel = TextModelOption(
    modelId: 'test-model',
    displayName: 'Test Model',
    badge: 'TEST',
    subtitle: 'Widget test model',
    providerId: 'p_test',
    isOfficialNai: false,
  );

  final samplePng = _solidPng(110, 150, 210);
  ImageProvider? resolver(String storyId, String fileName) =>
      MemoryImage(samplePng);

  final now = DateTime.utc(2026, 12, 11);
  final mio = TextPersona(
    id: 'p_mio',
    name: '苍羽澪',
    summary: '在无数世界间漂泊的银发少女',
    description: '银白及腰长发，冰蓝眼眸',
    povHint: '第二人称「你」',
    avatarSource: TextPersonaAvatarSource.sprite,
    isDefault: true,
    stageEntity: const TextStageEntity(
      id: 'cangyumio',
      name: '苍羽澪',
      layered: true,
      defaultSlot: TextStageSlot.lb,
      poses: [
        TextStagePoseLayer(
          id: 'default',
          label: '常服',
          bodyFileName: 'body.png',
        ),
      ],
      variants: [
        TextStageSpriteVariant(
          id: 'calm',
          label: '平静',
          note: '默认神情',
          fileName: 'head.png',
        ),
      ],
    ),
    createdAt: now,
    updatedAt: now,
  );
  final radio = TextPersona(
    id: 'p_radio',
    name: '旧无线电',
    kind: TextPersonaKind.entity,
    summary: '老式双频通讯机',
    description: '信号失真时屏幕拉红',
    avatarSource: TextPersonaAvatarSource.sprite,
    stageEntity: const TextStageEntity(
      id: 'old_radio',
      name: '旧无线电',
      kind: TextStageEntityKind.prop,
      defaultSlot: TextStageSlot.lm,
      variants: [
        TextStageSpriteVariant(id: 'static', label: '待机', fileName: 'r.png'),
      ],
    ),
    createdAt: now,
    updatedAt: now,
  );
  final story = TextStory(
    id: 's1',
    mode: TextStoryMode.adventure,
    title: '十三楼电梯值班记录',
    engine: TextStoryEngine.thirdParty,
    personaId: mio.id,
    mountedPersonaIds: [radio.id],
    createdAt: now,
    updatedAt: now,
  );

  Widget wrapApp(Widget child) => MaterialApp(
    theme: ThemeData.dark(),
    locale: const Locale('zh'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  testWidgets(
    'Codex Character & Entity Library renders cards, filters, and split workbench',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      TextPersona? savedPersona;
      String? mountedToggledId;
      String? boundProtagId;

      await tester.pumpWidget(
        wrapApp(
          TextStudioCodexPage(
            data: TextStudioViewData(
              subPage: NavTextPage.lorebook,
              stories: [story],
              activeStory: story,
              lorebooks: const [],
              personas: [mio, radio],
              activePersona: mio,
              initialCodexPersonaId: '__list__',
              availableModels: const [testModel],
              activeModel: testModel,
              contextAssembly: null,
              readingPrefs: const TextReadingPrefs(),
              composerMode: TextComposerMode.doAction,
              scenarios: const [],
              visualImageResolver: resolver,
            ),
            actions: _noopActions(
              onUpdatePersona: (p) => savedPersona = p,
              onBindStoryPersona: (_, pid) =>
                  boundProtagId = pid ?? '__cleared__',
              onToggleStoryMountedPersona: (_, pid) => mountedToggledId = pid,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Renamed title & both cards visible
      expect(find.text('角色与实体库'), findsWidgets);
      expect(find.byKey(const Key('codex-persona-p_mio')), findsOneWidget);
      expect(find.byKey(const Key('codex-persona-p_radio')), findsOneWidget);
      expect(
        find.byKey(const Key('codex-persona-sprite-pill-p_mio')),
        findsOneWidget,
      );
      expect(find.text('头身分离 · 1 姿 × 1 表'), findsOneWidget);
      expect(find.textContaining('含 GM 标注'), findsNothing);
      expect(find.text('当前主角'), findsOneWidget);
      expect(find.byTooltip('当前主角 {{user}}'), findsOneWidget);
      expect(find.text('已挂载'), findsOneWidget);

      await tester.tap(find.text('当前主角'));
      await tester.pump();
      expect(boundProtagId, '__cleared__');

      // Filter to entities only
      await tester.tap(find.text('实体/道具 1'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('codex-persona-p_mio')), findsNothing);
      expect(find.byKey(const Key('codex-persona-p_radio')), findsOneWidget);

      // Toggle mount on entity
      await tester.tap(find.text('已挂载'));
      await tester.pump();
      expect(mountedToggledId, 'p_radio');

      // Reset filter to all & open split workbench for 苍羽澪
      await tester.tap(find.text('全部 2'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('codex-persona-edit-p_mio')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('character-workbench-p_mio')),
        findsOneWidget,
      );
      expect(find.text('演出立绘实时预览'), findsOneWidget);
      expect(find.text('身体姿态层（pose · 1:1 叠底）'), findsOneWidget);
      expect(find.text('默认 6+1 槽位 · 左下'), findsOneWidget);

      // Tapping currently selected slot (lb) deselects it to unconstrained auto; tapping rt selects rt
      await tester.ensureVisible(find.byKey(const Key('workbench-slot-lb')));
      await tester.tap(find.byKey(const Key('workbench-slot-lb')));
      await tester.pumpAndSettle();
      expect(find.text('默认 6+1 槽位 · 自动'), findsOneWidget);

      // Edit name and save -> cleared defaultSlot persists as null
      await tester.enterText(
        find.byKey(const Key('workbench-name-field')),
        '苍羽澪·改',
      );
      await tester.tap(find.byKey(const Key('character-workbench-save')));
      await tester.pumpAndSettle();

      expect(savedPersona, isNotNull);
      expect(savedPersona!.name, '苍羽澪·改');
      expect(savedPersona!.stageEntity?.defaultSlot, isNull);
      expect(find.byKey(const Key('character-workbench-p_mio')), findsNothing);
    },
  );

  testWidgets(
    'Visual Stage Params Panel displays mounted global library characters and jump action',
    (tester) async {
      String? jumpedId;
      await tester.pumpWidget(
        wrapApp(
          SizedBox(
            width: 320,
            child: SingleChildScrollView(
              child: TextStudioVisualPanel(
                story: story,
                personas: [mio, radio],
                liveSnapshot: TextStageVisualSnapshot.empty,
                imageResolver: resolver,
                actions: _noopActions(
                  onOpenCharacterLibrary: (id) => jumpedId = id,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('来自角色与实体库'), findsOneWidget);
      expect(find.text('苍羽澪'), findsOneWidget);
      expect(find.text('旧无线电'), findsOneWidget);
      expect(find.text('2 实体 · 0 背景'), findsOneWidget);

      await tester.tap(find.text('管理库'));
      await tester.pump();
      expect(jumpedId, isNull);
    },
  );

  testWidgets(
    'Workbench cleans up orphan uploaded avatar on cancel and renders cleanly on narrow viewport',
    (tester) async {
      tester.view.physicalSize = const Size(860, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      Set<String> cleanedFiles = const {};
      await tester.pumpWidget(
        wrapApp(
          TextStudioCodexPage(
            data: TextStudioViewData(
              subPage: NavTextPage.lorebook,
              stories: [story],
              activeStory: story,
              lorebooks: const [],
              personas: [mio, radio],
              activePersona: mio,
              initialCodexPersonaId: mio.id,
              availableModels: const [testModel],
              activeModel: testModel,
              contextAssembly: null,
              readingPrefs: const TextReadingPrefs(),
              composerMode: TextComposerMode.doAction,
              scenarios: const [],
              visualImageResolver: resolver,
            ),
            actions: _noopActions(
              onBindStoryPersona: (_, _) {},
              onToggleStoryMountedPersona: (_, _) {},
              onImportPersonaAvatar: (_) async => 'avatar_temp_orphan.png',
              onDeletePersonaAssetFiles: (_, files) => cleanedFiles = files,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Upload avatar -> cropper dialog pops up automatically (#6), confirm crop then hit Back WITHOUT saving -> orphan file must be cleaned up!
      await tester.tap(find.byKey(const Key('workbench-upload-avatar')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('persona-avatar-crop-dialog')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('persona-avatar-crop-apply')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('workbench-adjust-avatar-crop')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('character-workbench-back')));
      await tester.pumpAndSettle();

      expect(cleanedFiles, contains('avatar_temp_orphan.png'));
    },
  );
}
