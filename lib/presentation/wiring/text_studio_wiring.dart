import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/utils/localization_extension.dart';
import '../../data/models/text_studio/text_studio_models.dart';
import '../../data/services/text_studio_storage_service.dart';
import '../providers/auth_provider.dart';
import '../providers/generation/generation_params_notifier.dart';
import '../providers/nai_agent/nai_agent_questions.dart';
import '../providers/nai_agent/nai_text_agent_provider.dart';
import '../providers/nai_agent/text_scene_forge_session_provider.dart';
import '../providers/text_studio/text_story_pi_bridge.dart';
import '../providers/text_studio/text_studio_provider.dart';
import '../ui/agent/agent_mark.dart';
import '../ui/nav/nav_contract.dart';
import '../ui/text_studio/text_studio_contract.dart';
import '../ui/text_studio/text_studio_view.dart';
import 'nai_agent/text_agent_dock_host.dart';
import 'nai_agent/text_agent_wiring.dart';
import 'text_studio/story_scene_web_viewport.dart';

/// 文本工作区接线层：负责连接 Riverpod 状态、文件选择导入导出与生图草稿互通。
class TextStudioWiring extends ConsumerStatefulWidget {
  const TextStudioWiring({
    super.key,
    required this.onOpenImageGeneration,
  });

  final VoidCallback onOpenImageGeneration;

  @override
  ConsumerState<TextStudioWiring> createState() => _TextStudioWiringState();
}

class _TextStudioWiringState extends ConsumerState<TextStudioWiring> {
  final Set<String> _shownApprovalIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(textStudioControllerProvider.notifier).ensureLoaded());
    });
  }

  Future<void> _showApprovalDialog(
    NaiAgentQuestions questions,
    AgentQuestionRequest request,
  ) async {
    if (!mounted || request.questions.isEmpty) return;
    final q = request.questions.first;
    final l = context.l10n;
    final chosen = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(l.naiAgent_permissionTitle),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SelectableText(q.text),
        ),
        actions: [
          for (final opt in q.options)
            TextButton(
              onPressed: () => Navigator.pop(ctx, opt),
              child: Text(opt),
            ),
          if (q.options.isEmpty) ...[
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l.common_cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, l.common_confirm),
              child: Text(l.common_confirm),
            ),
          ],
        ],
      ),
    );
    _shownApprovalIds.remove(request.id);
    if (chosen == null) {
      questions.cancel(request.id);
    } else {
      questions.answer(request.id, {q.id: chosen});
    }
  }

  NavTextPage _mapSubPage(TextStudioSubPage page) => switch (page) {
    TextStudioSubPage.stories => NavTextPage.stories,
    TextStudioSubPage.lorebook => NavTextPage.lorebook,
    TextStudioSubPage.presets => NavTextPage.presets,
  };

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Future<void> _importStory() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['story', 'scenario', 'json', 'txt'],
    );
    final path = result?.files.single.path;
    if (path == null) return;
    try {
      final raw = await File(path).readAsString();
      final ctrl = ref.read(textStudioControllerProvider.notifier);
      if (path.toLowerCase().endsWith('.txt')) {
        ctrl.createStory(
          mode: TextStoryMode.story,
          title: p.basenameWithoutExtension(path),
          opening: raw,
        );
      } else {
        ctrl.importStoryJson(raw);
      }
      ref.read(textStudioSubPageProvider.notifier).state =
          TextStudioSubPage.stories;
    } catch (e) {
      _showSnack(e.toString());
    }
  }

  Future<void> _exportStory() async {
    final exportLabel = context.l10n.textStudio_exportStory;
    final ctrl = ref.read(textStudioControllerProvider.notifier);
    final story = ref.read(textStudioControllerProvider).activeStory;
    final json = ctrl.exportActiveStoryJson();
    if (story == null || json == null) return;
    final safeName = story.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final savePath = await FilePicker.platform.saveFile(
      fileName: '$safeName.story',
      type: FileType.custom,
      allowedExtensions: const ['story', 'json'],
    );
    if (savePath == null) return;
    await File(savePath).writeAsString(json, flush: true);
    _showSnack('$exportLabel: ${p.basename(savePath)}');
  }

  Future<void> _importLorebook({String? storyId, String? groupId}) async {
    final importLabel = context.l10n.textStudio_importLorebook;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['lorebook', 'json'],
    );
    final path = result?.files.single.path;
    if (path == null) return;
    try {
      final raw = await File(path).readAsString();
      final count = ref
          .read(textStudioControllerProvider.notifier)
          .importLorebookJson(raw, storyId: storyId, groupId: groupId);
      _showSnack('$importLabel: +$count');
    } catch (e) {
      _showSnack(e.toString());
    }
  }

  Future<void> _exportLorebook({
    String filePrefix = 'wof_lorebook',
    List<TextLorebookEntry>? entries,
  }) async {
    final exportLabel = context.l10n.textStudio_exportLorebook;
    final json = ref
        .read(textStudioControllerProvider.notifier)
        .exportLorebookJson(entries: entries);
    final safePrefix = filePrefix
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final savePath = await FilePicker.platform.saveFile(
      fileName: '${safePrefix.isEmpty ? 'wof_lorebook' : safePrefix}.lorebook',
      type: FileType.custom,
      allowedExtensions: const ['lorebook', 'json'],
    );
    if (savePath == null) return;
    await File(savePath).writeAsString(json, flush: true);
    _showSnack('$exportLabel: ${p.basename(savePath)}');
  }

  Future<void> _attachImageToBlock(String blockId) async {
    final result = await FilePicker.platform.pickFiles(type: FileType.image);
    final path = result?.files.single.path;
    if (path == null) return;
    final story = ref.read(textStudioControllerProvider).activeStory;
    final blk = story?.blocks.where((b) => b.id == blockId).firstOrNull;
    final snippet = (blk?.activeText ?? '').trim();
    ref.read(textStudioControllerProvider.notifier).attachIllustration(
      blockId,
      TextSceneIllustration(
        title: p.basenameWithoutExtension(path),
        imagePath: path,
        prompt: snippet.length > 100 ? '${snippet.substring(0, 100)}…' : snippet,
      ),
    );
  }

  void _sendBlockToImageStudio(String blockId) {
    final story = ref.read(textStudioControllerProvider).activeStory;
    final blk = story?.blocks.where((b) => b.id == blockId).firstOrNull;
    final text = blk?.activeText.trim() ?? '';
    if (text.isEmpty) return;
    ref.read(generationParamsNotifierProvider.notifier).updatePrompt(text);
    _showSnack(context.l10n.textStudio_sentToImageDraft);
    ref.read(studioWorkspaceModeProvider.notifier).state =
        StudioWorkspaceMode.image;
    widget.onOpenImageGeneration();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(textStudioControllerProvider);
    final controller = ref.read(textStudioControllerProvider.notifier);
    final subPage = ref.watch(textStudioSubPageProvider);
    final models = ref.watch(textStudioAvailableModelsProvider);
    final auth = ref.watch(authNotifierProvider);
    final activeStory = state.activeStory;
    final activeModel = activeStory != null
        ? controller.resolveModelOption(activeStory)
        : models.first;
    final contextAssembly = activeStory != null && !activeStory.isThirdPartyEngine
        ? TextContextAssembly.assemble(
            story: activeStory,
            availableLorebooks: state.lorebooks,
            contextBudget: activeModel.contextLimit,
          )
        : null;
    final thirdPartyContextStats =
        activeStory != null && activeStory.isThirdPartyEngine
        ? ThirdPartyContextStats.compute(
            story: activeStory,
            availableLorebooks: state.lorebooks,
            contextWindow: state.piContextWindow ?? activeModel.contextLimit,
          )
        : null;

    final textAgentWindow = ref.watch(textAgentWindowControllerProvider);
    final persistedAgentOpen = ref.watch(textAgentDockExpandedProvider);
    final agentOpen =
        textAgentWindow.presentationExpanded ?? persistedAgentOpen;
    final forgeTarget = ref.watch(textSceneForgeTargetProvider);
    final boardAgentOpen =
        agentOpen &&
        forgeTarget != null &&
        activeStory != null &&
        forgeTarget.storyId == activeStory.id;
    final agentBadge = ref.exists(textAgentControllerProvider)
        ? ref.watch(textAgentToggleBadgeProvider)
        : AgentToggleBadge.none;

    // 监听第三方故事 Pi 引擎工具权限确认请求（如 bash 命令放行）
    final approvalQuestions = ref.watch(textStoryApprovalQuestionsProvider);
    if (activeStory != null) {
      final pending = approvalQuestions.forChat(activeStory.id);
      for (final req in pending) {
        if (_shownApprovalIds.add(req.id)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_showApprovalDialog(approvalQuestions, req));
          });
        }
      }
    }

    return TextAgentDockHost(
      child: TextStudioView(
        sceneViewportBuilder:
            (
              ctx, {
              required card,
              required generating,
              required paused,
              required hiddenForModal,
              required onSetState,
              required onSendAction,
              required onFillInput,
            }) => StorySceneWebViewport(
              key: ValueKey('story-scene-viewport-${card.id}'),
              card: card,
              generating: generating,
              paused: paused,
              hiddenForModal: hiddenForModal,
              onSetState: onSetState,
              onSendAction: onSendAction,
              onFillInput: onFillInput,
            ),
        data: TextStudioViewData(
          subPage: _mapSubPage(subPage),
          stories: state.stories,
          activeStory: activeStory,
          lorebooks: state.lorebooks,
          lorebookGroups: state.lorebookGroups,
          availableModels: models,
          activeModel: activeModel,
          contextAssembly: contextAssembly,
          thirdPartyContextStats: thirdPartyContextStats,
          readingPrefs: state.readingPrefs,
          composerMode: state.composerMode,
          scenarios: List.unmodifiable([
            ...TextStudioStorageService.builtInScenarios,
            ...state.customScenarios,
          ]),
          customPresets: state.customPresets,
          loading: state.loading,
          generating: state.generating,
          compacting: state.compacting,
          refreshingSuggestions: state.refreshingSuggestions,
          tokensPerSecond: state.tokensPerSecond,
          thinkingText: state.thinkingText,
          thinkingCompleted: state.thinkingCompleted,
          activeToolSteps: state.activeToolSteps,
          piContextTokens: state.piContextTokens,
          piContextWindow: state.piContextWindow,
          generationError: state.generationError,
          errorMessage: state.errorMessage,
          isNaiAuthenticated: auth.isAuthenticated,
          agentOpen: agentOpen,
          boardAgentOpen: boardAgentOpen,
          agentBadge: agentBadge,
        ),
        actions: TextStudioActions(
          onToggleAgent: () {
            if (agentOpen) {
              ref.read(textSceneForgeTargetProvider.notifier).state = null;
            }
            unawaited(
              ref.read(textAgentWindowControllerProvider).toggle(),
            );
          },
        onSelectStory: controller.selectStory,
        onCreateStory: ({
          required mode,
          required title,
          required opening,
          engine,
        }) {
          controller.createStory(
            mode: mode,
            title: title,
            opening: opening,
            engine: engine,
          );
          ref.read(textStudioSubPageProvider.notifier).state =
              TextStudioSubPage.stories;
        },
        onCreateFromScenario: (tpl, {engine}) {
          controller.createFromScenario(tpl, engine: engine);
          ref.read(textStudioSubPageProvider.notifier).state =
              TextStudioSubPage.stories;
        },
        onDeleteStory: controller.deleteStory,
        onRenameStory: controller.renameActiveStory,
        onToggleStoryMode: controller.toggleActiveStoryMode,
        onSelectModel: controller.selectModelForActiveStory,
        onUpdateMemory: controller.updateMemory,
        onUpdateAuthorsNote: controller.updateAuthorsNote,
        onUpdateGenreTags: ({genre, tags}) =>
            controller.updateGenreAndTags(genre: genre, tags: tags),
        onUpdateAdventureNotes: controller.updateAdventureNotes,
        onUpdateParams: controller.updateParams,
        onUpdateReadingPrefs: controller.updateReadingPrefs,
        onSetComposerMode: controller.setComposerMode,
        onCycleComposerMode: controller.cycleComposerMode,
        onSubmitGenerate: (input) =>
            unawaited(controller.submitAndGenerate(rawInput: input)),
        onStopGeneration: controller.stopGeneration,
        onRetryLast: () => unawaited(controller.retryLastBlock()),
        onUndoLast: controller.undoLastBlock,
        onRewindToBlock: controller.rewindToBlock,
        onCycleBranch: controller.cycleBlockBranch,
        onEditBlock: controller.editBlock,
        onAttachImageToBlock: (id) => unawaited(_attachImageToBlock(id)),
        onToggleIllusCollapsed: controller.toggleIllustrationCollapsed,
        onRemoveIllus: controller.removeIllustration,
        onSendBlockToImageStudio: _sendBlockToImageStudio,
        onAddLorebook: ({
          required name,
          required keys,
          required content,
          storyId,
          groupId,
        }) => controller.addLorebook(
          name: name,
          keys: keys,
          content: content,
          storyId: storyId,
          groupId: groupId,
        ),
        onUpdateLorebook: controller.updateLorebook,
        onToggleLorebook: controller.toggleLorebook,
        onDeleteLorebook: controller.deleteLorebook,
        onImportStory: () => unawaited(_importStory()),
        onExportStory: () => unawaited(_exportStory()),
        onImportLorebook: () => unawaited(
          _importLorebook(storyId: activeStory?.id),
        ),
        onExportLorebook: () => unawaited(_exportLorebook()),
        onCreateLorebookGroup: ({required name, description = ''}) =>
            controller.addLorebookGroup(name: name, description: description),
        onUpdateLorebookGroup: controller.updateLorebookGroup,
        onDeleteLorebookGroup: controller.deleteLorebookGroup,
        onToggleStoryLoreGroup: controller.toggleStoryAttachedLoreGroup,
        onMoveLorebook: (id, {storyId, groupId}) =>
            controller.moveLorebook(id, storyId: storyId, groupId: groupId),
        onBatchMoveLorebooks: (ids, {storyId, groupId}) =>
            controller.batchMoveLorebooks(
              ids,
              storyId: storyId,
              groupId: groupId,
            ),
        onImportLorebookScoped: ({storyId, groupId}) => unawaited(
          _importLorebook(storyId: storyId, groupId: groupId),
        ),
        onExportLorebookScoped: ({required filePrefix, required entries}) =>
            unawaited(
              _exportLorebook(filePrefix: filePrefix, entries: entries),
            ),
        onOpenWorkbenchForStory: (storyId) {
          controller.selectStory(storyId);
          ref.read(textStudioSubPageProvider.notifier).state =
              TextStudioSubPage.stories;
        },
        onUpdateStoryMemoryById: (storyId, memory) =>
            controller.updateStoryById(storyId, (s) => s.copyWith(memory: memory)),
        onUpdateStoryAuthorsNoteById: (storyId, note) => controller
            .updateStoryById(storyId, (s) => s.copyWith(authorsNote: note)),
        onDismissError: controller.clearError,
        onDismissGenerationError: controller.clearGenerationError,
        onRefreshSuggestions: () =>
            unawaited(controller.refreshSuggestions(avoidCurrent: true)),
        onApplyPresetForEngine: (engine, params) =>
            controller.applyPresetForActiveStory(engine, params),
        onSaveCustomPreset:
            ({
              id,
              required name,
              required description,
              required params,
              engine = TextStoryEngine.officialNai,
            }) => controller.saveCustomPreset(
              id: id,
              name: name,
              description: description,
              params: params,
              engine: engine,
            ),
        onDeleteCustomPreset: controller.deleteCustomPreset,
        onSaveCustomScenario:
            ({
              id,
              required mode,
              required title,
              required description,
              genre = '',
              tags = '',
              memory = '',
              authorsNote = '',
              opening = '',
              adventureNotes = const TextAdventureNotes(),
              supportedEngines = const [
                TextStoryEngine.officialNai,
                TextStoryEngine.thirdParty,
              ],
              boardBlueprint = '',
            }) => controller.saveCustomScenario(
              id: id,
              mode: mode,
              title: title,
              description: description,
              genre: genre,
              tags: tags,
              memory: memory,
              authorsNote: authorsNote,
              opening: opening,
              adventureNotes: adventureNotes,
              supportedEngines: supportedEngines,
              boardBlueprint: boardBlueprint,
            ),
        onDeleteCustomScenario: controller.deleteCustomScenario,
        onUpsertBoardCard: (card) => controller.upsertBoardCard(card),
        onRemoveBoardCard: (id) => controller.removeBoardCard(id),
        onReorderBoardCards: (ids) => controller.reorderBoardCards(ids),
        onToggleBoardCardCollapsed: controller.toggleBoardCardCollapsed,
        onToggleBoardCardPinned: controller.toggleBoardCardPinned,
        onToggleBoardListItemChecked: controller.toggleBoardListItemChecked,
        onPatchBoardCardState: (cardId, patch) =>
            controller.patchBoardCardState(cardId, patch),
        onRollbackBoardScene: (cardId) =>
            controller.rollbackBoardSceneHtml(cardId),
        onSendSceneAction: (text, mode) =>
            unawaited(controller.submitActionFromScene(text, mode: mode)),
        onOpenSceneForge: (card) {
          final currentStory = ref.read(textStudioControllerProvider).activeStory;
          if (currentStory == null) return;
          final nextTarget = TextSceneForgeTarget(
            storyId: currentStory.id,
            storyTitle: currentStory.title,
            cardId: card.id,
            cardTitle: card.title,
          );
          final currentTarget = ref.read(textSceneForgeTargetProvider);
          final bool persistedOpen = ref.read(textAgentDockExpandedProvider);
          final bool isOpen =
              ref.read(textAgentWindowControllerProvider).presentationExpanded ??
              persistedOpen;
          if (isOpen && currentTarget == nextTarget) {
            ref.read(textSceneForgeTargetProvider.notifier).state = null;
            unawaited(ref.read(textAgentWindowControllerProvider).close());
            return;
          }
          ref.read(textSceneForgeTargetProvider.notifier).state = nextTarget;
          if (!isOpen) {
            unawaited(ref.read(textAgentWindowControllerProvider).open());
          }
        },
        onOpenBoardAgent: ({focusCard}) {
          final currentStory = ref.read(textStudioControllerProvider).activeStory;
          if (currentStory == null) return;
          final nextTarget = TextSceneForgeTarget(
            storyId: currentStory.id,
            storyTitle: currentStory.title,
            cardId: focusCard?.id,
            cardTitle: focusCard?.title,
          );
          final currentTarget = ref.read(textSceneForgeTargetProvider);
          final bool persistedOpen = ref.read(textAgentDockExpandedProvider);
          final bool isOpen =
              ref.read(textAgentWindowControllerProvider).presentationExpanded ??
              persistedOpen;
          if (isOpen && currentTarget == nextTarget) {
            ref.read(textSceneForgeTargetProvider.notifier).state = null;
            unawaited(ref.read(textAgentWindowControllerProvider).close());
            return;
          }
          ref.read(textSceneForgeTargetProvider.notifier).state = nextTarget;
          if (!isOpen) {
            unawaited(ref.read(textAgentWindowControllerProvider).open());
          }
        },
        onCompactNow: () => unawaited(controller.compactActiveStory()),
        onUpdateCompactionSummary: (id, summary) =>
            unawaited(controller.updateCompactionSummary(id, summary)),
        onUndoCompaction: (id) => unawaited(controller.undoCompaction(id)),
      ),
      ),
    );
  }
}
