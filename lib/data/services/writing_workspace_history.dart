part of 'writing_studio_service.dart';

// 文档作为一行 JSON 存在 Pi 问题前缀中，保留换行和文件名。
// 图片走原生 image part，历史记录不重复存储二进制。
const _filesStart = '<writing_attachments>';
const _filesEnd = '</writing_attachments>\n\n';

({String text, List<Map<String, dynamic>>? images}) writingPromptWithFiles(
  String text,
  List<WritingAttachment> files,
) {
  if (files.isEmpty) return (text: text, images: null);
  final manifest = jsonEncode([
    for (final file in files)
      {
        'name': file.name,
        if (file.text != null) 'content': file.text else 'type': file.mimeType,
      },
  ]);
  final images = [
    for (final file in files)
      if (file.bytes case final bytes?)
        {
          'type': 'image',
          'mimeType': file.mimeType!,
          'data': base64Encode(bytes),
        },
  ];
  return (
    text: '$_filesStart$manifest$_filesEnd$text',
    images: images.isEmpty ? null : images,
  );
}

extension WritingWorkspaceHistory on WritingStudioService {
  String _key(String name) => sha256.convert(utf8.encode(name)).toString();

  Directory _versions(WritingProjectEntry project, String path) => Directory(
    p.join(
      _dataRoot.path,
      'versions',
      project.id,
      _key(WritingStudioService.normalizeRelativePath(path)),
    ),
  );

  Future<List<WritingVersion>> versionsFor(
    WritingProjectEntry project,
    String path,
  ) async {
    final folder = _versions(project, path);
    if (!await folder.exists()) return [];
    final versions = <WritingVersion>[];
    await for (final f in folder.list(followLinks: false)) {
      if (f is! File || !f.path.endsWith('.md')) continue;
      final parts = p.basenameWithoutExtension(f.path).split('_');
      final stamp = int.tryParse(parts.first);
      if (stamp != null) {
        versions.add((
          time: DateTime.fromMicrosecondsSinceEpoch(stamp),
          reason:
              WritingVersionReason.values.asNameMap()[parts.last] ??
              WritingVersionReason.unknown,
          text: await f.readAsString(),
        ));
      }
    }
    return versions..sort((a, b) => b.time.compareTo(a.time));
  }

  File _file(String id, String world, String kind) =>
      File(p.join(_dataRoot.path, 'workspaces', id, _key(world), '$kind.json'));

  // 与自定义目录树相同，附属文件读取失败时仍能打开正文。
  // _readMetadata 会阻止保存操作覆盖尚未读出的原文件。
  Future<T> _workspaceMetadata<T>(
    File file,
    T initial,
    T Function(Map<String, dynamic>) decode,
  ) async {
    try {
      return await _readMetadata(file, initial, decode);
    } on FileSystemException {
      return initial;
    } on FormatException {
      return initial;
    } on TypeError {
      return initial;
    }
  }

  Future<WritingDesk> loadDesk(String id, String world) => _writes.synchronized(
    () => _workspaceMetadata(
      _file(id, world, 'desk'),
      WritingDesk(),
      WritingDesk.fromJson,
    ),
  );
  Future<void> saveDesk(String id, String world, WritingDesk desk) =>
      _saveJson(_file(id, world, 'desk'), jsonEncode(desk));

  Future<List<WritingPendingDiff>> loadProposals(String id, String world) =>
      _writes.synchronized(
        () => _workspaceMetadata(
          _file(id, world, 'proposals'),
          const <WritingPendingDiff>[],
          (data) => [
            for (final item in data['items'])
              WritingPendingDiff(
                id: item['id'],
                relativePath: item['path'],
                reason: item['reason'],
                oldContent: item['before'],
                newContent: item['after'],
                createdAt: DateTime.parse(item['time']),
                diffLines: WritingStudioService.computeDiffLines(
                  item['before'],
                  item['after'],
                ),
              ),
          ],
        ),
      );
  Future<void> saveProposals(
    String id,
    String world,
    List<WritingPendingDiff> proposals,
  ) => _saveJson(
    _file(id, world, 'proposals'),
    jsonEncode({
      'items': [
        for (final d in proposals)
          {
            'id': d.id,
            'time': d.createdAt.toIso8601String(),
            'reason': d.reason,
            'path': d.relativePath,
            'before': d.oldContent,
            'after': d.newContent,
          },
      ],
    }),
  );

  Future<List<WritingHistory>> writerHistory(
    WritingProjectEntry project,
    String world,
  ) async {
    final dir = projectSessionDir(project.id);
    if (!await dir.exists()) return [];
    final result = <WritingHistory>[];
    await for (final file in dir.list(followLinks: false)) {
      if (file is! File || !file.path.endsWith('.jsonl')) continue;
      final log = await _writerLog(
        file,
        world: world,
        current: project.writerSessionFor(world),
      );
      if (log != null && log.history.turns.isNotEmpty) result.add(log.history);
    }
    return result..sort((a, b) => b.updated.compareTo(a.updated));
  }

  Future<({WritingHistory history, int tokens})?> _writerLog(
    File file, {
    String? world,
    String? current,
  }) async {
    final records = <Map<String, dynamic>>[];
    String? name;
    var branch = false;
    await for (final line
        in file
            .openRead()
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      if (line.trim().isEmpty) continue;
      // A running session may still be appending its final JSONL entry.
      final Map<String, dynamic> item;
      try {
        final value = jsonDecode(line);
        if (value is! Map<String, dynamic>) continue;
        item = value;
      } on FormatException {
        continue;
      }
      switch (item['type']) {
        case 'session':
          branch = item['parentSession'] != null;
        case 'session_info':
          name = item['name'] as String?;
      }
      records.add(item);
    }
    if (world != null &&
        file.path != current &&
        name != writerSessionName(world)) {
      return null;
    }
    final entries = {
      for (final e in records)
        if (e['id'] != null) e['id']: e,
    };
    // Resume can leave failed messages on a sibling branch of the JSONL file.
    final path = <Map<String, dynamic>>[];
    var node = records.lastOrNull;
    if (node != null && node.containsKey('parentId')) {
      while (node != null && path.length < records.length) {
        path.add(node);
        node = entries[node['parentId']];
      }
    }
    final active = path.isEmpty ? records : path.reversed.toList();
    final history = (
      file: file.path,
      updated: await file.lastModified(),
      branch: branch,
      turns: _parseWriterTurns(active, loadFiles: world == null),
    );
    return (
      history: history,
      tokens: world == null ? _contextEstimate(active) : 0,
    );
  }

  // 历史始终展示整条分支。用量只估算最近一次压缩保留的内容。
  int _contextEstimate(List<Map<String, dynamic>> entries) {
    final compact = entries.lastWhereOrNull((e) => e['type'] == 'compaction');
    final kept = compact?['firstKeptEntryId'];
    final start = kept == null ? 0 : entries.indexWhere((e) => e['id'] == kept);
    var chars = (compact?['summary'] as String?)?.length ?? 0;
    for (final e in entries.skip(start < 0 ? 0 : start)) {
      if (e['type'] != 'message') continue;
      final msg = e['message'];
      if (msg is! Map) continue;
      final content = _flattenPiContent(msg['content'], includeThinking: true);
      chars += content.text.length + content.thinking.length;
    }
    return (chars / 2).round();
  }

  Future<({List<WritingChatTurn> turns, int estimatedTokens})> loadWriterTurns(
    String? sessionFile,
  ) async {
    if (sessionFile == null ||
        sessionFile.isEmpty ||
        !await File(sessionFile).exists()) {
      return (turns: const <WritingChatTurn>[], estimatedTokens: 0);
    }
    final log = (await _writerLog(File(sessionFile)))!;
    return (turns: log.history.turns, estimatedTokens: log.tokens);
  }

  // 历史列表只读问题本身。进入会话后才恢复附件，供查看和重新提问。
  ({String text, List<WritingAttachment> files}) _writerFiles(
    String text,
    Object? content,
    bool loadFiles,
  ) {
    final original = (text: text, files: const <WritingAttachment>[]);
    if (!text.startsWith(_filesStart)) return original;
    final stop = text.indexOf(_filesEnd);
    if (stop < _filesStart.length) return original;
    final userText = text.substring(stop + _filesEnd.length);
    if (!loadFiles) return (text: userText, files: const []);
    final images = (content is List ? content : const [])
        .whereType<Map>()
        .where((p) => p['type'] == 'image')
        .iterator;
    final files = <WritingAttachment>[];
    try {
      final manifest = jsonDecode(text.substring(_filesStart.length, stop));
      if (manifest is! List) return original;
      for (final item in manifest) {
        if (item case {
          'name': final String name,
          'content': final String body,
        }) {
          files.add(WritingAttachment.document(name, body));
        } else if (item case {
          'name': final String name,
          'type': final String type,
        }) {
          if (!images.moveNext() || images.current['data'] is! String) {
            return original;
          }
          files.add(
            WritingAttachment.image(
              name,
              base64Decode(images.current['data']),
              type,
            ),
          );
        } else {
          return original;
        }
      }
    } on FormatException {
      return original;
    }
    return (text: userText, files: files);
  }

  // Pi stores a JSON preview, which may end in the middle of a long argument.
  Map _callPreview(String? preview) {
    if (preview == null || !preview.endsWith('}')) return const {};
    try {
      return jsonDecode(preview) as Map;
    } on FormatException {
      return const {};
    }
  }

  List<WritingChatTurn> _parseWriterTurns(
    Iterable<Map<String, dynamic>> entries, {
    required bool loadFiles,
  }) {
    final turns = <WritingChatTurn>[];
    WritingChatTurn? current;
    final argsById = <String, Map>{};
    var incomplete = false;
    for (final obj in entries) {
      if (obj['type'] != 'message') continue;
      final msg = obj['message'];
      if (msg is! Map) continue;
      final role = msg['role'], content = msg['content'];
      if (role == 'user') {
        if (current != null) turns.add(current);
        final prompt = splitWritingPrompt(
          _flattenPiContent(content, includeThinking: false).text,
        );
        final question = _writerFiles(prompt.text, content, loadFiles);
        current = WritingChatTurn(
          id: obj['id'] ?? 'h_${turns.length}',
          userText: question.text,
          attachments: question.files,
          workspaceTree: prompt.tree,
          createdAt:
              DateTime.tryParse(obj['timestamp'] ?? '') ?? DateTime.now(),
        );
        incomplete = true;
      } else if (role == 'toolResult' && current != null && loadFiles) {
        final details = msg['details'] as Map?;
        final steps = [...current.toolSteps];
        final args = argsById.remove(msg['toolCallId']);
        final failed = msg['isError'] == true;
        if (msg['toolName'] == 'codemode') {
          for (final call in details?['calls'] ?? const []) {
            final step = WritingToolStep.start(
              call['name'],
              _callPreview(call['args']),
              thoughtEnd: current.thinking.length,
            );
            steps.add(
              step.finish(
                error: call['status'] == 'ok' ? null : call['error'] ?? '',
              ),
            );
          }
        }
        if (msg['toolName'] case final String name
            when name.startsWith('novel_') ||
                const {'read', 'write', 'edit', 'bash'}.contains(name) ||
                (name == 'codemode' &&
                    WritingToolStep.showScript(details, failed))) {
          steps.add(
            WritingToolStep.start(
              name,
              args ?? details ?? const {},
              thoughtEnd: current.thinking.length,
            ).finish(
              output: failed ? '' : WritingToolStep.errorText(content),
              error: failed ? WritingToolStep.errorText(content) : null,
            ),
          );
        }
        current = current.copyWith(toolSteps: steps);
      } else if (role == 'assistant' && current != null) {
        if (loadFiles && content is List) {
          for (final block in content) {
            if (block case {
              'type': 'toolCall',
              'id': final String id,
              'arguments': final Map args,
            }) {
              argsById[id] = args;
            }
          }
        }
        final parsed = _flattenPiContent(content, includeThinking: true);
        incomplete = const [
          'error',
          'aborted',
          'toolUse',
        ].contains(msg['stopReason']);
        current = current.copyWith(
          answeredAt: DateTime.tryParse(obj['timestamp'] ?? ''),
          thinking: [
            current.thinking,
            parsed.thinking,
          ].where((v) => v.isNotEmpty).join('\n'),
          assistantText: [
            current.assistantText,
            parsed.text,
          ].where((v) => v.isNotEmpty).join('\n'),
          error: msg['errorMessage'],
          clearError: !incomplete,
        );
      }
    }
    if (current != null) {
      turns.add(
        incomplete && current.error == null
            ? current.copyWith(error: currentL10n.wsPaused)
            : current,
      );
    }
    return turns;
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
}
