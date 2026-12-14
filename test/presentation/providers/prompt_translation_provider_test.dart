import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/autocomplete/completion_models.dart';
import 'package:nai_launcher/core/autocomplete/tag_catalog_repository.dart';
import 'package:nai_launcher/core/autocomplete/unified_tag_repository.dart';
import 'package:nai_launcher/presentation/providers/local_tag_expansion_provider.dart';
import 'package:nai_launcher/core/tag_expansion/local_tag_expansion_service.dart';
import 'package:nai_launcher/core/utils/prompt_translation_edit.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/core/nai_agent/translation_context.dart';
import 'package:nai_launcher/data/models/character/character_prompt.dart';
import 'package:nai_launcher/data/models/prompt_block/pill_document.dart';
import 'package:nai_launcher/data/models/prompt_reading.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/prompt_assistant_service.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/pill_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_translation_provider.dart';
import 'package:nai_launcher/data/providers/locale_provider.dart';
import 'package:nai_launcher/core/utils/prompt_translation_language.dart';

import 'package:nai_launcher/core/wiki/tag_translation_glossary.dart';
import '../../helpers/fake_tag_translation_glossary.dart';

void main() {
  test(
    'semantic inline translation shares glossary, scopes and incremental editing',
    () async {
      const source =
          '<scene>\n1.3::kagamine rin::, blue eyes\n</scene>\nShe reads; warm light';
      final service = _TranslationService(), tags = _Tags();
      final requests = <Map>[];
      when(
        () => service.translatePromptGroup(
          any(),
          sessionId: any(named: 'sessionId'),
          validateOutput: any(named: 'validateOutput'),
        ),
      ).thenAnswer((call) async {
        final request =
            jsonDecode(call.positionalArguments.single as String) as Map;
        requests.add(request);
        return jsonEncode({
          'fields': [
            for (final field in request['fields'] as List)
              {
                'id': field['id'],
                'groups': [
                  for (final segment in field['segments'] as List)
                    {
                      'ids': [segment['id']],
                      'readings': [
                        for (final entry in const {
                          'kagamine rin': '镜音铃',
                          'blue eyes': '蓝眼睛',
                          'silver hair': '银发',
                          'She reads': '她读书',
                          'She paints': '她画画',
                          'warm light': '暖光',
                        }.entries)
                          if ((segment['source'] as String).contains(entry.key))
                            {'source': entry.key, 'zh': entry.value},
                      ],
                    },
                ],
              },
          ],
        });
      });
      final container = ProviderContainer(
        overrides: [
          characterPromptNotifierProvider.overrideWith(_Characters.new),
          promptBlockLibraryNotifierProvider.overrideWith(_Library.new),
          promptAssistantServiceProvider.overrideWithValue(service),
          unifiedTagRepositoryProvider.overrideWith((ref) => tags),
          tagTranslationGlossaryProvider.overrideWith(
            (ref) => const FakeTagTranslationGlossary(),
          ),
        ],
      );
      addTearDown(container.dispose);
      final main = container.read(pillWorkspaceNotifierProvider.notifier);
      main.restoreDocument(
        const PillDocument(
          text: source,
          instances: {},
          readings: [
            PromptReading(
              start: 0,
              end: source.length,
              source: source,
              translation: '旧的整篇错位译文',
              perSegment: true,
            ),
          ],
        ),
      );
      container
          .read(pillWorkspaceProvider('char:active:pos').notifier)
          .replaceWithPlainText('1.4::silver hair::, blue eyes');
      final coordinator = container.read(promptTranslationCoordinatorProvider);
      final result = await coordinator.translate(
        false,
        mode: PromptTranslationMode.inline,
      );
      expect(result.convertedFields, 2);
      expect(requests, hasLength(1));
      final glossary = requests.single['glossary'] as List;
      expect(glossary, contains(containsPair('tag', 'kagamine_rin')));
      expect(glossary, contains(containsPair('definition', '虹膜呈蓝色的眼睛。')));
      var document = container.read(pillWorkspaceNotifierProvider).document;
      expect(document.text, source);
      expect(document.instances, isEmpty);
      expect(document.readings.map((r) => r.translation), [
        '镜音铃',
        '蓝眼睛',
        '她读书',
        '暖光',
      ]);
      expect(
        container
            .read(pillWorkspaceProvider('char:active:pos'))
            .document
            .readings
            .map((r) => r.translation),
        ['银发', '蓝眼睛'],
      );
      await coordinator.translate(false, mode: PromptTranslationMode.inline);
      expect(requests, hasLength(1));
      final edited = source
          .replaceFirst('She reads', 'She paints')
          .replaceFirst('warm light', '');
      main.setText(edited, userEdit: true);
      document = container.read(pillWorkspaceNotifierProvider).document;
      expect(document.readings.where((r) => r.needsReview), hasLength(1));
      expect(document.readings.any((r) => r.translation == '暖光'), isFalse);
      await coordinator.translate(false, mode: PromptTranslationMode.inline);
      document = container.read(pillWorkspaceNotifierProvider).document;
      expect(document.text, edited);
      expect(document.readings.map((r) => r.translation), [
        '镜音铃',
        '蓝眼睛',
        '她画画',
      ]);
      expect(requests, hasLength(2));
      expect((requests.last['fields'] as List), hasLength(1));
      expect(requests.last['fields'][0]['id'], 'main');
    },
  );

  test(
    'lightweight translation uses the shared request and updates only changed ranges',
    () async {
      final service = _TranslationService();
      final requests = <List<String>>[];
      when(
        () => service.translatePromptGroup(
          any(),
          sessionId: any(named: 'sessionId'),
          validateOutput: any(named: 'validateOutput'),
        ),
      ).thenAnswer((call) async {
        final request =
            jsonDecode(call.positionalArguments.single as String) as Map;
        requests.add([
          for (final field in request['fields'] as List)
            for (final segment in field['segments'] as List)
              segment['source'] as String,
        ]);
        return jsonEncode({
          'fields': [
            for (final field in request['fields'] as List)
              {
                'id': field['id'],
                'groups': [
                  for (final segment in field['segments'] as List)
                    {
                      'ids': [segment['id']],
                      'readings': [
                        {
                          'source': segment['source'],
                          'zh': 'reading ${segment['source']}',
                        },
                      ],
                    },
                ],
              },
          ],
        });
      });
      final container = ProviderContainer(
        overrides: [
          characterPromptNotifierProvider.overrideWith(_Characters.new),
          promptBlockLibraryNotifierProvider.overrideWith(_Library.new),
          promptAssistantServiceProvider.overrideWithValue(service),
          unifiedTagRepositoryProvider.overrideWith((ref) => _Tags()),
          tagTranslationGlossaryProvider.overrideWith(
            (ref) => const FakeTagTranslationGlossary(),
          ),
        ],
      );
      addTearDown(container.dispose);
      final workspace = container.read(pillWorkspaceNotifierProvider.notifier);
      const before = PillDocument(
        text: 'blue eyes, \uE000 silver hair',
        instances: {'\uE000': PillInstance(blockId: 'library')},
      );
      workspace.restoreDocument(before);
      final coordinator = container.read(promptTranslationCoordinatorProvider);
      await coordinator.translate(false, mode: PromptTranslationMode.inline);
      var current = container.read(pillWorkspaceNotifierProvider).document;
      expect(current.text, before.text);
      expect(current.instances, before.instances);
      expect(current.readings.length, 2);
      expect(container.read(promptTranslationContextsProvider), isEmpty);
      await coordinator.translate(false, mode: PromptTranslationMode.inline);
      expect(requests.length, 1);
      final annotated = current;
      workspace.closeTypingGroup();
      workspace.setText(
        before.text.replaceFirst('blue', 'green'),
        userEdit: true,
      );
      workspace.undo();
      expect(container.read(pillWorkspaceNotifierProvider).document, annotated);
      workspace.redo();
      await coordinator.translate(false, mode: PromptTranslationMode.inline);
      expect(requests.last, ['green eyes, ']);
      current = container.read(pillWorkspaceNotifierProvider).document;
      expect(current.readings.every((r) => !r.needsReview), isTrue);
      expect(current.text, 'green eyes, \uE000 silver hair');
      expect(current.instances, before.instances);
      coordinator.toggleAll(false, mode: PromptTranslationMode.inline);
      expect(
        container.read(pillWorkspaceNotifierProvider).document.readingsVisible,
        isFalse,
      );
      expect(
        coordinator.clearTranslations(
          false,
          mode: PromptTranslationMode.inline,
        ),
        2,
      );
      expect(
        container.read(pillWorkspaceNotifierProvider).document.instances,
        before.instances,
      );
      expect(coordinator.restoreTranslations(false), isTrue);
      expect(
        container.read(pillWorkspaceNotifierProvider).document.readings,
        current.readings,
      );
    },
  );

  test(
    'a late lightweight response never replaces newer source edits',
    () async {
      final service = _TranslationService();
      final response = Completer<String>();
      when(
        () => service.translatePromptGroup(
          any(),
          sessionId: any(named: 'sessionId'),
          validateOutput: any(named: 'validateOutput'),
        ),
      ).thenAnswer((_) => response.future);
      final container = ProviderContainer(
        overrides: [
          characterPromptNotifierProvider.overrideWith(_Characters.new),
          promptBlockLibraryNotifierProvider.overrideWith(_Library.new),
          promptAssistantServiceProvider.overrideWithValue(service),
          unifiedTagRepositoryProvider.overrideWith((ref) => _Tags()),
          tagTranslationGlossaryProvider.overrideWith(
            (ref) => const FakeTagTranslationGlossary(),
          ),
        ],
      );
      addTearDown(container.dispose);
      final workspace = container.read(pillWorkspaceNotifierProvider.notifier)
        ..replaceWithPlainText('blue eyes');
      final future = container
          .read(promptTranslationCoordinatorProvider)
          .translate(false, mode: PromptTranslationMode.inline);
      await Future<void>.delayed(Duration.zero);
      workspace.setText('new source');
      response.complete(
        jsonEncode({
          'fields': [
            {
              'id': 'main',
              'groups': [
                {
                  'ids': ['main:0'],
                  'readings': [
                    {'source': 'blue eyes', 'zh': '旧译文'},
                  ],
                },
              ],
            },
          ],
        }),
      );
      final result = await future;
      expect(result.skippedChangedFields, 1);
      expect(result.convertedFields, 0);
      expect(
        container.read(pillWorkspaceNotifierProvider).document.text,
        'new source',
      );
      expect(
        container.read(pillWorkspaceNotifierProvider).document.readings,
        isEmpty,
      );
    },
  );

  test(
    'successful translation retains exact exchange and face block map',
    () async {
      final service = _TranslationService();
      const exchange = TranslationExchange(
        system: 'custom system',
        request: 'exact request',
        raw: 'exact reply',
        providerId: 'translation-provider',
        modelId: 'translation-model',
      );
      when(() => service.takeTranslationExchange(any())).thenReturn(exchange);
      when(
        () => service.translatePromptGroup(
          any(),
          sessionId: any(named: 'sessionId'),
          validateOutput: any(named: 'validateOutput'),
        ),
      ).thenAnswer((call) async {
        final request =
            jsonDecode(call.positionalArguments.single as String) as Map;
        return jsonEncode({
          'fields': [
            for (final field in request['fields'] as List)
              {
                'id': field['id'],
                'groups': [
                  for (final segment in field['segments'] as List)
                    {
                      'ids': [segment['id']],
                      'zh': 'reading',
                    },
                ],
              },
          ],
        });
      });
      final container = ProviderContainer(
        overrides: [
          characterPromptNotifierProvider.overrideWith(_Characters.new),
          promptBlockLibraryNotifierProvider.overrideWith(_Library.new),
          promptAssistantServiceProvider.overrideWithValue(service),
          unifiedTagRepositoryProvider.overrideWith((ref) => _Tags()),
          tagTranslationGlossaryProvider.overrideWith(
            (ref) => const FakeTagTranslationGlossary(),
          ),
          localeNotifierProvider.overrideWith(() => _Locale('en')),
        ],
      );
      addTearDown(container.dispose);
      for (final scope in ['main', 'char:active:pos', 'negative']) {
        container
            .read(pillWorkspaceProvider(scope).notifier)
            .replaceWithPlainText('blue eyes');
      }
      final coordinator = container.read(promptTranslationCoordinatorProvider);
      await coordinator.translate(false);
      final context = container.read(promptTranslationContextsProvider)[false]!;
      expect(context.exchanges.single, same(exchange));
      expect(context.seedMessages, [
        {'role': 'user', 'content': 'exact request'},
        {'role': 'assistant', 'content': 'exact reply'},
      ]);
      expect(context.blocks.map((block) => block['scope']).toSet(), {
        'main',
        'char:active:pos',
      });
      expect(
        context.blocks.every((block) => block['source'] == 'blue eyes'),
        isTrue,
      );
      expect(container.read(promptTranslationContextsProvider)[true], isNull);
    },
  );

  test('translation adjustment is atomic, versioned, scoped and undoable', () {
    final container = _testContainer();
    final coordinator = container.read(promptTranslationCoordinatorProvider);
    final main = container.read(
      pillWorkspaceProvider(PillScopes.main).notifier,
    );
    main.insertTranslationAt(offset: 0, source: 'blue hair', zh: 'blue');
    final before = container
        .read(pillWorkspaceProvider(PillScopes.main))
        .document;
    final marker = before.instances.keys.single;
    final version = coordinator.adjustmentVersion(false);
    coordinator.editAdjustment(false, version, [
      {
        'scope': 'main',
        'op': 'split',
        'marker': marker,
        'parts': [
          {'source': 'blue ', 'translation': 'color'},
          {'source': 'hair', 'translation': 'hair'},
        ],
      },
    ]);
    expect(
      container.read(pillWorkspaceProvider(PillScopes.main)).projection,
      'blue hair',
    );
    expect(
      container
          .read(pillWorkspaceProvider(PillScopes.main))
          .document
          .instances
          .length,
      2,
    );
    expect(
      () => coordinator.editAdjustment(false, version, []),
      throwsA(isA<NaiAgentToolError>()),
    );
    expect(coordinator.undoAdjustment(false), isTrue);
    expect(
      container.read(pillWorkspaceProvider(PillScopes.main)).document,
      before,
    );
    expect(
      () => coordinator.editAdjustment(
        false,
        coordinator.adjustmentVersion(false),
        [
          {'scope': 'negative', 'op': 'rejoin', 'marker': marker},
        ],
      ),
      throwsFormatException,
    );
    expect(
      container.read(pillWorkspaceProvider(PillScopes.main)).document,
      before,
    );
    expect(
      () => coordinator.editAdjustment(
        false,
        coordinator.adjustmentVersion(false),
        [
          {
            'scope': 'main',
            'op': 'retranslate',
            'marker': marker,
            'translation': 'changed',
          },
          {'scope': 'char:missing:pos', 'op': 'rejoin', 'marker': marker},
        ],
      ),
      throwsFormatException,
    );
    expect(
      container.read(pillWorkspaceProvider(PillScopes.main)).document,
      before,
    );
  });

  test(
    'adjustment undo history preserves all steps and rejects newer user edits',
    () {
      final container = _testContainer();
      final coordinator = container.read(promptTranslationCoordinatorProvider);
      final lane = container.read(pillWorkspaceProvider('main').notifier);
      lane.insertTranslationAt(
        offset: 0,
        source: 'source',
        zh: 'original reading',
      );
      final marker = container
          .read(pillWorkspaceProvider('main'))
          .document
          .instances
          .keys
          .single;
      for (final reading in ['step 1', 'step 2']) {
        coordinator.editAdjustment(
          false,
          coordinator.adjustmentVersion(false),
          [
            {
              'scope': 'main',
              'op': 'retranslate',
              'marker': marker,
              'translation': reading,
            },
          ],
        );
      }
      expect(coordinator.undoAdjustment(true), isFalse);
      expect(coordinator.undoAdjustment(false), isTrue);
      expect(
        container
            .read(pillWorkspaceProvider('main'))
            .document
            .instances[marker]!
            .translation!
            .zh,
        'step 1',
      );
      final pill = container
          .read(pillWorkspaceProvider('main'))
          .document
          .instances[marker]!
          .translation!;
      lane.updateTranslation(marker, pill.copyWith(source: 'new user source'));
      expect(coordinator.undoAdjustment(false), isFalse);
      expect(
        container.read(pillWorkspaceProvider('main')).projection,
        'new user source',
      );
      lane.updateTranslation(marker, pill);
      expect(coordinator.undoAdjustment(false), isTrue);
      expect(
        container
            .read(pillWorkspaceProvider('main'))
            .document
            .instances[marker]!
            .translation!
            .zh,
        'original reading',
      );
    },
  );

  test(
    'clear uses latest source, omits disabled instance, and restore is exact',
    () {
      final container = _testContainer();
      final coordinator = container.read(promptTranslationCoordinatorProvider);
      final lane = container.read(pillWorkspaceProvider('main').notifier);
      lane.insertTranslationAt(offset: 0, source: 'old source', zh: 'reading');
      final marker = container
          .read(pillWorkspaceProvider('main'))
          .document
          .instances
          .keys
          .single;
      lane.updateTranslation(
        marker,
        const TranslationPill(source: 'latest source', zh: 'reading'),
      );
      lane.insertTranslationAt(offset: 1, source: 'never send', zh: 'hidden');
      final doc = container.read(pillWorkspaceProvider('main')).document;
      final disabled = doc.instances.keys.last;
      lane.replaceIfCurrent(
        doc,
        doc.copyWith(
          instances: {
            ...doc.instances,
            disabled: doc.instances[disabled]!.copyWith(enabled: false),
          },
        ),
      );
      final before = container.read(pillWorkspaceProvider('main'));
      expect(coordinator.clearTranslations(false), 2);
      final cleared = container.read(pillWorkspaceProvider('main'));
      expect(cleared.document.text, 'latest source');
      expect(cleared.document.instances, isEmpty);
      expect(cleared.projection, before.projection);
      expect(coordinator.restoreTranslations(false), isTrue);
      expect(container.read(pillWorkspaceProvider('main')), before);
    },
  );

  test('toggle three times and mixed display settle without translating', () {
    final container = _testContainer();
    final main = container.read(
      pillWorkspaceProvider(PillScopes.main).notifier,
    );
    main.insertTranslationAt(offset: 0, source: 'blue', zh: 'blue');
    final coordinator = container.read(promptTranslationCoordinatorProvider);
    for (final original in [true, false, true]) {
      coordinator.toggleAll(false);
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.main))
            .document
            .instances
            .values
            .single
            .translation!
            .showOriginal,
        original,
      );
    }
    main.insertTranslationAt(offset: 0, source: 'hair', zh: 'hair');
    coordinator.toggleAll(false);
    expect(
      container
          .read(pillWorkspaceProvider(PillScopes.main))
          .document
          .instances
          .values
          .every((instance) => instance.translation!.showOriginal),
      isTrue,
    );
    coordinator.toggleAll(false);
    expect(
      container
          .read(pillWorkspaceProvider(PillScopes.main))
          .document
          .instances
          .values
          .every((instance) => !instance.translation!.showOriginal),
      isTrue,
    );
  });

  test(
    'detail translation preserves raw source and never changes a generation lane',
    () async {
      const source = ''' 1.5::blue eyes, white hair ::,
A ruined city, (floating towers:1.2) ''';
      final service = _TranslationService();
      when(
        () => service.translatePromptGroup(
          any(),
          sessionId: any(named: 'sessionId'),
          validateOutput: any(named: 'validateOutput'),
        ),
      ).thenAnswer((call) async {
        final request =
            jsonDecode(call.positionalArguments.single as String) as Map;
        final field = (request['fields'] as List).single as Map;
        return jsonEncode({
          'fields': [
            {
              'id': field['id'],
              'groups': [
                {
                  'ids': [
                    for (final segment in field['segments'] as List)
                      (segment as Map)['id'],
                  ],
                  'zh': '蓝眼睛与废墟城市',
                },
              ],
            },
          ],
        });
      });
      final container = ProviderContainer(
        overrides: [
          tagTranslationGlossaryProvider.overrideWith(
            (ref) => const FakeTagTranslationGlossary(),
          ),
          characterPromptNotifierProvider.overrideWith(_Characters.new),
          promptBlockLibraryNotifierProvider.overrideWith(_Library.new),
          promptAssistantServiceProvider.overrideWith((ref) => service),
          unifiedTagRepositoryProvider.overrideWith((ref) => _Tags()),
          localeNotifierProvider.overrideWith(() => _Locale('zh')),
        ],
      );
      addTearDown(container.dispose);
      final workspace = container.read(
        pillWorkspaceProvider(PillScopes.main).notifier,
      );
      workspace.replaceWithPlainText('current user draft');
      final before = container
          .read(pillWorkspaceProvider(PillScopes.main))
          .document;
      final result = await container
          .read(promptTranslationCoordinatorProvider)
          .translateDocument(
            const PillDocument(text: source, instances: {}),
            sessionId: 'detail-offline-test',
          );
      final projected = result.text
          .split('')
          .map((char) => result.instances[char]?.translation?.source ?? char)
          .join();
      expect(projected, source);
      expect(
        identical(
          before,
          container.read(pillWorkspaceProvider(PillScopes.main)).document,
        ),
        isTrue,
      );
      expect(container.read(promptTranslationBusyProvider), isFalse);
      verify(
        () => service.translatePromptGroup(
          any(),
          sessionId: 'detail-offline-test',
          validateOutput: any(named: 'validateOutput'),
        ),
      ).called(1);
    },
  );

  for (final (localeCode, language) in const [
    ('zh', 'zh'),
    ('zh_TW', 'zh-TW'),
    ('en', 'en'),
    ('ja', 'ja'),
    ('ko', 'ko'),
  ]) {
    test(
      '$localeCode translation uses locale snapshot, persists language and clears edit states',
      () async {
        final service = _TranslationService();
        final pending = Completer<String>();
        final dispatched = Completer<void>();
        String? sent;
        when(
          () => service.translatePromptGroup(
            any(),
            sessionId: any(named: 'sessionId'),
            validateOutput: any(named: 'validateOutput'),
          ),
        ).thenAnswer((call) {
          sent = call.positionalArguments.single as String;
          dispatched.complete();
          return pending.future;
        });
        final container = ProviderContainer(
          overrides: [
            tagTranslationGlossaryProvider.overrideWith(
              (ref) => const FakeTagTranslationGlossary(),
            ),
            characterPromptNotifierProvider.overrideWith(_Characters.new),
            promptBlockLibraryNotifierProvider.overrideWith(_Library.new),
            promptAssistantServiceProvider.overrideWith((ref) => service),
            unifiedTagRepositoryProvider.overrideWith((ref) => _Tags()),
            localeNotifierProvider.overrideWith(() => _Locale(localeCode)),
          ],
        );
        addTearDown(container.dispose);
        final workspace = container.read(
          pillWorkspaceProvider(PillScopes.main).notifier,
        );
        workspace.insertTranslationAt(
          offset: 0,
          source: 'blue eyes',
          zh: '旧译文',
          needsReview: true,
        );
        const marker = '\uE000';
        final initial = container
            .read(pillWorkspaceProvider(PillScopes.main))
            .document
            .instances[marker]!
            .translation!;
        workspace.updateTranslation(
          marker,
          initial.copyWith(translationEdited: true),
        );
        final result = container
            .read(promptTranslationCoordinatorProvider)
            .retranslateSingle(PillScopes.main, marker);
        await dispatched.future;
        expect((jsonDecode(sent!) as Map)['target_language'], language);
        final term =
            ((jsonDecode(sent!) as Map)['glossary'] as List).single as Map;
        expect(term['tag'], 'blue_eyes');
        expect(term['zh'], '蓝眼睛');
        expect(term['definition'], '虹膜呈蓝色的眼睛。');
        await container
            .read(localeNotifierProvider.notifier)
            .setLocale(language == 'en' ? 'ja' : 'en');
        pending.complete(
          jsonEncode({
            'fields': [
              {
                'id': 'single',
                'groups': [
                  {
                    'ids': ['single:0'],
                    'zh': 'new reading',
                  },
                ],
              },
            ],
          }),
        );
        expect(await result, isTrue);
        final updated = container
            .read(pillWorkspaceProvider(PillScopes.main))
            .document
            .instances[marker]!
            .translation!;
        expect(updated.languageCode, language);
        expect(updated.source, initial.source);
        expect(updated.needsReview, isFalse);
        expect(updated.translationEdited, isFalse);

        // New batches also carry the selected UI language, independently of old
        // blocks; switching it does not silently relabel existing readings.
        workspace.setText('blue eyes');
        when(
          () => service.translatePromptGroup(
            any(),
            sessionId: any(named: 'sessionId'),
            validateOutput: any(named: 'validateOutput'),
          ),
        ).thenAnswer((call) async {
          sent = call.positionalArguments.single as String;
          return jsonEncode({
            'fields': [
              {
                'id': 'main',
                'groups': [
                  {
                    'ids': ['main:0'],
                    'zh': 'batch reading',
                  },
                ],
              },
            ],
          });
        });
        final nextLanguage = PromptTranslationLanguage.forLocale(
          container.read(localeNotifierProvider),
        ).code;
        await container
            .read(promptTranslationCoordinatorProvider)
            .translate(false);
        expect((jsonDecode(sent!) as Map)['target_language'], nextLanguage);
        expect(
          container
              .read(pillWorkspaceProvider(PillScopes.main))
              .document
              .instances
              .values
              .single
              .translation!
              .languageCode,
          nextLanguage,
        );
      },
    );
  }
  group('bilingual editor draft conversion', () {
    const request = PromptTranslationEditRequest(
      direction: PromptTranslationDirection.toSource,
      source: 'blue eyes',
      zh: '镜音铃，绿眼睛',
      baselineSource: 'blue eyes, smile',
      baselineZh: '蓝眼睛，微笑',
      selectedTerms: [
        PromptSelectedTerm(start: 0, text: '镜音铃', tag: 'kagamine_rin'),
      ],
    );
    ProviderContainer draftContainer(
      _TranslationService service, {
      UnifiedTagRepository? tags,
      _LocalTags? local,
    }) {
      final search = local ?? _LocalTags();
      if (local == null) {
        when(
          () => search.search(
            any(),
            locale: any(named: 'locale'),
            limit: any(named: 'limit'),
          ),
        ).thenAnswer((_) async => const []);
      }
      final container = ProviderContainer(
        overrides: [
          tagTranslationGlossaryProvider.overrideWith(
            (ref) => const FakeTagTranslationGlossary(),
          ),
          characterPromptNotifierProvider.overrideWith(_Characters.new),
          promptBlockLibraryNotifierProvider.overrideWith(_Library.new),
          promptAssistantServiceProvider.overrideWith((ref) => service),
          unifiedTagRepositoryProvider.overrideWith((ref) => tags ?? _Tags()),
          localTagExpansionServiceProvider.overrideWithValue(search),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test(
      'send current and reference text with picked terms; do not commit workspace',
      () async {
        final service = _TranslationService();
        String? sent;
        when(
          () => service.translatePromptEdit(
            any(),
            sessionId: any(named: 'sessionId'),
          ),
        ).thenAnswer((invocation) async {
          sent = invocation.positionalArguments.single as String;
          return '{"text":"kagamine rin, green eyes"}';
        });
        final container = draftContainer(service);
        final before = container
            .read(pillWorkspaceProvider(PillScopes.main))
            .document;
        final result = await container
            .read(promptTranslationCoordinatorProvider)
            .convertDraft(request, sessionId: 'draft');
        final json = jsonDecode(sent!) as Map;
        expect(json['original_zh'], '蓝眼睛，微笑');
        expect(json['current_zh'], '镜音铃，绿眼睛');
        expect(
          (json['glossary'] as List).first,
          containsPair('tag', 'kagamine_rin'),
        );
        expect((json['glossary'] as List).first, containsPair('zh', '镜音铃'));
        expect(
          (json['glossary'] as List).first,
          containsPair('definition', '名为镜音铃的虚拟歌手角色。'),
        );
        expect(result.text, 'kagamine rin, green eyes');
        expect(
          container.read(pillWorkspaceProvider(PillScopes.main)).document,
          before,
        );
        expect(container.read(promptTranslationBusyProvider), isFalse);
        verifyNever(
          () => service.translatePromptGroup(
            any(),
            sessionId: any(named: 'sessionId'),
            validateOutput: any(named: 'validateOutput'),
          ),
        );
      },
    );

    test(
      'optional local tag search failure keeps conversion available',
      () async {
        final service = _TranslationService();
        final local = _LocalTags();
        when(
          () => local.search(
            any(),
            locale: any(named: 'locale'),
            limit: any(named: 'limit'),
          ),
        ).thenThrow(StateError('dictionary unavailable'));
        when(
          () => service.translatePromptEdit(
            any(),
            sessionId: any(named: 'sessionId'),
          ),
        ).thenAnswer((_) async => '{"text":"green eyes"}');
        final container = draftContainer(service, local: local);
        expect(
          (await container
                  .read(promptTranslationCoordinatorProvider)
                  .convertDraft(request, sessionId: 'draft'))
              .text,
          'green eyes',
        );
      },
    );

    test(
      'editor annotates verified tags inside weights and groups without changing text',
      () async {
        final container = draftContainer(_TranslationService());
        final annotate = container.read(promptTranslationAnnotationProvider);
        const text = '{1.4::kagamine_rin::, blue eyes}, [kagamine rin]';
        final marks = await annotate(text, false);
        expect(
          marks
              .where((m) => m.iconId == 'character')
              .map((m) => text.substring(m.start, m.end)),
          ['kagamine_rin', 'kagamine rin'],
        );
        expect(await annotate('unknown_new_tag', false), isEmpty);
      },
    );

    test('closing during glossary lookup prevents an API request', () async {
      final service = _TranslationService();
      final tags = _PausedTags();
      final container = draftContainer(service, tags: tags);
      final coordinator = container.read(promptTranslationCoordinatorProvider);
      final pending = coordinator.convertDraft(request, sessionId: 'closed');
      coordinator.cancelDraft('closed');
      final failure = expectLater(pending, throwsStateError);
      tags.response.complete(const []);
      await failure;
      verifyNever(
        () => service.translatePromptEdit(
          any(),
          sessionId: any(named: 'sessionId'),
        ),
      );
    });

    test('canceling after API dispatch discards response', () async {
      final service = _TranslationService();
      final started = Completer<void>();
      final response = Completer<String>();
      when(
        () => service.translatePromptEdit(
          any(),
          sessionId: any(named: 'sessionId'),
        ),
      ).thenAnswer((_) {
        started.complete();
        return response.future;
      });
      final container = draftContainer(service);
      final coordinator = container.read(promptTranslationCoordinatorProvider);
      final pending = coordinator.convertDraft(request, sessionId: 'closed');
      await started.future;
      coordinator.cancelDraft('closed');
      final failure = expectLater(pending, throwsStateError);
      response.complete('{"text":"late"}');
      await failure;
    });
  });
  for (final edit in ['display', 'source', 'reading']) {
    test(
      'retranslation handles concurrent $edit changes without losing review state',
      () async {
        final response = Completer<String>();
        final service = _TranslationService();
        when(
          () => service.translatePromptGroup(
            any(),
            sessionId: any(named: 'sessionId'),
            validateOutput: any(named: 'validateOutput'),
          ),
        ).thenAnswer((_) => response.future);
        final container = ProviderContainer(
          overrides: [
            tagTranslationGlossaryProvider.overrideWith(
              (ref) => const FakeTagTranslationGlossary(),
            ),
            characterPromptNotifierProvider.overrideWith(_Characters.new),
            promptBlockLibraryNotifierProvider.overrideWith(_Library.new),
            promptAssistantServiceProvider.overrideWith((ref) => service),
            unifiedTagRepositoryProvider.overrideWith((ref) => _Tags()),
          ],
        );
        addTearDown(container.dispose);
        final lane = container.read(
          pillWorkspaceProvider(PillScopes.main).notifier,
        );
        lane.insertTranslationAt(
          offset: 0,
          source: 'blue eyes',
          zh: '旧译文',
          needsReview: true,
        );
        const marker = '\uE000';
        final initial = container
            .read(pillWorkspaceProvider(PillScopes.main))
            .document
            .instances[marker]!
            .translation!;
        final result = container
            .read(promptTranslationCoordinatorProvider)
            .retranslateSingle(PillScopes.main, marker);
        lane.updateTranslation(marker, switch (edit) {
          'display' => initial.copyWith(showOriginal: !initial.showOriginal),
          'source' => initial.copyWith(source: 'green eyes'),
          _ => initial.copyWith(zh: '手工润色'),
        });
        response.complete(
          jsonEncode({
            'fields': [
              {
                'id': 'single',
                'groups': [
                  {
                    'ids': ['single:0'],
                    'zh': '新译文',
                  },
                ],
              },
            ],
          }),
        );
        expect(await result, edit == 'display');
        final current = container
            .read(pillWorkspaceProvider(PillScopes.main))
            .document
            .instances[marker]!
            .translation!;
        expect(current.needsReview, edit != 'display');
        expect(
          current.zh,
          edit == 'display'
              ? '新译文'
              : edit == 'reading'
              ? '手工润色'
              : '旧译文',
        );
        expect(current.source, edit == 'source' ? 'green eyes' : 'blue eyes');
        expect(container.read(promptTranslationBusyProvider), isFalse);
      },
    );
  }

  test('failed retranslation retains the wrench state and source', () async {
    final service = _TranslationService();
    when(
      () => service.translatePromptGroup(
        any(),
        sessionId: any(named: 'sessionId'),
        validateOutput: any(named: 'validateOutput'),
      ),
    ).thenThrow(StateError('offline'));
    final container = ProviderContainer(
      overrides: [
        tagTranslationGlossaryProvider.overrideWith(
          (ref) => const FakeTagTranslationGlossary(),
        ),
        characterPromptNotifierProvider.overrideWith(_Characters.new),
        promptBlockLibraryNotifierProvider.overrideWith(_Library.new),
        promptAssistantServiceProvider.overrideWith((ref) => service),
        unifiedTagRepositoryProvider.overrideWith((ref) => _Tags()),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(pillWorkspaceProvider(PillScopes.main).notifier)
        .insertTranslationAt(
          offset: 0,
          source: 'blue eyes',
          zh: '旧译文',
          needsReview: true,
        );
    final before = container
        .read(pillWorkspaceProvider(PillScopes.main))
        .document;
    await expectLater(
      container
          .read(promptTranslationCoordinatorProvider)
          .retranslateSingle(PillScopes.main, '\uE000'),
      throwsStateError,
    );
    expect(
      container.read(pillWorkspaceProvider(PillScopes.main)).document,
      before,
    );
    expect(container.read(promptTranslationBusyProvider), isFalse);
  });

  test(
    'model proposal is marked only after local catalog verification',
    () async {
      final service = _TranslationService();
      final tags = _Tags();
      when(
        () => service.translatePromptGroup(
          any(),
          sessionId: any(named: 'sessionId'),
          validateOutput: any(named: 'validateOutput'),
        ),
      ).thenAnswer(
        (_) async => jsonEncode({
          'fields': [
            {
              'id': 'main',
              'groups': [
                {
                  'ids': ['main:0', 'main:1'],
                  'zh': '镜音铃，蓝眼睛',
                  'parts': [
                    {
                      'text': '镜音铃',
                      'tag': 'kagamine_rin',
                      'source_id': 'main:0',
                    },
                    {'text': '，'},
                    {'text': '蓝眼睛', 'tag': 'blue_eyes', 'source_id': 'main:1'},
                  ],
                },
              ],
            },
          ],
        }),
      );
      final container = ProviderContainer(
        overrides: [
          tagTranslationGlossaryProvider.overrideWith(
            (ref) => const FakeTagTranslationGlossary(),
          ),
          characterPromptNotifierProvider.overrideWith(_Characters.new),
          promptBlockLibraryNotifierProvider.overrideWith(_Library.new),
          promptAssistantServiceProvider.overrideWith((ref) => service),
          unifiedTagRepositoryProvider.overrideWith((ref) => tags),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(pillWorkspaceNotifierProvider.notifier)
          .setText('portrait of Rin Kagamine, blue eyes');

      final result = await container
          .read(promptTranslationCoordinatorProvider)
          .translate(false);
      expect(result.convertedFields, 1);
      final pill = container
          .read(pillWorkspaceNotifierProvider)
          .document
          .instances
          .values
          .single
          .translation!;
      expect(pill.source, 'portrait of Rin Kagamine, blue eyes');
      expect(pill.zh, '镜音铃，蓝眼睛');
      expect(pill.marks, [
        const TranslationTagMark(
          start: 0,
          end: 3,
          tag: 'kagamine_rin',
          iconId: 'character',
        ),
      ]);
      expect(
        tags.lookups.any((lookup) => lookup.contains('kagamine_rin')),
        isTrue,
      );
      final coordinator = container.read(promptTranslationCoordinatorProvider);
      final before = container.read(pillWorkspaceNotifierProvider).document;
      expect(coordinator.canUndoLast, isTrue);
      coordinator.clearTranslations(false);
      expect(coordinator.canUndoLast, isFalse);
      expect(coordinator.restoreTranslations(false), isTrue);
      expect(container.read(pillWorkspaceNotifierProvider).document, before);
      expect(coordinator.canUndoLast, isTrue);
      expect(coordinator.undoLast(), isTrue);
      expect(
        container.read(pillWorkspaceNotifierProvider).document.text,
        'portrait of Rin Kagamine, blue eyes',
      );
    },
  );

  test(
    'plain text conversion and restore include disabled roles on the selected side',
    () {
      final container = ProviderContainer(
        overrides: [
          tagTranslationGlossaryProvider.overrideWith(
            (ref) => const FakeTagTranslationGlossary(),
          ),
          characterPromptNotifierProvider.overrideWith(_Characters.new),
          promptBlockLibraryNotifierProvider.overrideWith(_Library.new),
        ],
      );
      addTearDown(container.dispose);
      for (final scope in [
        PillScopes.main,
        PillScopes.charPos('active'),
        PillScopes.charPos('disabled'),
      ]) {
        container
            .read(pillWorkspaceProvider(scope).notifier)
            .insertTranslationAt(offset: 0, source: '$scope text', zh: '译文');
      }
      container
          .read(pillWorkspaceProvider(PillScopes.negative).notifier)
          .insertTranslationAt(offset: 0, source: 'negative text', zh: '负面');

      final coordinator = container.read(promptTranslationCoordinatorProvider);
      final before = {
        for (final scope in [
          PillScopes.main,
          PillScopes.charPos('active'),
          PillScopes.charPos('disabled'),
        ])
          scope: container.read(pillWorkspaceProvider(scope)).document,
      };
      expect(coordinator.hasAnyTranslations(false), isTrue);
      expect(coordinator.canRestoreTranslations(false), isFalse);
      expect(coordinator.clearTranslations(false), 3);
      for (final scope in [
        PillScopes.main,
        PillScopes.charPos('active'),
        PillScopes.charPos('disabled'),
      ]) {
        final state = container.read(pillWorkspaceProvider(scope));
        expect(state.document.text, '$scope text');
        expect(state.document.instances, isEmpty);
      }
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.negative))
            .document
            .instances
            .length,
        1,
      );
      expect(coordinator.hasAnyTranslations(false), isFalse);
      expect(coordinator.canRestoreTranslations(false), isTrue);
      expect(coordinator.restoreTranslations(false), isTrue);
      for (final entry in before.entries) {
        expect(
          container.read(pillWorkspaceProvider(entry.key)).document,
          entry.value,
        );
      }
      expect(coordinator.canRestoreTranslations(false), isFalse);
      expect(coordinator.clearTranslations(false), 3);
      expect(coordinator.restoreTranslations(false), isTrue);
      expect(coordinator.clearTranslations(false), 3);
      final main = container.read(
        pillWorkspaceProvider(PillScopes.main).notifier,
      );
      main.setText('\uE000');
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.main))
            .document
            .instances,
        isEmpty,
      );
    },
  );

  test(
    'restore preserves repeated blocks, tag marks, display and library blocks',
    () {
      final container = _testContainer();
      final main = container.read(
        pillWorkspaceProvider(PillScopes.main).notifier,
      );
      const translation = TranslationPill(
        source: '1.2::blue eyes::',
        zh: '1.2::蓝眼睛::',
        showOriginal: true,
        needsReview: true,
        marks: [
          TranslationTagMark(
            start: 5,
            end: 8,
            tag: 'blue_eyes',
            iconId: 'general',
          ),
        ],
      );
      const before = PillDocument(
        text: 'prefix, \uE000, \uE001, \uE000',
        instances: {
          '\uE000': PillInstance(blockId: '', translation: translation),
          '\uE001': PillInstance(blockId: 'library-block', locked: true),
        },
      );
      expect(main.replaceIfCurrent(PillDocument.empty(), before), isTrue);
      final projection = container
          .read(pillWorkspaceNotifierProvider)
          .projection;
      final coordinator = container.read(promptTranslationCoordinatorProvider);

      expect(coordinator.clearTranslations(false), 1);
      final plain = container.read(pillWorkspaceNotifierProvider);
      expect(
        plain.document.text,
        'prefix, 1.2::blue eyes::, \uE001, 1.2::blue eyes::',
      );
      expect(plain.document.instances, {'\uE001': before.instances['\uE001']});
      expect(plain.projection, projection);
      expect(coordinator.restoreTranslations(false), isTrue);
      expect(container.read(pillWorkspaceNotifierProvider).document, before);
      expect(
        container.read(pillWorkspaceNotifierProvider).projection,
        projection,
      );
    },
  );

  test('positive and negative plain text undo histories stay independent', () {
    final container = _testContainer();
    for (final scope in [PillScopes.main, PillScopes.negative]) {
      container
          .read(pillWorkspaceProvider(scope).notifier)
          .insertTranslationAt(offset: 0, source: '$scope original', zh: '译文');
    }
    final coordinator = container.read(promptTranslationCoordinatorProvider);
    expect(coordinator.clearTranslations(false), 1);
    expect(coordinator.clearTranslations(true), 1);
    expect(coordinator.canRestoreTranslations(false), isTrue);
    expect(coordinator.canRestoreTranslations(true), isTrue);
    expect(coordinator.restoreTranslations(false), isTrue);
    expect(coordinator.hasAnyTranslations(false), isTrue);
    expect(coordinator.hasAnyTranslations(true), isFalse);
    expect(coordinator.canRestoreTranslations(true), isTrue);
    expect(coordinator.restoreTranslations(true), isTrue);
    expect(coordinator.hasAnyTranslations(true), isTrue);
  });

  test(
    'restore skips newer edits and removed roles but restores untouched fields',
    () {
      final container = _testContainer();
      for (final scope in [
        PillScopes.main,
        PillScopes.charPos('active'),
        PillScopes.charPos('disabled'),
      ]) {
        container
            .read(pillWorkspaceProvider(scope).notifier)
            .insertTranslationAt(
              offset: 0,
              source: '$scope original',
              zh: '译文',
            );
      }
      final coordinator = container.read(promptTranslationCoordinatorProvider);
      coordinator.clearTranslations(false);
      container
          .read(pillWorkspaceNotifierProvider.notifier)
          .setText('new edit');
      (container.read(characterPromptNotifierProvider.notifier) as _Characters)
          .removeForTest('active');

      expect(coordinator.canRestoreTranslations(false), isTrue);
      expect(coordinator.restoreTranslations(false), isTrue);
      expect(
        container.read(pillWorkspaceNotifierProvider).document.text,
        'new edit',
      );
      expect(
        container.read(pillWorkspaceNotifierProvider).document.instances,
        isEmpty,
      );
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.charPos('active')))
            .document
            .instances,
        isEmpty,
      );
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.charPos('disabled')))
            .document
            .instances
            .length,
        1,
      );
      expect(coordinator.canRestoreTranslations(false), isFalse);
    },
  );

  test(
    'busy translation blocks conversion and restoration without losing undo',
    () {
      final container = _testContainer();
      container
          .read(pillWorkspaceNotifierProvider.notifier)
          .insertTranslationAt(offset: 0, source: 'blue eyes', zh: '蓝眼睛');
      final coordinator = container.read(promptTranslationCoordinatorProvider);
      container.read(promptTranslationBusyProvider.notifier).state = true;
      expect(coordinator.clearTranslations(false), 0);
      expect(coordinator.hasAnyTranslations(false), isTrue);
      container.read(promptTranslationBusyProvider.notifier).state = false;
      expect(coordinator.clearTranslations(false), 1);
      container.read(promptTranslationBusyProvider.notifier).state = true;
      expect(coordinator.restoreTranslations(false), isFalse);
      expect(coordinator.canRestoreTranslations(false), isTrue);
      container.read(promptTranslationBusyProvider.notifier).state = false;
      expect(coordinator.restoreTranslations(false), isTrue);
    },
  );
}

ProviderContainer _testContainer() {
  final container = ProviderContainer(
    overrides: [
      tagTranslationGlossaryProvider.overrideWith(
        (ref) => const FakeTagTranslationGlossary(),
      ),
      characterPromptNotifierProvider.overrideWith(_Characters.new),
      promptBlockLibraryNotifierProvider.overrideWith(_Library.new),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

class _TranslationService extends Mock implements PromptAssistantService {}

class _Locale extends LocaleNotifier {
  _Locale(this.code);
  final String code;
  @override
  Locale build() => code == 'zh_TW' ? const Locale('zh', 'TW') : Locale(code);
  @override
  Future<void> setLocale(String languageCode) async =>
      state = Locale(languageCode);
}

class _LocalTags extends Mock implements LocalTagExpansionService {}

class _PausedTags extends _Tags {
  final response = Completer<List<CompletionCandidate>>();
  @override
  Future<List<CompletionCandidate>> byNames(Iterable<String> names) =>
      response.future;
}

class _Tags extends UnifiedTagRepository {
  _Tags()
    : super(
        catalog: TagCatalogRepository(),
        runtime: () async => throw StateError('not used'),
      );

  final List<Set<String>> lookups = [];

  @override
  Future<List<CompletionCandidate>> byNames(Iterable<String> names) async {
    final lookup = names.toSet();
    lookups.add(lookup);
    return [
      for (final (name, category) in [
        ('blue_eyes', TagCategory.general),
        ('kagamine_rin', TagCategory.character),
      ])
        if (lookup.contains(name))
          CompletionCandidate(
            canonicalTag: name,
            category: category,
            postCount: 1,
            matchKind: CompletionMatchKind.englishExact,
            sources: const {CompletionSourceKind.base},
          ),
    ];
  }
}

class _Characters extends CharacterPromptNotifier {
  void removeForTest(String id) => state = state.removeCharacter(id);

  @override
  CharacterPromptConfig build() => const CharacterPromptConfig(
    characters: [
      CharacterPrompt(id: 'active'),
      CharacterPrompt(id: 'disabled', enabled: false),
    ],
  );
}

class _Library extends PromptBlockLibraryNotifier {
  @override
  Future<PromptBlockLibraryState> build() async =>
      PromptBlockLibraryState(blocks: [], folders: []);
}
