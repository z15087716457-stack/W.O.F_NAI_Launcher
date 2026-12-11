import 'package:flutter/material.dart';

import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../kit/ui_colors.dart';

/// 资料员（图书馆档案官）专属低饱和暖棕书脊色调（取代高饱和翡翠绿，避免视觉压过中性编辑台）。
class WritingArchivistPalette {
  const WritingArchivistPalette._();

  static Color accent(UiColors c) =>
      c.dark ? const Color(0xFFC49A6C) : const Color(0xFF8F683D);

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
  });

  final String providerId;
  final String providerName;
  final String modelId;
  final String label;
  final List<String> efforts;
  final bool isFast;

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
    required this.stageMode,
    required this.activeDocPath,
    required this.activeDocLines,
    required this.activeDocEditedDirty,
    required this.highlightStartLine,
    required this.highlightEndLine,
    required this.jumpBannerReason,
    required this.pendingDiff,
    required this.canUndoWrite,
    required this.writerTurns,
    required this.writerRunning,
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
    this.globalStyleInstruction = '',
    this.autoEnterDocEditSeq = 0,
    this.handoffBriefLoading = false,
    this.lastNotice,
  });

  final bool loaded;
  final bool loading;
  final List<WritingProjectEntry> projects;
  final WritingProjectEntry? activeProject;
  final WritingWorkspaceSnapshot? snapshot;
  final WritingStageMode stageMode;
  final String? activeDocPath;
  final List<String> activeDocLines;
  final bool activeDocEditedDirty;
  final int? highlightStartLine;
  final int? highlightEndLine;
  final String? jumpBannerReason;
  final WritingPendingDiff? pendingDiff;
  final bool canUndoWrite;
  final List<WritingChatTurn> writerTurns;
  final bool writerRunning;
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
  final String globalStyleInstruction;
  final int autoEnterDocEditSeq;
  final bool handoffBriefLoading;
  final String? lastNotice;

  bool get archivistEnabled => activeProject?.archivistEnabled ?? true;

  bool get autoIndexEnabled => activeProject?.autoIndexEnabled ?? true;

  String get projectStyleInstruction => activeProject?.styleInstruction ?? '';

  bool get hasAnyStyleInstruction =>
      globalStyleInstruction.trim().isNotEmpty ||
      projectStyleInstruction.trim().isNotEmpty;

  List<WritingFreeNode> get freeNodes => snapshot?.freeNodes ?? const [];

  WritingWritePermission get writePermission =>
      activeProject?.writePermission ?? WritingWritePermission.standard;

  String get activeWorld =>
      snapshot?.activeWorld ??
      activeProject?.activeWorld ??
      activeProject?.name ??
      '';
}

/// 写作工坊纯 UI 回调契约。
@immutable
class WritingStudioActions {
  const WritingStudioActions({
    required this.onMountFolder,
    required this.onCreateProject,
    required this.onSelectProject,
    required this.onUnlinkProject,
    required this.onSelectWorld,
    required this.onCreateWorld,
    required this.onCreateChapter,
    required this.onSetStageMode,
    required this.onOpenDocument,
    required this.onJumpToLocation,
    required this.onClearJumpHighlight,
    required this.onSaveInlineLines,
    required this.onNotifyArchivistRecheck,
    required this.onApprovePendingDiff,
    required this.onRejectPendingDiff,
    required this.onUndoLastWrite,
    required this.onSendWriterMessage,
    required this.onStopWriter,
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
    this.onSetAutoIndexEnabled,
    this.onOpenStyleInstructions,
    this.onRequestHandoffBrief,
    this.onAskArchivistAboutSelection,
  });

  final VoidCallback onMountFolder;
  final VoidCallback onCreateProject;
  final ValueChanged<String> onSelectProject;
  final ValueChanged<String> onUnlinkProject;
  final ValueChanged<String> onSelectWorld;
  final VoidCallback onCreateWorld;
  final VoidCallback onCreateChapter;
  final ValueChanged<WritingStageMode> onSetStageMode;
  final ValueChanged<String> onOpenDocument;
  final ValueChanged<WritingLocationRef> onJumpToLocation;
  final VoidCallback onClearJumpHighlight;
  final ValueChanged<List<String>> onSaveInlineLines;
  final VoidCallback onNotifyArchivistRecheck;
  final VoidCallback onApprovePendingDiff;
  final VoidCallback onRejectPendingDiff;
  final VoidCallback onUndoLastWrite;
  final ValueChanged<String> onSendWriterMessage;
  final VoidCallback onStopWriter;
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
  final VoidCallback onOpenModelSettings;
  final VoidCallback onRefreshWorkspace;
  final ValueChanged<String?>? onSetDocFontFamily;
  final ValueChanged<WritingEngineMode>? onSetEngineMode;
  final ValueChanged<WritingFreeNodeKind>? onCreateFreeItem;
  final ValueChanged<String>? onToggleFreeFolder;
  final ValueChanged<WritingFreeNode>? onRenameFreeNode;
  final void Function(String nodeId, WritingFreeNodeKind kind)? onSetFreeNodeKind;
  final void Function(String nodeId, String? targetParentId, int? targetIndex)?
  onMoveFreeNode;
  final ValueChanged<WritingFreeNode>? onRemoveFreeNode;
  final ValueChanged<bool>? onSetSplitViewEnabled;
  final ValueChanged<double>? onSetSplitRatio;
  final ValueChanged<bool>? onSetAutoIndexEnabled;
  final VoidCallback? onOpenStyleInstructions;
  final VoidCallback? onRequestHandoffBrief;
  final ValueChanged<WritingQuoteRef>? onAskArchivistAboutSelection;
}
