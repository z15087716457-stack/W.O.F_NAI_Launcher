import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:super_clipboard/super_clipboard.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/nai_agent/attachment_image.dart';
import '../../../core/nai_agent/attachment_manifest.dart';
import '../../../core/utils/file_explorer_utils.dart';
import '../../../core/utils/file_name_sanitizer.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../../../data/services/nai_agent/agent_workspace_store.dart' as store;
import '../../../data/services/writing_studio_service.dart';
import '../../prompt_assistant/models/prompt_assistant_models.dart';
import '../../prompt_assistant/models/prompt_task_definitions.dart';
import '../../prompt_assistant/providers/prompt_assistant_config_provider.dart';
import '../../providers/nai_agent/nai_agent_chatgpt_provider.dart';
import '../../providers/nai_agent/nai_agent_model_provider.dart';
import '../../providers/nai_agent/nai_agent_quick_messages.dart';
import '../../providers/nai_agent/nai_agent_workspace_controller.dart';
import '../../providers/nai_agent/nai_agent_workspace_provider.dart';
import '../../providers/nai_agent/nai_text_agent_provider.dart';
import '../../providers/nai_agent/text_scene_forge_session_provider.dart';
import '../../providers/text_studio/text_studio_provider.dart';
import '../../providers/writing_studio/writing_archivist_session_provider.dart';
import '../../providers/writing_studio/writing_studio_provider.dart';
import '../../router/app_router.dart';
import '../../ui/agent/agent_contract.dart';
import '../../ui/game_workshop/design_contract.dart' show DesignSurface;
import '../../ui/agent/agent_glyphs.dart';
import '../../ui/agent/agent_panel.dart';
import '../../ui/kit/ui_colors.dart';
import '../../ui/kit/ui_text.dart';
import '../../ui/settings/settings_dialog_kit.dart';
import '../../ui/text_studio/scene_forge_icon.dart';
import '../../ui/writing_studio/writing_studio_contract.dart';
import '../../ui/writing_studio/writing_studio_icons.dart';
import 'agent_image_info.dart';
import 'agent_quick.dart';
import '../../utils/dropped_file_reader.dart';
import '../../utils/nai_agent_file_link.dart';
import '../../utils/nai_agent_image_reader.dart';
import '../../widgets/common/app_toast.dart';
import '../../widgets/drop/global_drop_handler.dart';
import '../../widgets/nai_agent/nai_agent_image_input.dart';
import 'agent_history_mapper.dart';
import 'agent_pending_mapper.dart';
import 'agent_resources.dart';
import 'agent_thread_mapper.dart';
import 'agent_toggle_badge.dart';
import 'game_designer_wiring.dart';
import 'rp_designer_wiring.dart';

/// 文本工坊专属 Agent 转接层：完全隔离于生图 `AgentWiring`，
/// 只绑定 `textAgentControllerProvider`、`textAgentQuestionsProvider` 与
/// `textStudioControllerProvider`，并复用纯 UI 组件 [AgentPanel]。
class TextAgentWiring extends ConsumerStatefulWidget {
  const TextAgentWiring({
    super.key,
    required this.onClose,
    this.designProject,
    this.rpProject,
    this.concealReplies = false,
    this.surface = DesignSurface.workbench,
  });
  final DesignSurface surface;
  final String? designProject;
  final String? rpProject;
  final bool concealReplies;

  final VoidCallback onClose;

  @override
  ConsumerState<TextAgentWiring> createState() => _TextAgentWiringState();
}

class _TextAgentWiringState extends ConsumerState<TextAgentWiring>
    with WidgetsBindingObserver {
  late final _resources = AgentResources(
    _resourceChanged,
    onRulesChanged: _rulesChanged,
  );
  late final _mapper = AgentThreadMapper(_resources);
  final _readingTargets = <AgentChatRuntime>{};
  var _revision = 0;
  List<Map<String, dynamic>>? _historyIndexSource;
  (String, Locale)? _historyIndexContext;
  List<AgentHistoryEntry> _historyIndex = const [];
  List<AgentTurn>? _historyTurnsSource;
  (int, Locale)? _historyTurnsContext;
  List<AgentHistoryEntry> _historyEntries = const [];

  void _resourceChanged() {
    if (mounted) setState(() => _revision++);
  }

  void _rulesChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final controller = ref.read(_controllerProvider);
    unawaited(
      controller.ready.then((_) async {
        if (mounted) await controller.loadHistory();
      }),
    );
  }

  @override
  void didUpdateWidget(covariant TextAgentWiring oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.designProject != widget.designProject ||
        oldWidget.rpProject != widget.rpProject) {
      final controller = ref.read(_controllerProvider);
      unawaited(
        controller.ready.then((_) async {
          if (mounted) await controller.loadHistory();
        }),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final workspace =
          controller.selected?.workspace ?? controller.selectedWorkspace;
      if (workspace != null) _resources.refreshRules(workspace);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _resources.dispose();
    super.dispose();
  }

  ChangeNotifierProvider<NaiAgentWorkspaceController> get _controllerProvider =>
      widget.rpProject != null
      ? rpDesignerControllerProvider(widget.rpProject!)
      : widget.designProject != null
      ? gameDesignerControllerProvider(widget.designProject!)
      : textAgentControllerProvider;

  NaiAgentWorkspaceController get controller => ref.read(_controllerProvider);

  Future<bool> _run(Future<dynamic> Function() action) async {
    final result = await action();
    return result is bool ? result : true;
  }

  void _background(Future<void> Function() action) {
    unawaited(
      Future<void>.sync(action).catchError((Object _) {
        if (mounted) AppToast.error(context, context.l10n.naiAgent_error);
      }),
    );
  }

  Future<bool> _importTextAgentImages(
    AgentChatRuntime target,
    List<Future<DroppedFileData?> Function()> sources,
  ) async {
    final report = await importAgentImageSources(controller, target, sources);
    if (mounted && identical(controller.selected, target)) {
      presentAgentImageImport(context, report);
    }
    return true;
  }

  Future<bool> _pickTextAgentImages() async {
    final target = controller.selected;
    if (target == null) return false;
    await controller.importImages(target, () async {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'],
        allowMultiple: true,
      );
      if (result == null) return;
      await _importTextAgentImages(target, [
        for (final file in result.files)
          () async {
            if (file.path != null) return readAgentImageFile(file.path!);
            if (file.bytes == null) {
              throw const AgentImageInputException('unreadable');
            }
            return DroppedFileData(fileName: file.name, bytes: file.bytes!);
          },
      ]);
    });
    return true;
  }

  Future<String?> _pasteTextAgentImages() async {
    final target = controller.selected;
    if (target == null || !_readingTargets.add(target)) return null;
    try {
      return await controller.importImages(target, () async {
        var readers = <DataReader>[];
        try {
          readers = await ref.read(naiAgentClipboardReadersProvider)();
        } catch (_) {
          // Native clipboard failure must not swallow ordinary text.
        }
        controller.checkImageImportTarget(target);
        final fileReaders = readers.where((r) => r.canProvide(Formats.fileUri));
        final paths = <String>{};
        for (final reader in fileReaders) {
          paths.add((await readAgentFileUri(reader)).toFilePath());
        }
        controller.checkImageImportTarget(target);
        final textPaths = paths
            .where((path) => !isAgentImagePath(path))
            .toList();
        final report = await importAgentImageSources(controller, target, [
          if (paths.isNotEmpty)
            for (final path in paths.where(isAgentImagePath))
              () => readAgentImageFile(path)
          else
            for (final reader in readers.where(
              (reader) =>
                  agentImageReadFormats.any(reader.canProvide) ||
                  reader.rawReader != null,
            ))
              () => readAgentImage(reader, clipboard: true),
        ]);
        if (textPaths.isNotEmpty) {
          if (!mounted || !identical(controller.selected, target)) return null;
          presentAgentImageImport(context, report);
          return textPaths.join('\n');
        }
        if (report.added > 0 || report.failures.isNotEmpty) {
          if (mounted && identical(controller.selected, target)) {
            presentAgentImageImport(context, report);
          }
          return null;
        }
        final data = await Clipboard.getData(Clipboard.kTextPlain);
        controller.checkImageImportTarget(target);
        if (!mounted || !identical(controller.selected, target)) return null;
        return data?.text;
      });
    } catch (error) {
      if (mounted &&
          (error is! AgentImageInputException || error.code != 'closed')) {
        presentAgentImageImport(
          context,
          AgentImageImportReport()..failures.add('unreadable'),
        );
      }
      return null;
    } finally {
      _readingTargets.remove(target);
    }
  }

  Future<AgentImageImportReport> _importForgeImageSources(
    TextSceneForgeSessionController session,
    AgentChatRuntime target,
    List<Future<DroppedFileData?> Function()> sources,
  ) => importAgentImageSourcesWith(
    runImport: (action, {required imageCount}) =>
        session.importImages(target, action, imageCount: imageCount),
    checkTarget: () => session.checkImageImportTarget(target),
    attach: (data, mime) =>
        session.attachImage(data.fileName, data.bytes, mime, target: target),
    sources: sources,
  );

  Future<bool> _pickForgeImages(TextSceneForgeSessionController session) async {
    final target = session.runtime;
    if (target == null) return false;
    await session.importImages(target, () async {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'],
        allowMultiple: true,
      );
      if (result == null) return;
      final report = await _importForgeImageSources(session, target, [
        for (final file in result.files)
          () async {
            if (file.path != null) return readAgentImageFile(file.path!);
            if (file.bytes == null) {
              throw const AgentImageInputException('unreadable');
            }
            return DroppedFileData(fileName: file.name, bytes: file.bytes!);
          },
      ]);
      if (mounted && identical(session.runtime, target)) {
        presentAgentImageImport(context, report);
      }
    });
    return true;
  }

  Future<String?> _pasteForgeImages(
    TextSceneForgeSessionController session,
  ) async {
    final target = session.runtime;
    if (target == null || !_readingTargets.add(target)) return null;
    try {
      return await session.importImages(target, () async {
        var readers = <DataReader>[];
        try {
          readers = await ref.read(naiAgentClipboardReadersProvider)();
        } catch (_) {
          // Native clipboard failure must not swallow ordinary text.
        }
        session.checkImageImportTarget(target);
        final fileReaders = readers.where((r) => r.canProvide(Formats.fileUri));
        final paths = <String>{};
        for (final reader in fileReaders) {
          paths.add((await readAgentFileUri(reader)).toFilePath());
        }
        session.checkImageImportTarget(target);
        final textPaths = paths
            .where((path) => !isAgentImagePath(path))
            .toList();
        final report = await _importForgeImageSources(session, target, [
          if (paths.isNotEmpty)
            for (final path in paths.where(isAgentImagePath))
              () => readAgentImageFile(path)
          else
            for (final reader in readers.where(
              (reader) =>
                  agentImageReadFormats.any(reader.canProvide) ||
                  reader.rawReader != null,
            ))
              () => readAgentImage(reader, clipboard: true),
        ]);
        if (textPaths.isNotEmpty) {
          if (!mounted || !identical(session.runtime, target)) return null;
          presentAgentImageImport(context, report);
          return textPaths.join('\n');
        }
        if (report.added > 0 || report.failures.isNotEmpty) {
          if (mounted && identical(session.runtime, target)) {
            presentAgentImageImport(context, report);
          }
          return null;
        }
        final data = await Clipboard.getData(Clipboard.kTextPlain);
        session.checkImageImportTarget(target);
        if (!mounted || !identical(session.runtime, target)) return null;
        return data?.text;
      });
    } catch (error) {
      if (mounted &&
          (error is! AgentImageInputException || error.code != 'closed')) {
        presentAgentImageImport(
          context,
          AgentImageImportReport()..failures.add('unreadable'),
        );
      }
      return null;
    } finally {
      _readingTargets.remove(target);
    }
  }

  Future<bool> _export() async {
    final runtime = controller.selected;
    if (runtime == null) return false;
    final bytes = await controller.exportSession(runtime);
    if (!mounted) return false;
    final target = await FilePicker.platform.saveFile(
      dialogTitle: context.l10n.ag_menuExport,
      fileName:
          '${FileNameSanitizer.sanitize(runtime.chat.title, maxLength: 80)}.jsonl',
      type: FileType.custom,
      allowedExtensions: const ['jsonl'],
    );
    if (target != null) await File(target).writeAsBytes(bytes, flush: true);
    return true;
  }

  Future<bool> _slashAction(String name) async {
    if (name == 'export') return _export();
    if (name == 'copy') {
      final runtime = controller.selected;
      final message = runtime?.messages
          .where((m) => m['role'] == 'assistant')
          .lastOrNull;
      if (message == null) return false;
      final text = agentMaps(message['content'])
          .where((p) => p['type'] == 'text')
          .map((p) => p['text'] as String)
          .join('');
      if (text.isEmpty) return false;
      await Clipboard.setData(ClipboardData(text: text));
      return true;
    }
    return false;
  }

  void _openSettings({bool models = false, String? anchor}) {
    context.go(
      Uri(
        path: AppRoutes.settings,
        queryParameters: {
          'section': models ? 'models' : 'agent',
          if (anchor != null) 'anchor': anchor,
        },
      ).toString(),
    );
  }

  void _openLink(String url) {
    final runtime = controller.selected;
    final uri = Uri.tryParse(url);
    if (runtime == null || uri == null) return;
    _background(() async {
      if (uri.scheme == 'http' || uri.scheme == 'https') {
        await launchUrl(uri);
      } else {
        final file = await resolveAgentFileLink(
          runtime.workspace.directory,
          uri,
        );
        if (file != null) await launchUrl(file);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(_controllerProvider);
    final r = c.selected;
    final l = context.l10n;
    final questions = ref.watch(textAgentQuestionsProvider);
    final rpDesigning = widget.rpProject != null;
    final designing = widget.designProject != null || rpDesigning;
    final hide = widget.concealReplies;
    List<AgentHistoryEntry> historyOf(List<AgentHistoryEntry> entries) => hide
        ? entries.where((e) => e.kind == AgentHistoryKind.user).toList()
        : entries;
    final artwork = widget.surface == DesignSurface.art,
        playtest = widget.surface == DesignSurface.play;
    final forgeTarget = designing
        ? null
        : ref.watch(textSceneForgeTargetProvider);
    final forgeSession = designing
        ? null
        : ref.watch(textSceneForgeSessionProvider);
    final studioState = designing
        ? null
        : ref.watch(textStudioControllerProvider);
    ref.listen(_controllerProvider, (_, _) => _revision++);
    ref.listen(textAgentQuestionsProvider, (_, _) => _revision++);
    if (!designing) {
      ref.listen(textSceneForgeSessionProvider, (_, _) => _revision++);
    }

    final config = ref.watch(promptAssistantConfigProvider);
    final chatGpt = ref.watch(naiAgentChatGptProvider);
    final textSubPage = designing
        ? TextStudioSubPage.workshop
        : ref.watch(textStudioSubPageProvider);

    // 写作工坊（Pi 模式）：右侧 Agent 侧栏直接承载「常驻资料员（图书馆档案官）」或并发只读体检分片，
    // 完全复用真实方案 B `AgentPanel`，绝不与互动冒险文本 Agent 混用上下文；
    // 若切到 `NAI 续写` 分栏则正常回落常规文本 Agent。
    if (textSubPage == TextStudioSubPage.writing &&
        ref.watch(
              writingStudioControllerProvider.select((s) => s.engineMode),
            ) ==
            WritingEngineMode.pi) {
      return _buildWritingArchivistPanel(
        context: context,
        config: config,
        chatGpt: chatGpt,
        enterToSend: c.settings.enterToSend,
      );
    }

    if (forgeTarget != null) {
      final activeStory = studioState?.activeStory;
      if (activeStory == null || activeStory.id != forgeTarget.storyId) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              ref.read(textSceneForgeTargetProvider) == forgeTarget) {
            ref.read(textSceneForgeTargetProvider.notifier).state = null;
          }
        });
      } else {
        final focusedCard = forgeTarget.cardId == null
            ? null
            : activeStory.boardCards
                  .where((card) => card.id == forgeTarget.cardId)
                  .firstOrNull;
        return _buildSceneForgePanel(
          context: context,
          target: forgeTarget,
          story: activeStory,
          card: focusedCard,
          session: forgeSession!,
          config: config,
          chatGpt: chatGpt,
          enterToSend: c.settings.enterToSend,
        );
      }
    }
    final pending = <AgentPending>[
      if (r != null)
        for (final q in questions.forChat(r.chat.id)) agentQuestionData(q),
    ];

    // 若 Text Agent 尚未单独指定默认模型，自动回退展示生图 Agent 当前所选模型（切换时仍只写回 text-agent-data）
    var selectedProviderId = c.settings.providerId;
    var selectedModelId = c.settings.modelId;
    if (!designing && (selectedProviderId.isEmpty || selectedModelId.isEmpty)) {
      final imageSettings = ref.watch(naiAgentUiPreferencesProvider).settings;
      if (imageSettings.providerId.isNotEmpty &&
          imageSettings.modelId.isNotEmpty) {
        selectedProviderId = imageSettings.providerId;
        selectedModelId = imageSettings.modelId;
      }
    }
    final provider = config.providers
        .where((p) => p.enabled && p.id == selectedProviderId)
        .firstOrNull;
    final model = config.models
        .where(
          (m) =>
              m.providerId == provider?.id &&
              m.name == selectedModelId &&
              !m.isPlaceholder &&
              m.supportsTools != false,
        )
        .firstOrNull;
    final chatGptModel = selectedProviderId == chatGptAgentProviderId
        ? chatGpt.models.where((m) => m.id == selectedModelId).firstOrNull
        : null;
    final efforts =
        chatGptModel?.efforts ??
        (provider == null || model == null
            ? <String>[]
            : naiAgentReasoningEfforts(provider, model));
    final localCommand = NaiAgentWorkspaceController.isBuiltinSlashCommand(
      r?.composer.text ?? '',
    );
    final blocked = model == null && chatGptModel == null && !localCommand
        ? AgentSendBlock.noModel
        : r?.starting == true
        ? AgentSendBlock.starting
        : null;

    final mapping = r == null
        ? null
        : _mapper.map(r, waitingUser: pending.isNotEmpty);

    AgentChatInfo chatInfo(store.AgentChat chat) {
      final runtime = c.heldRuntimes
          .where((rt) => rt.chat.id == chat.id)
          .firstOrNull;
      final waiting = questions.forChat(chat.id).isNotEmpty;
      return AgentChatInfo(
        externalClient: chat.externalClient,
        id: chat.id,
        title: hide && !chat.isDraft
            ? '${l.gwDesigner}  ${chat.createdAt.toLocal().toString().substring(5, 16)}'
            : chat.title.trim().isEmpty
            ? c.initialChatName
            : chat.title,
        createdAt: chat.createdAt.toLocal(),
        lastActivityAt: chat.lastActivityAt?.toLocal(),
        canExport: !chat.isDraft && chat.sessionFile != null,
        state: waiting
            ? AgentChatState.waitingUser
            : runtime != null && (runtime.running || runtime.starting)
            ? AgentChatState.running
            : AgentChatState.idle,
      );
    }

    final workspace = c.selectedWorkspace;
    final tokenStats = agentMap(r?.stats['tokens']);
    final locale = Localizations.localeOf(context);
    final indexSource = r?.historyIndex;
    final indexContext = (r?.chat.id ?? '', locale);
    if (!identical(indexSource, _historyIndexSource) ||
        indexContext != _historyIndexContext) {
      _historyIndexSource = indexSource;
      _historyIndexContext = indexContext;
      _historyIndex = indexSource == null
          ? const []
          : agentHistoryIndexEntries(indexContext.$1, indexSource);
    }
    final turns = mapping?.turns ?? const <AgentTurn>[];
    final historyTurnsContext = (r?.displayHistoryUserOffset ?? 0, locale);
    if (!identical(turns, _historyTurnsSource) ||
        historyTurnsContext != _historyTurnsContext) {
      _historyTurnsSource = turns;
      _historyTurnsContext = historyTurnsContext;
      _historyEntries = agentHistoryEntries(
        turns,
        userOffset: historyTurnsContext.$1,
      );
    }

    final templates = r?.commands ?? const <Map<String, dynamic>>[];
    final textSkillDesc = l.textStudio_agentSkillDesc;
    final badge = designing
        ? AgentToggleBadge.none
        : ref.watch(textAgentToggleBadgeProvider);

    final now = DateTime.now();
    final greetTitle = now.hour < 12
        ? l.textStudio_agentGreetMorning
        : now.hour < 18
        ? l.textStudio_agentGreetAfternoon
        : l.textStudio_agentGreetEvening;

    final data = AgentViewData(
      now: now,
      projectBound: designing,
      concealReplies: hide,
      welcomeTitle: artwork
          ? l.gwImageDeskTitle
          : playtest
          ? l.gwTryDeskTitle
          : designing
          ? l.gwDesignerHello
          : greetTitle,
      welcomeSubtitle: artwork
          ? l.gwImageDeskHint
          : playtest
          ? l.gwTryDeskHint
          : designing
          ? l.gwDesignerHint
          : l.textStudio_agentGreetHint,
      workspace: AgentWorkspaceInfo(
        id: workspace?.id ?? '',
        name: designing
            ? l.gwDesigner
            : workspace?.name ?? c.initialWorkspaceName,
      ),
      chat: r == null
          ? AgentChatInfo(
              id: '',
              title: c.initialChatName,
              createdAt: DateTime.now(),
            )
          : chatInfo(r.chat),
      workspaces: [
        for (final w in c.workspaces)
          AgentWorkspaceInfo(id: w.id, name: w.name),
      ],
      chats: c.chats.map(chatInfo).toList(),
      localAction: AgentLocalAction.values
          .where((a) => a.name == r?.localAction)
          .firstOrNull,
      localActionRevision: r?.localActionRevision ?? 0,
      composer: AgentComposerData(
        suggestion: r?.composer.text.isEmpty == true ? r?.suggestion : null,
        text: r?.composer.text ?? '',
        attachments: [
          if (r != null)
            for (final a in r.composer.attachments)
              AgentAttachment(
                id: a.id,
                name: a.name,
                image: _resources.attachment(c.store, r.workspace, a),
                width: a.width,
                height: a.height,
                metadata: agentImageInfo(a.metadata),
              ),
        ],
        queue: [
          if (r != null)
            for (final q in r.composer.pending)
              AgentQueued(
                id: q['queueId'] as String,
                text: q['text'] as String? ?? '',
                kind: q['recovered'] == true
                    ? AgentQueueKind.recovered
                    : q['behavior'] == 'steer'
                    ? AgentQueueKind.steer
                    : AgentQueueKind.queued,
              ),
        ],
        pending: pending,
        blocked: blocked,
        canSend:
            blocked == null &&
            r != null &&
            !r.compacting &&
            (r.composer.text.trim().isNotEmpty ||
                r.composer.attachments.isNotEmpty),
        importing: r?.pendingImageCount ?? 0,
        canAttachCanvas: false,
        showAttachCanvas: false,
        enterSends: c.settings.enterToSend,
      ),
      thread: turns,
      history: historyOf(_historyEntries),
      historyIndex: historyOf(_historyIndex),
      historyVersion: r?.historyVersion,
      loadingHistoryIndex: r?.loadingHistoryIndex ?? false,
      detachedHistory: r?.detachedHistory ?? false,
      hasEarlierHistory: r?.displayHistoryCursor != null,
      loadingEarlierHistory: r?.loadingEarlierHistory ?? false,
      shelf: hide
          ? const AgentShelfData()
          : mapping?.shelf ?? const AgentShelfData(),
      memory: designing
          ? null
          : AgentMemoryData(
              globalInstructions: c.settings.globalInstructions,
              chatPrefix: r?.chat.systemPromptPrefix ?? '',
              projectRules: r == null ? '' : _resources.rules(r.workspace),
              activeSkills: const ['nai-text-studio'],
            ),
      usage: AgentUsageData(
        tokens: agentInt(r?.context['tokens']),
        window: r?.context['windowKnown'] == false
            ? null
            : agentInt(r?.context['contextWindow']),
        input: agentInt(tokenStats['input']),
        output: agentInt(tokenStats['output']),
        cacheRead: agentInt(tokenStats['cacheRead']),
        cacheWrite: agentInt(tokenStats['cacheWrite']),
        total: agentInt(tokenStats['total']),
        userMessages: agentInt(r?.stats['userMessages']),
        assistantMessages: agentInt(r?.stats['assistantMessages']),
        toolCalls: agentInt(r?.stats['toolCalls']),
        cacheWarming: AgentCacheWarmingData.fromJson(r?.cacheWarming ?? {}),
      ),
      models: [
        for (final p in config.providers.where((p) => p.enabled))
          for (final m in config.models.where(
            (m) =>
                m.providerId == p.id &&
                !m.isPlaceholder &&
                m.supportsTools != false,
          ))
            AgentModelOption(
              providerId: p.id,
              modelId: m.name,
              label: m.displayName.isEmpty ? m.name : m.displayName,
              provider: p.name,
              selected: selectedProviderId == p.id && selectedModelId == m.name,
              logoAsset: providerUsesMark(p) ? null : p.preset?.logoAsset,
              mark: providerUsesMark(p)
                  ? p.name.characters.take(2).toString().toUpperCase()
                  : null,
            ),
        for (final m in chatGpt.models)
          AgentModelOption(
            providerId: chatGptAgentProviderId,
            modelId: m.id,
            label: m.name,
            provider: chatGptAgentProviderName,
            selected: m == chatGptModel,
            logoAsset: 'openai',
            chatGptUsageUrl: chatGptAgentUsageUrl,
          ),
      ],
      thinking: AgentThinkingData(
        options: [for (final e in efforts) (e, reasoningEffortLabel(l, e))],
        selected: () {
          final currentEffort =
              c.settings.reasoningEffortFor(
                selectedProviderId,
                selectedModelId,
              ) ??
              c.settings.reasoningEffort;
          return efforts.contains(currentEffort)
              ? currentEffort
              : model?.reasoningEffort;
        }(),
        followsModel: !efforts.contains(
          c.settings.reasoningEffortFor(selectedProviderId, selectedModelId) ??
              c.settings.reasoningEffort,
        ),
      ),
      permission:
          AgentPermissionMode.values
              .where((m) => m.name == c.settings.permissionMode)
              .firstOrNull ??
          AgentPermissionMode.auto,
      bypassWarned: c.settings.bypassWarned,
      mentions: const [],
      skills: [
        if (!designing)
          AgentSkillOption(name: 'nai-text-studio', description: textSkillDesc),
      ],
      slashCommands: [
        if (!designing)
          AgentSlashCommand(
            kind: AgentSlashCommandKind.skill,
            name: 'nai-text-studio',
            description: textSkillDesc,
          ),
        for (final t in templates)
          AgentSlashCommand(
            kind: AgentSlashCommandKind.template,
            name: t['name'] as String,
            description: t['description'] as String,
            argumentHint: t['argumentHint'] as String?,
            source: t['source'] as String?,
          ),
        AgentSlashCommand(
          kind: AgentSlashCommandKind.builtin,
          name: 'new',
          description: l.ag_commandNew,
        ),
        AgentSlashCommand(
          kind: AgentSlashCommandKind.builtin,
          name: 'compact',
          description: l.ag_commandCompact,
          argumentHint: l.ag_commandCompactArgs,
        ),
        AgentSlashCommand(
          kind: AgentSlashCommandKind.builtin,
          name: 'model',
          description: l.ag_commandModel,
        ),
        AgentSlashCommand(
          kind: AgentSlashCommandKind.builtin,
          name: 'thinking',
          description: l.ag_commandThinking,
        ),
        AgentSlashCommand(
          kind: AgentSlashCommandKind.builtin,
          name: 'history',
          description: l.ag_commandHistory,
        ),
        AgentSlashCommand(
          kind: AgentSlashCommandKind.builtin,
          name: 'rename',
          description: l.ag_commandRename,
          argumentHint: l.ag_commandRenameArgs,
        ),
        AgentSlashCommand(
          kind: AgentSlashCommandKind.builtin,
          name: 'copy',
          description: l.ag_commandCopy,
        ),
        AgentSlashCommand(
          kind: AgentSlashCommandKind.builtin,
          name: 'export',
          description: l.ag_commandExport,
        ),
      ],
      status: r?.compacting == true
          ? AgentRunStatus.compacting
          : r?.starting == true
          ? AgentRunStatus.starting
          : pending.isNotEmpty
          ? AgentRunStatus.waitingUser
          : r?.waitingForSlot == true
          ? AgentRunStatus.waitingSlot
          : r?.running == true
          ? AgentRunStatus.working
          : AgentRunStatus.idle,
      retryProgress: r?.retryProgress,
      error: hide && r?.error != null
          ? l.ag_failed
          : r?.error ??
                (r?.composer.interrupted == true
                    ? l.naiAgent_interrupted
                    : null),
      notices: [
        if (!hide && r != null) ...[
          ...r.extensionNotices,
          ...r.extensionStatus.values,
          ...r.extensionWidgets.values.expand((v) => v),
        ],
      ],
      initError: c.initializationError,
      loading: r == null && !c.initialized,
      revision: _revision + (r?.uiRevision ?? 0),
      quick: rpDesigning
          ? [
              AgentQuickItem(
                id: 'rp-design-build',
                glyph: 'wand',
                title: l.rpDesignerBuildTitle,
                hint: l.rpDesignerBuildHint,
                prompt: l.rpDesignerBuildAsk,
              ),
              AgentQuickItem(
                id: 'rp-design-opening',
                glyph: 'pen',
                title: l.rpDesignerOpeningTitle,
                hint: l.rpDesignerOpeningHint,
                prompt: l.rpDesignerOpeningAsk,
              ),
              AgentQuickItem(
                id: 'rp-design-cast-lore',
                glyph: 'book',
                title: l.rpDesignerCastLoreTitle,
                hint: l.rpDesignerCastLoreHint,
                prompt: l.rpDesignerCastLoreAsk,
              ),
              AgentQuickItem(
                id: 'rp-design-panels',
                glyph: 'sliders',
                title: l.rpDesignerPanelDeckTitle,
                hint: l.rpDesignerPanelDeckHint,
                prompt: l.rpDesignerPanelDeckAsk,
              ),
            ]
          : artwork
          ? [
              AgentQuickItem(
                id: 'design-art',
                glyph: 'wand',
                title: l.gwImageBrief,
                hint: l.gwImageBriefHint,
                prompt: l.gwImageBriefAsk,
              ),
              AgentQuickItem(
                id: 'design-art-check',
                glyph: 'pen',
                title: l.gwImageCheck,
                hint: l.gwImageCheckHint,
                prompt: l.gwImageCheckAsk,
              ),
            ]
          : playtest
          ? [
              AgentQuickItem(
                id: 'design-play',
                glyph: 'wand',
                title: l.gwTrial,
                hint: l.gwTrialHint,
                prompt: l.gwTryDeskAsk,
              ),
            ]
          : designing
          ? [
              AgentQuickItem(
                id: 'design-discuss',
                glyph: 'wand',
                title: l.gwPlan,
                hint: l.gwPlanHint,
                prompt: l.gwPlanAsk,
              ),
              if (widget.surface == DesignSurface.start) ...[
                AgentQuickItem(
                  id: 'design-world',
                  glyph: 'book',
                  title: l.gwWorld,
                  hint: l.gwDraftWorldHint,
                  prompt: l.gwDraftWorldAsk,
                ),
                AgentQuickItem(
                  id: 'design-shop',
                  glyph: 'layers',
                  title: l.gwDraftShop,
                  hint: l.gwDraftShopHint,
                  prompt: l.gwDraftShopAsk,
                ),
                AgentQuickItem(
                  id: 'design-sidebar',
                  glyph: 'sliders',
                  title: l.gwDraftSide,
                  hint: l.gwDraftSideHint,
                  prompt: l.gwDraftSideAsk,
                ),
              ] else
                AgentQuickItem(
                  id: 'design-try',
                  glyph: 'pen',
                  title: l.gwTrial,
                  hint: l.gwTrialHint,
                  prompt: l.gwTrialAsk,
                ),
            ]
          : agentQuickItems(
              context.l10n,
              ref.watch(textAgentQuickMessagesProvider).items,
            ),
    );

    final actions = AgentActions(
      onClose: widget.onClose,
      onNewChat: () => _run(c.createChat),
      onSelectChat: (id) => _run(() => c.selectChat(id)),
      onRenameChat: (id, title) => _run(() => c.renameChat(id, title)),
      onDeleteChat: (id) async {
        try {
          return 'chat:${await c.deleteChat(id)}';
        } catch (_) {
          return null;
        }
      },
      onDeleteWorkspace: (id) async {
        try {
          return 'workspace:${await c.deleteWorkspace(id)}';
        } catch (_) {
          return null;
        }
      },
      onUndoDelete: (token) async {
        final separator = token.indexOf(':');
        if (separator <= 0 || separator == token.length - 1) return false;
        final id = token.substring(separator + 1);
        try {
          switch (token.substring(0, separator)) {
            case 'chat':
              await c.undoDeleteChat(id);
            case 'workspace':
              await c.undoDeleteWorkspace(id);
            default:
              return false;
          }
          return true;
        } catch (_) {
          return false;
        }
      },
      onSearchChats: (query) async {
        try {
          return [
            for (final hit in await c.searchChats(query))
              AgentChatHit(
                chatId: hit.chatId,
                title: hit.title.trim().isNotEmpty
                    ? hit.title
                    : c.chats
                              .where((chat) => chat.id == hit.chatId)
                              .map(chatInfo)
                              .firstOrNull
                              ?.title ??
                          c.initialChatName,
                snippet: hit.snippet,
              ),
          ];
        } catch (_) {
          return const <AgentChatHit>[];
        }
      },
      onSelectWorkspace: (id) => _run(() => c.selectWorkspace(id)),
      onCreateWorkspace: (name) => _run(() => c.createWorkspace(name)),
      onRenameWorkspace: (id, name) => _run(() => c.renameWorkspace(id, name)),
      onOpenWorkspaceFolder: () {
        if (r != null) {
          _background(
            () => FileExplorerUtils.openDirectory(r.workspace.directory.path),
          );
        }
      },
      onCompact: () => _run(() => c.compact()),
      onLoadEarlierHistory: r == null
          ? null
          : () => _run(() => c.loadEarlierHistory(r)),
      onLoadHistoryIndex: r == null
          ? null
          : () => _run(() => c.loadHistoryIndex(r)),
      onOpenHistoryEntry: r == null
          ? null
          : (entryId) => c.openHistoryEntry(r, entryId),
      onHistoryFollowChanged: r == null
          ? null
          : (following) => c.setHistoryFollowing(r, following),
      onExport: _export,
      onOpenSettings: _openSettings,
      onOpenSettingAt: (section, anchor) => context.go(
        Uri(
          path: AppRoutes.settings,
          queryParameters: {'section': section, 'anchor': anchor},
        ).toString(),
      ),
      onSelectSlashCommand: (command) async {
        if (command.executesOnSelect) {
          return _run(
            () => c.sendSlashCommand(
              '/${command.name}',
              clearComposer: true,
              onAction: _slashAction,
            ),
          );
        }
        return _run(() => c.saveComposer(command.insertion));
      },
      onAcceptSuggestion: () => _run(c.acceptSuggestion),
      onComposerChanged: (text) =>
          _background(() => c.updateComposerDraft(text)),
      onSend: ({required steer}) async {
        if (!data.composer.canSend) return false;
        final text = c.selected?.composer.text ?? '';
        if (NaiAgentWorkspaceController.isBuiltinSlashCommand(text)) {
          return await c.sendSlashCommand(text, onAction: _slashAction) ??
              false;
        }
        return _run(() => c.send(steer: steer));
      },
      onStop: () => _run(c.stop),
      onRetryNow: r == null ? null : (id) => _run(() => c.retryNow(r, id)),
      onPickImages: _pickTextAgentImages,
      onAttachCanvas: () async => false,
      onAttachImage: (_) async => false,
      onImageAction: (_, _) async => false,
      onPaste: _pasteTextAgentImages,
      onRemoveAttachment: (id) => _run(() => c.removeAttachment(id)),
      onEditQueued: (id, text) => _run(() => c.editQueue(id, text: text)),
      onSteerQueued: (id) => _run(() => c.editQueue(id, steer: true)),
      onWithdrawQueued: (id) => _run(() => c.editQueue(id, remove: true)),
      onRestoreQueued: (id) => _run(() => c.restorePending(id)),
      onResendFrom: (entryId, text, keep) async {
        if (r == null ||
            !identical(c.selected, r) ||
            r.running ||
            r.starting ||
            r.pendingSends > 0) {
          return false;
        }
        final indexes = agentUserImagePartIndexes(r, entryId, keep);
        if (indexes == null) return false;
        return _run(
          () => c.resendFrom(entryId, text, keepImagePartIndexes: indexes),
        );
      },
      onRegenerate: () async {
        final user = mapping?.turns.lastOrNull?.user;
        final id = user?.entryId;
        if (id == null ||
            r == null ||
            !identical(c.selected, r) ||
            r.running ||
            r.starting ||
            r.pendingSends > 0) {
          return false;
        }
        final message = r.userMessageForEntry(id);
        if (message == null) return false;
        return _run(
          () => c.resendFrom(
            id,
            stripAgentAttachmentManifest(agentMessageText(message)),
            keepImagePartIndexes: const [],
          ),
        );
      },
      onRetryError: () async {
        if (r == null ||
            !identical(c.selected, r) ||
            r.running ||
            r.starting ||
            r.pendingSends > 0) {
          return false;
        }
        return _run(c.retryFromBreakpoint);
      },
      onAnswer: questions.answer,
      onCancelAsk: questions.cancel,
      onApprove: (id, option) {
        final q = r == null
            ? null
            : questions.forChat(r.chat.id).where((q) => q.id == id).firstOrNull;
        if (q != null && q.questions.isNotEmpty) {
          questions.answer(id, {q.questions.first.id: option});
        }
      },
      onCancelApproval: questions.cancel,
      onDecideGate: (_, {required confirm}) {},
      onUndoDiff: (_) async => false,
      onUndoDiffs: (_) async => false,
      onRevealImage: (_) {},
      onOpenFile: (id) {
        final path = mapping?.files[id];
        if (path != null) _openLink(path);
      },
      onOpenLink: _openLink,
      onSelectModel: (providerId, modelId) => _run(
        () => c.updateSettings({'providerId': providerId, 'modelId': modelId}),
      ),
      onOpenModelSettings: () => _openSettings(models: true),
      onThinking: (effort) => _run(() async {
        if (selectedProviderId.isNotEmpty &&
            selectedModelId.isNotEmpty &&
            (c.settings.providerId.isEmpty || c.settings.modelId.isEmpty)) {
          await c.updateSettings({
            'providerId': selectedProviderId,
            'modelId': selectedModelId,
            'reasoningEfforts': {
              jsonEncode([selectedProviderId, selectedModelId]): effort,
            },
          });
          return true;
        }
        await c.setReasoningEffort(
          effort,
          providerId: c.settings.providerId,
          modelId: c.settings.modelId,
        );
        return true;
      }),
      onPermission: (mode) =>
          _run(() => c.updateSettings({'permissionMode': mode.name})),
      onSilenceBypass: () async {
        try {
          await c.updateSettings({'bypassWarned': true});
          return true;
        } catch (_) {
          return false;
        }
      },
      onRefreshUsage: () async {
        if (r != null) await c.refreshUsage(r);
      },
      onDismissNotices: () {
        if (r != null) c.dismissExtensionNotices(r);
      },
      onRetryInit: () => _background(() async {
        c.initializationError = null;
        try {
          await c.initialize();
        } catch (error) {
          c.initializationFailed(error);
        }
      }),
      onEditMemory: (target) {
        if (target != AgentMemoryTarget.chatPrefix) {
          _openSettings();
          return;
        }
        final edited = r?.chat;
        if (edited == null) return;
        _background(() async {
          final text = await showSettingsDialog<String>(
            context,
            (_) => SettingsTextDialog(
              title: l.ag_memoryChatPrefix,
              subtitle: l.ag_memoryChatPrefixHint,
              initial: edited.systemPromptPrefix,
              maxLines: 12,
            ),
          );
          if (text != null) await c.setChatPromptPrefix(edited, text);
        });
      },
    );

    return MetaData(
      metaData: GlobalDropHandler.excludedRegion,
      behavior: HitTestBehavior.opaque,
      child: AgentPanel(
        key: ValueKey('text-agent-${data.workspace.id}'),
        data: data,
        actions: actions,
        slots: AgentSlots(
          workRole: designing ? AgentWorkRole.designer : AgentWorkRole.general,
          showHeaderMark: !designing,
          headerMark: designing ? null : AgentStatusMark(badge: badge),
          draftCard: designing ? null : const _TextAgentStoryCard(),
          dropTarget: (_, hover, child) => r == null
              ? child
              : NaiAgentDropTarget(
                  controller: c,
                  runtime: r,
                  onHighlight: hover,
                  child: child,
                ),
        ),
      ),
    );
  }

  /// 故事专属组件工匠态：直接复用同一个 [AgentPanel]，连接该故事持久化的
  /// `board_agent` 会话（`story.boardAgentSessionFile`），不污染常规 Text Agent 历史。
  Widget _buildSceneForgePanel({
    required BuildContext context,
    required TextSceneForgeTarget target,
    required TextStory story,
    required TextStoryBoardCard? card,
    required TextSceneForgeSessionController session,
    required PromptAssistantConfigState config,
    required NaiAgentChatGpt chatGpt,
    required bool enterToSend,
  }) {
    final l = context.l10n;
    final ui = context.ui;
    final rt = session.runtime;
    final mapping = rt == null ? null : _mapper.map(rt);
    final turns = mapping?.turns ?? const <AgentTurn>[];
    final tokenStats = agentMap(rt?.stats['tokens']);

    final selectedProviderId = session.providerId;
    final selectedModelId = session.modelId;
    final provider = config.providers
        .where((p) => p.enabled && p.id == selectedProviderId)
        .firstOrNull;
    final model = config.models
        .where(
          (m) =>
              m.providerId == provider?.id &&
              m.name == selectedModelId &&
              !m.isPlaceholder &&
              m.supportsTools != false,
        )
        .firstOrNull;
    final chatGptModel = selectedProviderId == chatGptAgentProviderId
        ? chatGpt.models.where((m) => m.id == selectedModelId).firstOrNull
        : null;
    final efforts =
        chatGptModel?.efforts ??
        (provider == null || model == null
            ? <String>[]
            : naiAgentReasoningEfforts(provider, model));
    final blocked = model == null && chatGptModel == null
        ? AgentSendBlock.noModel
        : rt?.starting == true
        ? AgentSendBlock.starting
        : null;

    final focusTitle = (card != null && card.title.isNotEmpty)
        ? card.title
        : (target.cardTitle != null && target.cardTitle!.isNotEmpty)
        ? target.cardTitle!
        : l.textStudio_tabBoard;
    final lastAt = (card?.updatedAt ?? story.updatedAt).toLocal();
    final forgeChat = AgentChatInfo(
      id: rt?.chat.id ?? 'board_${story.id}',
      title: focusTitle,
      createdAt: lastAt,
      lastActivityAt: lastAt,
      state: rt != null && (rt.running || rt.starting)
          ? AgentChatState.running
          : AgentChatState.idle,
    );

    final isZh = Localizations.localeOf(context).languageCode.startsWith('zh');
    final forgeQuick = isZh
        ? const [
            AgentQuickItem(
              id: 'forge-pixel',
              glyph: 'wand',
              title: '升级 3D 像素微场景 / SVG',
              hint: '为当前场景或卡片重绘细腻的像素光影、矢量图或交互地图，兼容深浅主题',
              prompt:
                  '请检查当前故事的面板与聚焦卡片，保留既有状态与动作接口，将视觉表现升级为更具景深层次的 3D 像素风或精致 SVG 图形，并确保深浅主题与大小窗都清晰可读。',
            ),
            AgentQuickItem(
              id: 'forge-order',
              glyph: 'pen',
              title: '整理面板卡片与显示顺序',
              hint: '重排卡片优先级、补充状态数值条或任务清单，让右侧面板一目了然',
              prompt:
                  '请读取当前故事面板的全部卡片，帮我把最重要、最高频查看的状态卡排到顶部，整理多余或凌乱的字段，并用 board_reorder 排出最清爽的阅读顺序。',
            ),
            AgentQuickItem(
              id: 'forge-layout',
              glyph: 'search',
              title: '优化小窗 / 大窗互动与排版',
              hint: '增加局部切换控件并适配 310px 侧栏与独立大窗，杜绝裁切重叠',
              prompt:
                  '请检查并优化当前动态组件或面板卡片的响应式排版：在 310px 侧栏紧凑形态下突出核心状态与互动按钮，独立大窗展开完整图例与细节，并消除文字裁切或重叠。',
            ),
          ]
        : const [
            AgentQuickItem(
              id: 'forge-pixel',
              glyph: 'wand',
              title: 'Upgrade 3D Pixel Scene / SVG',
              hint: 'Enhance canvas depth, vector art, and theme adaptation',
              prompt:
                  'Inspect the story board and focused card, keep all existing state keys and storyHost actions, and upgrade visuals with rich 3D pixel depth or refined SVG art that adapts cleanly to dark and light themes.',
            ),
            AgentQuickItem(
              id: 'forge-order',
              glyph: 'pen',
              title: 'Organize Cards & Reorder Board',
              hint:
                  'Prioritize key status/meters cards and tidy layout with board_reorder',
              prompt:
                  'List all board cards for this story, tidy redundant fields, and use board_reorder to put the most important live status and clue cards at the top in a clean reading order.',
            ),
            AgentQuickItem(
              id: 'forge-layout',
              glyph: 'search',
              title: 'Tune Compact + Popout Layout',
              hint: 'Keep both 310px docked and 740px floating views crisp',
              prompt:
                  'Optimize responsive layout and local storyHost.setState controls so the 310px docked stage stays uncluttered while the popped-out floating window reveals full legends and spatial detail with zero clipping.',
            ),
          ];

    final data = AgentViewData(
      now: DateTime.now(),
      welcomeTitle: l.textStudio_sceneForgeBannerTitle(focusTitle),
      welcomeSubtitle: l.textStudio_sceneForgeBannerSub(story.title),
      workspace: AgentWorkspaceInfo(
        id: 'scene_forge_${story.id}',
        name: story.title,
      ),
      chat: forgeChat,
      workspaces: [
        AgentWorkspaceInfo(id: 'scene_forge_${story.id}', name: story.title),
      ],
      chats: [forgeChat],
      composer: AgentComposerData(
        text: rt?.composer.text ?? '',
        attachments: [
          if (rt != null)
            for (final a in rt.composer.attachments)
              AgentAttachment(
                id: a.id,
                name: a.name,
                image: session.attachmentPreview(a.id),
                width: a.width,
                height: a.height,
                metadata: agentImageInfo(a.metadata),
              ),
        ],
        queue: const [],
        pending: const [],
        blocked: blocked,
        canSend:
            blocked == null &&
            rt != null &&
            !rt.running &&
            (rt.composer.text.trim().isNotEmpty ||
                rt.composer.attachments.isNotEmpty),
        importing: rt?.pendingImageCount ?? 0,
        canAttachCanvas: false,
        showAttachCanvas: false,
        enterSends: enterToSend,
      ),
      thread: turns,
      shelf: mapping?.shelf ?? const AgentShelfData(),
      memory: null,
      usage: AgentUsageData(
        tokens: agentInt(rt?.context['tokens']),
        window: rt?.context['windowKnown'] == false
            ? null
            : agentInt(rt?.context['contextWindow']),
        input: agentInt(tokenStats['input']),
        output: agentInt(tokenStats['output']),
        cacheRead: agentInt(tokenStats['cacheRead']),
        cacheWrite: agentInt(tokenStats['cacheWrite']),
        total: agentInt(tokenStats['total']),
        userMessages: agentInt(rt?.stats['userMessages']),
        assistantMessages: agentInt(rt?.stats['assistantMessages']),
        toolCalls: agentInt(rt?.stats['toolCalls']),
        cacheWarming: AgentCacheWarmingData.fromJson(rt?.cacheWarming ?? {}),
      ),
      models: [
        for (final p in config.providers.where((p) => p.enabled))
          for (final m in config.models.where(
            (m) =>
                m.providerId == p.id &&
                !m.isPlaceholder &&
                m.supportsTools != false,
          ))
            AgentModelOption(
              providerId: p.id,
              modelId: m.name,
              label: m.displayName.isEmpty ? m.name : m.displayName,
              provider: p.name,
              selected: selectedProviderId == p.id && selectedModelId == m.name,
              logoAsset: providerUsesMark(p) ? null : p.preset?.logoAsset,
              mark: providerUsesMark(p)
                  ? p.name.characters.take(2).toString().toUpperCase()
                  : null,
            ),
        for (final m in chatGpt.models)
          AgentModelOption(
            providerId: chatGptAgentProviderId,
            modelId: m.id,
            label: m.name,
            provider: chatGptAgentProviderName,
            selected: m == chatGptModel,
            logoAsset: 'openai',
            chatGptUsageUrl: chatGptAgentUsageUrl,
          ),
      ],
      thinking: AgentThinkingData(
        options: [for (final e in efforts) (e, reasoningEffortLabel(l, e))],
        selected: efforts.contains(session.reasoningEffort)
            ? session.reasoningEffort
            : model?.reasoningEffort,
        followsModel: !efforts.contains(session.reasoningEffort),
      ),
      permission: AgentPermissionMode.values.byName(
        session.panelPermission.permissionMode,
      ),
      bypassWarned: session.panelPermission.bypassWarned,
      permissionLocked: session.target != target || rt == null || rt.starting,
      mentions: const [],
      skills: const [],
      slashCommands: const [],
      status: rt?.starting == true
          ? AgentRunStatus.starting
          : rt?.waitingForSlot == true
          ? AgentRunStatus.waitingSlot
          : rt?.running == true
          ? AgentRunStatus.working
          : AgentRunStatus.idle,
      retryProgress: rt?.retryProgress,
      error: rt?.error,
      loading: rt == null,
      revision: _revision + (rt?.uiRevision ?? 0),
      quick: forgeQuick,
    );

    void exitForgeMode() {
      ref.read(textSceneForgeTargetProvider.notifier).state = null;
    }

    final actions = AgentActions(
      onClose: () {
        exitForgeMode();
        widget.onClose();
      },
      onNewChat: () async => false,
      onSelectChat: (_) async => false,
      onRenameChat: (_, _) async => false,
      onDeleteChat: (_) async => null,
      onDeleteWorkspace: (_) async => null,
      onUndoDelete: (_) async => false,
      onSearchChats: (_) async => const [],
      onSelectWorkspace: (_) async => false,
      onCreateWorkspace: (_) async => false,
      onRenameWorkspace: (_, _) async => false,
      onOpenWorkspaceFolder: () {
        if (rt != null) {
          _background(
            () => FileExplorerUtils.openDirectory(rt.workspace.directory.path),
          );
        }
      },
      onCompact: () async => false,
      onExport: () async => false,
      onOpenSettings: _openSettings,
      onOpenSettingAt: (section, anchor) => context.go(
        Uri(
          path: AppRoutes.settings,
          queryParameters: {'section': section, 'anchor': anchor},
        ).toString(),
      ),
      onSelectSlashCommand: (_) async => false,
      onAcceptSuggestion: () async => false,
      onComposerChanged: session.updateComposerDraft,
      onSend: ({required steer}) => session.send(steer: steer),
      onStop: session.stop,
      onRetryNow: rt == null ? null : (id) => _run(() => session.retryNow(id)),
      onPickImages: () => _pickForgeImages(session),
      onAttachCanvas: () async => false,
      onAttachImage: (_) async => false,
      onImageAction: (_, _) async => false,
      onPaste: () => _pasteForgeImages(session),
      onRemoveAttachment: (id) => _run(() => session.removeAttachment(id)),
      onEditQueued: (_, _) async => false,
      onSteerQueued: (_) async => false,
      onWithdrawQueued: (_) async => false,
      onRestoreQueued: (_) async => false,
      onResendFrom: (entryId, text, _) => session.resendFrom(entryId, text),
      onRegenerate: () {
        final lastUser = mapping?.turns.lastOrNull?.user;
        return session.regenerate(
          entryId: lastUser?.entryId,
          fallbackText: lastUser?.text,
        );
      },
      onRetryError: () {
        final lastUser = mapping?.turns.lastOrNull?.user;
        return session.retryFromBreakpoint(
          entryId: lastUser?.entryId,
          fallbackText: lastUser?.text,
        );
      },
      onAnswer: (_, _) {},
      onCancelAsk: (_) {},
      onApprove: (_, _) {},
      onCancelApproval: (_) {},
      onDecideGate: (_, {required confirm}) {},
      onUndoDiff: (_) async => false,
      onUndoDiffs: (_) async => false,
      onRevealImage: (_) {},
      onOpenFile: (_) {},
      onOpenLink: _openLink,
      onSelectModel: session.selectModel,
      onOpenModelSettings: () => _openSettings(models: true),
      onThinking: session.selectThinking,
      onPermission: (mode) async =>
          target == session.target &&
          await session.updatePanelPermission(mode: mode.name),
      onSilenceBypass: () async =>
          target == session.target &&
          await session.updatePanelPermission(warned: true),
      onRefreshUsage: session.refreshUsage,
      onDismissNotices: () {},
      onRetryInit: () => unawaited(session.openTarget(target)),
      onEditMemory: (_) {},
    );

    return MetaData(
      metaData: GlobalDropHandler.excludedRegion,
      behavior: HitTestBehavior.opaque,
      child: AgentPanel(
        key: ValueKey('text-agent-forge-${story.id}'),
        data: data,
        actions: actions,
        slots: AgentSlots(
          workRole: AgentWorkRole.designer,
          headerMark: SizedBox(
            key: const Key('text-agent-forge-mark'),
            width: 24,
            height: 24,
            child: Center(
              child: SceneForgeIcon(
                size: 20,
                color: maintenanceAccentColor(ui),
              ),
            ),
          ),
          scopedBanner: _SceneForgeScopedBanner(
            storyTitle: story.title,
            cardTitle: focusTitle,
            canRollback: card?.canRollbackScene ?? false,
            onRollback: () {
              if (card != null) {
                ref
                    .read(textStudioControllerProvider.notifier)
                    .rollbackBoardSceneHtml(card.id);
              }
            },
            onExit: exitForgeMode,
          ),
          dropTarget: (_, hover, child) => rt == null
              ? child
              : NaiAgentGenericDropTarget(
                  onImportSources: (sources) =>
                      _importForgeImageSources(session, rt, sources),
                  isStillActive: () => identical(session.runtime, rt),
                  onHighlight: hover,
                  child: child,
                ),
        ),
      ),
    );
  }

  /// 写作工坊右侧「常驻资料员（暖棕书脊图书馆）」面板：复用真实方案 B [AgentPanel]。
  Widget _buildWritingArchivistPanel({
    required BuildContext context,
    required PromptAssistantConfigState config,
    required NaiAgentChatGpt chatGpt,
    required bool enterToSend,
  }) {
    final ui = context.ui;
    final l = context.l10n;
    final ws = ref.watch(writingStudioControllerProvider);
    final wsCtrl = ref.read(writingStudioControllerProvider.notifier);
    final project = ws.activeProject;
    final archAccent = WritingArchivistPalette.accent(ui);
    final archText = WritingArchivistPalette.text(ui);

    if (project == null || !project.archivistEnabled) {
      return ColoredBox(
        color: ui.panel,
        child: Column(
          children: [
            Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: ui.border)),
              ),
              child: Row(
                children: [
                  WritingArchivistIcon(size: 15, color: archAccent),
                  const SizedBox(width: 7),
                  Text(
                    '常驻资料员',
                    style: UiText.sans(
                      13,
                      weight: FontWeight.w600,
                      color: ui.ink,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: widget.onClose,
                    icon: Icon(Icons.close_rounded, size: 16, color: ui.muted),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 12,
                    children: [
                      WritingArchivistIcon(
                        size: 28,
                        color: archAccent.withValues(alpha: 0.7),
                      ),
                      Text(
                        project == null ? '请先在左侧挂载或新建写作项目' : '当前处于单主笔直管模式',
                        style: UiText.sans(
                          13.5,
                          weight: FontWeight.w600,
                          color: ui.ink,
                        ),
                      ),
                      Text(
                        project == null
                            ? '载入本地书稿目录后，右侧将自动激活专属常驻资料员替你维护事实索引与查证行号。'
                            : '已关闭独立资料员，所有查阅与索引维护由中央主笔直接完成。随时可在此重新开启。',
                        textAlign: TextAlign.center,
                        style: UiText.sans(
                          12,
                          color: ui.muted,
                        ).copyWith(height: 1.6),
                      ),
                      if (project != null)
                        OutlinedButton(
                          onPressed: () =>
                              unawaited(wsCtrl.setArchivistEnabled(true)),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(
                              color: WritingArchivistPalette.border(ui),
                            ),
                            backgroundColor: WritingArchivistPalette.soft(ui),
                          ),
                          child: Text(
                            '重新开启独立资料员',
                            style: UiText.sans(
                              12,
                              weight: FontWeight.w600,
                              color: archText,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final session = ref.watch(writingArchivistSessionProvider);
    final rt = session.runtime;
    final target = session.target;
    final snap = ws.snapshot;
    final world = ws.activeWorld.isEmpty ? project.name : ws.activeWorld;
    final indexRel =
        snap?.indexPath ??
        (project.kind == WritingProjectKind.series
            ? '资料/$world.md'
            : '资料/索引.md');

    final selectedProviderId = session.providerId;
    final selectedModelId = session.modelId;
    final provider = config.providers
        .where((p) => p.enabled && p.id == selectedProviderId)
        .firstOrNull;
    final model = config.models
        .where(
          (m) =>
              m.providerId == provider?.id &&
              m.name == selectedModelId &&
              !m.isPlaceholder &&
              m.supportsTools != false,
        )
        .firstOrNull;
    final chatGptModel = selectedProviderId == chatGptAgentProviderId
        ? chatGpt.models.where((m) => m.id == selectedModelId).firstOrNull
        : null;
    final efforts =
        chatGptModel?.efforts ??
        (provider == null || model == null
            ? <String>[]
            : naiAgentReasoningEfforts(provider, model));
    final blocked = model == null && chatGptModel == null
        ? AgentSendBlock.noModel
        : rt?.starting == true
        ? AgentSendBlock.starting
        : null;

    final mapping = rt == null ? null : _mapper.map(rt, waitingUser: false);
    final turns = mapping?.turns ?? const <AgentTurn>[];
    final tokenStats = agentMap(rt?.stats['tokens']);

    final archive = ref.watch(writingStudioServiceProvider);
    const mainChatId = 'archivist_main';
    final worldAudits = project.auditSessions
        .where((a) => a.world == world || a.world.isEmpty)
        .toList();
    final mainChat = AgentChatInfo(
      id: mainChatId,
      title: '常驻资料员 · $world',
      createdAt: project.createdAt.toLocal(),
      lastActivityAt: project.updatedAt.toLocal(),
      state:
          ws.archivistBusy ||
              (target != null &&
                  !target.isReadOnlyAudit &&
                  rt != null &&
                  (rt.running || rt.starting))
          ? AgentChatState.running
          : AgentChatState.idle,
    );
    final auditChats = [
      for (final a in worldAudits)
        AgentChatInfo(
          id: a.id,
          title: '体检 · ${a.title}（${a.findingCount} 疑点）',
          createdAt: a.createdAt.toLocal(),
          lastActivityAt: a.createdAt.toLocal(),
          state:
              target?.auditSessionId == a.id &&
                  rt != null &&
                  (rt.running || rt.starting)
              ? AgentChatState.running
              : AgentChatState.idle,
        ),
    ];
    final activeChat = target?.isReadOnlyAudit == true
        ? (auditChats
                  .where((c) => c.id == target!.auditSessionId)
                  .firstOrNull ??
              mainChat)
        : mainChat;

    // 产物标签页：展示本世界 `资料/` 索引与 `世界图鉴/`，点击直接在中央舞台打开
    final shelfFiles = <AgentFile>[
      if (snap?.indexPath != null)
        AgentFile(
          id: snap!.indexPath!,
          name: snap.indexPath!,
          note: snap.indexCoverageLabel.isNotEmpty
              ? '已收录 ${snap.indexCoverageLabel}'
              : '资料主索引',
        ),
      for (final comp in snap?.compendiumFiles ?? const <String>[])
        AgentFile(id: comp, name: comp, note: '世界图鉴'),
      if (snap?.outlinePath != null)
        AgentFile(
          id: snap!.outlinePath!,
          name: snap.outlinePath!,
          note: '只读参考 · 大纲',
        ),
    ];

    void openWritingLinkOrPath(String raw) {
      final decoded = Uri.decodeFull(raw.trim());
      final locs = WritingStudioService.extractLocationsFromText(
        decoded,
        chapters: snap?.chapters ?? const [],
      );
      if (locs.isNotEmpty) {
        unawaited(wsCtrl.jumpToLocation(locs.first));
        return;
      }
      if (decoded.endsWith('.md') || decoded.endsWith('.txt')) {
        unawaited(wsCtrl.openDocument(decoded));
        return;
      }
      _openLink(raw);
    }

    final data = AgentViewData(
      now: DateTime.now(),
      welcomeTitle: target?.isReadOnlyAudit == true
          ? '只读并发体检 · ${target!.auditTitle ?? '分片'}'
          : '常驻资料员 · $world',
      welcomeSubtitle: target?.isReadOnlyAudit == true
          ? '只读分片上下文彻底隔离，可继续追问疑点与精确行号。'
          : '专职维护 $indexRel 事实索引与跨章考据，正文严格只读。',
      workspace: AgentWorkspaceInfo(
        id: 'writing_archivist_${project.id}',
        name: '${project.name} · $world',
      ),
      chat: activeChat,
      workspaces: [
        AgentWorkspaceInfo(
          id: 'writing_archivist_${project.id}',
          name: '${project.name} · $world',
        ),
      ],
      chats: [mainChat, ...auditChats],
      composer: AgentComposerData(
        text: rt?.composer.text ?? '',
        attachments: const [],
        queue: const [],
        pending: const [],
        blocked: blocked,
        canSend:
            blocked == null &&
            rt != null &&
            !rt.running &&
            !rt.compacting &&
            rt.composer.text.trim().isNotEmpty,
        importing: 0,
        canAttachCanvas: false,
        showAttachCanvas: false,
        enterSends: enterToSend,
      ),
      thread: turns,
      history: agentHistoryEntries(turns),
      shelf: AgentShelfData(
        groups: mapping?.shelf.groups ?? const [],
        files: [...shelfFiles, ...(mapping?.shelf.files ?? const [])],
      ),
      memory: null,
      usage: AgentUsageData(
        tokens: agentInt(rt?.context['tokens']),
        window: rt?.context['windowKnown'] == false
            ? null
            : agentInt(rt?.context['contextWindow']),
        input: agentInt(tokenStats['input']),
        output: agentInt(tokenStats['output']),
        cacheRead: agentInt(tokenStats['cacheRead']),
        cacheWrite: agentInt(tokenStats['cacheWrite']),
        total: agentInt(tokenStats['total']),
        userMessages: agentInt(rt?.stats['userMessages']),
        assistantMessages: agentInt(rt?.stats['assistantMessages']),
        toolCalls: agentInt(rt?.stats['toolCalls']),
        cacheWarming: AgentCacheWarmingData.fromJson(rt?.cacheWarming ?? {}),
      ),
      models: [
        for (final p in config.providers.where((p) => p.enabled))
          for (final m in config.models.where(
            (m) =>
                m.providerId == p.id &&
                !m.isPlaceholder &&
                m.supportsTools != false,
          ))
            AgentModelOption(
              providerId: p.id,
              modelId: m.name,
              label: m.displayName.isEmpty ? m.name : m.displayName,
              provider: p.name,
              selected: selectedProviderId == p.id && selectedModelId == m.name,
              logoAsset: providerUsesMark(p) ? null : p.preset?.logoAsset,
              mark: providerUsesMark(p)
                  ? p.name.characters.take(2).toString().toUpperCase()
                  : null,
            ),
        for (final m in chatGpt.models)
          AgentModelOption(
            providerId: chatGptAgentProviderId,
            modelId: m.id,
            label: m.name,
            provider: chatGptAgentProviderName,
            selected: m == chatGptModel,
            logoAsset: 'openai',
            chatGptUsageUrl: chatGptAgentUsageUrl,
          ),
      ],
      thinking: AgentThinkingData(
        options: [for (final e in efforts) (e, reasoningEffortLabel(l, e))],
        selected: efforts.contains(session.reasoningEffort)
            ? session.reasoningEffort
            : model?.reasoningEffort,
        followsModel: !efforts.contains(session.reasoningEffort),
      ),
      permission: target?.isReadOnlyAudit == true || project.agentReadOnly
          ? AgentPermissionMode.readonly
          : AgentPermissionMode.values.byName(
              session.panelPermission.permissionMode,
            ),
      bypassWarned: session.panelPermission.bypassWarned,
      permissionLocked:
          target == null ||
          target.isReadOnlyAudit ||
          project.agentReadOnly ||
          rt == null ||
          rt.starting,
      mentions: const [],
      skills: const [],
      slashCommands: const [],
      status: rt?.compacting == true
          ? AgentRunStatus.compacting
          : rt?.starting == true
          ? AgentRunStatus.starting
          : rt?.waitingForSlot == true
          ? AgentRunStatus.waitingSlot
          : (rt?.running == true || ws.archivistBusy)
          ? AgentRunStatus.working
          : AgentRunStatus.idle,
      retryProgress: rt?.retryProgress,
      error: rt?.error,
      loading: rt == null,
      revision: _revision + (rt?.uiRevision ?? 0),
      // 严禁在资料员输入栏上方展示快捷胶囊条
      quick: const [],
    );

    final actions = AgentActions(
      onClose: widget.onClose,
      onNewChat: () async {
        await wsCtrl.resetArchivistSession();
        await session.reloadCurrentSession();
        return true;
      },
      onSelectChat: (id) async {
        wsCtrl.selectAuditSession(id == mainChatId ? null : id);
        return true;
      },
      onRenameChat: (_, _) async => false,
      onDeleteChat: (_) async => null,
      onDeleteWorkspace: (_) async => null,
      onUndoDelete: (_) async => false,
      onSearchChats: (query) async {
        final q = query.trim().toLowerCase();
        final hits = <AgentChatHit>[];
        if (q.isEmpty) return hits;
        final files = {
          mainChatId: project.archivistSessionFor(world),
          for (final audit in worldAudits) audit.id: audit.sessionFile,
        };
        for (final chat in [mainChat, ...auditChats]) {
          final history = await archive.loadWriterTurns(files[chat.id]);
          final line = history.turns
              .expand((turn) => [turn.userText, turn.assistantText])
              .expand((text) => text.split('\n'))
              .where((s) => s.toLowerCase().contains(q))
              .firstOrNull;
          if (line != null) {
            hits.add(
              AgentChatHit(
                chatId: chat.id,
                title: chat.title,
                snippet: line.trim(),
              ),
            );
          }
        }
        return hits;
      },
      onSelectWorkspace: (_) async => false,
      onCreateWorkspace: (_) async => false,
      onRenameWorkspace: (_, _) async => false,
      onOpenWorkspaceFolder: () =>
          _background(() => FileExplorerUtils.openDirectory(project.rootPath)),
      onCompact: session.compact,
      onExport: () async => false,
      onOpenSettings: _openSettings,
      onOpenSettingAt: (section, anchor) => context.go(
        Uri(
          path: AppRoutes.settings,
          queryParameters: {'section': section, 'anchor': anchor},
        ).toString(),
      ),
      onSelectSlashCommand: (_) async => false,
      onAcceptSuggestion: () async => false,
      onComposerChanged: session.updateComposerDraft,
      onSend: ({required steer}) => session.send(steer: steer),
      onStop: session.stop,
      onRetryNow: rt == null ? null : (id) => _run(() => session.retryNow(id)),
      onPickImages: () async => false,
      onAttachCanvas: () async => false,
      onAttachImage: (_) async => false,
      onImageAction: (_, _) async => false,
      onPaste: () async {
        final clip = await Clipboard.getData(Clipboard.kTextPlain);
        return clip?.text;
      },
      onRemoveAttachment: (_) async => false,
      onEditQueued: (_, _) async => false,
      onSteerQueued: (_) async => false,
      onWithdrawQueued: (_) async => false,
      onRestoreQueued: (_) async => false,
      onResendFrom: (entryId, text, _) => session.resendFrom(entryId, text),
      onRegenerate: () {
        final lastUser = mapping?.turns.lastOrNull?.user;
        return session.regenerate(
          entryId: lastUser?.entryId,
          fallbackText: lastUser?.text,
        );
      },
      onRetryError: () {
        final lastUser = mapping?.turns.lastOrNull?.user;
        return session.retryFromBreakpoint(
          entryId: lastUser?.entryId,
          fallbackText: lastUser?.text,
        );
      },
      onAnswer: (_, _) {},
      onCancelAsk: (_) {},
      onApprove: (_, _) {},
      onCancelApproval: (_) {},
      onDecideGate: (_, {required confirm}) {},
      onUndoDiff: (_) async => false,
      onUndoDiffs: (_) async => false,
      onRevealImage: (_) {},
      onOpenFile: openWritingLinkOrPath,
      onOpenLink: openWritingLinkOrPath,
      onSelectModel: session.selectModel,
      onOpenModelSettings: () => _openSettings(models: true),
      onThinking: session.selectThinking,
      onPermission: (mode) async =>
          target == session.target &&
          await session.updatePanelPermission(mode: mode.name),
      onSilenceBypass: () async =>
          target == session.target &&
          await session.updatePanelPermission(warned: true),
      onRefreshUsage: session.refreshUsage,
      onDismissNotices: () {},
      onRetryInit: () => unawaited(session.reloadCurrentSession()),
      onEditMemory: (_) {},
    );

    return MetaData(
      metaData: GlobalDropHandler.excludedRegion,
      behavior: HitTestBehavior.opaque,
      child: AgentPanel(
        key: ValueKey('writing-archivist-panel-${project.id}-$world'),
        data: data,
        actions: actions,
        slots: AgentSlots(
          workRole: AgentWorkRole.archivist,
          headerMark: SizedBox(
            key: const Key('writing-archivist-header-mark'),
            width: 24,
            height: 24,
            child: Center(
              child: WritingArchivistIcon(size: 20, color: archAccent),
            ),
          ),
        ),
      ),
    );
  }
}

/// 侧栏顶部临时组件工匠态标识横幅：清晰标明所属故事与组件、一键回退与退出恢复常规 Agent。
class _SceneForgeScopedBanner extends StatelessWidget {
  const _SceneForgeScopedBanner({
    required this.storyTitle,
    required this.cardTitle,
    required this.canRollback,
    required this.onRollback,
    required this.onExit,
  });

  final String storyTitle;
  final String cardTitle;
  final bool canRollback;
  final VoidCallback onRollback;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final maintColor = maintenanceAccentColor(c);
    return Container(
      key: const Key('text-agent-forge-banner'),
      decoration: BoxDecoration(
        color: c.dark ? const Color(0xFF191917) : const Color(0xFFF7F5EE),
        border: Border(
          bottom: BorderSide(color: maintColor.withValues(alpha: .22)),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const MaintenanceHazardStripe(
            height: 3.0,
            stripeWidth: 5.5,
            opacity: 0.54,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 7, 10, 8),
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    spacing: 1,
                    children: [
                      Text(
                        l.textStudio_sceneForgeBannerTitle(cardTitle),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          11.5,
                          weight: FontWeight.w600,
                          color: maintenanceTextColor(c),
                        ),
                      ),
                      Text(
                        l.textStudio_sceneForgeBannerSub(storyTitle),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(10.5, color: c.muted),
                      ),
                    ],
                  ),
                ),
                if (canRollback)
                  Tooltip(
                    message: l.textStudio_sceneRollbackTooltip,
                    child: InkWell(
                      key: const Key('text-agent-forge-rollback'),
                      onTap: onRollback,
                      borderRadius: BorderRadius.circular(5),
                      child: Container(
                        height: 24,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: c.raised,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(color: c.border),
                        ),
                        child: Icon(Icons.undo_rounded, size: 13, color: c.ink),
                      ),
                    ),
                  ),
                InkWell(
                  key: const Key('text-agent-forge-exit'),
                  onTap: onExit,
                  borderRadius: BorderRadius.circular(5),
                  child: Container(
                    height: 24,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.raised,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: c.strong),
                    ),
                    child: Text(
                      l.textStudio_sceneForgeExit,
                      style: UiText.sans(
                        11,
                        weight: FontWeight.w500,
                        color: c.ink,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 文本 Agent 实时小水滴徽标状态（复用与生图 Agent 相同的优先级与完成动画状态机）。
final textAgentToggleBadgeProvider = Provider<AgentToggleBadge>((ref) {
  final ledger = AgentToggleBadgeLedger();
  Timer? completionTimer;
  var observed = false;
  late AgentToggleBadge Function() sample;

  void cancelCompletion() {
    completionTimer?.cancel();
    completionTimer = null;
  }

  bool isResult(AgentToggleBadge badge) =>
      const {AgentToggleBadge.error, AgentToggleBadge.done}.contains(badge);

  void syncCompletion(AgentToggleBadge badge) {
    if (!observed || !ledger.expanded || !isResult(badge)) {
      cancelCompletion();
      return;
    }
    completionTimer ??= Timer(const Duration(seconds: 2), () {
      completionTimer = null;
      ledger.clearDone();
      ref.state = sample();
    });
  }

  sample = () {
    final controller = ref.read(textAgentControllerProvider);
    final questions = ref.read(textAgentQuestionsProvider);
    final expanded = ref.read(textAgentDockExpandedProvider);
    final chats = {
      for (final chat in controller.chats) chat.id,
      for (final runtime in controller.heldRuntimes) runtime.chat.id,
    };
    final running = <String, AgentToggleBadge>{};
    final results = <String, AgentToggleBadge>{};
    for (final runtime in controller.heldRuntimes) {
      final id = runtime.chat.id;
      final active = agentRuntimeBadge(runtime);
      if (active != AgentToggleBadge.none) {
        running[id] = active;
      } else if (runtime.error != null || runtime.composer.interrupted) {
        results[id] = AgentToggleBadge.error;
      }
    }
    final waiting = <String, AgentToggleBadge>{};
    for (final id in chats) {
      final pending = questions.forChat(id);
      if (pending.any((q) => q.kind != 'tool_approval')) {
        waiting[id] = AgentToggleBadge.question;
      } else if (pending.isNotEmpty) {
        waiting[id] = AgentToggleBadge.approval;
      }
    }
    final badge = ledger.update(
      expanded: expanded,
      chats: chats,
      running: running,
      waiting: waiting,
      results: results,
    );
    syncCompletion(badge);
    return badge;
  };

  void publish() {
    final next = sample();
    if (ref.state != next) ref.state = next;
  }

  ref.listen(textAgentControllerProvider, (_, _) => publish());
  ref.listen(textAgentQuestionsProvider, (_, _) => publish());
  ref.listen(textAgentDockExpandedProvider, (_, _) => publish());
  ref.onDispose(cancelCompletion);

  final initial = sample();
  observed = true;
  syncCompletion(initial);
  return initial;
});

/// 文本 Agent 欢迎页顶部「当前故事」概览卡（替代生图草稿卡）。
class _TextAgentStoryCard extends ConsumerWidget {
  const _TextAgentStoryCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.ui;
    final l = context.l10n;
    final state = ref.watch(textStudioControllerProvider);
    final story = state.activeStory;
    if (story == null) return const SizedBox.shrink();

    final isAdv = story.mode == TextStoryMode.adventure;
    final loreCount = state.lorebooks
        .where((e) => e.storyId == null || e.storyId == story.id)
        .length;

    return Container(
      key: const Key('text-agent-story-card'),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Row(
            spacing: 6,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: c.control,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: c.border),
                ),
                child: Text(
                  isAdv ? l.textStudio_modeAdventure : l.textStudio_modeStory,
                  style: UiText.mono(
                    10,
                    color: c.muted,
                    weight: FontWeight.w500,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  l.textStudio_agentStoryCardEyebrow,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(11, color: c.faint),
                ),
              ),
            ],
          ),
          Text(
            story.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UiText.sans(13.5, weight: FontWeight.w600, color: c.ink),
          ),
          Text(
            '${l.textStudio_blocksChars(story.blocks.length, story.totalCharacters)} · ${l.textStudio_tabLorebook} $loreCount',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UiText.mono(11, color: c.muted),
          ),
        ],
      ),
    );
  }
}
