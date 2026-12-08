import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/services/desktop_app_shutdown_service.dart';
import '../../../core/storage/secure_storage_service.dart';
import '../../../core/utils/app_bundle_paths.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/services/nai_agent/agent_workspace_store.dart';
import '../../prompt_assistant/providers/prompt_assistant_config_provider.dart';
import '../text_studio/text_scene_forge_service.dart';
import '../text_studio/text_studio_provider.dart';
import 'nai_agent_questions.dart';
import 'nai_agent_session_provider.dart';
import 'nai_agent_window_controller.dart';
import 'nai_agent_workspace_controller.dart';
import 'nai_agent_workspace_provider.dart';
import 'nai_text_agent_tools.dart';

/// Text Agent 独立数据目录（`text-agent-data/`）与独立内置技能目录（`tools/nai-agent/skills-text`）。
final textAgentWorkspaceStoreProvider = Provider<AgentWorkspaceStore>((ref) {
  final root = Directory(AppBundlePaths.textAgentDataDirectory);
  final builtinSkills = Directory(
    p.join(AppBundlePaths.toolsDirectory, 'nai-agent', 'skills-text'),
  );
  return AgentWorkspaceStore(
    root,
    builtinSkillsDirectory: builtinSkills,
    defaultSystemPromptBuilder: textAgentDefaultSystemPromptFor,
  );
});

/// Text Agent 独立 UI 偏好（独立记住默认模型、抽屉宽度、权限与技能开关，互不干扰生图 Agent）。
final textAgentUiPreferencesProvider =
    ChangeNotifierProvider<NaiAgentUiPreferences>((ref) {
      final preferences = NaiAgentUiPreferences();
      preferences
          .load(ref.read(textAgentWorkspaceStoreProvider))
          .catchError((Object _) {});
      return preferences;
    });

/// Text Agent 独立交互问答队列（`ask_user`）。
final textAgentQuestionsProvider = ChangeNotifierProvider<NaiAgentQuestions>(
  (ref) => NaiAgentQuestions(),
);

/// Text Agent 抽屉在文本工作区中的展开状态（默认收起，不主动启动子进程）。
final textAgentDockExpandedProvider = StateProvider<bool>((ref) => false);

/// Text Agent 抽屉专用的桌面窗口向右扩容与恢复控制器（复刻生图页原生窗口展开/缩回体验）。
final textAgentWindowControllerProvider =
    ChangeNotifierProvider<NaiAgentWindowController>(
      (ref) => NaiAgentWindowController(
        host: ref.read(naiAgentWindowHostProvider),
        readSettings: () async {
          final prefs = ref.read(textAgentUiPreferencesProvider);
          final expanded = ref.read(textAgentDockExpandedProvider);
          return AgentSettings(
            panelExpanded: expanded,
            panelWidth: prefs.settings.panelWidth,
          );
        },
        saveExpanded: (expanded) async {
          ref.read(textAgentDockExpandedProvider.notifier).state = expanded;
        },
      ),
    );

/// Text Agent 专用业务工具执行器。
final textAgentToolsProvider = Provider<NaiTextAgentTools>((ref) {
  var alive = true;
  ref.onDispose(() => alive = false);
  final forgeSvc = ref.read(textSceneForgeServiceProvider);
  return NaiTextAgentTools(
    readController: () => ref.read(textStudioControllerProvider.notifier),
    readState: () => ref.read(textStudioControllerProvider),
    forgeScene: forgeSvc.forgeScene,
    delegateBoard: ({
      required storyId,
      required message,
      required cancellation,
    }) => forgeSvc.delegateBoardMessage(
      storyId: storyId,
      message: message,
      cancellation: cancellation,
    ),
    isAlive: () => alive,
  );
});

/// Text Agent 独立 Pi 宿主工厂：共享 Studio 模型供应商与凭据，但使用 `agentProfile: 'text'` 与 `mcp__nai_text`。
final textAgentClientFactoryProvider = Provider<AgentClientFactory>(
  (ref) => (workspace, chat, settings, prompt, resume) async {
    final paths = ref.read(naiAgentRuntimePathsProvider);
    await paths.check();
    final servers = <String, dynamic>{};
    final secure = ref.read(secureStorageServiceProvider);
    for (final server in settings.mcpServers) {
      if (!server.enabled) continue;
      final text = await secure.readAgentMcpConfig(server.configId);
      if (text == null) {
        throw StateError('MCP configuration missing: ${server.name}');
      }
      servers[server.name] = {
        ...Map<String, dynamic>.from(jsonDecode(text) as Map),
        'enabled': true,
        'exposure': server.exposure,
      };
    }

    // 若 Text Agent 尚未单独指定默认模型，自动回退继承生图 Agent 当前所选模型（免重复配置）
    var providerId = settings.providerId;
    var modelId = settings.modelId;
    if (providerId.isEmpty || modelId.isEmpty) {
      final imageSettings = ref.read(naiAgentUiPreferencesProvider).settings;
      if (imageSettings.providerId.isNotEmpty &&
          imageSettings.modelId.isNotEmpty) {
        providerId = imageSettings.providerId;
        modelId = imageSettings.modelId;
      }
    }

    final store = ref.read(textAgentWorkspaceStoreProvider);
    final textTools = ref.read(textAgentToolsProvider);
    return ref.read(naiAgentSessionStarterProvider)(
      providerId: providerId,
      modelId: modelId,
      workspaceId: workspace.id,
      chatId: chat.id,
      workspace: workspace.directory,
      data: workspace.agentDirectory,
      sessionDirectory: workspace.sessions,
      sessionFile: resume,
      sessionName: chat.title,
      maxRequestsPerRun: settings.maxRequestsPerRun,
      reasoningEffort:
          settings.reasoningEffortFor(providerId, modelId) ??
          settings.reasoningEffort,
      permissionMode: settings.permissionMode,
      cacheWarming: settings.cacheWarming,
      nextSuggestion: settings.nextSuggestion,
      agentProfile: 'text',
      executeDomainTool: textTools.execute,
      domainToolNames: textTools.domainToolNames,
      nodeExecutable: paths.node,
      hostScript: paths.host,
      systemPrompt: prompt,
      extraToolNames: const ['ask_user'],
      extensionPaths: settings.enabledExtensionPaths,
      packages: store.packageConfig(workspace, settings),
      prompts: {
        'globalDirectory': store.globalPromptsDirectory.absolute.path,
        'workspaceDirectory': workspace.prompts.absolute.path,
      },
      skills: store.skillConfig(workspace, settings),
      mcp: {
        'mcpServers': servers,
        'builtinEnabled': settings.studioMcpEnabled,
        'builtinExposure': settings.studioMcpExposure,
      },
      executeExtraTool: (name, params, cancellation) {
        final questions = ref.read(textAgentQuestionsProvider);
        return name == '_nai_extension_ui'
            ? questions.askExtensionUi(
                workspace.id,
                chat.id,
                params,
                cancellation,
              )
            : questions.ask(workspace.id, chat.id, params, cancellation);
      },
    );
  },
);

/// Text Agent 独立会话控制器（仅在打开文本工坊 Agent 抽屉时初始化）。
final textAgentControllerProvider =
    ChangeNotifierProvider<NaiAgentWorkspaceController>((ref) {
      var modelRevision = 0;
      ref.listen(promptAssistantConfigProvider, (_, __) => modelRevision++);
      final controller = NaiAgentWorkspaceController(
        store: ref.read(textAgentWorkspaceStoreProvider),
        startClient: ref.read(textAgentClientFactoryProvider),
        initialWorkspaceName: currentL10n.naiAgent_defaultWorkspace,
        initialChatName: currentL10n.naiAgent_newChat,
        readModelRevision: () => modelRevision,
      );
      ref.onDispose(
        DesktopAppShutdownService.registerCleanup(
          controller.close,
          name: 'Text Agent sessions',
        ),
      );
      controller.addListener(() {
        ref.read(textAgentUiPreferencesProvider).replace(controller.settings);
      });
      controller.ready = controller
          .initialize(restoreHistory: false, connectMcp: false)
          .catchError(controller.initializationFailed);
      return controller;
    });
