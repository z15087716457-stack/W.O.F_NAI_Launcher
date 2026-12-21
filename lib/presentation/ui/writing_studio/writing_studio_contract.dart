import 'package:flutter/material.dart';

import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../kit/ui_colors.dart';

/// 资料员（图书馆档案官）专属低饱和暖棕书脊色调（取代高饱和翡翠绿，避免视觉压过中性编辑台）。
class WritingArchivistPalette {
  const WritingArchivistPalette._();

  static Color accent(UiColors c) =>
      c.dark ? const Color(0xFFC49A6C) : const Color(0xFF8F683D);

  static Color landscape(UiColors c) => c.goldInk;

  static Color text(UiColors c) =>
      c.dark ? const Color(0xFFDFC4A6) : const Color(0xFF6D4E2B);

  static Color soft(UiColors c) =>
      accent(c).withValues(alpha: c.dark ? 0.14 : 0.11);

  static Color border(UiColors c) =>
      accent(c).withValues(alpha: c.dark ? 0.28 : 0.30);

  static Color bannerBg(UiColors c) =>
      c.dark ? const Color(0xFF191613) : const Color(0xFFF7F3EE);

  static Color stripeYellow(UiColors c) =>
      c.dark ? const Color(0xFFB48A5E) : const Color(0xFF9C7245);

  static Color stripeDark(UiColors c) =>
      c.dark ? const Color(0xFF191613) : const Color(0xFFEFE8DF);
}

/// 顶部方案 C 模型编排器中的一个可选第三方模型项（只包含启用且支持工具调用的模型）。
@immutable
class WritingModelChoice {
  const WritingModelChoice({
    required this.providerId,
    required this.providerName,
    required this.modelId,
    required this.label,
    this.efforts = const ['low', 'medium', 'high'],
    this.isFast = false,
    this.vision = false,
  });

  final String providerId;
  final String providerName;
  final String modelId;
  final String label;
  final List<String> efforts;
  final bool isFast;
  final bool vision;

  bool matches(String pid, String mid) => providerId == pid && modelId == mid;
}

/// 写作工坊纯 UI 视图数据契约（严禁在 UI 层直接读 Riverpod / provider）。
@immutable
class WritingStudioViewData {
  const WritingStudioViewData({
    required this.loaded,
    required this.loading,
    required this.projects,
    required this.activeProject,
    required this.snapshot,
    this.browsingBook,
    required this.stageMode,
    required this.activeDocPath,
    required this.activeDocLines,
    this.activeDocSource = '',
    required this.highlightStartLine,
    required this.highlightEndLine,
    required this.jumpBannerReason,
    this.proposals = const [],
    this.reviewed = const {},
    this.staleProposal,
    this.desk,
    required this.canUndoWrite,
    required this.writerTurns,
    required this.writerRunning,
    this.writerRetryProgress,
    required this.writerContextTokens,
    required this.writerContextWindow,
    required this.archivistBusy,
    required this.archivistDockOpen,
    required this.availableModels,
    required this.resolvedWriterProviderId,
    required this.resolvedWriterModelId,
    required this.resolvedWriterEffort,
    required this.resolvedArchivistProviderId,
    required this.resolvedArchivistModelId,
    required this.resolvedArchivistEffort,
    this.engineMode = WritingEngineMode.pi,
    this.docFontFamily,
    this.availableSystemFonts = const [],
    this.chapterActivities = const {},
    this.splitViewEnabled = false,
    this.splitRatio = 0.48,
    this.hasAnyStyleInstruction = false,
    this.autoEnterDocEditSeq = 0,
    this.lastNotice,
  });

  final bool loaded;
  final bool loading;
  final List<WritingProjectEntry> projects;
  final WritingProjectEntry? activeProject;
  final WritingWorkspaceSnapshot? snapshot;
  final WritingWorkspaceSnapshot? browsingBook;
  WritingWorkspaceSnapshot? get sidebar => browsingBook ?? snapshot;
  final WritingStageMode stageMode;
  final String? activeDocPath;
  final List<String> activeDocLines;
  final String activeDocSource;
  final int? highlightStartLine;
  final int? highlightEndLine;
  final String? jumpBannerReason;
  final List<WritingPendingDiff> proposals;
  final Map<WritingPendingDiff, bool> reviewed;
  final String? staleProposal;
  final WritingDesk? desk;
  String? get session => activeProject?.writerSessionFor(activeWorld);
  WritingDraft? get draft => desk?.draft(session);
  final bool canUndoWrite;
  final List<WritingChatTurn> writerTurns;
  final bool writerRunning;
  final ({int attempt, int limit, int? waitId})? writerRetryProgress;
  final int writerContextTokens;
  final int writerContextWindow;
  final bool archivistBusy;
  final bool archivistDockOpen;
  final List<WritingModelChoice> availableModels;
  final String resolvedWriterProviderId;
  final String resolvedWriterModelId;
  final String resolvedWriterEffort;
  final String resolvedArchivistProviderId;
  final String resolvedArchivistModelId;
  final String resolvedArchivistEffort;
  final WritingEngineMode engineMode;
  final String? docFontFamily;
  final List<String> availableSystemFonts;
  final Map<String, WritingChapterActivity> chapterActivities;
  final bool splitViewEnabled;
  final double splitRatio;
  final bool hasAnyStyleInstruction;
  final int autoEnterDocEditSeq;
  final String? lastNotice;

  bool get archivistEnabled => activeProject?.archivistEnabled ?? true;

  List<WritingFreeNode> get freeNodes => snapshot?.freeNodes ?? const [];

  WritingWritePermission get writePermission =>
      activeProject?.writePermission ?? WritingWritePermission.standard;

  (String?, String) get scope => (activeProject?.id, activeWorld);

  String get activeWorld =>
      snapshot?.activeWorld ??
      activeProject?.activeWorld ??
      activeProject?.name ??
      '';
}

typedef WritingNoteChoice = ({
  List<String> paths,
  ValueChanged<String?> select,
});

/// 写作工坊纯 UI 回调契约。
@immutable
class WritingStudioActions {
  const WritingStudioActions({
    required this.onMountFolder,
    required this.onCreateProject,
    required this.onSelectProject,
    required this.onUnlinkProject,
    required this.onSelectWorld,
    this.onBrowseBook,
    required this.onCreateWorld,
    required this.onCreateChapter,
    required this.onSetStageMode,
    required this.onOpenDocument,
    required this.onJumpToLocation,
    required this.onClearJumpHighlight,
    required this.onSaveInlineLines,
    this.onReviewInlineDraft,
    this.onSaveDesk,
    this.onCompare,
    this.onVersions,
    this.onRestoreVersion,
    this.onDecide,
    this.onRevisit,
    this.onReadDocument,
    this.onLoadHistory,
    this.noteChoice,
    this.onOpenSession,
    this.onResumeWriter,
    this.onCompactWriter,
    this.onForkWriter,
    this.onSearchBook,
    required this.onUndoLastWrite,
    required this.onSendWriterMessage,
    this.onPickAttachments,
    this.onPasteAttachments,
    this.wrapComposerDrop,
    required this.onStopWriter,
    this.onRetryWriterNow,
    required this.onStartNewWriterSession,
    required this.onSetWriterModel,
    required this.onSetWriterEffort,
    required this.onSetArchivistEnabled,
    required this.onSetArchivistModel,
    required this.onSetArchivistEffort,
    required this.onSetWritePermission,
    required this.onToggleArchivistDock,
    required this.onOpenArchivistDock,
    required this.onRunExport,
    required this.onRunQuickAudit,
    required this.onOpenWorkspaceFolder,
    this.onCopyInstructions,
    this.onSyncFiles,
    this.onPublishBook,
    required this.onOpenModelSettings,
    required this.onRefreshWorkspace,
    this.onSetDocFontFamily,
    this.onSetEngineMode,
    this.onCreateFreeItem,
    this.onToggleFreeFolder,
    this.onRenameFreeNode,
    this.onSetFreeNodeKind,
    this.onMoveFreeNode,
    this.onRemoveFreeNode,
    this.onSetSplitViewEnabled,
    this.onSetSplitRatio,
    this.onOpenStyleInstructions,
    this.onAskArchivistAboutSelection,
  });

  final WritingNoteChoice? noteChoice;
  final VoidCallback? onSaveDesk;
  final List<WritingDiffLine> Function(String before, String after)? onCompare;
  final Future<({String body, List<WritingVersion> older})?> Function(
    String path,
  )?
  onVersions;
  final Future<bool> Function(String path, String expected, String body)?
  onRestoreVersion;
  final Future<void> Function(String id, bool accept)? onDecide;
  final Future<void> Function(WritingPendingDiff diff)? onRevisit;
  final Future<String?> Function(String path)? onReadDocument;
  final Future<List<WritingHistory>> Function()? onLoadHistory;
  final Future<void> Function(WritingHistory record)? onOpenSession;
  final VoidCallback? onResumeWriter;
  final VoidCallback? onCompactWriter;
  final Future<void> Function(int keepTurns, {String? resend})? onForkWriter;
  final Future<List<WritingLocationRef>?> Function(String query)? onSearchBook;
  final VoidCallback onMountFolder;
  final VoidCallback onCreateProject;
  final ValueChanged<String> onSelectProject;
  final ValueChanged<String> onUnlinkProject;
  final ValueChanged<String> onSelectWorld;
  final ValueChanged<String>? onBrowseBook;
  final VoidCallback onCreateWorld;
  final VoidCallback onCreateChapter;
  final ValueChanged<WritingStageMode> onSetStageMode;
  final ValueChanged<String> onOpenDocument;
  final ValueChanged<WritingLocationRef> onJumpToLocation;
  final VoidCallback onClearJumpHighlight;
  final Future<bool> Function(WritingDocumentTarget, List<String>)
  onSaveInlineLines;
  final Future<({String disk, String copy})?> Function(
    WritingDocumentTarget,
    String,
  )?
  onReviewInlineDraft;
  final VoidCallback onUndoLastWrite;
  final void Function(String text, List<WritingAttachment> attachments)
  onSendWriterMessage;
  final Future<List<WritingAttachment>> Function()? onPickAttachments;
  final Future<({List<WritingAttachment> attachments, String? text})>
  Function()?
  onPasteAttachments;
  final Widget Function(
    BuildContext context,
    Widget child,
    ValueChanged<List<WritingAttachment>> onDrop,
    ValueChanged<bool> onHighlight,
  )?
  wrapComposerDrop;
  final VoidCallback onStopWriter;
  final ValueChanged<int>? onRetryWriterNow;
  final VoidCallback onStartNewWriterSession;
  final void Function(String providerId, String modelId) onSetWriterModel;
  final ValueChanged<String> onSetWriterEffort;
  final ValueChanged<bool> onSetArchivistEnabled;
  final void Function(String providerId, String modelId) onSetArchivistModel;
  final ValueChanged<String> onSetArchivistEffort;
  final ValueChanged<WritingWritePermission> onSetWritePermission;
  final VoidCallback onToggleArchivistDock;
  final VoidCallback onOpenArchivistDock;
  final VoidCallback onRunExport;
  final VoidCallback onRunQuickAudit;
  final VoidCallback onOpenWorkspaceFolder;
  final VoidCallback? onCopyInstructions, onSyncFiles, onPublishBook;
  final VoidCallback onOpenModelSettings;
  final VoidCallback onRefreshWorkspace;
  final ValueChanged<String?>? onSetDocFontFamily;
  final ValueChanged<WritingEngineMode>? onSetEngineMode;
  final ValueChanged<WritingFreeNodeKind>? onCreateFreeItem;
  final ValueChanged<String>? onToggleFreeFolder;
  final ValueChanged<WritingFreeNode>? onRenameFreeNode;
  final void Function(String nodeId, WritingFreeNodeKind kind)?
  onSetFreeNodeKind;
  final void Function(String nodeId, String? targetParentId, int? targetIndex)?
  onMoveFreeNode;
  final ValueChanged<WritingFreeNode>? onRemoveFreeNode;
  final ValueChanged<bool>? onSetSplitViewEnabled;
  final ValueChanged<double>? onSetSplitRatio;
  final VoidCallback? onOpenStyleInstructions;
  final ValueChanged<WritingQuoteRef>? onAskArchivistAboutSelection;
}
