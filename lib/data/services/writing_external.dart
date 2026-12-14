part of 'writing_studio_service.dart';

extension ExternalWriting on WritingStudioService {
  static String version(String source) =>
      sha256.convert(utf8.encode(source)).toString();

  static String instructions(WritingWorkspaceSnapshot s) {
    String path(String? rel) =>
        rel == null ? '未建立' : p.normalize(p.join(s.project.rootPath, rel));
    final references = {
      if (s.personaPath != null) s.personaPath!,
      ...s.compendiumFiles,
    };
    final permissions = switch (s.project.writePermission) {
      WritingWritePermission.discuss => '只讨论，禁止写入或导出。',
      WritingWritePermission.standard =>
        '已有正文须经作者审阅，pending_diff_approval 表示待审，不能当成已写入。',
      WritingWritePermission.yolo => '已授权的写入会直接落盘。',
    };
    final protocol = '''$permissions
用 novel_status 核对当前范围，按需搜索、按行读取。修改时携带 novel_read_lines 返回的 version 调用 novel_edit_lines，新增文件用 novel_write_file，路径相对于项目目录，遵守审稿和版本快照。不要绕过权限直接改文件。只有作者另行要求文件协作时，才在项目外备份后直写，避免同时编辑，完成后列出路径并提醒同步外部文件。''';
    if (s.workspaceWide) {
      return '''请协助我在工作区「${s.project.name}」创作。
项目目录：${s.project.rootPath}
${s.workspaceTreeMapText}
仅修改我明确指定的文件或作品。使用 UTF-8 和 LF。
$protocol''';
    }
    return '''请协助我创作《${s.activeWorld}》，只改当前作品，其他作品和共享资料只读。
项目目录：${s.project.rootPath}
正文：${path(s.bodyDirectory)}
设定：${references.isEmpty ? '未建立' : references.map(path).join('\n')}
大纲：${path(s.outlinePath)}
资料索引：${path(s.indexPath)}
草稿纸：${path(s.noteTarget)}（${s.noteLimit} 字软上限）
先读现有文件核对章节编号与格式。新章用至少两位数字、下划线和标题命名，例如 01_初见.md。使用 UTF-8 无 BOM、LF 换行。
$protocol''';
  }

  Future<List<WritingFreeNode>> _unlisted(
    WritingWorkspaceSnapshot s,
    List<WritingFreeNode> current,
  ) async {
    final disk = await _discoverFreeTreeFromDisk(
      s.project,
      worlds: const [],
      activeWorld: s.activeWorld,
    );
    String key(String path) =>
        WritingStudioService.normalizeRelativePath(path).toLowerCase();
    final seen = {
      for (final n in writingTreeNodes(current))
        if (n.relativePath != null) key(n.relativePath!),
    };
    final additions = <WritingFreeNode>[];
    for (final n in disk) {
      if (n.isFolder) {
        final docs = n.children
            .where((e) => seen.add(key(e.relativePath!)))
            .toList();
        if (docs.isNotEmpty) additions.add(n.copyWith(children: docs));
      } else if (seen.add(key(n.relativePath!))) {
        additions.add(n);
      }
    }
    return additions;
  }

  Future<List<String>> unlistedFiles(WritingWorkspaceSnapshot s) async {
    final tree = await loadSavedFreeTree(s.project.id) ?? s.freeNodes;
    return writingTreeNodes(
      await _unlisted(s, tree),
    ).map((n) => n.relativePath).nonNulls.toList();
  }

  Future<int> syncFiles(WritingWorkspaceSnapshot s, List<String> confirmed) =>
      _writes.synchronized(() async {
        var tree = await loadSavedFreeTree(s.project.id) ?? s.freeNodes;
        final paths = confirmed.toSet();
        var count = 0;
        for (final n in await _unlisted(s, tree)) {
          if (!n.isFolder) {
            if (paths.contains(n.relativePath)) {
              tree = [...tree, n];
              count++;
            }
            continue;
          }
          final docs = n.children
              .where((e) => paths.contains(e.relativePath))
              .toList();
          if (docs.isEmpty) continue;
          count += docs.length;
          if (WritingStudioService._containsNodeId(tree, n.id)) {
            tree = WritingStudioService._mapNodes(
              tree,
              (e) => e.id == n.id
                  ? e.copyWith(children: [...e.children, ...docs])
                  : e,
            );
          } else {
            tree = [...tree, n.copyWith(children: docs)];
          }
        }
        if (count > 0) await _writeFreeTree(s.project.id, tree);
        return count;
      });
}
