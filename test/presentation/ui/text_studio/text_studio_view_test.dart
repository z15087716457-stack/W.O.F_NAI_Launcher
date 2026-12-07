import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/app_theme.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_contract.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_fixture.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_view.dart';

import '../../../helpers/studio_capture_fonts.dart';
import '../nav/nav_test_harness.dart';

void main() {
  setUpAll(loadStudioCaptureFonts);

  TextStudioActions noopActions({
    ValueChanged<String>? onSubmit,
    VoidCallback? onToggleMode,
    ValueChanged<TextComposerMode>? onSetComposer,
    VoidCallback? onRefreshSuggestions,
  }) => TextStudioActions(
    onSelectStory: (_) {},
    onCreateStory: ({required mode, required title, required opening}) {},
    onCreateFromScenario: (_) {},
    onDeleteStory: (_) {},
    onRenameStory: (_) {},
    onToggleStoryMode: onToggleMode ?? () {},
    onSelectModel: (_) {},
    onUpdateMemory: (_) {},
    onUpdateAuthorsNote: (_) {},
    onUpdateGenreTags: ({genre, tags}) {},
    onUpdateAdventureNotes: (_) {},
    onUpdateParams: (_) {},
    onUpdateReadingPrefs: (_) {},
    onSetComposerMode: onSetComposer ?? (_) {},
    onCycleComposerMode: () {},
    onSubmitGenerate: onSubmit ?? (_) {},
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
    onAddLorebook: ({required name, required keys, required content}) {},
    onUpdateLorebook: (_) {},
    onToggleLorebook: (_) {},
    onDeleteLorebook: (_) {},
    onImportStory: () {},
    onExportStory: () {},
    onImportLorebook: () {},
    onExportLorebook: () {},
    onDismissError: () {},
    onRefreshSuggestions: onRefreshSuggestions,
  );

  testWidgets('TextStudioView renders Adventure workbench and submits Do turn', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final stories = TextStudioStorageService.buildDefaultStarterStories();
    final lore = TextStudioStorageService.buildDefaultStarterLorebooks();
    const model = TextModelOption(
      modelId: TextModels.xialongV1,
      displayName: 'Xialong v1',
      badge: 'Opus',
      subtitle: '355B MoE',
    );
    final assembly = TextContextAssembly.assemble(
      story: stories.first,
      availableLorebooks: lore,
    );

    String? submitted;
    var modeToggled = false;
    var suggestionsRefreshed = false;
    TextComposerMode? setComposerMode;

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
        home: Scaffold(
          body: TextStudioView(
            data: TextStudioViewData(
              subPage: NavTextPage.stories,
              stories: stories,
              activeStory: stories.first,
              lorebooks: lore,
              availableModels: const [model],
              activeModel: model,
              contextAssembly: assembly,
              readingPrefs: const TextReadingPrefs(),
              composerMode: TextComposerMode.doAction,
              scenarios: TextStudioStorageService.builtInScenarios,
            ),
            actions: noopActions(
              onSubmit: (v) => submitted = v,
              onToggleMode: () => modeToggled = true,
              onSetComposer: (m) => setComposerMode = m,
              onRefreshSuggestions: () => suggestionsRefreshed = true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('text-studio-workbench')), findsOneWidget);
    expect(find.byKey(const Key('text-studio-story-sidebar')), findsOneWidget);
    expect(find.byKey(const Key('text-studio-inspector')), findsOneWidget);
    expect(find.byKey(const Key('text-studio-model-capsule')), findsOneWidget);

    // 顶栏右侧工具组必须严格贴紧中栏右边缘（距右侧栏分割线 12px）
    final inspectorLeft = tester
        .getTopLeft(find.byKey(const Key('text-studio-inspector')))
        .dx;
    final rightDockRect = tester.getRect(
      find.ancestor(
        of: find.byIcon(Icons.dock_outlined),
        matching: find.byType(MouseRegion),
      ).first,
    );
    expect(inspectorLeft - rightDockRect.right, closeTo(12.0, 1.0));

    // 开局短标签建议可渲染；点击后将完整台词填入输入框并切换对应模式，不直接提交
    expect(find.text('提灯探查井底'), findsOneWidget);
    expect(find.text('警觉喝问'), findsOneWidget);
    await tester.tap(find.text('警觉喝问'));
    await tester.pump();
    expect(setComposerMode, TextComposerMode.sayAction);
    expect(submitted, isNull);
    final composerField = tester.widget<TextField>(
      find.byKey(const Key('text-studio-composer-input')),
    );
    expect(
      composerField.controller?.text,
      '下面是什么人？立刻把灯亮出来，报上你的名字！',
    );
    await tester.tap(find.byKey(const Key('text-studio-refresh-suggestions')));
    await tester.pump();
    expect(suggestionsRefreshed, isTrue);

    await tester.enterText(
      find.byKey(const Key('text-studio-composer-input')),
      '举起煤油灯照向井底',
    );
    await tester.tap(find.byKey(const Key('text-studio-generate-btn')));
    await tester.pump();
    expect(submitted, '举起煤油灯照向井底');

    await tester.tap(find.byKey(const Key('text-studio-mode-pill')));
    await tester.pump();
    expect(modeToggled, isTrue);
  });

  testWidgets('NavShell dual-workspace switcher toggles Image and Text modes', (
    tester,
  ) async {
    NavWorkspaceMode? switchedMode;
    NavTextPage? openedTextPage;

    final base = NavFixture.view();
    final data = NavViewData(
      current: base.current,
      workspace: const NavWorkspaceData(
        mode: NavWorkspaceMode.image,
        textPage: NavTextPage.stories,
      ),
      shortcuts: base.shortcuts,
      account: base.account,
    );

    final rec = RecordingNavActions();
    final actions = NavActions(
      onOpenPage: rec.actions.onOpenPage,
      onPinnedChanged: rec.actions.onPinnedChanged,
      onHiddenChanged: rec.actions.onHiddenChanged,
      onCtrlNumbersChanged: rec.actions.onCtrlNumbersChanged,
      onCtrlHintSeen: rec.actions.onCtrlHintSeen,
      onSwitchAccount: rec.actions.onSwitchAccount,
      onAddAccount: rec.actions.onAddAccount,
      onManageAccounts: rec.actions.onManageAccounts,
      onLogout: rec.actions.onLogout,
      onCancelTask: rec.actions.onCancelTask,
      onUndoTask: rec.actions.onUndoTask,
      onOpenUpdate: rec.actions.onOpenUpdate,
      onSwitchWorkspace: (m) => switchedMode = m,
      onOpenTextPage: (p) => openedTextPage = p,
    );

    await pumpNav(tester, data: data, actions: actions);
    expect(find.byKey(const Key('main-nav-workspace-switch')), findsOneWidget);
    await tester.tap(find.byKey(const Key('main-nav-workspace-switch')));
    await tester.pump();
    expect(switchedMode, NavWorkspaceMode.text);

    // Re-pump in Text mode and verify Text subpages appear
    final textData = NavViewData(
      current: base.current,
      workspace: const NavWorkspaceData(
        mode: NavWorkspaceMode.text,
        textPage: NavTextPage.stories,
      ),
      shortcuts: base.shortcuts,
      account: base.account,
    );
    await pumpNav(tester, data: textData, actions: actions);
    expect(find.byKey(const Key('main-nav-text-stories')), findsOneWidget);
    expect(find.byKey(const Key('main-nav-text-lorebook')), findsOneWidget);
    expect(find.byKey(const Key('main-nav-text-presets')), findsOneWidget);
    expect(find.byKey(const Key('main-nav-localGallery')), findsNothing);

    await tester.tap(find.byKey(const Key('main-nav-text-lorebook')));
    await tester.pump();
    expect(openedTextPage, NavTextPage.lorebook);
  });
}
