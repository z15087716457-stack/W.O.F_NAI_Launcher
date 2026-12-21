import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/nai_agent/pi_host_client.dart';
import '../../../data/models/creation_statistics.dart';
import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../../../data/services/nai_agent/agent_workspace_store.dart';
import '../../../data/services/writing_studio_service.dart';
import '../nai_agent/nai_agent_session_provider.dart';
import '../nai_agent/nai_agent_workspace_controller.dart';
import '../nai_agent/nai_agent_workspace_provider.dart';
import '../nai_agent/nai_text_agent_provider.dart';
import 'writing_archivist_service.dart';
import 'writing_studio_provider.dart';
import 'writing_tool_result.dart';

/// 右侧常驻资料员 `AgentPanel` 当前挂载的目标书目（或某个只读并发体检分片）。
@immutable
class WritingArchivistTarget {
  const WritingArchivistTarget({
    required this.projectId,
    required this.projectName,
    required this.world,
    required this.rootPath,
    this.auditSessionId,
    this.auditTitle,
    this.auditSessionFile,
  });

  final String projectId;
  final String projectName;
  final String world;
  final String rootPath;
  final String? auditSessionId;
  final String? auditTitle;
  final String? auditSessionFile;

  bool get isReadOnlyAudit =>
      auditSessionId != null && auditSessionId!.trim().isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is WritingArchivistTarget &&
      other.projectId == projectId &&
      other.projectName == projectName &&
      other.world == world &&
      other.rootPath == rootPath &&
      other.auditSessionId == auditSessionId &&
      other.auditTitle == auditTitle &&
      other.auditSessionFile == auditSessionFile;

  @override
  int get hashCode => Object.hash(
    projectId,
    projectName,
    world,
    rootPath,
    auditSessionId,
    auditTitle,
    auditSessionFile,
  );
}

/// 写作工坊「常驻资料员」侧栏会话控制器（复用于真实方案 B `AgentPanel`）：
/// - 每部书/世界持久化一份独立隔离的 `novel_archivist` `.jsonl` 会话（默认开启自动压缩）；
/// - 与主笔 `novel_archivist(message)` 委托共享同一 `.jsonl` 与串行写锁 `runExclusive`，
///   主笔后台查完资料或入库索引后，通过 `sessionUpdates` 立即热重载右侧对话流；
/// - 切到并发体检分片时自动以 `novel_archivist_readonly` 只读态加载该分片 `.jsonl`，
///   用户可继续追问行号细节且绝对不污染主索引。
class WritingArchivistSessionController extends ChangeNotifier {
  WritingArchivistSessionController({
    required WritingStudioService storage,
    required WritingArchivistService archivistService,
    required AgentWorkspaceStore textAgentStore,
    required NaiAgentRuntimePaths runtimePaths,
    required NaiAgentSessionStarter sessionStarter,
    required WritingProjectEntry? Function(String projectId) readProject,
    required (String providerId, String modelId, String? effort) Function(
      WritingProjectEntry project,
    )
    resolveArchivistModel,
    required Future<void> Function(
      String projectId,
      String world,
      String sessionFile,
    )
    saveArchivistSessionFile,
    required Future<void> Function(String providerId, String modelId)
    onSyncModelToProject,
    required Future<void> Function(String effort) onSyncEffortToProject,
  }) : _storage = storage,
       _archivistService = archivistService,
       _textAgentStore = textAgentStore,
       _runtimePaths = runtimePaths,
       _sessionStarter = sessionStarter,
       _readProject = readProject,
       _resolveArchivistModel = resolveArchivistModel,
       _saveArchivistSessionFile = saveArchivistSessionFile,
       _onSyncModelToProject = onSyncModelToProject,
       _onSyncEffortToProject = onSyncEffortToProject {
    _sessionUpdatesSub = _archivistService.sessionUpdates.listen((key) {
      final tgt = _target;
      if (_disposed || tgt == null) return;
      if (_archivistService.lockKey(tgt.projectId, tgt.world) != key) return;
      if (!tgt.isReadOnlyAudit) {
        unawaited(reloadCurrentSession());
      }
    });
  }

  final WritingStudioService _storage;
  final WritingArchivistService _archivistService;
  final AgentWorkspaceStore _textAgentStore;
  final NaiAgentRuntimePaths _runtimePaths;
  final NaiAgentSessionStarter _sessionStarter;
  final WritingProjectEntry? Function(String projectId) _readProject;
  final (String providerId, String modelId, String? effort) Function(
    WritingProjectEntry project,
  )
  _resolveArchivistModel;
  final Future<void> Function(
    String projectId,
    String world,
    String sessionFile,
  )
  _saveArchivistSessionFile;
  final Future<void> Function(String providerId, String modelId)
  _onSyncModelToProject;
  final Future<void> Function(String effort) _onSyncEffortToProject;

  StreamSubscription<String>? _sessionUpdatesSub;
  WritingArchivistTarget? _target;
  AgentChatRuntime? _runtime;
  String _providerId = '';
  String _modelId = '';
  String? _reasoningEffort;
  String? _clientConfigKey;
  Timer? _streamNotifyTimer;
  var _disposed = false;
  var _openingGeneration = 0;

  WritingArchivistTarget? get target => _target;
  AgentChatRuntime? get runtime => _runtime;
  String get providerId => _providerId;
  String get modelId => _modelId;
  String? get reasoningEffort => _reasoningEffort;

  AgentWorkspaceStore? _panelStore;
  AgentSettings panelPermission = const AgentSettings();
  Future<bool> updatePanelPermission({String? mode, bool? warned}) async {
    final store = _panelStore;
    final rt = _runtime;
    if (_disposed || store == null || rt == null || rt.starting) return false;
    final saved = await store.patchSettings({
      if (mode != null) 'permissionMode': mode,
      if (warned != null) 'bypassWarned': warned,
    });
    if (_disposed || rt != _runtime || store != _panelStore) return false;
    panelPermission = saved;
    if (mode != null) {
      final client = rt.client;
      if (client != null && !client.isClosed) {
        try {
          await client.setPermissionMode(saved.permissionMode);
          if (saved.permissionMode == 'readonly' && rt.running) await stop();
        } on Object {
          await client.close();
          _notifyNow();
          rethrow;
        }
      }
    }
    _notifyNow();
    return true;
  }

  void _notifyNow() {
    _streamNotifyTimer?.cancel();
    _streamNotifyTimer = null;
    if (!_disposed) notifyListeners();
  }

  void _notifyCoalesced() {
    if (_disposed) return;
    _streamNotifyTimer ??= Timer(const Duration(milliseconds: 90), _notifyNow);
  }

  /// 打开指定书目/世界（或只读并发体检分片）的资料员会话，并在 `.jsonl` 存在时自动加载历史。
  Future<void> openTarget(WritingArchivistTarget nextTarget) async {
    if (_disposed) return;
    final project = _readProject(nextTarget.projectId);
    final existingSession = _resolveExistingSessionPath(project, nextTarget);
    final resolvedModel = project != null
        ? _resolveArchivistModel(project)
        : ('', '', null);

    final sameTarget = _target == nextTarget && _runtime != null;
    if (sameTarget) {
      final modelChanged =
          resolvedModel.$1 != _providerId ||
          resolvedModel.$2 != _modelId ||
          resolvedModel.$3 != _reasoningEffort;
      if (modelChanged) {
        _providerId = resolvedModel.$1;
        _modelId = resolvedModel.$2;
        _reasoningEffort = resolvedModel.$3;
        if (_runtime?.running != true) {
          await _closeClientOnly();
        }
      }
      final rt = _runtime!;
      final sessionChanged =
          existingSession != null &&
          existingSession.isNotEmpty &&
          (rt.chat.sessionFile != existingSession || rt.client == null);
      if ((sessionChanged || modelChanged) && !rt.running) {
        await reloadCurrentSession();
        return;
      }
      _notifyNow();
      return;
    }

    final gen = ++_openingGeneration;
    await _closeClientOnly();
    if (_disposed || gen != _openingGeneration) return;

    final panelStore = _textAgentStore.panelScope(
      'archivist',
      nextTarget.projectId,
    );
    final panelSettings = await panelStore.readSettings();
    if (_disposed || gen != _openingGeneration) return;
    _panelStore = panelStore;
    panelPermission = panelSettings;
    _target = nextTarget;
    _providerId = resolvedModel.$1;
    _modelId = resolvedModel.$2;
    _reasoningEffort = resolvedModel.$3;

    final workspace = AgentWorkspace(
      id: 'writing_archivist_${nextTarget.projectId}',
      name: nextTarget.world.isEmpty
          ? nextTarget.projectName
          : '${nextTarget.projectName} · ${nextTarget.world}',
      directory: Directory(nextTarget.rootPath),
      createdAt: project?.createdAt ?? DateTime.now(),
    );
    final chat = AgentChat(
      id: nextTarget.isReadOnlyAudit
          ? nextTarget.auditSessionId!
          : 'archivist_${nextTarget.projectId}_${project?.worldBucketKey(nextTarget.world) ?? 'main'}',
      workspaceId: workspace.id,
      title: nextTarget.isReadOnlyAudit
          ? '体检 · ${nextTarget.auditTitle ?? '只读分片'}'
          : '常驻资料员 · ${nextTarget.world.isEmpty ? nextTarget.projectName : nextTarget.world}',
      createdAt: project?.createdAt ?? DateTime.now(),
      lastActivityAt: project?.updatedAt,
      sessionFile: existingSession,
    );
    final rt = AgentChatRuntime(workspace, chat, const AgentComposerState());
    _runtime = rt;
    _notifyNow();

    if (existingSession != null &&
        existingSession.isNotEmpty &&
        _providerId.isNotEmpty &&
        _modelId.isNotEmpty &&
        await File(existingSession).exists()) {
      if (_disposed || gen != _openingGeneration) return;
      try {
        await _ensureClient(rt);
      } catch (e) {
        if (!_disposed && identical(_runtime, rt)) {
          rt.error = e.toString();
          rt.starting = false;
          _notifyNow();
        }
      }
    }
  }

  /// 主笔委托资料员写入同一 `.jsonl` 后，热重载右侧面板对话流与真实上下文统计。
  Future<void> reloadCurrentSession() async {
    final tgt = _target;
    final rt = _runtime;
    if (_disposed || tgt == null || rt == null || rt.running) return;
    final project = _readProject(tgt.projectId);
    final latestPath = _resolveExistingSessionPath(project, tgt);
    if (latestPath == null || latestPath.isEmpty) {
      // 会话被用户手工重置：清空当前视图与子进程
      await _closeClientOnly();
      if (_disposed || !identical(_runtime, rt)) return;
      rt.chat = AgentChat(
        id: rt.chat.id,
        workspaceId: rt.chat.workspaceId,
        title: rt.chat.title,
        createdAt: rt.chat.createdAt,
        lastActivityAt: DateTime.now(),
      );
      rt.historyMessages = const [];
      rt.messages = const [];
      rt.entries = const [];
      rt.userEntries = const [];
      rt.tools.clear();
      rt.context = const {};
      rt.stats = const {};
      rt.error = null;
      rt.uiRevision++;
      _notifyNow();
      return;
    }
    if (_providerId.isEmpty ||
        _modelId.isEmpty ||
        !await File(latestPath).exists()) {
      return;
    }
    final gen = ++_openingGeneration;
    await _closeClientOnly();
    if (_disposed || gen != _openingGeneration || !identical(_runtime, rt)) {
      return;
    }
    rt.chat = rt.chat.copyWith(sessionFile: latestPath);
    try {
      await _ensureClient(rt);
    } catch (e) {
      if (!_disposed && identical(_runtime, rt)) {
        rt.error = e.toString();
        rt.starting = false;
        _notifyNow();
      }
    }
  }

  String? _resolveExistingSessionPath(
    WritingProjectEntry? project,
    WritingArchivistTarget tgt,
  ) {
    if (tgt.isReadOnlyAudit) {
      final direct = tgt.auditSessionFile?.trim() ?? '';
      if (direct.isNotEmpty) return direct;
      final meta = project?.auditSessions
          .where((s) => s.id == tgt.auditSessionId)
          .firstOrNull;
      final p = meta?.sessionFile.trim() ?? '';
      return p.isEmpty ? null : p;
    }
    final path = project?.archivistSessionFor(tgt.world)?.trim() ?? '';
    return path.isEmpty ? null : path;
  }

  Future<void> closeSession() async {
    _openingGeneration++;
    await _closeClientOnly();
    _target = null;
    _runtime = null;
    _notifyNow();
  }

  void updateComposerDraft(String text) {
    final rt = _runtime;
    if (rt == null || rt.composer.text == text) return;
    final prev = rt.composer.text;
    rt.composer = AgentComposerState(
      text: text,
      attachments: rt.composer.attachments,
      pending: rt.composer.pending,
      interrupted: rt.composer.interrupted,
    );
    if (prev.trim().isEmpty != text.trim().isEmpty ||
        prev.isEmpty != text.isEmpty) {
      _notifyNow();
    }
  }

  Future<bool> selectModel(String providerId, String modelId) async {
    if (_providerId == providerId && _modelId == modelId) return true;
    _providerId = providerId;
    _modelId = modelId;
    if (_runtime != null && !_runtime!.running) {
      await _closeClientOnly();
    }
    await _onSyncModelToProject(providerId, modelId);
    _notifyNow();
    return true;
  }

  Future<bool> selectThinking(String? effort) async {
    if (_reasoningEffort == effort) return true;
    _reasoningEffort = effort;
    if (effort != null && effort.isNotEmpty) {
      await _onSyncEffortToProject(effort);
    }
    final client = _runtime?.client;
    if (client != null && !client.isClosed && _runtime?.running != true) {
      try {
        final piLevel = (effort == null || effort == 'none' || effort == 'off')
            ? 'off'
            : effort;
        await client.updateSettings(thinkingLevel: piLevel);
      } catch (_) {
        await _closeClientOnly();
      }
    }
    _notifyNow();
    return true;
  }

  Future<bool> compact() async {
    final rt = _runtime;
    final tgt = _target;
    if (rt == null || tgt == null || rt.running || rt.starting) return false;
    rt.compacting = true;
    rt.retryProgress = null;
    rt.uiRevision++;
    _notifyNow();
    try {
      final client = await _ensureClient(rt);
      final res = await client.compact();
      if (_disposed || !identical(_runtime, rt)) return false;
      _applyState(rt, res);
      return true;
    } catch (e) {
      if (!_disposed && identical(_runtime, rt)) {
        rt.error = e.toString();
      }
      return false;
    } finally {
      if (!_disposed && identical(_runtime, rt)) {
        rt.compacting = false;
        rt.retryProgress = null;
        rt.uiRevision++;
        _notifyNow();
      }
    }
  }

  Future<bool> send({String? overrideText, bool steer = false}) async {
    final rt = _runtime;
    final tgt = _target;
    if (rt == null || tgt == null) return false;
    final rawText = (overrideText ?? rt.composer.text).trim();
    if (rawText.isEmpty) return false;
    if (_providerId.isEmpty || _modelId.isEmpty) {
      rt.error = '尚未为资料员配置可用的第三方模型，请在顶部编排器中选择资料员模型。';
      _notifyNow();
      return false;
    }

    if (overrideText == null) {
      rt.composer = const AgentComposerState();
    }
    rt.error = null;
    rt.running = true;
    rt.uiRevision++;
    _notifyNow();

    Future<bool> executeSend() async {
      try {
        final client = await _ensureClient(rt);
        if (_disposed || !identical(_runtime, rt)) return false;
        final response = await client.prompt(rawText, steer: steer);
        if (_disposed || !identical(_runtime, rt)) return false;
        _applyState(rt, response);
        await _persistSessionFileIfNeeded(
          tgt,
          response['sessionFile'] as String?,
        );
        final assistantErr = response['lastAssistantError'];
        if (assistantErr is Map && assistantErr['errorMessage'] is String) {
          final msg = (assistantErr['errorMessage'] as String).trim();
          if (msg.isNotEmpty) rt.error = msg;
        }
        return true;
      } catch (e) {
        if (!_disposed && identical(_runtime, rt)) {
          rt.error = e.toString();
        }
        return false;
      } finally {
        if (!_disposed && identical(_runtime, rt)) {
          rt.running = false;
          rt.starting = false;
          rt.uiRevision++;
          _notifyNow();
        }
      }
    }

    return tgt.isReadOnlyAudit
        ? executeSend()
        : _archivistService.runExclusive(tgt.projectId, tgt.world, executeSend);
  }

  Future<bool> resendFrom(String entryId, String text) async {
    final rt = _runtime;
    final tgt = _target;
    final cleaned = text.trim();
    if (rt == null ||
        tgt == null ||
        rt.running ||
        rt.starting ||
        cleaned.isEmpty) {
      return false;
    }
    if (_providerId.isEmpty || _modelId.isEmpty) {
      rt.error = '尚未为资料员配置可用的第三方模型。';
      _notifyNow();
      return false;
    }

    rt.error = null;
    rt.running = true;
    rt.uiRevision++;
    _notifyNow();

    Future<bool> executeResend() async {
      try {
        final client = await _ensureClient(rt);
        if (_disposed || !identical(_runtime, rt)) return false;
        if (entryId.trim().isNotEmpty) {
          final nav = await client.navigate(entryId.trim());
          if (_disposed || !identical(_runtime, rt)) return false;
          _applyState(rt, nav);
          if (nav['cancelled'] == true) return false;
        }
        final response = await client.prompt(cleaned, steer: false);
        if (_disposed || !identical(_runtime, rt)) return false;
        _applyState(rt, response);
        await _persistSessionFileIfNeeded(
          tgt,
          response['sessionFile'] as String?,
        );
        final assistantErr = response['lastAssistantError'];
        if (assistantErr is Map && assistantErr['errorMessage'] is String) {
          final msg = (assistantErr['errorMessage'] as String).trim();
          if (msg.isNotEmpty) rt.error = msg;
        }
        return true;
      } catch (e) {
        if (!_disposed && identical(_runtime, rt)) {
          rt.error = e.toString();
        }
        return false;
      } finally {
        if (!_disposed && identical(_runtime, rt)) {
          rt.running = false;
          rt.starting = false;
          rt.uiRevision++;
          _notifyNow();
        }
      }
    }

    return tgt.isReadOnlyAudit
        ? executeResend()
        : _archivistService.runExclusive(
            tgt.projectId,
            tgt.world,
            executeResend,
          );
  }

  Future<bool> retryFromBreakpoint({
    String? entryId,
    String? fallbackText,
  }) async {
    final rt = _runtime;
    final tgt = _target;
    if (rt == null || tgt == null || rt.running || rt.starting) return false;
    rt.error = null;
    rt.running = true;
    rt.uiRevision++;
    _notifyNow();

    String? fallbackReason;
    Future<bool> executeResume() async {
      try {
        final client = await _ensureClient(rt);
        if (_disposed || !identical(_runtime, rt)) return false;
        final response = await client.resume();
        if (_disposed || !identical(_runtime, rt)) return false;
        _applyState(rt, response);
        await _persistSessionFileIfNeeded(
          tgt,
          response['sessionFile'] as String?,
        );
        final assistantErr = response['lastAssistantError'];
        if (assistantErr is Map && assistantErr['errorMessage'] is String) {
          final msg = (assistantErr['errorMessage'] as String).trim();
          if (msg.isNotEmpty) rt.error = msg;
        }
        if (response['resumed'] == true) return true;
        fallbackReason = response['reason'] as String?;
        return false;
      } catch (e) {
        if (!_disposed && identical(_runtime, rt)) {
          rt.error = e.toString();
        }
        return false;
      } finally {
        if (!_disposed && identical(_runtime, rt)) {
          rt.running = false;
          rt.starting = false;
          rt.uiRevision++;
          _notifyNow();
        }
      }
    }

    final resumed = tgt.isReadOnlyAudit
        ? await executeResume()
        : await _archivistService.runExclusive(
            tgt.projectId,
            tgt.world,
            executeResume,
          );
    if (resumed) return true;
    if (fallbackReason == 'empty_branch' || fallbackReason == 'no_user_turn') {
      return regenerate(entryId: entryId, fallbackText: fallbackText);
    }
    return false;
  }

  Future<bool> regenerate({String? entryId, String? fallbackText}) async {
    final rt = _runtime;
    if (rt == null || rt.running || rt.starting) return false;
    var targetEntryId = entryId?.trim();
    var targetText = (fallbackText ?? '').trim();
    if (targetEntryId != null &&
        targetEntryId.isNotEmpty &&
        targetText.isEmpty) {
      final msg = rt.userMessageForEntry(targetEntryId);
      if (msg != null) targetText = _extractUserMessageText(msg).trim();
    }
    if (targetText.isEmpty || targetEntryId == null || targetEntryId.isEmpty) {
      final lastUser = rt.displayMessages
          .where((m) => m['role'] == 'user')
          .lastOrNull;
      if (lastUser != null) {
        if (targetText.isEmpty) {
          targetText = _extractUserMessageText(lastUser).trim();
        }
        if (targetEntryId == null || targetEntryId.isEmpty) {
          targetEntryId = rt.userEntryIdsByTimestamp[lastUser['timestamp']];
        }
      }
    }
    if (targetText.isEmpty) return false;
    return resendFrom(targetEntryId ?? '', targetText);
  }

  static String _extractUserMessageText(Map<String, dynamic> message) {
    final content = message['content'];
    if (content is String) return content;
    if (content is List) {
      return content
          .whereType<Map>()
          .where((part) => part['type'] == 'text' && part['text'] is String)
          .map((part) => part['text'] as String)
          .join('\n');
    }
    return '';
  }

  Future<void> retryNow(int waitId) async {
    final rt = _runtime;
    final progress = rt?.retryProgress;
    if (rt == null ||
        (!rt.running && !rt.compacting) ||
        progress?.waitId != waitId) {
      return;
    }
    rt.retryProgress = (
      attempt: progress!.attempt,
      limit: progress.limit,
      waitId: null,
    );
    rt.uiRevision++;
    _notifyNow();
    await rt.client?.retryNow(waitId);
  }

  Future<bool> stop() async {
    final rt = _runtime;
    final client = rt?.client;
    if (client == null || client.isClosed) return false;
    if (rt?.retryProgress != null) {
      rt!.retryProgress = null;
      rt.uiRevision++;
      _notifyNow();
    }
    try {
      await client.abort();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> refreshUsage() async {
    final rt = _runtime;
    final client = rt?.client;
    if (rt == null || client == null || client.isClosed) return;
    try {
      final snapshot = await client.state();
      if (_disposed || !identical(_runtime, rt)) return;
      _applyState(rt, snapshot);
      _notifyNow();
    } catch (_) {}
  }

  Future<PiHostClient> _ensureClient(AgentChatRuntime rt) async {
    final tgt = _target!;
    final project = _readProject(tgt.projectId);
    if (project == null) {
      throw StateError('写作项目已不存在。');
    }

    final readOnly =
        tgt.isReadOnlyAudit ||
        project.agentReadOnly ||
        panelPermission.permissionMode == 'readonly';
    final configKey =
        '${tgt.projectId}:${tgt.world}:${tgt.auditSessionId ?? ''}:$readOnly:$_providerId:$_modelId:${_reasoningEffort ?? ''}';
    if (rt.client != null &&
        !rt.client!.isClosed &&
        _clientConfigKey == configKey) {
      return rt.client!;
    }

    await _closeClientOnly();
    rt.starting = true;
    rt.uiRevision++;
    _notifyNow();

    try {
      await _runtimePaths.check();
      final sessionsDir = _storage.projectSessionDir(project.id);
      await sessionsDir.create(recursive: true);
      final textSettings = await _textAgentStore.readSettings();
      final snap = await _storage.inspectWorkspace(project, world: tgt.world);
      final indexRel = snap.indexTarget;

      File? resumeFile;
      final prevPath =
          _resolveExistingSessionPath(project, tgt) ?? rt.chat.sessionFile;
      if (prevPath != null && prevPath.trim().isNotEmpty) {
        final f = File(prevPath.trim());
        if (await f.exists()) resumeFile = f;
      }

      final systemPrompt = WritingArchivistService.buildArchivistSystemPrompt(
        project: project,
        world: snap.activeWorld,
        indexRelativePath: indexRel,
        readOnlyAudit: tgt.isReadOnlyAudit,
      );

      final client = await _sessionStarter(
        providerId: _providerId,
        modelId: _modelId,
        workspaceId: 'writing_archivist_${project.id}',
        chatId: rt.chat.id,
        workspace: Directory(project.rootPath),
        data: _textAgentStore.root,
        sessionDirectory: sessionsDir,
        sessionFile: resumeFile,
        sessionName: rt.chat.title,
        reasoningEffort: _reasoningEffort == 'off' ? 'none' : _reasoningEffort,
        permissionMode: readOnly ? 'readonly' : panelPermission.permissionMode,
        cacheWarming: textSettings.cacheWarming,
        nextSuggestion: false,
        autoCompactionEnabled: true,
        agentProfile: readOnly ? 'novel_archivist_readonly' : 'novel_archivist',
        executeDomainTool: (name, params, toolCancel) async {
          toolCancel.check();
          final latest = _readProject(project.id);
          if (latest == null) throw StateError('写作项目已不存在。');
          return writingToolResult(
            _archivistService.executeArchivistTool(
              project: latest,
              defaultWorld: snap.activeWorld,
              toolName: name,
              params: params,
              readOnly:
                  tgt.isReadOnlyAudit ||
                  latest.agentReadOnly ||
                  panelPermission.permissionMode == 'readonly',
            ),
          );
        },
        domainToolNames: const [],
        extraToolNames: const [],
        nodeExecutable: _runtimePaths.node,
        hostScript: _runtimePaths.host,
        systemPrompt: systemPrompt,
        extensionPaths: const [],
        packages: const {},
        prompts: const {},
        skills: const {},
        mcp: const {'mcpServers': {}, 'builtinEnabled': false},
      );

      if (_disposed || !identical(_runtime, rt)) {
        await client.close();
        throw StateError('资料员会话在启动期间已切换。');
      }

      rt.client = client;
      _clientConfigKey = configKey;
      final initSession = (client.initialState['sessionFile'] as String?)
          ?.trim();
      if (initSession != null && initSession.isNotEmpty) {
        rt.chat = rt.chat.copyWith(sessionFile: initSession);
        await _persistSessionFileIfNeeded(tgt, initSession);
      }
      _applyState(rt, client.initialState);
      final meter = _storage.history.meter(
        Creator.archivist,
        bookId(project.id, snap.activeWorld),
      );
      rt.subscription = client.events.listen((envelope) {
        meter(envelope);
        _onEvent(rt, envelope);
      });
      return client;
    } finally {
      if (!_disposed && identical(_runtime, rt)) {
        rt.starting = false;
        rt.uiRevision++;
        _notifyNow();
      }
    }
  }

  Future<void> _persistSessionFileIfNeeded(
    WritingArchivistTarget tgt,
    String? sessionFile,
  ) async {
    if (tgt.isReadOnlyAudit) return;
    final cleaned = sessionFile?.trim() ?? '';
    if (cleaned.isEmpty) return;
    final project = _readProject(tgt.projectId);
    if (project == null || project.archivistSessionFor(tgt.world) == cleaned) {
      return;
    }
    await _saveArchivistSessionFile(project.id, tgt.world, cleaned);
  }

  void _applyState(AgentChatRuntime rt, Map<String, dynamic> state) {
    final rawHistory = state['historyMessages'];
    if (rawHistory is List) {
      rt.historyMessages = [
        for (final item in rawHistory)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    }
    if (state['historyOffset'] is num) {
      rt.historyOffset = (state['historyOffset'] as num).toInt();
    }
    if (state['historyUserOffset'] is num) {
      rt.historyUserOffset = (state['historyUserOffset'] as num).toInt();
    }
    if (state.containsKey('historyCursor')) {
      rt.historyCursor = state['historyCursor'] as String?;
    }
    final rawMessages = state['messages'];
    if (rawMessages is List) {
      rt.messages = [
        for (final item in rawMessages)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    }
    final rawEntries = state['entries'];
    if (rawEntries is List) {
      rt.entries = [
        for (final item in rawEntries)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    }
    final rawUserEntries = state['userMessages'];
    if (rawUserEntries is List) {
      rt.userEntries = [
        for (final item in rawUserEntries)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    }
    if (state['stats'] is Map) {
      rt.stats = Map<String, dynamic>.from(state['stats'] as Map);
    }
    if (state['context'] is Map) {
      rt.context = Map<String, dynamic>.from(state['context'] as Map);
    }
    if (state['cacheWarming'] is Map) {
      rt.cacheWarming = Map<String, dynamic>.from(state['cacheWarming'] as Map);
    }
    rt.uiRevision++;
  }

  static Object _messageKey(Map<String, dynamic> m) =>
      (m['role'], m['timestamp'], m['toolCallId']);

  void _onEvent(AgentChatRuntime rt, Map<String, dynamic> envelope) {
    if (_disposed || !identical(_runtime, rt)) return;
    rt.recordActivityEvent(envelope);
    rt.uiRevision++;
    if (envelope['type'] == 'usage') {
      if (envelope['stats'] is Map) {
        rt.stats = Map<String, dynamic>.from(envelope['stats'] as Map);
      }
      if (envelope['context'] is Map) {
        rt.context = Map<String, dynamic>.from(envelope['context'] as Map);
      }
      if (envelope['cacheWarming'] is Map) {
        rt.cacheWarming = Map<String, dynamic>.from(
          envelope['cacheWarming'] as Map,
        );
      }
    }
    if (envelope['waitingForSlot'] case final bool waiting) {
      rt.waitingForSlot = waiting;
    }
    if (envelope['type'] == 'resume_started') {
      _applyState(rt, envelope);
      _notifyNow();
      return;
    }
    if (envelope['type'] == 'closed') {
      rt.running = false;
      rt.waitingForSlot = false;
      _notifyNow();
      return;
    }
    final event = envelope['event'] as Map?;
    if (event != null) {
      rt.recordRetryEvent(event);
      final type = event['type'];
      if (type == 'message_start' && event['message'] is Map) {
        final msg = Map<String, dynamic>.from(event['message'] as Map);
        rt.messages = [...rt.messages, msg];
      } else if ((type == 'message_update' || type == 'message_end') &&
          event['message'] is Map) {
        final msg = Map<String, dynamic>.from(event['message'] as Map);
        final key = _messageKey(msg);
        final idx = rt.messages.lastIndexWhere((m) => _messageKey(m) == key);
        if (idx >= 0) {
          rt.messages = [
            for (var i = 0; i < rt.messages.length; i++)
              i == idx ? msg : rt.messages[i],
          ];
        } else {
          rt.messages = [...rt.messages, msg];
        }
      } else if ((type == 'tool_execution_start' ||
              type == 'tool_execution_update' ||
              type == 'tool_execution_end') &&
          event['toolCallId'] is String) {
        final id = event['toolCallId'] as String;
        rt.tools[id] = {...?rt.tools[id], ...Map<String, dynamic>.from(event)};
      }
    }

    final delta = event?['assistantMessageEvent'] as Map?;
    if (event?['type'] == 'message_update' &&
        const {
          'thinking_delta',
          'text_delta',
          'toolcall_delta',
        }.contains(delta?['type'])) {
      _notifyCoalesced();
    } else {
      _notifyNow();
    }
  }

  Future<void> _closeClientOnly() async {
    final rt = _runtime;
    _clientConfigKey = null;
    if (rt == null) return;
    final sub = rt.subscription;
    rt.subscription = null;
    await sub?.cancel();
    final client = rt.client;
    rt.client = null;
    if (client != null && !client.isClosed) {
      await client.close();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _streamNotifyTimer?.cancel();
    unawaited(_sessionUpdatesSub?.cancel());
    unawaited(_closeClientOnly());
    super.dispose();
  }
}

WritingArchivistTarget? _buildArchivistTargetFromState(WritingStudioState s) {
  final project = s.activeProject;
  if (project == null || !project.archivistEnabled) return null;
  final world = s.activeWorld;
  final auditId = s.activeAuditSessionId;
  WritingAuditSessionMeta? audit;
  if (auditId != null && auditId.isNotEmpty) {
    audit = project.auditSessions
        .where((item) => item.id == auditId)
        .firstOrNull;
  }
  return WritingArchivistTarget(
    projectId: project.id,
    projectName: project.name,
    world: world,
    rootPath: project.rootPath,
    auditSessionId: audit?.id,
    auditTitle: audit?.title,
    auditSessionFile: audit?.sessionFile,
  );
}

/// 写作工坊右侧常驻资料员会话控制器 Provider（自动随当前书目/世界/只读分片同步）。
final writingArchivistSessionProvider =
    ChangeNotifierProvider<WritingArchivistSessionController>((ref) {
      final ctrl = WritingArchivistSessionController(
        storage: ref.read(writingStudioServiceProvider),
        archivistService: ref.read(writingArchivistServiceProvider),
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
        onSyncModelToProject: (providerId, modelId) => ref
            .read(writingStudioControllerProvider.notifier)
            .setArchivistModel(providerId, modelId),
        onSyncEffortToProject: (effort) => ref
            .read(writingStudioControllerProvider.notifier)
            .setArchivistEffort(effort),
      );

      final initialTarget = _buildArchivistTargetFromState(
        ref.read(writingStudioControllerProvider),
      );
      if (initialTarget != null) {
        unawaited(ctrl.openTarget(initialTarget));
      }

      ref.listen<WritingStudioState>(writingStudioControllerProvider, (
        prev,
        next,
      ) {
        final nextTarget = _buildArchivistTargetFromState(next);
        if (nextTarget == null) {
          unawaited(ctrl.closeSession());
        } else {
          unawaited(ctrl.openTarget(nextTarget));
        }
      });

      return ctrl;
    });
