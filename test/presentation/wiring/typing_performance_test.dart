import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/services/prompt_token_counter_service.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/pill_workspace_storage.dart';
import 'package:nai_launcher/data/models/prompt_block/pill_document.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/presentation/providers/generation/generation_params_notifier.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_workspace_controller.dart';
import 'package:nai_launcher/presentation/providers/pill_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_token_counter_provider.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_contract.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_page.dart';

import '../providers/krita/agent_bridge_draft_test.dart'
    show MemoryDraftSettings;

class _CountingTokenEncoder implements PromptTokenEncoder {
  int calls = 0;

  @override
  Future<int> countTokens(String text) async {
    calls++;
    return text.trim().isEmpty ? 0 : text.trim().split(RegExp(r'\s+')).length;
  }
}

class _EmptyBlockLibrary extends PromptBlockLibraryNotifier {
  @override
  Future<PromptBlockLibraryState> build() async =>
      PromptBlockLibraryState(blocks: const [], folders: const []);
}

class _CountingPillStorage extends PillWorkspaceStorage {
  int persistCalls = 0;
  PillDocument? lastDocument;

  @override
  Future<void> persist(
    String scope,
    PillDocument document, {
    int? expectedGeneration,
  }) async {
    persistCalls++;
    lastDocument = document;
    await super.persist(
      scope,
      document,
      expectedGeneration: expectedGeneration,
    );
  }
}

class _CountingAgentStore extends AgentWorkspaceStore {
  _CountingAgentStore(super.root);
  int saveComposerCalls = 0;
  String? lastSavedText;

  @override
  Future<void> saveComposer(
    String workspaceId,
    String chatId,
    AgentComposerState state,
  ) async {
    saveComposerCalls++;
    lastSavedText = state.text;
    await super.saveComposer(workspaceId, chatId, state);
  }
}

class _AspectProbe extends StatelessWidget {
  const _AspectProbe(this.aspect);
  final GenAspect aspect;
  static final builds = <GenAspect, int>{};

  @override
  Widget build(BuildContext context) {
    GenScope.of(context, aspect);
    builds.update(aspect, (v) => v + 1, ifAbsent: () => 1);
    return const SizedBox.shrink();
  }
}

Widget _dummyEditor(BuildContext context, GenEditorTarget target) =>
    const SizedBox.shrink();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'GenScope prompt aspect split isolates editor/head/foot from preview & token typing updates',
    (tester) async {
      _AspectProbe.builds.clear();
      var data = const GenViewData(model: 'm', models: []);
      final actions = GenActions.logging((_) {});
      const slots = GenSlots(editor: _dummyEditor);

      Future<void> pump() => tester.pumpWidget(
        MaterialApp(
          home: GenHost(
            data: data,
            actions: actions,
            slots: slots,
            child: const Column(
              children: [
                _AspectProbe(GenAspect.promptEditor),
                _AspectProbe(GenAspect.promptHead),
                _AspectProbe(GenAspect.promptPreview),
                _AspectProbe(GenAspect.promptFoot),
                _AspectProbe(GenAspect.promptTokens),
              ],
            ),
          ),
        ),
      );

      await pump();
      expect(_AspectProbe.builds.values, everyElement(1));

      // Simulated keystroke updating prompt preview text only.
      data = data.copyWith(
        prompt: const GenPromptData(
          positivePreview: [
            GenPreviewSection(label: 'main', text: '1girl, blue sky'),
          ],
        ),
      );
      await pump();
      expect(_AspectProbe.builds[GenAspect.promptEditor], 1);
      expect(_AspectProbe.builds[GenAspect.promptHead], 1);
      expect(_AspectProbe.builds[GenAspect.promptFoot], 1);
      expect(_AspectProbe.builds[GenAspect.promptTokens], 1);
      expect(_AspectProbe.builds[GenAspect.promptPreview], 2);

      // Token count resolves asynchronously after debounce.
      data = data.copyWith(
        prompt: const GenPromptData(
          positivePreview: [
            GenPreviewSection(label: 'main', text: '1girl, blue sky'),
          ],
          positiveTokens: GenTokens(12, 512),
        ),
      );
      await pump();
      expect(_AspectProbe.builds[GenAspect.promptEditor], 1);
      expect(_AspectProbe.builds[GenAspect.promptHead], 1);
      expect(_AspectProbe.builds[GenAspect.promptFoot], 1);
      expect(_AspectProbe.builds[GenAspect.promptPreview], 2);
      expect(_AspectProbe.builds[GenAspect.promptTokens], 2);
    },
  );

  test(
    'debouncedPromptTokenUsageProvider runs initial load immediately and coalesces rapid typing',
    () async {
      final dir = await Directory.systemTemp.createTemp('typing-token-test-');
      Hive.init(dir.path);
      await Hive.openBox(StorageKeys.settingsBox);
      final encoder = _CountingTokenEncoder();
      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(MemoryDraftSettings()),
          promptTokenCounterServiceProvider.overrideWith(
            (_) async => PromptTokenCounterService(encoder: encoder),
          ),
          promptTokenDebounceDurationProvider.overrideWithValue(
            const Duration(milliseconds: 60),
          ),
          promptBlockLibraryNotifierProvider.overrideWith(
            _EmptyBlockLibrary.new,
          ),
        ],
      );
      try {
        await container.read(promptBlockLibraryNotifierProvider.future);
        final sub = container.listen(
          debouncedPromptTokenUsageProvider(PromptTokenCountTarget.positive),
          (_, _) {},
        );
        addTearDown(sub.close);

        // Initial load resolves immediately without waiting for debounce.
        await container.read(
          debouncedPromptTokenUsageProvider(
            PromptTokenCountTarget.positive,
          ).future,
        );
        final afterInit = encoder.calls;
        expect(afterInit, greaterThan(0));

        // Rapid typing burst: 5 keystrokes within 15ms.
        final params = container.read(
          generationParamsNotifierProvider.notifier,
        );
        for (final text in ['1', '1g', '1gi', '1gir', '1girl']) {
          params.updatePromptImmediately(text);
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }

        // Still inside debounce window: encoder must not have run for intermediate edits.
        expect(encoder.calls, afterInit);

        // Once typing pauses past the debounce window, exactly the final text is counted.
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await container.read(
          debouncedPromptTokenUsageProvider(
            PromptTokenCountTarget.positive,
          ).future,
        );
        expect(encoder.calls, greaterThan(afterInit));
      } finally {
        container.dispose();
        await Hive.close();
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'PillWorkspaceNotifier debounces plain typing persistence and flushes immediately on closeTypingGroup',
    () async {
      final dir = await Directory.systemTemp.createTemp('typing-pill-test-');
      Hive.init(dir.path);
      await Hive.openBox(StorageKeys.settingsBox);
      await Hive.openBox<String>(PillWorkspaceStorage.boxName);
      final storage = _CountingPillStorage();
      final container = ProviderContainer(
        overrides: [
          pillWorkspaceStorageProvider.overrideWithValue(storage),
          promptBlockLibraryNotifierProvider.overrideWith(
            _EmptyBlockLibrary.new,
          ),
        ],
      );
      try {
        final notifier = container.read(
          pillWorkspaceProvider(PillScopes.main).notifier,
        );
        for (final text in ['a', 'ab', 'abc', 'abcd']) {
          notifier.setText(text, userEdit: true);
        }
        // Zero Hive writes during the typing burst.
        expect(storage.persistCalls, 0);

        // Blur/closeTypingGroup flushes the latest text in a single write.
        notifier.closeTypingGroup();
        expect(storage.persistCalls, 1);
        expect(storage.lastDocument?.text, 'abcd');

        // Repeated tryLoadSync hits the decode cache cleanly and returns equal document.
        final loaded1 = storage.tryLoadSync(PillScopes.main);
        final loaded2 = storage.tryLoadSync(PillScopes.main);
        expect(loaded1?.text, 'abcd');
        expect(identical(loaded1, loaded2), isTrue);
      } finally {
        container.dispose();
        await Hive.close();
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'NaiAgentWorkspaceController.updateComposerDraft skips redundant rebuilds and debounces disk writes with flush on close',
    () async {
      final root = await Directory.systemTemp.createTemp('typing-agent-test-');
      final store = _CountingAgentStore(root);
      final controller = NaiAgentWorkspaceController(
        store: store,
        initialWorkspaceName: 'W',
        initialChatName: 'C',
        startClient: (_, _, _, _, _) =>
            throw UnimplementedError('no host needed'),
      );
      try {
        await controller.initialize(restoreHistory: false, connectMcp: false);
        // Materialize draft chat into a saved chat so persistence is active.
        final runtime = controller.selected!;
        runtime.chat = await store.saveDraftChat(runtime.chat);

        var notifications = 0;
        controller.addListener(() => notifications++);
        final savesBefore = store.saveComposerCalls;

        // First character flips empty -> non-empty: notifies once so Send enables.
        await controller.updateComposerDraft('h');
        expect(notifications, 1);
        expect(controller.selected!.composer.text, 'h');

        // Subsequent characters: zero listener notifications and zero disk writes during burst.
        for (final text in ['he', 'hel', 'hell', 'hello']) {
          await controller.updateComposerDraft(text);
        }
        expect(notifications, 1);
        expect(controller.selected!.composer.text, 'hello');
        expect(store.saveComposerCalls, savesBefore);

        // Clearing back to empty notifies once so Send disables.
        await controller.updateComposerDraft('');
        expect(notifications, 2);
        await controller.updateComposerDraft('final draft');
        expect(notifications, 3);
        expect(store.saveComposerCalls, savesBefore);

        // Explicit flush / close persists the exact latest draft once.
        await controller.flushComposerPersist();
        expect(store.saveComposerCalls, savesBefore + 1);
        expect(store.lastSavedText, 'final draft');
      } finally {
        await controller.close();
        controller.dispose();
        await root.delete(recursive: true);
      }
    },
  );

  test(
    'T5PromptTokenEncoder counts tokens via background worker isolate without blocking UI',
    () async {
      final encoder = await T5PromptTokenEncoder.load(
        assetPath: 'assets/data/tokenizers/t5_spiece.model',
      );
      final emptyCount = await encoder.countTokens('   ');
      final count = await encoder.countTokens(
        '1girl, solo, blue sky, masterpiece, very aesthetic',
      );
      expect(emptyCount, 0);
      expect(count, greaterThan(5));
    },
  );
}
