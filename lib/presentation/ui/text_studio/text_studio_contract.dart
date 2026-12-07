import 'package:flutter/foundation.dart';

import '../../../data/models/text_studio/text_studio_models.dart';
import '../agent/agent_mark.dart';
import '../nav/nav_contract.dart';

/// 文本工作区纯界面数据契约（不依赖 Riverpod / 服务 / 路由）。
@immutable
class TextStudioViewData {
  const TextStudioViewData({
    required this.subPage,
    required this.stories,
    required this.activeStory,
    required this.lorebooks,
    required this.availableModels,
    required this.activeModel,
    required this.contextAssembly,
    required this.readingPrefs,
    required this.composerMode,
    required this.scenarios,
    this.customPresets = const [],
    this.loading = false,
    this.generating = false,
    this.refreshingSuggestions = false,
    this.tokensPerSecond = 0,
    this.thinkingText = '',
    this.errorMessage,
    this.isNaiAuthenticated = false,
    this.agentOpen = false,
    this.agentBadge = AgentToggleBadge.none,
  });

  final NavTextPage subPage;
  final List<TextStory> stories;
  final TextStory? activeStory;
  final List<TextLorebookEntry> lorebooks;
  final List<TextModelOption> availableModels;
  final TextModelOption activeModel;
  final TextContextAssembly? contextAssembly;
  final TextReadingPrefs readingPrefs;
  final TextComposerMode composerMode;
  final List<TextScenarioTemplate> scenarios;
  final List<TextSamplingPreset> customPresets;
  final bool loading;
  final bool generating;
  final bool refreshingSuggestions;
  final double tokensPerSecond;
  final String thinkingText;
  final String? errorMessage;
  final bool isNaiAuthenticated;
  final bool agentOpen;
  final AgentToggleBadge agentBadge;
}

/// 文本工作区纯界面动作契约。
@immutable
class TextStudioActions {
  const TextStudioActions({
    required this.onSelectStory,
    required this.onCreateStory,
    required this.onCreateFromScenario,
    required this.onDeleteStory,
    required this.onRenameStory,
    required this.onToggleStoryMode,
    required this.onSelectModel,
    required this.onUpdateMemory,
    required this.onUpdateAuthorsNote,
    required this.onUpdateGenreTags,
    required this.onUpdateAdventureNotes,
    required this.onUpdateParams,
    required this.onUpdateReadingPrefs,
    required this.onSetComposerMode,
    required this.onCycleComposerMode,
    required this.onSubmitGenerate,
    required this.onStopGeneration,
    required this.onRetryLast,
    required this.onUndoLast,
    required this.onRewindToBlock,
    required this.onCycleBranch,
    required this.onEditBlock,
    required this.onAttachImageToBlock,
    required this.onToggleIllusCollapsed,
    required this.onRemoveIllus,
    required this.onSendBlockToImageStudio,
    required this.onAddLorebook,
    required this.onUpdateLorebook,
    required this.onToggleLorebook,
    required this.onDeleteLorebook,
    required this.onImportStory,
    required this.onExportStory,
    required this.onImportLorebook,
    required this.onExportLorebook,
    required this.onDismissError,
    this.onRefreshSuggestions,
    this.onSaveCustomPreset,
    this.onDeleteCustomPreset,
    this.onSaveCustomScenario,
    this.onDeleteCustomScenario,
    this.onToggleAgent,
  });

  final ValueChanged<String> onSelectStory;
  final void Function({
    required TextStoryMode mode,
    required String title,
    required String opening,
  })
  onCreateStory;
  final ValueChanged<TextScenarioTemplate> onCreateFromScenario;
  final ValueChanged<String> onDeleteStory;
  final ValueChanged<String> onRenameStory;
  final VoidCallback onToggleStoryMode;
  final ValueChanged<TextModelOption> onSelectModel;
  final ValueChanged<String> onUpdateMemory;
  final ValueChanged<String> onUpdateAuthorsNote;
  final void Function({String? genre, String? tags}) onUpdateGenreTags;
  final ValueChanged<TextAdventureNotes> onUpdateAdventureNotes;
  final ValueChanged<TextGenerationParams> onUpdateParams;
  final ValueChanged<TextReadingPrefs> onUpdateReadingPrefs;
  final ValueChanged<TextComposerMode> onSetComposerMode;
  final VoidCallback onCycleComposerMode;
  final ValueChanged<String> onSubmitGenerate;
  final VoidCallback onStopGeneration;
  final VoidCallback onRetryLast;
  final VoidCallback onUndoLast;
  final ValueChanged<String> onRewindToBlock;
  final void Function(String blockId, int delta) onCycleBranch;
  final void Function(String blockId, String text) onEditBlock;
  final ValueChanged<String> onAttachImageToBlock;
  final ValueChanged<String> onToggleIllusCollapsed;
  final ValueChanged<String> onRemoveIllus;
  final ValueChanged<String> onSendBlockToImageStudio;
  final void Function({
    required String name,
    required List<String> keys,
    required String content,
  })
  onAddLorebook;
  final ValueChanged<TextLorebookEntry> onUpdateLorebook;
  final ValueChanged<String> onToggleLorebook;
  final ValueChanged<String> onDeleteLorebook;
  final VoidCallback onImportStory;
  final VoidCallback onExportStory;
  final VoidCallback onImportLorebook;
  final VoidCallback onExportLorebook;
  final VoidCallback onDismissError;
  final VoidCallback? onRefreshSuggestions;
  final void Function({
    String? id,
    required String name,
    required String description,
    required TextGenerationParams params,
  })?
  onSaveCustomPreset;
  final ValueChanged<String>? onDeleteCustomPreset;
  final void Function({
    String? id,
    required TextStoryMode mode,
    required String title,
    required String description,
    String genre,
    String tags,
    String memory,
    String authorsNote,
    String opening,
    TextAdventureNotes adventureNotes,
  })?
  onSaveCustomScenario;
  final ValueChanged<String>? onDeleteCustomScenario;
  final VoidCallback? onToggleAgent;
}
