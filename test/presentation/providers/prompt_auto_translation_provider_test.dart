import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/tag_expansion/prompt_tag_dictionary.dart';
import 'package:nai_launcher/core/tag_expansion/tag_semantics_store.dart';
import 'package:nai_launcher/core/utils/prompt_translation_language.dart';
import 'package:nai_launcher/core/wiki/visible_tag_translation_cache.dart';
import 'package:nai_launcher/data/models/prompt_block/pill_document.dart';
import 'package:nai_launcher/data/models/prompt_reading.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/prompt_assistant_service.dart';
import 'package:nai_launcher/presentation/providers/pill_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_auto_translation_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_translation_mode_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_translation_provider.dart';
import 'package:nai_launcher/presentation/widgets/prompt/pills/prompt_pill_editor.dart';
import 'package:nai_launcher/presentation/widgets/prompt/unified/inline_prompt_readings.dart';
import 'package:nai_launcher/presentation/widgets/prompt/unified/unified_prompt_config.dart';

import '../../helpers/empty_tag_expansion.dart';
import '../../helpers/studio_capture_fonts.dart';
import '../providers/krita/agent_bridge_draft_test.dart'
    show EmptyBlocks, MemoryDraftSettings;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, String> bundled;
  late PromptTagDictionary dictionary;
  setUpAll(() async {
    await loadStudioCaptureFonts();
    bundled = await PromptTagDictionary.loadBundled(
      File('assets/databases/tag_semantics.db').absolute.path,
    );
    dictionary = PromptTagDictionary(bundled);
  });

  test(
    'shipped dictionary matches only entire normalized tags, preserving syntax and UTF-16 offsets',
    () {
      const text =
          '😀, 1.3::Blue  Eyes, long_hair::, {red ribbon}， [sunset], \nsolo, blue eyes in a room, unknown term, blue_eyes';
      final results = dictionary.readings(text);
      expect(results.map((r) => r.translation), [
        '碧眼',
        '长发',
        '红丝带',
        '日落',
        '单人',
        '碧眼',
      ]);
      expect(results.map((r) => r.source), [
        'Blue  Eyes',
        'long_hair',
        'red ribbon',
        'sunset',
        'solo',
        'blue_eyes',
      ]);
      for (final r in results) {
        expect(text.substring(r.start, r.end), r.source);
        expect(r.needsReview, isFalse);
        expect(r.perSegment, isTrue);
      }
      expect(
        dictionary.readings(
          'unknownblue_eyes, blue ey, "blue eyes", face with blue eyes',
        ),
        isEmpty,
      );
      expect(
        dictionary.readings('solo\uE000blue eyes').map((r) => r.translation),
        ['单人', '碧眼'],
      );
      expect(
        dictionary
            .readings('<scene>\nblue eyes, smile\n</scene>')
            .map((r) => r.translation),
        ['碧眼', '微笑'],
      );
    },
  );

  test('long prompt has no model glossary cap and keeps duplicate offsets', () {
    final source = List.filled(512, 'long hair').join(', ');
    final matches = dictionary.readings(source);
    expect(matches, hasLength(512));
    expect(matches.last.end, source.length);
    expect(matches.map((m) => m.start).toSet(), hasLength(512));
  });

  test(
    'supplements and cached exact labels are local and locale specific',
    () async {
      final folder = await Directory.systemTemp.createTemp('prompt-local-');
      final store = TagSemanticsStore(
        databasePath: () async => '${folder.path}/supplement.db',
      );
      final cache = VisibleTagTranslationCache(
        databasePath: () async => '${folder.path}/labels.db',
      );
      addTearDown(() async {
        await store.close();
        await cache.close();
        await folder.delete(recursive: true);
      });
      await store.put(
        tag: 'local_tag',
        coreZh: '补充名称',
        synonymsZh: const ['别名'],
        summaryZh: '',
        wikiHash: '',
        promptVersion: 1,
        provenance: 'test',
      );
      await cache.put(
        tag: 'blue_eyes',
        route: 'local',
        promptVersion: 1,
        wikiHash: '',
        nameZh: '青い目',
        nameLanguage: 'ja',
      );
      await cache.put(
        tag: 'rare_name',
        route: 'local',
        promptVersion: 1,
        wikiHash: '',
        nameZh: '缓存名',
        nameLanguage: 'zh',
      );
      final container = ProviderContainer(
        overrides: [
          bundledPromptTagNamesProvider.overrideWith((_) async => bundled),
          visibleTagTranslationCacheProvider.overrideWithValue(cache),
          tagSemanticsStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(container.dispose);
      for (final language in [
        PromptTranslationLanguage.chinese,
        PromptTranslationLanguage.japanese,
      ]) {
        final subscription = container.listen(
          promptTagDictionaryProvider(language),
          (_, __) {},
        );
        addTearDown(subscription.close);
      }
      await container.read(bundledPromptTagNamesProvider.future);
      await container.read(supplementalTagNamesProvider.future);
      for (final language in ['zh', 'ja']) {
        await container.read(savedTagNamesProvider(language).future);
      }
      const input = 'blue eyes, local_tag, rare name, 别名';
      final zh = container.read(
        promptTagDictionaryProvider(PromptTranslationLanguage.chinese),
      );
      final ja = container.read(
        promptTagDictionaryProvider(PromptTranslationLanguage.japanese),
      );
      expect(zh.readings(input).map((m) => m.translation), [
        '碧眼',
        '补充名称',
        '缓存名',
      ]);
      expect(ja.readings(input).map((m) => m.translation), ['青い目']);
    },
  );

  test(
    'default is visible independently of the retired paid opt-in, off survives restart',
    () async {
      final settings = MemoryDraftSettings();
      settings.values['prompt_auto_translation_enabled'] = false;
      ProviderContainer create() => ProviderContainer(
        overrides: [localStorageServiceProvider.overrideWithValue(settings)],
      );
      final first = create();
      expect(first.read(promptLocalReadingsEnabledProvider), isTrue);
      await first
          .read(promptLocalReadingsEnabledProvider.notifier)
          .setEnabled(false);
      first.dispose();
      final second = create();
      addTearDown(second.dispose);
      expect(second.read(promptLocalReadingsEnabledProvider), isFalse);
      expect(settings.values['prompt_auto_translation_enabled'], isFalse);
    },
  );

  group('live local readings', () {
    late ProviderContainer container;
    Completer<Map<String, String>>? pending;
    Completer<Map<String, String>> loadNames() =>
        pending ??= Completer<Map<String, String>>();
    late int modelReads;
    setUp(() {
      pending = null;
      modelReads = 0;
      container = ProviderContainer(
        overrides: [
          emptyTagExpansionOverride,
          localStorageServiceProvider.overrideWithValue(MemoryDraftSettings()),
          promptBlockLibraryNotifierProvider.overrideWith(EmptyBlocks.new),
          bundledPromptTagNamesProvider.overrideWith((_) => loadNames().future),
          supplementalTagNamesProvider.overrideWith((_) async => const {}),
          savedTagNamesProvider.overrideWith((_, __) async => const {}),
          promptAssistantServiceProvider.overrideWith((_) {
            modelReads++;
            throw StateError('Lightweight display must work offline');
          }),
        ],
      );
    });
    tearDown(() {
      expect(modelReads, 0);
      expect(container.exists(promptTranslationCoordinatorProvider), false);
      expect(container.exists(promptTranslationBusyProvider), false);
      container.dispose();
    });
    Future<void> mount(
      WidgetTester t, {
      String scope = 'main',
      bool enabled = true,
    }) async {
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SizedBox(
                width: 430,
                child: PromptPillEditor(
                  config: const UnifiedPromptConfig(embedded: true),
                  pillScope: scope,
                  localReadings: enabled,
                ),
              ),
            ),
          ),
        ),
      );
      await t.pump();
    }

    ReadingEditingController view(WidgetTester t) =>
        t.widget<EditableText>(find.byType(EditableText).first).controller
            as ReadingEditingController;

    testWidgets(
      'immediate typing, misses, selection, undo, redo and plain-text copy',
      (t) async {
        loadNames().complete(bundled);
        await mount(t);
        final lane = container.read(pillWorkspaceNotifierProvider.notifier);
        final field = find.byType(EditableText).first;
        await t.enterText(field, 'solo, blue eyes');
        await t.pump();
        expect(find.text('碧眼'), findsOneWidget);
        expect(find.text('单人'), findsOneWidget);
        final before = container.read(pillWorkspaceNotifierProvider);
        expect(before.document.readings, isEmpty);
        expect(before.projection, 'solo, blue eyes');
        final controller = view(t);
        controller.source.selection = const TextSelection(
          baseOffset: 0,
          extentOffset: 15,
        );
        String? copied;
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = call.arguments['text'] as String;
            }
            return null;
          },
        );
        await controller.copySource();
        expect(copied, before.projection);
        lane.closeTypingGroup();
        await t.enterText(field, 'solo, blue eyes in the sun');
        await t.pump();
        expect(find.text('碧眼'), findsNothing);
        expect(find.text('待更新'), findsNothing);
        expect(find.text('单人'), findsOneWidget);
        lane.undo();
        await t.pump();
        expect(
          container.read(pillWorkspaceNotifierProvider).document,
          before.document,
        );
        expect(find.text('碧眼'), findsOneWidget);
        lane.redo();
        await t.pump();
        expect(find.text('碧眼'), findsNothing);
        expect(view(t).source.text, 'solo, blue eyes in the sun');
        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'late dictionary applies only to live text and cannot restore a hidden reading',
      (t) async {
        await mount(t);
        final lane = container.read(pillWorkspaceNotifierProvider.notifier);
        lane.setText('blue eyes');
        lane.setText('red eyes');
        await t.pump();
        await mount(t, enabled: false);
        loadNames().complete(bundled);
        await t.pump();
        expect(find.text('红眼睛'), findsNothing);
        await mount(t);
        expect(find.text('红眼睛'), findsOneWidget);
        expect(find.text('碧眼'), findsNothing);
        expect(
          container.read(pillWorkspaceNotifierProvider).projection,
          'red eyes',
        );
        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'old readings stay in the draft but never masquerade as exact hits',
      (t) async {
        loadNames().complete(bundled);
        const existing = PillDocument(
          text: 'solo, old sentence',
          instances: {},
          readings: [
            PromptReading(
              start: 6,
              end: 18,
              source: 'old sentence',
              translation: '旧模型译文',
              perSegment: true,
            ),
          ],
        );
        container
            .read(pillWorkspaceNotifierProvider.notifier)
            .restoreDocument(existing);
        await mount(t);
        expect(find.text('单人'), findsOneWidget);
        expect(find.text('旧模型译文'), findsNothing);
        await mount(t, enabled: false);
        expect(find.text('单人'), findsNothing);
        expect(
          container.read(pillWorkspaceNotifierProvider).document,
          existing,
        );
        container.read(pillWorkspaceNotifierProvider.notifier).undo();
        expect(
          container.read(pillWorkspaceNotifierProvider).document.text,
          isEmpty,
        );
        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'composition remains native, exact label appears after commit',
      (t) async {
        loadNames().complete(bundled);
        await mount(t);
        final field = find.byType(EditableText).first;
        await t.showKeyboard(field);
        const input = TextEditingValue(
          text: 'blue eyes',
          selection: TextSelection.collapsed(offset: 9),
          composing: TextRange(start: 0, end: 9),
        );
        t.testTextInput.updateEditingValue(input);
        await t.pump();
        expect(view(t).source.value, input);
        expect(find.text('碧眼'), findsNothing);
        t.testTextInput.updateEditingValue(
          input.copyWith(composing: TextRange.empty),
        );
        await t.pump();
        expect(find.text('碧眼'), findsOneWidget);
        expect(view(t).source.text, input.text);
        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'missing dictionary causes no task, error badge or persistence',
      (t) async {
        await mount(t);
        loadNames().completeError(StateError('no db'));
        await t.enterText(find.byType(EditableText).first, 'solo, blue eyes');
        await t.pump(const Duration(seconds: 2));
        expect(find.text('待更新'), findsNothing);
        expect(find.text('碧眼'), findsNothing);
        expect(
          container.read(pillWorkspaceNotifierProvider).document.readings,
          isEmpty,
        );
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );

    for (final scope in ['negative', 'char:active:pos', 'char:active:neg']) {
      testWidgets('initial text and scope changes on $scope', (t) async {
        loadNames().complete(bundled);
        container.read(pillWorkspaceProvider(scope).notifier).setText('solo');
        await mount(t, scope: scope);
        expect(find.text('单人'), findsOneWidget);
        container
            .read(pillWorkspaceNotifierProvider.notifier)
            .setText('sunset');
        await mount(t);
        expect(find.text('单人'), findsNothing);
        expect(find.text('日落'), findsOneWidget);
        expect(container.read(pillWorkspaceProvider(scope)).projection, 'solo');
        await t.pumpWidget(const SizedBox());
      });
    }
  });
}
