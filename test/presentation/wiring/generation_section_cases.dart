part of 'generation_editor_wiring_test.dart';

/// Use the bundled T5 model synchronously in Flutter's fake clock.
class _SectionEncoder implements PromptTokenEncoder {
  final tokenizer = SentencePieceTokenizer.fromBytes(
    File('assets/data/tokenizers/t5_spiece.model').readAsBytesSync(),
    config: const SentencePieceConfig(),
  );
  @override
  Future<int> countTokens(String text) async =>
      tokenizer.encode(text.trim(), addSpecialTokens: false).ids.length;
}

class _EditorBlocks extends EmptyBlocks {
  void loadExamples(List<PromptBlock> entries) {
    state = AsyncData(
      PromptBlockLibraryState(blocks: entries, folders: const []),
    );
  }
}

final _encoder = _SectionEncoder();
late PromptTokenCounterService _sectionService;
late PromptSectionAgent _sectionAnswer;

void _sectionCases(
  ProviderContainer Function() getContainer,
  GlobalKey boundary,
  Future<void> Function(
    WidgetTester,
    GenEditorTarget, {
    bool dark,
    bool promptOnly,
    double width,
    double scale,
    Locale locale,
    GenPromptData? promptData,
  })
  pump,
) {
  final provider = pillWorkspaceProvider(PillScopes.main);
  PillWorkspaceState state() => getContainer().read(provider);
  PillWorkspaceNotifier editor() => getContainer().read(provider.notifier);
  Finder key(String name) => find.byKey(Key(name));
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 380));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await settle(tester);
    await captureUiuxRegion(
      tester,
      find.byKey(boundary),
      name,
      tester.getRect(key('gen-prompt')),
    );
  }

  Future<void> action(WidgetTester tester, String name) async {
    expect(key('section-add'), findsNothing);
    expect(key('section-agent'), findsNothing);
    await tester.tap(key('gen-tool-menu'));
    await settle(tester);
    await tester.tap(key('gen-sections'));
    await settle(tester);
    await tester.tap(key(name));
  }

  group('prompt sections', () {
    setUp(() {
      _sectionService = PromptTokenCounterService(encoder: _encoder);
      _sectionAnswer = (_, __) async =>
          throw StateError('Unexpected Agent call');
    });
    Future<void> start(
      WidgetTester tester, {
      bool dark = true,
      double width = 514,
      double scale = 1,
      Locale locale = const Locale('zh'),
    }) async {
      final used = await _sectionService.countTokensForTexts([
        state().projection,
      ]);
      await pump(
        tester,
        const GenEditorTarget.base(),
        promptOnly: true,
        dark: dark,
        width: width,
        scale: scale,
        locale: locale,
        promptData: GenPromptData(positiveTokens: GenTokens(used, 512)),
      );
      await settle(tester);
    }

    PillDocument example() {
      final entries = <PromptBlock>[];
      PillInstance block(String name, String text, String color) {
        final entry = PromptBlock.create(
          title: name,
          content: text,
          color: color,
        );
        entries.add(entry);
        return PillInstance(blockId: entry.id);
      }

      const text =
          '\uE000, \uE001, 1.15::muted colors::, soft shading, painterly background, 1girl, solo, short silver hair, blue eyes, white sailor dress, looking back, wind in hair, wide shot, from behind, low angle, rule of thirds, sand dunes, stranded ocean liner, 1.3::red buoy::, \uE002, sun rays, dust in the air, intricate detail, film grain';
      var doc = PillDocument(
        text: text,
        instances: {
          '\uE000': block('淡彩平涂', 'watercolor, flat color', '#FF509DEC'),
          '\uE001': block('纸张肌理', 'paper texture', '#FF9376D8'),
          '\uE002': block('落日逆光', 'sunset, backlighting', '#FFEDAC56'),
        },
      );
      (getContainer().read(promptBlockLibraryNotifierProvider.notifier)
              as _EditorBlocks)
          .loadExamples(entries);
      for (final entry in {
        '\uE000': '画风与质感',
        '1girl': '人物设定',
        'wide shot': '构图与镜头',
        'sand dunes': '场景与环境',
        'intricate': '细节修饰',
      }.entries) {
        doc = doc.addSection(text.indexOf(entry.key), entry.value);
      }
      return doc.changeSection(doc.sections.last.copyWith(collapsed: true));
    }

    testWidgets(
      'mixed sections preview, fold, edit, reorder, undo and review Agent changes',
      (tester) async {
        final original = example();
        editor().restoreDocument(original);
        final before = state().projection;
        await start(tester);
        await shot(tester, 'sections-dark');
        expect(find.byType(PromptPillEditor), findsNWidgets(4));
        expect(before, contains('watercolor, flat color, paper texture'));
        expect(before, isNot(contains('画风')));
        await action(tester, 'section-preview');
        await shot(tester, 'sections-preview');
        expect(
          tester.widget<SelectableText>(find.byType(SelectableText).first).data,
          before,
        );
        await tester.tap(find.text('关闭'));
        await settle(tester);
        await action(tester, 'section-fold-all');
        await settle(tester);
        expect(find.byType(PromptPillEditor), findsNothing);
        expect(state().projection, before);
        final first = original.sections.first;
        editor().replaceIfCurrent(
          state().document,
          state().document.changeSection(
            first.copyWith(enabled: false, collapsed: true),
          ),
        );
        await settle(tester);
        expect(
          getContainer().read(generationParamsNotifierProvider).prompt,
          startsWith('1girl'),
        );
        editor().undo();
        await settle(tester);
        await action(tester, 'section-fold-all');
        await settle(tester);
        expect(find.byType(PromptPillEditor), findsNWidgets(5));
        final second = original.sections[1];
        final area = find
            .descendant(
              of: key('section-${second.id}'),
              matching: find.byType(EditableText),
            )
            .first;
        await tester.enterText(area, 'solo, green eyes');
        await settle(tester);
        expect(state().document.body(second.id)!.text, 'solo, green eyes');
        expect(state().document.bodies.last.text, original.bodies.last.text);
        expect(state().document.instances, original.instances);
        await action(tester, 'section-undo');
        await settle(tester);
        expect(state().projection, before);
        await tester.dragFrom(
          tester.getCenter(find.text('人物设定')),
          tester.getCenter(find.text('构图与镜头')) -
              tester.getCenter(find.text('人物设定')) +
              const Offset(0, 10),
        );
        await settle(tester);
        expect(state().document.sections[2].id, second.id);
        expect(
          state().projection.indexOf('wide shot'),
          lessThan(state().projection.indexOf('1girl')),
        );
        editor().undo();
        await settle(tester);
        expect(state().projection, before);
        final current = state().document;
        _sectionAnswer = (plan, stop) async {
          expect(plan.request, contains('looking back'));
          expect(plan.request, contains('落日逆光'));
          return '{"sections":[{"title":"动作与神态","start":8},{"title":"光影与色彩","start":15}]}';
        };
        await action(tester, 'section-agent');
        await shot(tester, 'sections-agent');
        expect(find.text('动作与神态'), findsOneWidget);
        expect(find.text('原稿'), findsNothing);
        expect(find.text('修改后'), findsNothing);
        expect(find.text('新增'), findsNothing);
        expect(state().document.sections, hasLength(7));
        expect(state().projection, before);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await settle(tester);
        expect(state().document, current);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'add, rename, CTRL Enter, menu, local rewrite, stale and cancelled reviews',
      (tester) async {
        editor().replaceWithPlainText('solo, blue eyes, sea, sky');
        await start(tester);
        final field = find.byType(EditableText).first;
        await tester.tap(field);
        final view =
            tester.widget<EditableText>(field).controller
                as ReadingEditingController;
        view.selection = TextSelection.collapsed(
          offset: view.projection.toDisplay(17),
        );
        expect(view.source.selection.extentOffset, 17);
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await settle(tester);
        expect(state().document.sections.single.offset, 17);
        expect(state().projection, 'solo, blue eyes, sea, sky');
        final name = find.descendant(
          of: find.byType(UiTextInput),
          matching: find.byType(EditableText),
        );
        await tester.enterText(name, '场景');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await settle(tester);
        expect(state().document.sections.single.title, '场景');
        final mouse = await tester.createGesture(
          kind: ui.PointerDeviceKind.mouse,
        );
        await mouse.addPointer();
        addTearDown(mouse.removePointer);
        Future<void> menu() async {
          await mouse.moveTo(const Offset(1, 1));
          await mouse.moveTo(tester.getCenter(find.text('场景')));
          await settle(tester);
          await tester.tap(
            key('section-menu-${state().document.sections.first.id}'),
          );
          await settle(tester);
        }

        await menu();
        await tester.tap(find.text('停用分区'));
        await settle(tester);
        expect(state().projection, 'solo, blue eyes');
        await menu();
        await tester.tap(find.text('启用分区'));
        await settle(tester);
        await menu();
        await tester.tap(find.text('Agent 只改本区'));
        await settle(tester);
        _sectionAnswer = (plan, _) async {
          expect(plan.request, isNot(contains('solo')));
          expect(plan.request, contains('sea, sky'));
          return '{"text":"sand dunes, sunset"}';
        };
        await tester.enterText(name, '换成沙漠');
        await tester.tap(key('section-request'));
        await settle(tester);
        expect(state().projection, 'solo, blue eyes, sea, sky');
        expect(find.text('sand dunes, sunset'), findsOneWidget);
        await tester.tap(key('section-accept'));
        await settle(tester);
        expect(state().projection, 'solo, blue eyes, sand dunes, sunset');
        await menu();
        await tester.tap(find.text('移除分隔'));
        await settle(tester);
        expect(state().document.sections, isEmpty);
        expect(state().projection, 'solo, blue eyes, sand dunes, sunset');
        await action(tester, 'section-add');
        await settle(tester);
        expect(state().document.bodies.last.text, '');
        await tester.enterText(name, '光照');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await settle(tester);
        await tester.enterText(find.byType(EditableText).last, 'sun rays');
        await settle(tester);
        expect(
          state().projection,
          'solo, blue eyes, sand dunes, sunset, sun rays',
        );
        final pending = Completer<String>();
        _sectionAnswer = (_, __) => pending.future;
        await action(tester, 'section-agent');
        await settle(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle(tester);
        pending.complete('{"sections":[{"start":0,"title":"风景"}]}');
        await settle(tester);
        expect(state().document.sections, hasLength(1));
        final stale = Completer<String>();
        _sectionAnswer = (_, __) => stale.future;
        await action(tester, 'section-agent');
        await settle(tester);
        editor().replaceWithPlainText('later');
        stale.complete('{"sections":[{"start":0,"title":"风景"}]}');
        await settle(tester);
        expect(state().projection, 'later');
        expect(find.text('草稿已变化，请重新预览'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );

    for (final locale in ['zh', 'en', 'ja', 'ko']) {
      testWidgets('narrow scaled $locale', (tester) async {
        editor().restoreDocument(example());
        await start(
          tester,
          dark: false,
          width: 348,
          scale: 1.25,
          locale: Locale(locale),
        );
        await shot(tester, 'sections-$locale');
        expect(find.byType(PromptPillEditor), findsNWidgets(4));
        await tester.pumpWidget(const SizedBox());
      });
    }
  });
}
