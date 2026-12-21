import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/desktop_app_shutdown_service.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/models/creation_statistics.dart';
import '../../../data/services/nai_agent/agent_workspace_store.dart';
import '../../../data/services/rp_designer.dart';
import '../../../data/services/work_library_service.dart';
import '../../prompt_assistant/providers/prompt_assistant_config_provider.dart';
import '../../providers/nai_agent/nai_agent_session_provider.dart';
import '../../providers/nai_agent/nai_agent_workspace_controller.dart';
import '../../providers/nai_agent/nai_agent_workspace_provider.dart';
import '../../providers/nai_agent/nai_text_agent_provider.dart';
import '../../providers/work_library_provider.dart';
import '../../providers/writing_studio/writing_studio_provider.dart';
import '../../ui/agent/agent_glyphs.dart';
import 'agent_toggle_badge.dart';
import 'game_designer_wiring.dart';

final rpWorkshopBufferProvider = Provider((_) => RpWorkshopBuffer());

final rpDesignerToolsProvider = Provider.family<RpDesigner, String>(
  (ref, id) => RpDesigner(
    ref.read(workLibraryProvider),
    id,
    ref.read(rpWorkshopBufferProvider),
  ),
);

final rpDesignerControllerProvider =
    ChangeNotifierProvider.family<NaiAgentWorkspaceController, String>((
      ref,
      id,
    ) {
      final library = ref.read(workLibraryProvider);
      final store = AgentWorkspaceStore(
        library.rpDesignerDirectory(id),
        defaultSystemPromptBuilder: (_) => RpDesigner.instruction,
      );
      final designer = ref.read(rpDesignerToolsProvider(id));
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
            .meter(Creator.designer, 'rp:$id'),
        readModelRevision: () => modelRevision,
        startClient: (workspace, chat, settings, prompt, resume) async {
          final paths = ref.read(naiAgentRuntimePathsProvider);
          await paths.check();
          return ref.read(naiAgentSessionStarterProvider)(
            providerId: settings.providerId,
            modelId: settings.modelId,
            workspaceId: workspace.id,
            chatId: chat.id,
            workspace: library.rpDesignerFiles(id),
            data: workspace.agentDirectory,
            sessionDirectory: workspace.sessions,
            sessionFile: resume,
            sessionName: chat.title,
            nodeExecutable: paths.node,
            hostScript: paths.host,
            systemPrompt: RpDesigner.instruction,
            agentProfile: 'rp_designer',
            permissionMode: settings.permissionMode,
            executeExtraTool: (_, params, token) => ref
                .read(textAgentQuestionsProvider)
                .askExtensionUi(workspace.id, chat.id, params, token),
            executeDomainTool: designer.execute,
            domainToolNames: RpDesigner.tools,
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
          name: 'RP designer $id',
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

/// Live 小水滴 badge for an active RP designer session (only watch when
/// `ref.exists(rpDesignerControllerProvider(id))` so idle projects stay lazy).
final rpDesignerToggleBadgeProvider =
    Provider.family<AgentToggleBadge, String>((ref, id) {
      final controller = ref.watch(rpDesignerControllerProvider(id));
      final questions = ref.watch(textAgentQuestionsProvider);
      final chatIds = {
        for (final rt in controller.heldRuntimes) rt.chat.id,
        for (final c in controller.chats) c.id,
      };
      for (final chatId in chatIds) {
        if (questions.forChat(chatId).isNotEmpty) {
          return AgentToggleBadge.question;
        }
      }
      for (final rt in controller.heldRuntimes) {
        final badge = agentRuntimeBadge(rt);
        if (badge != AgentToggleBadge.none) return badge;
      }
      if (controller.selected?.runLimitHit != null) {
        return AgentToggleBadge.runLimit;
      }
      if (controller.selected?.error != null) {
        return AgentToggleBadge.error;
      }
      return AgentToggleBadge.none;
    });
