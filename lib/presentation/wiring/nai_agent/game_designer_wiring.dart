import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/desktop_app_shutdown_service.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/services/game_designer.dart';
import '../../../data/services/game_tasks.dart';
import '../../../data/models/creation_statistics.dart';
import '../../providers/writing_studio/writing_studio_provider.dart';
import '../../providers/game_workshop/game_task_provider.dart';
import '../../../data/services/work_library_service.dart';
import '../../prompt_assistant/models/prompt_task_definitions.dart';
import '../../providers/nai_agent/nai_agent_chatgpt_provider.dart';
import '../../providers/nai_agent/nai_agent_model_provider.dart';
import '../../ui/game_workshop/design_contract.dart';
import '../../../data/services/nai_agent/agent_workspace_store.dart';
import '../../prompt_assistant/providers/prompt_assistant_config_provider.dart';
import '../../providers/nai_agent/nai_agent_session_provider.dart';
import '../../providers/nai_agent/nai_agent_workspace_controller.dart';
import '../../providers/nai_agent/nai_agent_workspace_provider.dart';
import '../../providers/nai_agent/nai_text_agent_provider.dart';
import '../../providers/work_library_provider.dart';
import '../game_program_viewport.dart';

final workshopBufferProvider = Provider((_) => WorkshopBuffer());
final gameRehearsalProvider = Provider<GameRehearsal>(
  (_) => rehearseGameProgram,
);

final gameDesignerToolsProvider = Provider.family<GameDesigner, String>((
  ref,
  id,
) {
  final tasks = GameTasks(ref.read(gameTaskRunnerProvider(id)));
  ref.onDispose(() => tasks.authorize(null));
  return GameDesigner(
    ref.read(workLibraryProvider),
    id,
    ref.read(workshopBufferProvider),
    rehearse: ref.read(gameRehearsalProvider),
    tasks: tasks,
  );
});

/// New projects inherit the model choice, never the last adventure's workspace,
/// saved prompt, tools, extensions or conversations.
final designerDefaultsProvider = Provider<Future<AgentSettings> Function()>(
  (ref) => () async {
    final text = await ref.read(textAgentWorkspaceStoreProvider).readSettings();
    if (text.providerId.isNotEmpty && text.modelId.isNotEmpty) return text;
    return ref.read(naiAgentWorkspaceStoreProvider).readSettings();
  },
);

final gameDesignerControllerProvider =
    ChangeNotifierProvider.family<NaiAgentWorkspaceController, String>((
      ref,
      id,
    ) {
      final library = ref.read(workLibraryProvider);
      final store = AgentWorkspaceStore(
        library.designerDirectory(id),
        defaultSystemPromptBuilder: (_) => GameDesigner.instruction,
      );
      final designer = ref.read(gameDesignerToolsProvider(id));
      final defaults = ref.read(designerDefaultsProvider);
      var modelRevision = 0;
      ref.listen(promptAssistantConfigProvider, (_, _) => modelRevision++);
      final controller = NaiAgentWorkspaceController(
        store: store,
        initialWorkspaceName: currentL10n.gwDesigner,
        initialChatName: currentL10n.naiAgent_newChat,
        createMeter: () => ref
            .read(writingStudioServiceProvider)
            .history
            .meter(Creator.designer, id),
        readModelRevision: () => modelRevision,
        startClient: (workspace, chat, settings, prompt, resume) async {
          final paths = ref.read(naiAgentRuntimePathsProvider);
          await paths.check();
          return ref.read(naiAgentSessionStarterProvider)(
            providerId: settings.providerId,
            modelId: settings.modelId,
            workspaceId: workspace.id,
            chatId: chat.id,
            workspace: library.projectFiles(library.draft(id)),
            data: workspace.agentDirectory,
            sessionDirectory: workspace.sessions,
            sessionFile: resume,
            sessionName: chat.title,
            nodeExecutable: paths.node,
            hostScript: paths.host,
            systemPrompt: GameDesigner.instruction,
            agentProfile: 'game_designer',
            permissionMode: settings.permissionMode,
            executeExtraTool: (_, params, token) => ref
                .read(textAgentQuestionsProvider)
                .askExtensionUi(workspace.id, chat.id, params, token),
            executeDomainTool: designer.execute,
            domainToolNames: GameDesigner.tools,
            maxRequestsPerRun: settings.maxRequestsPerRun,
            reasoningEffort: settings.reasoningEffort,
            nextSuggestion: false,
            autoCompactionEnabled: true,
          );
        },
      );
      ref.onDispose(
        DesktopAppShutdownService.registerCleanup(
          controller.close,
          name: 'Game designer $id',
        ),
      );
      Future<void> start() async {
        final settings = await store.readSettings();
        if (settings.providerId.isEmpty || settings.modelId.isEmpty) {
          final inherited = await defaults();
          await store.patchSettings({
            'providerId': inherited.providerId,
            'modelId': inherited.modelId,
            'reasoningEfforts': {
              inherited.modelSelectionKey: inherited.reasoningEffort,
            },
            'enterToSend': inherited.enterToSend,
            'maxRequestsPerRun': inherited.maxRequestsPerRun,
            'nextSuggestion': false,
          });
        }
        await controller.initialize(restoreHistory: false, connectMcp: false);
      }

      controller.ready = start().catchError(controller.initializationFailed);
      return controller;
    });

final designerLaunchProvider = Provider<Future<DesignSetup> Function()>(
  (ref) => () async {
    final config = ref.read(promptAssistantConfigProvider);
    final account = ref.read(naiAgentChatGptProvider);
    final defaults = ref.read(designerDefaultsProvider)();
    await account.ready;
    final settings = await defaults;
    final l = currentL10n;
    DesignModel option(
      String provider,
      String id,
      String source,
      String name,
      int? window,
      List<String> efforts, [
      String? fallback,
    ]) {
      final prior = settings.reasoningEffortFor(provider, id) ?? fallback;
      return (
        provider: provider,
        id: id,
        providerName: source,
        name: name,
        window: window,
        efforts: {
          for (final value in efforts) value: reasoningEffortLabel(l, value),
        },
        effort: efforts.contains(prior) ? prior : null,
      );
    }

    final models = [
      for (final p in config.providers.where((p) => p.enabled))
        for (final m in config.models.where(
          (m) =>
              m.providerId == p.id &&
              !m.isPlaceholder &&
              m.supportsTools != false,
        ))
          option(
            p.id,
            m.name,
            p.name,
            m.displayName.isEmpty ? m.name : m.displayName,
            m.contextWindow,
            naiAgentReasoningEfforts(p, m),
            m.reasoningEffort,
          ),
      for (final m in account.models)
        option(
          chatGptAgentProviderId,
          m.id,
          'ChatGPT',
          m.name,
          m.contextWindow,
          m.efforts,
        ),
    ];
    return (
      models: models,
      selected: models
          .where(
            (m) =>
                m.id == settings.modelId && m.provider == settings.providerId,
          )
          .firstOrNull,
    );
  },
);

Future<void> beginDesign(
  NaiAgentWorkspaceController controller,
  DesignRequest request,
) async {
  await controller.ready;
  if (!controller.initialized) return;
  final model = request.model;
  final l = currentL10n;
  final idea = [
    request.idea.isEmpty ? l.gwEntryHint : request.idea,
    request.delegated ? l.gwOwnHint : l.gwTeamHint,
    if (request.spoilerFree) l.gwBlindHint,
  ].join('\n');
  final initial = controller.selected;
  if (initial == null || initial.composer.text.isNotEmpty) return;
  await controller.saveComposer(idea);
  if (model == null) return;
  await controller.updateSettings({
    'providerId': model.provider,
    'modelId': model.id,
  });
  if (request.effort != null) {
    await controller.setReasoningEffort(
      request.effort,
      providerId: model.provider,
      modelId: model.id,
    );
  }
  if (controller.selected == initial && initial.composer.text == idea) {
    await controller.send();
  }
}
