import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/online_gallery_preferences_provider.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_controls.dart';
import 'package:nai_launcher/presentation/ui/online/codex_contract.dart';
import 'package:nai_launcher/presentation/ui/online/codex_viewer.dart';
import 'package:nai_launcher/presentation/ui/online/online_contract.dart';
import 'package:nai_launcher/presentation/ui/online/online_page.dart';
import 'package:nai_launcher/presentation/widgets/navigation/window_chrome_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/studio_capture_fonts.dart';

void main() {
  setUpAll(loadStudioCaptureFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  CodexViewData sampleCodex({
    bool relayOpen = false,
    bool picking = false,
    List<String>? pickedKeys,
    CodexUiView viewStyle = CodexUiView.wall,
  }) {
    const card1 = CodexUiCard(
      key: 'artist_nai5_personal::a1',
      codexId: 'artist_nai5_personal',
      entryId: 'a1',
      title: 'Ciloranko',
      prompt: 'artist:ciloranko, 1.2::luminous::, painterly',
      bookTitle: 'V5 画师词典',
      pathLabel: '单画师词典 / 苍穹词典',
      hasOriginal: true,
      isNew: true,
      favorited: true,
      pickOrder: 1,
      styleTag: '厚涂光影',
      postCount: 2480,
    );
    const card2 = CodexUiCard(
      key: 'artist_nai5_personal::a2',
      codexId: 'artist_nai5_personal',
      entryId: 'a2',
      title: 'Rella',
      prompt: 'artist:rella, watercolor',
      bookTitle: 'V5 画师词典',
      pathLabel: '单画师词典 / 橘子词典',
      characterCount: 2,
      styleTag: '水彩清透',
      postCount: 1850,
    );
    return CodexViewData(
      releaseShort: 'r2-27dcbe1',
      codexes: const [
        CodexUiBook(
          id: 'artist_nai5_personal',
          volume: CodexUiVolume.codex,
          title: 'V5 单画师词典',
          author: 'QuickTagCloud',
          entryCount: 14685,
          hasOriginal: true,
          loaded: true,
          updateFilters: [
            CodexUiUpdateFilter(id: '2026-11', label: '2026-11 更新', latest: true),
          ],
        ),
        CodexUiBook(
          id: 'nsfw_book',
          volume: CodexUiVolume.pack,
          title: 'NSFW 图包',
          entryCount: 320,
          nsfw: true,
        ),
      ],
      activeBookId: 'artist_nai5_personal',
      sections: const ['单画师词典', '画风串'],
      supportsV5Division: true,
      division: CodexUiDivision.style,
      tree: const [
        CodexUiTreeNode(
          key: 'parent:0',
          label: '厚涂插画',
          count: 1420,
          children: [
            CodexUiTreeNode(key: 'group:0', label: '厚涂光影', count: 380),
          ],
        ),
      ],
      expandedNodes: const {'parent:0'},
      viewStyle: viewStyle,
      totalFiltered: 2,
      items: const [card1, card2],
      selectedKey: card1.key,
      detail: const CodexUiDetail(
        card: card1,
        media: [CodexUiMedia(width: 832, height: 1216, hasOriginal: true)],
        specimens: [
          CodexUiSpecimen(
            entryKey: 'artist_nai5_personal::a1',
            codexId: 'artist_nai5_personal',
            entryId: 'a1',
            label: '苍穹词典',
            active: true,
            hasOriginal: true,
          ),
          CodexUiSpecimen(
            entryKey: 'artist_nai5_personal::a1_b',
            codexId: 'artist_nai5_personal',
            entryId: 'a1_b',
            label: '橘子词典',
          ),
        ],
        tokens: [
          CodexUiToken(
            index: 0,
            raw: 'artist:ciloranko',
            display: 'artist:ciloranko',
            tone: CodexUiTokenTone.artist,
            selected: true,
          ),
          CodexUiToken(
            index: 1,
            raw: '1.2::luminous::',
            display: '1.2::luminous::',
            tone: CodexUiTokenTone.up,
          ),
        ],
        promptRaw: 'artist:ciloranko, 1.2::luminous::',
        promptDisplay: 'artist:ciloranko, 1.2::luminous::',
        negative: 'lowres, bad hands',
        note: '细腻厚涂，高光柔和',
        path: ['单画师词典', '苍穹词典'],
        styleParentName: '高光二次元',
        styleParentPathKey: 'parent:0',
        styleGroupName: '厚涂光影',
        styleGroupPathKey: 'group:0',
        styleGroupDesc: '细线勾勒并带明显逆光亮边的半厚涂画风。',
        styleTags: ['辨识度高'],
        isRepresentative: true,
        postCount: 2480,
        medianWeight: 0.8,
        weightStringCount: 11,
        artistRank: CodexUiArtistRank(
          rank: 1,
          seenAs: 'ciloranko',
          sampleEntryKey: 'artist_nai5_personal::a1_b',
          sampleSourceLabel: 'AgIzT',
          isCurrentSample: false,
        ),
        usedInStrings: [
          CodexUiStringRef(
            codexId: 'style_book',
            entryId: 's1',
            bookTitle: '唯美画风串',
            title: '渐变 001',
            weight: 0.85,
            memberCount: 4,
          ),
          CodexUiStringRef(
            codexId: 'style_book',
            entryId: 's2',
            bookTitle: '唯美画风串',
            title: '渐变 002',
            weight: 1.0,
            memberCount: 5,
          ),
          CodexUiStringRef(
            codexId: 'style_book',
            entryId: 's3',
            bookTitle: '唯美画风串',
            title: '渐变 003',
            weight: 0.7,
            memberCount: 6,
          ),
          CodexUiStringRef(
            codexId: 'style_book',
            entryId: 's4',
            bookTitle: '唯美画风串',
            title: '渐变 004',
            weight: 1.1,
            memberCount: 3,
          ),
          CodexUiStringRef(
            codexId: 'style_book',
            entryId: 's5',
            bookTitle: '唯美画风串',
            title: '渐变 005',
            weight: 0.8,
            memberCount: 7,
          ),
        ],
        nearArtists: [
          CodexUiNearArtist(entryId: 'a2', title: 'Rella', tags: 'artist:rella', groupName: '水彩清透', post: 1850),
          CodexUiNearArtist(entryId: 'a3', title: 'Ask', tags: 'artist:ask', groupName: '厚涂光影', post: 1720),
          CodexUiNearArtist(entryId: 'a4', title: 'Mika', tags: 'artist:mika', groupName: '厚涂光影', post: 1650),
          CodexUiNearArtist(entryId: 'a5', title: 'Liduke', tags: 'artist:liduke', groupName: '厚涂光影', post: 1500),
          CodexUiNearArtist(entryId: 'a6', title: 'Nardack', tags: 'artist:nardack', groupName: '厚涂光影', post: 1410),
          CodexUiNearArtist(entryId: 'a7', title: 'Hiten', tags: 'artist:hiten', groupName: '厚涂光影', post: 1320),
          CodexUiNearArtist(entryId: 'a8', title: 'Tiv', tags: 'artist:tiv', groupName: '水彩清透', post: 1210),
        ],
        parsedParams: OnlineParams(
          model: 'NAI Diffusion V5 (Full)',
          sampler: 'Euler Ancestral',
          steps: 28,
          cfg: 5.5,
          seed: 42,
        ),
        sourceUrl: 'https://novelai.quicktagcloud.com/?c=artist_nai5_personal&id=a1',
      ),
      picking: picking,
      pickedKeys: pickedKeys ?? (picking ? [card1.key] : const []),
      relay: CodexUiRelay(
        open: relayOpen,
        pool: const [
          CodexUiRelayPoolItem(
            id: 'p1',
            title: 'Ciloranko',
            prompt: 'artist:ciloranko',
          ),
        ],
        plans: const [
          CodexUiRelayPlan(
            id: 'plan_1',
            name: 'Plan 1',
            positive: [
              CodexUiRelayBlock(
                id: 'b1',
                label: 'Ciloranko',
                tag: 'artist:ciloranko',
                weight: 1.15,
              ),
            ],
          ),
        ],
        activePlanId: 'plan_1',
        compiledPositive: '1.15::artist:ciloranko::',
      ),
      totalFavorites: 1,
    );
  }

  OnlineViewData sampleView(CodexViewData codex) => OnlineViewData(
    source: OnlineSource.codexAtlas,
    sources: const [
      OnlineSourceStatus(
        source: OnlineSource.codexAtlas,
        favorites: true,
        favoritesWritable: true,
        favoritesLocal: true,
        promptQuery: true,
        multiMedia: true,
      ),
      OnlineSourceStatus(
        source: OnlineSource.aiTag,
        ranking: true,
        favorites: true,
        favoritesWritable: true,
        favoritesLocal: true,
        promptQuery: true,
        multiMedia: true,
      ),
    ],
    send: const OnlineSendContext(promptLength: 42, characterCount: 1),
    codex: codex,
  );

  Widget gallery(
    CodexViewData codex,
    CodexActions actions, {
    bool dark = false,
  }) => MaterialApp(
    theme: dark ? GeistTheme.dark : GeistTheme.light,
    locale: const Locale('zh'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: Scaffold(
      body: WindowChromeScope(
        child: OnlineGalleryPage(
          data: sampleView(codex),
          actions: OnlineActions.none.copyWithCodex(actions),
        ),
      ),
    ),
  );

  void useDesktopSize(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  for (final view in CodexUiView.values) {
    testWidgets('Codex ${view.name} handles Ctrl and Shift before key-up', (
      tester,
    ) async {
      useDesktopSize(tester);
      final toggled = <String>[];
      final ranges = <List<String>>[];
      final codex = sampleCodex(viewStyle: view);
      final prefix = view == CodexUiView.wall ? 'codex-card' : 'codex-list-item';
      final first = find.byKey(Key('$prefix-a1'));
      await tester.pumpWidget(
        gallery(
          codex,
          CodexActions.none.withSend(
            (_) {},
            togglePick: toggled.add,
            addPicked: (keys) => ranges.add(keys.toList()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(find.byKey(Key('$prefix-a2')));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(toggled, [codex.items.last.key]);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tap(first);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(ranges.single, codex.items.map((item) => item.key));

      final viewer = find.byType(CodexViewerHost);
      await tester.tap(first);
      await tester.pump();
      expect(tester.widget<CodexViewerHost>(viewer).open, isFalse);
      await tester.tap(first);
      await tester.pump();
      expect(tester.widget<CodexViewerHost>(viewer).open, isTrue);
    });
  }

  for (final dark in [false, true]) {
    testWidgets(
      'renders Codex Atlas shell, relay dock, book modal and 4-mode send popover (${dark ? 'dark' : 'light'})',
      (tester) async {
        useDesktopSize(tester);

        OnlineSendMode? sentMode;
        await tester.pumpWidget(
          gallery(
            sampleCodex(relayOpen: true, picking: true),
            CodexActions.none.withSend((mode) => sentMode = mode),
            dark: dark,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('codex-atlas-shell')), findsOneWidget);
        expect(find.byKey(const Key('codex-sidebar')), findsOneWidget);
        expect(find.byKey(const Key('codex-inspector')), findsOneWidget);
        expect(find.byKey(const Key('codex-relay-dock')), findsOneWidget);
        expect(find.byKey(const Key('codex-pick-bar')), findsOneWidget);
        expect(find.byKey(const Key('codex-division-seg')), findsOneWidget);
        expect(find.byKey(const Key('codex-parsed-params')), findsOneWidget);
        expect(find.byKey(const Key('codex-gate-nsfw')), findsOneWidget);
        expect(find.byKey(const Key('codex-gate-r18g')), findsOneWidget);
        expect(find.byKey(const Key('codex-about-btn')), findsOneWidget);
        expect(find.byKey(const Key('codex-style-summary')), findsOneWidget);
        expect(find.byKey(const Key('codex-artist-stats')), findsOneWidget);
        expect(find.byKey(const Key('codex-artist-rank')), findsOneWidget);
        expect(find.byKey(const Key('codex-rank-sample-btn')), findsOneWidget);
        expect(find.byKey(const Key('codex-strings-toggle')), findsOneWidget);
        expect(find.byKey(const Key('codex-near-toggle')), findsOneWidget);
        expect(find.text('2,480'), findsOneWidget);
        expect(find.text('0.8'), findsOneWidget);
        expect(find.text('代表画师'), findsOneWidget);
        expect(find.textContaining('完成多选'), findsOneWidget);

        // 打开书目选择弹窗
        await tester.tap(find.byKey(const Key('codex-book-card')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('codex-book-modal')), findsOneWidget);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        // 打开 4 模式发送浮层并确认默认追加发送
        await tester.tap(find.byKey(const Key('codex-insp-send-more')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('codex-send-popover')), findsOneWidget);
        expect(find.byKey(const Key('codex-send-append')), findsOneWidget);
        await tester.tap(find.byKey(const Key('codex-send-go')));
        await tester.pumpAndSettle();
        expect(sentMode, OnlineSendMode.append);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'relay button has a readable enabled state (${dark ? 'dark' : 'light'})',
      (tester) async {
        useDesktopSize(tester);
        var relayClicks = 0;
        final actions = CodexActions.none.withSend(
          (_) {},
          addPickedToRelay: () => relayClicks++,
        );
        final label = find.descendant(
          of: find.byKey(const Key('codex-pick-bar')),
          matching: find.text('送入中转站'),
        );
        final button = find.ancestor(
          of: label,
          matching: find.byType(UiPressable),
        );
        await tester.pumpWidget(
          gallery(sampleCodex(picking: true), actions, dark: dark),
        );
        await tester.pumpAndSettle();

        Color fillColor() => (tester.widget<Container>(
          find.descendant(of: button, matching: find.byType(Container)),
        ).decoration! as BoxDecoration).color!;

        double contrast(Color fill) {
          final luminances = [
            tester.widget<Text>(label).style!.color!.computeLuminance(),
            fill.computeLuminance(),
          ]..sort();
          return (luminances.last + .05) / (luminances.first + .05);
        }

        final idle = fillColor();
        expect(contrast(idle), greaterThanOrEqualTo(4.5));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: tester.getCenter(label));
        await tester.pump();
        final hovered = fillColor();
        expect(hovered, isNot(idle));
        expect(contrast(hovered), greaterThanOrEqualTo(4.5));
        await mouse.removePointer();
        await tester.tap(label);
        expect(relayClicks, 1);

        await tester.pumpWidget(
          gallery(
            sampleCodex(picking: true, pickedKeys: const []),
            actions,
            dark: dark,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.widget<UiPressable>(button).onTap, isNull);
      },
    );
  }

  test('OnlineGalleryPreferences persists lastSource and MRU sourceOrder', () async {
    final first = OnlineGalleryPreferencesNotifier(
      const OnlineGalleryPreferencesStore(),
    );
    await first.ready;
    await first.setLastSource(OnlineSource.codexAtlas);
    await first.flush();
    first.dispose();

    final restored = await const OnlineGalleryPreferencesStore().load();
    expect(restored.lastSource, OnlineSource.codexAtlas);
    expect(restored.sourceOrder.first, OnlineSource.codexAtlas);
    expect(restored.sourceOrder.length, OnlineSource.values.length);
  });
}

extension on OnlineActions {
  OnlineActions copyWithCodex(CodexActions codex) => OnlineActions(
    onSourceChanged: onSourceChanged,
    onModeChanged: onModeChanged,
    onSearch: onSearch,
    onSuggest: onSuggest,
    onRecent: onRecent,
    onClearRecent: onClearRecent,
    onNaiOnlyChanged: onNaiOnlyChanged,
    onModelChanged: onModelChanged,
    onTimeRangeChanged: onTimeRangeChanged,
    onRatingsChanged: onRatingsChanged,
    onDateRangeChanged: onDateRangeChanged,
    onRankPeriodChanged: onRankPeriodChanged,
    onRankScaleChanged: onRankScaleChanged,
    onRankDateChanged: onRankDateChanged,
    onCollectionSelected: onCollectionSelected,
    onAuthorSelected: onAuthorSelected,
    onCreateCollection: onCreateCollection,
    onRenameCollection: onRenameCollection,
    onDeleteCollection: onDeleteCollection,
    onMoveToCollection: onMoveToCollection,
    onUnfavoriteAuthor: onUnfavoriteAuthor,
    onReturn: onReturn,
    onBlacklistAdd: onBlacklistAdd,
    onBlacklistRemove: onBlacklistRemove,
    onDanbooruSyncChanged: onDanbooruSyncChanged,
    onCardSizeChanged: onCardSizeChanged,
    onSidebarChanged: onSidebarChanged,
    onInspectorChanged: onInspectorChanged,
    onSelect: onSelect,
    onLoadMore: onLoadMore,
    onRetryPage: onRetryPage,
    onRetry: onRetry,
    onJumpToPage: onJumpToPage,
    onRefresh: onRefresh,
    onScrollOffset: onScrollOffset,
    onToggleFavorite: onToggleFavorite,
    onFavoriteMany: onFavoriteMany,
    onCopyPrompt: onCopyPrompt,
    onDownload: onDownload,
    onSend: onSend,
    onOpenInBrowser: onOpenInBrowser,
    onTagTap: onTagTap,
    onToggleAuthorFavorite: onToggleAuthorFavorite,
    onOnlyAuthor: onOnlyAuthor,
    onLogin: onLogin,
    onApiKeyHelp: onApiKeyHelp,
    codexActions: codex,
  );
}

extension on CodexActions {
  CodexActions withSend(
    ValueChanged<OnlineSendMode> onSend, {
    ValueChanged<String>? togglePick,
    ValueChanged<Iterable<String>>? addPicked,
    VoidCallback? addPickedToRelay,
  }) => CodexActions(
    onRefresh: onRefresh,
    onSelectBook: onSelectBook,
    onModeChanged: onModeChanged,
    onSectionChanged: onSectionChanged,
    onDivisionChanged: onDivisionChanged,
    onPathSelected: onPathSelected,
    onToggleNode: onToggleNode,
    onQueryChanged: onQueryChanged,
    onQuerySubmitted: onQuerySubmitted,
    onSearchScopeChanged: onSearchScopeChanged,
    onUpdateBatchChanged: onUpdateBatchChanged,
    onOnlyOriginalChanged: onOnlyOriginalChanged,
    onOnlyCharsChanged: onOnlyCharsChanged,
    onClearFilters: onClearFilters,
    onViewStyleChanged: onViewStyleChanged,
    onAllowNsfwChanged: onAllowNsfwChanged,
    onAllowR18gChanged: onAllowR18gChanged,
    onLoadMore: onLoadMore,
    onRandomExplore: onRandomExplore,
    onSelectEntry: onSelectEntry,
    onClearSelection: onClearSelection,
    onSelectMedia: onSelectMedia,
    onShowOriginalChanged: onShowOriginalChanged,
    onParseOriginal: onParseOriginal,
    onPromptFormatChanged: onPromptFormatChanged,
    onShowTagZhChanged: onShowTagZhChanged,
    onToggleToken: onToggleToken,
    onClearTokens: onClearTokens,
    onJumpToEntry: onJumpToEntry,
    onSetPicking: onSetPicking,
    onTogglePick: togglePick ?? onTogglePick,
    onAddPicked: addPicked ?? onAddPicked,
    onSetPickOnly: onSetPickOnly,
    onClearPicked: onClearPicked,
    onAddPickedToRelay: addPickedToRelay ?? onAddPickedToRelay,
    onFavoritePicked: onFavoritePicked,
    onCopyPicked: onCopyPicked,
    onToggleFavorite: onToggleFavorite,
    onSelectCollection: onSelectCollection,
    onCreateCollection: onCreateCollection,
    onRenameCollection: onRenameCollection,
    onDeleteCollection: onDeleteCollection,
    onExportFavorites: onExportFavorites,
    onImportFavorites: onImportFavorites,
    onClearRecent: onClearRecent,
    onToggleRelay: onToggleRelay,
    onAddToRelay: onAddToRelay,
    onAddTokensToRelay: onAddTokensToRelay,
    onRemoveFromRelayPool: onRemoveFromRelayPool,
    onClearRelayPool: onClearRelayPool,
    onAddPoolItemToPlan: onAddPoolItemToPlan,
    onStepRelayWeight: onStepRelayWeight,
    onMoveRelayBlock: onMoveRelayBlock,
    onRemoveRelayBlock: onRemoveRelayBlock,
    onDeduplicateRelay: onDeduplicateRelay,
    onClearRelayChannel: onClearRelayChannel,
    onCreateRelayPlan: onCreateRelayPlan,
    onRenameRelayPlan: onRenameRelayPlan,
    onDeleteRelayPlan: onDeleteRelayPlan,
    onSelectRelayPlan: onSelectRelayPlan,
    onRelayChannelChanged: onRelayChannelChanged,
    onRelayFormatChanged: onRelayFormatChanged,
    onCopyText: onCopyText,
    onSendEntry: (_, mode, {remember = false, promptOverride}) => onSend(mode),
    onSendRelay: onSendRelay,
    onSaveRelayAsBlock: onSaveRelayAsBlock,
    onDownloadEntry: onDownloadEntry,
    onOpenUrl: onOpenUrl,
  );
}
