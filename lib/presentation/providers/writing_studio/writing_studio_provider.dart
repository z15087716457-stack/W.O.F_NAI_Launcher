import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/nai_agent/pi_host_client.dart';
import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../../../data/services/writing_studio_service.dart';
import '../../prompt_assistant/providers/prompt_assistant_config_provider.dart';
import '../nai_agent/nai_agent_session_provider.dart';
import '../nai_agent/nai_agent_workspace_provider.dart';
import '../nai_agent/nai_text_agent_provider.dart';
import 'writing_archivist_service.dart';

/// 写作工坊聚合状态（独立于互动冒险 `TextStudioState`）。
@immutable
class WritingStudioState {
  const WritingStudioState({
    this.loaded = false,
    this.loading = false,
    this.projects = const [],
    this.activeProjectId,
    this.snapshot,
    this.stageMode = WritingStageMode.writer,
    this.activeDocPath,
    this.activeDocLines = const [],
    this.activeDocEditedDirty = false,
    this.highlightStartLine,
    this.highlightEndLine,
    this.jumpBannerReason,
    this.pendingDiff,
    this.lastUndoFile,
    this.writerTurns = const [],
    this.writerRunning = false,
    this.writerContextTokens = 0,
    this.writerContextWindow = 200000,
    this.archivistBusy = false,
    this.activeAuditSessionId,
    this.docFontFamily,
    this.engineMode = WritingEngineMode.pi,
    this.lastNotice,
  });

  final bool loaded;
  final bool loading;
  final List<WritingProjectEntry> projects;
  final String? activeProjectId;
  final WritingWorkspaceSnapshot? snapshot;
  final WritingStageMode stageMode;
  final String? activeDocPath;
  final List<String> activeDocLines;
  final bool activeDocEditedDirty;
  final int? highlightStartLine;
  final int? highlightEndLine;
  final String? jumpBannerReason;
  final WritingPendingDiff? pendingDiff;
  final ({String relativePath, String content})? lastUndoFile;
  final List<WritingChatTurn> writerTurns;
  final bool writerRunning;
  final int writerContextTokens;
  final int writerContextWindow;
  final bool archivistBusy;

  /// 右侧资料员侧栏当前聚焦的会话 ID：`null` 代表主常驻图书馆会话，非空代表某个并发体检分片 ID。
  final String? activeAuditSessionId;

  /// 稿纸阅读与手改自选系统字体名（null 表示跟随全局默认字体）。
  final String? docFontFamily;

  /// 写作工坊引擎分栏：Pi 长篇双代理写作框架 vs NovelAI 官方小说续写。
  final WritingEngineMode engineMode;

  final String? lastNotice;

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
    WritingStageMode? stageMode,
    String? activeDocPath,
    bool clearActiveDoc = false,
    List<String>? activeDocLines,
    bool? activeDocEditedDirty,
    int? highlightStartLine,
    int? highlightEndLine,
    String? jumpBannerReason,
    bool clearJump = false,
    WritingPendingDiff? pendingDiff,
    bool clearPendingDiff = false,
    ({String relativePath, String content})? lastUndoFile,
    bool clearUndo = false,
    List<WritingChatTurn>? writerTurns,
    bool? writerRunning,
    int? writerContextTokens,
    int? writerContextWindow,
    bool? archivistBusy,
    String? activeAuditSessionId,
    bool clearActiveAuditSession = false,
    String? docFontFamily,
    bool clearDocFontFamily = false,
    WritingEngineMode? engineMode,
    String? lastNotice,
    bool clearNotice = false,
  }) => WritingStudioState(
    loaded: loaded ?? this.loaded,
    loading: loading ?? this.loading,
    projects: projects ?? this.projects,
    activeProjectId: clearActiveProjectId
        ? null
        : (activeProjectId ?? this.activeProjectId),
    snapshot: clearSnapshot ? null : (snapshot ?? this.snapshot),
    stageMode: stageMode ?? this.stageMode,
    activeDocPath: clearActiveDoc
        ? null
        : (activeDocPath ?? this.activeDocPath),
    activeDocLines: clearActiveDoc
        ? const []
        : (activeDocLines ?? this.activeDocLines),
    activeDocEditedDirty: clearActiveDoc
        ? false
        : (activeDocEditedDirty ?? this.activeDocEditedDirty),
    highlightStartLine: clearJump
        ? null
        : (highlightStartLine ?? this.highlightStartLine),
    highlightEndLine: clearJump
        ? null
        : (highlightEndLine ?? this.highlightEndLine),
    jumpBannerReason: clearJump
        ? null
        : (jumpBannerReason ?? this.jumpBannerReason),
    pendingDiff: clearPendingDiff ? null : (pendingDiff ?? this.pendingDiff),
    lastUndoFile: clearUndo ? null : (lastUndoFile ?? this.lastUndoFile),
    writerTurns: writerTurns ?? this.writerTurns,
    writerRunning: writerRunning ?? this.writerRunning,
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
    lastNotice: clearNotice ? null : (lastNotice ?? this.lastNotice),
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

  Future<void> ensureLoaded() async {
    if (state.loaded || state.loading) return;
    state = state.copyWith(loading: true);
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
      );
      if (state.activeProject != null) {
        await refreshWorkspace(loadWriterHistory: true);
      }
    } catch (_) {
      if (!_disposed) {
        state = state.copyWith(loaded: true, loading: false);
      }
    }
  }

  /// 刷新当前项目的真实磁盘目录快照（并按需热重载当前打开文档与主笔会话历史）。
  Future<void> refreshWorkspace({bool loadWriterHistory = false}) async {
    final project = state.activeProject;
    if (project == null) {
      _stopWatcher();
      state = state.copyWith(clearSnapshot: true, clearActiveDoc: true);
      return;
    }
    _ensureWatcher(project.rootPath);
    final snap = await _storage.inspectWorkspace(
      project,
      world: project.activeWorld,
    );
    if (_disposed) return;

    var docPath = state.activeDocPath;
    var docLines = state.activeDocLines;
    if (docPath != null && !state.activeDocEditedDirty) {
      try {
        final raw = await _storage.readTextFile(project, docPath);
        docLines = _splitLinesKeepEmpty(raw);
      } catch (_) {
        docPath = null;
        docLines = const [];
      }
    } else if (docPath == null) {
      if (snap.chapters.isNotEmpty) {
        docPath = snap.chapters.last.relativePath;
        try {
          docLines = _splitLinesKeepEmpty(
            await _storage.readTextFile(project, docPath),
          );
        } catch (_) {}
      } else if (snap.notePath != null) {
        docPath = snap.notePath;
        try {
          docLines = _splitLinesKeepEmpty(
            await _storage.readTextFile(project, docPath!),
          );
        } catch (_) {}
      }
    }

    var turns = state.writerTurns;
    var ctxTok = state.writerContextTokens;
    if (loadWriterHistory && !state.writerRunning) {
      final loaded = await _loadWriterTurnsFromSession(
        project.writerSessionFor(snap.activeWorld),
      );
      turns = loaded.turns;
      ctxTok = loaded.estimatedTokens;
    }

    if (_disposed) return;
    final resolvedWindow = _resolveWriterContextWindow(project);
    state = state.copyWith(
      snapshot: snap,
      activeDocPath: docPath,
      activeDocLines: docLines,
      writerTurns: turns,
      writerContextTokens: ctxTok,
      writerContextWindow: resolvedWindow ?? state.writerContextWindow,
    );
  }

  void _ensureWatcher(String rootPath) {
    if (_watchedRoot == rootPath && _fsWatchSub != null) return;
    _stopWatcher();
    final dir = Directory(rootPath);
    if (!dir.existsSync()) return;
    _watchedRoot = rootPath;
    try {
      _fsWatchSub = dir
          .watch(recursive: true)
          .listen(
            (event) {
              if (_disposed) return;
              final normalized = event.path.replaceAll('\\', '/');
              if (normalized.contains('/.git/') ||
                  normalized.endsWith('.tmp')) {
                return;
              }
              _fsDebounce?.cancel();
              _fsDebounce = Timer(const Duration(milliseconds: 480), () {
                if (!_disposed) unawaited(refreshWorkspace());
              });
            },
            onError: (_) {},
          );
    } catch (_) {}
  }

  void _stopWatcher() {
    _fsDebounce?.cancel();
    _fsDebounce = null;
    unawaited(_fsWatchSub?.cancel());
    _fsWatchSub = null;
    _watchedRoot = null;
  }

  /// 新建标准写作项目（单书或系列多世界），自动填充默认主笔与资料员模型。
  Future<WritingProjectEntry> createProject({
    required String name,
    required WritingProjectKind kind,
    String? initialWorldName,
    String? customParentDir,
  }) async {
    final base = await _storage.createProject(
      name: name,
      kind: kind,
      initialWorldName: initialWorldName,
      customParentDir: customParentDir,
    );
    final hydrated = _applyDefaultModels(base);
    final nextList = [hydrated, ...state.projects];
    await _persistRegistry(projects: nextList, activeProjectId: hydrated.id);
    state = state.copyWith(
      projects: nextList,
      activeProjectId: hydrated.id,
      stageMode: WritingStageMode.writer,
      clearActiveDoc: true,
      clearJump: true,
      clearPendingDiff: true,
      clearActiveAuditSession: true,
      writerTurns: const [],
    );
    await refreshWorkspace(loadWriterHistory: true);
    return hydrated;
  }

  /// 直接挂载电脑上已有的本地写作工作区（如 `E:\A.I\Novel`）。
  Future<WritingProjectEntry> mountExternalFolder(
    String folderPath, {
    String? customName,
  }) async {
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
    final mounted = _applyDefaultModels(
      await _storage.mountExternalFolder(normalized, customName: customName),
    );
    final nextList = [mounted, ...state.projects];
    await _persistRegistry(projects: nextList, activeProjectId: mounted.id);
    state = state.copyWith(
      projects: nextList,
      activeProjectId: mounted.id,
      stageMode: WritingStageMode.writer,
      clearActiveDoc: true,
      clearJump: true,
      clearPendingDiff: true,
      clearActiveAuditSession: true,
      writerTurns: const [],
    );
    await refreshWorkspace(loadWriterHistory: true);
    return mounted;
  }

  /// 从已登记列表移除项目（绝不删除硬盘里的原始写作文件）。
  Future<void> unlinkProject(String projectId) async {
    if (state.writerRunning && state.activeProjectId == projectId) {
      await stopWriter();
    }
    final nextList = state.projects.where((p) => p.id != projectId).toList();
    final nextActive = state.activeProjectId == projectId
        ? (nextList.isNotEmpty ? nextList.first.id : null)
        : state.activeProjectId;
    await _persistRegistry(projects: nextList, activeProjectId: nextActive);
    state = state.copyWith(
      projects: nextList,
      activeProjectId: nextActive,
      clearActiveProjectId: nextActive == null,
      clearActiveDoc: true,
      clearJump: true,
      clearPendingDiff: true,
      clearActiveAuditSession: true,
      writerTurns: const [],
    );
    await refreshWorkspace(loadWriterHistory: true);
  }

  Future<void> selectProject(String projectId) async {
    if (state.activeProjectId == projectId) return;
    if (state.writerRunning) await stopWriter();
    await _persistRegistry(
      projects: state.projects,
      activeProjectId: projectId,
    );
    state = state.copyWith(
      activeProjectId: projectId,
      stageMode: WritingStageMode.writer,
      clearActiveDoc: true,
      clearJump: true,
      clearPendingDiff: true,
      clearActiveAuditSession: true,
      writerTurns: const [],
    );
    await refreshWorkspace(loadWriterHistory: true);
  }

  Future<void> selectWorld(String worldName) async {
    final project = state.activeProject;
    if (project == null || project.activeWorld == worldName) return;
    if (state.writerRunning) await stopWriter();
    await _updateActiveProject(
      (cur) => cur.copyWith(activeWorld: worldName, updatedAt: DateTime.now()),
    );
    state = state.copyWith(
      clearActiveDoc: true,
      clearJump: true,
      clearPendingDiff: true,
      clearActiveAuditSession: true,
      writerTurns: const [],
    );
    await refreshWorkspace(loadWriterHistory: true);
  }

  Future<void> createWorld(String worldName) async {
    final project = state.activeProject;
    if (project == null) return;
    await _storage.createWorldInSeries(project, worldName);
    await selectWorld(worldName.trim());
  }

  Future<String?> createNextChapter(String title) async {
    final project = state.activeProject;
    if (project == null) return null;
    final rel = await _storage.createNextChapter(
      project,
      world: state.activeWorld,
      title: title,
    );
    await refreshWorkspace();
    await openDocument(rel);
    return rel;
  }

  void setStageMode(WritingStageMode mode) {
    state = state.copyWith(stageMode: mode);
  }

  void selectAuditSession(String? auditSessionId) {
    state = state.copyWith(
      activeAuditSessionId: auditSessionId,
      clearActiveAuditSession: auditSessionId == null,
    );
  }

  /// 打开项目内任意 Markdown 文档并可选高亮精确行号区间。
  Future<void> openDocument(
    String relativePath, {
    int? highlightStart,
    int? highlightEnd,
    String? jumpReason,
    bool switchToDocView = true,
  }) async {
    final project = state.activeProject;
    if (project == null) return;
    final norm = relativePath.trim().replaceAll('\\', '/');
    try {
      final raw = await _storage.readTextFile(project, norm);
      state = state.copyWith(
        activeDocPath: norm,
        activeDocLines: _splitLinesKeepEmpty(raw),
        activeDocEditedDirty: false,
        stageMode: switchToDocView ? WritingStageMode.document : state.stageMode,
        highlightStartLine: highlightStart,
        highlightEndLine: highlightEnd ?? highlightStart,
        jumpBannerReason: jumpReason,
        clearJump: highlightStart == null,
      );
    } catch (e) {
      state = state.copyWith(lastNotice: '打开文件失败：$e');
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

  /// 原地无框行编辑保存（UTF-8 无 BOM + LF）；如为正文章节则标脏提示可通知资料员重核行号。
  Future<void> saveInlineDocumentLines(List<String> lines) async {
    final project = state.activeProject;
    final relPath = state.activeDocPath;
    if (project == null || relPath == null) return;
    final text = '${lines.join('\n')}\n';
    await _storage.writeTextFile(project, relPath, text);
    final isBody = relPath.startsWith('正文/');
    state = state.copyWith(
      activeDocLines: List<String>.unmodifiable(lines),
      activeDocEditedDirty: isBody && project.archivistEnabled,
    );
    await refreshWorkspace();
  }

  /// 一键通知右侧常驻资料员重核当前手改章节的全部出处行号。
  Future<void> notifyArchivistRecheckCurrentDoc() async {
    final project = state.activeProject;
    final relPath = state.activeDocPath;
    if (project == null || relPath == null || !project.archivistEnabled) return;
    state = state.copyWith(archivistBusy: true, activeDocEditedDirty: false);
    try {
      await _archivist.delegateMessage(
        projectId: project.id,
        world: state.activeWorld,
        message: '作者刚才手动修改了 `$relPath`，请重读本章并逐条重新核对资料索引里所有指向本章的出处行号，修正或删除失效条目。',
        cancellation: NaiAgentCancellation(),
      );
      if (!_disposed) {
        state = state.copyWith(
          archivistBusy: false,
          lastNotice: '右侧资料员已完成 $relPath 行号重核',
        );
      }
      await refreshWorkspace();
    } catch (e) {
      if (!_disposed) {
        state = state.copyWith(archivistBusy: false, lastNotice: '通知资料员失败：$e');
      }
    }
  }

  /// 确认写入待审阅的旧章 Diff（UTF-8 LF），并按需自动通知常驻资料员重核行号。
  Future<void> approvePendingDiff({bool notifyArchivist = true}) async {
    final project = state.activeProject;
    final diff = state.pendingDiff;
    if (project == null || diff == null) return;
    await _storage.writeTextFile(project, diff.relativePath, diff.newContent);
    state = state.copyWith(
      clearPendingDiff: true,
      lastUndoFile: (relativePath: diff.relativePath, content: diff.oldContent),
      stageMode: WritingStageMode.writer,
      lastNotice: '已写入 ${diff.relativePath}（UTF-8 LF）',
    );
    await refreshWorkspace();
    if (notifyArchivist && project.archivistEnabled) {
      unawaited(
        _archivist
            .delegateMessage(
              projectId: project.id,
              world: state.activeWorld,
              message:
                  '已有章节 `${diff.relativePath}` 已确认修订落盘（原因：${diff.reason}），请重读本章并重核资料索引里指向本章的出处行号。',
              cancellation: NaiAgentCancellation(),
            )
            .then((_) => refreshWorkspace())
            .catchError((Object _) {}),
      );
    }
  }

  void rejectPendingDiff() {
    state = state.copyWith(
      clearPendingDiff: true,
      stageMode: WritingStageMode.writer,
      lastNotice: '已退回修订，磁盘原文件未改动',
    );
  }

  Future<bool> undoLastFileWrite() async {
    final project = state.activeProject;
    final undo = state.lastUndoFile;
    if (project == null || undo == null) return false;
    await _storage.writeTextFile(project, undo.relativePath, undo.content);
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
      (cur) => cur.copyWith(
        archivistEnabled: enabled,
        updatedAt: DateTime.now(),
      ),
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

  /// 按卷/部开启干净的新主笔会话（旧 `.jsonl` 保留在会话目录不删除）。
  Future<void> startNewWriterSession() async {
    if (state.writerRunning) await stopWriter();
    final project = state.activeProject;
    if (project == null) return;
    final key = project.worldBucketKey(state.activeWorld);
    final nextMap = Map<String, String>.from(project.writerSessionFiles)
      ..remove(key);
    await _updateActiveProject(
      (cur) => cur.copyWith(
        writerSessionFiles: nextMap,
        updatedAt: DateTime.now(),
      ),
    );
    state = state.copyWith(
      writerTurns: const [],
      writerContextTokens: 0,
      lastNotice: '已开启新一卷的干净主笔会话（历史思维链默认持续保留）',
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
    final res = await _storage.exportBook(project, world: state.activeWorld);
    state = state.copyWith(
      lastNotice: '导出完成：${p.basename(res.epubPath)} 与 ${p.basename(res.txtPath)}',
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
            instruction: '对照人设文件和资料索引，核查全书各角色外貌、互称、口头禅以及主角是否越界自述外貌，只列疑似矛盾及精确行号。',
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

  Future<void> sendWriterMessage(String rawText) async {
    final text = rawText.trim();
    if (text.isEmpty || state.writerRunning) return;
    final project = state.activeProject;
    if (project == null) return;

    final (providerId, modelId, effort) = resolveWriterModel(project);
    if (providerId.isEmpty || modelId.isEmpty) {
      state = state.copyWith(lastNotice: '请先在顶部编排器中选择可用的主笔第三方模型');
      return;
    }

    final turnId = 'wt_${_uuid.v4().substring(0, 10)}';
    final initialTurn = WritingChatTurn(
      id: turnId,
      userText: text,
      createdAt: DateTime.now(),
      streaming: true,
    );
    state = state.copyWith(
      stageMode: WritingStageMode.writer,
      writerRunning: true,
      writerTurns: [...state.writerTurns, initialTurn],
      clearNotice: true,
    );

    final cancel = NaiAgentCancellation();
    _activeWriterCancel = cancel;

    try {
      final runtimePaths = _ref.read(naiAgentRuntimePathsProvider);
      await runtimePaths.check();
      final sessionStarter = _ref.read(naiAgentSessionStarterProvider);
      final textStore = _ref.read(textAgentWorkspaceStoreProvider);
      final textSettings = await textStore.readSettings();
      final sessionsDir = _storage.projectSessionDir(project.id);
      await sessionsDir.create(recursive: true);

      final world = state.activeWorld;
      final snap = await _storage.inspectWorkspace(project, world: world);
      File? resumeFile;
      final prevSession = project.writerSessionFor(world)?.trim() ?? '';
      if (prevSession.isNotEmpty) {
        final f = File(prevSession);
        if (await f.exists()) resumeFile = f;
      }

      final systemPrompt = _buildWriterSystemPrompt(project, snap);
      final stepList = <WritingToolStep>[];
      final stepIdxById = <String, int>{};
      final archCalls = <WritingArchivistCallRecord>[];
      final thinkBuf = StringBuffer();
      final textBuf = StringBuffer();
      String? prepSummary;
      String? stagedDiffId;

      void pushTurnUpdate({bool? streaming, String? error}) {
        if (_disposed) return;
        final turns = List<WritingChatTurn>.from(state.writerTurns);
        final i = turns.indexWhere((t) => t.id == turnId);
        if (i < 0) return;
        turns[i] = turns[i].copyWith(
          thinking: thinkBuf.toString(),
          assistantText: textBuf.toString(),
          prepSummary: prepSummary,
          toolSteps: List.unmodifiable(stepList),
          archivistCalls: List.unmodifiable(archCalls),
          pendingDiffId: stagedDiffId,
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
        sessionName: '主笔 · $world',
        maxRequestsPerRun: 16,
        reasoningEffort: effort == 'off' ? 'none' : effort,
        permissionMode: 'auto',
        cacheWarming: textSettings.cacheWarming,
        nextSuggestion: false,
        autoCompactionEnabled: false, // 主笔按卷/部手工切换会话，保留完整历史思维链吃满缓存
        agentProfile: 'novel_writer',
        executeDomainTool: (toolName, params, _) async {
          cancel.check();
          final latestProject = state.activeProject ?? project;
          final res = await _executeWriterTool(
            project: latestProject,
            world: world,
            toolName: toolName,
            params: params,
            cancellation: cancel,
            onPrepSummary: (s) {
              prepSummary = s;
              pushTurnUpdate();
            },
            onArchivistCallStart: (prompt) {
              archCalls.add(
                WritingArchivistCallRecord(
                  prompt: prompt,
                  reply: '',
                  running: true,
                ),
              );
              if (!_disposed) state = state.copyWith(archivistBusy: true);
              pushTurnUpdate();
            },
            onArchivistCallEnd: (prompt, reply, locs) {
              if (archCalls.isNotEmpty) {
                archCalls[archCalls.length - 1] = WritingArchivistCallRecord(
                  prompt: prompt,
                  reply: reply,
                  locations: locs,
                  running: false,
                );
              }
              if (!_disposed) state = state.copyWith(archivistBusy: false);
              pushTurnUpdate();
            },
            onPendingDiffStaged: (diff) {
              stagedDiffId = diff.id;
              if (!_disposed) {
                state = state.copyWith(pendingDiff: diff);
              }
              pushTurnUpdate();
            },
          );
          return res;
        },
        domainToolNames: const [],
        extraToolNames: const [],
        executeExtraTool: (_, _, _) async => const {'ok': false},
        nodeExecutable: runtimePaths.node,
        hostScript: runtimePaths.host,
        systemPrompt: systemPrompt,
        extensionPaths: const [],
        packages: const {},
        prompts: const {},
        skills: const {},
        mcp: const {'mcpServers': {}, 'builtinEnabled': false},
      );
      _activeWriterClient = client;

      final initSession = (client.initialState['sessionFile'] as String?)?.trim();
      if (initSession != null && initSession.isNotEmpty && initSession != prevSession) {
        await _saveWriterSessionFile(project.id, world, initSession);
      }
      _applyWriterContextFromMap(client.initialState);

      final eventSub = client.events.listen((envelope) {
        if (envelope['type'] == 'usage') {
          _applyWriterContextFromMap(envelope);
          return;
        }
        if (envelope['type'] != 'event') return;
        final ev = envelope['event'];
        if (ev is! Map) return;
        switch (ev['type']) {
          case 'message_update':
            final deltaObj = ev['assistantMessageEvent'];
            if (deltaObj is! Map) return;
            final dt = deltaObj['type'];
            final delta = (deltaObj['delta'] as String?) ?? '';
            if (dt == 'thinking_delta' && delta.isNotEmpty) {
              thinkBuf.write(delta);
              pushTurnUpdate();
            } else if (dt == 'text_delta' && delta.isNotEmpty) {
              textBuf.write(delta);
              pushTurnUpdate();
            }
          case 'tool_execution_start':
            final id = (ev['toolCallId'] as String?) ?? 't_${stepList.length}';
            final tName = (ev['toolName'] as String?) ?? 'tool';
            stepIdxById[id] = stepList.length;
            stepList.add(
              WritingToolStep(
                toolName: tName,
                label: _friendlyToolLabel(tName),
              ),
            );
            pushTurnUpdate();
          case 'tool_execution_end':
            final id = (ev['toolCallId'] as String?) ?? '';
            final idx = stepIdxById[id];
            if (idx != null && idx < stepList.length) {
              stepList[idx] = stepList[idx].copyWith(
                done: true,
                failed: ev['isError'] == true,
              );
              pushTurnUpdate();
            }
        }
      });

      try {
        final response = await client.prompt(text);
        final finalSession =
            (response['sessionFile'] as String?)?.trim() ?? initSession;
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
        final ctx = _extractContextPair(response);
        pushTurnUpdate(
          streaming: false,
          error: (errMsg != null && errMsg.isNotEmpty) ? errMsg : null,
        );
        if (!_disposed) {
          state = state.copyWith(
            writerRunning: false,
            archivistBusy: false,
            writerContextTokens: ctx.$1 ?? state.writerContextTokens,
            writerContextWindow: ctx.$2 ?? state.writerContextWindow,
          );
        }
        await refreshWorkspace();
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
      if (!_disposed) {
        final turns = List<WritingChatTurn>.from(state.writerTurns);
        final i = turns.indexWhere((t) => t.id == turnId);
        if (i >= 0) {
          turns[i] = turns[i].copyWith(streaming: false, error: e.toString());
        }
        state = state.copyWith(
          writerRunning: false,
          archivistBusy: false,
          writerTurns: turns,
        );
      }
    } finally {
      if (identical(_activeWriterCancel, cancel)) {
        _activeWriterCancel = null;
      }
    }
  }

  Future<void> stopWriter() async {
    _activeWriterCancel?.cancel();
    final c = _activeWriterClient;
    if (c != null && !c.isClosed) {
      unawaited(c.abort().catchError((Object _) {}));
    }
    if (!_disposed) {
      state = state.copyWith(writerRunning: false, archivistBusy: false);
    }
  }

  /// 执行主笔的直连工具（物理落实三档落盘权限与单主笔/双代理协同）。
  Future<Map<String, dynamic>> _executeWriterTool({
    required WritingProjectEntry project,
    required String world,
    required String toolName,
    required Map<String, dynamic> params,
    required NaiAgentCancellation cancellation,
    required void Function(String summary) onPrepSummary,
    required void Function(String prompt) onArchivistCallStart,
    required void Function(
      String prompt,
      String reply,
      List<WritingLocationRef> locs,
    )
    onArchivistCallEnd,
    required void Function(WritingPendingDiff diff) onPendingDiffStaged,
  }) async {
    final targetWorld = (params['world'] as String?)?.trim().isNotEmpty == true
        ? (params['world'] as String).trim()
        : world;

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
      case 'novel_prep':
        final outlineQ = ((params['outline_queries'] as List?) ?? const [])
            .whereType<String>()
            .toList();
        final indexQ = ((params['index_queries'] as List?) ?? const [])
            .whereType<String>()
            .toList();
        final tail = (params['tail_lines'] as num?)?.toInt() ?? 60;
        final text = await _storage.buildPrepText(
          project,
          world: targetWorld,
          outlineQueries: outlineQ,
          indexQueries: indexQ,
          tailLines: tail,
          chapterNumber: params['chapter'] as String?,
          includeTail: params['include_tail'] != false,
          includePersona: params['include_persona'] != false,
          includeNote: params['include_note'] != false,
        );
        onPrepSummary(
          '已按需切片备稿 · $targetWorld（约 ${(text.length / 2).round()} tok，未吞读无关旧章）',
        );
        return {'ok': true, 'text': text};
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
          'total_lines': res.totalLines,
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
          'truncated': res.truncated,
          'text': res.formatted,
        };
      case 'novel_check':
        final allowFix =
            params['fix'] == true &&
            project.writePermission != WritingWritePermission.discuss;
        final rep = await _storage.checkWorkspace(
          project,
          world: targetWorld,
          fix: allowFix,
        );
        if (allowFix && rep.fixedCount > 0) unawaited(refreshWorkspace());
        return {
          'ok': rep.ok,
          'chapters': rep.chapterCount,
          'total_words': rep.totalWords,
          'note_chars': rep.noteChars,
          'note_limit': rep.noteLimit,
          'fixed_count': rep.fixedCount,
          'issues': [
            for (final i in rep.issues)
              {'path': i.relativePath, 'message': i.message},
          ],
        };
      case 'novel_write_file':
        return _handleWriterWrite(
          project: project,
          path: (params['path'] as String?)?.trim() ?? '',
          newContent: (params['content'] as String?) ?? '',
          reason: (params['reason'] as String?)?.trim() ?? '主笔写入章节或文档',
          onPendingDiffStaged: onPendingDiffStaged,
        );
      case 'novel_edit_lines':
        final path = (params['path'] as String?)?.trim() ?? '';
        final start = (params['start_line'] as num?)?.toInt() ?? 1;
        final end = (params['end_line'] as num?)?.toInt() ?? start;
        final replacement = (params['replacement'] as String?) ?? '';
        final preview = await _storage.previewEditLines(
          project,
          path,
          startLine: start,
          endLine: end,
          replacement: replacement,
        );
        return _handleWriterWrite(
          project: project,
          path: path,
          newContent: preview.newContent,
          reason:
              (params['reason'] as String?)?.trim() ??
              '修改 $path L$start-L$end',
          onPendingDiffStaged: onPendingDiffStaged,
        );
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
        onArchivistCallStart(msg);
        final res = await _archivist.delegateMessage(
          projectId: project.id,
          world: targetWorld,
          message: msg,
          cancellation: cancellation,
        );
        onArchivistCallEnd(msg, res.reply, res.locations);
        return {
          'ok': true,
          'reply': res.reply,
          'locations': [for (final l in res.locations) l.displayRef],
        };
      case 'novel_audit_parallel':
        final rawTasks = (params['tasks'] as List?) ?? const [];
        final parsed = <({String title, String scopeLabel, String instruction})>[];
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
                  'locations': [for (final l in m.locations) l.displayRef],
                },
            ],
          };
        } finally {
          if (!_disposed) state = state.copyWith(archivistBusy: false);
        }
      default:
        throw NaiAgentToolError('unknown_tool', 'Unknown writer tool: $toolName');
    }
  }

  Future<Map<String, dynamic>> _handleWriterWrite({
    required WritingProjectEntry project,
    required String path,
    required String newContent,
    required String reason,
    required void Function(WritingPendingDiff diff) onPendingDiffStaged,
  }) async {
    if (project.writePermission == WritingWritePermission.discuss) {
      return {
        'ok': false,
        'blocked_reason': 'discuss_readonly',
        'message': '当前处于「只讨论（只读）」模式，已物理拦截写文件操作。请先与作者讨论方案，待作者切回「常规写入」或「全自动直写」后再落盘。',
      };
    }
    final norm = path.replaceAll('\\', '/');
    if (project.archivistEnabled && norm.startsWith('资料/')) {
      return {
        'ok': false,
        'blocked_reason': 'archivist_owned',
        'message': '当前已启用独立资料员，`资料/` 索引由资料员专职维护；请改用 `novel_archivist(message)` 通知资料员更新索引。',
      };
    }
    final isExistingChapter = await _storage.isExistingBodyChapter(
      project,
      norm,
    );
    if (project.writePermission == WritingWritePermission.standard &&
        isExistingChapter) {
      final oldContent = await _storage.readTextFile(project, norm);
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
      onPendingDiffStaged(pending);
      return {
        'ok': true,
        'status': 'pending_diff_approval',
        'diff_id': pending.id,
        'path': norm,
        'added_lines': pending.addedCount,
        'removed_lines': pending.removedCount,
        'message': '该文件为已写好的正文章节（常规写入模式下需作者审阅）。已生成修订 Diff 待作者点击「确认写入并重核行号」。',
      };
    }

    final written = await _storage.writeTextFile(project, norm, newContent);
    if (written.previousContent != null && !_disposed) {
      state = state.copyWith(
        lastUndoFile: (
          relativePath: written.relativePath,
          content: written.previousContent!,
        ),
      );
    }
    unawaited(refreshWorkspace());
    return {
      'ok': true,
      'status': 'written',
      'path': written.relativePath,
      'chars': written.chars,
      'lines': written.lines,
    };
  }

  /// 构建主笔系统提示词（忠实融合 `E:\A.I\Novel` 的写作铁律 + `creative-prose` 手感松绑 + 双代理分工）。
  String _buildWriterSystemPrompt(
    WritingProjectEntry project,
    WritingWorkspaceSnapshot snap,
  ) {
    final permRule = switch (project.writePermission) {
      WritingWritePermission.discuss =>
        '当前落盘权限：【只讨论（只读）】——只讨论剧情、拆大纲、查细节，严禁调用任何写文件工具。',
      WritingWritePermission.standard =>
        '当前落盘权限：【常规写入】——写新章节、更新 `note.md` 和大纲可直接落盘；修改已存在的旧正文章节时工具会自动生成修订 Diff 等待作者确认。',
      WritingWritePermission.yolo =>
        '当前落盘权限：【全自动直写（YOLO）】——新章与旧章均直接落盘，写完仍须通知资料员同步或重核索引。',
    };
    final archRule = project.archivistEnabled
        ? '你配有一位常驻图书馆资料员子代理（`novel_archivist`）：凡涉及跨章节回忆细节、完章更新 `资料/` 索引、改章后重核行号、一致性体检或归档起草图鉴，一律交给 `novel_archivist`，切勿自己整章吞读旧文污染创作上下文！拿到资料员返回的 `位置清单` 后，只需用 `novel_read_lines` 按行核对关键几行。大规模整部体检可调用 `novel_audit_parallel` 并行分片检查。'
        : '作者当前关闭了独立资料员（单主笔直管模式）：可直接使用 `novel_search` 与 `novel_read_lines` 按需查阅，并直接更新 `资料/` 索引。';

    return '''
你是写作工坊项目《${project.name}》（当前作品/世界：${snap.activeWorld}，模式：${project.kind == WritingProjectKind.series ? '系列多世界' : '单书项目'}）的主笔。

## 工作流与上下文纪律
1. **开写前按需切片备稿**：准备续写新章时，先调用 `novel_prep` 一次取回核心人设、`note.md`、上一章末尾约 60 行，以及大纲当前部和索引相关节；绝不盲目把全书或整份长文档塞进上下文。
2. **计划与事实严格分层**：`正文/` 是唯一事实来源；`note.md`（上限 ${project.noteLimit} 字）和 `大纲/` 是计划，写完一整部时把 `note.md` 实际改动与未回收伏笔归并回大纲再换下一部。
3. **双代理分工**：$archRule
4. **$permRule**
5. **完章收尾**：每写完一章，调用 `novel_check` 核对字数与编号格式、更新 `note.md` 进度（确保 ≤ ${project.noteLimit} 字），并在独立资料员开启时立即调用 `novel_archivist` 增量入库本章索引。

## 叙事写作手感（松绑，非死板清单）
- 想清楚这场戏往哪走就落笔，不必在思考里预写整章正文或逐句自我审查把文气审僵；
- 大纲给方向，不给台词，不要把大纲里的概括句直接搬进正文；
- 不必每一句都推进主线，该慢就慢，误会、情绪和谜底不必在一章内交代完，收尾可停在一个画面或一句话，不替读者总结；
- 贴着人物限知视角写：人物只知道他此刻知道的事；感受藏在动作与话里，不必旁白解释；句子长短跟着节奏走。
''';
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

  (int?, int?) _extractContextPair(Map<String, dynamic> payload) {
    int? tokens;
    int? window;
    final ctx = payload['context'];
    if (ctx is Map) {
      final t = (ctx['tokens'] as num?)?.toInt();
      final w = (ctx['contextWindow'] as num?)?.toInt();
      if (t != null && t >= 0) tokens = t;
      if (w != null && w > 0 && ctx['windowKnown'] != false) window = w;
    }
    if (tokens == null) {
      final stats = payload['stats'];
      if (stats is Map && stats['tokens'] is Map) {
        final tm = stats['tokens'] as Map;
        final fallback =
            (tm['context'] as num?)?.toInt() ??
            (tm['total'] as num?)?.toInt() ??
            (tm['input'] as num?)?.toInt();
        if (fallback != null && fallback > 0) tokens = fallback;
      }
    }
    return (tokens, window);
  }

  void _applyWriterContextFromMap(Map<String, dynamic> payload) {
    if (_disposed) return;
    final (tokens, window) = _extractContextPair(payload);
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
    if (state.engineMode == mode) return;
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
  }) async {
    await _storage.saveRegistry(
      projects: projects,
      activeProjectId: activeProjectId,
      docFontFamily: overrideFont ? docFontFamily : state.docFontFamily,
      engineMode: engineMode ?? state.engineMode,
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
    await _persistRegistry(
      projects: nextList,
      activeProjectId: state.activeProjectId,
    );
    if (!_disposed) {
      state = state.copyWith(projects: nextList);
    }
  }

  Future<({List<WritingChatTurn> turns, int estimatedTokens})>
  _loadWriterTurnsFromSession(String? sessionFile) async {
    if (sessionFile == null || sessionFile.trim().isEmpty) {
      return (turns: const <WritingChatTurn>[], estimatedTokens: 0);
    }
    final f = File(sessionFile);
    if (!await f.exists()) {
      return (turns: const <WritingChatTurn>[], estimatedTokens: 0);
    }
    try {
      final lines = await f.readAsLines();
      final turns = <WritingChatTurn>[];
      var charsTotal = 0;
      WritingChatTurn? current;

      for (final raw in lines) {
        if (raw.trim().isEmpty) continue;
        final obj = jsonDecode(raw);
        if (obj is! Map || obj['type'] != 'message') continue;
        final msg = obj['message'];
        if (msg is! Map) continue;
        final role = msg['role'];
        final content = msg['content'];
        if (role == 'user') {
          if (current != null) turns.add(current);
          final text = _flattenPiContent(content, includeThinking: false).text;
          charsTotal += text.length;
          current = WritingChatTurn(
            id: (obj['id'] as String?) ?? 'h_${turns.length}',
            userText: text,
            createdAt:
                DateTime.tryParse((obj['timestamp'] as String?) ?? '') ??
                DateTime.now(),
          );
        } else if (role == 'assistant' && current != null) {
          final parsed = _flattenPiContent(content, includeThinking: true);
          charsTotal += parsed.text.length + parsed.thinking.length;
          current = current.copyWith(
            thinking: current.thinking.isEmpty
                ? parsed.thinking
                : '${current.thinking}\n${parsed.thinking}'.trim(),
            assistantText: current.assistantText.isEmpty
                ? parsed.text
                : '${current.assistantText}\n${parsed.text}'.trim(),
          );
        }
      }
      if (current != null) turns.add(current);
      return (turns: turns, estimatedTokens: (charsTotal / 2).round());
    } catch (_) {
      return (turns: const <WritingChatTurn>[], estimatedTokens: 0);
    }
  }

  ({String text, String thinking}) _flattenPiContent(
    Object? content, {
    required bool includeThinking,
  }) {
    if (content is String) return (text: content, thinking: '');
    if (content is! List) return (text: '', thinking: '');
    final textBuf = StringBuffer();
    final thinkBuf = StringBuffer();
    for (final part in content) {
      if (part is! Map) continue;
      final t = part['type'];
      if (t == 'text' && part['text'] is String) {
        if (textBuf.isNotEmpty) textBuf.writeln();
        textBuf.write(part['text']);
      } else if (includeThinking &&
          t == 'thinking' &&
          part['thinking'] is String) {
        if (thinkBuf.isNotEmpty) thinkBuf.writeln();
        thinkBuf.write(part['thinking']);
      }
    }
    return (
      text: textBuf.toString().trim(),
      thinking: thinkBuf.toString().trim(),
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

  static String _friendlyToolLabel(String toolName) => switch (toolName) {
    'novel_prep' => '切片备稿',
    'novel_status' => '查看工作区状态',
    'novel_toc' => '读取目录结构',
    'novel_read_lines' => '按行核验原文',
    'novel_search' => '检索项目文件',
    'novel_write_file' => '写入章节/文档',
    'novel_edit_lines' => '精修文档行段',
    'novel_check' => '校验编号与格式',
    'novel_export' => '导出 EPUB / TXT',
    'novel_archivist' => '委托右侧常驻资料员',
    'novel_audit_parallel' => '发起并发只读体检',
    _ => toolName,
  };

  @override
  void dispose() {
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
