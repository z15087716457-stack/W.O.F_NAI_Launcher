import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import '../../../data/models/orbit_style.dart';
import '../../../data/models/text_studio/text_narrative_stage_parser.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../agent/agent_mark.dart';
import '../nav/nav_contract.dart';
import '../world/world_shelf.dart';
import 'text_studio_visual_stage.dart';

/// 沙盒微场景（`scene` 卡片）视图构建器契约：由接线层注入真实 WebView2 沙盒，
/// 保持 `lib/presentation/ui/` 纯 Flutter 零平台插件依赖，同时方便组件测试直接替身验证。
typedef TextSceneViewportBuilder =
    Widget Function(
      BuildContext context, {
      required TextStoryBoardCard card,
      required bool generating,
      required bool paused,
      required bool hiddenForModal,
      required void Function(Map<String, dynamic> patch) onSetState,
      required void Function(String text, TextComposerMode mode) onSendAction,
      required void Function(String text, TextComposerMode mode) onFillInput,
    });

/// 文本工作区主舞台内容作用域：
/// - [all]：兼容模式（测试或未拆分视图）；
/// - [adventureOnly]：「互动冒险」页，专注双引擎文本冒险（不含 NovelAI 官方小说续写）；
/// - [officialNaiStoryOnly]：「写作工坊 → NAI 续写」分栏，专注 NovelAI 官方原生小说续写。
enum TextStudioWorkbenchScope { all, adventureOnly, officialNaiStoryOnly }

/// 文本工作区纯界面数据契约（不依赖 Riverpod / 服务 / 路由）。
@immutable
class TextStudioViewData {
  const TextStudioViewData({
    required this.subPage,
    this.workbenchScope = TextStudioWorkbenchScope.all,
    required this.stories,
    this.folders = const [],
    this.codexFolders = const [],
    required this.activeStory,
    required this.lorebooks,
    this.lorebookGroups = const [],
    this.generalAssets = TextGeneralAssetPool.empty,
    this.personas = const [],
    this.activePersona,
    this.initialCodexPersonaId,
    this.initialCodexSection,
    this.regexRules = const [],
    this.directorMacros = TextDirectorMacro.defaults,
    required this.availableModels,
    required this.activeModel,
    required this.contextAssembly,
    this.thirdPartyContextStats,
    required this.readingPrefs,
    required this.composerMode,
    required this.scenarios,
    this.customPresets = const [],
    this.loading = false,
    this.generating = false,
    this.retryProgress,
    this.compacting = false,
    this.refreshingSuggestions = false,
    this.tokensPerSecond = 0,
    this.thinkingText = '',
    this.thinkingCompleted = false,
    this.activeToolSteps = const [],
    this.stagedDeckActions = const [],
    this.pendingDeckDiscards = const [],
    this.lastStagePulse,
    this.soundscape = const TextSoundscapeLiveState(),
    this.visualStageLive = TextStageVisualSnapshot.empty,
    this.visualStageRewinding = false,
    this.mediaRevision = 0,
    this.visualImageResolver,
    this.piContextTokens,
    this.piContextWindow,
    this.generationError,
    this.errorMessage,
    this.saveStatus,
    this.isNaiAuthenticated = false,
    this.agentOpen = false,
    this.boardAgentOpen = false,
    this.agentBadge = AgentToggleBadge.none,
  });

  final NavTextPage subPage;
  final TextStudioWorkbenchScope workbenchScope;
  final List<TextStory> stories;
  final List<TextStoryFolder> folders;
  final List<TextCodexFolder> codexFolders;
  final TextStory? activeStory;
  final List<TextLorebookEntry> lorebooks;
  final List<TextLorebookGroup> lorebookGroups;
  final TextGeneralAssetPool generalAssets;
  final List<TextPersona> personas;
  final TextPersona? activePersona;
  final String? initialCodexPersonaId;
  final String? initialCodexSection;

  List<TextPersona> get activeMountedCast =>
      activeStory == null || !activeStory!.isThirdPartyEngine
      ? const []
      : activeStory!.resolveMountedCast(
          personas,
          lorebookGroups: lorebookGroups,
        );

  List<TextStageEntity> get activeStageEntities =>
      activeStory == null || !activeStory!.isThirdPartyEngine
      ? const []
      : activeStory!.resolveEffectiveStageEntities(
          personas,
          lorebookGroups: lorebookGroups,
        );

  List<TextStageBackdropAsset> get activeStageBackdrops =>
      activeStory == null || !activeStory!.isThirdPartyEngine
      ? const []
      : activeStory!.resolveEffectiveBackdrops(
          lorebookGroups: lorebookGroups,
          generalAssets: generalAssets,
        );

  List<TextCustomAudioEntry> get activeAudioEntries =>
      activeStory == null || !activeStory!.isThirdPartyEngine
      ? const []
      : activeStory!.resolveEffectiveAudioEntries(
          lorebookGroups: lorebookGroups,
          generalAssets: generalAssets,
        );

  bool get activeHasVisualStageAssets =>
      activeStory != null &&
      activeStory!.isThirdPartyEngine &&
      activeStory!.hasAnyVisualStageAssets(
        personas,
        lorebookGroups: lorebookGroups,
        generalAssets: generalAssets,
      );
  final List<TextRegexRule> regexRules;
  final List<TextDirectorMacro> directorMacros;
  final List<TextModelOption> availableModels;
  final TextModelOption activeModel;
  final TextContextAssembly? contextAssembly;
  final ThirdPartyContextStats? thirdPartyContextStats;
  final TextReadingPrefs readingPrefs;
  final TextComposerMode composerMode;
  final List<TextScenarioTemplate> scenarios;
  final List<TextSamplingPreset> customPresets;
  final bool loading;
  final bool generating;
  final ({int attempt, int limit, int? waitId})? retryProgress;
  final bool compacting;
  final bool refreshingSuggestions;
  final double tokensPerSecond;
  final String thinkingText;
  final bool thinkingCompleted;
  final List<TextStoryToolStep> activeToolSteps;
  final List<TextInvokedActionRef> stagedDeckActions;
  final List<TextDiscardedActionRef> pendingDeckDiscards;
  final TextStoryStagePulseEvent? lastStagePulse;
  final TextSoundscapeLiveState soundscape;
  final TextStageVisualSnapshot visualStageLive;
  final bool visualStageRewinding;
  final int mediaRevision;
  final TextStageImageResolver? visualImageResolver;
  final int? piContextTokens;
  final int? piContextWindow;
  final String? generationError;
  final String? errorMessage;
  final ValueListenable<({bool saving, String failed})>? saveStatus;
  final bool isNaiAuthenticated;
  final bool agentOpen;
  final bool boardAgentOpen;
  final AgentToggleBadge agentBadge;
}

typedef StoryAttachmentActions = ({
  Future<List<WritingAttachment>> Function() pick,
  Future<bool> Function(String id, String text, List<WritingAttachment> files)
  submit,
});

typedef StoryWorldlineActions = ({
  void Function(bool open) viewing,
  void Function(String storyId, TextStoryBlock point, String note, {bool route})
  mark,
  Future<bool> Function(String storyId, TextStoryBlock point) resume,
});

/// 文本工作区纯界面动作契约。
@immutable
class TextStudioActions {
  const TextStudioActions({
    required this.onSelectStory,
    required this.onCreateStory,
    required this.onCreateFromScenario,
    required this.onDeleteStory,
    required this.onRenameStory,
    this.onUpdateSubtitle,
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
    this.onRetryNow,
    required this.onRetryLast,
    required this.onUndoLast,
    required this.onRewindToBlock,
    required this.onCycleBranch,
    required this.onEditBlock,
    this.onEditAndResendBlock,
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
    this.onCreateLorebookGroup,
    this.onCreateCodexPack,
    this.onUpgradeCodexPackToProject,
    this.onSetWorldGroupDefaultBackdrop,
    this.onImportLorebookAsNewPack,
    this.onCreateCodexFolder,
    this.onUpdateCodexFolder,
    this.onDeleteCodexFolder,
    this.onMoveCodexPackToFolder,
    this.onReorderCodexPacks,
    this.onReorderCodexFolders,
    this.onToggleStoryGroupExclusion,
    this.onResetStoryGroupExclusions,
    this.onUpdateLorebookGroup,
    this.onDeleteLorebookGroup,
    this.onToggleStoryLoreGroup,
    this.onMoveLorebook,
    this.onBatchMoveLorebooks,
    this.onImportLorebookScoped,
    this.onExportLorebookScoped,
    this.onOpenWorkbenchForStory,
    this.onUpdateStoryMemoryById,
    this.onUpdateStoryAuthorsNoteById,
    required this.onDismissError,
    this.onDismissGenerationError,
    this.onRefreshSuggestions,
    this.onRefreshSuggestionsForMode,
    this.onCreateFolder,
    this.onUpdateFolder,
    this.onDeleteFolder,
    this.onMoveStoryToFolder,
    this.onApplyPresetForEngine,
    this.onSaveCustomPreset,
    this.onDeleteCustomPreset,
    this.onSaveOpening,
    this.onToggleAgent,
    this.onUpsertBoardCard,
    this.onRemoveBoardCard,
    this.onReorderBoardCards,
    this.onToggleBoardCardCollapsed,
    this.onToggleBoardCardPinned,
    this.onToggleBoardListItemChecked,
    this.onPatchBoardCardState,
    this.onRollbackBoardScene,
    this.onSendSceneAction,
    this.onOpenSceneForge,
    this.onOpenBoardAgent,
    this.onCompactNow,
    this.onUpdateCompactionSummary,
    this.onUndoCompaction,
    this.onCreateStoryDetailed,
    this.onStartScenario,
    this.shelf,
    this.onAddLorebookEntry,
    this.onUpdateLorebookCategories,
    this.onUpdateStoryLoreSettings,
    this.attachments,
    this.orbit,
    this.worldline,
    this.branchGame,
    this.onForkStoryFromBlock,
    this.onBeginPersona,
    this.onCreatePersona,
    this.onUpdatePersona,
    this.onDeletePersona,
    this.onSetDefaultPersona,
    this.onBindStoryPersona,
    this.onToggleStoryMountedPersona,
    this.onImportPersonaAvatar,
    this.onImportPersonaStageImage,
    this.onDeletePersonaAssetFiles,
    this.onImportPersonaBundle,
    this.onExportPersonaBundle,
    this.onOpenCharacterLibrary,
    this.onConsumeCodexPersonaJump,
    this.onConvertLoreToPersona,
    this.onImportSillyTavernCard,
    this.onImportSillyTavernPreset,
    this.onExportWorldInfoScoped,
    this.onUpsertRegexRule,
    this.onToggleRegexRule,
    this.onDeleteRegexRule,
    this.onUpsertDirectorMacro,
    this.onDeleteDirectorMacro,
    this.onResetDirectorMacros,
    this.onUpdateProactiveSettings,
    this.onToggleDeadlinePaused,
    this.onDismissDeadlineEvent,
    this.onReportComposerActivity,
    this.onRollCheckResolved,
    this.onDismissRollCheck,
    this.onToggleStageDeckItem,
    this.onUnstageDeckItem,
    this.onDiscardDeckItem,
    this.onUndoDiscardDeckItem,
    this.onStageAudioCue,
    this.onStageReading,
    this.onStageBookmark,
    this.onStageMix,
    this.onBeginBlockReplay,
    this.takeOpeningReplay,
    this.onSoundscapeSetMuted,
    this.onSoundscapeSetBgmVolume,
    this.onSoundscapeSetAmbVolume,
    this.onSoundscapeSetSfxVolume,
    this.onSoundscapePlayBgm,
    this.onSoundscapeStopBgm,
    this.onSoundPeaks,
    this.onAuditionCustomAudio,
    this.onAuditionBuiltinSound,
    this.onStopSoundscapePreview,
    this.onUpdateBuiltinSoundOverride,
    this.onReplaceBuiltinSoundFile,
    this.onRestoreBuiltinSoundDefault,
    this.onRestoreAllRemovedBuiltinSounds,
    this.onUpdateBaseAudio,
    this.onReplaceBaseAudioFile,
    this.onDeleteBaseAudio,
    this.onReplaceScopedAudioFile,
    this.onSoundscapeToggleAmbLayer,
    this.onSoundscapeSetLayerVol,
    this.onSoundscapeStopLayer,
    this.onSoundscapeFadeAll,
    this.onSoundscapePlaySfx,
    this.onImportCustomAudio,
    this.onUpdateCustomAudioNote,
    this.onDeleteCustomAudio,
    this.onToggleStoryUseGeneralAssets,
    this.onSetStoryDefaultBackdrop,
    this.onToggleWorldGroupPersona,
    this.onImportScopedBackdrop,
    this.onUpdateScopedBackdrop,
    this.onDeleteScopedBackdrop,
    this.onImportScopedAudio,
    this.onUpdateScopedAudio,
    this.onDeleteScopedAudio,
    this.onOpenCodexSection,
    this.onConsumeCodexSectionJump,
    this.onReloadFromDisk,
    this.onBackupUnreadable,
    this.onRetrySave,
    this.onStageVisualCue,
    this.onInspectVisualTimeline,
    this.onResumeLiveVisualStage,
    this.onUpsertStageEntity,
    this.onDeleteStageEntity,
    this.onImportStageEntityVariant,
    this.onImportStageEntityPose,
    this.onImportStageBackdrop,
    this.onUpdateStageBackdrop,
    this.onDeleteStageBackdrop,
    this.onPreviewStageVisual,
    this.onClearStageVisual,
    this.onSwitchToWritingPi,
    this.onRpAction,
    this.onOpenJournal,
    this.onOpenGames,
    this.onOpenWorkshop,
  });

  final OrbitActions? orbit;
  final ValueChanged<String> onSelectStory;
  final void Function({
    required TextStoryMode mode,
    required String title,
    required String opening,
    TextStoryEngine? engine,
  })
  onCreateStory;
  final void Function(TextScenarioTemplate template, {TextStoryEngine? engine})
  onCreateFromScenario;
  final ValueChanged<String> onDeleteStory;
  final ValueChanged<String> onRenameStory;
  final ValueChanged<String>? onUpdateSubtitle;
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
  final ValueChanged<int>? onRetryNow;
  final VoidCallback onRetryLast;
  final VoidCallback onUndoLast;
  final ValueChanged<String> onRewindToBlock;
  final void Function(String blockId, int delta) onCycleBranch;
  final void Function(String blockId, String text) onEditBlock;
  final void Function(String blockId, String text)? onEditAndResendBlock;
  final ValueChanged<String> onAttachImageToBlock;
  final ValueChanged<String> onToggleIllusCollapsed;
  final ValueChanged<String> onRemoveIllus;
  final ValueChanged<String> onSendBlockToImageStudio;
  final void Function({
    required String name,
    required List<String> keys,
    required String content,
    String? storyId,
    String? groupId,
  })
  onAddLorebook;
  final ValueChanged<TextLorebookEntry> onUpdateLorebook;
  final ValueChanged<String> onToggleLorebook;
  final ValueChanged<String> onDeleteLorebook;
  final VoidCallback onImportStory;
  final VoidCallback onExportStory;
  final VoidCallback onImportLorebook;
  final VoidCallback onExportLorebook;
  final void Function({required String name, String description})?
  onCreateLorebookGroup;
  final TextLorebookGroup? Function({
    required String name,
    String description,
    TextCodexPackKind kind,
    String? folderId,
  })?
  onCreateCodexPack;
  final ValueChanged<String>? onUpgradeCodexPackToProject;
  final void Function(String groupId, String? backdropId)?
  onSetWorldGroupDefaultBackdrop;
  final VoidCallback? onImportLorebookAsNewPack;
  final ValueChanged<String>? onCreateCodexFolder;
  final void Function(String folderId, {String? name, bool? collapsed})?
  onUpdateCodexFolder;
  final ValueChanged<String>? onDeleteCodexFolder;
  final void Function(String groupId, String? folderId)?
  onMoveCodexPackToFolder;
  final void Function(
    List<String> orderedGroupIds, {
    String? movedGroupId,
    String? targetFolderId,
    bool updateMovedFolder,
  })?
  onReorderCodexPacks;
  final ValueChanged<List<String>>? onReorderCodexFolders;
  final void Function(
    String storyId,
    String groupId, {
    String? backdropId,
    String? audioId,
    String? personaId,
    String? lorebookId,
  })?
  onToggleStoryGroupExclusion;
  final void Function(String storyId, String groupId)?
  onResetStoryGroupExclusions;
  final ValueChanged<TextLorebookGroup>? onUpdateLorebookGroup;
  final ValueChanged<String>? onDeleteLorebookGroup;
  final void Function(String storyId, String groupId)? onToggleStoryLoreGroup;
  final void Function(String entryId, {String? storyId, String? groupId})?
  onMoveLorebook;
  final void Function(
    Iterable<String> entryIds, {
    String? storyId,
    String? groupId,
  })?
  onBatchMoveLorebooks;
  final void Function({String? storyId, String? groupId})?
  onImportLorebookScoped;
  final void Function({
    required String filePrefix,
    required List<TextLorebookEntry> entries,
  })?
  onExportLorebookScoped;
  final ValueChanged<String>? onOpenWorkbenchForStory;
  final void Function(String storyId, String memory)? onUpdateStoryMemoryById;
  final void Function(String storyId, String authorsNote)?
  onUpdateStoryAuthorsNoteById;
  final VoidCallback onDismissError;
  final VoidCallback? onDismissGenerationError;
  final VoidCallback? onRefreshSuggestions;
  final ValueChanged<TextComposerMode?>? onRefreshSuggestionsForMode;
  final void Function({required String name, String? iconName})? onCreateFolder;
  final void Function(
    String folderId, {
    String? name,
    String? iconName,
    bool clearIconName,
    bool? collapsed,
  })?
  onUpdateFolder;
  final ValueChanged<String>? onDeleteFolder;
  final void Function(String storyId, String? folderId)? onMoveStoryToFolder;
  final void Function(TextStoryEngine engine, TextGenerationParams params)?
  onApplyPresetForEngine;
  final void Function({
    String? id,
    required String name,
    required String description,
    required TextGenerationParams params,
    TextStoryEngine engine,
  })?
  onSaveCustomPreset;
  final ValueChanged<String>? onDeleteCustomPreset;
  final TextScenarioTemplate Function(TextScenarioTemplate)? onSaveOpening;
  final VoidCallback? onToggleAgent;
  final ValueChanged<TextStoryBoardCard>? onUpsertBoardCard;
  final ValueChanged<String>? onRemoveBoardCard;
  final ValueChanged<List<String>>? onReorderBoardCards;
  final ValueChanged<String>? onToggleBoardCardCollapsed;
  final ValueChanged<String>? onToggleBoardCardPinned;
  final void Function(String cardId, int itemIndex)?
  onToggleBoardListItemChecked;
  final void Function(String cardId, Map<String, dynamic> patch)?
  onPatchBoardCardState;
  final ValueChanged<String>? onRollbackBoardScene;
  final void Function(String text, TextComposerMode mode)? onSendSceneAction;
  final ValueChanged<TextStoryBoardCard>? onOpenSceneForge;
  final void Function({TextStoryBoardCard? focusCard})? onOpenBoardAgent;
  final VoidCallback? onCompactNow;
  final void Function(String checkpointId, String newSummary)?
  onUpdateCompactionSummary;
  final ValueChanged<String>? onUndoCompaction;
  final void Function({
    required TextStoryMode mode,
    required String title,
    required String opening,
    TextStoryEngine? engine,
    String? personaId,
    String? folderId,
  })?
  onCreateStoryDetailed;
  final void Function(
    TextScenarioTemplate template, {
    TextStoryEngine? engine,
    String? personaId,
    int openingIndex,
  })?
  onStartScenario;
  final WorldShelf? shelf;
  final ValueChanged<TextLorebookEntry>? onAddLorebookEntry;
  final void Function({
    String? storyId,
    String? groupId,
    required List<String> categories,
    Map<String, String>? categoryIcons,
    Map<String, String> renames,
    Set<String> deleted,
  })?
  onUpdateLorebookCategories;
  final void Function({
    int? tokenBudget,
    int? scanDepth,
    bool? recursiveScanning,
  })?
  onUpdateStoryLoreSettings;
  final StoryAttachmentActions? attachments;
  final StoryWorldlineActions? worldline;
  final Future<void> Function(BuildContext, TextStory)? branchGame;
  final void Function(String blockId, {String? title})? onForkStoryFromBlock;
  final TextPersona? Function({
    required String name,
    TextPersonaKind kind,
    String summary,
    String description,
    String povHint,
    bool isDefault,
  })?
  onCreatePersona;
  final ValueGetter<TextPersona>? onBeginPersona;
  final ValueChanged<TextPersona>? onUpdatePersona;
  final ValueChanged<String>? onDeletePersona;
  final ValueChanged<String?>? onSetDefaultPersona;
  final void Function(String storyId, String? personaId)? onBindStoryPersona;
  final void Function(String storyId, String personaId)?
  onToggleStoryMountedPersona;
  final Future<String?> Function(String personaId)? onImportPersonaAvatar;
  final Future<String?> Function(
    String personaId, {
    required String suggestedSlug,
    required bool layered,
  })?
  onImportPersonaStageImage;
  final void Function(String personaId, Set<String> fileNames)?
  onDeletePersonaAssetFiles;
  final Future<TextPersona?> Function()? onImportPersonaBundle;
  final ValueChanged<String>? onExportPersonaBundle;
  final ValueChanged<String?>? onOpenCharacterLibrary;
  final VoidCallback? onConsumeCodexPersonaJump;
  final ValueChanged<String>? onConvertLoreToPersona;
  final Future<TextScenarioTemplate?> Function()? onImportSillyTavernCard;
  final VoidCallback? onImportSillyTavernPreset;
  final void Function({
    required String filePrefix,
    required List<TextLorebookEntry> entries,
  })?
  onExportWorldInfoScoped;
  final ValueChanged<TextRegexRule>? onUpsertRegexRule;
  final ValueChanged<String>? onToggleRegexRule;
  final ValueChanged<String>? onDeleteRegexRule;
  final ValueChanged<TextDirectorMacro>? onUpsertDirectorMacro;
  final ValueChanged<String>? onDeleteDirectorMacro;
  final VoidCallback? onResetDirectorMacros;
  final void Function({
    bool? proactiveEnabled,
    bool? idleFallbackEnabled,
    int? idleFallbackSeconds,
  })?
  onUpdateProactiveSettings;
  final ValueChanged<String?>? onToggleDeadlinePaused;
  final ValueChanged<String?>? onDismissDeadlineEvent;
  final void Function({required bool hasDraft, bool typed})?
  onReportComposerActivity;
  final ValueChanged<TextRollCheckResult>? onRollCheckResolved;
  final VoidCallback? onDismissRollCheck;
  final void Function(String tabId, String itemId)? onToggleStageDeckItem;
  final void Function(String tabId, String itemId)? onUnstageDeckItem;
  final void Function(String tabId, String itemId)? onDiscardDeckItem;
  final void Function(String tabId, String itemId)? onUndoDiscardDeckItem;
  final void Function(
    String blockId,
    TextStageAudioOp op, {
    required bool isReplay,
  })?
  onStageAudioCue;
  final void Function(String, Object, bool)? onStageReading;
  final void Function(String, StagePlace)? onStageBookmark;
  final void Function(String, List<TextSoundAmbLayer>, TextSoundBgmState?)?
  onStageMix;
  final ValueChanged<String>? onBeginBlockReplay;
  final bool Function(String)? takeOpeningReplay;
  final ValueChanged<bool>? onSoundscapeSetMuted;
  final ValueChanged<double>? onSoundscapeSetBgmVolume;
  final ValueChanged<double>? onSoundscapeSetAmbVolume;
  final ValueChanged<double>? onSoundscapeSetSfxVolume;
  final void Function(String id, {double vol, int fadeMs})? onSoundscapePlayBgm;
  final VoidCallback? onSoundscapeStopBgm;
  final Future<List<int>> Function(String file, {String? storyId})?
  onSoundPeaks;
  final void Function(TextCustomAudioEntry entry, {String? storyId})?
  onAuditionCustomAudio;
  final void Function(
    String id, {
    double vol,
    TextAudioFilter filter,
    double pan,
    double pitch,
  })?
  onSoundscapeToggleAmbLayer;
  final void Function(String id, double vol)? onSoundscapeSetLayerVol;
  final ValueChanged<String>? onSoundscapeStopLayer;
  final VoidCallback? onSoundscapeFadeAll;
  final ValueChanged<String>? onAuditionBuiltinSound;
  final VoidCallback? onStopSoundscapePreview;
  final void Function(
    String builtinId,
    TextBaseSoundOverride Function(TextBaseSoundOverride current) updater,
  )?
  onUpdateBuiltinSoundOverride;
  final Future<void> Function(String builtinId)? onReplaceBuiltinSoundFile;
  final Future<void> Function(String builtinId)? onRestoreBuiltinSoundDefault;
  final VoidCallback? onRestoreAllRemovedBuiltinSounds;
  final ValueChanged<TextCustomAudioEntry>? onUpdateBaseAudio;
  final Future<void> Function(String audioId)? onReplaceBaseAudioFile;
  final ValueChanged<String>? onDeleteBaseAudio;
  final Future<void> Function({
    required String audioId,
    String? storyId,
    String? groupId,
    bool isGeneral,
  })?
  onReplaceScopedAudioFile;
  final void Function(
    String id, {
    double vol,
    TextAudioFilter filter,
    double pan,
    double pitch,
  })?
  onSoundscapePlaySfx;
  final VoidCallback? onImportCustomAudio;
  final void Function(String audioId, String note)? onUpdateCustomAudioNote;
  final ValueChanged<String>? onDeleteCustomAudio;
  final ValueChanged<String>? onToggleStoryUseGeneralAssets;
  final void Function(String storyId, String? backdropId)?
  onSetStoryDefaultBackdrop;
  final void Function(String groupId, String personaId)?
  onToggleWorldGroupPersona;
  final Future<TextStageBackdropAsset?> Function({
    String? storyId,
    String? groupId,
    bool isGeneral,
    String? overrideId,
    String? name,
    String? note,
  })?
  onImportScopedBackdrop;
  final void Function(
    TextStageBackdropAsset backdrop, {
    String? storyId,
    String? groupId,
    bool isGeneral,
  })?
  onUpdateScopedBackdrop;
  final void Function(
    String backdropId, {
    String? storyId,
    String? groupId,
    bool isGeneral,
  })?
  onDeleteScopedBackdrop;
  final Future<void> Function({String? groupId, required bool base})?
  onImportScopedAudio;
  final void Function(
    TextCustomAudioEntry entry, {
    String? storyId,
    String? groupId,
    bool isGeneral,
  })?
  onUpdateScopedAudio;
  final void Function(
    String audioId, {
    String? storyId,
    String? groupId,
    bool isGeneral,
  })?
  onDeleteScopedAudio;
  final ValueChanged<String>? onOpenCodexSection;
  final VoidCallback? onConsumeCodexSectionJump;
  final VoidCallback? onReloadFromDisk;
  final VoidCallback? onBackupUnreadable;
  final VoidCallback? onRetrySave;
  final void Function(
    String blockId,
    TextStageVisualOp op, {
    required bool isReplay,
  })?
  onStageVisualCue;
  final void Function(String blockId, int opIndex)? onInspectVisualTimeline;
  final VoidCallback? onResumeLiveVisualStage;
  final ValueChanged<TextStageEntity>? onUpsertStageEntity;
  final ValueChanged<String>? onDeleteStageEntity;
  final Future<String?> Function(
    String entityId, {
    required String suggestedSlug,
    required bool layered,
  })?
  onImportStageEntityVariant;
  final Future<String?> Function(
    String entityId, {
    required String suggestedSlug,
  })?
  onImportStageEntityPose;
  final Future<TextStageBackdropAsset?> Function({String? name, String? note})?
  onImportStageBackdrop;
  final ValueChanged<TextStageBackdropAsset>? onUpdateStageBackdrop;
  final ValueChanged<String>? onDeleteStageBackdrop;
  final ValueChanged<TextStageVisualOp>? onPreviewStageVisual;
  final VoidCallback? onClearStageVisual;
  final VoidCallback? onSwitchToWritingPi;
  final bool Function(String, String, int)? onRpAction;
  final VoidCallback? onOpenJournal, onOpenGames, onOpenWorkshop;
}
