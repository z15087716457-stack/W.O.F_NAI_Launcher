import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/nai_agent/pi_host_client.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/models/creation_statistics.dart';
import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../../../data/services/writing_studio_service.dart';
import '../../prompt_assistant/providers/prompt_assistant_config_provider.dart';
import '../nai_agent/nai_agent_questions.dart';
import '../nai_agent/nai_agent_session_provider.dart';
import '../nai_agent/nai_agent_workspace_provider.dart';
import '../nai_agent/nai_text_agent_provider.dart';
import 'writing_archivist_service.dart';
import 'writing_tool_result.dart';

const writerNoteChat = 'writer-note';
final writerQuestionsProvider = ChangeNotifierProvider<NaiAgentQuestions>(
  (ref) => NaiAgentQuestions(),
);

enum _WriterCommand { send, resume, compact, fork }

typedef WritingFileUndo = ({
  String relativePath,
  String content,
  String writtenContent,
});

/// 写作工坊聚合状态（独立于互动冒险 `TextStudioState`）。
@immutable
class WritingStudioState {
  const WritingStudioState({
    this.loaded = false,
    this.loading = false,
    this.projects = const [],
    this.activeProjectId,
    this.snapshot,
    this.browsingBook,
    this.stageMode = WritingStageMode.writer,
    this.activeDocPath,
    this.activeDocLines = const [],
    this.activeDocSource = '',
    this.highlightStartLine,
    this.highlightEndLine,
    this.jumpBannerReason,
    this.proposals = const [],
    this.reviewed = const {},
    this.staleProposal,
    this.desk,
    this.lastUndoFile,
    this.writerTurns = const [],
    this.writerRunning = false,
    this.writerRetryProgress,
    this.writerContextTokens = 0,
    this.writerContextWindow = 0,
    this.archivistBusy = false,
    this.activeAuditSessionId,
    this.docFontFamily,
    this.engineMode = WritingEngineMode.pi,
    this.chapterActivities = const {},
    this.splitViewEnabled = false,
    this.splitRatio = 0.48,
    this.writerPromptPrefix = '',
    this.globalStyleInstruction = '',
    this.autoEnterDocEditSeq = 0,
    this.lastNotice,
    this.lastRecoveryPath,
  });

  final bool loaded;
  final bool loading;
  final List<WritingProjectEntry> projects;
  final String? activeProjectId;
  final WritingWorkspaceSnapshot? snapshot;

  // 仅在主笔面向整个工作区时，左栏可独立浏览一本书。不会进入会话或工具上下文。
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
  final WritingFileUndo? lastUndoFile;
  final List<WritingChatTurn> writerTurns;
  final bool writerRunning;
  final ({int attempt, int limit, int? waitId})? writerRetryProgress;
  final int writerContextTokens;
  final int writerContextWindow;
  final bool archivistBusy;

  /// 右侧资料员侧栏当前聚焦的会话 ID：`null` 代表主常驻图书馆会话，非空代表某个并发体检分片 ID。
  final String? activeAuditSessionId;

  /// 稿纸阅读与手改自选系统字体名（null 表示跟随全局默认字体）。
  final String? docFontFamily;

  /// 写作工坊引擎分栏：Pi 长篇双代理写作框架 vs NovelAI 官方小说续写。
  final WritingEngineMode engineMode;

  /// #6 Harness 章节实时状态映射（键为项目内规范化相对路径）。
  final Map<String, WritingChapterActivity> chapterActivities;

  /// 中央主舞台是否开启「左稿纸 | 右主笔」分屏态。
  final bool splitViewEnabled;
  final double splitRatio;

  /// 所有项目共用，分别放在主笔内置提示词之前和之后。
  final String writerPromptPrefix;
  final String globalStyleInstruction;

  /// 新建文档/章节时自增，通知文档舞台立即切入原地行编辑模式。
  final int autoEnterDocEditSeq;

  final String? lastNotice;
  final String? lastRecoveryPath;

  WritingProjectEntry? get activeProject {
    if (projects.isEmpty) return null;
    if (activeProjectId != null) {
      for (final item in projects) {
        if (item.id == activeProjectId) return item;
      }
    }
    return projects.first;
  }

  String get activeWorld =>
      snapshot?.activeWorld ??
      activeProject?.activeWorld ??
      activeProject?.name ??
      '';

  WritingStudioState copyWith({
    bool? loaded,
    bool? loading,
    List<WritingProjectEntry>? projects,
    String? activeProjectId,
    bool clearActiveProjectId = false,
    WritingWorkspaceSnapshot? snapshot,
    bool clearSnapshot = false,
    WritingWorkspaceSnapshot? browsingBook,
    WritingStageMode? stageMode,
    String? activeDocPath,
    bool clearActiveDoc = false,
    List<String>? activeDocLines,
    String? activeDocSource,
    int? highlightStartLine,
    int? highlightEndLine,
    String? jumpBannerReason,
    bool clearJump = false,
    List<WritingPendingDiff>? proposals,
    Map<WritingPendingDiff, bool>? reviewed,
    String? staleProposal,
    WritingDesk? desk,
    WritingFileUndo? lastUndoFile,
    bool clearUndo = false,
    List<WritingChatTurn>? writerTurns,
    bool? writerRunning,
    ({int attempt, int limit, int? waitId})? writerRetryProgress,
    bool clearWriterRetryProgress = false,
    int? writerContextTokens,
    int? writerContextWindow,
    bool? archivistBusy,
    String? activeAuditSessionId,
    bool clearActiveAuditSession = false,
    String? docFontFamily,
    bool clearDocFontFamily = false,
    WritingEngineMode? engineMode,
    Map<String, WritingChapterActivity>? chapterActivities,
    bool? splitViewEnabled,
    double? splitRatio,
    String? writerPromptPrefix,
    String? globalStyleInstruction,
    int? autoEnterDocEditSeq,
    String? lastNotice,
    String? lastRecoveryPath,
    bool clearNotice = false,
  }) => WritingStudioState(
    loaded: loaded ?? this.loaded,
    loading: loading ?? this.loading,
    projects: projects ?? this.projects,
    activeProjectId: clearActiveProjectId
        ? null
        : (activeProjectId ?? this.activeProjectId),
    snapshot: clearSnapshot ? null : (snapshot ?? this.snapshot),
    browsingBook: clearSnapshot
        ? null
        : snapshot == null
        ? browsingBook ?? this.browsingBook
        : snapshot.workspaceWide &&
              snapshot.project.id == sidebar?.project.id &&
              snapshot.worlds.contains(sidebar?.activeWorld)
        ? browsingBook ?? sidebar
        : null,
    stageMode: stageMode ?? this.stageMode,
    activeDocPath: clearActiveDoc
        ? null
        : (activeDocPath ?? this.activeDocPath),
    activeDocSource: clearActiveDoc
        ? ''
        : activeDocSource ?? this.activeDocSource,
    activeDocLines: clearActiveDoc
        ? const []
        : (activeDocLines ?? this.activeDocLines),
    highlightStartLine: clearJump
        ? null
        : (highlightStartLine ?? this.highlightStartLine),
    highlightEndLine: clearJump
        ? null
        : (highlightEndLine ?? this.highlightEndLine),
    jumpBannerReason: clearJump
        ? null
        : (jumpBannerReason ?? this.jumpBannerReason),
    proposals: proposals ?? this.proposals,
    reviewed: (stageMode ?? this.stageMode) == WritingStageMode.diff
        ? reviewed ?? this.reviewed
        : const {},
    staleProposal:
        staleProposal ??
        (proposals != null && !proposals.any((p) => p.id == this.staleProposal)
            ? null
            : this.staleProposal),
    desk: desk ?? this.desk,
    lastUndoFile: clearUndo ? null : (lastUndoFile ?? this.lastUndoFile),
    writerTurns: writerTurns ?? this.writerTurns,
    writerRunning: writerRunning ?? this.writerRunning,
    writerRetryProgress: clearWriterRetryProgress || writerRunning == false
        ? null
        : (writerRetryProgress ?? this.writerRetryProgress),
    writerContextTokens: writerContextTokens ?? this.writerContextTokens,
    writerContextWindow: writerContextWindow ?? this.writerContextWindow,
    archivistBusy: archivistBusy ?? this.archivistBusy,
    activeAuditSessionId: clearActiveAuditSession
        ? null
        : (activeAuditSessionId ?? this.activeAuditSessionId),
    docFontFamily: clearDocFontFamily
        ? null
        : (docFontFamily ?? this.docFontFamily),
    engineMode: engineMode ?? this.engineMode,
    chapterActivities: chapterActivities ?? this.chapterActivities,
    splitViewEnabled: splitViewEnabled ?? this.splitViewEnabled,
    splitRatio: splitRatio ?? this.splitRatio,
    writerPromptPrefix: writerPromptPrefix ?? this.writerPromptPrefix,
    globalStyleInstruction:
        globalStyleInstruction ?? this.globalStyleInstruction,
    autoEnterDocEditSeq: autoEnterDocEditSeq ?? this.autoEnterDocEditSeq,
    lastNotice: clearNotice ? null : (lastNotice ?? this.lastNotice),
    lastRecoveryPath: clearNotice || lastNotice != null
        ? lastRecoveryPath
        : this.lastRecoveryPath,
  );
}

/// 写作工坊本地数据目录（位于 `text-agent-data/` 同级 `writing-studio-data/`，不污染外部挂载目录）。
final writingStudioServiceProvider = Provider<WritingStudioService>((ref) {
  final textRoot = ref.read(textAgentWorkspaceStoreProvider).root;
  final dataRoot = Directory(
    p.join(textRoot.parent.path, 'writing-studio-data'),
  );
  return WritingStudioService(dataRoot: dataRoot);
});

/// 写作工坊主控制器：管理本地项目挂载/新建、文件系统热重载、主笔 Pi 会话（默认强制保留历史思维链）、
/// 落盘三档审批门禁与 Diff 审阅、以及常驻资料员与并行体检调度。
class WritingStudioController extends StateNotifier<WritingStudioState> {
  WritingStudioController(this._ref) : super(const WritingStudioState());

  final Ref _ref;
  static const _uuid = Uuid();

  WritingStudioService get _storage => _ref.read(writingStudioServiceProvider);
  WritingArchivistService get _archivist =>
      _ref.read(writingArchivistServiceProvider);

  StreamSubscription<FileSystemEvent>? _fsWatchSub;
  Timer? _fsDebounce;
  String? _watchedRoot;
  PiHostClient? _activeWriterClient;
  NaiAgentCancellation? _activeWriterCancel;
  bool _disposed = false;
  int _activation = 0;
  final Map<String, String> _injectedTreeFingerprintBySession = {};

  bool _isActive(WritingProjectEntry project, String world) =>
      !_disposed &&
      state.activeProject?.id == project.id &&
      state.activeWorld == world;

  Future<void>? _initialLoad;

  Future<void> ensureLoaded() {
    if (state.loaded) return Future.value();
    return _initialLoad ??= _readWorkspace().whenComplete(
      () => _initialLoad = null,
    );
  }

  Future<void> _readWorkspace() async {
    state = state.copyWith(loading: true, clearNotice: true);
    try {
      final reg = await _storage.loadRegistry();
      if (_disposed) return;
      state = state.copyWith(
        loaded: true,
        loading: false,
        projects: reg.projects,
        activeProjectId:
            reg.activeProjectId ??
            (reg.projects.isNotEmpty ? reg.projects.first.id : null),
        docFontFamily: reg.docFontFamily,
        clearDocFontFamily: reg.docFontFamily == null,
        engineMode: reg.engineMode,
        writerPromptPrefix: reg.writerPromptPrefix,
        globalStyleInstruction: reg.globalStyleInstruction,
        splitViewEnabled: reg.splitViewEnabled,
        splitRatio: reg.splitRatio,
      );
    } catch (_) {
      if (!_disposed) {
        state = state.copyWith(
          loading: false,
          lastNotice: currentL10n.writing_registryReadFailed,
        );
      }
      return;
    }
    if (state.activeProject != null) {
      final project = state.activeProject!;
      final snap = await _storage.inspectWorkspace(
        project,
        world: project.activeWorld,
      );
      if (_disposed || state.activeProject != project) return;
      final saved = await _readDesk(project, snap.activeWorld);
      if (_disposed || state.activeProject != project) return;
      state = state.copyWith(
        desk: saved.desk,
        proposals: saved.proposals,
        stageMode: saved.desk.reading
            ? WritingStageMode.document
            : WritingStageMode.writer,
      );
      await _refreshWorkspace(loadWriterHistory: true, loaded: snap);
    }
  }

  Future<({WritingDesk desk, List<WritingPendingDiff> proposals})> _readDesk(
    WritingProjectEntry project,
    String world,
  ) async {
    final desk = await _storage.loadDesk(project.id, world);
    final proposals = await _storage.loadProposals(project.id, world);
    return (desk: desk, proposals: proposals);
  }

  Timer? _deskTimer;
  void scheduleDeskSave() {
    _deskTimer?.cancel();
    _deskTimer = Timer(const Duration(milliseconds: 250), saveDesk);
  }

  Future<void> saveDesk() async {
    _deskTimer?.cancel();
    final project = state.activeProject, desk = state.desk;
    if (project == null || desk == null) return;
    await _saveWorkspaceState(
      _storage.saveDesk(project.id, state.activeWorld, desk),
    );
  }

  Future<void> _saveWorkspaceState(Future<void> write) async {
    final project = state.activeProject!;
    final world = state.activeWorld;
    try {
      await write;
    } on FileSystemException {
      if (_isActive(project, world)) {
        state = state.copyWith(lastNotice: currentL10n.writing_saveFailed);
      }
    } on WritingWriteConflict catch (e) {
      if (_isActive(project, world)) {
        state = state.copyWith(lastNotice: e.message);
      }
    }
  }

  void _requireRegistry() {
    if (!state.loaded) {
      throw WritingWriteConflict(currentL10n.writing_registryReadFailed);
    }
  }

  /// 刷新当前项目的真实磁盘目录快照（并按需热重载当前打开文档与主笔会话历史）。
  Future<void> refreshWorkspace({bool loadWriterHistory = false}) =>
      _refreshWorkspace(loadWriterHistory: loadWriterHistory);

  Future<void> _refreshWorkspace({
    required bool loadWriterHistory,
    WritingWorkspaceSnapshot? loaded,
  }) async {
    final project = state.activeProject;
    if (project == null) {
      _stopWatcher();
      state = state.copyWith(clearSnapshot: true, clearActiveDoc: true);
      return;
    }
    final world = state.activeWorld;
    _ensureWatcher(project.rootPath);
    final snap =
        loaded ??
        await _storage.inspectWorkspace(project, world: project.activeWorld);
    final onDisk = await Directory(project.rootPath).exists();
    if (!_isActive(project, world)) return;

    if (loaded == null && onDisk && snap.activeWorld != world) {
      await selectWorld(snap.activeWorld);
      return;
    }
    if (onDisk && !snap.workspaceWide) {
      await _storage.history.observe(
        bookId(project.id, snap.activeWorld),
        snap.totalWords,
      );
    }
    if (!_isActive(project, world)) return;
    final browsing = state.browsingBook;
    final refreshed =
        browsing != null &&
            loaded == null &&
            snap.worlds.contains(browsing.activeWorld)
        ? await _storage.inspectWorkspace(project, world: browsing.activeWorld)
        : null;
    if (!_isActive(project, world)) return;
    final originalPath = state.activeDocPath;
    // 只在首次打开时回退到上次文档、末章或草稿纸。
    final Iterable<String> candidates = originalPath != null
        ? [originalPath]
        : {
            if (state.desk?.document case final path?) path,
            if (!snap.workspaceWide &&
                project.lastOpenedDocPath?.trim().isNotEmpty == true)
              project.lastOpenedDocPath!.trim(),
            if (snap.chapters.isNotEmpty) snap.chapters.last.relativePath,
            if (snap.notePath != null) snap.notePath!,
          };
    String? docPath;
    String? source;
    for (final path in candidates) {
      try {
        source = await _storage.readTextFile(project, path);
        docPath = path;
        break;
      } on FileSystemException {
        continue;
      }
    }

    final history = loadWriterHistory && !state.writerRunning
        ? await _storage.loadWriterTurns(
            project.writerSessionFor(snap.activeWorld),
          )
        : null;
    if (!_isActive(project, world)) return;
    final saved = state
        .desk
        ?.drafts[project.writerSessionFor(snap.activeWorld)]
        ?.composition;
    final resolvedWindow = _resolveWriterContextWindow(project);
    final sameDoc = state.activeDocPath == originalPath;
    state = state.copyWith(
      snapshot: snap,
      browsingBook: state.browsingBook == browsing ? refreshed : null,
      clearActiveDoc: sameDoc && docPath == null,
      activeDocPath: sameDoc ? docPath : null,
      activeDocLines: sameDoc && source != null
          ? _splitLinesKeepEmpty(source)
          : null,
      activeDocSource: sameDoc ? source : null,
      writerTurns: state.writerRunning ? null : history?.turns,
      writerContextTokens: history == null
          ? null
          : saved?.used ?? history.estimatedTokens,
      writerContextWindow: resolvedWindow ?? 0,
    );
  }

  void _ensureWatcher(String rootPath) {
    if (_watchedRoot == rootPath && _fsWatchSub != null) return;
    _stopWatcher();
    final dir = Directory(rootPath);
    if (!dir.existsSync()) return;
    _watchedRoot = rootPath;
    try {
      _fsWatchSub = dir.watch(recursive: true).listen((event) {
        if (_disposed) return;
        final normalized = event.path.replaceAll('\\', '/');
        if (normalized.contains('/.git/') || normalized.endsWith('.tmp')) {
          return;
        }
        _fsDebounce?.cancel();
        _fsDebounce = Timer(const Duration(milliseconds: 480), () {
          if (!_disposed) unawaited(refreshWorkspace());
        });
      }, onError: (_) {});
    } catch (_) {}
  }

  void _stopWatcher() {
    _fsDebounce?.cancel();
    _fsDebounce = null;
    unawaited(_fsWatchSub?.cancel());
    _fsWatchSub = null;
    _watchedRoot = null;
  }

  /// 新建统一空白写作项目（不再强分单书/多世界，自由资料区按需生长），自动填充默认主笔与资料员模型。
  Future<WritingProjectEntry> createProject({
    required String name,
    WritingProjectKind kind = WritingProjectKind.singleBook,
    String? initialWorldName,
    String? customParentDir,
  }) async {
    _requireRegistry();
    final base = await _storage.createProject(
      name: name,
      kind: kind,
      initialWorldName: initialWorldName,
      customParentDir: customParentDir,
    );
    final hydrated = _applyDefaultModels(base.copyWith(activeWorld: ''));
    await _activateWorkspace([hydrated, ...state.projects], hydrated.id);
    return hydrated;
  }

  /// 直接挂载电脑上已有的本地写作工作区（如 `E:\A.I\Novel`）。
  Future<WritingProjectEntry> mountExternalFolder(
    String folderPath, {
    String? customName,
    String? linkedProjectId,
  }) async {
    _requireRegistry();
    final normalized = p.normalize(p.absolute(folderPath));
    final existing = state.projects
        .where(
          (item) =>
              p.normalize(item.rootPath).toLowerCase() ==
              normalized.toLowerCase(),
        )
        .firstOrNull;
    if (existing != null) {
      await selectProject(existing.id);
      return existing;
    }
    final entry = await _storage.mountExternalFolder(
      normalized,
      customName: customName,
    );
    final mounted = _applyDefaultModels(
      linkedProjectId != null &&
              !state.projects.any((p) => p.id == linkedProjectId)
          ? entry.copyWith(id: linkedProjectId)
          : entry,
    );
    await _activateWorkspace([mounted, ...state.projects], mounted.id);
    return mounted;
  }

  /// 从已登记列表移除项目（绝不删除硬盘里的原始写作文件）。
  Future<void> unlinkProject(String projectId) async {
    final next = state.projects.where((p) => p.id != projectId).toList();
    if (state.activeProjectId == projectId) {
      await _activateWorkspace(next, next.firstOrNull?.id);
    } else {
      await _persistRegistry(
        projects: next,
        activeProjectId: state.activeProjectId,
      );
      state = state.copyWith(projects: next);
    }
  }

  Future<void> selectProject(String projectId) async {
    if (state.activeProjectId == projectId) return;
    await _activateWorkspace(state.projects, projectId);
  }

  String? _requestedBook;
  Future<void> browseBook(String name) async {
    final project = state.activeProject;
    if (project == null || state.activeWorld.isNotEmpty) return;
    _requestedBook = name;
    if (name == state.browsingBook?.activeWorld) return;
    final book = await _storage.inspectWorkspace(project, world: name);
    if (_isActive(project, '') &&
        name == _requestedBook &&
        book.activeWorld == name) {
      state = state.copyWith(browsingBook: book);
    }
  }

  Future<void> selectWorld(String worldName) async {
    final project = state.activeProject;
    if (project == null || state.activeWorld == worldName) return;
    final next = [
      for (final item in state.projects)
        if (item.id == project.id)
          item.copyWith(
            activeWorld: worldName,
            clearLastOpenedDocPath: true,
            updatedAt: DateTime.now(),
          )
        else
          item,
    ];
    await _activateWorkspace(next, project.id);
  }

  Future<void> _activateWorkspace(
    List<WritingProjectEntry> projects,
    String? projectId,
  ) async {
    final activation = ++_activation;
    if (state.writerRunning) await stopWriter();
    await saveDesk();
    if (_disposed || activation != _activation) return;
    final next = projects.where((item) => item.id == projectId).firstOrNull;
    // 目录与作品名一起切换，保留当前树直到目标快照可用。
    final snap = next == null
        ? null
        : await _storage.inspectWorkspace(next, world: next.activeWorld);
    if (_disposed || activation != _activation) return;
    final saved = next == null || snap == null
        ? (desk: WritingDesk(), proposals: <WritingPendingDiff>[])
        : await _readDesk(next, snap.activeWorld);
    if (_disposed || activation != _activation) return;
    await _persistRegistry(projects: projects, activeProjectId: projectId);
    if (_disposed || activation != _activation) return;
    state = state.copyWith(
      projects: projects,
      activeProjectId: projectId,
      clearActiveProjectId: projectId == null,
      stageMode: saved.desk.reading
          ? WritingStageMode.document
          : WritingStageMode.writer,
      snapshot: snap,
      clearSnapshot: snap == null,
      clearActiveDoc: true,
      clearJump: true,
      desk: saved.desk,
      proposals: saved.proposals,
      clearUndo: true,
      clearNotice: true,
      clearActiveAuditSession: true,
      archivistBusy: false,
      chapterActivities: const {},
      writerTurns: const [],
      writerContextTokens: 0,
    );
    await _refreshWorkspace(loadWriterHistory: true, loaded: snap);
  }

  Future<void> createWorld(String worldName) async {
    await createFreeBook(worldName);
  }

  // ───────── 自由资料区树操作（4 组件原语 + 折叠分组 + 行内拖拽）─────────

  Future<void> createFreeFolder(String name, {String? parentFolderId}) async {
    final project = state.activeProject;
    if (project == null) return;
    await _storage.createFreeFolder(
      project,
      name: name,
      parentFolderId: parentFolderId,
    );
    await refreshWorkspace();
  }

  Future<String?> createFreeDocument({
    required String name,
    required WritingFreeNodeKind kind,
    String? parentFolderId,
    int? wordLimit,
    bool openInEditMode = true,
  }) async {
    final project = state.activeProject;
    if (project == null) return null;
    final res = await _storage.createFreeDocument(
      project,
      name: name,
      kind: kind,
      parentFolderId: parentFolderId,
      wordLimit: wordLimit,
    );
    await refreshWorkspace();
    if (openInEditMode) {
      await openDocument(
        res.relativePath,
        switchToDocView: !state.splitViewEnabled,
        enterInlineEdit: true,
      );
    }
    return res.relativePath;
  }

  Future<String?> createFreeBook(String name, {String? parentFolderId}) async {
    final project = state.activeProject;
    if (project == null) return null;
    final world = state.activeWorld;
    try {
      final res = await _storage.createBookNode(
        project,
        name: name,
        parentFolderId: parentFolderId,
      );
      if (_isActive(project, world)) await selectWorld(res.bookKey);
      return res.bookKey;
    } on WritingWriteConflict catch (e) {
      if (_isActive(project, world)) {
        state = state.copyWith(lastNotice: e.message);
      }
      return null;
    }
  }

  Future<void> toggleFreeFolderExpanded(String nodeId) async {
    final snap = state.snapshot;
    if (snap == null) return;
    final folder = WritingStudioService.findFreeNodeById(
      snap.freeNodes,
      nodeId,
    );
    if (folder == null || !folder.isFolder) return;
    final expanded = !folder.expanded;
    final nodes = WritingStudioService.withFolderExpanded(
      snap.freeNodes,
      nodeId,
      expanded,
    );
    state = state.copyWith(snapshot: snap.withFreeNodes(nodes));
    await _saveWorkspaceState(
      _storage.saveFolderExpansion(snap, nodeId, expanded),
    );
  }

  Future<void> renameFreeNode(String nodeId, String newLabel) async {
    final project = state.activeProject;
    if (project == null) return;
    await _storage.renameFreeNode(project, nodeId, newLabel);
    await refreshWorkspace();
  }

  Future<void> setFreeNodeKind(
    String nodeId,
    WritingFreeNodeKind kind, {
    int? wordLimit,
    bool clearWordLimit = false,
  }) async {
    final project = state.activeProject;
    if (project == null) return;
    await _storage.setFreeNodeKind(
      project,
      nodeId,
      kind,
      wordLimit: wordLimit,
      clearWordLimit: clearWordLimit,
    );
    await refreshWorkspace();
  }

  Future<void> moveFreeNode({
    required String nodeId,
    String? targetParentId,
    int? targetIndex,
  }) async {
    final project = state.activeProject;
    if (project == null) return;
    await _storage.moveFreeNode(
      project,
      nodeId: nodeId,
      targetParentId: targetParentId,
      targetIndex: targetIndex,
    );
    await refreshWorkspace();
  }

  Future<void> removeFreeNode(
    String nodeId, {
    bool deleteFileOnDisk = false,
  }) async {
    final project = state.activeProject;
    if (project == null) return;
    await _storage.removeFreeNode(
      project,
      nodeId,
      deleteFileOnDisk: deleteFileOnDisk,
    );
    await refreshWorkspace();
  }

  Future<String?> createNextChapter(String title) async {
    final project = state.activeProject;
    if (project == null) return null;
    final rel = await _storage.createNextChapter(
      project,
      world: state.sidebar?.activeWorld ?? state.activeWorld,
      title: title,
    );
    await refreshWorkspace();
    await openDocument(
      rel,
      switchToDocView: !state.splitViewEnabled,
      enterInlineEdit: true,
    );
    return rel;
  }

  void setStageMode(WritingStageMode mode) {
    state.desk?.reading = mode == WritingStageMode.document;
    state = state.copyWith(stageMode: mode);
    unawaited(saveDesk());
  }

  Future<void> setSplitViewEnabled(bool enabled) async {
    if (state.splitViewEnabled == enabled) return;
    state = state.copyWith(splitViewEnabled: enabled);
    await _persistRegistry(
      projects: state.projects,
      activeProjectId: state.activeProjectId,
      splitViewEnabled: enabled,
    );
  }

  Future<void> setSplitRatio(double ratio) async {
    final clamped = ratio.clamp(0.28, 0.72);
    state = state.copyWith(splitRatio: clamped);
    await _persistRegistry(
      projects: state.projects,
      activeProjectId: state.activeProjectId,
      splitRatio: clamped,
    );
  }

  void selectAuditSession(String? auditSessionId) {
    state = state.copyWith(
      activeAuditSessionId: auditSessionId,
      clearActiveAuditSession: auditSessionId == null,
    );
  }

  void _setChapterActivity(String relativePath, WritingChapterActivity act) {
    if (_disposed) return;
    final norm = relativePath.trim().replaceAll('\\', '/');
    if (norm.isEmpty) return;
    final next = Map<String, WritingChapterActivity>.from(
      state.chapterActivities,
    );
    if (act == WritingChapterActivity.none) {
      next.remove(norm);
    } else {
      next[norm] = act;
    }
    state = state.copyWith(chapterActivities: next);
  }

  /// 打开项目内任意 Markdown/TXT 文档并可选高亮精确行号区间或自动进入原地行编辑。
  Future<void> openDocument(
    String relativePath, {
    int? highlightStart,
    int? highlightEnd,
    String? jumpReason,
    bool switchToDocView = true,
    bool enterInlineEdit = false,
  }) async {
    final project = state.activeProject;
    if (project == null) return;
    final world = state.activeWorld;
    final norm = WritingStudioService.normalizeRelativePath(relativePath);
    try {
      final raw = await _storage.readTextFile(project, norm);
      if (!_isActive(project, world)) return;
      // #6 打开某章时自动消退其「刚完成 ✓」圆标，恢复平静的已归档无图标态
      var nextActs = state.chapterActivities;
      if (nextActs[norm] == WritingChapterActivity.completed) {
        nextActs = Map<String, WritingChapterActivity>.from(nextActs)
          ..remove(norm);
      }
      state = state.copyWith(
        activeDocPath: norm,
        activeDocLines: _splitLinesKeepEmpty(raw),
        activeDocSource: raw,
        chapterActivities: nextActs,
        stageMode: switchToDocView && !state.splitViewEnabled
            ? WritingStageMode.document
            : state.stageMode == WritingStageMode.diff
            ? WritingStageMode.writer
            : state.stageMode,
        highlightStartLine: highlightStart,
        highlightEndLine: highlightEnd ?? highlightStart,
        jumpBannerReason: jumpReason,
        clearJump: highlightStart == null,
        autoEnterDocEditSeq: enterInlineEdit
            ? state.autoEnterDocEditSeq + 1
            : state.autoEnterDocEditSeq,
      );
      state.desk?.document = norm;
      state.desk?.reading = state.stageMode == WritingStageMode.document;
      await saveDesk();
      if (!_isActive(project, world)) return;
      if (project.lastOpenedDocPath != norm) {
        unawaited(
          _updateProjectById(
            project.id,
            (cur) => cur.copyWith(lastOpenedDocPath: norm),
          ).catchError((Object _) {}),
        );
      }
    } catch (e) {
      if (_isActive(project, world)) {
        state = state.copyWith(lastNotice: '打开文件失败：$e');
      }
    }
  }

  /// 从资料员位置清单或索引短引用直跳正文并高亮对应行号。
  Future<void> jumpToLocation(WritingLocationRef ref) => openDocument(
    ref.relativePath,
    highlightStart: ref.startLine,
    highlightEnd: ref.endLine,
    jumpReason: ref.description.isNotEmpty
        ? ref.description
        : '资料员行号定位：${ref.displayRef}',
  );

  void clearJumpHighlight() {
    state = state.copyWith(clearJump: true);
  }

  /// 对照前保留此刻的手稿，只有副本可用时才允许放弃编辑器内容。
  Future<({String disk, String copy})?> reviewInlineDraft(
    WritingDocumentTarget target,
    String draft,
  ) async {
    final path = target.relativePath;
    try {
      final disk = await _storage.readTextFile(target.project, path);
      final copy = await _storage.saveRecoveryCopy(path, draft);
      return (disk: disk, copy: copy);
    } on FileSystemException {
      if (!_disposed) {
        state = state.copyWith(
          lastNotice: '${currentL10n.writing_saveFailed} $path',
        );
      }
      return null;
    }
  }

  /// 原地行编辑保存（UTF-8 无 BOM + LF）。
  Future<bool> saveInlineDocumentLines(
    WritingDocumentTarget target,
    List<String> lines,
  ) async {
    final (:project, :world, relativePath: path, :expectedContent) = target;
    final storage = _storage;
    final content = '${lines.join('\n')}\n';
    String? failure;
    try {
      await storage.writeTextFile(
        project,
        path,
        content,
        expectedContent: expectedContent,
      );
    } on WritingWriteConflict catch (e) {
      failure = e.message;
    } on FileSystemException {
      failure = currentL10n.writing_saveFailed;
    }
    if (failure != null) {
      var notice = '$failure $path';
      String? copy;
      try {
        copy = await storage.saveRecoveryCopy(path, content);
        notice += '\n${currentL10n.writing_recoverySaved} $copy';
      } on FileSystemException {
        notice += '\n${currentL10n.writing_saveFailed}';
      }
      if (!_disposed) {
        state = state.copyWith(lastNotice: notice, lastRecoveryPath: copy);
      }
      return false;
    }
    if (_disposed) return true;
    if (_isActive(project, world)) {
      final sameDoc = state.activeDocPath == path;
      state = state.copyWith(
        activeDocLines: sameDoc ? List.unmodifiable(lines) : null,
        activeDocSource: sameDoc ? content : null,
        clearUndo: state.lastUndoFile?.relativePath == path,
      );
      await refreshWorkspace();
    }
    return true;
  }

  /// 阅读态划选浮条「资料员核查」：将选中段落与行号直接交由右侧常驻资料员查证。
  Future<void> askArchivistAboutSelection(WritingQuoteRef ref) async {
    final project = state.activeProject;
    final world = state.activeWorld;
    if (project == null || !project.archivistEnabled) {
      state = state.copyWith(lastNotice: '请先在编排器中开启常驻资料员');
      return;
    }
    state = state.copyWith(archivistBusy: true);
    try {
      await _archivist.delegateMessage(
        projectId: project.id,
        world: world,
        message:
            '作者在阅读稿纸时划选了以下片段，请核查其与前文事实、人物设定及索引是否一致，并给出精确出处行号：\n出处：`${ref.displayRef}`\n> ${ref.snippet.replaceAll('\n', '\n> ')}',
        cancellation: NaiAgentCancellation(),
      );
      if (_isActive(project, world)) {
        state = state.copyWith(
          archivistBusy: false,
          lastNotice: '资料员已完成 ${ref.displayRef} 核查，结果已写入右侧资料员会话',
        );
      }
    } catch (e) {
      if (_isActive(project, world)) {
        state = state.copyWith(archivistBusy: false, lastNotice: '资料员核查失败：$e');
      }
    }
  }

  Future<void> _decided(WritingPendingDiff diff, bool accepted) =>
      _setProposals(
        state.proposals.where((p) => p.id != diff.id).toList(),
        reviewed: {...state.reviewed, diff: accepted},
      );

  Future<void> revisitProposal(WritingPendingDiff diff) async {
    if (state.reviewed[diff] != false) return;
    await _setProposals([
      ...state.proposals,
      diff,
    ], reviewed: {...state.reviewed}..remove(diff));
  }

  Future<void> _setProposals(
    List<WritingPendingDiff> items, {
    Map<WritingPendingDiff, bool>? reviewed,
  }) async {
    state = state.copyWith(proposals: items, reviewed: reviewed);
    await _saveWorkspaceState(
      _storage.saveProposals(state.activeProject!.id, state.activeWorld, items),
    );
  }

  Future<void> approvePendingDiff(String id) async {
    final project = state.activeProject;
    final diff = state.proposals.where((d) => d.id == id).firstOrNull;
    if (project == null || diff == null) return;
    final world = state.activeWorld;
    if (project.agentReadOnly) {
      state = state.copyWith(lastNotice: currentL10n.writing_readOnly);
      return;
    }
    try {
      await _storage.writeTextFile(
        project,
        diff.relativePath,
        diff.newContent,
        expectedContent: diff.oldContent,
        reason: WritingVersionReason.accept,
      );
    } on WritingWriteConflict catch (e) {
      if (!_isActive(project, world)) return;
      state = state.copyWith(
        staleProposal: diff.id,
        lastNotice: '${e.message} ${currentL10n.writing_revisionExpired}',
      );
      await refreshWorkspace();
      return;
    } on FileSystemException catch (e) {
      if (_isActive(project, world)) {
        state = state.copyWith(lastNotice: e.message);
      }
      return;
    }
    if (!_isActive(project, world)) return;
    final isViewing =
        state.activeDocPath == diff.relativePath &&
        (state.stageMode == WritingStageMode.document ||
            state.splitViewEnabled);
    _setChapterActivity(
      diff.relativePath,
      isViewing
          ? WritingChapterActivity.none
          : WritingChapterActivity.completed,
    );
    await _decided(diff, true);
    if (!_isActive(project, world)) return;
    state = state.copyWith(
      lastUndoFile: (
        relativePath: diff.relativePath,
        content: diff.oldContent,
        writtenContent: diff.newContent,
      ),
      lastNotice: '已写入 ${diff.relativePath}（UTF-8 LF）',
    );
    await refreshWorkspace();
  }

  Future<void> rejectPendingDiff(String id) async {
    final diff = state.proposals.where((p) => p.id == id).firstOrNull;
    if (diff != null) await _decided(diff, false);
  }

  Future<bool> restoreVersion(String path, String expected, String body) async {
    final project = state.activeProject!;
    final world = state.activeWorld;
    try {
      await _storage.writeTextFile(
        project,
        path,
        body,
        expectedContent: expected,
        reason: WritingVersionReason.restore,
      );
    } on WritingWriteConflict catch (e) {
      if (_isActive(project, world)) {
        state = state.copyWith(lastNotice: e.message);
      }
      return false;
    } on FileSystemException catch (e) {
      if (_isActive(project, world)) {
        state = state.copyWith(lastNotice: e.message);
      }
      return false;
    }
    if (_isActive(project, world)) {
      state = state.copyWith(
        lastUndoFile: (
          relativePath: path,
          content: expected,
          writtenContent: body,
        ),
        lastNotice: currentL10n.wsRestored,
      );
      await refreshWorkspace();
    }
    return true;
  }

  Future<bool> undoLastFileWrite() async {
    final project = state.activeProject;
    final undo = state.lastUndoFile;
    if (project == null || undo == null) return false;
    final world = state.activeWorld;
    try {
      await _storage.writeTextFile(
        project,
        undo.relativePath,
        undo.content,
        expectedContent: undo.writtenContent,
        reason: WritingVersionReason.undo,
      );
    } on WritingWriteConflict catch (e) {
      if (!_isActive(project, world)) return false;
      state = state.copyWith(clearUndo: true, lastNotice: e.message);
      await refreshWorkspace();
      return false;
    }
    if (!_isActive(project, world)) return true;
    state = state.copyWith(
      clearUndo: true,
      lastNotice: '已撤回 ${undo.relativePath} 的上一次写入',
    );
    await refreshWorkspace();
    return true;
  }

  // ───────── 方案 C 编排器与落盘权限配置 ─────────

  Future<void> setWriterModel(
    String providerId,
    String modelId, {
    String? effort,
  }) async {
    await _updateActiveProject(
      (cur) => cur.copyWith(
        writerProviderId: providerId,
        writerModelId: modelId,
        writerReasoningEffort: effort ?? cur.writerReasoningEffort,
        updatedAt: DateTime.now(),
      ),
    );
    if (!_disposed && state.activeProject != null) {
      state = state.copyWith(
        writerContextWindow:
            _resolveWriterContextWindow(state.activeProject!) ?? 0,
      );
    }
  }

  Future<void> setWriterEffort(String effort) async {
    await _updateActiveProject(
      (cur) => cur.copyWith(
        writerReasoningEffort: effort,
        updatedAt: DateTime.now(),
      ),
    );
  }

  Future<void> setArchivistEnabled(bool enabled) async {
    await _updateActiveProject(
      (cur) =>
          cur.copyWith(archivistEnabled: enabled, updatedAt: DateTime.now()),
    );
    if (!enabled) {
      state = state.copyWith(clearActiveAuditSession: true);
    }
  }

  Future<void> setArchivistModel(
    String providerId,
    String modelId, {
    String? effort,
  }) async {
    await _updateActiveProject(
      (cur) => cur.copyWith(
        archivistProviderId: providerId,
        archivistModelId: modelId,
        archivistReasoningEffort: effort ?? cur.archivistReasoningEffort,
        updatedAt: DateTime.now(),
      ),
    );
  }

  Future<void> setArchivistEffort(String effort) async {
    await _updateActiveProject(
      (cur) => cur.copyWith(
        archivistReasoningEffort: effort,
        updatedAt: DateTime.now(),
      ),
    );
  }

  Future<void> setWritePermission(WritingWritePermission perm) async {
    await _updateActiveProject(
      (cur) => cur.copyWith(writePermission: perm, updatedAt: DateTime.now()),
    );
  }

  Future<void> setStyleInstructions({
    required String prefix,
    required String globalInstruction,
  }) async {
    state = state.copyWith(
      writerPromptPrefix: prefix.trim(),
      globalStyleInstruction: globalInstruction.trim(),
    );
    await _persistRegistry(
      projects: state.projects,
      activeProjectId: state.activeProjectId,
    );
    if (!_disposed) {
      state = state.copyWith(lastNotice: currentL10n.wsStyleSaved);
    }
  }

  /// 按卷/部开启干净的新主笔会话（旧 `.jsonl` 保留在会话目录不删除）。
  Future<void> startNewWriterSession() async {
    if (state.writerRunning) await stopWriter();
    final project = state.activeProject;
    if (project == null) return;
    final key = project.worldBucketKey(state.activeWorld);
    state.desk?.reading = false;
    if (project.writerSessionFor(state.activeWorld) != null) {
      state.desk?.drafts.remove('');
    }
    await saveDesk();
    final nextMap = Map<String, String>.from(project.writerSessionFiles)
      ..remove(key);
    await _updateActiveProject(
      (cur) =>
          cur.copyWith(writerSessionFiles: nextMap, updatedAt: DateTime.now()),
    );
    state = state.copyWith(
      stageMode: WritingStageMode.writer,
      writerTurns: const [],
      writerContextTokens: 0,
      clearNotice: true,
    );
  }

  /// 重置常驻资料员会话上下文（不删除磁盘上的 `资料/` 索引文件）。
  Future<void> resetArchivistSession() async {
    final project = state.activeProject;
    if (project == null) return;
    final key = project.worldBucketKey(state.activeWorld);
    final nextMap = Map<String, String>.from(project.archivistSessionFiles)
      ..remove(key);
    await _updateActiveProject(
      (cur) => cur.copyWith(
        archivistSessionFiles: nextMap,
        updatedAt: DateTime.now(),
      ),
    );
    state = state.copyWith(
      clearActiveAuditSession: true,
      lastNotice: '已重置资料员会话（本地 资料/ 索引文件完整保留）',
    );
  }

  Future<WritingCheckReport?> runCheck({bool fix = false}) async {
    final project = state.activeProject;
    if (project == null) return null;
    final report = await _storage.checkWorkspace(
      project,
      world: state.activeWorld,
      fix: fix,
    );
    if (fix) await refreshWorkspace();
    return report;
  }

  Future<WritingExportResult?> runExport() async {
    final project = state.activeProject;
    if (project == null) return null;
    final res = await _storage.exportBook(
      project,
      world: state.sidebar?.activeWorld ?? state.activeWorld,
    );
    state = state.copyWith(
      lastNotice:
          '导出完成：${p.basename(res.epubPath)} 与 ${p.basename(res.txtPath)}',
    );
    return res;
  }

  /// 一键发起三路默认并发只读体检（称呼与外貌 / 物品与线索账目 / 时间线与视角边界）。
  Future<List<WritingAuditSessionMeta>> runQuickParallelAudit() async {
    final project = state.activeProject;
    if (project == null) return const [];
    state = state.copyWith(archivistBusy: true);
    try {
      final results = await _archivist.runParallelReadOnlyAudit(
        projectId: project.id,
        world: state.activeWorld,
        tasks: const [
          (
            title: '称呼与外貌核查',
            scopeLabel: '全书人设与称呼',
            instruction:
                '对照人设文件和资料索引，核查全书各角色外貌、互称、口头禅以及主角是否越界自述外貌，只列疑似矛盾及精确行号。',
          ),
          (
            title: '物品与伏笔账目',
            scopeLabel: '物品去向与数量',
            instruction: '核查关键物品、装备、消耗品数量和去向是否前后自洽，列出未交代来源或计数疑似冲突的两处精确行号。',
          ),
          (
            title: '时间线与视角边界',
            scopeLabel: '时间连续与限知视角',
            instruction: '核查章节衔接时间线与人物限知视角（某角色是否知道了不该知道的信息），只列疑似疑点及精确行号。',
          ),
        ],
        cancellation: NaiAgentCancellation(),
      );
      if (!_disposed) {
        state = state.copyWith(
          archivistBusy: false,
          activeAuditSessionId: results.isNotEmpty ? results.first.id : null,
          lastNotice: '3 路只读并发体检完成，可在右侧资料员顶部切换查看各分片',
        );
      }
      return results;
    } catch (e) {
      if (!_disposed) {
        state = state.copyWith(archivistBusy: false, lastNotice: '并发体检失败：$e');
      }
      return const [];
    }
  }

  // ───────── 主笔（novel_writer）Pi 流式对话执行 ─────────

  Future<void> openWriterSession(WritingHistory history) async {
    final project = state.activeProject!;
    final world = state.activeWorld;
    if (state.writerRunning) return;
    final path = history.file;
    if (!p.equals(
          p.dirname(path),
          _storage.projectSessionDir(project.id).path,
        ) ||
        !await File(path).exists()) {
      return;
    }
    if (!_isActive(project, world)) return;
    state.desk?.reading = false;
    await _saveWriterSessionFile(project.id, world, path);
    if (!_isActive(project, world)) return;
    state = state.copyWith(
      stageMode: WritingStageMode.writer,
      writerTurns: history.turns,
      clearNotice: true,
    );
    await _refreshWorkspace(loadWriterHistory: true);
  }

  Future<void> forkWriter(int keepTurns, {String? resend}) async {
    if (state.writerRunning) return;
    final project = state.activeProject!;
    final world = state.activeWorld;
    final original = project.writerSessionFor(world);
    final files = resend != null && keepTurns < state.writerTurns.length
        ? state.writerTurns[keepTurns].attachments
        : const <WritingAttachment>[];
    if (keepTurns == 0) {
      await startNewWriterSession();
    } else {
      await _runWriter(_WriterCommand.fork, keepTurns: keepTurns);
    }
    if (resend != null &&
        _isActive(project, world) &&
        (keepTurns == 0 ||
            state.activeProject!.writerSessionFor(world) != original)) {
      await sendWriterMessage(resend, attachments: files);
    }
  }

  Future<void> sendWriterMessage(
    String rawText, {
    List<WritingAttachment> attachments = const [],
  }) => _runWriter(
    _WriterCommand.send,
    text: rawText.trim(),
    attachments: attachments,
  );
  Future<void> resumeWriter() => _runWriter(_WriterCommand.resume);
  Future<void> compactWriter() => _runWriter(_WriterCommand.compact);

  Future<void> _runWriter(
    _WriterCommand command, {
    String text = '',
    List<WritingAttachment> attachments = const [],
    int keepTurns = 0,
  }) async {
    final sending = command == _WriterCommand.send;
    final resuming = command == _WriterCommand.resume;
    if (state.writerRunning ||
        (sending ? text.isEmpty : state.writerTurns.isEmpty)) {
      return;
    }
    final project = state.activeProject;
    if (project == null) return;

    final (providerId, modelId, effort) = resolveWriterModel(project);
    if (providerId.isEmpty || modelId.isEmpty) {
      state = state.copyWith(lastNotice: '请先在顶部编排器中选择可用的主笔第三方模型');
      return;
    }

    final world = state.activeWorld;
    final oldTurns = state.writerTurns;
    final turnId = resuming
        ? oldTurns.last.id
        : 'wt_${_uuid.v4().substring(0, 10)}';
    state.desk?.reading = false;
    state = state.copyWith(
      stageMode: WritingStageMode.writer,
      writerRunning: true,
      clearWriterRetryProgress: true,
      writerTurns: sending
          ? [
              ...oldTurns,
              WritingChatTurn(
                id: turnId,
                userText: text,
                attachments: attachments,
                createdAt: DateTime.now(),
                streaming: true,
              ),
            ]
          : resuming
          ? [
              ...oldTurns.take(oldTurns.length - 1),
              oldTurns.last.copyWith(streaming: true, clearError: true),
            ]
          : oldTurns,
      clearNotice: command != _WriterCommand.compact,
      lastNotice: command == _WriterCommand.compact
          ? currentL10n.ag_compacting
          : null,
    );

    final cancel = NaiAgentCancellation();
    _activeWriterCancel = cancel;
    bool active() => !cancel.isCancelled && _isActive(project, world);

    try {
      final runtimePaths = _ref.read(naiAgentRuntimePathsProvider);
      await runtimePaths.check();
      final sessionStarter = _ref.read(naiAgentSessionStarterProvider);
      final textStore = _ref.read(textAgentWorkspaceStoreProvider);
      final textSettings = await textStore.readSettings();
      final sessionsDir = _storage.projectSessionDir(project.id);
      await sessionsDir.create(recursive: true);

      cancel.check();
      final snap = await _storage.inspectWorkspace(project, world: world);
      File? resumeFile;
      final prevSession = project.writerSessionFor(world)?.trim() ?? '';
      if (prevSession.isNotEmpty) {
        final f = File(prevSession);
        if (await f.exists()) resumeFile = f;
      }

      if (!sending && resumeFile == null) {
        throw StateError(currentL10n.wsNoCheckpoint);
      }
      final systemPrompt = buildWriterSystemPrompt(project, snap);
      final stepList = <WritingToolStep>[
        if (resuming) ...oldTurns.last.toolSteps,
      ];
      final stepIdxById = <String, int>{};
      final scripts = <String, WritingToolStep>{};
      final archCalls = <WritingArchivistCallRecord>[
        if (resuming) ...oldTurns.last.archivistCalls,
      ];
      final thinkBuf = StringBuffer(resuming ? oldTurns.last.thinking : '');
      final textBuf = StringBuffer();

      void pushTurnUpdate({
        bool? streaming,
        String? error,
        String? workspaceTree,
      }) {
        if (!active()) return;
        final turns = List<WritingChatTurn>.from(state.writerTurns);
        final i = turns.indexWhere((t) => t.id == turnId);
        if (i < 0) return;
        turns[i] = turns[i].copyWith(
          workspaceTree: workspaceTree,
          thinking: thinkBuf.toString(),
          assistantText: textBuf.toString(),
          answeredAt: streaming == false ? DateTime.now() : null,
          toolSteps: List.unmodifiable(stepList),
          archivistCalls: List.unmodifiable(archCalls),
          streaming: streaming,
          error: error,
        );
        state = state.copyWith(writerTurns: turns);
      }

      final client = await sessionStarter(
        providerId: providerId,
        modelId: modelId,
        workspaceId: 'writing_writer_${project.id}',
        chatId: 'writer_${project.id}_${project.worldBucketKey(world)}',
        workspace: Directory(project.rootPath),
        data: textStore.root,
        sessionDirectory: sessionsDir,
        sessionFile: resumeFile,
        sessionName: writerSessionName(world),
        reasoningEffort: effort == 'off' ? 'none' : effort,
        permissionMode: project.agentReadOnly ? 'readonly' : 'auto',
        cacheWarming: textSettings.cacheWarming,
        nextSuggestion: false,
        autoCompactionEnabled: state.desk?.autoCompact ?? true,
        agentProfile: 'novel_writer',
        executeDomainTool: (toolName, params, _) async {
          cancel.check();
          if (!_isActive(project, world)) {
            throw const NaiAgentToolError(
              'cancelled',
              'Writing project changed',
            );
          }
          final latestProject = state.activeProject!;
          return writingToolResult(
            executeWriterTool(
              project: latestProject,
              world: world,
              toolName: toolName,
              params: params,
              cancellation: cancel,
              onArchivistReply: (reply, locs) {
                archCalls.add(
                  WritingArchivistCallRecord(reply: reply, locations: locs),
                );
                pushTurnUpdate();
              },
            ),
          );
        },
        domainToolNames: const [],
        extraToolNames: const [],
        executeExtraTool: (_, params, token) => _ref
            .read(writerQuestionsProvider)
            .askExtensionUi(project.id, 'writer', params, token),
        nodeExecutable: runtimePaths.node,
        hostScript: runtimePaths.host,
        systemPrompt: systemPrompt,
        extensionPaths: const [],
        packages: const {},
        prompts: const {},
        skills: const {},
        mcp: const {'mcpServers': {}, 'builtinEnabled': false},
      );
      if (!active()) {
        await client.close();
        return;
      }
      _activeWriterClient = client;

      final initSession = (client.initialState['sessionFile'] as String?)
          ?.trim();
      if (initSession != null &&
          initSession.isNotEmpty &&
          initSession != prevSession) {
        if (prevSession.isEmpty) {
          final draft = state.desk?.drafts.remove('');
          if (draft != null) state.desk?.drafts[initSession] = draft;
        }
        await _saveWriterSessionFile(project.id, world, initSession);
      }
      if (active()) _applyWriterContextFromMap(client.initialState);

      final meter = _storage.history.meter(
        Creator.writer,
        bookId(project.id, world),
      );
      final eventSub = client.events.listen((envelope) {
        meter(envelope);
        if (!active()) return;
        if (envelope['type'] == 'usage') {
          _applyWriterContextFromMap(envelope);
          return;
        }
        if (envelope['type'] != 'event') return;
        final ev = envelope['event'];
        if (ev is! Map) return;
        switch (ev['type']) {
          case 'auto_retry_start':
            final progress = (
              attempt: ev['attempt'] as int? ?? 0,
              limit: ev['maxAttempts'] as int? ?? 0,
              waitId: ev['retryId'] as int?,
            );
            state = state.copyWith(writerRetryProgress: progress);
            AppLogger.w(
              'Agent retry attempt=${progress.attempt} limit=${progress.limit} '
                  'delayMs=${ev['delayMs'] as int?}',
              'NETWORK',
            );
          case 'retry_wait_end':
            final p = state.writerRetryProgress;
            if (p != null && p.waitId == ev['retryId']) {
              state = state.copyWith(
                writerRetryProgress: (
                  attempt: p.attempt,
                  limit: p.limit,
                  waitId: null,
                ),
              );
            }
          case 'auto_retry_end':
            state = state.copyWith(clearWriterRetryProgress: true);
            AppLogger.w(
              'Agent retry finished attempt=${ev['attempt'] as int?} '
                  'success=${ev['success'] == true}',
              'NETWORK',
            );
          case 'agent_settled':
            if (state.writerRetryProgress != null) {
              state = state.copyWith(clearWriterRetryProgress: true);
            }
          case 'message_update':
            final deltaObj = ev['assistantMessageEvent'];
            if (deltaObj is! Map) return;
            final dt = deltaObj['type'];
            final delta = (deltaObj['delta'] as String?) ?? '';
            if (dt == 'thinking_delta' && delta.isNotEmpty) {
              if (state.writerRetryProgress != null) {
                state = state.copyWith(clearWriterRetryProgress: true);
              }
              thinkBuf.write(delta);
              pushTurnUpdate();
            } else if (dt == 'text_delta' && delta.isNotEmpty) {
              if (state.writerRetryProgress != null) {
                state = state.copyWith(clearWriterRetryProgress: true);
              }
              textBuf.write(delta);
              pushTurnUpdate();
            } else if (dt == 'toolcall_delta' &&
                state.writerRetryProgress != null) {
              state = state.copyWith(clearWriterRetryProgress: true);
            }
          case 'tool_execution_start':
            if (state.writerRetryProgress != null) {
              state = state.copyWith(clearWriterRetryProgress: true);
            }
            final name = ev['toolName'] as String;
            final id = ev['toolCallId'] as String;
            final step = WritingToolStep.start(
              name,
              ev['args'] ?? const {},
              thoughtEnd: thinkBuf.length,
            );
            if (name == 'codemode') {
              scripts[id] = step;
              return;
            }
            stepIdxById[id] = stepList.length;
            stepList.add(step);
            if (name == 'novel_archivist') {
              state = state.copyWith(archivistBusy: true);
            }
            pushTurnUpdate();
          case 'tool_execution_end':
            final id = ev['toolCallId'];
            final result = ev['result'] as Map?;
            final error = ev['isError'] == true
                ? WritingToolStep.errorText(result?['content'])
                : null;
            final output = error == null
                ? WritingToolStep.errorText(result?['content'])
                : '';
            if (ev['toolName'] == 'codemode') {
              final script = scripts.remove(id);
              if (script == null ||
                  !WritingToolStep.showScript(
                    result?['details'],
                    error != null,
                  )) {
                return;
              }
              stepList.add(script.finish(error: error, output: output));
            } else {
              final idx = stepIdxById.remove(id);
              if (idx == null) return;
              final step = stepList[idx];
              stepList[idx] = step.finish(error: error, output: output);
              if (step.toolName == 'novel_archivist') {
                state = state.copyWith(
                  archivistBusy: stepIdxById.values.any(
                    (i) => stepList[i].toolName == 'novel_archivist',
                  ),
                );
              }
            }
            pushTurnUpdate();
        }
      });

      try {
        if (!active()) return;
        // 首轮或目录变动时发送，卡片展示同一份快照。
        final treeText = snap.workspaceTreeMapText;
        final prevFp = _injectedTreeFingerprintBySession[resumeFile?.path];
        final buf = StringBuffer();
        if (command == _WriterCommand.fork ||
            command == _WriterCommand.compact) {
          final response = command == _WriterCommand.fork
              ? await client.forkWriter(keepTurns)
              : await client.compact();
          if (!active()) return;
          if (command == _WriterCommand.fork) {
            final file = response['sessionFile'] as String;
            await _saveWriterSessionFile(project.id, world, file);
            final history = await _storage.loadWriterTurns(file);
            if (!active()) return;
            state = state.copyWith(
              writerTurns: history.turns,
              writerContextTokens: history.estimatedTokens,
              writerRunning: false,
              lastNotice: currentL10n.wsForked,
            );
          } else {
            final (tokens, window) = _recordWriterContext(response);
            final count =
                tokens ??
                (await _storage.loadWriterTurns(prevSession)).estimatedTokens;
            if (!active()) return;
            state = state.copyWith(
              writerRunning: false,
              lastNotice: currentL10n.ag_compacted,
              writerContextTokens: count,
              writerContextWindow: window,
            );
          }
          return;
        }
        if (sending && prevFp != treeText) {
          if (prevFp != null) {
            buf.writeln('[工作区文件树已更新]');
          }
          buf.writeln(treeText);
          buf.writeln();
          pushTurnUpdate(workspaceTree: treeText);
        }
        final prompt = writingPromptWithFiles(text, attachments);
        buf.write(prompt.text);
        final response = resuming
            ? await client.resume()
            : await client.prompt(buf.toString(), images: prompt.images);
        if (resuming && response['resumed'] != true) {
          throw StateError(currentL10n.wsNoCheckpoint);
        }
        final finalSession =
            (response['sessionFile'] as String?)?.trim() ?? initSession;
        if (sending && finalSession != null && finalSession.isNotEmpty) {
          _injectedTreeFingerprintBySession[finalSession] = treeText;
        }
        if (finalSession != null &&
            finalSession.isNotEmpty &&
            finalSession != prevSession) {
          await _saveWriterSessionFile(project.id, world, finalSession);
        }
        if (textBuf.isEmpty) {
          final fallback = WritingArchivistService.extractLastAssistantText(
            response,
          );
          if (fallback.isNotEmpty) textBuf.write(fallback);
        }
        final assistantErr = response['lastAssistantError'];
        String? errMsg;
        if (assistantErr is Map && assistantErr['errorMessage'] is String) {
          errMsg = (assistantErr['errorMessage'] as String).trim();
        }
        if (!active()) return;
        final ctx = _recordWriterContext(response);
        final count =
            ctx.$1 ??
            (response['context'] is Map && finalSession != null
                ? (await _storage.loadWriterTurns(finalSession)).estimatedTokens
                : null);
        pushTurnUpdate(
          streaming: false,
          error: (errMsg != null && errMsg.isNotEmpty) ? errMsg : null,
        );
        if (active()) {
          state = state.copyWith(
            writerRunning: false,
            archivistBusy: false,
            writerContextTokens: count ?? state.writerContextTokens,
            writerContextWindow: ctx.$2 ?? state.writerContextWindow,
          );
        }
        if (active()) await refreshWorkspace(loadWriterHistory: resuming);
      } finally {
        await eventSub.cancel();
        if (!client.isClosed) {
          await client.close();
        }
        if (identical(_activeWriterClient, client)) {
          _activeWriterClient = null;
        }
      }
    } catch (e) {
      if (active()) {
        final turns = List<WritingChatTurn>.from(state.writerTurns);
        final i = turns.indexWhere((t) => t.id == turnId);
        if (i >= 0) {
          turns[i] = turns[i].copyWith(streaming: false, error: e.toString());
        }
        state = state.copyWith(
          writerRunning: false,
          archivistBusy: false,
          writerTurns: turns,
          lastNotice: i < 0 ? e.toString() : null,
        );
      }
    } finally {
      if (identical(_activeWriterCancel, cancel)) {
        _activeWriterCancel = null;
      }
    }
  }

  Future<void> retryWriterNow(int waitId) async {
    final progress = state.writerRetryProgress;
    final client = _activeWriterClient;
    if (!state.writerRunning ||
        progress?.waitId != waitId ||
        client == null ||
        client.isClosed) {
      return;
    }
    state = state.copyWith(
      writerRetryProgress: (
        attempt: progress!.attempt,
        limit: progress.limit,
        waitId: null,
      ),
    );
    try {
      await client.retryNow(waitId);
    } catch (_) {}
  }

  Future<void> stopWriter() async {
    _activeWriterCancel?.cancel();
    final c = _activeWriterClient;
    if (c != null && !c.isClosed) {
      await c.abort().catchError((Object _) {});
    }
    if (!_disposed) {
      state = state.copyWith(
        writerRunning: false,
        archivistBusy: false,
        writerTurns: [
          for (final turn in state.writerTurns)
            turn.streaming
                ? turn.copyWith(streaming: false, error: currentL10n.wsPaused)
                : turn,
        ],
      );
    }
  }

  /// 执行主笔的直连工具（物理落实三档落盘权限与单主笔/双代理协同）。
  Future<Map<String, dynamic>> executeWriterTool({
    bool external = false,
    required WritingProjectEntry project,
    required String world,
    required String toolName,
    required Map<String, dynamic> params,
    required NaiAgentCancellation cancellation,
    required void Function(String reply, List<WritingLocationRef> locations)
    onArchivistReply,
  }) async {
    final writesWorkspace =
        toolName == 'novel_write_file' ||
        toolName == 'novel_edit_lines' ||
        (toolName == 'novel_workspace_organize' &&
            params['action'] != 'switch_book');
    if (project.agentReadOnly &&
        (writesWorkspace || toolName == 'novel_export')) {
      return {
        'ok': false,
        'blocked_reason': 'discuss_readonly',
        'message': currentL10n.writing_readOnly,
      };
    }
    if (writesWorkspace && params['path'] != null) {
      final snap = state.snapshot;
      final path = WritingStudioService.normalizeRelativePath(
        params['path'] as String,
      );
      if (snap != null && snap.isOtherNote(path)) {
        return {
          'ok': false,
          'blocked_reason': 'other_book_note',
          'message': '请使用当前作品的草稿纸 ${snap.noteTarget}。',
        };
      }
    }
    final targetWorld = (params['world'] as String?)?.trim().isNotEmpty == true
        ? (params['world'] as String).trim()
        : world;

    if (targetWorld.isNotEmpty &&
        params.containsKey('world') &&
        !((await _storage.listWorlds(project)).contains(targetWorld))) {
      throw const NaiAgentToolError(
        'invalid_args',
        'Unknown world. Use the exact name from novel_status.',
      );
    }
    if (targetWorld.isEmpty &&
        const {'novel_toc', 'novel_check', 'novel_export'}.contains(toolName)) {
      throw const NaiAgentToolError(
        'invalid_args',
        'No active book. Pass world using the exact book name from novel_status.',
      );
    }
    if (toolName == 'novel_workspace_organize' &&
        params['action'] == 'choose_target') {
      final snap = state.snapshot!;
      if (world.isNotEmpty) {
        return {'status': 'answered', 'value': snap.noteTarget};
      }
      final answer = await _ref.read(writerQuestionsProvider).askExtensionUi(
        project.id,
        writerNoteChat,
        {
          'method': 'select',
          'title': currentL10n.wsChooseSave,
          'options': [
            writingSharedNote,
            for (final name in snap.worlds) snap.noteFor(name),
          ],
        },
        cancellation,
      );
      return answer['details'] as Map<String, dynamic>;
    }
    switch (toolName) {
      case 'novel_status':
        return {
          'ok': true,
          'text': await _storage.buildStatusText(project, world: targetWorld),
        };
      case 'novel_toc':
        return {
          'ok': true,
          'text': await _storage.buildTocText(project, world: targetWorld),
        };
      case 'novel_read_lines':
        final path = (params['path'] as String?)?.trim() ?? '';
        final start = (params['start_line'] as num?)?.toInt() ?? 1;
        final end = (params['end_line'] as num?)?.toInt();
        final res = await _storage.readLinesFormatted(
          project,
          path,
          startLine: start,
          endLine: end,
        );
        return {
          'ok': true,
          'path': path,
          if (external) 'version': ExternalWriting.version(res.source),
          'total_lines': res.totalLines,
          'start_line': res.startLine,
          'end_line': res.endLine,
          'text': res.formatted,
        };
      case 'novel_search':
        final res = await _storage.searchFiles(
          project,
          (params['query'] as String?) ?? '',
          world: targetWorld,
          scope: (params['scope'] as String?) ?? 'all',
          contextLines: (params['context_lines'] as num?)?.toInt() ?? 0,
          maxHits: (params['max_hits'] as num?)?.toInt() ?? 50,
          fixedString: params['fixed_string'] == true,
        );
        return {
          'ok': true,
          'hit_count': res.hitCount,
          'locations': [for (final hit in res.locations) hit.toReadArgs()],
          'truncated': res.truncated,
          'text': res.formatted,
        };
      case 'novel_check':
        final allowFix = params['fix'] == true && !project.agentReadOnly;
        final rep = await _storage.checkWorkspace(
          project,
          world: targetWorld,
          fix: allowFix,
        );
        if (allowFix && rep.fixedCount > 0 && _isActive(project, world)) {
          await refreshWorkspace();
        }
        return {
          'ok': rep.ok,
          'chapters': rep.chapterCount,
          'total_words': rep.totalWords,
          'note_chars': rep.noteChars,
          'note_limit': rep.noteLimit,
          'note_over_limit': rep.noteOverLimit,
          'fixed_count': rep.fixedCount,
          'issues': [
            for (final i in rep.issues)
              {'path': i.relativePath, 'message': i.message},
          ],
        };
      case 'novel_write_file':
        return _handleWriterWrite(
          project: project,
          world: world,
          path: (params['path'] as String?)?.trim() ?? '',
          newContent: (params['content'] as String?) ?? '',
          expectedContent: params['expected_content'] as String?,
          createOnly: external,
          reason: (params['reason'] as String?)?.trim() ?? '主笔写入章节或文档',
        );
      case 'novel_edit_lines':
        final path = (params['path'] as String?)?.trim() ?? '';
        final start = params['start_line'];
        final end = params['end_line'];
        if (start is! int || end is! int) {
          throw const NaiAgentToolError(
            'invalid_args',
            'start_line and end_line must both be integers.',
          );
        }
        final replacement = (params['replacement'] as String?) ?? '';
        final preview = await _storage.previewEditLines(
          project,
          path,
          startLine: start,
          endLine: end,
          replacement: replacement,
        );
        if (external &&
            params['version'] != ExternalWriting.version(preview.oldContent)) {
          throw const NaiAgentToolError(
            'conflict',
            'Read the file again before editing',
          );
        }
        return _handleWriterWrite(
          project: project,
          world: world,
          path: path,
          newContent: preview.newContent,
          expectedContent: preview.oldContent,
          reason:
              (params['reason'] as String?)?.trim() ?? '修改 $path L$start-L$end',
        );
      case 'novel_workspace_organize':
        final result = await _handleWorkspaceOrganize(
          project: project,
          params: params,
        );
        if (writesWorkspace &&
            result['ok'] == true &&
            _isActive(project, world)) {
          await refreshWorkspace();
        }
        return result;
      case 'novel_export':
        final res = await _storage.exportBook(
          project,
          world: targetWorld,
          coverRelativePath: params['cover_path'] as String?,
          subtitle: params['subtitle'] as String?,
          description: params['description'] as String?,
        );
        return {
          'ok': true,
          'world': res.world,
          'chapters': res.chapterCount,
          'total_words': res.totalWords,
          'txt_path': res.txtPath,
          'epub_path': res.epubPath,
        };
      case 'novel_archivist':
        final msg = (params['message'] as String?)?.trim() ?? '';
        if (msg.isEmpty) {
          throw const NaiAgentToolError('invalid_args', 'message is required');
        }
        final res = await _archivist.delegateMessage(
          projectId: project.id,
          world: targetWorld,
          message: msg,
          cancellation: cancellation,
        );
        onArchivistReply(res.reply, res.locations);
        return {
          'ok': true,
          'reply': res.reply,
          'locations': [for (final l in res.locations) l.toReadArgs()],
        };
      case 'novel_audit_parallel':
        final rawTasks = (params['tasks'] as List?) ?? const [];
        final parsed =
            <({String title, String scopeLabel, String instruction})>[];
        for (final t in rawTasks) {
          if (t is Map) {
            parsed.add((
              title: (t['title'] as String?) ?? '分片体检',
              scopeLabel: (t['scope_label'] as String?) ?? '',
              instruction: (t['instruction'] as String?) ?? '',
            ));
          }
        }
        if (parsed.isEmpty) {
          throw const NaiAgentToolError('invalid_args', 'tasks is required');
        }
        if (!_disposed) state = state.copyWith(archivistBusy: true);
        try {
          final metas = await _archivist.runParallelReadOnlyAudit(
            projectId: project.id,
            world: targetWorld,
            tasks: parsed,
            cancellation: cancellation,
          );
          return {
            'ok': true,
            'shards': [
              for (final m in metas)
                {
                  'id': m.id,
                  'title': m.title,
                  'scope': m.scopeLabel,
                  'findings': m.findingCount,
                  'summary': m.summary,
                  'locations': [for (final l in m.locations) l.toReadArgs()],
                },
            ],
          };
        } finally {
          if (!_disposed) state = state.copyWith(archivistBusy: false);
        }
      default:
        throw NaiAgentToolError(
          'unknown_tool',
          'Unknown writer tool: $toolName',
        );
    }
  }

  Future<Map<String, dynamic>> _handleWorkspaceOrganize({
    required WritingProjectEntry project,
    required Map<String, dynamic> params,
  }) async {
    final action = (params['action'] as String?)?.trim() ?? '';
    final name = (params['name'] as String?)?.trim() ?? '';
    final path = (params['path'] as String?)?.trim();
    final parentNameOrId = (params['parent_folder'] as String?)?.trim();
    final nodeId = (params['node_id'] as String?)?.trim();
    final content = params['content'] as String?;
    final wordLimit = (params['word_limit'] as num?)?.toInt();

    // 支持按文件夹 ID 或文件夹显示名解析 parentFolderId
    String? resolveParentId(List<WritingFreeNode> nodes, String? key) {
      if (key == null || key.isEmpty) return null;
      WritingFreeNode? search(List<WritingFreeNode> list) {
        for (final n in list) {
          if (n.isFolder && (n.id == key || n.label == key)) return n;
          if (n.children.isNotEmpty) {
            final hit = search(n.children);
            if (hit != null) return hit;
          }
        }
        return null;
      }

      return search(nodes)?.id;
    }

    final snap = await _storage.inspectWorkspace(
      project,
      world: state.activeWorld,
    );
    final parentId = resolveParentId(snap.freeNodes, parentNameOrId);

    switch (action) {
      case 'create_folder':
        final res = await _storage.createFreeFolder(
          project,
          name: name.isEmpty ? '新建分组' : name,
          parentFolderId: parentId,
        );
        return {
          'ok': true,
          'node_id': res.created.id,
          'label': res.created.label,
        };
      case 'create_doc':
      case 'create_index':
      case 'create_scratchpad':
        final kind = switch (action) {
          'create_index' => WritingFreeNodeKind.indexDoc,
          'create_scratchpad' => WritingFreeNodeKind.scratchpad,
          _ => WritingFreeNodeKind.doc,
        };
        final defaultName = kind == WritingFreeNodeKind.scratchpad
            ? p.basename(snap.noteTarget)
            : '新建文档';
        final res = await _storage.createFreeDocument(
          project,
          name: name.isNotEmpty
              ? name
              : (path != null && path.isNotEmpty
                    ? p.basename(path)
                    : defaultName),
          kind: kind,
          parentFolderId: parentId,
          relativePath: path,
          initialContent: content,
          wordLimit: wordLimit,
        );
        return {
          'ok': true,
          'node_id': res.created.id,
          'kind': kind.wireName,
          'path': res.relativePath,
        };
      case 'create_book':
        final res = await _storage.createBookNode(
          project,
          name: name.isEmpty ? '新作品' : name,
          parentFolderId: parentId,
        );
        return {'ok': true, 'node_id': res.created.id, 'book_key': res.bookKey};
      case 'rename':
        if (nodeId == null || nodeId.isEmpty || name.isEmpty) {
          return {'ok': false, 'message': 'rename 需要提供 node_id 与新 name'};
        }
        await _storage.renameFreeNode(project, nodeId, name);
        return {'ok': true, 'node_id': nodeId, 'label': name};
      case 'move':
        if (nodeId == null || nodeId.isEmpty) {
          return {'ok': false, 'message': 'move 需要提供 node_id'};
        }
        await _storage.moveFreeNode(
          project,
          nodeId: nodeId,
          targetParentId: parentId,
        );
        return {'ok': true, 'node_id': nodeId, 'parent_folder_id': parentId};
      case 'set_kind':
        if (nodeId == null || nodeId.isEmpty) {
          return {'ok': false, 'message': 'set_kind 需要提供 node_id'};
        }
        final kind = WritingFreeNodeKind.fromName(params['kind'] as String?);
        await _storage.setFreeNodeKind(
          project,
          nodeId,
          kind,
          wordLimit: wordLimit,
        );
        return {'ok': true, 'node_id': nodeId, 'kind': kind.name};
      case 'switch_book':
        final targetKey =
            (params['book_key'] as String?)?.trim() ??
            (name.isNotEmpty ? name : '');
        if (!snap.worlds.contains(targetKey)) {
          return {'ok': false, 'message': '请使用 novel_status 中的作品原名。'};
        }
        unawaited(selectWorld(targetKey));
        return {'ok': true, 'active_book': targetKey};
      default:
        return {'ok': false, 'message': '未知操作：$action'};
    }
  }

  Future<Map<String, dynamic>> _handleWriterWrite({
    bool createOnly = false,
    required String world,
    String? expectedContent,
    required WritingProjectEntry project,
    required String path,
    required String newContent,
    required String reason,
  }) async {
    final norm = WritingStudioService.normalizeRelativePath(path);
    final snap = state.snapshot;
    final idxPaths = snap?.indexRelativePaths ?? const <String>{};
    if (project.archivistEnabled &&
        (norm.startsWith('资料/') || idxPaths.contains(norm))) {
      return {
        'ok': false,
        'blocked_reason': 'archivist_owned',
        'message':
            '当前已启用独立资料员，索引文件由资料员专职维护；请改用 `novel_archivist(message)` 通知资料员更新索引。',
      };
    }
    final isBody = norm.startsWith('正文/');
    final isExistingChapter = await _storage.isExistingBodyChapter(
      project,
      norm,
    );
    if (createOnly && isExistingChapter) {
      throw const NaiAgentToolError(
        'file_exists',
        'Read the existing chapter before editing it',
      );
    }
    if (project.writePermission == WritingWritePermission.standard &&
        isExistingChapter) {
      final oldContent =
          expectedContent ?? await _storage.readTextFile(project, norm);
      final diffLines = WritingStudioService.computeDiffLines(
        oldContent,
        newContent,
      );
      final pending = WritingPendingDiff(
        id: 'diff_${_uuid.v4().substring(0, 8)}',
        relativePath: norm,
        reason: reason,
        oldContent: oldContent,
        newContent: newContent,
        diffLines: diffLines,
        createdAt: DateTime.now(),
      );
      if (!_isActive(project, world)) {
        throw const NaiAgentToolError('cancelled', 'Writing project changed');
      }
      await _setProposals([...state.proposals, pending]);
      return {
        'ok': true,
        'status': 'pending_diff_approval',
        'diff_id': pending.id,
        'path': norm,
        'added_lines': pending.addedCount,
        'removed_lines': pending.removedCount,
        'message': '该文件为已写好的正文章节（常规写入模式下需作者审阅）。已加入待审列表，等待作者确认写入。',
      };
    }

    if (!_isActive(project, world)) {
      throw const NaiAgentToolError('cancelled', 'Writing project changed');
    }
    if (isBody) {
      _setChapterActivity(norm, WritingChapterActivity.writing);
    }
    try {
      final written = await _storage.writeTextFile(
        project,
        norm,
        newContent,
        reason: WritingVersionReason.writer,
        expectedContent: expectedContent,
        createOnly:
            createOnly ||
            isBody &&
                project.writePermission == WritingWritePermission.standard,
      );
      if (!_isActive(project, world)) return {'ok': true, 'status': 'written'};
      if (written.previousContent != null) {
        state = state.copyWith(
          lastUndoFile: (
            relativePath: written.relativePath,
            content: written.previousContent!,
            writtenContent: newContent,
          ),
        );
      }
      if (isBody) {
        final isViewing =
            state.activeDocPath == written.relativePath &&
            (state.stageMode == WritingStageMode.document ||
                state.splitViewEnabled);
        _setChapterActivity(
          written.relativePath,
          isViewing
              ? WritingChapterActivity.none
              : WritingChapterActivity.completed,
        );
      }
      unawaited(refreshWorkspace());
      return {
        'ok': true,
        'status': 'written',
        'path': written.relativePath,
        'chars': written.chars,
        'lines': written.lines,
        if (snap != null && norm == snap.noteTarget)
          'note_over_limit': written.chars > snap.noteLimit,
      };
    } catch (e) {
      if (isBody && _isActive(project, world)) {
        _setChapterActivity(norm, WritingChapterActivity.error);
      }
      rethrow;
    }
  }

  /// 主笔前置指令、内置提示词和全局文风按此顺序拼接。
  @visibleForTesting
  String buildWriterSystemPrompt(
    WritingProjectEntry project,
    WritingWorkspaceSnapshot snap,
  ) {
    final permission = switch (project.writePermission) {
      WritingWritePermission.discuss => '只讨论和查阅，禁止写入、导出和执行命令。',
      WritingWritePermission.standard => '可直接写新章和普通资料，修改已有章节须由作者审阅。',
      WritingWritePermission.yolo => '新旧章节和普通资料均可直接写入。',
    };
    final memory = snap.workspaceWide
        ? '未选作品，可跨书查阅。单书工具的 world 填作品原名，不猜测书名、编号或切换作品。'
        : '本书草稿纸 `${snap.noteTarget}` 是跨会话记忆（${snap.noteLimit} 字软上限）。';
    final prefix = state.writerPromptPrefix.trim();
    final style = state.globalStyleInstruction.trim();
    return [
      if (prefix.isNotEmpty) prefix,
      '你是${project.bookTitle(snap.activeWorld)}的主笔，与作者共同创作。\n'
          '遵循作者意图和已有设定。已发生的事实以正文为准，大纲与草稿仅供参考。\n'
          '自行选择查阅材料。$memory\n$permission',
      if (!project.agentReadOnly)
        snap.workspaceWide
            ? '明确指定的作品或文件可直接处理。笔记去向不明时用 novel_workspace_organize(action: "choose_target") 询问，取消则不写。'
            : '草稿纸按需逐行更新近期事实、创作意图与待办，清理失效内容。',
      if (!project.archivistEnabled)
        '资料员已关闭，自行查阅。'
      else if (project.agentReadOnly)
        '可委托资料员查证。'
      else
        '可委托资料员查证。资料/ 和已登记索引仅由资料员维护，需要更新时委托 novel_archivist。',
      if (project.agentReadOnly)
        '可用 read 查阅。$writingToolInstruction'
      else
        '单次文件操作用 read、write、edit，写入可附 reason。bash 须确认。写稿、整理与批量查阅优先$writingToolInstruction',
      if (style.isNotEmpty) '全局默认文风\n$style',
    ].join('\n\n');
  }

  /// 解析当前主笔应使用的第三方模型（缺省时回退到 Text Agent 或已启用的首个支持工具模型）。
  (String providerId, String modelId, String? effort) resolveWriterModel(
    WritingProjectEntry project,
  ) {
    final normEffort = project.writerReasoningEffort == 'off'
        ? 'none'
        : project.writerReasoningEffort;
    if (project.writerProviderId.isNotEmpty &&
        project.writerModelId.isNotEmpty) {
      return (project.writerProviderId, project.writerModelId, normEffort);
    }
    final fallback = _readFallbackThirdPartyModel(preferFast: false);
    return (fallback.$1, fallback.$2, normEffort);
  }

  /// 解析当前资料员应使用的便宜快模型（优先 Flash / Haiku / Mini，否则回退到主笔模型）。
  (String providerId, String modelId, String? effort) resolveArchivistModel(
    WritingProjectEntry project,
  ) {
    final normEffort = project.archivistReasoningEffort == 'off'
        ? 'none'
        : project.archivistReasoningEffort;
    if (project.archivistProviderId.isNotEmpty &&
        project.archivistModelId.isNotEmpty) {
      return (
        project.archivistProviderId,
        project.archivistModelId,
        normEffort,
      );
    }
    final fast = _readFallbackThirdPartyModel(preferFast: true);
    if (fast.$1.isNotEmpty && fast.$2.isNotEmpty) {
      return (fast.$1, fast.$2, normEffort);
    }
    final writer = resolveWriterModel(project);
    return (writer.$1, writer.$2, normEffort);
  }

  int? _resolveWriterContextWindow(WritingProjectEntry project) {
    final (pid, mid, _) = resolveWriterModel(project);
    if (pid.isEmpty || mid.isEmpty) return null;
    final config = _ref.read(promptAssistantConfigProvider);
    final m = config.models
        .where((item) => item.providerId == pid && item.name == mid)
        .firstOrNull;
    final cw = m?.contextWindow ?? m?.catalogEntry?.contextLimit;
    return (cw != null && cw > 0) ? cw : null;
  }

  (int?, int?) _recordWriterContext(Map<String, dynamic> payload) {
    int? tokens;
    int? window;
    final ctx = payload['context'];
    if (ctx is Map) {
      final t = (ctx['tokens'] as num?)?.toInt();
      final w = (ctx['contextWindow'] as num?)?.toInt();
      if (t != null && t >= 0) tokens = t;
      if (w != null && w > 0 && ctx['windowKnown'] != false) window = w;
    }
    final parts = payload['writingParts'] as Map<String, dynamic>?;
    if (parts != null) {
      final key = state.activeProject?.writerSessionFor(state.activeWorld);
      final composition = WritingComposition(
        dialog: parts['dialog'],
        sources: parts['sources'],
        system: parts['system'],
        tokens: tokens,
      );
      state.desk?.draft(key).composition = composition;
      tokens = composition.used;
      scheduleDeskSave();
    }
    return (tokens, window);
  }

  void _applyWriterContextFromMap(Map<String, dynamic> payload) {
    if (_disposed) return;
    final (tokens, window) = _recordWriterContext(payload);
    if (tokens == null && window == null) return;
    state = state.copyWith(
      writerContextTokens: tokens ?? state.writerContextTokens,
      writerContextWindow: window ?? state.writerContextWindow,
    );
  }

  WritingProjectEntry _applyDefaultModels(WritingProjectEntry entry) {
    final writer = _readFallbackThirdPartyModel(preferFast: false);
    final arch = _readFallbackThirdPartyModel(preferFast: true);
    return entry.copyWith(
      writerProviderId: entry.writerProviderId.isNotEmpty
          ? entry.writerProviderId
          : writer.$1,
      writerModelId: entry.writerModelId.isNotEmpty
          ? entry.writerModelId
          : writer.$2,
      archivistProviderId: entry.archivistProviderId.isNotEmpty
          ? entry.archivistProviderId
          : (arch.$1.isNotEmpty ? arch.$1 : writer.$1),
      archivistModelId: entry.archivistModelId.isNotEmpty
          ? entry.archivistModelId
          : (arch.$2.isNotEmpty ? arch.$2 : writer.$2),
    );
  }

  (String providerId, String modelId) _readFallbackThirdPartyModel({
    required bool preferFast,
  }) {
    final config = _ref.read(promptAssistantConfigProvider);
    final enabledProviders = {
      for (final item in config.providers.where((e) => e.enabled)) item.id,
    };
    final candidates = config.models
        .where(
          (m) =>
              enabledProviders.contains(m.providerId) &&
              !m.isPlaceholder &&
              m.supportsTools != false,
        )
        .toList();
    if (preferFast) {
      final fast = candidates
          .where(
            (m) => RegExp(
              r'flash|haiku|mini|lite|fast',
              caseSensitive: false,
            ).hasMatch('${m.name} ${m.displayName}'),
          )
          .firstOrNull;
      if (fast != null) return (fast.providerId, fast.name);
    } else {
      final textSettings = _ref.read(textAgentUiPreferencesProvider).settings;
      if (textSettings.providerId.isNotEmpty &&
          textSettings.modelId.isNotEmpty) {
        return (textSettings.providerId, textSettings.modelId);
      }
      final flagship = candidates
          .where(
            (m) => RegExp(
              r'opus|sonnet|pro|gpt-5|claude',
              caseSensitive: false,
            ).hasMatch('${m.name} ${m.displayName}'),
          )
          .firstOrNull;
      if (flagship != null) return (flagship.providerId, flagship.name);
    }
    if (candidates.isNotEmpty) {
      return (candidates.first.providerId, candidates.first.name);
    }
    return ('', '');
  }

  Future<void> _saveWriterSessionFile(
    String projectId,
    String world,
    String sessionFile,
  ) async {
    await _updateProjectById(projectId, (cur) {
      final map = Map<String, String>.from(cur.writerSessionFiles);
      map[cur.worldBucketKey(world)] = sessionFile;
      return cur.copyWith(writerSessionFiles: map, updatedAt: DateTime.now());
    });
  }

  Future<void> saveArchivistSessionFile(
    String projectId,
    String world,
    String sessionFile,
  ) async {
    await _updateProjectById(projectId, (cur) {
      final map = Map<String, String>.from(cur.archivistSessionFiles);
      map[cur.worldBucketKey(world)] = sessionFile;
      return cur.copyWith(
        archivistSessionFiles: map,
        updatedAt: DateTime.now(),
      );
    });
  }

  Future<void> recordAuditSession(
    String projectId,
    WritingAuditSessionMeta meta,
  ) async {
    await _updateProjectById(projectId, (cur) {
      final next = [
        meta,
        ...cur.auditSessions.where((s) => s.id != meta.id),
      ].take(12).toList();
      return cur.copyWith(auditSessions: next, updatedAt: DateTime.now());
    });
  }

  Future<void> _updateActiveProject(
    WritingProjectEntry Function(WritingProjectEntry current) transform,
  ) async {
    final cur = state.activeProject;
    if (cur == null) return;
    await _updateProjectById(cur.id, transform);
  }

  Future<void> setDocFontFamily(String? fontFamily) async {
    final normalized = fontFamily?.trim();
    final next = (normalized != null && normalized.isNotEmpty)
        ? normalized
        : null;
    if (state.docFontFamily == next) return;
    state = state.copyWith(
      docFontFamily: next,
      clearDocFontFamily: next == null,
    );
    await _persistRegistry(
      projects: state.projects,
      activeProjectId: state.activeProjectId,
      docFontFamily: next,
      overrideFont: true,
    );
  }

  Future<void> setEngineMode(WritingEngineMode mode) async {
    // Opening a legacy scenario may be the first visit to the writing workspace.
    // Persist the actual registry, never the empty initial state.
    if (!state.loaded) await ensureLoaded();
    if (_disposed || !state.loaded || state.engineMode == mode) return;
    state = state.copyWith(engineMode: mode);
    await _persistRegistry(
      projects: state.projects,
      activeProjectId: state.activeProjectId,
      engineMode: mode,
    );
  }

  Future<void> _persistRegistry({
    required List<WritingProjectEntry> projects,
    required String? activeProjectId,
    String? docFontFamily,
    bool overrideFont = false,
    WritingEngineMode? engineMode,
    bool? splitViewEnabled,
    double? splitRatio,
  }) async {
    await _storage.saveRegistry(
      projects: projects,
      activeProjectId: activeProjectId,
      docFontFamily: overrideFont ? docFontFamily : state.docFontFamily,
      engineMode: engineMode ?? state.engineMode,
      writerPromptPrefix: state.writerPromptPrefix,
      globalStyleInstruction: state.globalStyleInstruction,
      splitViewEnabled: splitViewEnabled ?? state.splitViewEnabled,
      splitRatio: splitRatio ?? state.splitRatio,
    );
  }

  Future<void> _updateProjectById(
    String projectId,
    WritingProjectEntry Function(WritingProjectEntry current) transform,
  ) async {
    final idx = state.projects.indexWhere((p) => p.id == projectId);
    if (idx < 0) return;
    final updated = transform(state.projects[idx]);
    final nextList = List<WritingProjectEntry>.from(state.projects)
      ..[idx] = updated;
    state = state.copyWith(projects: nextList);
    await _persistRegistry(
      projects: nextList,
      activeProjectId: state.activeProjectId,
    );
  }

  static List<String> _splitLinesKeepEmpty(String raw) {
    final norm = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    if (norm.isEmpty) return const [''];
    final lines = norm.split('\n');
    if (lines.length > 1 && lines.last.isEmpty) {
      lines.removeLast();
    }
    return lines;
  }

  @override
  void dispose() {
    _deskTimer?.cancel();
    _disposed = true;
    _stopWatcher();
    _activeWriterCancel?.cancel();
    if (_activeWriterClient != null && !_activeWriterClient!.isClosed) {
      unawaited(_activeWriterClient!.close().catchError((Object _) {}));
    }
    super.dispose();
  }
}

/// 写作工坊常驻资料员服务 Provider。
final writingArchivistServiceProvider = Provider<WritingArchivistService>((
  ref,
) {
  var alive = true;
  final service = WritingArchivistService(
    storage: ref.read(writingStudioServiceProvider),
    textAgentStore: ref.read(textAgentWorkspaceStoreProvider),
    runtimePaths: ref.read(naiAgentRuntimePathsProvider),
    sessionStarter: ref.read(naiAgentSessionStarterProvider),
    readProject: (id) => ref
        .read(writingStudioControllerProvider)
        .projects
        .where((p) => p.id == id)
        .firstOrNull,
    resolveArchivistModel: (project) => ref
        .read(writingStudioControllerProvider.notifier)
        .resolveArchivistModel(project),
    saveArchivistSessionFile: (projectId, world, file) => ref
        .read(writingStudioControllerProvider.notifier)
        .saveArchivistSessionFile(projectId, world, file),
    recordAuditSession: (projectId, meta) => ref
        .read(writingStudioControllerProvider.notifier)
        .recordAuditSession(projectId, meta),
    onWorkspaceFilesMutated: () {
      if (alive) {
        unawaited(
          ref.read(writingStudioControllerProvider.notifier).refreshWorkspace(),
        );
      }
    },
    isAlive: () => alive,
  );
  ref.onDispose(() {
    alive = false;
    service.dispose();
  });
  return service;
});

/// 写作工坊主控制器 Provider。
final writingStudioControllerProvider =
    StateNotifierProvider<WritingStudioController, WritingStudioState>((ref) {
      return WritingStudioController(ref);
    });
