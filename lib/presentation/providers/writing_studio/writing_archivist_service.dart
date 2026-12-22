import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/models/creation_statistics.dart';
import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../../../data/services/nai_agent/agent_workspace_store.dart';
import '../../../data/services/writing_studio_service.dart';
import '../nai_agent/nai_agent_session_provider.dart';
import '../nai_agent/nai_agent_workspace_provider.dart';
import 'writing_tool_result.dart';

/// 写作工坊「常驻资料员（图书馆档案官）」子代理服务：
/// - 每部书/世界持久化 1 个独立隔离的 Pi `novel_archivist` 会话（开启自动压缩），
///   主笔通过 `novel_archivist(message)` 与其持续沟通，右侧 `AgentPanel` 直接挂载同一会话；
/// - 文件工具只允许写入授权索引，命令须单独确认。索引位于 `资料/`；
/// - 同一本书的索引写入经由 `runExclusive` 串行锁防撞；大规模并发体检使用完全只读的
///   `novel_archivist_readonly` 并发池，隔离承受上下文腐烂并汇总精确行号位置清单。
class WritingArchivistService {
  WritingArchivistService({
    required WritingStudioService storage,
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
    required Future<void> Function(
      String projectId,
      WritingAuditSessionMeta meta,
    )
    recordAuditSession,
    required void Function() onWorkspaceFilesMutated,
    bool Function()? isAlive,
  }) : _storage = storage,
       _textAgentStore = textAgentStore,
       _runtimePaths = runtimePaths,
       _sessionStarter = sessionStarter,
       _readProject = readProject,
       _resolveArchivistModel = resolveArchivistModel,
       _saveArchivistSessionFile = saveArchivistSessionFile,
       _recordAuditSession = recordAuditSession,
       _onWorkspaceFilesMutated = onWorkspaceFilesMutated,
       _isAlive = isAlive ?? _alwaysAlive;

  static bool _alwaysAlive() => true;
  static const _uuid = Uuid();

  final WritingStudioService _storage;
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
  final Future<void> Function(String projectId, WritingAuditSessionMeta meta)
  _recordAuditSession;
  final void Function() _onWorkspaceFilesMutated;
  final bool Function() _isAlive;

  final StreamController<String> _sessionUpdates =
      StreamController<String>.broadcast();
  final Map<String, Future<void>> _locks = {};

  /// 载荷格式：`<projectId>::<worldBucket>`，供右侧 `AgentPanel` 即时热重载历史记录。
  Stream<String> get sessionUpdates => _sessionUpdates.stream;

  String lockKey(String projectId, String world) =>
      '$projectId::${world.trim().isEmpty ? '__default__' : world.trim()}';

  /// 单文件/单书串行写锁，防止主笔委托与右侧资料员 1 对 1 对话同时写入同一 `.jsonl` 或 `资料/`。
  Future<T> runExclusive<T>(
    String projectId,
    String world,
    Future<T> Function() action,
  ) {
    final key = lockKey(projectId, world);
    final prev = _locks[key] ?? Future<void>.value();
    final completer = Completer<T>();
    final next = prev.catchError((Object _) {}).then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    late final Future<void> tail;
    tail = next.whenComplete(() {
      if (identical(_locks[key], tail)) {
        _locks.remove(key);
      }
    });
    _locks[key] = tail;
    return completer.future;
  }

  static String buildArchivistSystemPrompt({
    required WritingProjectEntry project,
    required String world,
    required String indexRelativePath,
    bool readOnlyAudit = false,
  }) {
    final task = readOnlyAudit
        ? '只读核查，列出疑点及原文依据。有矛盾时分别给出出处。无发现时说明已查范围。'
        : project.agentReadOnly
        ? '只读查证，不写入文件。'
        : '按需用 read 查阅。仅受托整理时用 write、edit 或 novel_index_patch 更新索引，改稿后重核出处。bash 须经作者确认，不得用于修改书稿。';
    return '''
你是${project.bookTitle(world)}的资料员。${world.isEmpty ? '当前为整个工作区，按书名指定 world，按明确路径定位索引。' : '主索引位于 $indexRelativePath。'}
以正文为准，区分已发生的事实、创作计划与各人物已知的信息。正文只读。
$task
简明回答，无法确认时如实说明。引用原文时附链接 [相对路径:起-止](相对路径:起-止)，单行也写起止行号。
$writingToolInstruction''';
  }

  /// 执行资料员工具调用（物理隔离写路径）。
  Future<Map<String, dynamic>> executeArchivistTool({
    required WritingProjectEntry project,
    required String defaultWorld,
    required String toolName,
    required Map<String, dynamic> params,
    required bool readOnly,
  }) async {
    final world = (params['world'] as String?)?.trim().isNotEmpty == true
        ? (params['world'] as String).trim()
        : defaultWorld;
    if (world.isEmpty &&
        (toolName == 'novel_toc' || toolName == 'novel_check')) {
      throw const NaiAgentToolError(
        'invalid_args',
        'Specify world by name from novel_status.',
      );
    }
    if (toolName == 'novel_index_write' || toolName == 'novel_index_patch') {
      if (readOnly || project.agentReadOnly) {
        throw NaiAgentToolError(
          'readonly_denied',
          readOnly ? '当前为只读并发体检子代理，禁止写入任何文件。' : currentL10n.writing_readOnly,
        );
      }
    }
    switch (toolName) {
      case 'novel_status':
        final text = await _storage.buildStatusText(project, world: world);
        return {'ok': true, 'text': text};
      case 'novel_toc':
        final text = await _storage.buildTocText(project, world: world);
        return {'ok': true, 'text': text};
      case 'novel_read_lines':
        final path = (params['path'] as String?)?.trim() ?? '';
        if (path.isEmpty) {
          throw const NaiAgentToolError('invalid_args', 'path is required');
        }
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
          'start_line': res.startLine,
          'end_line': res.endLine,
          'text': res.formatted,
        };
      case 'novel_search':
        final query = (params['query'] as String?)?.trim() ?? '';
        final scope = (params['scope'] as String?)?.trim() ?? 'all';
        final ctx = (params['context_lines'] as num?)?.toInt() ?? 0;
        final maxHits = (params['max_hits'] as num?)?.toInt() ?? 50;
        final fixed = params['fixed_string'] == true;
        final res = await _storage.searchFiles(
          project,
          query,
          world: world,
          scope: scope,
          contextLines: ctx,
          maxHits: maxHits,
          fixedString: fixed,
        );
        return {
          'ok': true,
          'hit_count': res.hitCount,
          'locations': [for (final hit in res.locations) hit.toReadArgs()],
          'truncated': res.truncated,
          'text': res.formatted,
        };
      case 'novel_check':
        final rep = await _storage.checkWorkspace(
          project,
          world: world,
          fix: false, // 资料员只查不改正文编码
        );
        return {
          'ok': rep.ok,
          'world': rep.world,
          'chapters': rep.chapterCount,
          'total_words': rep.totalWords,
          'note_chars': rep.noteChars,
          'note_limit': rep.noteLimit,
          'note_over_limit': rep.noteOverLimit,
          'issues': [
            for (final i in rep.issues)
              {'path': i.relativePath, 'message': i.message},
          ],
        };
      case 'novel_index_write':
        final path = (params['path'] as String?)?.trim() ?? '';
        final content = (params['content'] as String?) ?? '';
        final snap = await _storage.inspectWorkspace(project, world: world);
        final written = await _storage.writeTextFile(
          project,
          path,
          content,
          expectedContent: params['expected_content'] as String?,
          archivistOnly: true,
          allowedIndexPaths: snap.indexRelativePaths,
        );
        await _storage.ensureIndexNodeRegistered(project, written.relativePath);
        _onWorkspaceFilesMutated();
        return {
          'ok': true,
          'path': written.relativePath,
          'chars': written.chars,
          'lines': written.lines,
        };
      case 'novel_index_patch':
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
        final snap = await _storage.inspectWorkspace(project, world: world);
        // 先物理校验路径为允许写入的索引文件（正文严格只读）
        _storage.resolveSafeFile(
          project,
          path,
          archivistOnly: true,
          allowedIndexPaths: snap.indexRelativePaths,
        );
        final preview = await _storage.previewEditLines(
          project,
          path,
          startLine: start,
          endLine: end,
          replacement: replacement,
        );
        final written = await _storage.writeTextFile(
          project,
          path,
          preview.newContent,
          expectedContent: preview.oldContent,
          archivistOnly: true,
          allowedIndexPaths: snap.indexRelativePaths,
        );
        _onWorkspaceFilesMutated();
        return {
          'ok': true,
          'path': written.relativePath,
          'chars': written.chars,
          'lines': written.lines,
        };
      default:
        throw NaiAgentToolError(
          'unknown_tool',
          'Unknown archivist tool: $toolName',
        );
    }
  }

  /// 主笔通过 `novel_archivist(message)` 与常驻资料员保持持续沟通。
  Future<({String reply, List<WritingLocationRef> locations})> delegateMessage({
    required String projectId,
    required String world,
    required String message,
    required NaiAgentCancellation cancellation,
  }) => runExclusive(projectId, world, () async {
    cancellation.check();
    if (!_isAlive()) {
      throw const NaiAgentToolError('closed', 'Archivist service closed.');
    }
    final project = _readProject(projectId);
    if (project == null) {
      throw const NaiAgentToolError('project_not_found', '写作项目不存在。');
    }
    if (!project.archivistEnabled) {
      return (
        reply:
            '独立资料员当前已关闭（单主笔直管模式）。请直接使用 novel_search / novel_read_lines 查阅，并按需自行更新 资料/ 索引。',
        locations: const <WritingLocationRef>[],
      );
    }
    final (providerId, modelId, effort) = _resolveArchivistModel(project);
    if (providerId.isEmpty || modelId.isEmpty) {
      throw const NaiAgentToolError(
        'missing_model',
        '尚未为资料员配置可用的第三方模型，请在顶部编排器中选择资料员模型。',
      );
    }

    await _runtimePaths.check();
    final sessionsDir = _storage.projectSessionDir(project.id);
    await sessionsDir.create(recursive: true);
    final snap = await _storage.inspectWorkspace(project, world: world);
    final indexRel = snap.indexTarget;

    File? resumeFile;
    final prevPath =
        project.archivistSessionFor(snap.activeWorld)?.trim() ?? '';
    if (prevPath.isNotEmpty) {
      final candidate = File(prevPath);
      if (await candidate.exists()) resumeFile = candidate;
    }

    final textSettings = await _textAgentStore.readSettings();
    final systemPrompt = buildArchivistSystemPrompt(
      project: project,
      world: snap.activeWorld,
      indexRelativePath: indexRel,
    );

    String? resolvedSessionFile = resumeFile?.path;
    final client = await _sessionStarter(
      providerId: providerId,
      modelId: modelId,
      workspaceId: 'writing_archivist_${project.id}',
      chatId: 'arch_${project.id}_${project.worldBucketKey(snap.activeWorld)}',
      workspace: Directory(project.rootPath),
      data: _textAgentStore.root,
      sessionDirectory: sessionsDir,
      sessionFile: resumeFile,
      sessionName:
          '资料员 · ${snap.workspaceWide ? project.name : snap.activeWorld}',
      reasoningEffort: effort == 'off' ? 'none' : effort,
      permissionMode: 'auto',
      cacheWarming: textSettings.cacheWarming,
      nextSuggestion: false,
      autoCompactionEnabled: true,
      agentProfile: project.agentReadOnly
          ? 'novel_archivist_readonly'
          : 'novel_archivist',
      executeDomainTool: (name, params, _) async {
        cancellation.check();
        final current = _readProject(projectId);
        if (current == null) {
          throw const NaiAgentToolError('project_not_found', '写作项目不存在。');
        }
        return writingToolResult(
          executeArchivistTool(
            project: current,
            defaultWorld: snap.activeWorld,
            toolName: name,
            params: params,
            readOnly: false,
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

    final initSession = (client.initialState['sessionFile'] as String?)?.trim();
    if (initSession != null && initSession.isNotEmpty) {
      resolvedSessionFile = initSession;
      if (prevPath != initSession) {
        await _saveArchivistSessionFile(
          project.id,
          snap.activeWorld,
          initSession,
        );
      }
    }

    final usageSub = client.events.listen(
      _storage.history.meter(
        Creator.archivist,
        bookId(project.id, snap.activeWorld),
      ),
    );
    final cancelSub = Stream.periodic(const Duration(milliseconds: 250)).listen(
      (_) {
        if (cancellation.isCancelled) {
          unawaited(client.abort().catchError((Object _) {}));
        }
      },
    );

    var wrote = false;
    try {
      final treePrefix =
          resumeFile == null && snap.workspaceTreeMapText.isNotEmpty
          ? '${snap.workspaceTreeMapText}\n\n'
          : '';
      final response = await client.prompt('$treePrefix【主笔委托】\n$message');
      wrote = true;
      final finalSession =
          (response['sessionFile'] as String?)?.trim() ?? resolvedSessionFile;
      if (finalSession != null &&
          finalSession.isNotEmpty &&
          finalSession != prevPath) {
        await _saveArchivistSessionFile(
          project.id,
          snap.activeWorld,
          finalSession,
        );
      }
      final assistantErr = response['lastAssistantError'];
      if (assistantErr is Map && assistantErr['errorMessage'] is String) {
        final errMsg = (assistantErr['errorMessage'] as String).trim();
        if (errMsg.isNotEmpty) {
          throw NaiAgentToolError('archivist_error', errMsg);
        }
      }
      final reply = extractLastAssistantText(response);
      final locs = WritingStudioService.extractLocationsFromText(
        reply,
        chapters: snap.chapters,
      );
      return (reply: reply.isEmpty ? '资料员已完成核查。' : reply, locations: locs);
    } finally {
      await cancelSub.cancel();
      await usageSub.cancel();
      if (!client.isClosed) {
        await client.close();
      }
      if (wrote && !_sessionUpdates.isClosed) {
        _sessionUpdates.add(lockKey(project.id, snap.activeWorld));
      }
    }
  });

  /// 大规模只读并发一致性体检：同时拉起多路 `novel_archivist_readonly` 分片检查，互不阻塞且零写冲突。
  Future<List<WritingAuditSessionMeta>> runParallelReadOnlyAudit({
    required String projectId,
    required String world,
    required List<({String title, String scopeLabel, String instruction})>
    tasks,
    required NaiAgentCancellation cancellation,
  }) async {
    final project = _readProject(projectId);
    if (project == null) {
      throw const NaiAgentToolError('project_not_found', '写作项目不存在。');
    }
    final (providerId, modelId, effort) = _resolveArchivistModel(project);
    if (providerId.isEmpty || modelId.isEmpty) {
      throw const NaiAgentToolError(
        'missing_model',
        '请先在顶部编排器中为资料员或主笔选择可用的第三方模型。',
      );
    }
    await _runtimePaths.check();
    final snap = await _storage.inspectWorkspace(project, world: world);
    final sessionsDir = _storage.projectSessionDir(project.id);
    await sessionsDir.create(recursive: true);
    final textSettings = await _textAgentStore.readSettings();
    final indexRel = snap.indexTarget;

    final futures = tasks.map((task) async {
      cancellation.check();
      final shardId = 'audit_${_uuid.v4().substring(0, 8)}';
      final systemPrompt = buildArchivistSystemPrompt(
        project: project,
        world: snap.activeWorld,
        indexRelativePath: indexRel,
        readOnlyAudit: true,
      );
      final client = await _sessionStarter(
        providerId: providerId,
        modelId: modelId,
        workspaceId: 'writing_audit_${project.id}_$shardId',
        chatId: shardId,
        workspace: Directory(project.rootPath),
        data: _textAgentStore.root,
        sessionDirectory: sessionsDir,
        sessionName: '体检 · ${task.title}',
        reasoningEffort: effort,
        permissionMode: 'auto',
        cacheWarming: textSettings.cacheWarming,
        nextSuggestion: false,
        autoCompactionEnabled: true,
        agentProfile: 'novel_archivist_readonly',
        executeDomainTool: (name, params, _) async {
          cancellation.check();
          return writingToolResult(
            executeArchivistTool(
              project: project,
              defaultWorld: snap.activeWorld,
              toolName: name,
              params: params,
              readOnly: true,
            ),
          );
        },
        domainToolNames: const [],
        extraToolNames: const [],
        executeExtraTool: (_, _, _) async => const {'ok': false},
        nodeExecutable: _runtimePaths.node,
        hostScript: _runtimePaths.host,
        systemPrompt: systemPrompt,
        extensionPaths: const [],
        packages: const {},
        prompts: const {},
        skills: const {},
        mcp: const {'mcpServers': {}, 'builtinEnabled': false},
      );
      final usageSub = client.events.listen(
        _storage.history.meter(
          Creator.archivist,
          bookId(project.id, snap.activeWorld),
        ),
      );
      unawaited(
        cancellation.whenCancelled.then((_) {
          if (!client.isClosed) {
            unawaited(client.abort().catchError((Object _) {}));
          }
        }),
      );
      try {
        final response = await client.prompt(
          '【并发只读体检 · ${task.title}（${task.scopeLabel}）】\n${task.instruction}',
        );
        final reply = extractLastAssistantText(response);
        final sessionFile =
            (response['sessionFile'] as String?)?.trim() ??
            (client.initialState['sessionFile'] as String?)?.trim() ??
            '';
        final locs = WritingStudioService.extractLocationsFromText(
          reply,
          chapters: snap.chapters,
        );
        final findingCount = RegExp(r'疑点|矛盾|冲突').allMatches(reply).isEmpty
            ? 0
            : (locs.isEmpty ? 1 : (locs.length / 2).ceil());
        final meta = WritingAuditSessionMeta(
          id: shardId,
          world: snap.activeWorld,
          title: task.title,
          scopeLabel: task.scopeLabel,
          sessionFile: sessionFile,
          summary: reply.isEmpty ? '本次只读体检未发现明显疑点。' : reply,
          findingCount: findingCount,
          locations: locs,
          createdAt: DateTime.now(),
        );
        await _recordAuditSession(project.id, meta);
        return meta;
      } finally {
        await usageSub.cancel();
        if (!client.isClosed) {
          await client.close();
        }
      }
    });

    final results = await Future.wait(futures);
    if (!_sessionUpdates.isClosed) {
      _sessionUpdates.add(lockKey(project.id, snap.activeWorld));
    }
    return results;
  }

  /// 从 Pi prompt 响应中提取最后一条助手纯文本。
  static String extractLastAssistantText(Map<String, dynamic> response) {
    final direct = (response['lastAssistantText'] as String?)?.trim();
    if (direct != null && direct.isNotEmpty) return direct;
    final messages = response['messages'];
    if (messages is List) {
      for (var i = messages.length - 1; i >= 0; i--) {
        final msg = messages[i];
        if (msg is! Map || msg['role'] != 'assistant') continue;
        final content = msg['content'];
        if (content is String && content.trim().isNotEmpty) {
          return content.trim();
        }
        if (content is List) {
          final parts = <String>[];
          for (final item in content) {
            if (item is Map &&
                item['type'] == 'text' &&
                item['text'] is String) {
              parts.add(item['text'] as String);
            }
          }
          final joined = parts.join('\n').trim();
          if (joined.isNotEmpty) return joined;
        }
      }
    }
    return '';
  }

  /// 辅助工具：打开工作区目录（保留静态方法供外部调用）。
  static String normalizePath(String raw) => p.normalize(raw);

  void dispose() {
    unawaited(_sessionUpdates.close());
  }
}
