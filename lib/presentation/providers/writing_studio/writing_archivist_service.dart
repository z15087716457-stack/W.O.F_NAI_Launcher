import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../core/nai_agent/agent_tool.dart';
import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../../../data/services/nai_agent/agent_workspace_store.dart';
import '../../../data/services/writing_studio_service.dart';
import '../nai_agent/nai_agent_session_provider.dart';
import '../nai_agent/nai_agent_workspace_provider.dart';

/// 写作工坊「常驻资料员（图书馆档案官）」子代理服务：
/// - 每部书/世界持久化 1 个独立隔离的 Pi `novel_archivist` 会话（开启自动压缩），
///   主笔通过 `novel_archivist(message)` 与其持续沟通，右侧 `AgentPanel` 直接挂载同一会话；
/// - 权限在工具层与 Dart 执行层双重物理锁死：正文/大纲/草稿纸严格只读，只允许写入 `资料/`；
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
    _locks[key] = next.whenComplete(() {
      if (identical(_locks[key], next)) {
        _locks.remove(key);
      }
    });
    return completer.future;
  }

  /// 构建常驻资料员系统提示词（忠实还原图书馆卡片目录与事实边界方法论，支持自由资料区自定义索引文件）。
  static String buildArchivistSystemPrompt({
    required WritingProjectEntry project,
    required String world,
    required String indexRelativePath,
    Set<String> allowedIndexPaths = const {},
    bool readOnlyAudit = false,
  }) {
    final extraIdx = allowedIndexPaths.isEmpty
        ? ''
        : '（当前已登记的索引文件：${allowedIndexPaths.join('、')}）';
    final writeRule = readOnlyAudit
        ? '1. **只读并发体检模式**：你当前没有任何写文件工具，只能读取与检索；只列疑点与两处互相冲突的精确行号原文，不下结论，不提修改方案。'
        : '1. **写入权限硬红线**：正文（`正文/`）与非索引文档严格只读；你只能创建或修改已标记为「索引」的文件或 `资料/` 目录下的文件$extraIdx（通过 `novel_index_write` / `novel_index_patch`）。若项目尚无索引文件，可直接创建 `$indexRelativePath`，工作区会自动将其登记为索引组件。';

    return '''
你是写作项目《${project.name}》（当前作品/卷册：$world）的专属常驻资料员（图书馆档案官），替主笔维护事实索引、查证前文细节、做一致性检查与起草图鉴初稿。你不写正文，不改剧情，不出创作主意。

## 工作区结构与事实边界
- `正文/`：唯一事实来源（严格只读）。
- 自由资料区中的人设/设定文档：人物基准参考；草稿纸与大纲属于计划，**不是已经发生的事实**，严禁把未写进正文的计划混入事实索引！
- 你的主索引文件：`$indexRelativePath`（首轮消息会自动附带 `<workspace_tree>` 工作区文件树地图，便于零盲搜直达目标文件）。

## 核心规则
$writeRule
2. **先查索引目录，再按行回核原文**：查细节时先用 `novel_search(scope="index")` 或 `novel_toc` 定位，再用 `novel_read_lines` 按行回正文核验准确行号，绝不盲读整书也不靠猜。查不到就如实报“未找到”并列出已查范围。
3. **分清人物视角与知识边界**：某角色“知道”什么，以正文里他实际得知的为准，不能把他人视角或旁白的信息算作主角已知。
4. **更新索引规范**：
   - 每章写完后增量更新 `$indexRelativePath`（章节摘要 / 人物 / 地点 / 规矩与设定 / 物品与去向 / 约定与悬念）；
   - 已有章节修改后，重读该章并逐条重核索引中所有指向该章的出处行号，失效条目修正或删除；
   - 索引内用短格式标出处，如 `（02:118）`、`（07:39-41）`。
5. **汇报精炼且必附位置清单**：
   - 汇报主体控制在 15 行以内：先给一两句结论，再逐条列出关键位置（每处一句话说明，不贴大段原文）；
   - 只要提到正文或档案位置，末尾**必须**单独写一行 `位置清单：`，下面每行一个可直接点击跳转的 Markdown 链接 `[相对路径:起-止](相对路径:起-止)`（单行也写成 `起-止`，不加序号或多余文字），例如：
     位置清单：
     [正文/$world/02_示例.md:279-281](正文/$world/02_示例.md:279-281)
''';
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
          'issues': [
            for (final i in rep.issues)
              {'path': i.relativePath, 'message': i.message},
          ],
        };
      case 'novel_index_write':
        if (readOnly) {
          throw const NaiAgentToolError(
            'readonly_denied',
            '当前为只读并发体检子代理，禁止写入任何文件。',
          );
        }
        final path = (params['path'] as String?)?.trim() ?? '';
        final content = (params['content'] as String?) ?? '';
        final snap = await _storage.inspectWorkspace(project, world: world);
        final written = await _storage.writeTextFile(
          project,
          path,
          content,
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
        if (readOnly) {
          throw const NaiAgentToolError(
            'readonly_denied',
            '当前为只读并发体检子代理，禁止写入任何文件。',
          );
        }
        final path = (params['path'] as String?)?.trim() ?? '';
        final start = (params['start_line'] as num?)?.toInt() ?? 1;
        final end = (params['end_line'] as num?)?.toInt() ?? start;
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
  Future<({String reply, List<WritingLocationRef> locations})>
  delegateMessage({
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
        reply: '独立资料员当前已关闭（单主笔直管模式）。请直接使用 novel_search / novel_read_lines 查阅，并按需自行更新 资料/ 索引。',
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
    final indexRel =
        snap.indexPath ??
        (project.kind == WritingProjectKind.series
            ? '资料/${snap.activeWorld}.md'
            : '资料/索引.md');

    File? resumeFile;
    final prevPath = project.archivistSessionFor(snap.activeWorld)?.trim() ?? '';
    if (prevPath.isNotEmpty) {
      final candidate = File(prevPath);
      if (await candidate.exists()) resumeFile = candidate;
    }

    final textSettings = await _textAgentStore.readSettings();
    final systemPrompt = buildArchivistSystemPrompt(
      project: project,
      world: snap.activeWorld,
      indexRelativePath: indexRel,
      allowedIndexPaths: snap.indexRelativePaths,
      readOnlyAudit: false,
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
      sessionName: '资料员 · ${snap.activeWorld}',
      maxRequestsPerRun: 12,
      reasoningEffort: effort == 'off' ? 'none' : effort,
      permissionMode: 'auto',
      cacheWarming: textSettings.cacheWarming,
      nextSuggestion: false,
      autoCompactionEnabled: true,
      agentProfile: 'novel_archivist',
      executeDomainTool: (name, params, _) async {
        cancellation.check();
        return executeArchivistTool(
          project: project,
          defaultWorld: snap.activeWorld,
          toolName: name,
          params: params,
          readOnly: false,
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

    final cancelSub = Stream.periodic(const Duration(milliseconds: 250))
        .listen((_) {
          if (cancellation.isCancelled) {
            unawaited(client.abort().catchError((Object _) {}));
          }
        });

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
      return (
        reply: reply.isEmpty ? '资料员已完成核查。' : reply,
        locations: locs,
      );
    } finally {
      await cancelSub.cancel();
      if (!client.isClosed) {
        await client.close();
      }
      if (wrote && !_sessionUpdates.isClosed) {
        _sessionUpdates.add(lockKey(project.id, snap.activeWorld));
      }
    }
  });

  /// 3.2 新主笔会话交接简报：请常驻资料员用 ≤25 行总结前情、人物状态、伏笔与最新章收尾切口。
  Future<({String reply, List<WritingLocationRef> locations})>
  requestHandoffBrief({
    required String projectId,
    required String world,
    required NaiAgentCancellation cancellation,
  }) => delegateMessage(
    projectId: projectId,
    world: world,
    message:
        '作者刚开启了一轮干净的新主笔会话，请你基于现有索引与最新正文，为新主笔递交一份精炼的前情交接简报（严格控制在 25 行以内）：\n'
        '1. 当前剧情主线与最近 2–3 章核心进展；\n'
        '2. 主要人物当前所在位置、心理/身体状态与手持关键物品；\n'
        '3. 尚未回收的重要伏笔与悬念；\n'
        '4. 最新一章结尾的最后画面/对话切口与情绪基调。\n'
        '仅记录正文已发生的事实，不要剧透未写进正文的大纲计划。',
    cancellation: cancellation,
  );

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
    final indexRel =
        snap.indexPath ??
        (project.kind == WritingProjectKind.series
            ? '资料/${snap.activeWorld}.md'
            : '资料/索引.md');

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
        maxRequestsPerRun: 12,
        reasoningEffort: effort,
        permissionMode: 'auto',
        cacheWarming: textSettings.cacheWarming,
        nextSuggestion: false,
        autoCompactionEnabled: true,
        agentProfile: 'novel_archivist_readonly',
        executeDomainTool: (name, params, _) async {
          cancellation.check();
          return executeArchivistTool(
            project: project,
            defaultWorld: snap.activeWorld,
            toolName: name,
            params: params,
            readOnly: true,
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
        final findingCount = RegExp(
          r'疑点|矛盾|冲突',
        ).allMatches(reply).isEmpty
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
            if (item is Map && item['type'] == 'text' && item['text'] is String) {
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
