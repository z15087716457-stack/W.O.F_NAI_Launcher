import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/core/nai_agent/pi_host_client.dart';
import 'package:nai_launcher/core/nai_agent/vision_access.dart';
import 'package:nai_launcher/core/storage/secure_storage_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_text_generation_api_service.dart';
import 'package:nai_launcher/data/models/settings/proxy_settings.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/models/writing_studio/writing_studio_models.dart';
import 'package:nai_launcher/data/providers/proxy_settings_provider.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/data/services/writing_studio_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/prompt_assistant_models.dart';
import 'package:nai_launcher/presentation/prompt_assistant/providers/prompt_assistant_config_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_chatgpt_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_questions.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_session_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_text_agent_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/text_scene_forge_session_provider.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_gm_tools.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_pi_bridge.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';
import 'package:nai_launcher/presentation/providers/writing_studio/writing_archivist_service.dart';
import 'package:nai_launcher/presentation/providers/writing_studio/writing_archivist_session_provider.dart';
import 'package:nai_launcher/presentation/providers/writing_studio/writing_studio_provider.dart';
import 'package:nai_launcher/presentation/themes/app_theme.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_view.dart';
import 'package:nai_launcher/presentation/ui/writing_studio/writing_tool_summary.dart';
import 'package:path/path.dart' as p;

import '../../../helpers/agent_test_node.dart';
import '../../../helpers/studio_capture_fonts.dart';

class _MockPiHostClient extends Mock implements PiHostClient {}

class _MemorySecureStorage extends SecureStorageService {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

class _FakeArchivistService extends WritingArchivistService {
  _FakeArchivistService(Directory root)
    : super(
        storage: WritingStudioService(dataRoot: root),
        textAgentStore: AgentWorkspaceStore(root),
        runtimePaths: const NaiAgentRuntimePaths(
          node: 'node',
          host: 'host.mjs',
        ),
        sessionStarter: _unusedStarter,
        readProject: (_) => null,
        resolveArchivistModel: (_) => ('', '', null),
        saveArchivistSessionFile: (_, _, _) async {},
        recordAuditSession: (_, _) async {},
        onWorkspaceFilesMutated: () {},
      );

  static Future<PiHostClient> _unusedStarter({
    required String providerId,
    required String modelId,
    required String workspaceId,
    String? chatId,
    required Directory workspace,
    required Directory data,
    required String nodeExecutable,
    required String hostScript,
    required String systemPrompt,
    Directory? sessionDirectory,
    File? sessionFile,
    String? sessionName,
    int? maxRequestsPerRun,
    String? reasoningEffort,
    String? permissionMode,
    String? cacheWarming,
    bool? nextSuggestion,
    bool? keepThinkingHistory,
    bool? autoCompactionEnabled,
    int? compactionKeepRecentTokens,
    Map<String, dynamic>? extraBodyOverrides,
    String agentProfile = 'image',
    NaiAgentToolExecutor? executeDomainTool,
    List<String>? domainToolNames,
    NaiAgentToolExecutor? executeExtraTool,
    List<String>? extraToolNames,
    List<String>? extensionPaths,
    Map<String, dynamic>? mcp,
    Map<String, dynamic>? skills,
    Map<String, dynamic>? prompts,
    Map<String, dynamic>? packages,
  }) => throw UnimplementedError();
}

class _FakeConfigNotifier extends StateNotifier<PromptAssistantConfigState>
    implements PromptAssistantConfigNotifier {
  _FakeConfigNotifier()
    : super(
        PromptAssistantConfigState.defaults().copyWith(
          providers: const [
            ProviderConfig(
              id: 'prov_test',
              name: 'Test Provider',
              baseUrl: 'http://localhost:1/v1',
            ),
          ],
          models: const [
            ModelConfig(
              providerId: 'prov_test',
              name: 'mock-model',
              displayName: 'Mock Model',
              supportsTools: true,
            ),
          ],
        ),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoopProxyNotifier extends ProxySettingsNotifier {
  @override
  ProxySettings build() => const ProxySettings(enabled: false);
}

class _FakePiBridge implements TextStoryPiEngineBridge {
  final List<(String storyId, int retryId)> retryNowCalls = [];
  int abortCalls = 0;
  Future<TextStoryPiTurnResult> Function(
    void Function(TextStoryPiTurnEvent) onEvent,
  )?
  onRunTurn;

  @override
  Future<TextStoryPiTurnResult> runTurn({
    required TextStory story,
    required TextModelOption model,
    required List<TextLorebookEntry> availableLorebooks,
    required String userInputText,
    required bool isOpeningSeed,
    TextPersona? persona,
    List<TextPersona> mountedCast = const [],
    String? steeringInstruction,
    bool isOocChat = false,
    TextComposerMode? inputMode,
    TextProactiveTurnTrigger? proactiveTrigger,
    List<TextInvokedActionRef> invokedActions = const [],
    List<TextDiscardedActionRef> discardedActions = const [],
    TextRollCheckResult? rollResultTrigger,
    List<String> pendingEdits = const [],
    bool branchBeforeRun = false,
    String? branchParentEntryId,
    required void Function(TextStoryPiTurnEvent event) onEvent,
  }) => onRunTurn!(onEvent);

  @override
  Future<void> abort(String storyId) async {
    abortCalls++;
  }

  @override
  Future<void> retryNow(String storyId, int retryId) async {
    retryNowCalls.add((storyId, retryId));
  }

  @override
  Future<void> branchTo({
    required TextStory story,
    required TextModelOption model,
    required String? entryId,
  }) async {}

  @override
  Future<TextStoryPiCompactionResult> compact({
    required TextStory story,
    required TextModelOption model,
    String? instructions,
  }) async => const TextStoryPiCompactionResult(entryId: 'c1', summary: 'ok');

  @override
  Future<({String entryId, String? parentEntryId})> updateCompaction({
    required TextStory story,
    required TextModelOption model,
    required String compactionEntryId,
    required String summary,
  }) async => (entryId: compactionEntryId, parentEntryId: null);

  @override
  Future<void> syncOptions({
    required TextStory story,
    required TextModelOption model,
    TextPersona? persona,
  }) async {}

  @override
  Future<void> closeStorySession(String storyId) async {}

  @override
  Future<void> dispose() async {}
}

class _TestRuntimePaths extends NaiAgentRuntimePaths {
  _TestRuntimePaths() : super(node: 'node', host: 'host.mjs');

  @override
  Future<void> check() async {}
}

_MockPiHostClient _buildMockClient(
  StreamController<Map<String, dynamic>> events, {
  Future<Map<String, dynamic>> Function()? onPrompt,
}) {
  final client = _MockPiHostClient();
  when(() => client.isClosed).thenReturn(false);
  when(() => client.whenClosed).thenAnswer((_) => Completer<void>().future);
  when(() => client.visionAccess).thenReturn(const NaiAgentVisionAccess());
  when(() => client.initialState).thenReturn({
    'model': {'vision': false},
    'messages': const <Object>[],
    'historyMessages': const <Object>[],
    'entries': const <Object>[],
    'userMessages': const <Object>[],
  });
  when(() => client.events).thenAnswer((_) => events.stream);
  when(() => client.close()).thenAnswer((_) async {});
  when(() => client.abort()).thenAnswer((_) async {});
  when(() => client.retryNow(any())).thenAnswer((_) async {});
  when(
    () => client.prompt(
      any(),
      images: any(named: 'images'),
      steer: any(named: 'steer'),
      queueId: any(named: 'queueId'),
    ),
  ).thenAnswer(
    (_) =>
        onPrompt?.call() ??
        Future.value({
          'messages': const <Object>[],
          'historyMessages': const <Object>[],
        }),
  );
  return client;
}

void main() {
  setUpAll(loadStudioCaptureFonts);

  test(
    'TextSceneForgeSessionController tracks retryProgress, retryNow and delta/stop clearing',
    () async {
      final root = await Directory.systemTemp.createTemp('forge-retry-test-');
      final storage = TextStudioStorageService(
        rootDirProvider: () async => root,
      );
      addTearDown(() async {
        await storage.flush();
        if (await root.exists()) await root.delete(recursive: true);
      });
      final textStore = AgentWorkspaceStore(
        Directory(p.join(root.path, 'agent')),
      );
      final events = StreamController<Map<String, dynamic>>.broadcast(
        sync: true,
      );
      addTearDown(events.close);

      final promptEntered = Completer<void>();
      final promptGate = Completer<Map<String, dynamic>>();
      final client = _buildMockClient(
        events,
        onPrompt: () {
          if (!promptEntered.isCompleted) promptEntered.complete();
          return promptGate.future;
        },
      );
      final now = DateTime(2026, 12, 21, 14);
      final story = TextStory(
        id: 'story_1',
        title: '雾港',
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        providerId: 'prov_test',
        modelId: 'mock-model',
        createdAt: now,
        updatedAt: now,
      );
      final ctrl = TextSceneForgeSessionController(
        storage: storage,
        textAgentStore: textStore,
        runtimePaths: _TestRuntimePaths(),
        sessionStarter:
            ({
              required providerId,
              required modelId,
              required workspaceId,
              chatId,
              required workspace,
              required data,
              required nodeExecutable,
              required hostScript,
              required systemPrompt,
              sessionDirectory,
              sessionFile,
              sessionName,
              maxRequestsPerRun,
              reasoningEffort,
              permissionMode,
              cacheWarming,
              nextSuggestion,
              keepThinkingHistory,
              autoCompactionEnabled,
              compactionKeepRecentTokens,
              extraBodyOverrides,
              agentProfile = 'image',
              executeDomainTool,
              domainToolNames,
              executeExtraTool,
              extraToolNames,
              extensionPaths,
              mcp,
              skills,
              prompts,
              packages,
            }) async => client,
        readStory: (id) => id == story.id ? story : null,
        resolveForgeModel: (_) => const TextModelOption(
          modelId: 'mock-model',
          displayName: 'Mock',
          badge: 'Test',
          subtitle: 'http://localhost',
          providerId: 'prov_test',
          isOfficialNai: false,
        ),
        upsertBoardCard: (_, _, {position, afterId}) {},
        removeBoardCard: (_, _) => true,
        reorderBoardCards: (_, _) {},
        setBoardAgentSessionFile: (_, _) {},
        readFallbackModel: () => ('prov_test', 'mock-model'),
      );
      addTearDown(ctrl.dispose);

      await ctrl.openTarget(
        const TextSceneForgeTarget(storyId: 'story_1', storyTitle: '雾港'),
      );
      final sending = ctrl.send(overrideText: '升级面板');
      await promptEntered.future;

      events.add({
        'type': 'event',
        'event': {
          'type': 'auto_retry_start',
          'attempt': 2,
          'maxAttempts': 5,
          'retryId': 9,
          'delayMs': 2000,
        },
      });
      expect(ctrl.runtime!.retryProgress, (attempt: 2, limit: 5, waitId: 9));
      await ctrl.retryNow(8);
      verifyNever(() => client.retryNow(any()));

      await ctrl.retryNow(9);
      expect(ctrl.runtime!.retryProgress, (attempt: 2, limit: 5, waitId: null));
      await ctrl.retryNow(9);
      verify(() => client.retryNow(9)).called(1);

      events.add({
        'type': 'event',
        'event': {
          'type': 'auto_retry_start',
          'attempt': 3,
          'maxAttempts': 5,
          'retryId': 10,
          'delayMs': 4000,
        },
      });
      events.add({
        'type': 'event',
        'event': {'type': 'retry_wait_end', 'retryId': 10},
      });
      expect(ctrl.runtime!.retryProgress, (attempt: 3, limit: 5, waitId: null));

      events.add({
        'type': 'event',
        'event': {
          'type': 'message_update',
          'message': {'role': 'assistant', 'timestamp': 1, 'content': const []},
          'assistantMessageEvent': {'type': 'text_delta', 'delta': 'ok'},
        },
      });
      expect(ctrl.runtime!.retryProgress, isNull);

      events.add({
        'type': 'event',
        'event': {
          'type': 'auto_retry_start',
          'attempt': 4,
          'maxAttempts': 5,
          'retryId': 11,
        },
      });
      expect(await ctrl.stop(), isTrue);
      expect(ctrl.runtime!.retryProgress, isNull);
      verify(() => client.abort()).called(1);

      promptGate.complete({'messages': const <Object>[]});
      await sending;
      expect(ctrl.runtime!.retryProgress, isNull);
    },
  );

  test(
    'WritingArchivistSessionController tracks retryProgress, retryNow and stop clearing',
    () async {
      final root = await Directory.systemTemp.createTemp('archivist-retry-');
      addTearDown(() => root.delete(recursive: true));
      final storage = WritingStudioService(dataRoot: root);
      final project = await storage.createProject(
        name: '山海志',
        kind: WritingProjectKind.singleBook,
      );
      final textStore = AgentWorkspaceStore(
        Directory(p.join(root.path, 'agent')),
      );
      final events = StreamController<Map<String, dynamic>>.broadcast(
        sync: true,
      );
      addTearDown(events.close);

      final promptEntered = Completer<void>();
      final promptGate = Completer<Map<String, dynamic>>();
      final client = _buildMockClient(
        events,
        onPrompt: () {
          if (!promptEntered.isCompleted) promptEntered.complete();
          return promptGate.future;
        },
      );
      final archivistSvc = _FakeArchivistService(root);
      addTearDown(archivistSvc.dispose);

      final ctrl = WritingArchivistSessionController(
        storage: storage,
        archivistService: archivistSvc,
        textAgentStore: textStore,
        runtimePaths: _TestRuntimePaths(),
        sessionStarter:
            ({
              required providerId,
              required modelId,
              required workspaceId,
              chatId,
              required workspace,
              required data,
              required nodeExecutable,
              required hostScript,
              required systemPrompt,
              sessionDirectory,
              sessionFile,
              sessionName,
              maxRequestsPerRun,
              reasoningEffort,
              permissionMode,
              cacheWarming,
              nextSuggestion,
              keepThinkingHistory,
              autoCompactionEnabled,
              compactionKeepRecentTokens,
              extraBodyOverrides,
              agentProfile = 'image',
              executeDomainTool,
              domainToolNames,
              executeExtraTool,
              extraToolNames,
              extensionPaths,
              mcp,
              skills,
              prompts,
              packages,
            }) async => client,
        readProject: (id) => id == project.id ? project : null,
        resolveArchivistModel: (_) => ('prov_test', 'mock-model', 'low'),
        saveArchivistSessionFile: (_, _, _) async {},
        onSyncModelToProject: (_, _) async {},
        onSyncEffortToProject: (_) async {},
      );
      addTearDown(ctrl.dispose);

      await ctrl.openTarget(
        WritingArchivistTarget(
          projectId: project.id,
          projectName: project.name,
          world: project.name,
          rootPath: project.rootPath,
        ),
      );
      final sending = ctrl.send(overrideText: '查证第一章时间线');
      await promptEntered.future;

      events.add({
        'type': 'event',
        'event': {
          'type': 'auto_retry_start',
          'attempt': 1,
          'maxAttempts': 5,
          'retryId': 4,
          'delayMs': 1000,
        },
      });
      expect(ctrl.runtime!.retryProgress, (attempt: 1, limit: 5, waitId: 4));
      await ctrl.retryNow(4);
      expect(ctrl.runtime!.retryProgress, (attempt: 1, limit: 5, waitId: null));
      verify(() => client.retryNow(4)).called(1);

      events.add({
        'type': 'event',
        'event': {
          'type': 'auto_retry_start',
          'attempt': 2,
          'maxAttempts': 5,
          'retryId': 5,
        },
      });
      events.add({
        'type': 'event',
        'event': {
          'type': 'tool_execution_start',
          'toolCallId': 'tc_1',
          'toolName': 'novel_status',
        },
      });
      expect(ctrl.runtime!.retryProgress, isNull);

      promptGate.complete({'messages': const <Object>[]});
      await sending;
      expect(ctrl.runtime!.retryProgress, isNull);

      // Compaction runs with compacting=true, running=false; retryNow & cleanup must still work.
      final compactEntered = Completer<void>();
      final compactGate = Completer<Map<String, dynamic>>();
      when(() => client.compact(any())).thenAnswer((_) {
        if (!compactEntered.isCompleted) compactEntered.complete();
        return compactGate.future;
      });
      final compacting = ctrl.compact();
      await compactEntered.future;
      events.add({
        'type': 'event',
        'event': {
          'type': 'auto_retry_start',
          'attempt': 1,
          'maxAttempts': 5,
          'retryId': 6,
        },
      });
      expect(ctrl.runtime!.retryProgress, (attempt: 1, limit: 5, waitId: 6));
      await ctrl.retryNow(6);
      verify(() => client.retryNow(6)).called(1);
      expect(ctrl.runtime!.retryProgress, (attempt: 1, limit: 5, waitId: null));
      compactGate.complete({'messages': const <Object>[]});
      await compacting;
      expect(ctrl.runtime!.retryProgress, isNull);
    },
  );

  test(
    'WritingStudioNotifier tracks writerRetryProgress and forwards retryWriterNow',
    () async {
      final root = await Directory.systemTemp.createTemp('writer-retry-test-');
      addTearDown(() => root.delete(recursive: true));
      final service = WritingStudioService(dataRoot: root);
      final project =
          (await service.createProject(
            name: '雨夜书稿',
            kind: WritingProjectKind.singleBook,
          )).copyWith(
            archivistEnabled: false,
            writerProviderId: 'prov_test',
            writerModelId: 'mock-model',
          );
      await service.saveRegistry(
        projects: [project],
        activeProjectId: project.id,
      );

      final events = StreamController<Map<String, dynamic>>.broadcast(
        sync: true,
      );
      addTearDown(events.close);
      final promptEntered = Completer<void>();
      final promptGate = Completer<Map<String, dynamic>>();
      final client = _buildMockClient(
        events,
        onPrompt: () {
          if (!promptEntered.isCompleted) promptEntered.complete();
          return promptGate.future;
        },
      );
      final archivistSvc = _FakeArchivistService(root);
      addTearDown(archivistSvc.dispose);

      final container = ProviderContainer(
        overrides: [
          writingStudioServiceProvider.overrideWithValue(service),
          writingArchivistServiceProvider.overrideWithValue(archivistSvc),
          promptAssistantConfigProvider.overrideWith(
            (_) => _FakeConfigNotifier(),
          ),
          textAgentWorkspaceStoreProvider.overrideWithValue(
            AgentWorkspaceStore(Directory(p.join(root.path, 'text-agent'))),
          ),
          naiAgentRuntimePathsProvider.overrideWithValue(_TestRuntimePaths()),
          naiAgentSessionStarterProvider.overrideWithValue(
            ({
              required providerId,
              required modelId,
              required workspaceId,
              chatId,
              required workspace,
              required data,
              required nodeExecutable,
              required hostScript,
              required systemPrompt,
              sessionDirectory,
              sessionFile,
              sessionName,
              maxRequestsPerRun,
              reasoningEffort,
              permissionMode,
              cacheWarming,
              nextSuggestion,
              keepThinkingHistory,
              autoCompactionEnabled,
              compactionKeepRecentTokens,
              extraBodyOverrides,
              agentProfile = 'image',
              executeDomainTool,
              domainToolNames,
              executeExtraTool,
              extraToolNames,
              extensionPaths,
              mcp,
              skills,
              prompts,
              packages,
            }) async => client,
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(writingStudioControllerProvider.notifier);
      await notifier.ensureLoaded();
      final sending = notifier.sendWriterMessage('继续写第二段');
      await promptEntered.future;

      events.add({
        'type': 'event',
        'event': {
          'type': 'auto_retry_start',
          'attempt': 2,
          'maxAttempts': 5,
          'retryId': 15,
          'delayMs': 2000,
        },
      });
      expect(
        container.read(writingStudioControllerProvider).writerRetryProgress,
        (attempt: 2, limit: 5, waitId: 15),
      );

      await notifier.retryWriterNow(14);
      verifyNever(() => client.retryNow(any()));
      await notifier.retryWriterNow(15);
      verify(() => client.retryNow(15)).called(1);
      expect(
        container.read(writingStudioControllerProvider).writerRetryProgress,
        (attempt: 2, limit: 5, waitId: null),
      );

      events.add({
        'type': 'event',
        'event': {
          'type': 'message_update',
          'assistantMessageEvent': {'type': 'text_delta', 'delta': '雨落了下来。'},
        },
      });
      expect(
        container.read(writingStudioControllerProvider).writerRetryProgress,
        isNull,
      );

      promptGate.complete({
        'messages': [
          {
            'role': 'assistant',
            'content': [
              {'type': 'text', 'text': '雨落了下来。'},
            ],
          },
        ],
      });
      await sending;
      expect(
        container.read(writingStudioControllerProvider).writerRetryProgress,
        isNull,
      );
    },
  );

  test(
    'TextStoryPiBridge and TextStudioController relay retryProgress and retryNow',
    () async {
      final root = await Directory.systemTemp.createTemp('story-gm-retry-');
      final storage = TextStudioStorageService(
        rootDirProvider: () async => root,
      );
      addTearDown(() async {
        await storage.flush();
        if (await root.exists()) await root.delete(recursive: true);
      });
      final textStore = AgentWorkspaceStore(
        Directory(p.join(root.path, 'agent')),
      );
      final events = StreamController<Map<String, dynamic>>.broadcast(
        sync: true,
      );
      addTearDown(events.close);
      final promptEntered = Completer<void>();
      final promptGate = Completer<Map<String, dynamic>>();
      final client = _buildMockClient(
        events,
        onPrompt: () {
          if (!promptEntered.isCompleted) promptEntered.complete();
          return promptGate.future;
        },
      );

      final bridge = TextStoryPiBridge(
        storage: storage,
        textAgentStore: textStore,
        runtimePaths: _TestRuntimePaths(),
        sessionStarter:
            ({
              required providerId,
              required modelId,
              required workspaceId,
              chatId,
              required workspace,
              required data,
              required nodeExecutable,
              required hostScript,
              required systemPrompt,
              sessionDirectory,
              sessionFile,
              sessionName,
              maxRequestsPerRun,
              reasoningEffort,
              permissionMode,
              cacheWarming,
              nextSuggestion,
              keepThinkingHistory,
              autoCompactionEnabled,
              compactionKeepRecentTokens,
              extraBodyOverrides,
              agentProfile = 'image',
              executeDomainTool,
              domainToolNames,
              executeExtraTool,
              extraToolNames,
              extensionPaths,
              mcp,
              skills,
              prompts,
              packages,
            }) async => client,
        secureStorage: _MemorySecureStorage(),
        approvalQuestions: NaiAgentQuestions(),
        createGmTools: (storyId) => TextStoryGmTools(
          storyId: storyId,
          readStory: (_) => null,
          readLorebooks: () => const [],
          upsertBoardCard: (_, _, {position, afterId}) {},
          removeBoardCard: (_, _) => true,
          reorderBoardCards: (_, _) {},
          addLorebook:
              ({
                required name,
                required keys,
                required content,
                storyId,
                enabled = true,
              }) => TextLorebookEntry(
                id: 'lb_1',
                name: name,
                keys: keys,
                content: content,
                storyId: storyId,
                enabled: enabled,
              ),
          updateLorebook: (_) {},
          deleteLorebook: (_) {},
        ),
      );
      addTearDown(bridge.dispose);

      final now = DateTime(2026, 12, 21, 14);
      final story = TextStory(
        id: 'story_gm_1',
        title: '钟塔夜行',
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        providerId: 'prov_test',
        modelId: 'mock-model',
        createdAt: now,
        updatedAt: now,
      );
      const model = TextModelOption(
        modelId: 'mock-model',
        displayName: 'Mock',
        badge: 'Test',
        subtitle: 'http://localhost',
        providerId: 'prov_test',
        isOfficialNai: false,
      );

      final recorded = <TextStoryPiTurnEvent>[];
      final running = bridge.runTurn(
        story: story,
        model: model,
        availableLorebooks: const [],
        userInputText: '推开塔门',
        isOpeningSeed: true,
        onEvent: recorded.add,
      );
      await promptEntered.future;

      events.add({
        'type': 'event',
        'event': {
          'type': 'auto_retry_start',
          'attempt': 1,
          'maxAttempts': 5,
          'retryId': 21,
          'delayMs': 1000,
        },
      });
      expect(recorded.last.retryProgress, (attempt: 1, limit: 5, waitId: 21));

      await bridge.retryNow(story.id, 21);
      verify(() => client.retryNow(21)).called(1);

      events.add({
        'type': 'event',
        'event': {'type': 'retry_wait_end', 'retryId': 21},
      });
      expect(recorded.last.retryProgress, (attempt: 1, limit: 5, waitId: null));

      events.add({
        'type': 'event',
        'event': {
          'type': 'message_update',
          'assistantMessageEvent': {'type': 'text_delta', 'delta': '钟声响起。'},
        },
      });
      expect(recorded.last.clearRetryProgress, isTrue);

      promptGate.complete({'messages': const <Object>[]});
      final turnResult = await running;
      expect(turnResult.text, '钟声响起。');

      // Also verify TextStudioController state + retryGenerationNow + stopGeneration.
      final fakeBridge = _FakePiBridge();
      final ctrlGate = Completer<TextStoryPiTurnResult>();
      void Function(TextStoryPiTurnEvent)? emitEvent;
      fakeBridge.onRunTurn = (onEvent) {
        emitEvent = onEvent;
        return ctrlGate.future;
      };
      final controller = TextStudioController(
        storage: storage,
        api: NaiTextGenerationApiService(
          dio: Dio(),
          readNaiAccessToken: () async => null,
        ),
        readExternalApiKey: (_) async => 'sk-test',
        readAvailableModels: () => const [model],
        piBridge: fakeBridge,
      );
      addTearDown(controller.dispose);
      await controller.ensureLoaded();
      final createdStory = controller.createStory(
        mode: TextStoryMode.adventure,
        title: '雾海',
        engine: TextStoryEngine.thirdParty,
      );
      controller.selectModelForActiveStory(model);

      final gen = controller.submitAndGenerate(rawInput: '登船');
      await Future<void>.delayed(Duration.zero);
      emitEvent!(
        const TextStoryPiTurnEvent(
          retryProgress: (attempt: 3, limit: 5, waitId: 33),
        ),
      );
      expect(controller.state.retryProgress, (
        attempt: 3,
        limit: 5,
        waitId: 33,
      ));

      await controller.retryGenerationNow(32);
      expect(fakeBridge.retryNowCalls, isEmpty);
      await controller.retryGenerationNow(33);
      expect(fakeBridge.retryNowCalls, [(createdStory.id, 33)]);
      expect(controller.state.retryProgress, (
        attempt: 3,
        limit: 5,
        waitId: null,
      ));

      controller.stopGeneration();
      expect(controller.state.retryProgress, isNull);
      expect(fakeBridge.abortCalls, 1);

      ctrlGate.complete(const TextStoryPiTurnResult(text: ''));
      await gen;
    },
  );

  test(
    'ChatGPT subscription sessions configure automatic 1/5 connection retries',
    () async {
      final root = await Directory.systemTemp.createTemp('chatgpt-retry-cfg-');
      addTearDown(() => root.delete(recursive: true));
      final captureFile = File(p.join(root.path, 'captured-init.json'));
      await File(p.join(root.path, 'manage-resources.mjs')).writeAsString(r'''
import { createInterface } from 'node:readline';
for await (const line of createInterface({ input: process.stdin })) {
  const { action } = JSON.parse(line);
  if (action === 'login') {
    console.log(JSON.stringify({ result: { type: 'oauth', access: 'tok', refresh: 'ref', expires: Date.now() + 60000 } }));
  } else if (action === 'models') {
    console.log(JSON.stringify({ result: { models: [{ id: 'gpt-6.1-sol', name: 'GPT-6.1 Sol', vision: true, contextWindow: 100000, maxTokens: 10000, efforts: ['off', 'high'] }] } }));
  }
}
''');
      final fakeHost = File(p.join(root.path, 'host.mjs'));
      await fakeHost.writeAsString(r'''
import { writeFileSync } from 'node:fs';
import { createInterface } from 'node:readline';
for await (const line of createInterface({ input: process.stdin })) {
  const msg = JSON.parse(line);
  if (msg.type === 'init') {
    writeFileSync('captured-init.json', JSON.stringify(msg.config));
    console.log(JSON.stringify({ protocol: 1, workspaceId: msg.workspaceId, sessionId: 's1', type: 'ready', id: msg.id, messages: [], historyMessages: [] }));
  } else if (msg.type === 'shutdown') {
    console.log(JSON.stringify({ protocol: 1, workspaceId: msg.workspaceId, sessionId: 's1', type: 'response', id: msg.id }));
    process.exit(0);
  }
}
''');
      final storage = _MemorySecureStorage();
      final paths = NaiAgentRuntimePaths(
        node: agentTestNode,
        host: fakeHost.path,
      );
      final chatGpt = NaiAgentChatGpt(storage, paths);
      await chatGpt.ready;
      await chatGpt.signIn();

      final container = ProviderContainer(
        overrides: [
          naiAgentChatGptProvider.overrideWith((_) => chatGpt),
          proxySettingsNotifierProvider.overrideWith(_NoopProxyNotifier.new),
        ],
      );
      addTearDown(container.dispose);

      final client = await container.read(naiAgentSessionStarterProvider)(
        providerId: chatGptAgentProviderId,
        modelId: 'gpt-6.1-sol',
        workspaceId: 'ws_chatgpt',
        workspace: root,
        data: root,
        nodeExecutable: agentTestNode,
        hostScript: fakeHost.path,
        systemPrompt: 'Test prompt',
        agentProfile: 'text',
      );
      await client.close();

      final config =
          jsonDecode(await captureFile.readAsString()) as Map<String, dynamic>;
      expect(config['retryAttempts'], ProviderConfig.defaultRetryAttempts);
      expect(config['connectionRetries'], ProviderConfig.maxRetryAttempts);
    },
  );

  testWidgets(
    'WritingProcessTimeline renders live reconnect progress and retry-now button',
    (tester) async {
      final clicked = <int>[];
      final turnEmpty = WritingChatTurn(
        id: 't1',
        userText: '写开篇',
        createdAt: DateTime(2026, 12, 21, 14),
        streaming: true,
      );
      final turnWithSteps = WritingChatTurn(
        id: 't2',
        userText: '核查设定',
        createdAt: DateTime(2026, 12, 21, 14),
        streaming: true,
        toolSteps: const [
          WritingToolStep(toolName: 'novel_status', detail: '目录', done: true),
        ],
      );

      for (final dark in [false, true]) {
        for (final turn in [turnEmpty, turnWithSteps]) {
          clicked.clear();
          await tester.pumpWidget(
            MaterialApp(
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AppTheme.getTheme(
                AppStyle.geist,
                dark ? Brightness.dark : Brightness.light,
              ),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              ),
              home: Scaffold(
                body: RepaintBoundary(
                  key: const Key('writing-retry-capture'),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: WritingProcessTimeline(
                      turn: turn,
                      onJump: (_) {},
                      onOpenArchivist: () {},
                      retryProgress: const (attempt: 2, limit: 5, waitId: 17),
                      onRetryNow: clicked.add,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 350));
          final out = Platform.environment['NAI_RETRY_CAPTURE'];
          if (out != null && identical(turn, turnWithSteps)) {
            await tester.runAsync(() async {
              final boundary = tester.renderObject<RenderRepaintBoundary>(
                find.byKey(const Key('writing-retry-capture')),
              );
              final image = await boundary.toImage();
              final png = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              image.dispose();
              await Directory(out).create(recursive: true);
              await File(
                '$out/writing-retry-$dark.png',
              ).writeAsBytes(png!.buffer.asUint8List());
            });
          }
          expect(find.byKey(const Key('writing-retry-live')), findsOneWidget);
          expect(find.text('2/5'), findsOneWidget);
          final btn = find.byKey(const Key('writing-retry-now'));
          expect(btn, findsOneWidget);
          await tester.tap(btn);
          await tester.pump();
          expect(clicked, [17]);
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets(
    'TextStudioView renders live reconnect row and fires onRetryNow while generating',
    (tester) async {
      final clicked = <int>[];
      final now = DateTime(2026, 12, 21, 14);
      final story = TextStory(
        id: 'story_ui_1',
        title: '灯塔夜话',
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        providerId: 'prov_test',
        modelId: 'mock-model',
        createdAt: now,
        updatedAt: now,
      );
      const model = TextModelOption(
        modelId: 'mock-model',
        displayName: 'Mock',
        badge: 'Test',
        subtitle: 'http://localhost',
        providerId: 'prov_test',
        isOfficialNai: false,
      );

      for (final dark in [false, true]) {
        clicked.clear();
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.getTheme(
              AppStyle.geist,
              dark ? Brightness.dark : Brightness.light,
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: Scaffold(
              body: RepaintBoundary(
                key: const Key('text-studio-retry-capture'),
                child: TextStudioView(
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
                    generating: true,
                    retryProgress: const (attempt: 3, limit: 5, waitId: 23),
                  ),
                  actions: TextStudioActions(
                    onSelectStory: (_) {},
                    onCreateStory:
                        ({
                          required mode,
                          required title,
                          required opening,
                          engine,
                        }) {},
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
                    onRetryNow: clicked.add,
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
                        ({
                          required name,
                          required keys,
                          required content,
                          storyId,
                          groupId,
                        }) {},
                    onUpdateLorebook: (_) {},
                    onToggleLorebook: (_) {},
                    onDeleteLorebook: (_) {},
                    onImportStory: () {},
                    onExportStory: () {},
                    onImportLorebook: () {},
                    onExportLorebook: () {},
                    onDismissError: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 350));
        final out = Platform.environment['NAI_RETRY_CAPTURE'];
        if (out != null) {
          await tester.runAsync(() async {
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(const Key('text-studio-retry-capture')),
            );
            final image = await boundary.toImage();
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            image.dispose();
            await Directory(out).create(recursive: true);
            await File(
              '$out/text-studio-retry-$dark.png',
            ).writeAsBytes(png!.buffer.asUint8List());
          });
        }
        expect(find.byKey(const Key('text-studio-retry-live')), findsOneWidget);
        expect(find.text('3/5'), findsOneWidget);
        final btn = find.byKey(const Key('text-studio-retry-now'));
        expect(btn, findsOneWidget);
        await tester.tap(btn);
        await tester.pump();
        expect(clicked, [23]);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
