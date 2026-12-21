import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/nai_agent/pi_host_client.dart';
import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/nai_agent/generation_tools.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/providers/proxy_settings_provider.dart';
import '../../prompt_assistant/models/prompt_assistant_models.dart';
import 'nai_agent_model_provider.dart';
import 'nai_agent_questions.dart';
import 'nai_agent_chatgpt_provider.dart';
import 'nai_agent_studio_provider.dart';

typedef NaiAgentSessionStarter =
    Future<PiHostClient> Function({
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
      String? reasoningEffort,
      String? permissionMode,
      String? cacheWarming,
      bool? nextSuggestion,
      bool? keepThinkingHistory,
      bool? autoCompactionEnabled,
      int? compactionKeepRecentTokens,
      Map<String, dynamic>? extraBodyOverrides,
      String agentProfile,
      NaiAgentToolExecutor? executeDomainTool,
      List<String>? domainToolNames,
      NaiAgentToolExecutor? executeExtraTool,
      List<String>? extraToolNames,
      List<String>? extensionPaths,
      Map<String, dynamic>? mcp,
      Map<String, dynamic>? skills,
      Map<String, dynamic>? prompts,
      Map<String, dynamic>? packages,
    });

/// No process starts until the workspace/UI explicitly requests a session.
final naiAgentSessionStarterProvider = Provider<NaiAgentSessionStarter>((ref) {
  var alive = true;
  final owned = <PiHostClient>{};
  ref.onDispose(() {
    alive = false;
    for (final client in owned) {
      unawaited(client.close());
    }
  });
  return ({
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
    reasoningEffort,
    permissionMode = 'auto',
    cacheWarming = 'streaming',
    nextSuggestion = true,
    keepThinkingHistory,
    autoCompactionEnabled,
    compactionKeepRecentTokens,
    extraBodyOverrides,
    agentProfile = 'image',
    executeDomainTool,
    domainToolNames,
    executeExtraTool,
    extraToolNames = const [],
    extensionPaths = const [],
    mcp = const {},
    skills = const {},
    prompts = const {},
    packages = const {},
  }) async {
    Future<String> Function()? requestAccessToken;
    NaiAgentModelConnection model;
    if (providerId == chatGptAgentProviderId) {
      final account = ref.read(naiAgentChatGptProvider);
      await account.ready;
      final selected = account.models.where((m) => m.id == modelId).firstOrNull;
      if (selected == null) throw StateError('Unavailable ChatGPT model');
      model = NaiAgentModelConnection({
        'providerId': providerId,
        'modelId': modelId,
        'displayName': selected.name,
        'protocol': 'openaiResponses',
        'chatGptSubscription': true,
        'vision': selected.vision,
        'tools': true,
        'contextWindow': selected.contextWindow,
        'maxTokens': selected.maxTokens,
        'thinkingLevel': selected.efforts.contains(reasoningEffort)
            ? reasoningEffort
            : 'off',
        'retryAttempts': ProviderConfig.defaultRetryAttempts,
        'connectionRetries': ProviderConfig.maxRetryAttempts,
      }, providerName: chatGptAgentProviderName);
      requestAccessToken = account.accessToken;
    } else {
      model = await ref.read(naiAgentModelResolverProvider)(
        providerId,
        modelId,
      );
      if (reasoningEffort != null &&
          model.supportsReasoningEffort(reasoningEffort)) {
        model = model.withReasoningEffort(reasoningEffort);
      }
    }
    final extraNames = extraToolNames ?? const <String>[];
    if (!alive) throw StateError('NAI Agent owner closed');
    final isNonImageProfile = agentProfile != 'image';
    final studio = isNonImageProfile
        ? null
        : ref.read(naiAgentStudioFactoryProvider)(
            workspace,
            data,
            model.allowsImages,
            visionAccess: model.visionAccess,
            owner: NaiAgentConversationOwner(
              workspaceId,
              chatId ?? workspaceId,
            ),
          );
    final effectiveDomainNames =
        domainToolNames ?? studio?.domainToolNames ?? const <String>[];
    final privateModel = model.toPrivateJson();
    if (extraBodyOverrides != null && extraBodyOverrides.isNotEmpty) {
      final existingBody = privateModel['body'] is Map
          ? Map<String, dynamic>.from(privateModel['body'] as Map)
          : <String, dynamic>{};
      privateModel['body'] = {...existingBody, ...extraBodyOverrides};
    }
    final client = await PiHostClient.start(
      nodeExecutable: nodeExecutable,
      hostScript: hostScript,
      workspaceId: workspaceId,
      workspaceDirectory: workspace,
      agentDirectory: data,
      systemPrompt: systemPrompt,
      visionAccess: model.visionAccess,
      requestAccessToken: requestAccessToken,
      proxyAddress:
          ref.read(proxySettingsNotifierProvider).effectiveProxyAddress ?? '',
      privateModelConfig: {
        ...privateModel,
        if (isNonImageProfile) 'agentProfile': agentProfile,
        'permissionMode': permissionMode ?? 'auto',
        'cacheWarming': cacheWarming ?? 'streaming',
        'nextSuggestion': nextSuggestion ?? true,
        if (keepThinkingHistory != null)
          'keepThinkingHistory': keepThinkingHistory,
        if (autoCompactionEnabled != null)
          'autoCompactionEnabled': autoCompactionEnabled,
        if (compactionKeepRecentTokens != null)
          'compactionKeepRecentTokens': compactionKeepRecentTokens,
        'permissionLabels': {
          'title': currentL10n.naiAgent_permissionTitle,
          'once': currentL10n.naiAgent_permissionOnce,
          'session': currentL10n.naiAgent_permissionSession,
          'deny': currentL10n.naiAgent_permissionDeny,
        },
      },
      executeTool: (name, params, cancellation) {
        if ((extraNames.contains(name) ||
                name == '_nai_extension_ui' ||
                name == 'agent_manage') &&
            executeExtraTool != null) {
          return executeExtraTool(name, params, cancellation);
        }
        if (name == '_nai_extension_ui' &&
            (agentProfile == 'novel_archivist' ||
                agentProfile == 'board_agent')) {
          return ref
              .read(subagentApprovalsProvider)
              .askExtensionUi(workspaceId, agentProfile, params, cancellation);
        }
        if (executeDomainTool != null) {
          if (name=='rp_read' && params['section']=='render' && params['image']==true && !model.allowsImages) {
            return executeDomainTool(name, {...params,'image':false,'_visionUnavailable':model.visionAccess.unavailableMessage}, cancellation);
          }
          return executeDomainTool(name, params, cancellation);
        }
        return studio!.execute(
          name,
          params,
          cancellation,
          enabledDomainTools: effectiveDomainNames,
        );
      },
      extraToolNames: {...extraNames, ...effectiveDomainNames}.toList(),
      sessionDirectory: sessionDirectory,
      sessionFile: sessionFile,
      sessionName: sessionName,
      pagedHistory: agentProfile != 'game_task',
      extensionPaths: extensionPaths ?? const [],
      mcp: mcp ?? const {},
      skills: skills ?? const {},
      prompts: prompts ?? const {},
      packages: packages ?? const {},
    );
    if (!alive) {
      await client.close();
      throw StateError('NAI Agent owner closed');
    }
    owned.add(client);
    unawaited(client.whenClosed.then((_) => owned.remove(client)));
    return client;
  };
});
