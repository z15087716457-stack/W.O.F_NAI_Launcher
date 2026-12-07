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
import '../providers/nai_agent/nai_text_agent_provider.dart';
import '../providers/text_studio/text_studio_provider.dart';
import '../ui/agent/agent_mark.dart';
import '../ui/nav/nav_contract.dart';
import '../ui/text_studio/text_studio_contract.dart';
import '../ui/text_studio/text_studio_view.dart';
import 'nai_agent/text_agent_dock_host.dart';
import 'nai_agent/text_agent_wiring.dart';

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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(textStudioControllerProvider.notifier).ensureLoaded());
    });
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

  Future<void> _importLorebook() async {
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
          .importLorebookJson(raw);
      _showSnack('$importLabel: +$count');
    } catch (e) {
      _showSnack(e.toString());
    }
  }

  Future<void> _exportLorebook() async {
    final exportLabel = context.l10n.textStudio_exportLorebook;
    final json = ref
        .read(textStudioControllerProvider.notifier)
        .exportLorebookJson();
    final savePath = await FilePicker.platform.saveFile(
      fileName: 'wof_lorebook.lorebook',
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
    final contextAssembly = activeStory != null
        ? TextContextAssembly.assemble(
            story: activeStory,
            availableLorebooks: state.lorebooks,
            contextBudget: activeModel.contextLimit,
          )
        : null;

    final textAgentWindow = ref.watch(textAgentWindowControllerProvider);
    final persistedAgentOpen = ref.watch(textAgentDockExpandedProvider);
    final agentOpen =
        textAgentWindow.presentationExpanded ?? persistedAgentOpen;
    final agentBadge = ref.exists(textAgentControllerProvider)
        ? ref.watch(textAgentToggleBadgeProvider)
        : AgentToggleBadge.none;

    return TextAgentDockHost(
      child: TextStudioView(
        data: TextStudioViewData(
          subPage: _mapSubPage(subPage),
          stories: state.stories,
          activeStory: activeStory,
          lorebooks: state.lorebooks,
          availableModels: models,
          activeModel: activeModel,
          contextAssembly: contextAssembly,
          readingPrefs: state.readingPrefs,
          composerMode: state.composerMode,
          scenarios: List.unmodifiable([
            ...TextStudioStorageService.builtInScenarios,
            ...state.customScenarios,
          ]),
          customPresets: state.customPresets,
          loading: state.loading,
          generating: state.generating,
          refreshingSuggestions: state.refreshingSuggestions,
          tokensPerSecond: state.tokensPerSecond,
          thinkingText: state.thinkingText,
          errorMessage: state.errorMessage,
          isNaiAuthenticated: auth.isAuthenticated,
          agentOpen: agentOpen,
          agentBadge: agentBadge,
        ),
        actions: TextStudioActions(
          onToggleAgent: () => unawaited(
            ref.read(textAgentWindowControllerProvider).toggle(),
          ),
        onSelectStory: controller.selectStory,
        onCreateStory: ({required mode, required title, required opening}) {
          controller.createStory(mode: mode, title: title, opening: opening);
          ref.read(textStudioSubPageProvider.notifier).state =
              TextStudioSubPage.stories;
        },
        onCreateFromScenario: (tpl) {
          controller.createFromScenario(tpl);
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
        onAddLorebook: ({required name, required keys, required content}) =>
            controller.addLorebook(name: name, keys: keys, content: content),
        onUpdateLorebook: controller.updateLorebook,
        onToggleLorebook: controller.toggleLorebook,
        onDeleteLorebook: controller.deleteLorebook,
        onImportStory: () => unawaited(_importStory()),
        onExportStory: () => unawaited(_exportStory()),
        onImportLorebook: () => unawaited(_importLorebook()),
        onExportLorebook: () => unawaited(_exportLorebook()),
        onDismissError: controller.clearError,
        onRefreshSuggestions: () =>
            unawaited(controller.refreshSuggestions(avoidCurrent: true)),
        onSaveCustomPreset:
            ({
              id,
              required name,
              required description,
              required params,
            }) => controller.saveCustomPreset(
              id: id,
              name: name,
              description: description,
              params: params,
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
            ),
        onDeleteCustomScenario: controller.deleteCustomScenario,
      ),
      ),
    );
  }
}
