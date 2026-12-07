import 'package:flutter/gestures.dart';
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
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_widgets.dart';

import '../../../helpers/studio_capture_fonts.dart';
import '../../../helpers/uiux_frontend_capture.dart';
import '../nav/nav_test_harness.dart';

void main() {
  setUpAll(loadStudioCaptureFonts);

  TextStudioActions noopActions({
    ValueChanged<String>? onSubmit,
    VoidCallback? onToggleMode,
    ValueChanged<TextComposerMode>? onSetComposer,
    ValueChanged<TextGenerationParams>? onUpdateParams,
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
    onUpdateParams: onUpdateParams ?? (_) {},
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

  testWidgets('model picker uses English reasoning labels in Chinese UI', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final stories = TextStudioStorageService.buildDefaultStarterStories();
    const model = TextModelOption(
      modelId: 'test-reasoner',
      displayName: 'Test reasoner',
      badge: 'Test',
      subtitle: 'https://example.test/v1',
      isOfficialNai: false,
      availableReasoningEfforts: [
        'off',
        'on',
        'minimal',
        'low',
        'medium',
        'high',
        'xhigh',
        'max',
      ],
    );
    String? selectedEffort;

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
              lorebooks: const [],
              availableModels: const [model],
              activeModel: model,
              contextAssembly: null,
              readingPrefs: const TextReadingPrefs(),
              composerMode: TextComposerMode.doAction,
              scenarios: const [],
            ),
            actions: noopActions(
              onUpdateParams: (params) =>
                  selectedEffort = params.reasoningEffort,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final capsule = find.byKey(const Key('text-studio-model-capsule'));
    expect(
      find.descendant(of: capsule, matching: find.text('Auto')),
      findsOneWidget,
    );
    await tester.tap(capsule);
    await tester.pumpAndSettle();

    final submenu = find.byKey(const Key('text-studio-reasoning-submenu'));
    for (final label in const [
      '思考强度',
      'Auto',
      'Off',
      'On',
      'Minimal',
      'Low',
      'Medium',
      'High',
      'XHigh',
      'Max',
    ]) {
      expect(
        find.descendant(of: submenu, matching: find.text(label)),
        findsOneWidget,
      );
    }
    await tester.tap(find.descendant(of: submenu, matching: find.text('Max')));
    await tester.pumpAndSettle();
    expect(selectedEffort, 'max');
  });

  testWidgets('official NAI models show Auto/Off/On thinking submenu and hide repetition penalty', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final stories = TextStudioStorageService.buildDefaultStarterStories();
    const xialong = TextModelOption(
      modelId: TextModels.xialongV1,
      displayName: 'Xialong v1',
      badge: 'Opus',
      subtitle: '355B MoE',
      isOfficialNai: true,
      availableReasoningEfforts: ['off', 'on'],
      maxOutputTokensLimit: 6144,
    );
    String? selectedEffort;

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
              lorebooks: const [],
              availableModels: const [xialong],
              activeModel: xialong,
              contextAssembly: null,
              readingPrefs: const TextReadingPrefs(),
              composerMode: TextComposerMode.doAction,
              scenarios: const [],
            ),
            actions: noopActions(
              onUpdateParams: (params) =>
                  selectedEffort = params.reasoningEffort,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final capsule = find.byKey(const Key('text-studio-model-capsule'));
    expect(
      find.descendant(of: capsule, matching: find.text('Auto')),
      findsOneWidget,
    );
    await tester.tap(capsule);
    await tester.pumpAndSettle();

    final submenu = find.byKey(const Key('text-studio-reasoning-submenu'));
    for (final label in const ['思考强度', 'Auto', 'Off', 'On']) {
      expect(
        find.descendant(of: submenu, matching: find.text(label)),
        findsOneWidget,
      );
    }
    await tester.tap(find.descendant(of: submenu, matching: find.text('On')));
    await tester.pumpAndSettle();
    expect(selectedEffort, 'on');

    // 切到参数页签：无重复惩罚、有默认预设、官方模型有 Max Tokens、高级选项仅留 System 与停止序列
    await tester.tap(find.text('参数'));
    await tester.pumpAndSettle();
    expect(find.text('默认'), findsWidgets);
    expect(find.text('重复惩罚'), findsNothing);
    expect(find.text('单次输出上限'), findsOneWidget);

    await tester.tap(find.byKey(const Key('text-studio-advanced-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('System 提示（可选）'), findsOneWidget);
    expect(find.text('停止序列（逗号分隔）'), findsOneWidget);
    expect(find.text('尾段防助手腔指令'), findsNothing);
    expect(find.text('内置叙事提示词'), findsNothing);
    expect(find.text('内置提示词前置指令'), findsNothing);
  });

  testWidgets('third-party model hides Max Tokens slider in params inspector', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final stories = TextStudioStorageService.buildDefaultStarterStories();
    const externalModel = TextModelOption(
      modelId: 'claude-opus-4-7',
      displayName: 'Claude Opus 4.7',
      badge: 'Anthropic',
      subtitle: 'https://api.anthropic.com',
      isOfficialNai: false,
      protocol: 'anthropicMessages',
      configuredMaxOutputTokens: 64000,
    );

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
              lorebooks: const [],
              availableModels: const [externalModel],
              activeModel: externalModel,
              contextAssembly: null,
              readingPrefs: const TextReadingPrefs(),
              composerMode: TextComposerMode.doAction,
              scenarios: const [],
            ),
            actions: noopActions(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('参数'));
    await tester.pumpAndSettle();
    expect(find.text('单次输出上限'), findsNothing);
    expect(find.text('重复惩罚'), findsNothing);
  });

  testWidgets('quick suggestions scroll independently and reset on refresh', (
    tester,
  ) async {
    List<TextAdventureSuggestion> choices(String prefix, int count) => [
      for (var i = 1; i <= count; i++)
        TextAdventureSuggestion(
          mode: i.isEven
              ? TextComposerMode.sayAction
              : TextComposerMode.doAction,
          label: '$prefix $i',
          text: '$prefix的完整候选 $i',
        ),
    ];

    var story = TextStudioStorageService.buildDefaultStarterStories().first
        .copyWith(suggestions: choices('谨慎探索', 10));
    TextComposerMode? selectedMode;
    const model = TextModelOption(
      modelId: TextModels.xialongV1,
      displayName: 'Xialong v1',
      badge: 'Opus',
      subtitle: '',
    );
    const boundaryKey = Key('suggestions-capture');

    Future<void> showDock() async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: boundaryKey,
                child: SizedBox(
                  width: 520,
                  child: TextStudioComposerDock(
                    data: TextStudioViewData(
                      subPage: NavTextPage.stories,
                      stories: [story],
                      activeStory: story,
                      lorebooks: const [],
                      availableModels: const [model],
                      activeModel: model,
                      contextAssembly: null,
                      readingPrefs: const TextReadingPrefs(),
                      composerMode: TextComposerMode.doAction,
                      scenarios: const [],
                    ),
                    actions: noopActions(
                      onSetComposer: (mode) => selectedMode = mode,
                      onRefreshSuggestions: () => story = story.copyWith(
                        suggestions: choices('寻找线索', 10),
                      ),
                    ),
                    onOpenContextModal: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final strip = find.byKey(const Key('text-studio-suggestions-scroll'));
    final refresh = find.byKey(const Key('text-studio-refresh-suggestions'));
    final header = find.text('快捷建议');
    ScrollPosition position() => tester
        .state<ScrollableState>(
          find.descendant(of: strip, matching: find.byType(Scrollable)),
        )
        .position;

    Future<void> wheelAt(Finder target, Offset delta) async {
      await tester.sendEventToBinding(
        PointerScrollEvent(
          kind: PointerDeviceKind.mouse,
          position: tester.getCenter(target),
          scrollDelta: delta,
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> capture(String name) async {
      final boundary = find.byKey(boundaryKey);
      final bounds = tester.getRect(boundary);
      final top = tester.getTopLeft(strip).dy - bounds.top;
      await captureUiuxRegion(
        tester,
        boundary,
        'text-studio-suggestions-$name',
        Rect.fromLTWH(0, top - 6, bounds.width, 70),
      );
    }

    await showDock();
    expect(position().maxScrollExtent, greaterThan(150));
    expect(position().pixels, 0);
    final headerRect = tester.getRect(header);
    final refreshRect = tester.getRect(refresh);
    await capture('start');

    await wheelAt(refresh, const Offset(0, 120));
    expect(position().pixels, 0);
    await wheelAt(strip, const Offset(0, 120));
    expect(position().pixels, 120);
    expect(tester.getRect(header), headerRect);
    expect(tester.getRect(refresh), refreshRect);
    await capture('middle');

    await wheelAt(strip, const Offset(1000, 0));
    expect(position().pixels, position().maxScrollExtent);
    final lastChoice = find.text('谨慎探索 10').hitTestable();
    expect(lastChoice, findsOneWidget);
    await capture('end');
    await tester.tap(lastChoice);
    await tester.pump();
    expect(selectedMode, TextComposerMode.sayAction);
    final input = tester.widget<TextField>(
      find.byKey(const Key('text-studio-composer-input')),
    );
    expect(input.controller?.text, '谨慎探索的完整候选 10');

    await tester.tap(refresh);
    await showDock();
    expect(position().pixels, 0);
    expect(find.text('寻找线索 1').hitTestable(), findsOneWidget);
    expect(position().maxScrollExtent, greaterThan(0));

    story = story.copyWith(suggestions: choices('返回原路', 2));
    await showDock();
    expect(position().maxScrollExtent, 0);
    await wheelAt(strip, const Offset(0, 120));
    expect(position().pixels, 0);
    await capture('fits');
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
